import Foundation
import Testing
@testable import CC

struct CCDeepLinkTests {
    @Test func routesOnlyFinderAndSettings() {
        let id = UUID()
        #expect(CCDeepLink(url: URL(string: "cc://folder")!) == .folder)
        #expect(CCDeepLink(url: URL(string: "cc://settings")!) == .settings)
        for value in [
            "cc://clipboard", "cc://item/\(id.uuidString)", "cc://settings/extra",
            "https://folder", "cc://unknown", "cc://item/not-an-id",
            "cc://folder?file=/tmp/example", "cc://clipboard/extra",
            "cc://user@folder", "cc://folder:123", "cc://settings#extra"
        ] {
            #expect(CCDeepLink(url: URL(string: value)!) == nil)
        }
    }

}
