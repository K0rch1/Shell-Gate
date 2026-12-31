import Foundation

/// Terminal host for the user's original, signed CLI. No command interpreter or API credentials.
public struct CodeSession: Sendable {
    public enum Purpose: Sendable { case project, login }
    public enum Status: Sendable { case ended, offline, ready, online }
    public let program = "/usr/bin/sandbox-exec"
    public let arguments: [String]
    public let env: [String:String]

    public static func validFolder(_ url: URL, protected folder: URL) -> Bool {
        guard url.isFileURL else { return false }
        let path = url.standardizedFileURL.resolvingSymlinksInPath()
        let secure = folder.standardizedFileURL.resolvingSymlinksInPath().path
        let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path
        guard path.path != "/", path.path != home, path.path != secure,
              !(path.path + "/").hasPrefix(secure + "/"),
              !secure.hasPrefix(path.path + "/"),
              (try? path.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true,
              FileManager.default.isReadableFile(atPath:path.path) else { return false }
        return true
    }
    public static func verify(_ executable: URL) -> Bool {
        let req = #"anchor apple generic and identifier "com.anthropic.claude-code" and certificate leaf[subject.OU] = "Q6L2SF6YDW" and notarized"#
        return executable.isFileURL && FileManager.default.isExecutableFile(atPath:executable.path) &&
            Runner.bounded("/usr/bin/codesign",["--verify","--strict","-R="+req,executable.path],seconds:25)
    }

    public static func status(isRunning: Bool, open: Bool, response: Bool) -> Status {
        guard isRunning else { return .ended }
        guard open else { return .offline }
        return response ? .online : .ready
    }
    public init(tool: URL, port: UInt16, policy: String, config: URL, purpose: Purpose = .project) {
        // The optional return socket is for this exact vendor subcommand only.
        // Never add a listener exception to a session that can run project commands.
        let login = purpose == .login
        let callback = """
        (allow network-bind (local tcp "localhost:*"))
        (allow network-inbound (local tcp "localhost:*"))
        """
        let protection = """
        (deny file-read* file-write* (subpath (param "SGDIR")))
        """
        let rules = policy + "\n" + protection + (login ? "\n" + callback : "")
        let vault = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("ShellGate",isDirectory:true).resolvingSymlinksInPath()
        var args = PortGuard.arguments(port:port,policy:rules,tool:tool,args:login ? ["auth","login"] : [])
        args.insert(contentsOf:["-D","SGDIR=" + vault.path],at:4)
        arguments = args
        let proxy = "http://127.0.0.1:\(port)"
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var e = ["PATH":"\(home)/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin",
                 "HOME":home,"USER":NSUserName(),"SHELL":"/bin/zsh","LOGNAME":NSUserName(),
                 "TMPDIR":NSTemporaryDirectory(),"LANG":"en_US.UTF-8","TERM":"xterm-256color",
                 "COLORTERM":"truecolor","TERM_PROGRAM":"ShellGate","CLAUDE_CONFIG_DIR":config.path]
        for name in ["http_proxy","https_proxy","HTTP_PROXY","HTTPS_PROXY"] { e[name] = proxy }
        for name in ["no_proxy","NO_PROXY"] { e[name] = "localhost,127.0.0.1,::1,.local" }
        env = e
    }
}
