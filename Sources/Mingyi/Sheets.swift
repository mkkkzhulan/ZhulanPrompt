import AppKit
import ClarifyCore
import SwiftUI

private struct SheetHeading: View {
    var title: String
    var caption: String
    @Environment(\.dismiss) var dismiss
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 21, weight: .semibold)).foregroundStyle(Color.deep)
                Text(caption).font(.callout).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            IconAction("xmark", "关闭") { dismiss() }.keyboardShortcut(.cancelAction)
        }
    }
}

struct CloudSheet: View {
    @ObservedObject var desk: Desk
    @ViewState private var full = false
    @ViewState private var includeMaterial = true
    @ViewState private var includePreference = true
    @ViewState private var includeChoices = true
    private var proposal: Submission {
        Submission(
            desk.request, questions: desk.questions, material: includeMaterial, preference: includePreference,
            decisions: includeChoices)
    }
    var body: some View {
        let plan = proposal
        let safe = plan.message
        VStack(alignment: .leading, spacing: 15) {
            SheetHeading(title: "发送前核对", caption: "由本机 Codex 调用 " + Codex.model + "。只优化文字，不执行指令。")
            HStack(spacing: 14) {
                if !desk.request.facts.isEmpty { Toggle("补充材料", isOn: $includeMaterial) }
                if !desk.request.guidance.isEmpty { Toggle("我的表达偏好", isOn: $includePreference) }
                if !desk.request.decisions.isEmpty || !desk.request.skipped.isEmpty {
                    Toggle("选择记录", isOn: $includeChoices)
                }
                Spacer()
                Toggle("显示完整指令", isOn: $full)
            }
            .toggleStyle(.checkbox).font(.callout)
            Writer(
                text: .constant(full ? (safe ?? "请返回脱敏后再试") : plan.preview), placeholder: "本次材料", font: 13,
                editable: false
            )
            .padding(15).card()
            VStack(alignment: .leading, spacing: 6) {
                Label("使用现有 ChatGPT 额度，单次生成限 95 秒。不会切换到付费 API。", systemImage: "info.circle")
                Label("只发送上面选定的内容与固定整理规则。服务端处理与留存以账号设置为准。", systemImage: "lock.shield")
                if !plan.omitted.isEmpty {
                    Text("已移除" + plan.omitted.joined(separator: "、") + "。其他栏位里的相同文字仍会发送。")
                        .foregroundStyle(Color.warningInk)
                }
                if desk.privateNow { Text("无痕只影响本机历史。点下方确认后，本次内容仍会发往模型服务。").foregroundStyle(Color.warningInk) }
                if safe == nil { Text("请返回，移除敏感信息或减少材料。").foregroundStyle(Color.warningInk) }
            }
            .font(.system(size: 12)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
            HStack {
                TextAction("返回修改或脱敏", "chevron.left", .plain) {
                    desk.modal = nil
                    desk.phase = .write
                }
                Spacer()
                TextAction("取消") { desk.modal = nil }
                TextAction("确认并精修", "sparkles", .solid) { desk.send(plan) }.disabled(safe == nil)
            }
        }
        .padding(23).frame(width: 556, height: 488).background(Color.wash)
    }
}

struct PreferencesView: View {
    @ObservedObject var desk: Desk
    @ViewState var settings: Preferences
    @ViewState private var trusted = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeading(title: "明意设置", caption: "保存后，新的需求会沿用这些偏好。当前明确要求始终优先。")
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    Caption("默认写法")
                    Grid(alignment: .leading, horizontalSpacing: 15, verticalSpacing: 13) {
                        GridRow {
                            option("追问", $settings.depth)
                            option("语气", $settings.voice)
                        }
                        GridRow {
                            option("语言", $settings.language)
                            option("交给", $settings.target)
                        }
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        TextField("例如，先说结论，写清下一步。请勿输入隐私。", text: $settings.guidance, axis: .vertical).lineLimit(1...3)
                            .textFieldStyle(.roundedBorder)
                        if !Privacy.canShare(settings.guidance) || settings.guidance.count > 320 {
                            Text("请移除敏感内容，并将偏好控制在 320 字内。").font(.caption).foregroundStyle(Color.warningInk)
                        }
                    }
                    Divider()
                    HStack {
                        option("外观", $settings.appearance).frame(width: 180)
                        Spacer()
                        Toggle("保存普通历史", isOn: $settings.saveHistory)
                    }
                    Text("普通草稿自动保存在此 Mac。关闭后新内容不再写入，原有记录保留。敏感识别可能遗漏，处理私人内容请先切换无痕。")
                        .font(.caption).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        TextAction("打开本机数据位置", "folder", .plain, small: true) {
                            let base = desk.store.root
                            NSWorkspace.shared.open(
                                FileManager.default.fileExists(atPath: base.path)
                                    ? base : base.deletingLastPathComponent())
                        }
                        Spacer()
                        Text("明意 " + Release.version).font(.caption).foregroundStyle(Color.dim)
                    }
                    Divider()
                    HStack {
                        Toggle("全局快捷窗口", isOn: $settings.shortcut)
                        Spacer()
                        Picker("⌃⌥", selection: $settings.shortcutKey) {
                            ForEach(Shortcut.keys.keys.sorted(), id: \.self) { key in Text(key).tag(key) }
                        }
                        .frame(width: 105).disabled(!settings.shortcut)
                    }
                    Text(
                        "在原应用选中尚未发送的文字，按 Control + Option + \(settings.shortcutKey)。不授予辅助功能时，可用右键「服务」或手动粘贴。不监听常规按键或剪贴板。"
                    )
                    .font(.system(size: 12)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Label(
                            trusted ? "已允许读取选区" : "未授予辅助功能", systemImage: trusted ? "checkmark.circle" : "hand.raised"
                        )
                        .font(.callout).foregroundStyle(Color.dim)
                        Spacer()
                        TextAction("查看系统设置", "arrow.up.right", .quiet, small: true) {
                            if let url = URL(
                                string:
                                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                            {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
                .padding(17).card()
            }
            .scrollBounceBehavior(.basedOnSize)
            HStack {
                TextAction("恢复默认", "arrow.counterclockwise", .plain) { settings = Preferences() }
                Spacer()
                TextAction("取消") { desk.modal = nil }
                TextAction("保存", "checkmark", .solid) { desk.apply(settings) }
                    .disabled(!Privacy.canShare(settings.guidance) || settings.guidance.count > 320)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 532, height: 555).background(Color.wash)
        .onAppear { trusted = AXIsProcessTrusted() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = AXIsProcessTrusted()
        }
    }
}

struct HelpView: View {
    @ObservedObject var desk: Desk
    @ViewState private var copied = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeading(title: "留在原来的对话里", caption: "在能加载明意技能的 Codex 对话中，把下面任意一句放在需求前面。也可让它整理上一条需求。")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    item("理清后就在这里做", "$mingyi 理清后直接在这里做。")
                    item("逐题访谈", "$mingyi 从一个真实使用场景问起，每次只问我一个问题，等我回答后再继续。")
                    item("让我先确认方向", "$mingyi 先说你理解的目标，等我确认后在这里做。")
                    item("只要一份成稿", "$mingyi 只优化，不执行。")
                    item("本次对话一直这样", "$mingyi 这个对话以后都先理清再直接做，只有影响结果的选择才问我。")
                    item(
                        "其他模型也能用 · 本对话约定",
                        "本对话请先用已有信息理清目标、限制和交付物。要求清楚就直接在这里做，只问会改变结果的选择。只要优化或方案时就停在那一步。代拟给别人的任务只交文稿，不代为操作。保留原话里的阶段和权限，不编造事实。"
                    )
                    Text("成稿页的「带回原对话」会复制带有明意唤起词的正文。请粘贴到已有对话，工作台不会读取或发送聊天记录。")
                    Text("已打开的会话可能需要刷新技能列表。未加载时也可以直接说「用现有上下文理清需求后，在这里继续做」。")
                        .font(.callout).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
                    Divider()
                    Caption("在其他应用里使用", "macwindow")
                    Text(
                        "在支持文本服务的编辑框选中一段文字，用右键「服务 → 用明意整理选中内容」。也可在明意运行时按 ⌃⌥\(desk.prefs.shortcutKey) 打开快捷窗口。预览后选择复制或替换，发送由你决定。"
                    )
                    Caption("本机还是 Codex", "sparkles")
                    Text("⌘↩ 在本机整理。⇧⌘↩ 先核对再预览，确认后才交给 Codex 精修。Esc 可停止。选中原话里不能改动的一段，点「锁定原句」可逐字保留。成稿页按 ⇧⌘D 看改动，⇧⌘C 复制正文。")
                    Caption("使用系统听写", "mic")
                    Text("在输入框使用系统听写。转写后先核对名称、数字和单位。听写的联网情况依系统和语言而定，私人信息建议手动输入。")
                }
                .font(.system(size: 13)).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 6)
            }
        }
        .padding(23).frame(width: 524, height: 516).background(Color.wash)
    }
    private func item(_ name: String, _ phrase: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.deep)
                Text(phrase).font(.callout).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer()
            TextAction(
                copied == phrase ? "已复制" : "复制", copied == phrase ? "checkmark" : "doc.on.doc", .highlight,
                small: true
            ) {
                if desk.copy(phrase) { copied = phrase }
            }
        }
        .padding(12).card(corner: 11)
    }
}

