import Foundation
import Sparkle
import Testing
@testable import CC

struct AppUpdateControllerTests {
    @Test @MainActor func scheduledUpdateOffersReleaseNotesAndCanBeDeferred() throws {
        let updates = AppUpdateController()
        let notes = try #require(URL(string: "https://example.invalid/release"))
        var presented = 0
        var replies: [SPUUserUpdateChoice] = []
        updates.onNeedsAttention = { presented += 1 }
        updates.offerUpdate(version: "1.2.3", info: notes, informationOnly: false, userInitiated: false) {
            replies.append($0)
        }
        #expect(presented == 1)
        #expect(updates.status.summary == "1.2.3 available")
        #expect(updates.status.releaseNotes == notes)
        updates.later()
        updates.later()
        #expect(replies == [.dismiss])
        updates.dismissUpdateInstallation()
        #expect(updates.status.summary == nil)
        updates.offerUpdate(version: "2.0", info: nil, informationOnly: true, userInitiated: true) {
            replies.append($0)
        }
        #expect(presented == 1)
        #expect(updates.status.releaseNotes == nil)
        updates.install()
        #expect(replies == [.dismiss, .dismiss])
    }

    @Test @MainActor func downloadReportsProgressAndInstallAnswersSparkle() {
        let updates = AppUpdateController()
        updates.showDownloadInitiated(cancellation: {})
        #expect(updates.status == .downloading(fraction: nil))
        updates.showDownloadDidReceiveExpectedContentLength(200)
        updates.showDownloadDidReceiveData(ofLength: 50)
        #expect(updates.status == .downloading(fraction: 0.25))

        var presented = false
        updates.onNeedsAttention = { presented = true }
        updates.showDownloadDidStartExtractingUpdate()
        updates.showExtractionReceivedProgress(0.65)
        #expect(updates.status == .preparing(fraction: 0.65))
        #expect(updates.status.summary == "Preparing…")
        var choice: SPUUserUpdateChoice?
        updates.showReady(toInstallAndRelaunch: { choice = $0 })
        #expect(updates.status == .readyToInstall)
        #expect(presented)
        updates.install()
        #expect(choice == .install)
    }

    @Test @MainActor func aResultStaysReadableAfterSparkleEndsTheSession() {
        let updates = AppUpdateController()
        var acknowledged = false
        // Sparkle's own wording follows the system language; the app answers in its own.
        let upToDate = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "最新です"])
        updates.showUpdateNotFoundWithError(upToDate) { acknowledged = true }
        updates.dismissUpdateInstallation()
        #expect(acknowledged)
        #expect(updates.status == .message("You’re up to date.", isError: false))

        var cancelled = false
        updates.showUserInitiatedUpdateCheck(cancellation: { cancelled = true })
        #expect(updates.status == .checking)
        updates.cancel()
        updates.dismissUpdateInstallation()
        #expect(cancelled)
        #expect(updates.status == .idle)
    }
}
