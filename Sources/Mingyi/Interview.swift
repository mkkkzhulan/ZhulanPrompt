import ClarifyCore
import SwiftUI

struct Interview: View {
    @ObservedObject var desk: Desk
    @ViewState private var showOriginal = false
    private var visible: [Question] { desk.visibleQuestions }
    private var canRefine: Bool {
        desk.canSubmit && desk.privacy == .normal && !desk.incompletePrivateInput && !desk.editingPrivateBody
    }
    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(
                        desk.isEditingAnswers
                            ? "核对已选答案" : visible.isEmpty ? "可以出稿了" : visible.count == 1 ? "先弄清这一点" : "先确认这几项"
                    )
                    .font(.system(size: desk.quick ? 19 : 24, weight: .semibold)).foregroundStyle(Color.deep)
                    Spacer()
                    Text("\(desk.answerSet.count) / \(desk.questions.count) 项已处理")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.lake)
                }
                Button {
                    showOriginal.toggle()
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Image(systemName: "quote.opening")
                        Text(desk.request.input).frame(maxWidth: .infinity, alignment: .leading)
                            .lineLimit(showOriginal ? 6 : 1)
                        Image(systemName: showOriginal ? "chevron.up" : "chevron.down").font(.caption)
                    }
                    .foregroundStyle(Color.dim).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("展开或收起原话")
            }
            .padding(.horizontal, desk.quick ? 22 : 32).padding(.vertical, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    if !desk.answerSet.isEmpty && !desk.isEditingAnswers {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(desk.answerSet) { q in
                                Button {
                                    desk.isEditingAnswers = true
                                } label: {
                                    HStack(spacing: 7) {
                                        Image(
                                            systemName: desk.request.skipped.contains(q.id)
                                                ? "minus.circle" : "checkmark.circle.fill")
                                        Text(desk.request.decisions[q.id] ?? ("已跳过 · " + q.text)).lineLimit(2)
                                        Spacer()
                                        Image(systemName: "pencil")
                                    }
                                    .foregroundStyle(Color.lake).font(.callout).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).help("修改已选答案")
                            }
                        }
                        .padding(14).background(Color.mist, in: RoundedRectangle(cornerRadius: 12))
                    }
                    ForEach(visible) { q in
                        QuestionCard(desk: desk, question: q)
                    }
                    if visible.isEmpty && !desk.isEditingAnswers {
                        Text(!desk.request.skipped.isEmpty ? "跳过的选择仍然待定，不视为授权。" :
                            desk.preparingRefinement ? "下一步先看发送预览，确认后才会交给 Codex。" :
                            "这些选择只用于本次需求。你可以回改，或直接生成正文。")
                            .font(.system(size: 13)).foregroundStyle(Color.dim)
                    }
                    if !desk.isEditingAnswers && !visible.isEmpty
                        && desk.questions.count > desk.answerSet.count + visible.count {
                        Text(Conversation.oneAtATime(desk.request) ? "逐题访谈 · 答完这一题再继续。" : "部分问题会在下一轮出现。")
                            .font(.caption).foregroundStyle(Color.dim)
                    }
                }
                .padding(.horizontal, desk.quick ? 22 : 32).padding(.bottom, 22).frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            Divider()
            HStack(spacing: 9) {
                if desk.quick { IconAction("chevron.backward", "返回原文") { desk.phase = .write } }
                if desk.mayDiscardRevision {
                    IconAction("arrow.uturn.left.circle", "撤销本次回改并返回已保存的正文") { desk.discardRevision() }
                }
                if !desk.answerSet.isEmpty {
                    TextAction(
                        desk.isEditingAnswers ? "完成回改" : "回改",
                        desk.isEditingAnswers ? "checkmark" : "arrow.uturn.backward", .plain, small: true
                    ) { desk.isEditingAnswers.toggle() }
                }
                if !desk.outstanding.isEmpty {
                    TextAction("先出草稿", "", .plain, small: true) { desk.finishLocal() }
                }
                Spacer(minLength: 0)
                if desk.preparingRefinement && desk.outstanding.isEmpty {
                    TextAction("本机出稿", "", .plain, small: true) { desk.finishLocal() }
                    TextAction("预览精修", "sparkles", .solid, small: desk.quick) { desk.preview() }
                        .disabled(!canRefine).keyboardShortcut(.return, modifiers: .command)
                } else {
                    if desk.cloudQuestions || desk.outstanding.isEmpty {
                        TextAction("Codex 精修", "sparkles", .quiet, small: desk.quick) { desk.preview() }
                            .disabled(!canRefine)
                    }
                    if !desk.outstanding.isEmpty {
                        TextAction(visible.count == 1 ? "本题按推荐" : "本轮按推荐", "checkmark", .solid, small: desk.quick) {
                            desk.recommended()
                        }
                        .disabled(!visible.contains { Rules.recommendation($0) != nil && desk.request.decisions[$0.id] == nil && !desk.request.skipped.contains($0.id) })
                        .keyboardShortcut(.return, modifiers: .command)
                    } else {
                        TextAction("生成正文", "arrow.right", .solid, small: desk.quick) { desk.finishLocal() }
                            .keyboardShortcut(.return, modifiers: .command)
                    }
                }
            }
            .padding(.horizontal, desk.quick ? 16 : 26).padding(.vertical, 15)
        }
    }
}
private struct QuestionCard: View {
    @ObservedObject var desk: Desk
    let question: Question
    @ViewState private var multi = false
    @ViewState private var checked = Set<String>()
    @ViewState private var custom = ""
    @ViewState private var editing = false
    var body: some View {
        let selected = desk.request.decisions[question.id]
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                Text(question.text).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.deep)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if multi || question.allowsMultiple {
                    TextAction(multi ? "单选" : "多选", "", .plain, small: true) {
                        multi.toggle()
                        let split = splitAnswer(selected)
                        checked = split.checked
                        custom = multi ? split.other : selected ?? ""
                    }
                }
                TextAction(desk.request.skipped.contains(question.id) ? "已跳过" : "跳过", "", .plain, small: true) {
                    desk.answer(question, nil)
                }
            }
            Text(question.reason).font(.system(size: 13)).foregroundStyle(Color.dim).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            if Rules.recommendation(question) == nil {
                Label("这一项请单独选择，也可以跳过。", systemImage: "hand.raised").font(.caption).foregroundStyle(Color.warningInk)
            }
            ForEach(Array(question.options.enumerated()), id: \.offset) { index, item in
                let on = multi ? checked.contains(item) : selected == item
                Button {
                    if multi {
                        if on {
                            checked.remove(item)
                        } else {
                            if question.id == "speed", let unsure = question.options.first {
                                if index == 0 { checked.removeAll() } else { checked.remove(unsure) }
                            }
                            checked.insert(item)
                        }
                    } else {
                        desk.answer(question, item)
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(
                            systemName: multi
                                ? (on ? "checkmark.square.fill" : "square")
                                : (on ? "checkmark.circle.fill" : "circle")
                        )
                        .foregroundStyle(on ? Color.lake : Color.dim)
                        Text(item).font(.system(size: 13)).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 2)
                        if index == 0 && Rules.recommendation(question) != nil {
                            Text("推荐").font(.system(size: 11, weight: .medium)).foregroundStyle(Color.lake)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Color.lake.opacity(0.10), in: Capsule())
                        }
                    }
                    .foregroundStyle(Color.deep).padding(.horizontal, 12).padding(.vertical, 9).frame(minHeight: 38)
                    .background(on ? Color.mist : Color.wash, in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if editing || multi || (selected != nil && !question.options.contains(selected!)) {
                HStack(spacing: 9) {
                    TextField(multi ? "其他补充（可选）" : "按你的想法回答", text: $custom, axis: .vertical)
                        .textFieldStyle(.plain).lineLimit(1...5).padding(10).card(corner: 8)
                        .onSubmit { save() }
                    TextAction("确定", "checkmark", .highlight, small: true) { save() }
                        .disabled(custom.trim.isEmpty && (!multi || checked.isEmpty))
                }
            } else {
                TextAction("自己补充", "plus", .plain, small: true) { editing = true }
            }
        }
        .padding(desk.quick ? 15 : 19).card()
        .onAppear {
            guard let selected, !question.options.contains(selected) else { return }
            custom = selected
        }
    }
    private func splitAnswer(_ value: String?) -> (checked: Set<String>, other: String) {
        var rest = value ?? ""
        var choices = Set<String>()
        for item in question.options {
            if rest == item {
                choices.insert(item)
                rest = ""
                break
            }
            if rest.hasPrefix(item + "、") {
                choices.insert(item)
                rest = String(rest.dropFirst(item.count + 1))
            }
        }
        return (choices, rest)
    }
    private func save() {
        var pieces = multi ? question.options.filter { checked.contains($0) } : []
        if !custom.trim.isEmpty { pieces.append(custom.trim) }
        if !pieces.isEmpty { desk.answer(question, pieces.joined(separator: "、")) }
    }
}
extension Question {
    fileprivate var allowsMultiple: Bool {
        ["reference", "priority", "check", "challenge", "speed", "audience"].contains(id)
    }
}