struct ExportView: View {
    @ObservedObject var desk: Desk
    @ViewState private var package = false
    @ViewState private var original = false
    private var text: String {
        package ? Export.handoff(desk.focusedRecord, includeInput: original) : desk.result?.body ?? ""
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeading(title: "导出到文件", caption: "只写入你指定的位置。导出前请核对敏感内容。")
            HStack {
                Picker("导出", selection: $package) {
                    Text("仅正文").tag(false)
                    Text("交接说明").tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 205)
                Spacer()
                if package { Toggle("同时附原话", isOn: $original) }
            }
            Writer(text: .constant(text), placeholder: "导出预览", font: 14, editable: false).padding(15).card()
            if desk.privateNow {
                Text("这是无痕内容。保存文件会在所选位置留下副本。").font(.caption).foregroundStyle(Color.warningInk)
            }
            HStack {
                TextAction("取消") { desk.modal = nil }
                Spacer()
                TextAction("另存为 Markdown", "square.and.arrow.down", .solid) {
                    let body = text
                    let title = package ? "明意-交接说明" : "明意-" + desk.request.output.rawValue + "指令"
                    desk.modal = nil
                    DispatchQueue.main.async { desk.export(body, as: title) }
                }
            }
        }
        .padding(22).frame(width: 520, height: 462).background(Color.wash)
    }
}
