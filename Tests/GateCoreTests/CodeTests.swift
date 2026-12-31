import Foundation
import Testing
@testable import GateCore

@Suite("Запуск Code в окне")
struct CodeTests {
    @Test("Только отдельная команда входа получает правило для локального возврата")
    func callback() {
        let target = URL(fileURLWithPath:"/test path/claude")
        let base = "(version 1) (deny network*)"
        let prefs = URL(fileURLWithPath:"/test/preferences")
        let login = CodeSession(tool:target, port:43217, policy:base, config:prefs, purpose:.login)
        let standard = CodeSession(tool:target, port:43217, policy:base,config:prefs)
        #expect(Array(login.arguments.suffix(3)) == [target.path, "auth", "login"])
        #expect(login.arguments[3].hasPrefix(base))
        #expect(login.arguments[3].contains("(allow network-bind"))
        #expect(!login.arguments[3].contains("(allow network-outbound"))
        #expect(standard.arguments[3].hasPrefix(base))
        #expect(!standard.arguments[3].contains("allow network-bind"))
        for mode in [standard, login] {
            #expect(mode.arguments[3].contains("deny file-read* file-write*"))
            #expect(mode.arguments.contains { $0.hasPrefix("SGDIR=") && $0.hasSuffix("/ShellGate") })
        }
        #expect(!standard.arguments.contains("login"))
        #expect(!standard.arguments.contains("auth"))
    }
    @Test("Рабочая папка существует, локальна и отделена от файлов подключения")
    func workingFolder() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("Two words " + UUID().uuidString)
        let secrets = temp.appendingPathComponent("login")
        let project = temp.appendingPathComponent("Отдельный проект")
        defer { try? FileManager.default.removeItem(at:temp) }
        try FileManager.default.createDirectory(at:secrets, withIntermediateDirectories:true)
        try FileManager.default.createDirectory(at:project, withIntermediateDirectories:true)
        let text = project.appendingPathComponent("readme")
        try Data().write(to:text)
        let link = project.appendingPathComponent("shortcut")
        try FileManager.default.createSymbolicLink(at:link,withDestinationURL:secrets)
        for target in [temp, secrets, text, link, URL(fileURLWithPath:"/"), FileManager.default.homeDirectoryForCurrentUser,
                       temp.appendingPathComponent("missing")] {
            #expect(!CodeSession.validFolder(target, protected:secrets))
        }
        #expect(CodeSession.validFolder(project, protected:secrets))
    }
    @Test("Процесс запускается напрямую, без чужих параметров и токенов")
    func ownClient() {
        let tool = URL(fileURLWithPath:"/Applications/Test Path/Code")
        let plan = CodeSession(tool:tool, port:43217, policy:"(version 1)", config:URL(fileURLWithPath:"/test settings"))
        let args = plan.arguments
        #expect(plan.program == "/usr/bin/sandbox-exec")
        #expect(args.last == tool.path)
        #expect(args.contains("PORT=43217"))
        #expect(!args.contains("--no-sandbox"))
        #expect(args.count == 7)
        #expect(Array(args.prefix(3)) == ["-D","PORT=43217","-p"])
        #expect(args[3] == "(version 1)\n(deny file-read* file-write* (subpath (param \"SGDIR\")))")
        #expect(args[4] == "-D")
        #expect(args[5].hasPrefix("SGDIR="))
        #expect(args[6] == tool.path)
        #expect(!args.contains("-c"))
        #expect(!args.contains("--dangerously-skip-permissions"))
        for name in ["HTTP_PROXY","HTTPS_PROXY","https_proxy","http_proxy"] {
            #expect(plan.env[name] == "http://127.0.0.1:43217")
        }
        #expect(plan.env["CLAUDE_CONFIG_DIR"] == "/test settings")
        #expect(plan.env["ANTHROPIC_API_KEY"] == nil)
        #expect(plan.env["CLAUDE_CODE_OAUTH_TOKEN"] == nil)
        #expect(plan.env["SHELL"] == "/bin/zsh")
        #expect(plan.env["TERM"] == "xterm-256color")
    }
    @Test("Подлинная программа, остановка и восстановление")
    func phases() {
        #expect(CodeSession.status(isRunning:true,open:true,response:false) == .ready)
        #expect(CodeSession.status(isRunning:true,open:true,response:true) == .online)
        #expect(CodeSession.status(isRunning:true,open:false,response:true) == .offline)
        #expect(CodeSession.status(isRunning:false,open:true,response:true) == .ended)
        #expect(!CodeSession.verify(URL(fileURLWithPath:"/bin/sh")))
        #expect(!CodeSession.verify(URL(fileURLWithPath:"/nonexistent")))
    }
}
