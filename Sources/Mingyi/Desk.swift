import AppKit
import ClarifyCore
import SwiftUI
import UniformTypeIdentifiers

enum Screen { case write, ask, review }
enum Modal: String, Identifiable {
    case cloud, preferences, help, handoff, changes
    var id: String { rawValue }
}
enum Sample: String, CaseIterable, Identifiable {
    case kickoff = "启动项目"
    case software = "改进软件"
    case brief = "整理周报"
    case fix = "纠正跑偏"
    case transfer = "跨机接手"
    case audit = "外盘核对"
    case research = "研究证据"
    case pitch = "竞品机会"
    case creative = "看板设计"
    case comparison = "同比口径"
    static let featured: [Sample] = [.kickoff, .software, .brief, .fix]
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .kickoff: return "bubble.left.and.bubble.right"
        case .software: return "macwindow"
        case .brief: return "doc.text"
        case .fix: return "arrow.uturn.backward"
        case .transfer: return "arrow.left.arrow.right"
        case .audit: return "externaldrive"
        case .research: return "chart.xyaxis.line"
        case .pitch: return "lightbulb"
        case .creative: return "rectangle.on.rectangle"
        case .comparison: return "chart.bar"
        }
    }
    var request: Request {
        switch self {
        case .kickoff: return Request("开始推进样品研究与评价平台的搭建。")
        case .software: return Request("最近工作台打开有点慢，帮我看看怎么优化，原来的功能都要保留。")
        case .brief: return Request("把这周的工作整理成周报。新版已做完，测试发现两个问题，周五还要和设计组确认细节。")
        case .fix:
            var r = Request("帮我看看这批资料有没有重复，先列出清单，不要动原件。")
            r.kind = .repair
            r.previous = "已按名称匹配，建议直接删除同名文件。"
            r.correction = "同名不一定是同一份，重新区分能确认重复和需要人工核对的文件，仍然只列清单。"
            return r
        case .audit: return Request("帮我整理一下这批外盘资料，看看有没有缺的。上次有一批允许补齐，这次还没定。")
        case .research:
            var r = Request("这两张 DSC 曲线峰的位置不一样。帮我看看，能不能说明新样品更稳定？")
            r.scenario = .science
            return r
        case .pitch:
            var r = Request("同类新品最近挺多，想看看有什么机会。先帮我判断值不值得继续投入。")
            r.scenario = .innovation
            return r
        case .creative:
            var r = Request("帮我想一个家用看板，参考这张图的科技感。日常只想一眼看到每个房间有没有设备开着。")
            r.scenario = .life
            return r
        case .comparison:
            return Request("把今年前十个月和去年全年的两组数字做成一页汇报，给负责人看同比。")
        case .transfer:
            var r = Request("这个项目现在在 M1 上开发，后面要在 M5 上接着做。给下一位开发者一段接手说明。")
            r.output = .transfer
            return r
        }
    }
}
@MainActor
final class Desk: ObservableObject {
    @Published var request = Request() {
        didSet {
            missingCache = nil
            requestPrivacy = nil
            requestPartial = nil
            currentSensitive = nil
        }
    }
    @Published var result: Advice? {
        didSet {
            currentSensitive = nil
            missingCache = nil
            bodyPrivacy = nil
            partialBody = nil
        }
    }
    @Published var phase: Screen = .write {
        willSet {
            if newValue != .ask { preparingRefinement = false }
            if phase != newValue && newValue != .review && phase != .write && result != nil && !loading && !detached {
                // Finish the outgoing edit before a new input can take ownership of the debounce timer.
                save()
            }
        }
    }
    @Published var modal: Modal?
    @Published var loading = false
    @Published var notice = ""
    @Published var error = ""
    @Published var prefs = Preferences()
    @Published var history: [Record] = []
    @Published var current = UUID()
    @Published var editorSession = UUID()
    @Published var incognito = false
    @Published var star = false
    @Published var questions: [Question] = []
    @Published var previousBodies: [String] = [] { didSet { versionsSensitive = nil } }
    @Published var collapsed = false
    @Published var fromApp = ""
    @Published var showFacts = false
    @Published var focusKey = UUID()
    @Published var selection: SelectionTicket?
    @Published var deleteTarget: Record?
    @Published var isEditingAnswers = false
    @Published private(set) var preparingRefinement = false
    weak var sourceEditor: NSTextView?
    var onCloseQuick: (() -> Void)?
    var useService: ((String) -> Void)?
    var didSaveSettings: (() -> Void)?
    let quick: Bool
    let store: Library
    private var originalRequest: Request? { didSet { currentSensitive = nil } }
    private var decisionSource: Request?
    private var previousSettings = [DraftContext?]() { didSet { versionsSensitive = nil } }
    private var previousSupplements = [Supplement?]() { didSet { versionsSensitive = nil } }
    private var currentSupplement: Supplement? {
        guard let previousSupplement, let adjustmentBase, !detached else { return nil }
        return Supplement(base: adjustmentBase.request, text: previousSupplement)
    }
    var mayDiscardRevision: Bool { dirty && !detached && originalRequest != nil }
    private var currentVersion: DraftContext? {
        guard let originalRequest else { return nil }
        var context = DraftContext(originalRequest)
        context.questions = result?.questions
        context.sourceModel = result?.model
        return context
    }
    var previousChoicesDiffer: Bool { choicesDiffer(0) }
    func choicesDiffer(_ distance: Int) -> Bool {
        let i = previousSettings.count - 1 - distance
        guard previousSettings.indices.contains(i), let context = previousSettings[i] else {
            return !previousBodies.isEmpty
        }
        return context.decisions != request.decisions || context.skipped != request.skipped
            || context.lockedPhrase != request.lockedPhrase
    }
    private var previousSupplement: String? { didSet { currentSensitive = nil } }
    private var detached = false { didSet { currentSensitive = nil } }
    private var provisional: (id: UUID, prior: Record?)?
    private var adjustmentBase: (body: String, request: Request)? { didSet { currentSensitive = nil } }
    private var draftWork: DispatchWorkItem?
    private var cancelKey: StopSignal?
    private var generation = UUID()
    private var latestToast = UUID()

