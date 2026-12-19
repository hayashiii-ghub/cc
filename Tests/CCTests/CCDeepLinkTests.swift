import Foundation
import Testing
@testable import CC

struct CCDeepLinkTests {
    @Test func routesOnlyFinderAndSettings() {
        let id = UUID()
        #expect(CCDeepLink(url: URL(string: "cc://shelf")!) == .folder)
        #expect(CCDeepLink(url: URL(string: "cc://settings")!) == .settings)
        for value in [
            "cc://clipboard", "cc://item/\(id.uuidString)", "cc://settings/extra",
            "https://shelf", "cc://unknown", "cc://item/not-an-id",
            "cc://shelf?file=/tmp/example", "cc://clipboard/extra",
            "cc://user@shelf", "cc://shelf:123", "cc://settings#extra"
        ] {
            #expect(CCDeepLink(url: URL(string: value)!) == nil)
        }
    }

}
