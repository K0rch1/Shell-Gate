import AppKit
import Foundation
import GateCore
import GateUI
import Network
import UniformTypeIdentifiers

struct Install: Sendable {
    let checkProgram: URL
    let rules: String
    let executable: URL
    static var support: URL { FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0] }
    static var preferences: URL { support.appendingPathComponent("Shell Gate Code",isDirectory:true) }
    static var firstProject: URL { support.appendingPathComponent("Shell Gate Projects/Старт",isDirectory:true) }
    static func load() throws -> Self {
        guard let path = Bundle.main.url(forResource:"PortGuard", withExtension:"sb"),
              let rules = try? String(contentsOf:path, encoding:.utf8),
              let program = Bundle.main.executableURL else { throw GateError.isolation }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let options = [home.appendingPathComponent(".local/bin/claude"),
                        URL(fileURLWithPath:"/opt/homebrew/bin/claude"),
                        URL(fileURLWithPath:"/usr/local/bin/claude")]
        let cli = options.first { FileManager.default.isExecutableFile(atPath:$0.path) } ?? options[0]
        return Install(checkProgram:program, rules:rules, executable:cli.resolvingSymlinksInPath())
    }
    func validateClient() -> Bool { CodeSession.verify(executable) }
    func verify(_ bridge: LoopbackBridge) -> Bool {
        PortGuard.verify(program:checkProgram,port:bridge.port,policy:rules)
    }
}

@MainActor
final class Coordinator: ObservableObject {
    @Published var phase = ViewPhase.testing
    @Published var progress = 0
    @Published var note = "Проверяем правила для отдельного процесса."
    @Published var keyCopied = false
    @Published var tested = false
    @Published var paired = false
    private var channel: Channel?
    private var session: UUID?
    @Published var code: CodeHost?
    @Published var observedReply = false
    private var observation: Task<Void,Never>?
    private var switching = false
    private var purpose: CodeSession.Purpose = .project
    private var projectFile: URL { pairing.directory.appendingPathComponent("project.txt") }
    private var hasStarted = false
    private var operation: Task<Void,Never>?
    private let monitor = NWPathMonitor()
    private var path: String?
    private var subscriptions: [NSObjectProtocol] = []
    private let pairing = Pairing(directory: FileManager.default.urls(for:.applicationSupportDirectory, in:.userDomainMask)[0]
        .appendingPathComponent("ShellGate",isDirectory:true))

