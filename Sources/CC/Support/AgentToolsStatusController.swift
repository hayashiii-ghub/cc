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

    let status: Status
    let cli: Status
    let codex: Status
    let claude: Status
    let antigravity: Status
    let grok: Status
    /// What stands in the way of setup, and where it is. The check's JSON has neither; `AgentToolsChecker` adds them.
    var blocker: String?
    var blockerPath: String?

    static let unknown = AgentToolsReport(
        status: .unknown, cli: .unknown, codex: .unknown, claude: .unknown, antigravity: .unknown,
        grok: .unknown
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
    }

    var canSetUp: Bool {
        [.notInstalled, .outdated].contains(status)
            && components.allSatisfy { [.upToDate, .notInstalled, .outdated].contains($0.status) }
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

    func install(clients: [String]? = nil, disconnect: Bool = false) -> Bool {
        if disconnect && clients == nil { return false }
        let arguments = clients.map { [disconnect ? "--disconnect" : "--setup"] + $0 } ?? []
        let process = AgentToolsProcess.make(appURL: appURL, homeURL: homeURL, arguments: arguments)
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
    @Published private(set) var workingClients: Set<String> = []
    var isInstalling: Bool { !workingClients.isEmpty }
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
    private let installer: @Sendable ([String]?, Bool) async -> Bool
    private var checkedVersion: String?
    private var task: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard,
        version: String? = nil,
        installer: (@Sendable ([String]?, Bool) async -> Bool)? = nil,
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
        self.installer = installer ?? { clients, disconnect in
            await Task.detached(priority: .userInitiated) {
                setup.install(clients: clients, disconnect: disconnect)
            }.value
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
        guard canSetUp else { return }
        change(nil)
    }

    func change(_ clients: [String]?, disconnect: Bool = false, completed: (() -> Void)? = nil) {
        guard task == nil, let report else { return }
        if let clients {
            let known = report.skills.filter { clients.contains($0.id) }
            guard !known.isEmpty, known.count == clients.count,
                  known.allSatisfy({ disconnect ? $0.canDisconnect : $0.canInstall }),
                  disconnect || report.command.canInstall else { return }
        } else if disconnect || !canSetUp { return }
        operationMessage = nil
        errorMessage = nil
        workingClients = Set(clients ?? report.skills.map(\.id))
        let installer = installer
        let checker = checker
        task = Task { [weak self] in
            let finished = await installer(clients, disconnect)
            let result = await checker()
            guard let self else { return }
            publish(result)
            let selected = result.skills.filter { clients?.contains($0.id) ?? true }
            let confirmed = clients == nil ? result.isConfigured :
                selected.allSatisfy { $0.status == (disconnect ? .notInstalled : .upToDate) }
                && (disconnect || result.cli == .upToDate)
            if finished && confirmed {
                let names = selected.map(\.name).joined(separator: ", ")
                operationMessage = disconnect ? "Disconnected \(names). Start a new session."
                    : "Connected \(names). Start a new session."
            } else {
                errorMessage = finished
                    ? "Setup finished, but the tools could not be confirmed."
                    : (disconnect ? "Couldn’t disconnect. Check the skill folder." : "Setup did not complete.")
            }
            workingClients.removeAll()
            task = nil
            if finished && confirmed { completed?() }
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
