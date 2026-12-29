import Foundation
import CoreGraphics

/// Decide only after Control Center has reported several consistent frames.
/// All coordinates are in the same global AppKit coordinate system.
struct CollapseLayout {
    struct Sample {
        var screen: CGRect
        var notchRight: CGFloat?
        var trigger: CGRect
        var spacer: CGRect?

        var reachable: Bool {
            let left = max(screen.minX, notchRight ?? screen.minX)
            return trigger.width > 1 && trigger.height > 1 &&
                trigger.minX >= left && trigger.maxX <= screen.maxX + 1
        }

        var distance: CGFloat { screen.maxX - trigger.minX }

        var spacerOnLeft: Bool {
            guard let spacer, spacer.width > 0, spacer.height > 0 else { return false }
            let gap = trigger.minX - spacer.maxX
            return spacer.minX < trigger.minX && gap >= -1 && gap <= 24 &&
                abs(trigger.midY - spacer.midY) < 6
        }
    }

    enum Phase { case locating, placing, checking }
    enum Step: Equatable { case wait, insert, expand, commit, retry }
    private(set) var phase: Phase = .locating
    private var ticks = 0
    private var stable = 0
    private var previous: Sample?

    mutating func read(_ sample: Sample?) -> Step {
        ticks += 1
        defer { previous = sample }
        let valid = sample?.reachable == true &&
            (phase != .placing || sample?.spacerOnLeft == true)
        if valid, let sample {
            if let previous, previous.trigger == sample.trigger, previous.screen == sample.screen,
               phase != .placing || previous.spacer == sample.spacer {
                stable += 1
            } else { stable = 1 }
        } else { stable = 0 }
        switch phase {
        case .locating where stable >= 2:
            phase = .placing
            ticks = 0
            stable = 0
            return .insert
        case .placing where stable >= 3 && ticks >= 4:
            phase = .checking
            ticks = 0
            stable = 0
            return .expand
        case .checking where ticks >= 8 && stable >= 4:
            return .commit
        default:
            return ticks >= 14 ? .retry : .wait
        }
    }
}
