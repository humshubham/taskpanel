// Floating, always-on-top view of ~/.tasks/tasks.json (written by the `todo` CLI / Claude skill).
import AppKit
import Combine
import SwiftUI

let tasksHome: URL = ProcessInfo.processInfo.environment["TASKS_HOME"].map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".tasks")
let storeURL = tasksHome.appendingPathComponent("tasks.json")
let lockURL = tasksHome.appendingPathComponent(".lock")

// MARK: - Model

struct TaskItem: Identifiable, Decodable, Equatable {
    let id: Int
    let title: String
    let notes: String?
    let priority: String?
    let due: String?
    let context: String?
    let done_at: String?
}

private struct StoreFile: Decodable { let tasks: [TaskItem] }

private let isoDay: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.locale = Locale(identifier: "en_US_POSIX")
    return f
}()

extension TaskItem {
    var daysLeft: Int? {
        guard let due, let date = isoDay.date(from: due) else { return nil }
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: date)).day
    }

    /// 0 green … 3 red — the higher of what priority and deadline call for. Mirrors todo.py.
    var urgency: Int {
        var level = ["high": 2, "med": 1, "low": 0][priority ?? "med"] ?? 1
        if let d = daysLeft { level = max(level, d <= 1 ? 3 : d <= 3 ? 2 : d <= 7 ? 1 : 0) }
        return level
    }

    var dueLabel: String? {
        guard let d = daysLeft else { return nil }
        switch d {
        case ..<0: return "overdue \(-d)d"
        case 0: return "today"
        case 1: return "tomorrow"
        case 2...6: return "in \(d)d"
        default:
            guard let due, let date = isoDay.date(from: due) else { return nil }
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
    }
}

let urgencyColors: [Color] = [.green, .yellow, .orange, .red]

final class TaskModel: ObservableObject {
    @Published var pending: [TaskItem] = []
    @Published var collapsed = UserDefaults.standard.bool(forKey: "collapsed") {
        didSet { UserDefaults.standard.set(collapsed, forKey: "collapsed") }
    }
    @Published var loadError: String?
    @Published var listHeight: CGFloat = 0

    private var lastModified: Date?
    private var lastFullRefresh = Date()
    private var timer: Timer?

    init() {
        reload()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.poll() }
    }

    private func poll() {
        let mtime = (try? FileManager.default.attributesOfItem(atPath: storeURL.path))?[.modificationDate] as? Date
        // Re-sort every minute even without edits: "tomorrow" becomes "today" at midnight.
        if mtime != lastModified || Date().timeIntervalSince(lastFullRefresh) > 60 { reload() }
    }

    func reload() {
        lastFullRefresh = Date()
        lastModified = (try? FileManager.default.attributesOfItem(atPath: storeURL.path))?[.modificationDate] as? Date
        guard let data = try? Data(contentsOf: storeURL) else {
            pending = []
            loadError = nil
            return
        }
        do {
            let tasks = try JSONDecoder().decode(StoreFile.self, from: data).tasks
            let sorted = tasks.filter { $0.done_at == nil }.sorted {
                ($0.urgency, -($0.daysLeft ?? 1_000_000), -$0.id) > ($1.urgency, -($1.daysLeft ?? 1_000_000), -$1.id)
            }
            if sorted != pending { withAnimation(.easeInOut(duration: 0.2)) { pending = sorted } }
            loadError = nil
        } catch {
            loadError = "Can't read tasks.json"
        }
    }

    func markDone(_ task: TaskItem) {
        mutate { tasks in
            for i in tasks.indices where (tasks[i]["id"] as? Int) == task.id {
                let f = DateFormatter()
                f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
                tasks[i]["done_at"] = f.string(from: Date())
            }
        }
    }

    /// Edits the raw JSON so fields this app doesn't model survive the round-trip.
    private func mutate(_ change: (inout [[String: Any]]) -> Void) {
        let fd = open(lockURL.path, O_CREAT | O_WRONLY, 0o644)
        guard fd >= 0 else { return }
        flock(fd, LOCK_EX)
        defer { flock(fd, LOCK_UN); close(fd) }
        guard let data = try? Data(contentsOf: storeURL),
              var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var tasks = root["tasks"] as? [[String: Any]] else { return }
        change(&tasks)
        root["tasks"] = tasks
        guard let out = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? out.write(to: storeURL, options: .atomic)
        reload()
    }
}

// MARK: - Views

