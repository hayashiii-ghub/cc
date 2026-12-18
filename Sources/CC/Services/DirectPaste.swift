import AppKit
import Carbon.HIToolbox

@MainActor
final class DirectPaste {
    private var target: NSRunningApplication?
    private var pending: Task<Void, Never>?

    func rememberTarget() {
        pending?.cancel()
        guard let app = NSWorkspace.shared.frontmostApplication, app != .current else {
            target = nil
            return
        }
        target = app
    }

    var destination: String? {
        guard let target, !target.isTerminated, AXIsProcessTrusted(),
              target == NSWorkspace.shared.frontmostApplication else { return nil }
        return target.localizedName
    }

    func pasteIfAvailable(board: NSPasteboard, close: () -> Void) -> Bool {
        guard board === NSPasteboard.general, destination != nil, let target else { return false }
        let change = board.changeCount
        close()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(100))
            // After dismissing a nonactivating panel, never send a keystroke
            // if focus or the pasted content changed during the transition.
            guard !Task.isCancelled, !target.isTerminated, board.changeCount == change,
                  NSWorkspace.shared.frontmostApplication == target,
                  let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else { return }
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.postToPid(target.processIdentifier)
            up.postToPid(target.processIdentifier)
        }
        return true
    }
}
