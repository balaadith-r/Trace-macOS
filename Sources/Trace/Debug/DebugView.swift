import AppKit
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
                .frame(width: 300)
        }
    }
}

private struct StatsPanel: View {
    let model: DebugModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                CursorSection(model: model)
                Divider()
                TrackingSection(model: model)
                Divider()
                RecordingSection(model: model)

                Text("Frames are processed live and never saved or sent anywhere.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.background)
    }
}

// MARK: - Cursor control (M2)

private struct CursorSection: View {
    let model: DebugModel

    var body: some View {
        DebugSection("Cursor control") {
            Toggle("Control the mouse", isOn: Binding(get: { model.mouseControl },
                                                     set: { model.setMouseControl($0) }))
                .toggleStyle(.switch)
            Text(model.mouseControl
                 ? "Gestures move and click the real mouse."
                 : "Dry run: gestures are detected and logged, the mouse isn't touched.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if model.mouseControl && !model.accessibilityGranted {
                HStack {
                    Text("Needs Accessibility permission").foregroundStyle(.orange)
                    Spacer()
                    Button("Open Settings") { AccessibilityPermission.openSettings() }
                        .controlSize(.small)
                }
                .font(.callout)
            }

            HStack {
                Text("Mode").foregroundStyle(.secondary)
                Spacer()
                Text(model.cursor.cursorMode ? "CURSOR" : "FREE")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(model.cursor.cursorMode ? .green : .secondary)
            }
            .font(.callout)

            DebugRow("Squeeze", model.cursor.squeezePhase.isEmpty ? "—" : model.cursor.squeezePhase)
            DebugRow("Hand in control", model.cursor.controllingSide.map { HandOverlay.label(for: $0).capitalized } ?? "—")

            CurlBars(curls: model.cursor.curls)

            DropBar(label: "Index tap", value: model.cursor.indexDrop)
            DropBar(label: "Middle tap", value: model.cursor.middleDrop)
            DebugRow("Cursor", model.cursor.frozen ? "frozen (possible tap)" : "following finger",
                     color: model.cursor.frozen ? .orange : .primary)

            HStack {
                Text("Sensitivity").foregroundStyle(.secondary)
                Slider(value: Binding(get: { model.sensitivity }, set: { model.setSensitivity($0) }), in: 0.3...3.0)
                Text(String(format: "%.1f×", model.sensitivity)).monospacedDigit().frame(width: 36, alignment: .trailing)
            }
            .font(.callout)

            if !model.recentGestures.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recent").font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(model.recentGestures.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.system(size: 10, design: .monospaced)).lineLimit(2)
                    }
                }
            }
        }
    }
}

/// Finger curl, with the fist and open thresholds marked.
private struct CurlBars: View {
    let curls: [Finger: Double]
    private let maxValue = 1.6
    private let fist = SqueezeDetector.Config().fistThreshold
    private let open = SqueezeDetector.Config().openThreshold

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(String(format: "Finger curl (fist < %.2f, open avg > %.2f)", fist, open))
                .font(.caption).foregroundStyle(.secondary)
            ForEach(Finger.allCases, id: \.self) { finger in
                let value = curls[finger] ?? 0
                HStack(spacing: 6) {
                    Text(finger.rawValue.prefix(1).uppercased()).font(.caption.monospaced()).frame(width: 10)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.quaternary)
                            Capsule().fill(value < fist ? Color.red : (value > open ? .green : .yellow))
                                .frame(width: geo.size.width * min(value / maxValue, 1))
                            Rectangle().fill(.primary.opacity(0.6)).frame(width: 1)
                                .offset(x: geo.size.width * fist / maxValue)
                            Rectangle().fill(.primary.opacity(0.6)).frame(width: 1)
                                .offset(x: geo.size.width * open / maxValue)
                        }
                    }
                    .frame(height: 6)
                    Text(String(format: "%.2f", value)).font(.caption.monospacedDigit()).frame(width: 34, alignment: .trailing)
                }
            }
        }
    }
}