    init(store: Library = Library(), quick: Bool = false) {
        self.store = store
        self.quick = quick
        do { prefs = try store.loadPreferences() } catch { self.error = "无法读取偏好，使用默认值。" }
        request = prefs.blank()
        incognito = quick || !prefs.saveHistory
        if !quick { reload() }
    }
    var theme: ColorScheme? {
        switch prefs.appearance {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
    // Cache only verdicts for repeated UI reads. Saving and sending independently
    // screen the complete data again, with no reliance on the view's cache.
    private var requestPrivacy: Privacy?
    private var bodyPrivacy: Privacy?
    private var partialBody: Bool?
    private var requestPartial: Bool?
    var incompletePrivateInput: Bool {
        if let requestPartial { return requestPartial }
        let value = Privacy.unfinishedPrivateField(request.content)
        requestPartial = value
        return value
    }
    private var currentSensitive: Bool?
    private var versionsSensitive: Bool?
    var privacy: Privacy {
        if let requestPrivacy { return requestPrivacy }
        let level = Privacy.assess(request.content)
        requestPrivacy = level
        return level
    }
    var currentBodyPrivacy: Privacy {
        if let bodyPrivacy { return bodyPrivacy }
        let value = Privacy.assess(result?.body ?? "")
        bodyPrivacy = value
        return value
    }
    var editingPrivateBody: Bool {
        guard !detached, let result else { return false }
        if currentBodyPrivacy != .normal { return true }
        if partialBody == nil { partialBody = Privacy.unfinishedPrivateField(result.body) }
        return partialBody == true
    }
    var privacyNotice: String? {
        if currentBodyPrivacy == .credential { return "成稿疑似含凭据。请先移除，当前修改不会保存。" }
        if currentBodyPrivacy == .internalData { return "这份成稿可能敏感，当前修改不留历史。已有版本不变。" }
        if partialBody == nil { partialBody = Privacy.unfinishedPrivateField(result?.body ?? "") }
        if partialBody == true || incompletePrivateInput { return "可能含未写完的联系方式或凭据，当前修改仅在内存保留。" }
        if !incognito && prefs.saveHistory && !quick && privateNow { return "材料或旧版可能敏感，本次不写入历史。" }
        return nil
    }
    var privateNow: Bool {
        if incognito || quick || !prefs.saveHistory { return true }
        if currentSensitive == nil { currentSensitive = focusedRecord.currentSensitive }
        if currentSensitive == true { return true }
        if versionsSensitive == nil { versionsSensitive = focusedRecord.versionsSensitive }
        return versionsSensitive != false
    }
    private var missingCache: [String]?
    var missingMeasures: [String] {
        guard !dirty, let result, request.kind == .compose else { return [] }
        if let missingCache { return missingCache }
        let issues = RevisionDiff.missingMeasures(in: request.input, comparedWith: result.body)
        missingCache = issues
        return issues
    }
    var dirty: Bool { result != nil && (detached || originalRequest != request) }
    var cloudQuestions: Bool { questions.contains { $0.id.hasPrefix("ai.") } }
    var suggestStages: Bool {
        request.kind == .compose && request.output == .general && !Conversation.keepInThread(request)
            && ![.undecided, .interview, .confirmation].contains(ProjectKickoff.detect(request))
            && (request.input.count > 230
                || request.input.hasAny([
                    "分阶段", "交接", "接手", "迁移", "接着做", "再验证", "分几步", "继续开发", "多步骤", "先开发", "搭建", "做一个项目",
                ]))
    }
    var answerSet: [Question] {
        questions.filter { request.decisions[$0.id] != nil || request.skipped.contains($0.id) }
    }
    var outstanding: [Question] { Rules.pending(request, in: questions) }
    var visibleQuestions: [Question] {
        if isEditingAnswers {
            if Conversation.oneAtATime(request) && !answerSet.isEmpty { return answerSet }
            return questions.filter { q in
                q.prerequisite.map { request.decisions[$0] != nil } ?? true
            }
        }
        // The visible round is also the exact set eligible for accepting recommendations.
        return Array(outstanding.prefix(Conversation.oneAtATime(request) ? 1 : 3))
    }
    var canSubmit: Bool { request.valid && !loading && privacy != .credential }
    var usable: Bool {
        guard let text = result?.body, !text.trim.isEmpty, !loading, !dirty else { return false }
        return currentBodyPrivacy != .credential && request.respectsLock(text)
    }
    var focusedRecord: Record {
        var rec = Record(request, detached ? nil : result)
        if dirty && !detached { rec.generatedFor = originalRequest }
        rec.id = current
        rec.starred = star
        rec.drafts = previousBodies
        if !previousSettings.isEmpty { rec.draftContexts = previousSettings }
        rec.supplement = currentSupplement
        if previousSupplements.contains(where: { $0 != nil }) { rec.draftSupplements = previousSupplements }
        return rec
    }
    func reload() {
        do {
            let (all, bad) = try store.load()
            history = all
            if bad > 0 { error = "有 \(bad) 条本地记录无法显示，已保留原件。" }
        } catch { self.error = "读取历史失败，已保留原有文件。" }
    }
    func apply(_ new: Preferences) {
        do { try store.save(new) } catch {
            self.error = error.localizedDescription
            return
        }
        let pristine = request == prefs.blank() && result == nil && !showFacts
        let enabling = !prefs.saveHistory && new.saveHistory
        prefs = new
        if pristine { request = prefs.blank() }
        if !new.saveHistory || quick {
            incognito = true
            withdrawProvisional()
        } else if enabling && pristine {
            incognito = false
        }
        modal = nil
        didSaveSettings?()
        toast("已保存，默认设置用于新需求")
    }
    func toast(_ text: String) {
        let id = UUID()
        latestToast = id
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { [weak self] in
            if self?.latestToast == id { self?.notice = "" }
        }
    }
    private func withdrawProvisional() {
        guard let entry = provisional else { return }
        history.removeAll { $0.id == entry.id }
        if let prior = entry.prior {
            history.append(prior)
            history.sort { $0.modified > $1.modified }
        }
        provisional = nil
    }
    func touch() {
        draftWork?.cancel()
        guard !privateNow, !request.input.trim.isEmpty else {
            withdrawProvisional()
            return
        }
        guard !loading else { return }
        let work = DispatchWorkItem { [weak self] in self?.save(typing: true) }
        draftWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }
    func save(typing: Bool = false) {
        draftWork?.cancel()
        guard !privateNow, !request.input.trim.isEmpty else {
            withdrawProvisional()
            return
        }
        var rec = focusedRecord
        let holdPartial = Privacy.unfinishedPrivateField(request.content)
        if holdPartial && !typing {
            withdrawProvisional()
            return
        }
        if let cached = history.first(where: { $0.id == current }) {
            rec.modified = cached.modified
            if rec == cached && provisional?.id != current { return }
        }
        rec.modified = Date()
        // Do not commit fragments while a user is still composing an unsubmitted request.
        if typing && (holdPartial || (rec.result == nil && !rec.starred && phase == .write)) {
            if provisional?.id != current {
                withdrawProvisional()
                provisional = (current, history.first { $0.id == current })
            }
            history.removeAll { $0.id == current }
            history.insert(rec, at: 0)
            return
        }
        do {
            try store.save(rec, privateMode: false)
            provisional = nil
            history.removeAll { $0.id == rec.id }
            history.insert(rec, at: 0)
        } catch { self.error = "无法保存到本机。" + error.localizedDescription }
    }
    func togglePrivate() {
        if quick || !prefs.saveHistory {
            toast("快捷窗口或关闭历史时，内容仅在本次保留。")
            return
        }
        if privacy != .normal {
            toast("检测到敏感信息，已自动停止留存。")
            return
        }
        draftWork?.cancel()
        withdrawProvisional()
        incognito.toggle()
        if incognito {
            current = UUID()
            star = false
            toast("从现在起不留历史，原有历史不变")
        } else {
            current = UUID()
            toast("已开启本机留存，当前内容也将保存")
            touch()
        }
    }
    func toggleFavorite() {
        guard !privateNow, !incompletePrivateInput, !request.input.trim.isEmpty else { return }
        star.toggle()
        save()
        toast(star ? "已收藏" : "已取消收藏")
    }
    func forget(_ rec: Record) {
        if provisional?.id == rec.id && provisional?.prior == nil {
            withdrawProvisional()
            reset(skipSave: true)
            toast("已清除未保存的草稿")
            return
        }
        do {
            if provisional?.id == rec.id { provisional = nil }
            try store.trash(rec.id)
            history.removeAll { $0.id == rec.id }
            if current == rec.id { reset(skipSave: true) }
            toast("已移到废纸篓")
        } catch { self.error = "这条记录未移除，请检查文件是否仍在。" }
    }
    func reset(_ next: Request? = nil, skipSave: Bool = false) {
        stop(quiet: true)
        if !skipSave { save() }
        withdrawProvisional()
        draftWork?.cancel()
        current = UUID()
        editorSession = UUID()
        detached = false
        previousSupplement = nil
        adjustmentBase = nil
        result = nil
        previousBodies = []
        originalRequest = next
        request = next ?? prefs.blank()
        decisionSource = next
        previousSettings = []
        previousSupplements = []
        star = false
        questions = []
        error = ""
        notice = ""
        phase = .write
        modal = nil
        showFacts = !request.facts.isEmpty
        isEditingAnswers = false
        focusKey = UUID()
    }
    func lockSelection() {
        guard phase == .write, !loading, request.kind == .compose, let editor = sourceEditor,
            editor.window != nil, !editor.hasMarkedText(), editor.string.utf16.elementsEqual(request.input.utf16),
            let range = Range(editor.selectedRange(), in: request.input), !range.isEmpty else {
            toast("先在原话里选中需要逐字保留的文字")
            return
        }
        let phrase = String(request.input[range])
        guard request.lock(phrase) else { toast("请选中 1 至 300 字的连续原文"); return }
        error = ""
    }
    func changeKind(_ kind: Kind) {
        guard kind != request.kind else { return }
        request.lock(nil)
        request.kind = kind
        changedInput()
        questions = []
        request.decisions = [:]
        request.skipped = []
        phase = .write
        error = ""
        focusKey = UUID()
    }
    func startCopy(_ record: Record) {
        var copy = record.request
        copy.lock(nil)
        copy.decisions = [:]
        copy.skipped = []
        copy.facts = ""
        copy.previous = ""
        copy.correction = ""
        copy.kind = .compose
        copy.guidance = prefs.guidance
        reset(copy)
        toast("只沿用原话和写法，请重新核对范围与权限")
    }
    func useSample(_ sample: Sample) {
        reset(sample.request)
        toast("已填入示例，可先修改")
    }
    func open(_ rec: Record) {
        guard rec.id != current else {
            if !mayDiscardRevision { phase = result == nil ? .write : .review }
            return
        }
        reset(rec.request)
        current = rec.id
        star = rec.starred
        result = rec.result
        originalRequest = rec.generatedFor ?? rec.request
        previousBodies = rec.drafts
        incognito = !prefs.saveHistory || quick
        if let settings = rec.draftContexts, settings.count == previousBodies.count {
            previousSettings = settings
        } else {
            previousSettings = Array(repeating: nil, count: previousBodies.count)
        }
        if let items = rec.draftSupplements, items.count == previousBodies.count {
            previousSupplements = items
        } else {
            previousSupplements = Array(repeating: nil, count: previousBodies.count)
        }
        if let result, let source = originalRequest {
            if result.model != nil {
                adjustmentBase = (result.body, source)
            } else if let added = rec.supplement {
                previousSupplement = added.text
                var base = result.body
                if let span = base.range(of: added.text, options: .backwards) { base.removeSubrange(span) }
                adjustmentBase = (base, added.base.applying(to: source))
            }
        }
        questions = rec.result?.questions.isEmpty == false ? rec.result!.questions : Rules.questions(request)
        if let old = rec.generatedFor, stageChoiceChanged(from: old) { clearStageFollowUps() }
        phase = rec.generatedFor != nil && !questions.isEmpty ? .ask : rec.result == nil ? .write : .review
        isEditingAnswers = phase == .ask
    }
    func endSession() {
        let wasPrivate = privateNow || incompletePrivateInput
        stop(quiet: true)
        save()
        if wasPrivate {
            reset(skipSave: true)
            incognito = quick || !prefs.saveHistory
        }
    }
    func clearAnswers() {
        request.decisions = [:]
        request.skipped = []
        questions = []
        isEditingAnswers = false
    }
    func changedInput() {
        guard let saved = decisionSource ?? originalRequest else { return }
        if request.input != saved.input || request.facts != saved.facts || request.scenario != saved.scenario
            || request.kind != saved.kind || request.previous != saved.previous
            || request.correction != saved.correction
        {
            decisionSource = request
            if !detached && result != nil {
                if !quick {
                    current = UUID()
                    star = false
                }
                previousBodies = []
                previousSettings = []
                previousSupplements = []
                previousSupplement = nil
                detached = true
            }
            adjustmentBase = nil
            if !questions.isEmpty || !request.decisions.isEmpty || !request.skipped.isEmpty { clearAnswers() }
        }
    }
    private func requireChoiceReview() -> Bool {
        guard editedConfirmation && phase != .ask else { return false }
        phase = .review
        error = "确认区已手改，不能安全合并新旧答案。可保留手稿，或从原话重新确认。"
        return true
    }
    func local() {
        preparingRefinement = false
        error = ""
        guard !loading else { return }
        changedInput()
        guard request.issue == nil, privacy != .credential else {
            error = privacy == .credential ? privacy.message : (request.issue ?? "请补齐内容。")
            return
        }
        guard !requireChoiceReview() else { return }
        if phase != .ask {
            let next = Rules.questions(request)
            let confirmed = questions.filter { old in
                !next.contains(where: { $0.id == old.id })
                    && (request.decisions[old.id] != nil || request.skipped.contains(old.id))
            }
            questions = next + confirmed
            isEditingAnswers = false
        }
        if !outstanding.isEmpty {
            phase = .ask
            decisionSource = request
            if result == nil { originalRequest = request }
            return
        }
        finishLocal()
    }
    func finishLocal() {
        changedInput()
        guard !requireChoiceReview() else { return }
        guard request.issue == nil, privacy != .credential else {
            error = request.issue ?? privacy.message
            return
        }
        if let prior = adjustmentBase, cloudQuestions, !editedConfirmation {
            var comparable = request
            comparable.decisions = prior.request.decisions
            comparable.skipped = prior.request.skipped
            if comparable == prior.request
                && prior.request.decisions.allSatisfy({ request.decisions[$0.key] == $0.value })
            {
                let additions = questions.compactMap { q -> String? in
                    guard let a = request.decisions[q.id], a != prior.request.decisions[q.id] else { return nil }
                    return "- " + q.text + "\n  " + a
                }
                if !additions.isEmpty {
                    let supplement = "\n\n以下补充以本次确认为准\n" + additions.joined(separator: "\n")
                    let updated = prior.body + supplement
                    let notes = questions.filter { request.decisions[$0.id] == nil }.map(\.text)
                    publish(
                        Advice(
                            updated, explanation: "保留精修稿，在本机追加刚确认的条件。",
                            interpretation: result?.interpretation ?? request.input, notes: notes),
                        supplement: supplement)
                    return
                }
                if request.decisions == prior.request.decisions, var unchanged = result {
                    unchanged.body = prior.body
                    publish(unchanged)
                    return
                }
            }
        }
        publish(Composer.compose(request, questions: questions))
    }
    func publish(_ advice: Advice, supplement: String? = nil) {
        if !detached, let previous = result?.body, previous != advice.body, !previous.trim.isEmpty {
            previousSupplements = Array((previousSupplements + [currentSupplement]).suffix(12))
            previousBodies = Array((previousBodies + [previous]).suffix(12))
            previousSettings = Array((previousSettings + [currentVersion]).suffix(12))
        }
        originalRequest = request
        decisionSource = request
        detached = false
        previousSupplement = supplement
        if supplement == nil && advice.model == nil { adjustmentBase = nil }
        if advice.model != nil {
            adjustmentBase = (advice.body, request)
            previousSupplement = nil
        }
        result = advice
        phase = .review
        error = ""
        isEditingAnswers = false
        if advice.model != nil {
            questions = questions.filter { request.decisions[$0.id] != nil || request.skipped.contains($0.id) }
            questions += advice.questions.filter { q in !questions.contains { $0.id == q.id } }
        }
        result?.questions = questions
        save()
    }
    func discardRevision() {
        guard mayDiscardRevision, let originalRequest else { return }
        request = originalRequest
        decisionSource = request
        phase = .review
        isEditingAnswers = false
        questions = result?.questions ?? []
        save()
    }
    var editedConfirmation: Bool {
        guard let result, let section = previousSupplement, !detached else { return false }
        guard !section.isEmpty, let span = result.body.range(of: section),
            result.body.range(of: section, range: span.upperBound..<result.body.endIndex) == nil,
            result.body.components(separatedBy: "以下补充以本次确认为准").count == 2
        else { return true }
        // Appending text on the same line edits the last answer. Keep a later
        // handwritten paragraph, but never carry over such a changed answer.
        let rest = result.body[span.upperBound...]
        return !rest.isEmpty && rest.first?.isNewline != true
    }
    func rebuildChoices() {
        guard editedConfirmation && !dirty else { return }
        // Keep the old supplement with its body until the user produces a new version.
        error = ""
        for q in questions where q.id.hasPrefix("ai.") {
            request.decisions[q.id] = nil
            request.skipped.remove(q.id)
        }
        isEditingAnswers = true
        phase = .ask
    }
    func beginAnswers() {
        guard !requireChoiceReview() else { return }
        if let result, !dirty {
            if result.model != nil {
                adjustmentBase = (result.body, request)
                previousSupplement = nil
            } else if let prior = adjustmentBase, let added = previousSupplement {
                if let span = result.body.range(of: added, options: .backwards) {
                    var base = result.body
                    base.removeSubrange(span)
                    adjustmentBase = (base, prior.request)
                } else {
                    error = "手动修改过确认区。请先核对旧选择，避免在新稿里保留相反要求。"
                    return
                }
            }
        }
        isEditingAnswers = outstanding.isEmpty
        phase = .ask
    }
    func answer(_ q: Question, _ text: String?) {
        if q.id.hasPrefix("ai."), let text, Integrity.conflictingChoice(q, text: text, in: request) {
            error = "这项选择和本轮限制冲突。请先修改原话或换一个选项。"
            return
        }
        error = ""
        let before = request
        Rules.answer(q, value: text, r: &request, all: questions)
        if q.id == ProjectKickoff.question.id && stageChoiceChanged(from: before) { clearStageFollowUps() }
    }
    private func stageChoiceChanged(from old: Request) -> Bool {
        let id = ProjectKickoff.question.id
        return old.decisions[id] != request.decisions[id] || old.skipped.contains(id) != request.skipped.contains(id)
    }
    // Model questions belong to the stage that produced them. Keep the saved body and its
    // question set intact for undo, but never mix later-stage answers into a new request.
    private func clearStageFollowUps() {
        questions.removeAll { $0.id.hasPrefix("ai.") }
        request.decisions = request.decisions.filter { !$0.key.hasPrefix("ai.") }
        request.skipped = request.skipped.filter { !$0.hasPrefix("ai.") }
    }
    func recommended() {
        let currentRound = visibleQuestions
        var manual = false
        for q in currentRound where request.decisions[q.id] == nil && !request.skipped.contains(q.id) {
            guard let value = Rules.recommendation(q) else {
                manual = true
                continue
            }
            answer(q, value)
        }
        isEditingAnswers = false
        if manual { toast("有些选项需要你单独选择，也可以跳过") }
        if outstanding.isEmpty {
            if preparingRefinement { preview() } else { finishLocal() }
        }
    }
    var canUseOriginal: Bool {
        guard request.kind == .compose, request.output == .general, !dirty, !editedConfirmation, !loading,
            privacy != .credential,
            let result
        else { return false }
        guard result.body != request.input || !request.facts.isEmpty || !request.decisions.isEmpty else {
            return false
        }
        return result.body != ReviewGuide.original(request, questions: questions).body
    }
    func useOriginal() {
        guard canUseOriginal else { return }
        publish(ReviewGuide.original(request, questions: questions))
        notice = ""
        editorSession = UUID()
    }
    func reformat(_ output: Output) {
        guard request.output != output, !requireChoiceReview() else { return }
        request.output = output
        finishLocal()
        toast("已按原话和选择生成本机版，可查看上一版")
    }
    func previous(_ distance: Int = 0) {
        guard !dirty, !loading, let current = result?.body, previousBodies.indices.contains(distance) else { return }
        let i = previousBodies.count - 1 - distance
        if previousSettings.count != previousBodies.count {
            previousSettings = Array(repeating: nil, count: previousBodies.count)
        }
        if previousSupplements.count != previousBodies.count {
            previousSupplements = Array(repeating: nil, count: previousBodies.count)
        }
        let keep = currentVersion
        let latest = currentSupplement
        let oldSupplement = previousSupplements.remove(at: i)
        let last = previousBodies.remove(at: i)
        let restored = previousSettings.remove(at: i)
        if !current.trim.isEmpty && (current != last || keep != restored || latest != oldSupplement) {
            previousBodies.append(current)
            previousSettings.append(keep)
            previousSupplements.append(latest)
        }
        if let context = restored {
            request = context.applying(to: request)
            questions = context.questions ?? (Rules.questions(request) + questions.filter { $0.id.hasPrefix("ai.") })
        } else {
            request.lock(nil)
            // Old installations did not record answer metadata. Do not attach new choices to an older body.
            clearAnswers()
        }
        decisionSource = request
        originalRequest = request
        adjustmentBase = nil
        previousSupplement = nil
        if let added = oldSupplement {
            previousSupplement = added.text
            var base = last
            if let span = base.range(of: added.text, options: .backwards) { base.removeSubrange(span) }
            adjustmentBase = (base, added.base.applying(to: request))
        } else if restored?.sourceModel != nil || cloudQuestions && !request.decisions.keys.contains(where: { $0.hasPrefix("ai.") }) {
            adjustmentBase = (last, request)
        }
        result?.questions = questions
        result?.notes = []
        result?.interpretation = request.input
        result?.body = last
        result?.explanation = "已恢复所选版本。请对照原话核对选择和操作范围。"
        result?.model = restored?.sourceModel
        result?.usage = nil
        notice = ""
        editorSession = UUID()
        save()
    }
    func preview() {
        error = ""
        changedInput()
        guard !requireChoiceReview() else { return }
        if editingPrivateBody {
            error = "当前正文可能敏感，已暂停精修。请先移除敏感内容。"
            return
        }
        if let issue = request.issue {
            error = issue
            return
        }
        if incompletePrivateInput && privacy == .normal {
            error = "可能含未写完的联系方式或凭据，已暂停外发。"
            return
        }
        if privacy != .normal {
            error = privacy.message
            return
        }
        if Conversation.keepInThread(request) {
            // No source thread is shared with the isolated model. Never replace a hand-edited reply here.
            if result == nil || dirty { local() } else { phase = .review }
            toast("这句需要上文，已留在本机。可复制回原对话，或补充材料后精修。")
            return
        }
        if ProjectKickoff.needsStageChoice(request) {
            if !questions.contains(where: { $0.id == ProjectKickoff.question.id }) {
                questions.insert(ProjectKickoff.question, at: 0)
            }
            decisionSource = request
            if result == nil { originalRequest = request }
            isEditingAnswers = false
            preparingRefinement = true
            phase = .ask
            return
        }
        modal = .cloud
    }
    func send(_ selected: Submission) {
        guard !loading else { return }
        modal = nil
        error = ""
        guard !requireChoiceReview() else { return }
        guard selected.matches(request, questions: questions) else {
            error = "需求或选择已变化。请重新核对后再发送。"
            return
        }
        guard privacy == .normal && !incompletePrivateInput && !editingPrivateBody else {
            error = ModelProblem.privacy.localizedDescription
            return
        }
        let source = request
        let snapshot = selected.request
        let custom = selected.custom
        do { _ = try ModelWriter.prepare(snapshot, custom: custom) } catch {
            self.error = error.localizedDescription
            return
        }
        loading = true
        let signal = StopSignal()
        let id = UUID()
        cancelKey = signal
        generation = id
        DispatchQueue.global(qos: .userInitiated)
            .async { [weak self] in
                let response = Result { try ModelWriter.run(snapshot, custom: custom, cancel: signal) }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.generation == id else { return }
                    self.loading = false
                    self.cancelKey = nil
                    guard self.request == source else {
                        self.error = "需求已经变化，未覆盖当前内容。"
                        return
                    }
                    switch response {
                    case .success(let advice):
                        do { self.publish(try selected.reviewed(advice)) } catch {
                            self.error = error.localizedDescription
                        }
                    case .failure(let error): self.error = error.localizedDescription
                    }
                }
            }
    }
    func stop(quiet: Bool = false) {
        if loading {
            generation = UUID()
            cancelKey?.cancel()
            cancelKey = nil
            loading = false
            if !quiet { toast("已停止，本次不覆盖原稿") }
        }
    }
    @discardableResult func copyForChat(board: NSPasteboard = .general) -> Bool {
        guard usable, let body = result?.body, copy(Conversation.forOriginalChat(body), board: board) else {
            return false
        }
        toast("已复制明意指令。粘贴到原对话即可，未发送。")
        return true
    }
    @discardableResult func copy(_ text: String, board: NSPasteboard = .general) -> Bool {
        guard !text.trim.isEmpty, Privacy.assess(text) != .credential else { return false }
        board.clearContents()
        if board.setString(text, forType: .string) {
            toast("已复制正文，未发送")
            return true
        }
        error = "未能复制，请手动选取正文。"
        return false
    }
    func replace() {
        guard let text = result?.body, usable else { return }
        if let useService {
            useService(text)
            return
        }
        guard let ticket = selection else {
            error = "没有原始选区，可复制正文。"
            return
        }
        do {
            try ticket.replace(text)
            onCloseQuick?()
        } catch { self.error = error.localizedDescription }
    }
    func export(_ text: String, as filename: String) {
        let p = NSSavePanel()
        p.nameFieldStringValue = filename + ".md"
        p.title = "导出正文"
        p.canCreateDirectories = true
        p.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        guard p.runModal() == .OK, let path = p.url else { return }
        do {
            try text.write(to: path, atomically: true, encoding: .utf8)
            toast("已导出 \(path.lastPathComponent)")
        } catch { self.error = "未能写入，请选其他位置。" }
    }
}
