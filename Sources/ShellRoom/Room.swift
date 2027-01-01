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
    var marker:((Milestone)->Void)?
    var event:((HostEvent)->Void)?
    private var coordinatedStop=false
    static var guestGiB:Int {ProcessInfo.processInfo.physicalMemory >= 14*1024*1024*1024 ? 5:3}
    static var capabilities:HostCheck {
        let gib:UInt64=1<<30
        let lo=Int((VZVirtualMachineConfiguration.minimumAllowedMemorySize+gib-1)/gib)
        let hi=Int(VZVirtualMachineConfiguration.maximumAllowedMemorySize/gib)
        let minCPU=VZVirtualMachineConfiguration.minimumAllowedCPUCount
        let maxCPU=VZVirtualMachineConfiguration.maximumAllowedCPUCount
        return HostCheck(supported:VZVirtualMachine.isSupported && hi>=lo && maxCPU>=minCPU && ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion:14,minorVersion:0,patchVersion:0)),cpus:minCPU...max(minCPU,maxCPU),ram:lo...max(lo,hi))
    }
    private var reader:BootReader?
    private(set) var issue:Problem?
    private(set) var halted=false
    private var completed=false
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
    func boot(_ folder:URL,seed:URL,linux:LinuxFiles?=nil) throws {
        let ram:UInt64 = test ? 2 : UInt64(Self.guestGiB)
        guard Self.capabilities.accepts(guestGiB:Int(ram)) else {throw RoomError.blocked}
        event?(linux == nil ? .efi:.direct)
        // VZ requires a real, writable descriptor. Foundation's nullDevice is a
        // sentinel and cannot be passed as a serial port endpoint.
        if !test {
            reader=BootReader(first:{ [weak self] in
                guard let self,!self.completed,!self.quit else{return}
                self.event?(.console)
            }) { [weak self] mark in
                self?.receive(mark)
            }
        }
        guard let sink = test ? FileHandle.standardOutput : reader?.endpoint,
              sink.fileDescriptor >= 0 else {throw RoomError.installation}
        let config=try Layout.make(folder,seed,output:sink,memory:ram,linux:linux)
        guard Layout.safe(config) else {throw RoomError.blocked}
        link.bootKey=try BootSecret(directory:folder)
        verified=true
        let vm=VZVirtualMachine(configuration:config)
        machine=vm
        vm.delegate=self
        try link.install(vm)
        log("BOOT_REQUEST")
        event?(.start)
        vm.start { [weak self] result in
            guard let self else {return}
            switch result {
            case .failure:
                self.issue = .vmStart
                self.log("START_ERROR")
                self.done()
            case .success:
                self.log("STARTED")
                self.event?(.active)
                self.signalTime = .now
                if !self.halted && !self.quit {self.started?()}
                self.timer = Timer.scheduledTimer(withTimeInterval:1,repeats:true){ [weak self] _ in self?.tick() }
                if self.quit && !self.coordinatedStop {self.stop()}
            }
        }
    }
    private(set) var diskFault:Milestone?
    func receive(_ mark:Milestone) {
        guard !quit,!halted,!completed else{return}
        if mark == .diskError || mark == .panicExt4 || mark == .panicRoot {
            diskFault=mark
            halt(.filesystem) // revoke before storing or rendering a fault
            return
        }
        marker?(mark)
    }
    func report(_ message:String) {
        guard !quit,!halted,!completed else{return}
        signalTime = .now
        guard phase != message else {return}
        if phase.isEmpty {event?(.first)}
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
        case "CLOSED":disconnect("Клиент закрыт.",issue:nil)
        case "ERROR_DOWNLOAD":
            if wants && pending==nil {disconnect("Не удалось загрузить клиент.",issue:.download)}
        case "ERROR_SETUP","ERROR_CLIENT","ERROR_DISPLAY","ERROR_KEYRING","ERROR_INSTALL","ERROR_CHECKSUM","INVALID":
            let issues:[String:Problem]=["ERROR_CLIENT":.client,"ERROR_DISPLAY":.graphics,
                "ERROR_KEYRING":.keyring,"ERROR_INSTALL":.install,"ERROR_CHECKSUM":.checksum]
            halt(issues[message] ?? .setup)
        default:break
        }
        if (message.hasPrefix("ERROR_") || message=="INVALID"),test {stop()}
        if wants { update?(message,"") }
    }
    func halt(_ problem:Problem) {
        guard !halted,!quit,!completed else{return}
        halted=true
        ready=false
        disconnect(problem.info.0,issue:problem)
        if test {stop()}
    }
    func tick(){
        guard !quit,!halted,!completed else {return}
        let age=ContinuousClock.now - signalTime
        if !ready && wants && phase.isEmpty && age >= .seconds(Stage.boot.limit ?? 300) {
            halt(.noGuest)
        } else if !ready && wants && !phase.isEmpty && age > .seconds(35) {
            halt(.signals)
        } else if ready,wants,age > .seconds(7) {
            disconnect("Среда перестала отвечать.",issue:.signals)
        } else if ready,wants,pending==nil,link.command != "OFFCHECK",!channel.available {
            disconnect("Связь прервалась.")
        }
    }
    func connect(_ command:String="GO") {
        guard !quit,!halted,!completed,verified,ready,pending==nil else{return}
        guard ContinuousClock.now - signalTime < .seconds(7) else {
            disconnect("Среда перестала отвечать.",issue:.signals)
            return
        }
        issue=nil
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
                    let problem:Problem
                    switch reason {
                    case .route,.forward:problem = .proof
                    case .key:problem = .key
                    case .host:problem = .server
                    case .isolation:problem = .isolation
                    default:problem = .connection
                    }
                    self.disconnect(reason.rawValue,issue:problem)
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
        } catch {disconnect("Настройки подключения недоступны.",issue:(error as? GateError) == .key ? .key:.profile);if test {stop()} }
    }
    var active:UUID?
    func disconnect(_ reason:String,issue:Problem? = .connection) {
        self.issue=issue
        pending=nil
        active=nil
        wants=false
        channel.revoke()
        link.command="HOLD"
        log("OFF "+reason)
        if !quit {update?("OFF",reason)}
    }
    func stop(coordinated:Bool=false){
        coordinatedStop=coordinated
        quit=true
        disconnect("Закрытие",issue:nil)
        link.command="STOP"
        if !coordinated,let machine,machine.canRequestStop {try? machine.requestStop()}
    }
    func guestDidStop(_ virtualMachine:VZVirtualMachine) {done()}
    func virtualMachine(_ virtualMachine:VZVirtualMachine,didStopWithError error:Error) {
        terminalError()
        done()
    }
    func terminalError(){
        guard !completed else{return}
        issue = .vmStopped
        event?(.stopError)
        log("VM_STOPPED")
    }
    func done(){
        guard !completed else{return}
        completed=true
        pending=nil
        active=nil
        wants=false
        timer?.invalidate()
        channel.revoke()
        log("STOP")
        if test {exit(labOK ? 0:2)}
        finished?()
    }
}
