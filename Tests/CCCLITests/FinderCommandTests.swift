import CCCore
import Testing
@testable import CCCLI

@MainActor
struct FinderCommandTests {
    @Test func rejectsRemovedCommandsWithoutOpeningStorage() {
        for arguments in [["shelf", "list"], ["request", "id"], ["reply", "id"]] {
            #expect(throws: CCBoxError(code: "unknown_command", message: "Unknown command. Use cc-box --help.")) {
                try CCCLI.run(arguments)
            }
        }
    }

    @Test func rejectsAmbiguousCopies() {
        for arguments in [["add", "--text", "note", "--reply-to", "id"],
                          ["add", "file", "--stdin"], ["add", "--text", "note", "--to", "Unknown"],
                          ["add", "file", "--source", ""], ["list", "History"]] {
            #expect(throws: CCBoxError.self) { try CCCLI.run(arguments) }
        }
    }
}
