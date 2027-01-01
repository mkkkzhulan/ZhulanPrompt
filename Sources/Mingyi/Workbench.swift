import AppKit
import ClarifyCore
import SwiftUI

struct Workbench: View {
    @ObservedObject var desk: Desk
    var body: some View {
        HStack(spacing: 0) {
            if !desk.quick && !desk.collapsed {
                Sidebar(desk: desk).frame(width: 213)
                Rectangle().fill(Color.edge).frame(width: 1)
            }
            VStack(spacing: 0) {
                topBar
                if !desk.error.isEmpty {
                    HStack(spacing: 7) {
                        Image(systemName: "exclamationmark.circle")
                        Text(desk.error).font(.callout)
                        Spacer()
                        IconAction("xmark", "关闭提示") { desk.error = "" }
                    }
                    .foregroundStyle(Color.warningInk).padding(.horizontal, 14).padding(.vertical, 5)
                    .background(Color.orange.opacity(0.10))
                }
                if desk.phase == .write { ComposeView(desk: desk) }
                if desk.phase == .ask { Interview(desk: desk) }
                if desk.phase == .review { ReviewView(desk: desk) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.wash.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if !desk.notice.isEmpty {
                Text(desk.notice).font(.callout.weight(.medium)).foregroundStyle(Color.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Color.black.opacity(0.84), in: Capsule())
                    .padding(.bottom, 9).allowsHitTesting(false)
            }
        }
        .overlay {
            if desk.loading {
                ZStack {
                    Color.black.opacity(0.16).ignoresSafeArea()
                    HStack(spacing: 18) {
                        ProgressView().controlSize(.regular)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Codex 正在精修").font(.headline)
                            Text("只处理已确认的文字，可随时停止。").font(.caption).foregroundStyle(Color.dim)
                        }
                        TextAction("停止", "stop.fill") { desk.stop() }.keyboardShortcut(.cancelAction)
                    }
                    .padding(23).card(raised: true).shadow(radius: 20)
                }
            }
        }
        .sheet(item: $desk.modal) { modal in
            switch modal {
            case .cloud: CloudSheet(desk: desk)
            case .preferences: PreferencesView(desk: desk, settings: desk.prefs)
            case .help: HelpView(desk: desk)
            case .handoff: ExportView(desk: desk)
            case .changes: RevisionSheet(desk: desk)
            }
        }
        .alert(
            "移到废纸篓？",
            isPresented: Binding(get: { desk.deleteTarget != nil }, set: { if !$0 { desk.deleteTarget = nil } }),
            presenting: desk.deleteTarget
        ) { item in
            Button("移到废纸篓", role: .destructive) { desk.forget(item) }
            Button("取消", role: .cancel) {}
        } message: { item in
            Text("只移除本机的这条记录和它的历史版本。\n" + item.request.title)
        }
        .onChange(of: desk.request) { _, _ in desk.touch() }
        .onChange(of: desk.result?.body) { _, _ in desk.touch() }
        .tint(Color.lake).preferredColorScheme(desk.theme)
        .background(WindowTheme(appearance: desk.prefs.appearance))
    }
    private var topBar: some View {
        HStack(spacing: 10) {
            if desk.quick {
                Logo(size: 23)
                Text(desk.fromApp.isEmpty ? "明意 · 快捷整理" : desk.fromApp + " 的选区").font(.headline).lineLimit(1)
            } else {
                IconAction("sidebar.left", "切换侧边栏") { desk.collapsed.toggle() }
                if desk.phase != .write {
                    TextAction("原文", "chevron.left", .plain, small: true) {
                        desk.phase = .write
                        desk.focusKey = UUID()
                    }
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Color.dim)
                }
                Text(desk.phase == .write ? "工作台" : desk.phase == .ask ? "确认需求" : "对照修改")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.deep)
                if desk.collapsed { IconAction("square.and.pencil", "新建需求") { desk.reset() } }
            }
            Spacer()
            if !desk.quick {
                IconAction(desk.star ? "star.fill" : "star", "收藏本条", active: desk.star) { desk.toggleFavorite() }
                    .disabled(desk.privateNow || desk.incompletePrivateInput || desk.request.input.trim.isEmpty)
            }
            TextAction(
                desk.privateNow ? "无痕" : "本机历史", desk.privateNow ? "eye.slash" : "internaldrive",
                desk.privateNow ? .highlight : .plain, small: true
            ) { desk.togglePrivate() }
            .help("切换无痕模式。无痕不保存本机历史。")
            if !desk.quick { IconAction("questionmark.circle", "使用帮助") { desk.modal = .help } }
        }
        .padding(.horizontal, desk.quick ? 18 : 22).padding(.top, desk.quick ? 4 : 12)
        .frame(height: desk.quick ? 44 : 59)
    }
}