/// How much shorter the finger looks than a moment ago (a tap points it at the
/// camera), with the tap thresholds marked.
private struct DropBar: View {
    let label: String
    let value: Double
    private let maxValue = 0.4
    private let onset = TapDetector.Config().onset
    private let peak = TapDetector.Config().peak

    var body: some View {
        HStack(spacing: 6) {
            Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 66, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(value >= peak ? Color.green : (value >= onset ? .orange : .blue))
                        .frame(width: geo.size.width * min(value / maxValue, 1))
                    Rectangle().fill(.primary.opacity(0.6)).frame(width: 1).offset(x: geo.size.width * onset / maxValue)
                    Rectangle().fill(.primary.opacity(0.6)).frame(width: 1).offset(x: geo.size.width * peak / maxValue)
                }
            }
            .frame(height: 6)
            Text(String(format: "%.0f%%", value * 100)).font(.caption.monospacedDigit()).frame(width: 34, alignment: .trailing)
        }
    }
}

// MARK: - Tracking (M1)

private struct TrackingSection: View {
    let model: DebugModel

    var body: some View {
        DebugSection("Camera & tracking") {
            DebugRow("Device", model.cameraName)
            DebugRow("Format", model.formatDescription)
            Toggle("Mirror preview", isOn: Bindable(model).mirrored)
                .toggleStyle(.switch)
                .controlSize(.small)
            DebugRow("Frame rate", String(format: "%.1f fps", model.fps))
            DebugRow("Vision time", String(format: "%.1f ms / frame", model.trackerMs))
            DebugRow("Hands", model.hands.isEmpty ? "none" : "\(model.hands.count)")
            ForEach(Array(model.hands.enumerated()), id: \.offset) { _, hand in
                DebugRow(HandOverlay.label(for: hand.chirality).capitalized,
                         "\(Int(hand.averageConfidence * 100))% confidence",
                         color: HandOverlay.color(for: hand.chirality))
            }
            DebugRow("Hand visible", "\(Int(model.handPresence * 100))% of last 5 s", color: presenceColor)
            DebugRow("At frame edge", model.nearEdge ? "yes: may be cut off" : "no",
                     color: model.nearEdge ? .orange : .green)
            DebugRow("Trace CPU", String(format: "%.1f %%", model.cpuPercent))
            DebugRow("Trace memory", String(format: "%.0f MB", model.memoryMB))
        }
    }

    private var presenceColor: Color {
        let p = model.handPresence
        if p >= 0.9 { return .green }
        if p >= 0.5 { return .orange }
        return .red
    }
}

// MARK: - Recording

private struct RecordingSection: View {
    let model: DebugModel

    var body: some View {
        DebugSection("Gesture recording") {
            Toggle("Record hand points", isOn: Binding(get: { model.recording }, set: { model.setRecording($0) }))
                .toggleStyle(.switch)
                .controlSize(.small)
            if let frames = model.recordingFrames {
                DebugRow("Recording", "\(frames) frames", color: .red)
            } else if let file = model.recordingFile {
                DebugRow("Last file", file)
            }
            Text("Saves point coordinates only (no images), for replay tests.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Show Recordings") {
                try? FileManager.default.createDirectory(at: LandmarkRecorder.directory, withIntermediateDirectories: true)
                NSWorkspace.shared.open(LandmarkRecorder.directory)
            }
            .controlSize(.small)
        }
    }
}

// MARK: - Building blocks

private struct DebugSection<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content
        }
    }
}

private struct DebugRow: View {
    let label: String
    let value: String
    var color: Color = .primary

    init(_ label: String, _ value: String, color: Color = .primary) {
        self.label = label
        self.value = value
        self.color = color
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).foregroundStyle(color).monospacedDigit()
        }
        .font(.callout)
    }
}
