import AppKit

@MainActor
final class ShelfItemOpener {
    private let openURL: @MainActor (URL) async throws -> Void

    init(openURL: @escaping @MainActor (URL) async throws -> Void = { url in
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.promptsUserIfNeeded = true
        _ = try await NSWorkspace.shared.open(url, configuration: configuration)
    }) {
        self.openURL = openURL
    }

    func open(_ item: ShelfItem) async throws {
        guard item.kind != .text, let url = item.url else { return }
        try await openURL(url)
    }
}
