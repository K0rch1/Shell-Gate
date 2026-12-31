import AppKit
import Network
import Foundation
import GateCore
import Virtualization
import UniformTypeIdentifiers

@main enum RoomApp {
    static func main(){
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

final class RoomWindow:NSObject,NSApplicationDelegate,NSWindowDelegate {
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
                    self.room?.disconnect(GateError.changed.rawValue)
                }
            }
        }
        monitor.start(queue:DispatchQueue(label:"shellroom.network"))
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(sleepNow),
            name:NSWorkspace.willSleepNotification,object:nil)
        #if WINDOW_TEST
        pair()
        WindowProbe.check(window,self)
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
        let root=window.contentView!
        let bar=NSView()
        let line=NSBox()
        line.boxType = .separator
        let spacer=NSView()
        let controls=NSStackView(views:[lamp,status,spacer,right])
        controls.spacing=9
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
        let row=NSStackView(views:[mainButton,altButton])
        row.spacing=10
        mainButton.bezelColor = .controlAccentColor
        for el:NSView in [figure,title,explanation,meter,row] { center.addArrangedSubview(el) }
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
        }catch{pair(error.localizedDescription)}
    }
    @objc private func pick(){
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
                try Room.pair.save(profile)
                self.prepare()
            } catch {self.pair(error.localizedDescription)}
        }
    }
    func prepare(){
        bar("Сеть закрыта")
        show("Проверяем файлы","При первом запуске подготовка диска займёт несколько минут. Оставьте окно открытым.")
        guard let seed=Bundle.main.url(forResource:"seed",withExtension:"iso"),
              let archive=Bundle.main.url(forResource:"base",withExtension:"tar.xz"),
              let rules=Bundle.main.url(forResource:"PortGuard",withExtension:"sb")
        else {failed(RoomError.badImage);return}
        let dir=self.dir
        DispatchQueue.global(qos:.userInitiated).async { [self] in
            var fd:Int32 = -1
            do {
                try Workspace.prepare(dir)
                fd=try Workspace.lock(dir)
                guard Asset.valid(seed,Hashes.seed),Asset.valid(rules,Hashes.rules) else{throw RoomError.badImage}
                if try !Workspace.existing(dir) {
                    guard Asset.valid(archive,Hashes.base) else {throw RoomError.badImage}
                    try Workspace.unpack(dir,archive:archive)
                }
                let handle=fd
                DispatchQueue.main.async { [self] in
                    guard !self.quitting else{close(handle);return}
                    self.lockFD=handle
                    do {
                        let run=try Room(rules)
                        self.room=run
                        run.update={ [weak self] in self?.render($0,$1) }
                        run.finished={ [weak self] in self?.done() }
                        try run.boot(dir,seed:seed)
                        self.display.virtualMachine=run.machine
                        self.show("Запускаем рабочую среду","При первой установке загрузка Debian может занять несколько минут. Прямого подключения к интернету у неё нет.")
                    } catch {self.failed(error)}
                }
            } catch {
                if fd>=0 {close(fd)}
                DispatchQueue.main.async {self.failed(error)}
            }
        }
    }
    func failed(_ error:Error){
        bar("Сеть закрыта")
        show("Запуск остановлен",error.localizedDescription,false)
        action(mainButton,"Закрыть",#selector(leave))
    }
    func render(_ msg:String,_ detail:String){
        guard !quitting,let room else{return}
        #if WINDOW_TEST
        WindowProbe.log("STATE "+msg)
        #endif
        let up=room.channel.available
        bar(up ? "Соединение проверено  ·  Германия":"Сеть закрыта",online:up)
        if up {action(right,"Отключить",#selector(disconnect))}
        if msg.hasPrefix("LOAD_"),let percent=Int(msg.dropFirst(5)),(0...100).contains(percent) {
            show("Загрузка Claude  ·  \(percent) %",percent==100 ? "Проверяем загруженный файл и устанавливаем клиент." : "Загружаем официальный клиент внутри рабочей среды. Это потребуется только при установке.")
            return
        }
        switch msg {
        case "PREPARING":show("Готовим рабочий стол","Устанавливаем проверенные компоненты. В следующий раз откроется сохранённый рабочий стол.")
        case "CHECK","READY":
            if !shown {show("Проверяем соединение","Ждём подтверждения сервера и адреса выхода.")}
            if up && !shown {show("Открываем Claude","Первая установка потребует загрузки официального клиента.")}
        case "INSTALL","ERROR_DOWNLOAD":show("Устанавливаем Claude","Клиент загружается с сайта разработчика. Оставьте это окно открытым.")
        case "CLOSED":show("Открываем Claude","Возвращаемся к работе.")
        case "OPENING":show("Открываем Claude","Войдите в свой аккаунт в этом окне. Для проектов используйте папку Projects.")
        case "RUNNING":
            guard up else{return}
            shown=true
            center.isHidden=true
            display.isHidden=false
            meter.stopAnimation(nil)
            window.makeFirstResponder(display)
        case "OFF":
            bar("Сеть закрыта  ·  "+detail)
            if room.ready {
                action(right,"Подключиться",#selector(retry))
                if !shown || room.phase=="CLOSED" {
                    shown=false
                    show("Сеть закрыта",detail,false)
                    right.isHidden=true
                    action(mainButton,"Подключиться",#selector(retry))
                }
            } else {
                show("Запуск остановлен",detail,false)
                action(mainButton,"Закрыть",#selector(leave))
            }
        default:break
        }
    }
    @objc func retry(){room?.connect()}
    @objc func disconnect(){room?.disconnect("Вы отключили соединение.")}
    @objc func sleepNow(){if room?.ready==true {room?.disconnect(GateError.asleep.rawValue)}}
    @objc func leave(){NSApp.terminate(nil)}
    func windowShouldClose(_ sender:NSWindow)->Bool {leave();return false}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if quitting {return .terminateLater}
        quitting=true
        monitor.cancel()
        guard let room,let vm=room.machine,vm.state != .stopped,vm.state != .error else{return .terminateNow}
        bar("Сеть закрыта")
        show("Завершаем работу","Рабочая среда сохраняет данные на этом Mac.")
        room.stop()
        DispatchQueue.main.asyncAfter(deadline:.now()+35){ [weak self] in
            guard let self,self.quitting,let vm=self.room?.machine,vm.canStop else{return}
            vm.stop { _ in NSApp.reply(toApplicationShouldTerminate:true) }
        }
        return .terminateLater
    }
    func done(){
        #if WINDOW_TEST
        if quitting {WindowProbe.log("PASS guest powered off")}
        #endif
        display.virtualMachine=nil
        room=nil
        if lockFD >= 0 {close(lockFD);lockFD = -1}
        if quitting {NSApp.reply(toApplicationShouldTerminate:true)}
        else {failed(RoomError.installation)}
    }
}
