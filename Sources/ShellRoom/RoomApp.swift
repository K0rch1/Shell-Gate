import AppKit
import Network
import Foundation
import GateCore
import Virtualization
import UniformTypeIdentifiers

@main enum RoomApp {
    @MainActor static func main(){
        signal(SIGPIPE,SIG_IGN)
        if CommandLine.arguments.dropFirst().first=="--watch-transport" {exit(GuardProcess.run())}
        let app=NSApplication.shared
        let owner=RoomWindow()
        #if WINDOW_TEST
        app.setActivationPolicy(.accessory)
        #else
        app.setActivationPolicy(.regular)
        #endif
        app.delegate=owner
        withExtendedLifetime(owner) {app.run()}
    }
}

@MainActor final class RoomWindow:NSObject,NSApplicationDelegate,NSWindowDelegate {
    private let window=NSWindow(contentRect:NSRect(x:0,y:0,width:960,height:650),
        styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
    private let display=VZVirtualMachineView()
    private let title=NSTextField(labelWithString:"")
    private let explanation=NSTextField(wrappingLabelWithString:"")
    private let status=NSTextField(labelWithString:"")
    private let lamp=NSImageView()
    private let figure=NSImageView()
    private let mainButton=NSButton()
    private let altButton=NSButton()
    private let meter=NSProgressIndicator()
    private let center=NSStackView()
    private let right=NSButton()
    private let journal=NSButton()
    private let stageLabel=NSTextField(labelWithString:"")
    private let hint=NSTextField(wrappingLabelWithString:"")
    private let steps=NSStackView()
    private var strips=[NSBox]()
    private let progress=NSProgressIndicator()
    private lazy var log:StartupLog = {
        #if WINDOW_TEST
        let folder=dir.appendingPathComponent("Diagnostics")
        #else
        let folder=ReportStore.standard
        #endif
        return StartupLog(store:ReportStore(folder))
    }()
    private var report:ReportWindow?
    private var pulse:Timer?
    private var generation=UUID()
    private var reboot=false
    private var waitingForStop=false
    private var closedOnce=false
    private var cycle:Int=0
    private var canRetryBoot=false
    private var bootDiskStamp:Int?
    private func diskStamp()->Int? {
        var st=stat()
        guard lstat(dir.appendingPathComponent("disk.raw").path,&st)==0,(st.st_mode&S_IFMT)==S_IFREG else{return nil}
        return st.st_mtimespec.tv_sec
    }
    private let monitor=NWPathMonitor()
    private var lastPath:NWPath?
    private var room:Room?
    private var lockFD:Int32 = -1
    private var quitting=false
    private var shown=false
    #if WINDOW_TEST
    private let dir=URL(fileURLWithPath:CommandLine.arguments[1])
    #else
    private let dir=Room.support.appendingPathComponent("ShellGateVM")
    #endif
    private func action(_ button:NSButton,_ label:String,_ sel:Selector){
        button.title=label
        button.target=self
        button.action=sel
        button.bezelStyle = .rounded
        button.isHidden=false
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        let menu=NSMenu()
        let parent=NSMenuItem()
        menu.addItem(parent)
        let app=NSMenu()
        parent.submenu=app
        app.addItem(withTitle:"О программе",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        app.addItem(.separator())
        app.addItem(withTitle:"Скрыть",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:"Закрыть окно",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        app.addItem(withTitle:"Завершить Shell Gate VM",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        NSApp.mainMenu=menu
        build()
        _=log
        pulse=Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickUI() }
        }
        window.center()
        #if WINDOW_TEST
        window.orderBack(nil)
        #else
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        #endif
        monitor.pathUpdateHandler={ [weak self] path in
            DispatchQueue.main.async {
                guard let self else {return}
                defer{ self.lastPath=path }
                if let old=self.lastPath,old != path,self.room?.ready==true,self.room?.wants==true {
                    self.room?.disconnect(GateError.changed.rawValue,issue:.networkChange)
                }
            }
        }
        monitor.start(queue:DispatchQueue(label:"shellroom.network"))
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(sleepNow),
            name:NSWorkspace.willSleepNotification,object:nil)
        #if WINDOW_TEST
        pair()
        if CommandLine.arguments.contains("--screens") {ScreenProbe.run(self,window)}
        else {WindowProbe.check(window,self)}
        #else
        if Room.pair.configured {prepare()} else {pair()}
        #endif
    }
    func build(){
        window.delegate=self
        window.title="Shell Gate VM"
        window.minSize=NSSize(width:690,height:510)
        window.isReleasedWhenClosed=false
        window.setFrameAutosaveName("ShellRoom")
        window.contentView=SetupBackground(frame:window.contentView!.bounds)
        let root=window.contentView!
        let bar=NSView()
        let line=NSBox()
        line.boxType = .separator
        let spacer=NSView()
        action(journal,"Журнал",#selector(openReport))
        journal.image=NSImage(systemSymbolName:"list.bullet.rectangle",accessibilityDescription:nil)
        journal.imagePosition = .imageLeading
        journal.toolTip="Открыть отчёт для агента"
        let controls=NSStackView(views:[lamp,status,spacer,journal,right])
        controls.spacing=10
        status.font = .systemFont(ofSize:13,weight:.medium)
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        for item in [bar,line,display,center,controls] {item.translatesAutoresizingMaskIntoConstraints=false}
        root.addSubview(bar)
        root.addSubview(line)
        root.addSubview(display)
        root.addSubview(center)
        bar.addSubview(controls)
        center.orientation = .vertical
        center.alignment = .centerX
        center.spacing=16
        figure.image=NSImage(systemSymbolName:"rectangle.inset.filled.and.person.filled",accessibilityDescription:nil)
        figure.symbolConfiguration=NSImage.SymbolConfiguration(pointSize:42,weight:.regular)
        figure.contentTintColor = .controlAccentColor
        title.font = .systemFont(ofSize:25,weight:.semibold)
        explanation.font = .systemFont(ofSize:15)
        explanation.alignment = .center
        explanation.maximumNumberOfLines=6
        explanation.textColor = .secondaryLabelColor
        meter.style = .spinning
        meter.controlSize = .regular
        meter.isDisplayedWhenStopped=false
        stageLabel.font = .monospacedDigitSystemFont(ofSize:13,weight:.medium)
        stageLabel.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize:13,weight:.medium)
        hint.textColor = .secondaryLabelColor
        hint.alignment = .center
        hint.maximumNumberOfLines=3
        hint.widthAnchor.constraint(equalToConstant:495).isActive=true
        steps.spacing=6
        for _ in 1...5 {
            let strip=NSBox()
            strip.boxType = .custom
            strip.cornerRadius=2.5
            strip.borderWidth=0
            strip.widthAnchor.constraint(equalToConstant:66).isActive=true
            strip.heightAnchor.constraint(equalToConstant:5).isActive=true
            steps.addArrangedSubview(strip)
            strips.append(strip)
        }
        progress.style = .bar
        progress.isIndeterminate=false
        progress.minValue=0
        progress.maxValue=100
        progress.widthAnchor.constraint(equalToConstant:350).isActive=true
        progress.isHidden=true
        let row=NSStackView(views:[mainButton,altButton])
        row.spacing=10
        mainButton.bezelColor = .controlAccentColor
        for el:NSView in [figure,stageLabel,steps,title,explanation,progress,meter,hint,row] { center.addArrangedSubview(el) }
        display.isHidden=true
        display.automaticallyReconfiguresDisplay=true
        display.capturesSystemKeys=false
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo:root.leadingAnchor),bar.trailingAnchor.constraint(equalTo:root.trailingAnchor),
            bar.topAnchor.constraint(equalTo:root.topAnchor),bar.heightAnchor.constraint(equalToConstant:48),
            controls.centerYAnchor.constraint(equalTo:bar.centerYAnchor),
            controls.leadingAnchor.constraint(equalTo:bar.leadingAnchor,constant:18),
            controls.trailingAnchor.constraint(equalTo:bar.trailingAnchor,constant:-16),
            line.topAnchor.constraint(equalTo:bar.bottomAnchor),line.widthAnchor.constraint(equalTo:bar.widthAnchor),
            line.leadingAnchor.constraint(equalTo:bar.leadingAnchor),
            center.centerXAnchor.constraint(equalTo:root.centerXAnchor),center.centerYAnchor.constraint(equalTo:root.centerYAnchor,constant:10),
            explanation.widthAnchor.constraint(equalToConstant:475),
            display.topAnchor.constraint(equalTo:line.bottomAnchor),display.bottomAnchor.constraint(equalTo:root.bottomAnchor),
            display.leadingAnchor.constraint(equalTo:root.leadingAnchor),display.trailingAnchor.constraint(equalTo:root.trailingAnchor)])
    }
    private func show(_ heading:String,_ detail:String,_ progress:Bool=true){
        center.isHidden=false
        display.isHidden=true
        mainButton.isHidden=true
        altButton.isHidden=true
        stageLabel.isHidden=true
        steps.isHidden=true
        self.progress.isHidden=true
        hint.isHidden=true
        title.stringValue=heading
        explanation.stringValue=detail
        if progress {meter.startAnimation(nil)} else {meter.stopAnimation(nil)}
    }
    private func bar(_ text:String,online:Bool=false) {
        status.stringValue=text
        lamp.image=NSImage(systemSymbolName:online ? "checkmark.shield.fill":"lock.fill",accessibilityDescription:text)
        lamp.contentTintColor=online ? .systemGreen:.secondaryLabelColor
        right.isHidden=true
    }
    private func pair(_ note:String="Для этого Mac нужен свой ключ. Скопируйте его и передайте владельцу сервера. Затем выберите полученный от него файл подключения."){
        log.move(.pairing)
        bar("Сеть закрыта")
        show("Первое подключение",note,false)
        action(mainButton,"Скопировать открытый ключ",#selector(copyKey))
        action(altButton,"Выбрать профиль…",#selector(pick))
    }
    @objc private func copyKey(){
        do {
            let key=try Room.pair.makeKey()
            let clipboard=NSPasteboard.general
            clipboard.clearContents()
            clipboard.setString(key,forType:.string)
            pair("Открытый ключ скопирован. Отправьте его владельцу сервера. Когда он подтвердит подключение, выберите полученный от него профиль.")
        } catch {pairFailure(.key)}
    }
    private func pairFailure(_ issue:Problem) {
        pair(issue.info.1)
        log.fail(issue)
        title.stringValue=issue.info.0
        footer(issue)
    }
    @objc private func pick(){
        #if !WINDOW_TEST
        guard FileManager.default.isReadableFile(atPath:Room.pair.key.path) else {pairFailure(.key);return}
        #endif
        let op=NSOpenPanel()
        op.allowedContentTypes=[.json]
        op.allowsMultipleSelection=false
        op.canChooseDirectories=false
        op.prompt="Выбрать"
        op.beginSheetModal(for:window){ [weak self] response in
            guard response == .OK,let url=op.url,let self else{return}
            do {
                let h=try FileHandle(forReadingFrom:url)
                defer {try? h.close()}
                let profile=try HostProfile.read(try h.read(upToCount:4097) ?? Data())
                let alert=NSAlert()
                alert.messageText="Сохранить профиль подключения?"
                alert.informativeText="Продолжайте, если получили этот файл от владельца сервера. Через этот узел пойдёт трафик рабочего окна."
                alert.addButton(withTitle:"Подключить")
                alert.addButton(withTitle:"Отмена")
                guard alert.runModal() == .alertFirstButtonReturn else {return}
                do {try Room.pair.save(profile)}
                catch {self.pairFailure(.save);return}
                self.prepare()
            } catch {self.pairFailure(.profile)}
        }
    }
    #if WINDOW_TEST
    func testStage(_ step:Stage) {
        switch step {
        case .boot:
            log.storage(free:15_000_000_000,new:true)
            stage(.verify)
            stage(.boot)
            log.mark(.diskActivity)
            paintClock()
        case .download:
            stage(.download)
            log.download(47)
            paintClock()
        case .offline:
            log.newAttempt()
            stage(.boot)
            canRetryBoot=true
            problem(.noGuest)
        case .stopped:openReport()
        default:break
        }
    }
    #endif
    @objc private func openReport(){
        if report==nil {report=ReportWindow(log:log)}
        report?.show(window)
    }
    private func footer(_ problem:Problem) {
        figure.image=NSImage(systemSymbolName:"exclamationmark.circle",accessibilityDescription:nil)
        figure.contentTintColor = .systemOrange
        stageLabel.isHidden=false
        stageLabel.stringValue="Код \(problem.rawValue)  ·  \(log.step.title)"
        hint.isHidden=false
        hint.stringValue=log.saved ? "Отчёт сохранён на Mac. Агент сможет прочитать его на месте." : "Откройте журнал и скопируйте отчёт. Запись на диск недоступна."
    }
    private func paintClock() {
        let stage=log.step
        guard !center.isHidden,log.problem==nil,stage.info.0>0,stage.limit != nil else{return}
        stageLabel.isHidden=false
        stageLabel.stringValue="Шаг \(stage.info.0) из 5    ·    "+StartupLog.clock(log.elapsed)
        hint.isHidden=false
        if stage == .download,let amount=log.watch.percent {
            progress.isHidden=false
            progress.doubleValue=Double(amount)
            title.stringValue="Загрузка Claude  ·  \(amount) %"
            hint.stringValue="Получено около \(Int(190.755868*Double(amount)/100)) из 191 МБ"
        } else if let mark=log.latestMark,[.boot,.packages,.desktop,.install].contains(stage) {
            hint.stringValue=mark.rawValue+(stage == .boot ? "  ·  Проверка до 05:00" : "")
        } else if stage == .verify,let free=log.space {
            hint.stringValue=String(format:"Свободно %.1f ГБ",Double(free)/1e9)
        } else if stage == .boot {
            hint.stringValue=log.attempt>1 ? "Повторная загрузка того же диска" : "Машина включена  ·  Предел ожидания 05:00"
        } else if let limit=stage.limit {
            hint.stringValue="Если этап не завершится за \(StartupLog.clock(limit)), появится подсказка."
        }
    }
    private func stage(_ step:Stage) {
        if log.step != step || log.problem != nil || center.isHidden {
            log.move(step)
            if step == .running {return}
            show(step.title,step.info.2,step != .download)
            let symbols=["doc.badge.gearshape","cpu","display","lock.shield","square.and.arrow.down"]
            let pos=step.info.0
            if pos>0 {
                figure.image=NSImage(systemSymbolName:symbols[pos-1],accessibilityDescription:nil)
                figure.contentTintColor = .controlAccentColor
                steps.isHidden=false
                for (i,line) in strips.enumerated(){
                    line.fillColor=i+1<pos ? .systemGreen:(i+1==pos ? .controlAccentColor:.quaternaryLabelColor)
                }
            }
        }
        paintClock()
    }
    private func tickUI(){
        cycle+=1
        if cycle%3==0,report?.panel.isVisible==true {report?.refresh()}
        guard !quitting,!waitingForStop else{return}
        if log.step == .boot,cycle%8==0,log.latestMark==nil,
           let stamp=diskStamp(),let start=bootDiskStamp,stamp != start {
            log.mark(.diskActivity)
        }
        if let issue=log.poll() {
            if let room {
                if room.ready && [.downloadSlow,.verifyTimeout].contains(issue) {
                    room.disconnect(issue.info.0,issue:issue)
                } else {room.halt(issue)}
            } else {
                generation=UUID()
                problem(issue)
            }
        }
        paintClock()
    }
    private func observe(_ mark:Milestone) {
        guard !quitting,let room,!room.halted,!room.quit else{return}
        log.mark(mark)
        // Console events are informational, never proof of network readiness.
        if !room.ready && log.problem==nil {
            if mark == .panic {room.halt(.panic);return}
            if mark == .mediaError {room.halt(.disk);return}
            if [.packages,.unpacked,.verified].contains(mark) && log.step != .desktop {stage(.packages)}
            if [.base,.metadata,.graphics,.secrets].contains(mark) {stage(.desktop)}
        }
        if mark == .installer && log.step == .download {stage(.install)}
        paintClock()
    }
    private func problem(_ issue:Problem) {
        log.fail(issue)
        bar("Сеть закрыта")
        show(issue.info.0,issue.info.1,false)
        footer(issue)
        if room?.ready==true && !waitingForStop {
            action(mainButton,"Подключиться",#selector(retry))
        } else if canRetryBoot && !waitingForStop {
            action(mainButton,"Повторить запуск",#selector(restart))
        } else {
            action(mainButton,"Закрыть",#selector(leave))
        }
        action(altButton,"Открыть журнал",#selector(openReport))
        if report?.panel.isVisible==true {report?.refresh()}
    }
    private func retryEarlyBoot(){
        guard let room,room.halted,!room.ready,!quitting,!waitingForStop else{return}
        waitingForStop=true
        reboot=true
        show("Повторяем запуск","Нет ответа от Debian. Ждём штатной остановки и один раз запустим тот же диск снова.")
        hint.isHidden=false
        hint.stringValue="Код V02  ·  Первый отчёт сохранён. Данные останутся на месте."
        room.stop()
        DispatchQueue.main.asyncAfter(deadline:.now()+30){ [weak self,weak room] in
            guard let self, let room, self.room===room,self.waitingForStop,!self.quitting else{return}
            self.reboot=false
            self.canRetryBoot=false
            self.problem(.shutdown)
        }
    }
    @objc private func restart() {
        guard !quitting,canRetryBoot,!waitingForStop else{return}
        if room==nil {log.newAttempt();prepare();return}
        guard let room,room.halted else{return}
        waitingForStop=true
        reboot=true
        show("Повторяем запуск","Ждём штатной остановки. Проекты и настройки сохраняются.")
        room.stop()
        DispatchQueue.main.asyncAfter(deadline:.now()+30){ [weak self,weak room] in
            guard let self, let room, self.room===room,self.waitingForStop,!self.quitting else{return}
            self.reboot=false
            self.canRetryBoot=false
            self.problem(.shutdown)
        }
    }
    func prepare(){
        guard !quitting,room==nil else{return}
        canRetryBoot=false
        shown=false
        log.online=false
        bar("Сеть закрыта")
        stage(.verify)
        let id=UUID()
        generation=id
        guard let seed=Bundle.main.url(forResource:"seed",withExtension:"iso"),
              let archive=Bundle.main.url(forResource:"base",withExtension:"tar.xz"),
              let rules=Bundle.main.url(forResource:"PortGuard",withExtension:"sb")
        else {problem(.files);return}
        let dir=self.dir
        DispatchQueue.global(qos:.userInitiated).async { [self] in
            var fd:Int32 = -1
            var fault=Problem.diskAccess
            do {
                try Workspace.prepare(dir)
                fd=try Workspace.lock(dir)
                let fresh = try !Workspace.existing(dir)
                let free=(try? FileManager.default.attributesOfFileSystem(forPath:dir.path)[.systemFreeSize] as? NSNumber)?.int64Value
                DispatchQueue.main.async { [self] in
                    if !quitting,generation==id {log.storage(free:free,new:fresh)}
                }
                if let free,!LaunchWatch.spaceOK(bytes:free,fresh:fresh) {
                    fault = .space
                    throw RoomError.installation
                }
                guard Asset.valid(seed,Hashes.seed),Asset.valid(rules,Hashes.rules) else{throw RoomError.badImage}
                if fresh {
                    guard Asset.valid(archive,Hashes.base) else {throw RoomError.badImage}
                    let proceed=DispatchQueue.main.sync { [self] in
                        guard !self.quitting,self.generation==id else{return false}
                        self.stage(.expand)
                        return true
                    }
                    guard proceed else{close(fd);return}
                    fault = .disk
                    try Workspace.unpack(dir,archive:archive)
                }
                let handle=fd
                DispatchQueue.main.async { [self] in
                    guard !self.quitting,self.generation==id else{close(handle);return}
                    self.lockFD=handle
                    self.bootDiskStamp=self.diskStamp()
                    self.stage(.createVM)
                    do {
                        let run=try Room(rules)
                        self.room=run
                        run.update={ [weak self,weak run] msg,detail in
                            guard let self,let run,self.room===run else{return}
                            self.render(msg,detail)
                        }
                        run.marker={ [weak self,weak run] item in
                            guard let self,let run,self.room===run else{return}
                            self.observe(item)
                        }
                        run.started={ [weak self,weak run] in
                            guard let self,let run,self.room===run,self.log.step == .createVM else{return}
                            self.stage(.boot)
                        }
                        run.finished={ [weak self,weak run] in
                            guard let self,let run,self.room===run else{return}
                            self.done()
                        }
                        try run.boot(dir,seed:seed)
                        self.display.virtualMachine=run.machine
                    } catch {
                        self.releaseRoom()
                        self.problem((error as? RoomError) == .blocked ? .isolation:.vmStart)
                    }
                }
            } catch {
                if fd>=0 {close(fd)}
                let issue:Problem
                switch error {
                case RoomError.busy:issue = .busy
                case RoomError.badImage:issue = .files
                default:issue=fault
                }
                DispatchQueue.main.async { [self] in
                    guard !quitting,generation==id else{return}
                    canRetryBoot = issue == .space || issue == .busy
                    problem(issue)
                }
            }
        }
    }
    func render(_ msg:String,_ detail:String){
        guard !quitting,let room,!waitingForStop else{return}
        #if WINDOW_TEST
        WindowProbe.log("STATE "+msg)
        #endif
        let up=room.channel.available
        log.online=up
        bar(up ? "Соединение проверено  ·  Германия":"Сеть закрыта",online:up)
        if up {action(right,"Отключить",#selector(disconnect))}
        if msg.hasPrefix("LOAD_"),let percent=Int(msg.dropFirst(5)),(0...100).contains(percent) {
            if percent==100 {stage(.install)}
            else {
                stage(.download)
                log.download(percent)
                paintClock()
            }
            return
        }
        switch msg {
        case "STARTING":
            if log.step == .createVM {stage(.boot)}
        case "PREPARING":
            if log.step != .desktop {stage(.packages)}
        case "CHECK":
            if !shown {stage(.check)} else {log.move(.check)}
        case "READY":
            if !shown && up {stage(.open)}
            else if !shown {stage(.check)}
        case "INSTALL","ERROR_DOWNLOAD":
            if up {stage(.download)}
        case "CLOSED","OPENING":stage(.open)
        case "RUNNING":
            guard up else{return}
            log.move(.running)
            log.persist()
            shown=true
            center.isHidden=true
            display.isHidden=false
            meter.stopAnimation(nil)
            window.makeFirstResponder(display)
        case "OFF":
            if let error=room.issue {
                log.fail(error)
                if error == .noGuest && log.attempt==1 && !shown && room.halted {
                    retryEarlyBoot()
                    return
                }
            } else {log.move(.offline)}
            if room.ready && shown && room.phase != "CLOSED" {
                let message=room.issue.map{$0.rawValue+"  ·  "+$0.info.0} ?? detail
                bar("Сеть закрыта  ·  "+message)
                action(right,"Подключиться",#selector(retry))
                return
            }
            shown=false
            if let issue=room.issue {
                canRetryBoot=room.halted
                problem(issue)
            } else {
                show("Сеть закрыта",detail,false)
                if room.ready {action(mainButton,"Подключиться",#selector(retry))}
                else {action(mainButton,"Закрыть",#selector(leave))}
            }
        default:break
        }
    }
    @objc func retry(){room?.connect()}
    @objc func disconnect(){room?.disconnect("Вы отключили соединение.",issue:nil)}
    @objc func sleepNow(){
        if room?.ready==true {room?.disconnect(GateError.asleep.rawValue,issue:.networkChange)}
    }
    @objc func leave(){NSApp.terminate(nil)}
    func windowShouldClose(_ sender:NSWindow)->Bool {leave();return false}
    private func replyOnce(){
        guard !closedOnce else{return}
        closedOnce=true
        NSApp.reply(toApplicationShouldTerminate:true)
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard !quitting else{return .terminateLater}
        quitting=true
        reboot=false
        generation=UUID()
        pulse?.invalidate()
        monitor.cancel()
        report?.panel.orderOut(nil)
        if log.problem==nil {log.move(.stopping)}
        guard let room,let vm=room.machine,vm.state != .stopped,vm.state != .error else{
            if log.problem==nil {log.move(.stopped)}
            return .terminateNow
        }
        bar("Сеть закрыта")
        show("Завершаем работу","Рабочая среда сохраняет данные на этом Mac.")
        room.stop()
        log.online=false
        DispatchQueue.main.asyncAfter(deadline:.now()+35){ [weak self,weak vm] in
            guard let self,self.quitting,!self.closedOnce else{return}
            self.log.fail(.shutdown)
            if let vm,vm.canStop {vm.stop { [weak self] _ in self?.replyOnce() }}
            else {self.replyOnce()}
        }
        return .terminateLater
    }
    private func releaseRoom() {
        display.virtualMachine=nil
        room=nil
        if lockFD >= 0 {close(lockFD);lockFD = -1}
    }
    func done(){
        let cause=room?.issue
        releaseRoom()
        log.online=false
        if quitting {
            #if WINDOW_TEST
            WindowProbe.log("PASS guest powered off")
            #endif
            if log.problem==nil {log.move(.stopped)}
            replyOnce()
            return
        }
        waitingForStop=false
        if reboot {
            reboot=false
            log.newAttempt()
            DispatchQueue.main.async { [weak self] in self?.prepare() }
        } else {
            canRetryBoot=true
            problem(log.problem ?? cause ?? .vmStopped)
        }
    }
}
