import SwiftUI
import TraceCore

/// Draws tracked hands on top of the camera preview.
struct HandOverlay: View {
    let model: DebugModel

    var body: some View {
        // Read observed properties here (not inside Canvas) so SwiftUI redraws on change.
        let hands = model.hands
        let imageSize = model.imageSize
        let mirrored = model.mirrored
        let nearEdge = model.nearEdge

        Canvas { context, size in
            let rect = VideoGeometry.aspectFitRect(content: imageSize, in: size)
            guard rect.width > 0 else { return }

            for hand in hands {
                let color = Self.color(for: hand.chirality)
                func point(_ joint: HandJoint) -> CGPoint? {
                    hand.point(joint).map { VideoGeometry.viewPoint(for: $0, in: rect, mirrored: mirrored) }
                }

                var bones = Path()
                for bone in HandSkeleton.bones {
                    guard let a = point(bone.from), let b = point(bone.to) else { continue }
                    bones.move(to: a)
                    bones.addLine(to: b)
                }
                context.stroke(bones, with: .color(color.opacity(0.85)), lineWidth: 2.5)

                for joint in HandJoint.allCases {
                    guard let p = point(joint), let confidence = hand.joints[joint]?.confidence else { continue }
                    let isTip = joint.rawValue.hasSuffix("Tip")
                    let r: CGFloat = isTip ? 5 : 3.5
                    let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
                    context.fill(dot, with: .color(color.opacity(0.4 + 0.6 * confidence)))
                }

                if let wrist = point(.wrist) {
                    let label = Text(Self.label(for: hand.chirality))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(color)
                    context.draw(label, at: CGPoint(x: wrist.x, y: wrist.y + 16))
                }
            }

            if nearEdge {
                context.stroke(Path(rect.insetBy(dx: 2, dy: 2)), with: .color(.orange), lineWidth: 4)
            }
        }
        .allowsHitTesting(false)
    }

    static func color(for chirality: HandSide) -> Color {
        switch chirality {
        case .left: return .cyan
        case .right: return .pink
        case .unknown: return .yellow
        }
    }

    static func label(for chirality: HandSide) -> String {
        switch chirality {
        case .left: return "LEFT"
        case .right: return "RIGHT"
        case .unknown: return "?"
        }
    }
}
