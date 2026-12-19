import CCCore
import Combine
import Foundation

struct AgentToolsReport: Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable {
        case upToDate = "up-to-date"
        case notInstalled = "not-installed"
        case outdated
        case userModified = "user-modified"
        case blocked
        case unknown
    }

    enum LegacyCLI: String, Codable, Sendable {
        case absent, managed, unrelated, unknown
    }

    let status: Status
    let cli: Status
    let codex: Status
    let claude: Status
    let antigravity: Status
    let grok: Status
    let legacyCLI: LegacyCLI
    /// What stands in the way of setup, and where it is. The check's JSON has neither; `AgentToolsChecker` adds them.
    var blocker: String?
    var blockerPath: String?

    enum CodingKeys: String, CodingKey {
        case status, cli, codex, claude, antigravity, grok, blocker, blockerPath
        case legacyCLI = "legacy_cli"
    }

    static let unknown = AgentToolsReport(
        status: .unknown, cli: .unknown, codex: .unknown, claude: .unknown, antigravity: .unknown,
        grok: .unknown, legacyCLI: .unknown
    )

    struct Component: Identifiable, Sendable {
        let id: String
        let status: Status
        var name: String { CCSource.displayName(for: id) }
    }

    var skills: [Component] {
        [Component(id: "codex", status: codex), Component(id: "claude", status: claude),
         Component(id: "grok", status: grok), Component(id: "antigravity", status: antigravity)]
    }

    var command: Component { Component(id: "cc-box", status: cli) }
    var components: [Component] { skills + [command] }

    var isConfigured: Bool {
        status == .upToDate && components.allSatisfy { $0.status == .upToDate }
            && (legacyCLI == .absent || legacyCLI == .unrelated)
    }

    var canSetUp: Bool {
        [.notInstalled, .outdated].contains(status)
            && components.allSatisfy { [.upToDate, .notInstalled, .outdated].contains($0.status) }
            && legacyCLI != .unknown
    }

    // The installer always handles the full set. Only offer a row action when that row is the sole change.
    var singleChange: Component? {
        guard canSetUp, legacyCLI != .managed else { return nil }
        let pending = components.filter { $0.status != .upToDate }
        return pending.count == 1 ? pending.first : nil
    }

    var needsUpdate: Bool { status == .outdated && singleChange?.status != .notInstalled }

    var message: String {
        switch status {
        case .upToDate: isConfigured ? "AI tools are configured." : "AI tool status needs another check."
        case .notInstalled: "AI tools are not set up."
        case .outdated: needsUpdate ? "AI tools need an update." : "AI tools are not set up."
        case .userModified: "A skill was edited. Review your changes before setup."
        case .blocked: "Existing files or links need review before setup."
        case .unknown: "Couldn’t check AI tools."
        }
    }

    var menuNotice: String? {
        guard canSetUp else { return nil }
        return needsUpdate ? "Update AI Tools" : "Set Up AI Tools"
    }
}

private enum AgentToolsProcess {
    static func make(appURL: URL, homeURL: URL, arguments: [String]) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [
            appURL.appendingPathComponent("Contents/Resources/install_agent_tools.sh").path
        ] + arguments
        // The bundled installer owns destination checks and rollback. Shell startup files,
        // exported functions, and a caller's PATH must not influence its work.
        process.environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "CC_INSTALL_APP": appURL.path,
            "CC_INSTALL_HOME": homeURL.path
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }
}

struct AgentToolsChecker: Sendable {
    let appURL: URL
    let homeURL: URL

    func check() -> AgentToolsReport {
        let process = AgentToolsProcess.make(appURL: appURL, homeURL: homeURL, arguments: ["--check"])
        let output = Pipe()
        process.standardOutput = output
        do {
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationReason == .exit, process.terminationStatus == 0 else { return .unknown }
            var report = try JSONDecoder().decode(AgentToolsReport.self, from: data)
            if report.status == .blocked || report.status == .userModified, let diagnostic = planDiagnostic() {
                (report.blocker, report.blockerPath) = Self.blocker(from: diagnostic)
            }
            return report
        } catch {
            return .unknown
        }
    }

    /// The installer explains a refusal only when asked for its plan, which changes nothing either.
    private func planDiagnostic() -> String? {
        let process = AgentToolsProcess.make(appURL: appURL, homeURL: homeURL, arguments: ["--print-plan"])
        let errors = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        guard (try? process.run()) != nil else { return nil }
        let data = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
            .split(whereSeparator: \.isNewline).last.map(String.init)
    }

