import UIKit

// SwiftUI can lay out an entire paragraph even when only three lines are
// visible. Count it once, after observing an uninterrupted run from top to
// bottom at the same content coordinates. Never join equal text in two rows.
struct ScrollTextCoverage {
    private struct Partial {
        let owner: String
        let text: String
        let rect: CGRect
        var through: CGFloat
        var truncated: Bool
    }

    private var partials = [Partial]()

    mutating func observe(_ text: ResolvedTextBounds, frame: CGRect, delta: CGFloat,
                          visible: CGRect, truncated: Bool) -> (frame: CGRect, truncated: Bool)? {
        let strip = frame.intersection(visible)
        guard strip.height > 1, strip.width >= frame.width - 1 else { return nil }
        let rect = frame.offsetBy(dx: 0, dy: delta)
        let index = partials.firstIndex {
            $0.owner == text.componentInstanceId && $0.text == text.text &&
                abs($0.rect.minX - rect.minX) < 1 && abs($0.rect.minY - rect.minY) < 1 &&
                abs($0.rect.width - rect.width) < 1 && abs($0.rect.height - rect.height) < 1
        }
        if let index {
            guard strip.minY + delta <= partials[index].through + 1 else { return nil }
            partials[index].through = max(partials[index].through, strip.maxY + delta)
            partials[index].truncated = partials[index].truncated || truncated
            guard partials[index].through >= rect.maxY - 1 else { return nil }
            // This is the visible part in this observation. The preceding
            // lines have already been visible in one or more earlier frames.
            return (strip, partials.remove(at: index).truncated)
        }
        guard strip.minY <= frame.minY + 1 else { return nil }
        if strip.maxY >= frame.maxY - 1 { return (frame, truncated) }
        partials.append(Partial(owner: text.componentInstanceId, text: text.text, rect: rect,
                                through: strip.maxY + delta, truncated: truncated))
        return nil
    }
}

// A pinned bar stays attached to the viewport while its scroll view moves.
// Require the same component and an anchored control in both observations.
func pinnedHeader(in viewport: CGRect, initial: [ResolvedComponentInstanceBounds],
                  current: [ResolvedComponentInstanceBounds], initialControls: [ResolvedControlBounds],
                  controls: [ResolvedControlBounds]) -> ResolvedComponentInstanceBounds? {
    current.filter { item in
        let r = item.framePt
        guard !item.instanceId.isEmpty, abs(r.minY - viewport.minY) < 1,
              abs(r.minX - viewport.minX) < 1, abs(r.width - viewport.width) < 1,
              r.height > 1, r.height < viewport.height / 2 else { return false }
        guard initial.contains(where: {
            $0.instanceId == item.instanceId && abs($0.framePt.minY - r.minY) < 1 &&
                abs($0.framePt.minX - r.minX) < 1 && abs($0.framePt.width - r.width) < 1
        }) else { return false }
        return controls.contains { control in
            let id = control.componentInstanceId
            return (id == item.instanceId || id.hasPrefix(item.instanceId + "/")) &&
                initialControls.contains { $0.controlId == control.controlId && $0.componentInstanceId == id }
        }
    }.max { $0.framePt.height < $1.framePt.height }
}