struct PanelView: View {
    @ObservedObject var model: TaskModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if !model.collapsed {
                Divider().opacity(0.4)
                if let err = model.loadError {
                    Text(err).font(.caption).foregroundStyle(.red).padding(10)
                } else if model.pending.isEmpty {
                    Text("Nothing pending").font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(12)
                } else {
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(model.pending) { task in
                                TaskRow(task: task) { model.markDone(task) }
                            }
                        }
                        .padding(6)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: HeightKey.self, value: g.size.height)
                        })
                    }
                    .frame(height: min(model.listHeight, 380))
                    .onPreferenceChange(HeightKey.self) { model.listHeight = $0 }
                }
            }
        }
        .frame(width: 290)
        .fixedSize(horizontal: false, vertical: true)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .contextMenu { menuItems }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Pending").font(.system(size: 12, weight: .semibold))
            ForEach((0...3).reversed(), id: \.self) { level in
                let n = model.pending.filter { $0.urgency == level }.count
                if n > 0 {
                    HStack(spacing: 3) {
                        Circle().fill(urgencyColors[level]).frame(width: 7, height: 7)
                        Text("\(n)").font(.system(size: 11, weight: .medium)).monospacedDigit()
                    }
                }
            }
            Spacer()
            Button { withAnimation(.easeInOut(duration: 0.15)) { model.collapsed.toggle() } } label: {
                Image(systemName: model.collapsed ? "chevron.down" : "chevron.up")
                    .font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                    .frame(width: 18, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(model.collapsed ? "Expand" : "Collapse")
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
    }

    @ViewBuilder private var menuItems: some View {
        Button("Refresh") { model.reload() }
        Button("Open tasks.json") { NSWorkspace.shared.open(storeURL) }
        Divider()
        Button("Quit TaskPanel") { NSApp.terminate(nil) }
    }
}

struct TaskRow: View {
    let task: TaskItem
    let onDone: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(urgencyColors[task.urgency]).frame(width: 4)
            Button(action: onDone) {
                Image(systemName: hover.check ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(hover.check ? .green : .secondary)
            }
            .buttonStyle(.plain)
            .onHover { hover.check = $0 }
            .help("Mark done")
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title).font(.system(size: 12)).lineLimit(2)
                let meta = [task.dueLabel, task.context.flatMap { $0.isEmpty ? nil : $0 }].compactMap { $0 }
                if !meta.isEmpty || !(task.notes ?? "").isEmpty {
                    HStack(spacing: 4) {
                        if let due = task.dueLabel {
                            Text(due).foregroundStyle(task.urgency == 3 ? Color.red : Color.secondary)
                        }
                        if let ctx = task.context, !ctx.isEmpty {
                            if task.dueLabel != nil { Text("·").foregroundStyle(.tertiary) }
                            Text(ctx).foregroundStyle(.secondary)
                        }
                        if !(task.notes ?? "").isEmpty {
                            Image(systemName: "text.alignleft").foregroundStyle(.tertiary)
                        }
                    }
                    .font(.system(size: 10.5))
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Text("#\(task.id)").font(.system(size: 10)).foregroundStyle(.tertiary).monospacedDigit()
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 5).padding(.trailing, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(.white.opacity(hover.row ? 0.07 : 0)))
        .onHover { hover.row = $0 }
        .help(task.notes ?? "")
        .contextMenu {
            Button("Mark done", action: onDone)
            Button("Copy title") { copy(task.title) }
            Button("Copy as Claude prompt") {
                copy("Let's work on todo #\(task.id): \(task.title)" + ((task.notes ?? "").isEmpty ? "" : "\n\n\(task.notes!)"))
            }
        }
    }

    private func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}

// @State is a macro that only ships with full Xcode; an ObservableObject builds with the Command Line Tools.
final class HoverState: ObservableObject {
    @Published var check = false
    @Published var row = false
}

private struct HeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Lets the panel be dragged from anywhere that isn't a control.
final class DraggableHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { true }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var panel: NSPanel!
    private var controller: NSHostingController<PanelView>!
    private var changes: AnyCancellable?
    private let model = TaskModel()
    private let originKey = "panelTopLeft"

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 290, height: 40),
                        styleMask: [.nonactivatingPanel, .borderless],
                        backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.delegate = self

        controller = NSHostingController(rootView: PanelView(model: model))
        controller.sizingOptions = []
        let hosting = DraggableHostingView(rootView: PanelView(model: model))
        hosting.sizingOptions = []
        panel.contentView = hosting

        panel.setFrameTopLeftPoint(savedTopLeft())
        fitToContent()
        panel.orderFrontRegardless()
        // objectWillChange fires before the new values land; measure on the next turn of the run loop.
        changes = model.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.fitToContent() }
        }
    }

    private func savedTopLeft() -> NSPoint {
        if let s = UserDefaults.standard.string(forKey: originKey) {
            let p = NSPointFromString(s)
            if NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -20, dy: -20).contains(p) }) { return p }
        }
        let vf = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: vf.maxX - 290 - 16, y: vf.maxY - 16)
    }

    /// Grows and shrinks downward from the top edge, so the panel stays where it was put.
    private func fitToContent() {
        let size = controller.sizeThatFits(in: NSSize(width: 290, height: 2000))
        if ProcessInfo.processInfo.environment["TP_DEBUG"] != nil {
            FileHandle.standardError.write("fit \(size) frame \(panel.frame)\n".data(using: .utf8)!)
        }
        guard size.height > 0, size != panel.frame.size else { return }
        let top = panel.frame.maxY
        panel.setFrame(NSRect(x: panel.frame.minX, y: top - size.height, width: size.width, height: size.height),
                       display: true)
    }

    func windowDidMove(_ notification: Notification) {
        let p = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        UserDefaults.standard.set(NSStringFromPoint(p), forKey: originKey)
    }
}

// A plain SIGTERM (`todo panel --quit`) is a deliberate quit, so exit 0 and the login agent leaves it closed.
signal(SIGTERM) { _ in exit(0) }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
