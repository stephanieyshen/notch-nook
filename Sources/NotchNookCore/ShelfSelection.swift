import CoreGraphics
import Foundation

/// Picking several shelf files at once: toggling, a dragged box, and what a drag carries.
public enum ShelfSelection {
    /// Click on an item's circle (or ⌘-click): in if it was out, out if it was in.
    public static func toggling<T: Hashable>(_ item: T, in selection: Set<T>) -> Set<T> {
        selection.contains(item) ? selection.subtracting([item]) : selection.union([item])
    }

    /// The items whose frames the dragged box touches. A box with no size selects nothing.
    public static func inBox<T: Hashable>(from start: CGPoint, to end: CGPoint, frames: [T: CGRect]) -> Set<T> {
        let box = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                         width: abs(end.x - start.x), height: abs(end.y - start.y))
        guard box.width > 0 || box.height > 0 else { return [] }
        return Set(frames.filter { $0.value.intersects(box) }.keys)
    }

    /// Dragging a selected item carries the whole selection, in shelf order; dragging an
    /// unselected one carries just that one.
    public static func dragged<T: Hashable>(_ item: T, selection: Set<T>, order: [T]) -> [T] {
        guard selection.contains(item) else { return [item] }
        return order.filter(selection.contains)
    }
}
