import AppKit

@main
@MainActor
enum CCApplication {
    static let helpURL = URL(string: "https://github.com/hayashiii-ghub/cc#readme")!

    static func main() {
        let identifier = "work.hayashigoto.cc"
        guard let instance = SingleInstanceGuard(identifier: identifier) else {
            NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == identifier }?.activate(options: [])
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = FinderApplication()
        app.delegate = delegate
        withExtendedLifetime((instance, delegate)) { app.run() }
    }
}
