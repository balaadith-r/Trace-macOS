/// Which joints connect to which, for drawing the hand in the debug window.
public enum HandSkeleton {
    public struct Bone: Sendable, Equatable {
        public let from: HandJoint
        public let to: HandJoint
    }

    public static let bones: [Bone] = {
        let chains: [[HandJoint]] = [
            [.wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip],
            [.wrist, .indexMCP, .indexPIP, .indexDIP, .indexTip],
            [.wrist, .middleMCP, .middlePIP, .middleDIP, .middleTip],
            [.wrist, .ringMCP, .ringPIP, .ringDIP, .ringTip],
            [.wrist, .littleMCP, .littlePIP, .littleDIP, .littleTip],
            // Across the knuckles, so the palm reads as a shape.
            [.indexMCP, .middleMCP, .ringMCP, .littleMCP],
        ]
        return chains.flatMap { chain in
            zip(chain, chain.dropFirst()).map { Bone(from: $0, to: $1) }
        }
    }()
}
