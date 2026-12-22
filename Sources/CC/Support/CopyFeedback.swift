import AppKit

@MainActor
final class CopyFeedback {
    enum Result {
        case success, failure

        var duration: Double { self == .success ? 0.36 : 0.28 }

        func frame(at progress: Double) -> Frame {
            guard progress > 0, progress < 1 else { return Frame() }
            func smooth(_ t: Double) -> Double {
                let u = min(1, max(0, t))
                return u * u * (3 - 2 * u)
            }
            switch self {
            case .success:
                let drop = min(1, max(0, (progress - 0.16) / 0.55))
                let dip = sin(.pi * max(0, (progress - 0.49) / 0.51))
                return Frame(y: 0.92 * dip * dip, paperY: -0.5 + 7.6 * drop * drop,
                             paperOpacity: smooth(progress / 0.15) * (1 - smooth((progress - 0.65) / 0.08)))
            case .failure:
                let damping = 1 - smooth((progress - 0.14) / 0.86)
                return Frame(x: -1.5 * sin(4 * .pi * progress) * damping)
            }
        }
    }

    struct Frame: Equatable {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var paperY: CGFloat = 0
        var paperOpacity: CGFloat = 0
    }

    private var playback: Task<Void, Never>?

    func stop() {
        playback?.cancel()
        playback = nil
    }

    func play(_ result: Result, on button: NSStatusBarButton?) {
        stop()
        guard let button else { return }
        let mark = MenuBarIcon.wordmark()
        playback = Task { [weak button] in
            let start = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled, let button {
                let t = (ProcessInfo.processInfo.systemUptime - start) / result.duration
                button.image = MenuBarIcon.templateImage(mark: mark, frame: result.frame(at: t))
                if t >= 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }
}
