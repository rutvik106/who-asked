import AppKit
import SwiftUI
import WhoAskedCore

/// A class rather than `@State`, which in newer SDKs is a macro that only builds with the full Xcode.
final class CopyStatus: ObservableObject { @Published var copied = false }

struct RequestView: View {
    let explanation: Explanation
    var onClose: () -> Void = {}
    var onHover: (Bool) -> Void = { _ in }
    @StateObject private var status = CopyStatus()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Who asked?").font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 9) {
                row("Started by") { Text(explanation.startedBy).fontWeight(.semibold) }
                row("Running") {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(explanation.running)
                        if let command = explanation.command {
                            Text(command).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                                .lineLimit(4).truncationMode(.middle)
                        }
                    }
                }
                row("Wants") { Text(explanation.wants) }
                if !explanation.connected.isEmpty { row("Connected") { Text(explanation.connected.joined(separator: ", ")) } }
                row("When") { Text(Self.when(explanation.date)) }
                row("Likely why") {
                    if let why = explanation.likelyWhy {
                        Text(why) + Text(" (a guess)").foregroundStyle(.secondary)
                    } else {
                        Text("Unknown. macOS doesn’t record a reason.").foregroundStyle(.secondary)
                    }
                }
            }
            .textSelection(.enabled)
            HStack {
                Button(status.copied ? "Copied" : "Copy details") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(explanation.plainText, forType: .string)
                    status.copied = true
                }
                Spacer()
                Button("Close", action: onClose)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .frame(width: 440)
        .onHover(perform: onHover)
    }

    private func row(_ label: String, @ViewBuilder _ value: () -> some View) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing).fixedSize()
            value().frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
    }

    static func when(_ date: Date) -> String {
        let day = DateFormatter(); day.dateStyle = .medium; day.doesRelativeDateFormatting = true
        let time = DateFormatter(); time.dateFormat = "HH:mm:ss"
        return "\(day.string(from: date)), \(time.string(from: date))"
    }
}

/// One window for one request. Follows its dialog, and closes shortly after the dialog is answered.
final class RequestPanel: NSObject {
    private static var open: [RequestPanel] = []
    private static let lingerAfterAnswer: TimeInterval = 15

    private let panel: NSPanel
    private var dialog: Dialog?
    private var placedBeside: Dialog?
    private var timer: Timer?
    private var hovering = false
    private let opened = Date()
    private var answered: Date?

    static func show(_ explanation: Explanation, besideDialog: Bool) {
        let p = RequestPanel(explanation)
        open.append(p)
        if besideDialog { p.follow() } else { p.present(near: nil) }
    }

    private init(_ explanation: Explanation) {
        // Non-activating, so it never takes the keyboard away from the dialog or your current app.
        panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: true)
        super.init()
        panel.title = "Who Asked"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: RequestView(explanation: explanation,
                                                       onClose: { [weak self] in self?.close() },
                                                       onHover: { [weak self] in self?.hovering = $0 })
            .ignoresSafeArea())
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
    }

    private func follow() {
        tick()
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let dialogs = Dialogs.onScreen()
        if let current = dialog {
            if let now = dialogs.first(where: { $0.id == current.id }) {
                // Dialogs grow into place, so wait until this one holds still before moving next to it.
                if now == current, placedBeside != now { placedBeside = now; present(near: now) }
                dialog = now
            } else if answered == nil {
                answered = Date()
            }
        } else if let new = dialogs.first(where: { d in !Self.open.contains { $0.dialog?.id == d.id } }) {
            dialog = new
        } else if !panel.isVisible, Date().timeIntervalSince(opened) > 2 {
            present(near: nil) // No dialog found. Show the details anyway.
        }
        if let answered, !hovering, Date().timeIntervalSince(answered) > Self.lingerAfterAnswer { close() }
        // Settle down once the dialog has been found, or has clearly not appeared.
        if Date().timeIntervalSince(opened) > 10, timer?.timeInterval == 0.2 {
            timer?.invalidate()
            let slow = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(slow, forMode: .common)
            timer = slow
        }
    }

    private func present(near dialog: Dialog?) {
        let size = panel.frame.size
        if let d = dialog, let screen = NSScreen.screens.first(where: { $0.frame.intersects(d.frame) }) ?? NSScreen.main {
            panel.setFrame(Placement.frame(size: size, beside: d.frame, in: screen.visibleFrame), display: true)
        } else if let v = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: v.maxX - size.width - 16, y: v.maxY - size.height - 16))
        }
        panel.orderFrontRegardless()
    }

    private func close() {
        timer?.invalidate()
        panel.close()
        Self.open.removeAll { $0 === self }
    }
}
