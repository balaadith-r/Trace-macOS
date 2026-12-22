import AVFoundation
import SwiftUI
import TraceCore

struct TrainingView: View {
    @Bindable var training: TrainingModel
    let debug: DebugModel
    let session: AVCaptureSession

    var body: some View {
        HStack(spacing: 0) {
            GestureList(training: training)
                .frame(width: 230)
            Divider()
            VStack(spacing: 14) {
                ZStack {
                    Color.black
                    CameraPreview(session: session, mirrored: debug.mirrored)
                    HandOverlay(model: debug)
                    if !debug.status.isEmpty {
                        Text(debug.status)
                            .padding(12)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
                    CueOverlay(phase: training.phase, reps: training.running?.schedule.reps ?? 0)
                }
                .frame(minWidth: 480, minHeight: 270)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                Text(training.gesture.instruction)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Controls(training: training)
                ResultPanel(training: training)
                    .frame(minHeight: 74, alignment: .top)
                Divider()
                LearnedPanel(training: training)
            }
            .padding(16)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct GestureList: View {
    @Bindable var training: TrainingModel

    var body: some View {
        List(selection: Binding(get: { training.gesture }, set: { if let g = $0 { training.gesture = g } })) {
            Section("Gestures") { rows(TrainingGesture.allCases.filter(\.isPrompted)) }
            Section("Nothing (must not click)") { rows(TrainingGesture.allCases.filter { !$0.isPrompted }) }
        }
        .listStyle(.sidebar)
        .disabled(training.running != nil)
    }

    private func rows(_ gestures: [TrainingGesture]) -> some View {
        ForEach(gestures, id: \.self) { gesture in
            let count = training.counts[gesture] ?? 0
            HStack {
                Text(gesture.title)
                Spacer()
                if count > 0 {
                    Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
            .tag(gesture)
        }
    }
}

/// Big countdown and per-rep flash over the camera picture.
private struct CueOverlay: View {
    let phase: TrainingSchedule.Phase?
    let reps: Int
    @State private var flash = 0.0

    var body: some View {
        ZStack {
            Color.green.opacity(flash)
            switch phase {
            case .leadIn(let left):
                caption("Get ready", big: "\(left)")
            case .rep(let n):
                caption("Now", big: "\(n) / \(reps)")
            case .hold(let left):
                caption("Keep going", big: "\(left) s")
            case .done, nil:
                EmptyView()
            }
        }
        .allowsHitTesting(false)
        .onChange(of: phase) { _, new in
            guard case .rep = new else { return }
            flash = 0.6
            withAnimation(.easeOut(duration: 0.45)) { flash = 0 }
        }
    }

    private func caption(_ title: String, big: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.title2.weight(.semibold))
            Text(big).font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit()
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.8), radius: 6)
    }
}

private struct Controls: View {
    @Bindable var training: TrainingModel

    var body: some View {
        HStack(spacing: 14) {
            Picker("Posture", selection: $training.posture) {
                Text("Leaning back").tag(TrainingPosture.leaning)
                Text("Upright").tag(TrainingPosture.upright)
            }
            .fixedSize()
            Picker("Hand", selection: $training.hand) {
                Text("Right").tag(HandSide.right)
                Text("Left").tag(HandSide.left)
            }
            .fixedSize()
            if training.gesture.isPrompted {
                Stepper("\(training.reps) reps", value: $training.reps, in: 5...20, step: 5)
                    .fixedSize()
            }
        }
        .disabled(training.running != nil)

        if training.running == nil {
            Button("Start") { training.start() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        } else {
            Button("Stop and delete this take") { training.cancel() }
                .controlSize(.large)
        }
    }
}

/// What Trace has learned from the takes so far.
private struct LearnedPanel: View {
    let training: TrainingModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(headline).font(.headline)
                    if training.learning { ProgressView().controlSize(.small) }
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle("Use what it learned", isOn: Binding(get: { training.useLearned }, set: { training.setUseLearned($0) }))
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
    }

    private var headline: String {
        if training.learning { return "Learning from your takes…" }
        guard let p = training.profile else { return "Nothing learned yet" }
        return p.improved ? "Tuned to you, from \(p.takes) takes" : "Standard settings fit you best so far"
    }

    private var detail: String {
        guard let p = training.profile else { return "Record a gesture and Trace adjusts itself to how you do it." }
        var text = p.improved
            ? "Catches \(p.after.hits) of \(p.after.reps) (standard: \(p.before.hits)). False alarms: \(p.after.falseAlarms) (standard: \(p.before.falseAlarms))."
            : "They catch \(p.before.hits) of \(p.before.reps) from \(p.takes) takes."
        if !p.missingNothing.isEmpty {
            text += " It stays careful until you also record: " + p.missingNothing.map(\.title).joined(separator: ", ") + "."
        }
        return text
    }
}

private struct ResultPanel: View {
    let training: TrainingModel

    var body: some View {
        VStack(spacing: 6) {
            if let error = training.error {
                Text(error).foregroundStyle(.red)
            } else if let r = training.lastResult {
                Text(headline(r)).font(.headline).foregroundStyle(good(r) ? .green : .orange)
                if !r.falseAlarms.isEmpty {
                    Text("Shouldn't have fired: " + r.falseAlarms.prefix(4).joined(separator: ", ")
                         + (r.falseAlarms.count > 4 ? " and \(r.falseAlarms.count - 4) more" : ""))
                        .font(.callout).foregroundStyle(.secondary)
                }
                if r.reps > 0, r.handVisible < 0.9 {
                    Text("Your hand was only in view \(Int(r.handVisible * 100))% of the time.")
                        .font(.callout).foregroundStyle(.orange)
                }
                HStack {
                    Text("Saved. Misses are useful too, so only discard it if you did the wrong thing.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Discard") { training.discardLast() }.controlSize(.small)
                }
            } else if training.running == nil {
                HStack {
                    Text("Saves hand points and head direction as numbers, never images. The mouse isn't touched while recording.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Show Files") { training.showRecordings() }.controlSize(.small)
                }
            }
        }
        .multilineTextAlignment(.center)
    }

    private func good(_ r: TrainingResult) -> Bool { r.hits == r.reps && r.falseAlarms.isEmpty }

    private func headline(_ r: TrainingResult) -> String {
        let alarms = r.falseAlarms.count
        let alarmText = alarms == 0 ? "no false alarms" : "\(alarms) false alarm\(alarms == 1 ? "" : "s")"
        return r.reps > 0 ? "Caught \(r.hits) of \(r.reps), \(alarmText)" : alarmText.prefix(1).uppercased() + alarmText.dropFirst()
    }
}
