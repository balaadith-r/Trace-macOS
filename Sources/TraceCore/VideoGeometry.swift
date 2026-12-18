import CoreGraphics

/// Maps tracker coordinates onto the debug window's video view.
public enum VideoGeometry {
    /// The rectangle a video of `content` size occupies when aspect-fitted and
    /// centered inside `container` (same as AVLayerVideoGravity.resizeAspect).
    /// Top-left origin, like SwiftUI.
    public static func aspectFitRect(content: CGSize, in container: CGSize) -> CGRect {
        guard content.width > 0, content.height > 0, container.width > 0, container.height > 0 else {
            return .zero
        }
        let scale = min(container.width / content.width, container.height / content.height)
        let size = CGSize(width: content.width * scale, height: content.height * scale)
        return CGRect(
            x: (container.width - size.width) / 2,
            y: (container.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }

    /// Converts a normalized point (bottom-left origin, unmirrored image) to a
    /// top-left-origin point inside `rect`, optionally mirrored horizontally
    /// (the debug view is mirrored so it behaves like a mirror).
    public static func viewPoint(for point: NormalizedPoint, in rect: CGRect, mirrored: Bool) -> CGPoint {
        let x = mirrored ? 1 - point.x : point.x
        return CGPoint(
            x: rect.minX + x * rect.width,
            y: rect.minY + (1 - point.y) * rect.height
        )
    }
}
