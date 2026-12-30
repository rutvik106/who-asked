import AppKit
import SwiftUI
import WhoAskedCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let history = History()
    private var statusItem: NSStatusItem!
    private var stream: LogStream!
    private var canReadLog = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        Dialogs.rememberExisting()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "questionmark.bubble", accessibilityDescription: "Who Asked")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        stream = LogStream(onRequest: { [weak self] request in
            guard request.accessing?.pid != getpid(), request.responsible?.pid != getpid() else { return }
            let e = Explainer.explain(request, volumes: Volume.connected(), serviceLabel: Launchd.label)
            DispatchQueue.main.async {
                self?.history.add(e)
                RequestPanel.show(e, besideDialog: true)
            }
        }, onWorking: { [weak self] working in
            DispatchQueue.main.async {
                guard let self, self.canReadLog != working else { return }
                self.canReadLog = working
                self.statusItem.button?.image = NSImage(systemSymbolName: working ? "questionmark.bubble" : "exclamationmark.bubble",
                                                        accessibilityDescription: working ? "Who Asked" : "Who Asked can’t read the privacy log")
            }
        })
        stream.start()
    }

    func applicationWillTerminate(_ notification: Notification) { stream?.stop() }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !canReadLog {
            let problem = NSMenuItem(title: "Can’t read the macOS privacy log", action: nil, keyEquivalent: "")
            problem.subtitle = "Who Asked only works in an admin account."
            menu.addItem(problem)
            menu.addItem(.separator())
        }
        menu.addItem(NSMenuItem.sectionHeader(title: history.items.isEmpty ? "No permission requests yet" : "Recent permission requests"))
        for (i, e) in history.items.prefix(15).enumerated() {
            let item = NSMenuItem(title: "\(RequestView.when(e.date)): \(e.startedBy)", action: #selector(showPast), keyEquivalent: "")
            item.subtitle = e.wants
            item.tag = i
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        if !history.items.isEmpty {
            let clear = NSMenuItem(title: "Clear History", action: #selector(clearHistory), keyEquivalent: "")
            clear.target = self
            menu.addItem(clear)
        }
        menu.addItem(NSMenuItem(title: "Quit Who Asked", action: #selector(NSApplication.terminate), keyEquivalent: "q"))
    }

    @objc private func showPast(_ item: NSMenuItem) {
        guard history.items.indices.contains(item.tag) else { return }
        RequestPanel.show(history.items[item.tag], besideDialog: false)
    }

    @objc private func clearHistory() { history.clear() }
}

/// `WhoAsked --render <file.png> [light|dark]` draws a sample window to an image, for checking the layout.
func renderSample(to path: String, dark: Bool) {
    let e = Explanation(
        startedBy: "Terminal (app)", running: "photo-backup, using node",
        command: "node ~/code/photo-backup/index.js /Volumes/CAMERA", wants: "Files on a removable volume",
        connected: ["CAMERA"], date: Date(),
        likelyWhy: "Its command points at /Volumes/CAMERA.",
        folder: "~/code/photo-backup", chain: ["Terminal", "zsh", "node"])
    let view = NSHostingView(rootView: RequestView(explanation: e).background(Color(nsColor: .windowBackgroundColor)))
    view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    view.frame = CGRect(origin: .zero, size: view.fittingSize)
    view.layoutSubtreeIfNeeded()
    // Two pixels per point, so it stays sharp on Retina displays.
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * 2, pixelsHigh: Int(view.bounds.height) * 2, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
    bitmap.size = view.bounds.size
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if let i = CommandLine.arguments.firstIndex(of: "--render"), i + 1 < CommandLine.arguments.count {
    renderSample(to: CommandLine.arguments[i + 1], dark: CommandLine.arguments.last == "dark")
} else {
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
