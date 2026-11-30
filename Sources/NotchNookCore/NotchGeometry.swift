import CoreGraphics

/// Where the camera notch is, and where the drawer window goes.
/// All rects use AppKit screen coordinates (origin bottom-left, y grows upward).
public enum NotchGeometry {
    /// Used on Macs without a notch: a fake "notch" pill at the top centre.
    public static let fallbackNotchSize = CGSize(width: 200, height: 32)

    /// - Parameters:
    ///   - screenFrame: `NSScreen.frame`
    ///   - safeAreaTop: `NSScreen.safeAreaInsets.top` (0 on screens without a notch)
    ///   - leftArea / rightArea: `NSScreen.auxiliaryTopLeftArea` / `auxiliaryTopRightArea`
    ///   - menuBarHeight: `frame.maxY - visibleFrame.maxY`, used for the fallback height
    public static func notchRect(
        screenFrame: CGRect,
        safeAreaTop: CGFloat,
        leftArea: CGRect?,
        rightArea: CGRect?,
        menuBarHeight: CGFloat
    ) -> CGRect {
        if safeAreaTop > 0, let left = leftArea, let right = rightArea, right.minX > left.maxX {
            return CGRect(
                x: left.maxX,
                y: screenFrame.maxY - safeAreaTop,
                width: right.minX - left.maxX,
                height: safeAreaTop
            )
        }
        let height = menuBarHeight > 0 ? menuBarHeight : fallbackNotchSize.height
        let width = fallbackNotchSize.width
        return CGRect(x: screenFrame.midX - width / 2, y: screenFrame.maxY - height, width: width, height: height)
    }

    /// Frame for the drawer window: centred under the notch, flush with the top edge,
    /// and kept on screen.
    public static func drawerFrame(notch: CGRect, screenFrame: CGRect, size: CGSize) -> CGRect {
        let width = min(max(size.width, notch.width), screenFrame.width)
        var x = notch.midX - width / 2
        x = min(max(x, screenFrame.minX), screenFrame.maxX - width)
        return CGRect(x: x, y: screenFrame.maxY - size.height, width: width, height: size.height)
    }
}
