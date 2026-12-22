public enum CCSource {
    public static func displayName(for source: String) -> String {
        switch source {
        case "codex": "Codex"
        case "claude": "Claude Code"
        case "antigravity": "Antigravity"
        case "grok": "Grok Build"
        default: source
        }
    }
}
