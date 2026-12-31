import Foundation
import Virtualization
import Darwin
final class Probe:NSObject,VZVirtualMachineDelegate,VZVirtioSocketListenerDelegate {
    let listener=VZVirtioSocketListener()
    var good=false
    var machine:VZVirtualMachine!
    func listener(_ listener:VZVirtioSocketListener,shouldAcceptNewConnection connection:VZVirtioSocketConnection,from socketDevice:VZVirtioSocketDevice)->Bool {
        DispatchQueue.global().async {
            let fd=connection.fileDescriptor
            var seconds=timeval(tv_sec:6,tv_usec:0)
            setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&seconds,socklen_t(MemoryLayout<timeval>.stride))
            let token=Array(UUID().uuidString.utf8)
            var copy=token
            guard send(fd,token,token.count,0)==token.count else {return}
            copy=Array(repeating:0,count:token.count)
            if recv(fd,&copy,copy.count,MSG_WAITALL)==token.count && copy==token {
                print("PASS VSOCK!");fflush(stdout); DispatchQueue.main.async {self.good=true}
            }
            connection.close()
        }
        return true
    }
    func guestDidStop(_ virtualMachine:VZVirtualMachine) {print("STOP");exit(good ? 0:2)}
    func virtualMachine(_ virtualMachine:VZVirtualMachine,didStopWithError error: Error) {print(error);exit(3)}
    func run() throws {
        let dir=URL(fileURLWithPath:CommandLine.arguments[1])
        let config=try Layout.make(dir,URL(fileURLWithPath:CommandLine.arguments[2]),output:.standardOutput,memory:2)
        machine=VZVirtualMachine(configuration:config)
        machine.delegate=self
        listener.delegate=self
        (machine.socketDevices[0] as! VZVirtioSocketDevice).setSocketListener(listener,forPort:5756)
        machine.start { result in
            switch result { case .failure(let err):print(err);exit(4);case .success:print("START") }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+240){print("Timeout");exit(42)}
        RunLoop.main.run()
    }
}
@main struct Main {
    static func main(){
        if CommandLine.arguments.count==4,CommandLine.arguments[1]=="--asset"{
            exit(Asset.valid(URL(fileURLWithPath:CommandLine.arguments[2]),CommandLine.arguments[3]) ? 0:1)
        }
        let probe=Probe()
        do {try withExtendedLifetime(probe){try probe.run()}} catch {print(error);exit(1)}
    }
}
