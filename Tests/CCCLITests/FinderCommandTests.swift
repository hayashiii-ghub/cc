import CCCore
import Testing
@testable import CCCLI

@MainActor
struct FinderCommandTests {
    @Test func rejectsUnknownCommandsWithoutOpeningStorage() {
        for arguments in [["unknown", "list"], ["request", "id"], ["reply", "id"]] {
            #expect(throws: CCBoxError(code: "unknown_command", message: "Unknown command. Use cc-box --help.")) {
                try CCCLI.run(arguments)
            }
        }
    }

    @Test func rejectsAmbiguousCopies() {
        for arguments in [["add", "--text", "note", "--reply-to", "id"],
                          ["add", "file", "--stdin"], ["add", "--text", "note", "--to", "Unknown"],
                          ["add", "file", "--source", "codex"], ["add", "file", "--note", "old"], ["list", "History"]] {
            #expect(throws: CCBoxError.self) { try CCCLI.run(arguments) }
        }
    }
}
