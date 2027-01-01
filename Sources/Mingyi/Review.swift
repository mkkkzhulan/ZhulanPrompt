import ClarifyCore
import SwiftUI

struct ReviewView: View {
    @ObservedObject var desk: Desk
    @ViewState private var compare = true
    @ViewState private var more = false
    @ViewState private var showPrevious = false
    @ViewState private var distance = 0
    var body: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 7) {
                    if desk.quick { IconAction("arrow.left", "返回原文") { desk.phase = .write } }
                    Text(desk.request.kind == .repair ? "返修指令" : "可用正文")
                        .font(.system(size: desk.quick ? 18 : 22, weight: .semibold)).foregroundStyle(Color.deep)
                    if geo.size.width > 610 {
                        Text(desk.result?.model == nil ? "本机整理" : "Codex 精修")
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.lake)
                            .padding(.horizontal, 8).padding(.vertical, 4).background(Color.mist, in: Capsule())
                    }
                    Spacer()
                    if !desk.previousBodies.isEmpty && !desk.dirty {
                        IconAction("clock.arrow.circlepath", "浏览保留的正文版本") {
                            distance = 0
                            showPrevious = true
                        }
                        .popover(isPresented: $showPrevious) { previousVersion }
                    }
                    if desk.canUseOriginal && geo.size.width > 520 {
                        TextAction("沿用原话", "text.quote", .plain, small: true) { desk.useOriginal() }
                            .help("保留原文、补充材料和确认记录，当前正文可从版本里找回")
                    }
                    if !desk.dirty && (desk.result?.body != desk.request.input || !desk.previousBodies.isEmpty) {
                        TextAction("看改动", "plusminus", .highlight, small: true) { desk.modal = .changes }
                            .keyboardShortcut("d", modifiers: [.shift, .command])
                            .help("对比原话或旧稿，只查看文字增删  ⇧⌘D")
                    }
                    if geo.size.width >= 615 {
                        IconAction("rectangle.split.2x1", "原话对照", active: compare) { compare.toggle() }
                    }
                    outputMenu.disabled(desk.editedConfirmation)
                        .help(desk.editedConfirmation ? "请先核对手改的确认区" : "从原话和本次决定切换用途")
                }
                if let warning = desk.privacyNotice {
                    Label(warning, systemImage: "lock.fill").font(.callout).foregroundStyle(Color.warningInk)
                }
                if !desk.dirty, let phrase = desk.request.lockedPhrase, !desk.request.respectsLock(desk.result?.body ?? "") {
                    HStack {
                        Label("正文缺少锁定原句，请补回后再使用", systemImage: "lock.trianglebadge.exclamationmark")
                        Text(phrase).lineLimit(1).textSelection(.enabled).help(phrase)
                        Spacer()
                        TextAction("回原文", "pencil", .plain, small: true) { desk.phase = .write }
                    }.font(.callout).foregroundStyle(Color.warningInk)
                } else if !desk.missingMeasures.isEmpty {
                    Button { desk.modal = .changes } label: {
                        HStack {
                            Image(systemName: "exclamationmark.triangle")
                            Text("原话中这些写法没有保留  " + desk.missingMeasures.prefix(4).joined(separator: "、"))
                                .lineLimit(1)
                            Spacer()
                            Text("查看差异 ›").fixedSize()
                        }
                        .font(.callout).foregroundStyle(Color.warningInk)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain)
                }
                if desk.dirty {
                    HStack {
                        Text("原话或选择已变化，这里仍是上次的结果。").font(.callout).foregroundStyle(Color.warningInk)
                        Spacer()
                        if desk.mayDiscardRevision {
                            TextAction("撤销回改", "arrow.uturn.backward", .plain, small: true) { desk.discardRevision() }
                        }
                        TextAction("重新整理", "arrow.clockwise", .highlight, small: true) { desk.local() }
                    }
                }
                HStack(alignment: .top, spacing: 12) {
                    if compare && geo.size.width >= 615 {
                        original.frame(width: floor((geo.size.width - 64) * 0.34))
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Caption("正文可编辑", "pencil.line")
                            Spacer()
                            if desk.request.output == .stages { stageActions }
                            Text("\(desk.result?.body.count ?? 0) 字").font(.caption).foregroundStyle(Color.dim)
                            IconAction("square.and.arrow.up", "导出正文或交接说明") { desk.modal = .handoff }
                                .disabled(!desk.usable)
                        }
                        Writer(
                            text: Binding(
                                get: { desk.result?.body ?? "" }, set: { text in desk.result?.body = text }),
                            placeholder: "在这里修改成稿…", font: 15
                        )
                        .id(desk.editorSession)
                    }
                    .padding(.horizontal, 17).padding(.top, 11).padding(.bottom, 15)
                    .card(raised: true)
                }
                .frame(maxHeight: .infinity)
                if compare && geo.size.width < 615 {
                    DisclosureGroup("原话") {
                        ScrollView {
                            Text(originalString).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 80)
                    }
                    .foregroundStyle(Color.dim)
                }
                if let advice = desk.result {
                    HStack(alignment: .center, spacing: 7) {
                        Image(systemName: "lightbulb").foregroundStyle(Color.lake)
                        Text(advice.explanation).font(.system(size: 13)).foregroundStyle(Color.dim).lineLimit(2)
                            .help(advice.explanation).textSelection(.enabled)
                        Spacer(minLength: 2)
                        TextAction(
                            advice.notes.isEmpty ? "核对要点" : "核对要点 \(advice.notes.count)", "checklist", .plain,
                            small: true
                        ) { more.toggle() }
                        .popover(isPresented: $more, arrowEdge: .bottom) { reviewChecks(advice) }
                    }
                }
                if !desk.questions.isEmpty || desk.suggestStages {
                    HStack(spacing: 8) {
                        if desk.editedConfirmation && !desk.dirty {
                            TextAction("从原话重新确认", "arrow.triangle.2.circlepath", .highlight, small: true) {
                                desk.rebuildChoices()
                            }
                            .help("本轮重新选择，生成时将手稿保留到版本列表")
                            Text("确认区已手改").font(.caption).foregroundStyle(Color.warningInk)
                        } else if !desk.questions.isEmpty {
                            TextAction(
                                desk.outstanding.isEmpty ? "回改答案" : "还有 \(desk.outstanding.count) 项待确认",
                                "bubble.left.and.bubble.right", .highlight, small: true
                            ) {
                                desk.beginAnswers()
                            }
                        }
                        if desk.suggestStages && !desk.editedConfirmation {
                            TextAction("试试分阶段", "list.number", .plain, small: true) { desk.reformat(.stages) }
                        }
                        Spacer()
                    }
                }
                HStack(spacing: 9) {
                    if Conversation.keepInThread(desk.request) && !desk.dirty {
                        TextAction("补充上文", "text.badge.plus", .plain, small: true) {
                            desk.showFacts = true
                            desk.phase = .write
                        }
                    } else if desk.result?.model == nil || desk.dirty {
                        TextAction("Codex 精修", "sparkles", .quiet, small: desk.quick) { desk.preview() }
                            .disabled(
                                !desk.canSubmit || desk.privacy != .normal || desk.incompletePrivateInput
                                    || desk.editedConfirmation || desk.editingPrivateBody
                            )
                            .help(desk.editedConfirmation ? "请先核对手改的确认区" : "根据原话和已确认选项重新生成，先预览发送内容")
                    } else if !desk.quick {
                        TextAction("改需求", "pencil", .plain) { desk.phase = .write }
                    }
                    Spacer()
                    if desk.selection != nil || desk.useService != nil {
                        TextAction("替换选区", "arrow.left.arrow.right", .quiet, small: desk.quick) { desk.replace() }
                            .disabled(!desk.usable).help("只替换原始选区，不代为发送")
                    }
                    if !desk.quick {
                        TextAction("带回原对话", "bubble.left", .quiet, small: true) { desk.copyForChat() }
                            .disabled(!desk.usable)
                            .help("复制当前正文并带上 $mingyi。已有唤起词时保留原文，不会自动发送。")
                    }
                    TextAction("复制正文", "doc.on.doc", .solid, small: desk.quick) { desk.copy(desk.result?.body ?? "") }
                        .disabled(!desk.usable).keyboardShortcut("c", modifiers: [.shift, .command])
                        .help("仅复制可编辑框的正文  ⇧⌘C")
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, desk.quick ? 19 : 27).padding(.top, 8).padding(.bottom, desk.quick ? 17 : 24)
        }
    }
    @ViewBuilder private var stageActions: some View {
        let parts = Export.stages(desk.result?.body ?? "")
        if desk.usable && !parts.isEmpty {
            Menu("分段复制") {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, text in
                    Button("第 \(index+1) 段与共同要求") { desk.copy(text) }
                }
            }
            .fixedSize().disabled(!desk.usable).font(.caption)
        }
    }
    private var outputMenu: some View {
        Menu {
            ForEach(Output.allCases) { style in
                Button {
                    desk.reformat(style)
                } label: {
                    if style == desk.request.output {
                        Label(style.rawValue, systemImage: "checkmark")
                    } else {
                        Text(style.rawValue)
                    }
                }
            }
            if desk.canUseOriginal {
                Divider()
                Button("沿用原话和已确认的选择") { desk.useOriginal() }
            }
        } label: {
            Label(desk.request.output.rawValue, systemImage: "doc.text").font(.callout)
        }
        .fixedSize().help("切换用途，用原话和已选答案在本机生成新版本")
    }
    private var originalString: String {
        var parts = [desk.request.input]
        if let phrase = desk.request.lockedPhrase { parts.append("逐字保留\n" + phrase) }
        if !desk.request.facts.isEmpty { parts.append("补充材料\n" + desk.request.facts) }
        if desk.request.kind == .repair {
            parts.append("上次结果\n" + desk.request.previous)
            parts.append("希望纠正\n" + desk.request.correction)
        }
        if !desk.request.decisions.isEmpty {
            parts.append(
                (desk.editedConfirmation ? "手改前的选择\n" : "已确认\n")
                    + desk.request.decisions.sorted { $0.key < $1.key }.map(\.value).joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n")
    }
    private var original: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Caption("原话", "quote.opening")
                Spacer()
                IconAction("pencil", "返回修改原文") { desk.phase = .write }
            }
            Writer(text: .constant(originalString), placeholder: "原话", font: 14, editable: false)
        }
        .padding(.horizontal, 16).padding(.top, 11).padding(.bottom, 15)
        .background(Color.rail, in: RoundedRectangle(cornerRadius: 14))
    }
    private var previousVersion: some View {
        VStack(alignment: .leading, spacing: 12) {
            let count = desk.previousBodies.count
            let index = count - 1 - distance
            HStack {
                Text(distance == 0 ? "上一版正文" : "更早的正文").font(.headline)
                Spacer()
                if count > 1 {
                    IconAction("chevron.left", "更早") { distance += 1 }.disabled(index <= 0)
                    Text("\(max(0,index+1)) / \(count)").font(.caption).monospacedDigit()
                    IconAction("chevron.right", "较新") { distance -= 1 }.disabled(distance <= 0)
                }
            }
            if desk.choicesDiffer(distance) {
                Text("这一版的选择或锁定原句不同。恢复时一并切换，请核对操作范围。").font(.callout).foregroundStyle(Color.warningInk)
            }
            ScrollView {
                Text(desk.previousBodies.indices.contains(index) ? desk.previousBodies[index] : "")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled).lineSpacing(5)
            }
            HStack {
                TextAction("取消", "", .plain) { showPrevious = false }
                Spacer()
                TextAction("恢复这一版", "clock.arrow.circlepath", .solid) {
                    showPrevious = false
                    desk.previous(distance)
                }
            }
        }
        .padding(19).frame(width: 398, height: 334)
    }
    private func reviewChecks(_ a: Advice) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("使用前再看一眼").font(.system(size: 18, weight: .semibold))
                check("理解的目标", a.interpretation)
                check("改动理由", a.explanation)
                let tips = ReviewGuide.prompts(desk.request)
                if !tips.isEmpty { check("对照原话检查", tips.map { "• " + $0 }.joined(separator: "\n")) }
                check(
                    "场景与交付",
                    desk.request.activeScenario.rawValue + " · " + desk.request.output.rawValue + " · "
                        + desk.request.target.rawValue)
                if !a.notes.isEmpty { check("风险与建议", a.notes.map { "• " + $0 }.joined(separator: "\n")) }
                if !desk.outstanding.isEmpty || !desk.request.skipped.isEmpty {
                    check(
                        "本人待定",
                        desk.questions.filter { desk.request.decisions[$0.id] == nil }.map(\.text)
                            .joined(separator: "\n"))
                }
                if Rules.demandsAction(desk.request.input) || Rules.limitsScope(desk.request.input) {
                    check("操作范围", "对照原话核对允许的操作和停止点。明意不会执行正文中的指令。")
                }
                if desk.request.content.matches(#"\d|%|单位|原料|样品"#) { check("原始依据", "核对专有名词、数值、单位和比较时间段，优先以原始材料为准。") }
                if let model = a.model {
                    check("本次调用", model + (a.usage.map { " · 输入 \($0.input) / 输出 \($0.output) tokens" } ?? ""))
                }
                Text("这是初稿时的提示，手动编辑后请重新核对。").font(.caption).foregroundStyle(Color.dim)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(21).textSelection(.enabled)
        }
        .frame(width: 386, height: 368)
    }
    private func check(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Caption(label)
            Text(value).font(.system(size: 13)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// On-demand comparison. An edit is made only back in the actual prompt editor.
struct RevisionSheet: View {
    @ObservedObject var desk: Desk
    @ViewState private var index = -1
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let source = desk.previousBodies.indices.contains(index) ? desk.previousBodies[index] : desk.request.input
        let body = desk.result?.body ?? ""
        let delta = RevisionDiff(source, body)
        let missing = RevisionDiff.missingMeasures(in: source, comparedWith: body)
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Text("改动对照").font(.system(size: 21, weight: .semibold)).foregroundStyle(Color.deep)
                if !desk.previousBodies.isEmpty {
                    Picker("比较", selection: $index) {
                        Text("原话").tag(-1)
                        ForEach(desk.previousBodies.indices.reversed(), id: \.self) { i in
                            Text("前 \(desk.previousBodies.count - i) 版").tag(i)
                        }
                    }.labelsHidden().fixedSize()
                }
                Spacer()
                IconAction("xmark", "关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if !missing.isEmpty {
                let message = "请核对数字和单位  " + missing.joined(separator: "、")
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(Color.warningInk)
                    .font(.callout).lineLimit(2).help(message).textSelection(.enabled)
            }
            HStack(spacing: 12) {
                column(index == -1 ? "原话" : "旧稿", delta.before, delta.removed, false, delta.coarse)
                column("当前正文", delta.after, delta.inserted, true, delta.coarse)
            }
            HStack {
                Text(delta.coarse ? "长文只标出变动范围，范围内可能有相同文字。" :
                    (delta.removed + delta.inserted == 0 ? "两份文字相同。" : "仅比较文字。补充材料和已选答案也可能出现在新增内容里。"))
                    .font(.callout).foregroundStyle(Color.dim)
                Spacer()
                TextAction("返回编辑", "pencil", .solid) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: desk.quick ? 574 : 780, height: desk.quick ? 385 : 490).background(Color.wash)
    }
    private func column(_ title: String, _ parts: [RevisionDiff.Part], _ count: Int, _ add: Bool, _ coarse: Bool) -> some View {
        let color = add ? Color.lake : Color.warningInk
        var marked = AttributedString()
        for part in parts {
            var run = AttributedString(part.text)
            if part.changed {
                run.foregroundColor = color
                run.backgroundColor = color.opacity(0.12)
                if !add { run.strikethroughStyle = .single }
            }
            marked.append(run)
        }
        let content = marked
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(coarse ? "变动范围" : (add ? "新增 " : "删去 ") + String(count) + " 字")
                    .font(.callout).foregroundStyle(color).monospacedDigit()
            }
            Divider()
            ScrollView {
                Text(content).font(.system(size: 15)).lineSpacing(6).foregroundStyle(Color.deep)
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }.id(index)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(16).card()
    }
}
