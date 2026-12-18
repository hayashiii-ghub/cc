import Testing
@testable import CC

struct FormattingTests {
    @Test(arguments: [".", ".."])
    func replacesSpecialDirectorySegmentsWithTheFallbackName(input: String) {
        #expect(input.sanitizedFileName(defaultName: "Item") == "Item")
    }

    @Test func sanitizesSeparatorsInAnExportName() {
        #expect("Draft:1/2".sanitizedFileName(defaultName: "Text") == "Draft 1 2")
    }
}
