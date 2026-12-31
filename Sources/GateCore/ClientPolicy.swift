import Foundation

public enum ClientPolicy {
    public enum PairAction { case copy, pick }
    public static func pairAction(hasKey: Bool) -> PairAction { hasKey ? .pick : .copy }
    public static func finished(wasOnline: Bool, success: Bool) -> Bool { wasOnline && success }
    public enum Decision: Sendable { case launch, resume, refuse }
    public static func permits(_ name: String) -> Bool {
        let names = ["anthropic.com", "claude.ai", "claude.com", "claude.app",
                     "claudeusercontent.com", "claudemcpcontent.com", "hcaptcha.com"]
        return name == "challenges.cloudflare.com" ||
            names.contains { name == $0 || name.hasSuffix("." + $0) }
    }
    public static func decision(ownAlive: Bool, otherAlive: Bool, signed: Bool) -> Decision {
        guard signed && !otherAlive else { return .refuse }
        return ownAlive ? .resume : .launch
    }
}
