import CoreVideo
import TraceCore
import Vision

/// Apple Vision hand pose: 21 points per hand, runs on the Neural Engine.
final class VisionHandTracker: HandTracker {
    private let request: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 2
        return r
    }()
    private let sequenceHandler = VNSequenceRequestHandler()

    func detectHands(in pixelBuffer: CVPixelBuffer) -> [HandObservation] {
        do {
            // .up: the buffer is the raw, unmirrored camera image.
            try sequenceHandler.perform([request], on: pixelBuffer, orientation: .up)
        } catch {
            return []
        }
        return (request.results ?? []).compactMap(Self.convert)
    }

    private static func convert(_ observation: VNHumanHandPoseObservation) -> HandObservation? {
        guard let points = try? observation.recognizedPoints(.all) else { return nil }
        var joints: [HandJoint: JointPoint] = [:]
        for (name, point) in points {
            guard let joint = jointMap[name] else { continue }
            joints[joint] = JointPoint(
                location: NormalizedPoint(x: Double(point.location.x), y: Double(point.location.y)),
                confidence: Double(point.confidence)
            )
        }
        let chirality: HandSide
        switch observation.chirality {
        case .left: chirality = .left
        case .right: chirality = .right
        default: chirality = .unknown
        }
        return HandObservation(chirality: chirality, joints: joints)
    }

    private static let jointMap: [VNHumanHandPoseObservation.JointName: HandJoint] = [
        .wrist: .wrist,
        .thumbCMC: .thumbCMC, .thumbMP: .thumbMP, .thumbIP: .thumbIP, .thumbTip: .thumbTip,
        .indexMCP: .indexMCP, .indexPIP: .indexPIP, .indexDIP: .indexDIP, .indexTip: .indexTip,
        .middleMCP: .middleMCP, .middlePIP: .middlePIP, .middleDIP: .middleDIP, .middleTip: .middleTip,
        .ringMCP: .ringMCP, .ringPIP: .ringPIP, .ringDIP: .ringDIP, .ringTip: .ringTip,
        .littleMCP: .littleMCP, .littlePIP: .littlePIP, .littleDIP: .littleDIP, .littleTip: .littleTip,
    ]
}