    func onOpen() {
        guard !hasStarted else { return }
        hasStarted = true
        // These observers outlive the window while the menu item is active.
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            subscriptions.append(NSWorkspace.shared.notificationCenter.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                MainActor.assumeIsolated { self?.sleep() }
            })
        }
        subscriptions.append(NotificationCenter.default.addObserver(forName:NSApplication.willTerminateNotification,
                                object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated { self?.disconnect(); self?.code?.end() }
        })
        monitor.pathUpdateHandler = { [weak self] p in
            let names = p.availableInterfaces.filter { p.usesInterfaceType($0.type) }.map(\.name).sorted()
            let description = "\(p.status)-\(names.joined(separator: ","))"
            Task { @MainActor in self?.pathChanged(description) }
        }
        monitor.start(queue:DispatchQueue(label:"local.shellgate.network"))
        paired = pairing.configured
        if paired { connect() } else { inspect() }
    }

    private func pathChanged(_ current: String) {
        let last = path
        path = current
        if let last, last != current, session != nil { block(.changed) }
    }

    func sleep() { if session != nil { block(.asleep) } }

    func primary() {
        switch phase {
        case .setup:
            if ClientPolicy.pairAction(hasKey:keyCopied) == .copy { copyKey() }
            else { importProfile() }
        case .problem, .off:
            if paired { connect() } else { inspect() }
        case .checking, .connected: disconnect()
        case .testing: break
        }
    }
    private func getChannel() throws -> Channel {
        if let channel { return channel }
        let result = try Channel(requireUI:true)
        channel = result
        return result
    }
    private func configureNote() {
        note = "Передайте открытый ключ тому, кто настраивает сервер. Затем выберите полученный файл."
    }
    func configure() {
        guard session == nil, code == nil else { return }
        phase = .setup
        progress = 0
        keyCopied = FileManager.default.fileExists(atPath:pairing.key.path)
        configureNote()
    }

    func inspect() {
        guard phase != .connected && phase != .checking else { return }
        phase = .testing
        progress = 0
        tested = false
        note = "Проверяем правила для отдельного процесса."
        operation = Task {
            do {
                let bridge = try getChannel().bridge
                let install = try Install.load()
                let safe = await Task.detached { install.verify(bridge) }.value
                guard !Task.isCancelled else { return }
                if !safe { throw GateError.isolation }
                tested = true
                if paired {
                    phase = .off
                    note = "Ограничение сокетов прошло проверку. Можно подключиться."
                } else { configure() }
            } catch { block(.isolation) }
        }
    }

    func copyKey() {
        do {
            let pub = try pairing.makeKey()
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(pub,forType:.string) else { throw GateError.key }
            keyCopied = true
            note = "Открытый ключ скопирован. Отправьте его тому, кто настраивает подключение."
        } catch { note = GateError.key.rawValue }
    }

    func importProfile() {
        guard tested else { inspect(); return }
        if !FileManager.default.fileExists(atPath:pairing.key.path) {
            note = "Сначала нажмите «Скопировать открытый ключ»."
            return
        }
        let chooser = NSOpenPanel()
        chooser.message = "Выберите файл подключения от администратора"
        chooser.allowedContentTypes = [.json]
        chooser.allowsMultipleSelection = false
        chooser.canChooseDirectories = false
        guard chooser.runModal() == .OK, let url = chooser.url else { return }
        do {
            let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 5000
            guard size < 4097 else { throw GateError.invalid }
            let profile = try HostProfile.read(Data(contentsOf:url))
            let confirm = NSAlert()
            confirm.messageText = "Подключаться к этому серверу?"
            confirm.informativeText = """
            \(profile.user)@\(profile.address) · порт \(profile.port)

            Используйте только файл из доверенного источника. Узел видит адреса назначений.

            При следующих запусках подключение начнётся автоматически. Прямой запуск и вход в браузере вне контроля Shell Gate. Claude недоступен пользователям в России по правилам Anthropic.
            """
            confirm.addButton(withTitle:"Сохранить и подключиться")
            confirm.addButton(withTitle:"Отмена")
            guard confirm.runModal() == .alertFirstButtonReturn else { return }
            try pairing.save(profile)
            paired = true
            connect()
        } catch { note = GateError.invalid.rawValue }
    }

    func disconnect() {
        channel?.revoke()
        session = nil
        operation?.cancel()
        operation = nil
        observation?.cancel()
        observedReply = false
        progress = 0
        phase = .off
        note = "Связь остановлена. После подключения проверьте результат последней задачи."
    }
    func block(_ why: GateError) {
        disconnect()
        phase = .problem
        note = why.rawValue
        if why == .isolation { tested = false }
        if why == .key || why == .invalid { paired = false }
        show()
    }
    func show() {
        NSApp.activate(ignoringOtherApps:true)
        NSApp.windows.first(where:{ $0.identifier?.rawValue == "gate" || $0.title == "Shell Gate" })?.makeKeyAndOrderFront(nil)
    }
    private func connect() {
        guard session == nil, !switching else { return }

        do {
            let active = try getChannel()
            let install = try Install.load()
            let conf = try pairing.load()
            let key = pairing.key
            let id = active.begin()
            session = id
            progress = 0
            phase = .checking
            note = "Проверяем доступность клиента и ограничения macOS."
            operation = Task { [weak self] in
                guard let self else { return }
                do {
                    let canIsolate = await Task.detached { install.verify(active.bridge) }.value
                    guard session == id else { return }
                    guard canIsolate else { throw GateError.isolation }
                    tested = true
                    progress = 1
                    let verified = await Task.detached { install.validateClient() }.value
                    guard session == id else { return }
                    guard verified else { throw GateError.client }
                    note = "Сверяем ключ и устанавливаем соединение."
                    try await Task.detached { [weak self] in
                        try active.attach(id, profile:conf,key:key) { [weak self] reason in
                            Task { @MainActor in
                                if self?.session == id { self?.block(reason) }
                            }
                        }
                    }.value
                    guard session == id else { return }
                    progress = 2
                    note = "Проверяем адрес сервера и выход в Германии."
                    try await Task.detached { try active.checkHTTPS(id, policy:install.rules) }.value
                    guard session == id else { return }
                    progress = 3
                    guard !switching else { throw GateError.stopped }
                    let decision = ClientPolicy.decision(ownAlive:code?.running == true,
                        otherAlive:code != nil && code?.running != true,signed:verified)
                    guard decision != .refuse else { throw GateError.stopped }
                    if let code, code.executable != install.executable { throw GateError.client }
                    let folder = try currentProject()
                    try active.authorize(id,proof:[.isolated,.pinned,.verified,.client])
                    guard active.available else { throw GateError.lost }
                    if decision == .launch {
                        let host = CodeHost(project:folder,executable:install.executable,purpose:purpose)
                        host.ended = { [weak self,weak host] status in
                            guard let self, let host, self.code === host else { return }
                            self.code = nil
                            self.disconnect()
                            if self.switching {
                                self.switching = false
                                self.connect()
                            } else if host.purpose == .login {
                                self.purpose = .project
                                if status == 0 { self.connect() } else { self.block(.signIn) }
                            } else if status == 0 {
                                NSApp.terminate(nil)
                            } else { self.block(.stopped) }
                        }
                        self.code = host
                        let plan = CodeSession(tool:install.executable,port:active.bridge.port,policy:install.rules,
                                               config:Install.preferences,purpose:purpose)
                        host.start(plan)
                    }
                    guard let host = code, host.running, active.available else { throw GateError.stopped }
                    phase = .connected
                    progress = 4
                    note = "Сервер готов. Окно Code открыто."
                    watch(id, active)
                    show()
                    host.terminal.window?.makeFirstResponder(host.terminal)
                } catch {
                    if session == id { block((error as? GateError) ?? .lost) }
                }
            }
        } catch { block((error as? GateError) ?? .invalid) }
    }
    private func watch(_ id: UUID, _ active: Channel) {
        observation?.cancel()
        observation = Task { [weak self] in
            while !Task.isCancelled, let self, self.session == id {
                switch CodeSession.status(isRunning:self.code?.running == true,open:active.available,
                                          response:active.bridge.hasResponse) {
                case .ended: self.block(.stopped); return
                case .offline: self.block(.lost); return
                case .online: self.observedReply = true; return
                case .ready: break
                }
                try? await Task.sleep(for:.seconds(1))
            }
        }
    }
    private func currentProject() throws -> URL {
        let manager = FileManager.default
        try manager.createDirectory(at:Install.preferences, withIntermediateDirectories:true,
                                    attributes:[.posixPermissions:0o700])
        let folder: URL
        if let saved = try? String(contentsOf:projectFile,encoding:.utf8), !saved.isEmpty {
            folder = URL(fileURLWithPath:saved,isDirectory:true).resolvingSymlinksInPath()
        } else {
            folder = Install.firstProject
            try manager.createDirectory(at:folder, withIntermediateDirectories:true,
                                        attributes:[.posixPermissions:0o700])
        }
        guard validProject(folder) else { throw GateError.project }
        return folder
    }
    private func validProject(_ folder:URL) -> Bool {
        CodeSession.validFolder(folder,protected:pairing.directory)
            && CodeSession.validFolder(folder,protected:Install.preferences)
    }
    func login() {
        guard !switching, let code, code.purpose == .project, code.running,
              phase == .connected else { return }
        let alert = NSAlert()
        alert.messageText = "Войти через Claude Code?"
        alert.informativeText = "Текущий сеанс завершится. Официальный клиент откроет браузер. Браузер работает вне Shell Gate. Использование Claude из России не поддерживается. Для входа нужен собственный аккаунт."
        alert.addButton(withTitle:"Продолжить")
        alert.addButton(withTitle:"Отмена")
        guard alert.runModal() == .alertFirstButtonReturn, self.code === code, code.running,
              phase == .connected, channel?.available == true else { return }
        disconnect()
        purpose = .login
        switching = true
        note = "Открываем вход в Claude."
        code.terminal.terminate()
    }
    func cancelLogin() {
        guard let code, code.purpose == .login, !switching else { return }
        disconnect()
        purpose = .project
        switching = true
        code.terminal.terminate()
    }
    func chooseProject() {
        guard !switching && phase != .checking && purpose == .project else { return }
        let panel = NSOpenPanel()
        panel.message = "Выберите папку, с которой будет работать Claude Code"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Открыть"
        guard panel.runModal() == .OK, let url = panel.url?.resolvingSymlinksInPath(),
              url.path != code?.project.path else { return }
        guard validProject(url) else {
            let alert = NSAlert()
            alert.messageText = "Нужна отдельная папка проекта"
            alert.informativeText = "Выберите папку с проектом, в которой нет файлов подключения."
            alert.runModal()
            return
        }
        if let code, code.running {
            let confirm = NSAlert()
            confirm.messageText = "Перейти в «\(url.lastPathComponent)»?"
            confirm.informativeText = "Текущий сеанс Code завершится. Незаконченная задача может прерваться."
            confirm.addButton(withTitle:"Сменить папку")
            confirm.addButton(withTitle:"Отмена")
            guard confirm.runModal() == .alertFirstButtonReturn else { return }
        }
        do { try Data(url.path.utf8).write(to:projectFile, options:.atomic) }
        catch { block(.project); return }
        disconnect()
        if let code, code.running {
            switching = true
            note = "Завершаем сеанс перед сменой папки."
            code.terminal.terminate()
        } else {
            code = nil
            connect()
        }
    }
    func quit() {
        disconnect()
        code?.end()
        NSApp.terminate(nil)
    }
    func help() {
        let alert = NSAlert()
        alert.messageText = "Claude Code в Shell Gate"
        alert.informativeText = """
        Здесь работает официальный Claude Code. Выберите тему стрелками и нажмите Return. Для смены проекта нажмите на папку вверху окна. Команду запуска вводить не нужно.

        «Сервер готов» означает, что совпал ключ сервера и через него подтверждены ожидаемый адрес и страна DE. Для этого каждые 40 секунд запрашивается api.country.is. «Есть обмен» показывает передачу данных в обе стороны, но не подтверждает ответ модели.

        Когда связь оборвалась, восстановите её кнопкой и проверьте результат перед повтором. Открытие внешнего браузера, запуск вне Shell Gate и системные службы не контролируются.

        Правила Anthropic учитывают физическое местоположение. В России сервис не поддерживается.
        """
        alert.runModal()
    }
}