    /// Turns "Preserving an unrelated CLI symlink: /path" into a sentence and the path to reveal.
    static func blocker(from diagnostic: String) -> (text: String, path: String?) {
        let prefix = "Preserving "
        guard diagnostic.hasPrefix(prefix), let separator = diagnostic.range(of: ": /", options: .backwards) else {
            return (diagnostic, nil)
        }
        let what = diagnostic[diagnostic.index(diagnostic.startIndex, offsetBy: prefix.count)..<separator.lowerBound]
        let path = String(diagnostic[diagnostic.index(separator.lowerBound, offsetBy: 2)...])
        var text = "Blocked by \(what): \((path as NSString).abbreviatingWithTildeInPath)"
        // A link into another copy of the app is the usual cause, and that copy is where to set up from.
        if let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: path),
           let app = destination.range(of: ".app/") {
            text += ", which belongs to \(destination[..<app.lowerBound]).app"
        }
        return (text, path)
    }
}

struct AgentToolsInstaller: Sendable {
    let appURL: URL
    let homeURL: URL

    func install() -> Bool {
        let process = AgentToolsProcess.make(appURL: appURL, homeURL: homeURL, arguments: [])
        process.standardOutput = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationReason == .exit && process.terminationStatus == 0
        } catch {
            return false
        }
    }
}

@MainActor
final class AgentToolsStatusController: ObservableObject {
    @Published private(set) var report: AgentToolsReport?
    @Published private(set) var isChecking = false
    @Published private(set) var isInstalling = false
    @Published private(set) var operationMessage: String?
    @Published private(set) var errorMessage: String?

    private struct CachedCheck: Codable {
        let version: String
        let report: AgentToolsReport
    }

    private static let cacheKey = "agentToolsLastCheck"
    private let defaults: UserDefaults
    private let version: String
    private let checker: @Sendable () async -> AgentToolsReport
    private let installer: @Sendable () async -> Bool
    private var checkedVersion: String?
    private var task: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard,
        version: String? = nil,
        installer: (@Sendable () async -> Bool)? = nil,
        checker: (@Sendable () async -> AgentToolsReport)? = nil
    ) {
        self.defaults = defaults
        let bundle = Bundle.main
        self.version = version ?? [
            bundle.bundleURL.path, "cc-box",
            bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
            bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        ].joined(separator: "|")
        let appURL = bundle.bundleURL
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        let service = AgentToolsChecker(appURL: appURL, homeURL: homeURL)
        let setup = AgentToolsInstaller(appURL: appURL, homeURL: homeURL)
        self.checker = checker ?? {
            await Task.detached(priority: .utility) { service.check() }.value
        }
        self.installer = installer ?? {
            await Task.detached(priority: .userInitiated) { setup.install() }.value
        }
        if let data = defaults.data(forKey: Self.cacheKey),
           let cached = try? JSONDecoder().decode(CachedCheck.self, from: data),
           cached.version == self.version,
           cached.report.status != .unknown {
            report = cached.report
            checkedVersion = cached.version
        }
    }

    var isWorking: Bool { isChecking || isInstalling }
    var canSetUp: Bool { !isWorking && report?.canSetUp == true }
    var setupTitle: String { report?.needsUpdate == true ? "Update" : "Set Up" }
    var needsAttention: Bool { errorMessage != nil || report?.isConfigured == false }

    var message: String {
        if isInstalling { return "Configuring AI tools…" }
        if isChecking { return "Checking AI tools…" }
        return (report ?? .unknown).message
    }

    func checkAfterVersionChange() {
        guard checkedVersion != version else { return }
        refresh()
    }

    func refresh() {
        guard task == nil else { return }
        operationMessage = nil
        errorMessage = nil
        isChecking = true
        let checker = checker
        task = Task { [weak self] in
            let result = await checker()
            guard let self else { return }
            publish(result)
            isChecking = false
            task = nil
        }
    }

    func setUp() {
        guard task == nil, canSetUp else { return }
        operationMessage = nil
        errorMessage = nil
        isInstalling = true
        let installer = installer
        let checker = checker
        task = Task { [weak self] in
            let finished = await installer()
            let result = await checker()
            guard let self else { return }
            publish(result)
            if finished && result.isConfigured {
                operationMessage = "AI tools are configured for \(result.skills.map(\.name).joined(separator: ", ")). Start a new assistant session."
            } else {
                errorMessage = finished
                    ? "Setup finished, but the tools could not be confirmed."
                    : "Setup did not complete."
            }
            isInstalling = false
            task = nil
        }
    }

    private func publish(_ result: AgentToolsReport) {
        report = result
        if result.status != .unknown {
            checkedVersion = version
            if let data = try? JSONEncoder().encode(CachedCheck(version: version, report: result)) {
                defaults.set(data, forKey: Self.cacheKey)
            }
        } else {
            checkedVersion = nil
            defaults.removeObject(forKey: Self.cacheKey)
        }
    }
}
