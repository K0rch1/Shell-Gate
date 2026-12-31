import Foundation
import GateCore
import Virtualization
import Darwin

// State is confined to the main queue. The worker uses only the immutable
// rules and the synchronised Channel. All UI callbacks return to main.
final class Room:NSObject,VZVirtualMachineDelegate,@unchecked Sendable {
    static let support = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
    static let pair = Pairing(directory:support.appendingPathComponent("ShellGate"))
    let channel:Channel
    let link:RoomsLink
    let test:Bool
    let policy:String
    var machine:VZVirtualMachine?
    var update:((String,String)->Void)?
    var finished:(()->Void)?
    var started:(()->Void)?
    var timer:Timer?
    var wants=true
    var quit=false
    var ready=false
    var pending:UUID?
    var signalTime=ContinuousClock.now
    var phase=""
    var verified=false
    var labOK=false
    init(_ policyFile:URL,test:Bool=false) throws {
        let rules=try String(contentsOf:policyFile,encoding:.utf8)
        guard rules.hasPrefix("(version 1)"),rules.contains("(deny network-outbound)") else {throw RoomError.blocked}
        channel=try Channel(requireUI:true)
        link=RoomsLink(channel)
        self.policy=rules
        self.test=test
        super.init()
        link.report={ [weak self] in self?.report($0) }
    }
    func log(_ s:String) { if test {print(s);fflush(stdout)} }
    func boot(_ folder:URL,seed:URL) throws {
        let ram:UInt64 = test ? 2 : (ProcessInfo.processInfo.physicalMemory >= 14*1024*1024*1024 ? 5:3)
        // VZ requires a real, writable descriptor. Foundation's nullDevice is a
        // sentinel and cannot be passed as a serial port endpoint.
        guard let sink = test ? FileHandle.standardOutput : FileHandle(forWritingAtPath:"/dev/null"),
              sink.fileDescriptor >= 0 else {throw RoomError.installation}
        let config=try Layout.make(folder,seed,output:sink,memory:ram)
        guard Layout.safe(config) else {throw RoomError.blocked}
        link.bootKey=try BootSecret(directory:folder)
        verified=true
        let vm=VZVirtualMachine(configuration:config)
        machine=vm
        vm.delegate=self
        try link.install(vm)
        log("BOOT_REQUEST")
        vm.start { [weak self] result in
            guard let self else {return}
            switch result {
            case .failure(let err):self.log("START_ERROR "+err.localizedDescription); self.done()
            case .success:
                self.log("STARTED")
                self.started?()
                self.timer = Timer.scheduledTimer(withTimeInterval:1,repeats:true){ [weak self] _ in self?.tick() }
                if self.quit {self.stop()}
            }
        }
    }
    func report(_ message:String) {
        signalTime = .now
        guard !quit,phase != message else {return}
        phase=message
        log("GUEST "+message)
        switch message {
        case "READY":
            ready=true
            if wants {connect(test ? "TEST":"GO")}
        case "REVOKE" where test:
            pending=nil
            channel.revoke()
            link.command="OFFCHECK"
            log("BLOCKED")
        case "REOPEN" where test:connect("VERIFY")
        case "RUNNING":
            if test {
                labOK=true
                DispatchQueue.main.asyncAfter(deadline:.now()+5){self.stop()}
            }
        case "CLOSED":disconnect("Клиент закрыт.")
        case "ERROR_DOWNLOAD":
            if wants && pending==nil {disconnect("Не удалось установить клиент. Проверьте соединение и повторите.")}
        case "ERROR_SETUP","ERROR_CLIENT","INVALID":
            ready=false
            disconnect("Не удалось подготовить окно. Перезапустите приложение.")
        default:break
        }
        if (message.hasPrefix("ERROR_") || message=="INVALID"),test {stop()}
        if wants { update?(message,"") }
    }
    func tick(){
        guard !quit else {return}
        if ready,wants,ContinuousClock.now - signalTime > .seconds(7) {
            disconnect("Среда перестала отвечать.")
        } else if ready,wants,pending==nil,link.command != "OFFCHECK",!channel.available {
            disconnect("Связь прервалась.")
        }
    }
    func connect(_ command:String="GO") {
        guard !quit,verified,ready,pending==nil,ContinuousClock.now-signalTime < .seconds(7) else{return}
        do {
            let profile=try Self.pair.load()
            wants=true
            let id=channel.begin()
            pending=id
            link.command="HOLD"
            update?("CHECK","")
            log("CHECK")
            let failed:@Sendable (GateError)->Void = { [weak self] reason in
                DispatchQueue.main.async { [weak self] in
                    guard let self,self.pending==id || (self.active==id && !self.channel.available) else{return}
                    self.disconnect(reason.rawValue)
                    if self.test {self.stop()}
                }
            }
            DispatchQueue.global(qos:.userInitiated).async { [self] in
                do {
                    try channel.attach(id,profile:profile,key:Self.pair.key,loss:failed)
                    try channel.checkHTTPS(id,policy:policy)
                    DispatchQueue.main.async { [self] in
                        guard pending==id,wants,!quit else{return}
                        do {
                            guard ready,verified,ContinuousClock.now-signalTime < .seconds(7) else{throw GateError.isolation}
                            try channel.authorize(id,proof:.all)
                            active=id
                            pending=nil
                            link.command=command
                            log("AUTH "+command)
                            update?(phase,"")
                        } catch {failed(.lost)}
                    }
                } catch {failed((error as? GateError) ?? .host)}
            }
        } catch {disconnect(error.localizedDescription);if test {stop()} }
    }
    var active:UUID?
    func disconnect(_ reason:String) {
        pending=nil
        active=nil
        wants=false
        channel.revoke()
        link.command="HOLD"
        log("OFF "+reason)
        if !quit {update?("OFF",reason)}
    }
    func stop(){
        quit=true
        disconnect("Закрытие")
        link.command="STOP"
        if let machine,machine.canRequestStop {try? machine.requestStop()}
    }
    func guestDidStop(_ virtualMachine:VZVirtualMachine) {done()}
    func virtualMachine(_ virtualMachine:VZVirtualMachine,didStopWithError error:Error) {log(error.localizedDescription);done()}
    func done(){
        timer?.invalidate()
        channel.revoke()
        log("STOP")
        if test {exit(labOK ? 0:2)}
        finished?()
    }
}
