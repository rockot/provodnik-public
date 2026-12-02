import AppKit

// A synthetic dragging session for window tests and the packaged smoke check.
final class DropInfo: NSObject, NSDraggingInfo {
    let draggingDestinationWindow: NSWindow?
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSourceOperationMask: NSDragOperation = [.copy, .move, .link, .generic]
    var draggingLocation = NSPoint.zero
    let draggedImageLocation = NSPoint.zero
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    let draggingSequenceNumber = 1
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 0
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }
    func resetSpringLoading() {}
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions,
                                for view: NSView?, classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    convenience init(window: NSWindow?, file: URL) {
        self.init(window: window, files: [file])
    }

    convenience init(window: NSWindow?, files: [URL]) {
        self.init(window: window, writers: files.map { $0 as NSURL })
    }

    init(window: NSWindow?, writers: [NSPasteboardWriting]) {
        draggingDestinationWindow = window
        super.init()
        draggingPasteboard.writeObjects(writers)
    }
}