private struct WindowTheme: NSViewRepresentable {
    var appearance: Appearance
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        let next: NSAppearance.Name? = appearance == .auto ? nil : (appearance == .light ? .aqua : .darkAqua)
        DispatchQueue.main.async { [weak view] in
            guard let win = view?.window, win.appearance?.name != next else { return }
            win.appearance = next.flatMap { NSAppearance(named: $0) }
        }
    }
}
private struct Sidebar: View {
    @ObservedObject var desk: Desk
    @ViewState private var query = ""
    @ViewState private var fav = false
    var filtered: [Record] {
        desk.history.filter { r in
            (!fav || r.starred)
                && (query.isEmpty || r.request.input.localizedCaseInsensitiveContains(query)
                    || (r.result?.body.localizedCaseInsensitiveContains(query) ?? false))
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                Logo(size: 37)
                VStack(alignment: .leading, spacing: 1) {
                    Text("明意").font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.deep)
                    Text("CLARIFY").font(.system(size: 9, weight: .bold)).tracking(1.6).foregroundStyle(Color.lake)
                }
            }
            .padding(.top, 30).padding(.bottom, 24).padding(.horizontal, 9)
            Button {
                desk.reset()
                query = ""
                fav = false
            } label: {
                HStack {
                    Image(systemName: "plus")
                    Text("新建需求")
                    Spacer()
                    Text("⌘ N").font(.caption).opacity(0.76)
                }
            }
            .buttonStyle(ClickStyle(mode: .solid)).keyboardShortcut("n").padding(.bottom, 20)
            HStack {
                Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(Color.dim)
                TextField("搜索本机记录", text: $query).textFieldStyle(.plain).font(.system(size: 12))
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10).frame(height: 33)
            .background(Color.paper.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Text(fav ? "我的收藏" : "最近使用").foregroundStyle(Color.dim).font(.system(size: 12, weight: .medium))
                Spacer()
                IconAction(fav ? "star.fill" : "star", "只看收藏", active: fav) { fav.toggle() }
            }
            .padding(.leading, 7).padding(.top, 13).padding(.bottom, 2)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if filtered.isEmpty {
                        Text(query.isEmpty ? (fav ? "点击星标保存常用指令" : "普通草稿会保存在这里") : "未找到相关记录")
                            .font(.system(size: 12)).foregroundStyle(Color.dim).padding(7)
                    }
                    ForEach(filtered) { rec in
                        HistoryRow(desk: desk, record: rec)
                    }
                }
            }
            Divider().padding(.vertical, 11)
            Button {
                desk.modal = .help
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "command").font(.system(size: 13))
                    Text("在原对话里用").font(.system(size: 13))
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.system(size: 10))
                }
                .padding(.horizontal, 8).frame(height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Color.lake)
            Button {
                desk.modal = .preferences
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "slider.horizontal.3")
                    Text("设置")
                    Spacer()
                    Text("⌘ ,").font(.caption)
                }
                .padding(.horizontal, 8).frame(height: 34).contentShape(Rectangle())
            }
            .buttonStyle(.plain).keyboardShortcut(",", modifiers: [.command]).foregroundStyle(Color.dim)
        }
        .padding(.horizontal, 15).padding(.bottom, 14).frame(maxHeight: .infinity)
        .background(Color.rail.ignoresSafeArea())
    }
}
private struct HistoryRow: View {
    @ObservedObject var desk: Desk
    let record: Record
    @ViewState var over = false
    var body: some View {
        Button {
            desk.open(record)
        } label: {
            HStack(spacing: 8) {
                Image(
                    systemName: record.starred
                        ? "star.fill" : (record.result == nil ? "pencil.line" : "text.alignleft")
                )
                .font(.system(size: 12)).foregroundStyle(record.starred ? Color.orange : Color.dim).frame(width: 15)
                Text(record.request.title).lineLimit(1).truncationMode(.tail).font(.system(size: 12.5))
                    .foregroundStyle(Color.deep)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 33)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(
                        record.id == desk.current ? Color.lake.opacity(0.11) : over ? Color.dim.opacity(0.08) : .clear
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.help(record.request.title)
        .contextMenu {
            Button("打开") { desk.open(record) }
            if record.generatedFor == nil, let result = record.result, record.request.respectsLock(result.body) {
                Button("复制成稿") { desk.copy(result.body) }
            }
            Button("作为新需求") { desk.startCopy(record) }
            Divider()
            Button("移到废纸篓", role: .destructive) { desk.deleteTarget = record }
        }
    }
}
struct ComposeView: View {
    @ObservedObject var desk: Desk
    @ViewState private var options = false
    var body: some View {
        GeometryReader { geo in
            let compact = desk.quick || geo.size.height < 580 || desk.request.kind == .repair || desk.showFacts
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !desk.quick {
                        HStack {
                            VStack(alignment: .leading, spacing: 9) {
                                Text(desk.request.kind == .repair ? "哪里做偏了？" : "今天想让 AI 帮你做什么？")
                                    .font(.system(size: compact ? 24 : 29, weight: .semibold))
                                    .foregroundStyle(Color.deep)
                                if !compact {
                                    Text("本机整理不联网。需要改写或翻译时，选 Codex 精修，确认后才发送。").font(.system(size: 14)).foregroundStyle(Color.dim)
                                }
                            }
                            Spacer()
                        }
                        .padding(.bottom, compact ? 17 : 24)
                    }
                    HStack(spacing: 8) {
                        ForEach(Kind.allCases) { kind in
                            Button {
                                desk.changeKind(kind)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: kind == .compose ? "square.and.pencil" : "arrow.uturn.backward")
                                    Text(kind == .compose ? "整理需求" : "纠正结果")
                                }
                            }
                            .buttonStyle(
                                ClickStyle(mode: kind == desk.request.kind ? .highlight : .plain, small: true))
                        }
                        Spacer()
                        if !desk.request.input.isEmpty {
                            Text("\(desk.request.input.count) 字").font(.caption).foregroundStyle(Color.dim)
                        }
                    }
                    .padding(.bottom, 11)
                    VStack(spacing: 0) {
                        if desk.request.kind == .compose {
                            Writer(
                                text: $desk.request.input, placeholder: "像平时说话一样写在这里，想保留的细节也一起告诉我…", font: 16,
                                focus: desk.focusKey, action: { desk.local() }, escape: { desk.stop() },
                                connect: { [weak owner = desk] in owner?.sourceEditor = $0 }
                            )
                            .id(desk.editorSession)
                            .frame(
                                height: desk.quick
                                    ? 132 : desk.showFacts ? 122 : min(237, max(145, geo.size.height * 0.305))
                            )
                            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 10)
                            .onChange(of: desk.request.input) { _, _ in desk.changedInput() }
                        } else {
                            repairInputs
                        }
                        if let phrase = desk.request.lockedPhrase {
                            HStack(spacing: 7) {
                                Image(systemName: "lock.fill")
                                Text("逐字保留").fontWeight(.medium)
                                Text(phrase).lineLimit(1).truncationMode(.middle).help(phrase)
                                Spacer()
                                IconAction("xmark", "解除锁定") { desk.request.lock(nil) }
                            }
                            .font(.callout).foregroundStyle(Color.lake)
                            .padding(.horizontal, 10).background(Color.mist, in: RoundedRectangle(cornerRadius: 8))
                            .padding(.horizontal, 15).padding(.bottom, 6)
                        }
                        if desk.showFacts {
                            Divider().padding(.horizontal, 16)
                            Writer(
                                text: $desk.request.facts, placeholder: "补充背景、已有证据或不能改的地方…", font: 14,
                                action: { desk.local() }
                            )
                            .frame(height: 72).padding(17)
                            .onChange(of: desk.request.facts) { _, _ in desk.changedInput() }
                        }
                        HStack(spacing: 7) {
                            if !desk.quick && geo.size.width > 630 {
                                TextAction(
                                    desk.showFacts ? "收起材料" : desk.request.facts.isEmpty ? "补充材料" : "已附材料",
                                    desk.showFacts ? "chevron.up" : "text.badge.plus",
                                    desk.showFacts || !desk.request.facts.isEmpty ? .highlight : .plain, small: true
                                ) { desk.showFacts.toggle() }
                            } else {
                                IconAction(
                                    "text.badge.plus", desk.showFacts ? "折叠补充材料" : "补充材料与限制",
                                    active: desk.showFacts || !desk.request.facts.isEmpty
                                ) { desk.showFacts.toggle() }
                            }
                            if desk.request.kind == .compose {
                                if !desk.request.input.isEmpty {
                                    TextAction(desk.request.lockedPhrase == nil ? "锁定原句" : "重选原句", "lock", .plain, small: true) {
                                        desk.lockSelection()
                                    }
                                    .help("先选中一段文字，精修时逐字保留，最多 300 字")
                                }
                                IconAction("mic", "系统听写") { startDictation() }
                                if !desk.quick && desk.request.input.trim.isEmpty {
                                    Text("系统听写").font(.system(size: 12)).foregroundStyle(Color.dim)
                                }
                            }
                            Spacer()
                            Drop(icon: "scope", value: $desk.request.scenario, name: "任务场景")
                                .onChange(of: desk.request.scenario) { _, _ in desk.changedInput() }
                            Drop(icon: "dial.low", value: $desk.request.depth, name: "追问程度")
                            Drop(icon: "doc.text", value: $desk.request.output, name: "成稿用途")
                            IconAction("slider.horizontal.3", "语气、语言、目标模型", active: options) { options.toggle() }
                                .popover(isPresented: $options, arrowEdge: .bottom) { OptionsView(desk: desk) }
                        }
                        .padding(.horizontal, 13).padding(.bottom, 11)
                    }
                    .card(corner: 17, raised: true)
                    if desk.privacy != .normal || desk.incompletePrivateInput {
                        Label(
                            desk.privacy == .normal ? "可能含未写完的联系方式或凭据，暂停外发和保存。" : desk.privacy.message,
                            systemImage: "lock.fill"
                        )
                        .foregroundStyle(Color.warningInk)
                        .font(.callout).padding(.top, 12)
                    } else if desk.request.language != .chinese {
                        Text("翻译与双语请用 Codex 精修。本机只整理原语言。").font(.caption).foregroundStyle(Color.dim).padding(.top, 9)
                    } else if !desk.showFacts && !desk.request.facts.isEmpty {
                        Text("已附 \(desk.request.facts.count) 字补充材料。点左下角展开。").font(.caption).foregroundStyle(Color.dim)
                            .padding(.top, 9)
                    }
                    HStack(spacing: 10) {
                        if desk.quick && desk.request.input.isEmpty {
                            TextAction("粘贴", "doc.on.clipboard", .plain, small: true) {
                                desk.request.input = NSPasteboard.general.string(forType: .string) ?? ""
                            }
                        } else if !desk.quick {
                            if desk.result != nil {
                                TextAction("看上版成稿", "clock.arrow.circlepath", .plain, small: true) {
                                    desk.phase = .review
                                }
                            } else {
                                Text(inputHint)
                                    .font(.system(size: 12)).foregroundStyle(Color.dim).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        TextAction("Codex 精修", "sparkles", .quiet) { desk.preview() }
                            .disabled(!desk.canSubmit || desk.privacy != .normal || desk.incompletePrivateInput)
                            .help("⇧⌘↩ 先核对需求和发送内容，确认后才使用现有额度")
                        TextAction("本机整理  ⌘↩", "arrow.up", .solid) { desk.local() }.disabled(!desk.canSubmit)
                            .help("不联网，按本机规则检查和整理")
                    }
                    .padding(.top, 16)
                    if !desk.quick && desk.request.kind == .compose && desk.request.input.trim.isEmpty
                        && !desk.showFacts
                    {
                        examples.padding(.top, compact ? 24 : 35)
                    }
                    if desk.quick && desk.selection == nil && desk.useService == nil {
                        Text(desk.fromApp.isEmpty ? "可直接粘贴。若要读取选区，请在“设置”里查看辅助功能权限。" : "当前应用未提供可写选区，完成后请复制正文。")
                            .font(.caption).foregroundStyle(Color.dim).padding(.top, 16)
                    }
                }
                .frame(maxWidth: 720).padding(.horizontal, desk.quick ? 21 : 42)
                .padding(.top, desk.quick ? 9 : compact ? 16 : min(86, max(32, geo.size.height * 0.105)))
                .padding(.bottom, 30).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
    private var inputHint: String {
        guard !desk.request.input.trim.isEmpty else { return desk.request.depth.summary }
        if Conversation.keepInThread(desk.request) { return "这句要接上文 · 保留原话，复制回原对话" }
        let category = desk.request.activeScenario
        if category == .life && desk.request.scenario == .automatic { return desk.request.depth.summary }
        return category.rawValue + " · " + desk.request.depth.summary
    }
    private var repairInputs: some View {
        VStack(alignment: .leading, spacing: 11) {
            Caption("最初想做什么")
            Writer(text: $desk.request.input, placeholder: "原来的需求…", font: 14, focus: desk.focusKey).frame(height: 48)
            Divider()
            Caption("上次的回答或交付")
            Writer(text: $desk.request.previous, placeholder: "贴出有偏差的片段，不必粘贴整个对话。", font: 14).frame(height: 62)
            Divider()
            Caption("这次改哪里")
            Writer(text: $desk.request.correction, placeholder: "哪些地方保留？哪部分需要重做？", font: 14, action: { desk.local() })
                .frame(height: 56)
        }
        .padding(18).id(desk.editorSession)
        .onChange(of: desk.request.previous) { _, _ in desk.changedInput() }
        .onChange(of: desk.request.correction) { _, _ in desk.changedInput() }
        .onChange(of: desk.request.input) { _, _ in desk.changedInput() }
    }
    private var examples: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Caption("从一个例子开始")
                Spacer()
                Menu("更多示例") {
                    ForEach(Sample.allCases.filter { !Sample.featured.contains($0) }) { sample in
                        Button {
                            desk.useSample(sample)
                        } label: {
                            Label(sample.rawValue, systemImage: sample.icon)
                        }
                    }
                }
                .font(.caption).menuStyle(.borderlessButton).fixedSize().foregroundStyle(Color.lake)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 10), count: 4), spacing: 10)
            {
                ForEach(Sample.featured) { sample in
                    Button {
                        desk.useSample(sample)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: sample.icon).foregroundStyle(Color.lake)
                            Text(sample.rawValue)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.left").font(.system(size: 10)).foregroundStyle(Color.dim)
                        }
                    }
                    .buttonStyle(ClickStyle(mode: .quiet))
                }
            }
        }
    }
    private func startDictation() {
        let responder = NSApp.keyWindow?.firstResponder
        if let view = responder as? NSTextView, view.isEditable,
            view.responds(to: NSSelectorFromString("startDictation:"))
        {
            view.perform(NSSelectorFromString("startDictation:"), with: nil)
        } else {
            desk.toast("在输入框按系统听写快捷键，或从“编辑”菜单开始听写")
            desk.focusKey = UUID()
        }
    }
}

struct OptionsView: View {
    @ObservedObject var desk: Desk
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("本次偏好").font(.headline)
            option("交给谁使用", $desk.request.target)
            option("表达风格", $desk.request.voice)
            option("输出语言", $desk.request.language)
            Text("目标模型决定指令写法。英语和双语输出使用 Codex 精修。").font(.caption).foregroundStyle(Color.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(19).frame(width: 270)
    }
}
func option<T: Choice>(_ label: String, _ choice: Binding<T>) -> some View where T.AllCases: RandomAccessCollection {
    Picker(label, selection: choice) { ForEach(T.allCases) { item in Text(item.displayName).tag(item) } }
}
