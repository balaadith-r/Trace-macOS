import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let pipeline = TrackingPipeline()
    private lazy var debugWindow = DebugWindowController(pipeline: pipeline)
    private lazy var trainingWindow = TrainingWindowController(pipeline: pipeline)

    func applicationDidFinishLaunching(_ notification: Notification) {
        DebugLog.shared.log("Trace \(Self.version) launched")
        setUpMenuBar()
        // M1: the debug window is the whole app, so open it straight away.
        showDebugWindow()
    }

    func applicationWillTerminate(_ notification: Notification) {
        pipeline.training.cancel()
        pipeline.stop()
        DebugLog.shared.log("Trace quit")
    }

    private func setUpMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "hand.raised", accessibilityDescription: "Trace")
            image?.isTemplate = true
            button.image = image
        }

        let menu = NSMenu()
        let header = NSMenuItem(title: "Trace \(Self.version)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let debugItem = NSMenuItem(title: "Show Debug Window", action: #selector(showDebugWindow), keyEquivalent: "d")
        debugItem.target = self
        menu.addItem(debugItem)

        let trainingItem = NSMenuItem(title: "Training Ground", action: #selector(showTrainingWindow), keyEquivalent: "t")
        trainingItem.target = self
        menu.addItem(trainingItem)

        let logItem = NSMenuItem(title: "Open Log Folder", action: #selector(openLogFolder), keyEquivalent: "")
        logItem.target = self
        menu.addItem(logItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Trace", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    @objc private func showDebugWindow() {
        debugWindow.show()
    }

    @objc private func showTrainingWindow() {
        trainingWindow.show()
    }

    @objc private func openLogFolder() {
        NSWorkspace.shared.open(DebugLog.shared.directory)
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}
