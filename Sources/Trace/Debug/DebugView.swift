import AVFoundation
import SwiftUI
import TraceCore

struct DebugView: View {
    let model: DebugModel
    let session: AVCaptureSession

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                Color.black
                CameraPreview(session: session, mirrored: model.mirrored)
                HandOverlay(model: model)
                if !model.status.isEmpty {
                    Text(model.status)
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .padding(12)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .padding()
                }
            }
            .frame(minWidth: 560, minHeight: 315)

            StatsPanel(model: model)
                .frame(width: 250)
        }
    }
}

private struct StatsPanel: View {
    let model: DebugModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                section("Camera") {
                    row("Device", model.cameraName)
                    row("Format", model.formatDescription)
                    Toggle("Mirror preview", isOn: Bindable(model).mirrored)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                section("Tracking") {
                    row("Frame rate", String(format: "%.1f fps", model.fps))
                    row("Vision time", String(format: "%.1f ms / frame", model.trackerMs))
                    row("Hands", model.hands.isEmpty ? "none" : "\(model.hands.count)")
                    ForEach(Array(model.hands.enumerated()), id: \.offset) { _, hand in
                        row(HandOverlay.label(for: hand.chirality).capitalized,
                            "\(Int(hand.averageConfidence * 100))% confidence",
                            color: HandOverlay.color(for: hand.chirality))
                    }
                }

                section("Framing (leaning-back check)") {
                    row("Hand visible", "\(Int(model.handPresence * 100))% of last 5 s",
                        color: presenceColor)
                    row("At frame edge", model.nearEdge ? "yes: may be cut off" : "no",
                        color: model.nearEdge ? .orange : .green)
                }

                section("Trace's own usage") {
                    row("CPU", String(format: "%.1f %%", model.cpuPercent))
                    row("Memory", String(format: "%.0f MB", model.memoryMB))
                }

                Text("Frames are processed live and never saved or sent anywhere.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.background)
    }

    private var presenceColor: Color {
        let p = model.handPresence
        if p >= 0.9 { return .green }
        if p >= 0.5 { return .orange }
        return .red
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func row(_ label: String, _ value: String, color: Color = .primary) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).foregroundStyle(color).monospacedDigit()
        }
        .font(.callout)
    }
}
