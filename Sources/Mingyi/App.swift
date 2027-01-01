import AppKit
import ClarifyCore
import SwiftUI

@main
struct ClarifyApp {
    @MainActor static func main() {
        #if SERVICE_FIXTURE
            // The temporary service test bundle cannot fall through to a normal launch.
            guard CommandLine.arguments.contains("--ui-check") else { exit(2) }
        #endif
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor private final class WorkspaceWindow: NSWindow {
    weak var desk: Desk?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53, let desk,
            (firstResponder as? NSTextView)?.hasMarkedText() != true
        {
            if desk.loading {
                desk.stop()
                return
            }
            if desk.modal != nil {
                desk.modal = nil
                return
            }
            if desk.quick {
                close()
                return
            }
            if desk.phase == .ask || desk.phase == .review {
                desk.phase = .write
                return
            }
        }
        super.sendEvent(event)
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if event.keyCode == 36, let desk, desk.phase == .write, desk.modal == nil, !desk.loading,
            flags == .command || flags == [.command, .shift],
            (firstResponder as? NSTextView)?.hasMarkedText() != true
        {
            if flags.contains(.shift) { desk.preview() } else { desk.local() }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Native windows keep the normal workspace and the short-lived selection editor independent.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var home: Desk!
    private var mainWindow: NSWindow!
    private var panel: NSWindow?
    private var quick: Desk?
    private var status: NSStatusItem?
    private var shortcut: Shortcut?
    private var serviceActive = false
    #if DEBUG
        var serviceFixture: ((Desk, NSPasteboard) -> Void)?
    #endif
    private var isTesting = false
    private var reopenWhenRegistered = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        let smoke = args.contains("--smoke")
        #if DEBUG
            if let index = args.firstIndex(of: "--ui-check"), index + 1 < args.count {
                isTesting = true
                let url = URL(fileURLWithPath: args[index + 1], isDirectory: true)
                let checks = WindowChecks(base: url, host: self)
                home = Desk(store: checks.store)
                Task { await checks.run() }
                return
            }
        #endif
        isTesting = smoke
        prepareMenus()
        let library =
            smoke
            ? Library(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
            : Library()
        home = Desk(store: library)
        mainWindow = window(for: home)
        home.didSaveSettings = { [weak self] in self?.applySettings() }
        if !smoke {
            shortcut = Shortcut { [weak self] in self?.openQuick() }
            status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            status?.button?.image = NSImage(
                systemSymbolName: "bubble.left.and.text.bubble.right", accessibilityDescription: "明意")
            status?.button?.toolTip = "逐岚·明意"
            applySettings()
            NSApp.servicesProvider = self
        }
        if (!smoke && !args.contains("-NSService")) || reopenWhenRegistered {
            showHome()
        } else if smoke {
            mainWindow.orderBack(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [self] in
                let ok = mainWindow.isVisible && mainWindow.title == Release.name && mainWindow.contentView != nil
                print("native_window: \(ok)")
                let workflow = ok && checkInstalledWorkflow()
                print("local_workflow: \(workflow)")
                exit(workflow ? 0 : 2)
            }
        }
    }
    /// Exercise the installed binary's actual actions against the temporary smoke-test library.
    /// No global clipboard, selected text, personal records or model calls.
    private func checkInstalledWorkflow() -> Bool {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        home.useSample(.kickoff)
        home.local()
        let q = ProjectKickoff.question
        guard home.phase == .ask, home.visibleQuestions == [q] else { return false }
        home.answer(q, q.options[1])
        home.finishLocal()
        guard home.usable, let draft = home.result?.body, draft.contains("每次只问我一个问题"),
            home.copyForChat(board: board), board.string(forType: .string) == "$mingyi " + draft
        else { return false }
        home.beginAnswers()
        home.answer(q, q.options[2])
        home.finishLocal()
        guard home.result?.body.contains(q.options[2]) == true else { return false }
        home.previous()
        guard home.result?.body == draft, home.request.decisions[q.id] == q.options[1] else { return false }
        home.reset(Request("就按第二个做，其余不动。"))
        home.preview()
        return home.modal == nil && !home.loading && home.usable && home.result?.body == home.request.input
    }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if mainWindow == nil { reopenWhenRegistered = true } else if !flag { showHome() }
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        home?.endSession()
        quick?.endSession()
    }
    func windowWillClose(_ notification: Notification) {
        guard let win = notification.object as? NSWindow else { return }
        if win == panel {
            if serviceActive { NSApp.abortModal() }
            quick?.endSession()
            quick?.useService = nil
            quick?.selection = nil
            quick = nil
            panel = nil
        } else if win == mainWindow {
            home.endSession()
        }
    }
    func window(for state: Desk) -> NSWindow {
        let isQuick = state.quick
        let frame = NSRect(x: 0, y: 0, width: isQuick ? 670 : 1080, height: isQuick ? 495 : 733)
        var mask: NSWindow.StyleMask = [.titled, .closable, .resizable, .miniaturizable]
        if !isQuick { mask.insert(.fullSizeContentView) }
        let window = WorkspaceWindow(contentRect: frame, styleMask: mask, backing: .buffered, defer: false)
        window.desk = state
        window.title = isQuick ? "明意 · 快捷整理" : Release.name
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.isMovableByWindowBackground = false
        window.contentMinSize = NSSize(width: isQuick ? 590 : 855, height: isQuick ? 430 : 570)
        if isQuick {
            window.level = .floating
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        }
        let host = NSHostingView(rootView: Workbench(desk: state))
        host.sizingOptions = []
        window.contentView = host
        window.delegate = self
        window.center()
        return window
    }
    @objc func showHome() {
        guard !serviceActive, let mainWindow else { return }
        NSApp.activate(ignoringOtherApps: true)
        mainWindow.makeKeyAndOrderFront(nil)
    }
    @objc private func newRequest() {
        guard !serviceActive, let home, home.modal == nil else { return }
        showHome()
        home.reset()
    }
    @objc private func preferences() {
        guard !serviceActive, let home, !home.loading else { return }
        showHome()
        home.modal = .preferences
    }
    @objc private func instructions() {
        guard !serviceActive, let home, !home.loading else { return }
        showHome()
        home.modal = .help
    }
    @objc private func openQuick() {
        guard !serviceActive else { return }
        if let panel, panel.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        let captured = front.flatMap { SelectionTicket.capture($0) }
        let d = makeQuick(captured?.0 ?? "", origin: captured == nil ? "" : front?.localizedName ?? "")
        d.selection = captured?.1
        if d.request.input.isEmpty && AXIsProcessTrusted() { d.toast("没有读到选区，可直接粘贴或输入") }
        presentQuick()
    }
    private func makeQuick(_ text: String, origin: String) -> Desk {
        let state = Desk(store: home?.store ?? Library(), quick: true)
        state.request = state.prefs.blank(text)
        state.fromApp = origin
        state.onCloseQuick = { [weak self] in self?.panel?.close() }
        // Invoking a service or the shortcut on selected text already expresses an intent to
        // organize it locally. Nothing leaves the Mac and the source is unchanged until confirmation.
        if !text.trim.isEmpty && state.canSubmit { state.local() }
        quick = state
        panel = window(for: state)
        return state
    }
    private func presentQuick() {
        guard let panel else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }
    /// The sending application's Services host owns the selection. We write only to its
    /// service pasteboard and only after the user presses "替换选区".
    @objc func clarifySelection(
        _ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        var available = !isTesting
        #if DEBUG
            available = available || serviceFixture != nil
        #endif
        guard available, !serviceActive, panel == nil,
            let raw = board.string(forType: .string)
                ?? board.string(forType: NSPasteboard.PasteboardType("NSStringPboardType")),
            !raw.trim.isEmpty, raw.count <= 16000, Privacy.assess(raw) != .credential
        else {
            error.pointee = "请先结束已有的快捷整理，再选取一段不含口令、少于 16,000 字的文字。"
            return
        }
        let state = makeQuick(raw, origin: "系统服务")
        guard let win = panel else {
            error.pointee = "快捷窗口不可用。"
            return
        }
        let count = board.changeCount
        let start = ProcessInfo.processInfo.systemUptime
        var answer: String?
        serviceActive = true
        state.useService = { [weak state] s in
            guard ProcessInfo.processInfo.systemUptime - start < 110, board.changeCount == count else {
                state?.error = "系统服务的选区已到期或改变。请复制正文。"
                return
            }
            answer = s
            NSApp.stopModal(withCode: .OK)
        }
        #if DEBUG
            if let fixture = serviceFixture {
                // In-process fixture: the board is private and no other application's UI is touched.
                win.orderBack(nil)
                let invoke: @MainActor () -> Void = { fixture(state, board) }
                let timer = Timer(timeInterval: 0.15, repeats: false) { _ in
                    MainActor.assumeIsolated { invoke() }
                }
                RunLoop.main.add(timer, forMode: .modalPanel)
            } else {
                presentQuick()
            }
        #else
            presentQuick()
        #endif
        let status = NSApp.runModal(for: win)
        serviceActive = false
        state.useService = nil
        win.close()
        guard status == .OK, let answer, board.changeCount == count,
            ProcessInfo.processInfo.systemUptime - start < 110
        else {
            error.pointee = "已取消替换，保留原文。"
            return
        }
        board.clearContents()
        if !board.setString(answer, forType: .string) { error.pointee = "无法返回整理结果。" }
    }
    private func applySettings() {
        guard let home else { return }
        let p = home.prefs
        if shortcut?.configure(enabled: p.shortcut, key: p.shortcutKey) == false {
            home.error = "快捷键可能已被占用。可以在设置中换一个，或从菜单栏打开。"
        }
        let menu = NSMenu()
        remote(menu, "打开明意", #selector(showHome))
        remote(menu, p.shortcut ? "快捷整理    ⌃⌥" + p.shortcutKey : "快捷整理", #selector(openQuick))
        menu.addItem(.separator())
        remote(menu, "同对话用法", #selector(instructions))
        remote(menu, "设置…", #selector(preferences))
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出明意", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status?.menu = menu
    }
    private func remote(_ menu: NSMenu, _ name: String, _ selector: Selector, _ key: String = "") {
        let item = menu.addItem(withTitle: name, action: selector, keyEquivalent: key)
        item.target = self
    }
    private func prepareMenus() {
        let bar = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let sub = NSMenu(title: title)
            item.submenu = sub
            bar.addItem(item)
            return sub
        }
        let app = submenu("明意")
        app.addItem(
            withTitle: "关于明意", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        remote(app, "设置…", #selector(preferences), ",")
        let svc = NSMenu(title: "服务")
        let item = NSMenuItem(title: "服务", action: nil, keyEquivalent: "")
        item.submenu = svc
        app.addItem(item)
        NSApp.servicesMenu = svc
        app.addItem(.separator())
        app.addItem(withTitle: "隐藏明意", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "退出明意", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = submenu("文件")
        remote(file, "新建需求", #selector(newRequest), "n")
        remote(file, "快捷整理", #selector(openQuick))
        file.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = submenu("编辑")
        for (title, sel, key) in [
            ("撤销", "undo:", "z"), ("重做", "redo:", "Z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"),
            ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a"), ("开始听写…", "startDictation:", ""),
        ] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(sel), keyEquivalent: key)
        }
        let win = submenu("窗口")
        win.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = win
        let help = submenu("帮助")
        remote(help, "如何在原对话里用", #selector(instructions), "?")
        NSApp.mainMenu = bar
    }
}
