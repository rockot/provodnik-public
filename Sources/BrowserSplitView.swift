import AppKit

final class BrowserSplitView: NSSplitView, NSSplitViewDelegate {
    private static let widthKey = "folderTreeWidth"
    private static let minimumTreeWidth: CGFloat = 150
    private static let minimumTableWidth: CGFloat = 325

    private let defaults: UserDefaults
    private var preferredWidth: CGFloat

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let saved = defaults.double(forKey: Self.widthKey)
        preferredWidth = saved.isFinite && saved >= Self.minimumTreeWidth ? saved : 215
        super.init(frame: NSRect(x: 0, y: 0, width: 1050, height: 500))
        isVertical = true
        dividerStyle = .thin
        delegate = self
        setAccessibilityIdentifier("folder-divider")
    }

    required init?(coder: NSCoder) { nil }

    private var maximumTreeWidth: CGFloat {
        max(Self.minimumTreeWidth, bounds.width - dividerThickness - Self.minimumTableWidth)
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat,
                   ofSubviewAt dividerIndex: Int) -> CGFloat {
        proposedMinimumPosition + Self.minimumTreeWidth
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat,
                   ofSubviewAt dividerIndex: Int) -> CGFloat {
        min(proposedMaximumPosition, maximumTreeWidth)
    }

    func splitView(_ splitView: NSSplitView, constrainSplitPosition proposedPosition: CGFloat,
                   ofSubviewAt dividerIndex: Int) -> CGFloat {
        let width = min(max(proposedPosition, Self.minimumTreeWidth), maximumTreeWidth)
        if width != preferredWidth {
            preferredWidth = width
            defaults.set(Double(width), forKey: Self.widthKey)
        }
        return width
    }

    func splitView(_ splitView: NSSplitView, effectiveRect proposedEffectiveRect: NSRect,
                   forDrawnRect drawnRect: NSRect, ofDividerAt dividerIndex: Int) -> NSRect {
        proposedEffectiveRect.union(drawnRect.insetBy(dx: -4, dy: 0))
    }

    func splitView(_ splitView: NSSplitView, resizeSubviewsWithOldSize oldSize: NSSize) {
        guard arrangedSubviews.count == 2, bounds.width >= Self.minimumTreeWidth + dividerThickness else { return }
        let width = min(preferredWidth, maximumTreeWidth)
        let tableOrigin = width + dividerThickness
        arrangedSubviews[0].frame = NSRect(x: 0, y: 0, width: width, height: bounds.height)
        arrangedSubviews[1].frame = NSRect(x: tableOrigin, y: 0, width: bounds.width - tableOrigin, height: bounds.height)
        window?.invalidateCursorRects(for: self)
    }
}
