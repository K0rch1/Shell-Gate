import Foundation
import Virtualization
import Darwin
import GateCore

/// The guest has no IP adapter. Its stream is relayed exclusively to the
/// currently authorised, pre-bound CONNECT listener. No caller-specified host.
final class RoomsLink: NSObject, VZVirtioSocketListenerDelegate {
    let pipe = VZVirtioSocketListener()
    let state = VZVirtioSocketListener()
    let channel:Channel
    private var workers=0
    var command="HOLD"
    var bootKey:BootSecret?
    var report: ((String)->Void)?
    init(_ c:Channel) { channel=c; super.init(); pipe.delegate=self; state.delegate=self }
    func install(_ machine:VZVirtualMachine) throws {
        guard let bus=machine.socketDevices.first as? VZVirtioSocketDevice else { throw RoomError.blocked }
        bus.setSocketListener(pipe,forPort:5755)
        bus.setSocketListener(state,forPort:5756)
    }
    func listener(_ listener:VZVirtioSocketListener,shouldAcceptNewConnection c:VZVirtioSocketConnection,from socketDevice:VZVirtioSocketDevice)->Bool {
        let status=listener===state
        guard workers < (status ? 41:38),status || (listener===pipe && channel.available) else {return false}
        let response=command
        let seed=bootKey
        let isUp=channel.available
        let port=channel.bridge.port
        workers+=1
        DispatchQueue.global(qos:.userInitiated).async { [self] in
            defer { DispatchQueue.main.async {c.close();self.workers-=1} }
            let fd=c.fileDescriptor
            guard fd>=0 else{return}
            Self.tune(fd,status ? 3:15)
            if status {
                var data=[UInt8](repeating:0,count:65)
                let n=recv(fd,&data,data.count,0)
                guard n>0,n<=64,let msg=String(bytes:data[0..<n],encoding:.ascii),
                    msg.range(of:#"\A[A-Z0-9_]+\z"#,options:.regularExpression) != nil else{return}
                if msg=="KEYRING" {
                    guard response=="HOLD",!isUp,let credential=seed?.consume() else{return}
                    _ = LocalSocket.write(fd,credential)
                    return
                }
                let reply = (response=="STOP" || response=="OFFCHECK" || isUp && channel.available) ? response:"HOLD"
                _ = LocalSocket.write(fd,Data((reply+"\n").utf8))
                DispatchQueue.main.async { [weak self] in self?.report?(msg) }
            } else {
                guard channel.available, let local=try? LocalSocket.connect(port) else{return}
                defer {Darwin.shutdown(local,SHUT_RDWR); Darwin.close(local)}
                Self.tune(local,15)
                var p=[fd,local].map {pollfd(fd:$0,events:Int16(POLLIN),revents:0)}
                var buf=[UInt8](repeating:0,count:32768)
                while channel.available {
                    let r=poll(&p,2,2000)
                    if r<0 && errno==EINTR {continue}
                    if r<0 {return}
                    for i in 0...1 where p[i].revents != 0 {
                        let n=recv(p[i].fd,&buf,buf.count,0)
                        guard n>0,channel.available,LocalSocket.write(p[1-i].fd,Data(buf.prefix(n))) else{return}
                    }
                }
            }
        }
        return true
    }
    static func tune(_ fd:Int32,_ seconds:Int) {
        var timeout=timeval(tv_sec:seconds,tv_usec:0)
        var flag:Int32=1
        setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&flag,socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size))
    }
}
