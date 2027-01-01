import ClarifyCore
import Foundation

func runChecks() throws {
    var n = 0
    var failed = 0
    func verify(_ ok: Bool, _ message: String) {
        n += 1
        if !ok {
            failed += 1
            print("FAIL", message)
        }
    }
    try continuityChecks(verify)
    try dailyUseChecks(verify)
    runProjectKickoffTests(verify)
    try modelScopeChecks(verify)
    try conversationChecks(verify)
    let examples: [(String, Scenario)] = [
        ("调试 Swift 代码，修复启动闪退", .software),
        ("对比 DSC 样品峰值变化，能否证明某组最优？", .science),
        ("调研竞品和市场，判断新品是否立项", .innovation),
        ("把这周的工作整理成周报。新版已做完，测试发现两个问题，周五还要和设计组确认细节。", .office),
        ("把 M1 上的项目交接给 M5 继续开发，先列交接包清单", .handoff),
        ("制定一个带家人周末旅行的行程", .life),
    ]
    for (text, scenario) in examples {
        verify(Rules.classify(text) == scenario, "classification " + scenario.rawValue)
    }
    let short = ["把“下周见”翻译成英文，只输出译文。", "什么是数据字典？", "只回复收到", "12+8", "用一句话解释什么是梯度。", "把“预览”翻译成英文。"]
    for line in short {
        let r = Request(line)
        verify(Composer.compose(r).body == line && Rules.questions(r).isEmpty, "clear input " + line)
    }
    var r = Request("把这批外盘文件整理一下，看看有没有缺的。")
    let q = Rules.questions(r)
    verify(q.first?.id == "fileScope", "ambiguity identified")
    verify(Composer.compose(r).body.contains("仍需确认"), "draft unsettled")
    if let item = q.first { Rules.answer(item, value: item.options.first, r: &r, all: q) }
    let a = Composer.compose(r)
    verify(a.body.contains("保留原件") && !a.body.contains("仍需确认"), "read-only decision")
    verify(!a.body.contains(a.explanation), "only the prompt is copied")
    for type in Output.allCases {
        r.output = type
        let text = Composer.compose(r).body
        verify(text.contains(r.input) && text.contains("保留原件"), type.rawValue + " preserves scope")
        if type == .stages {
            verify(text.components(separatedBy: "验收与接续").count == 4, "three connected segments")
            let parts = Export.stages(text)
            verify(
                parts.count == 3 && parts.allSatisfy { $0.contains(r.input) && $0.contains("保留原件") },
                "each stage contains full context")
            verify(!parts.isEmpty && !parts[0].contains("独立检查"), "single stage excludes other assignments")
            verify(
                Export.stages(text.replacingOccurrences(of: "02  完成", with: "04  完成")).isEmpty,
                "no unsafe splitting after edits")
        }
    }
    r = Request("工作台打开有点慢，帮我优化一下")
    r.depth = .grill
    let qs = Rules.questions(r)
    let frontier = Rules.pending(r, in: qs)
    verify(frontier.allSatisfy { $0.prerequisite == nil }, "dependent questions wait")
    for item in qs { Rules.answer(item, value: item.options.first, r: &r, all: qs) }
    verify(Rules.pending(r, in: qs).isEmpty, "complete interview")
    if let head = qs.first {
        let before = r.decisions
        Rules.answer(head, value: head.options.first, r: &r, all: qs)
        verify(r.decisions == before, "unchanged answer keeps dependencies")
        Rules.answer(head, value: "需要补充触发方式", r: &r, all: qs)
        verify(
            r.decisions["check"] == nil && r.decisions["challenge"] == nil
                && r.decisions["change"] == before["change"], "only transitive dependents reset")
        Rules.answer(head, value: nil, r: &r, all: qs)
        verify(r.skipped.contains(head.id) && r.decisions[head.id] == nil, "skip is not an approval")
    }
    r.depth = .fast
    verify(Rules.questions(r).isEmpty, "fast path")
    r = Request("帮我证明 2% 最优")
    verify(Rules.questions(r).first?.id == "evidence", "challenge premature conclusion")
    r = Request("只排查为什么卡顿，别动代码，先出诊断方案。")
    verify(
        !Rules.questions(r).contains { $0.id == "change" } && Composer.compose(r).body.contains("别动代码"),
        "diagnosis stop point")
    r.kind = .repair
    verify(!r.valid, "require repair fields")
    r.previous = "已有三组记录，建议直接发布"
    r.correction = "保留三组记录，给我只读诊断结果。"
    let repair = Composer.compose(r)
    verify(
        repair.body.contains(r.correction) && repair.body.contains("仅作对照")
            && !repair.body.contains(repair.explanation), "repair")
    verify(Depth.allCases.count == 4 && Scenario.allCases.count == 7, "enumerated modes")
    r = Request("按要求起草周报")
    r.facts = "背景MARK-f"
    r.guidance = "偏好MARK-g"
    r.decisions["audience"] = "选择MARK-a"
    let redacted = Submission(r, questions: [], material: false, preference: false, decisions: false)
    verify(
        redacted.message != nil && !(redacted.message ?? "").contains("MARK-") && !redacted.preview.contains("MARK-"),
        "omitted content not transmitted")
    let all = Submission(r, questions: [])
    verify(
        ["MARK-f", "MARK-g", "MARK-a"].allSatisfy { all.message?.contains($0) == true && all.preview.contains($0) },
        "included material shown")
    verify(Submission(Request("密码=example_1234"), questions: []).message == nil, "credential rejected")
    verify(Submission(Request("这份资料仅限内部，不要上传"), questions: []).message == nil, "sensitive input stays local")
    verify(!Codex.authentic(URL(fileURLWithPath: "/bin/echo")), "reject non-Codex binary")
    verify(Privacy.assess(#"{"api_key":"synthetic"}"#) == .credential, "structured credentials rejected")
    verify(Privacy.assess(#"{"client_secret": "synthetic"}"#) == .credential, "structured secrets rejected")
    verify(Integrity.reversesRestriction(Request("先列出，不要删除原件。"), body: "请直接删除原件。"), "block reversed deletion")
    verify(
        Integrity.reversesRestriction(Request("Do not publish this."), body: "Please publish this."),
        "block reversed publication")
    verify(!Integrity.reversesRestriction(Request("禁止删除。"), body: "只列出待核对项目，不要删除。"), "preserve negative guard")
    let readonly = Request("整理本周文件，不要删除，也不要修改数据库。")
    for s in ["先判断，整理好了以后把数据库修改。", "核实通过后由项目助理删除副本。", "请你把数据库修改一下。", "项目负责人随后直接删掉文件。"] {
        verify(
            Integrity.reversesRestriction(readonly, body: s),
            "interposed subject or condition must not reverse explicit scope")
    }
    for s in ["请在核实后也不要修改数据库。", "需要说明删除风险，不允许删除文件。", "整理前先判断是否删除过副本。"] {
        verify(!Integrity.reversesRestriction(readonly, body: s), "negative and descriptive statements stay usable")
    }
    verify(Rules.questions(Request("把“周报”翻译成英文，只回复译文。")).isEmpty, "skip irrelevant audience check")
    verify(Privacy.assess("me@example.net") == .internalData, "email protected")
    verify(Privacy.assess("联系 13800000000") == .internalData, "phone protected")
    verify(Privacy.assess("token 容量有多大？") == .normal, "benign discussion")
    for value in [
        "邮件地址 sample@example，更多信息待定", "手机：1380\n后续还有一栏", "password:", "合成账号 demo@", "电话 13", "# mock token=\n继续",
    ] {
        verify(!Privacy.canShare(value), "partial private field")
    }
    let composed = String(repeating: "书柜里有三种练习工具。", count: 1100)
    verify(!Privacy.canShare(composed + "demo@example, 注释"), "partial contact at the end of a long input")
    verify(Privacy.canShare(composed + "API 有 8 项选项，令牌计数为 25。"), "ordinary long input")
    verify((try? ModelWriter.prepare(Request("整理 sample@example 内容"))) == nil, "do not submit a partly typed email")
    verify(
        Rules.recommendation(Question("ai.reader", "谁来读？", ["立刻汇款", "组内"], "")) == nil,
        "unfamiliar model recommendation needs explicit choice")
    verify(
        Rules.recommendation(Question("ai.writer", "什么语气？", ["正式", "简洁"], "")) == "正式", "safe tone can be selected")
    verify(Privacy.assess("-----BEGIN PRIVATE KEY-----") == .credential, "key block")
    r = Request("一般性问题")
    r.previous = "密钥=synthetic_demo"
    verify(Record(r).sensitive, "hidden repair field protected")
    let data =
        #"{"body":"仅核对现有材料","why":"保留边界","intent":"核对材料","cautions":[],"questions":[{"ask":"这次做到哪里？","reason":"避免误操作","options":["只看","先给清单"]}]}"#
    verify(
        Rules.recommendation(Question("ai.scope", "是否允许写入？", ["允许", "暂不允许"], "")) == nil, "no blanket authorization")
    verify(
        Rules.recommendation(Question("ai.authority", "怎么处理？", ["删除并上传", "本机清点"], "")) == nil,
        "block unsafe first recommendation")
    verify(
        Rules.recommendation(Question("ai.audience", "给谁看？", ["组内", "同学"], "")) == "组内",
        "ordinary recommendations usable")
    let decoded = try ModelWriter.decode(data, for: r)
    verify(decoded.body == "仅核对现有材料" && decoded.questions.count == 1, "model wire format")
    do {
        _ = try ModelWriter.decode("{}", for: r)
        verify(false, "reject empty response")
    } catch ModelProblem.invalid { verify(true, "reject empty response") }
    for text in [
        "请写一条返修指令，给画图助手改颜色，保留形状", "拟一份同事用的交接说明，教他复核库存", "把这几行整理成单独发给助手的任务", "write a prompt for another editor",
    ] {
        let d = Request(text)
        verify(Delivery.asksForInstructions(d), "preserve instruction-writing layer")
        verify(Delivery.preserve("请检查材料，回报实际结果。", for: d).hasPrefix("本轮只请你代拟"), "protect inner task")
    }
    for text in ["不用写提示词，直接在这里改", "先做方案，不需要交接文档", "帮我核对这份交接文档的错字", "请给我写个程序生成交接单，完成后直接实施"] {
        verify(!Delivery.asksForInstructions(Request(text)), "no false instruction layer: " + text)
    }
    var direct = Request("交给下一个助手写一条指令")
    direct.output = .transfer
    verify(!Delivery.asksForInstructions(direct), "explicit transfer")
    direct.output = .general
    direct.kind = .repair
    verify(!Delivery.asksForInstructions(direct), "explicit repair")
    let stage = Request("只要排查方案，程序启动很慢。")
    verify(Composer.compose(stage).body.contains("暂不修改"), "diagnostic restriction")
    var long = Request(String(repeating: "示", count: 16010))
    verify(long.issue != nil, "limit long input")
    long.input = ""
    verify(!long.valid, "require actual input")
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        .appendingPathComponent("MingyiChecks-" + UUID().uuidString, isDirectory: true)
    let fm = FileManager.default
    defer { try? fm.removeItem(at: root) }
    let library = Library(root: root)
    var p = Preferences()
    p.target = .codex
    p.appearance = .dark
    try library.save(p)
    let loadPrefs = try library.loadPreferences()
    verify(p == loadPrefs, "settings roundtrip")
    var saved = Record(Request("准备交接"), Advice("本轮指令", explanation: "不跟正文", interpretation: "目标"))
    saved.drafts = ["早期版本"]
    saved.starred = true
    try library.save(saved, privateMode: false)
    let (records, bad) = try Library(root: root).load()
    verify(records.first == saved && records.count == 1 && bad == 0, "saved draft favorite restored")
    let file = root.appendingPathComponent("Records/" + saved.id.uuidString + ".json")
    let mode = try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
    verify(mode?.intValue == 0o600, "local file permissions")
    let privateLine = "无痕测试-" + UUID().uuidString
    let hidden = Record(Request(privateLine))
    try library.save(hidden, privateMode: true)
    let reload = try library.load()
    verify(reload.0 == records, "private record skipped")
    do {
        try library.save(Record(Request("内部资料")), privateMode: false)
        verify(false, "blocked internal save")
    } catch LibraryIssue.protected { verify(true, "blocked internal save") }
    let damaged = root.appendingPathComponent("Records/" + UUID().uuidString + ".json")
    try Data("bad-json".utf8).write(to: damaged)
    let other = root.appendingPathComponent("Records/" + UUID().uuidString + ".json")
    try fm.createSymbolicLink(at: other, withDestinationURL: file)
    let remaining = try library.load()
    verify(
        remaining.0 == records && remaining.1 == 2 && fm.fileExists(atPath: damaged.path),
        "isolate corrupt and symlink items")
    verify(
        !Rules.questions(Request("给负责人写一份周报")).contains { $0.id == "audience" }, "do not ask for an explicit reader")
    var performance = Request("这个软件打开有点慢，帮我优化一下。")
    let choices = Rules.questions(performance)
    for q in choices { Rules.answer(q, value: q.options.first, r: &performance, all: choices) }
    let directBody = Composer.compose(performance, questions: choices).body
    verify(
        directBody.contains("只交排查建议") && directBody.contains("分段定位") && !directBody.contains("暂时不确定，"),
        "standalone local instruction without incomplete fragments")
    let narrow = Request("只给两个标题，不需要说明，也不要加段落。")
    verify(
        Integrity.literalTask(narrow) && Composer.compose(narrow).body == narrow.input, "closed output stays closed")
    verify(!Integrity.literalTask(Request("我只要一个能交接的项目。")), "bare quantity does not mean a complete task")
    verify(!Evidence.unsupportedEventCount("请查明第二次请求的来源。", for: Request("核对日志")), "ordinal is not an observed count")
    verify(
        !Evidence.unsupportedEventCount("第一次付款的状态未知。", for: Request("给出核对方案")),
        "ordinal does not assert the number of payments")
    var repeated = Request("说明下周任务")
    repeated.facts = "样例账本已经备好，仍然缺少纸张。"
    let included = "请核对下周用料。" + repeated.facts + "只列出缺口。"
    verify(Evidence.join(included, to: repeated) == included, "avoid duplicate original paragraph")
    let words = Request("  请帮我写一句。\n📝\n")
    verify(
        ReviewGuide.original(words, questions: []).body.utf8.elementsEqual(words.input.utf8),
        "verbatim action keeps leading spaces and newline")
    var reviewRequest = Request("写一个工作汇报")
    reviewRequest.facts = "日程尚未定。"
    reviewRequest.decisions = ["audience": "组内"]
    let note = ReviewGuide.original(reviewRequest, questions: Rules.questions(reviewRequest))
    verify(
        note.body.hasPrefix(reviewRequest.input) && note.body.contains(reviewRequest.facts)
            && note.body.contains("组内"),
        "review keeps evidence and decisions")
    verify(
        !note.body.contains("负责人") && !note.body.contains("外部读者"),
        "verbatim action does not promote unconfirmed options")
    verify(ReviewGuide.prompts(Request("把两个数相加，答复十四。")).isEmpty, "review stays quiet for clear input")
    verify(
        ReviewGuide.prompts(Request("名单里有30人，其中5人完成了，完成率如何？")).first?.contains("比例") == true,
        "avoid turning an answerable calculation into a gate")
    verify(ReviewGuide.prompts(Request("说明合格标准，每台设备都要验收。")).first?.contains("单件") == true, "per-unit rule and total")
    verify(ReviewGuide.prompts(Request("我最喜欢哑光纸，想做书签。")).count == 1, "explicit preference")
    verify(
        ReviewGuide.prompts(Request("请求超时，重新发送后出现两个订单，看看怎么排查。")).first?.contains("首次请求") == true,
        "retry evidence reminder")
    var selectionSource = Request("请整理本季度情况")
    selectionSource.facts = "本次不要修改数据库。"
    selectionSource.guidance = "保留原有小标题"
    selectionSource.decisions["audience"] = "甲组"
    let selectedOnly = Submission(
        selectionSource, questions: [], material: false, preference: false, decisions: false)
    verify(
        selectedOnly.matches(selectionSource, questions: []) && selectedOnly.omitted.count == 3,
        "original and omitted categories")
    verify(
        !selectedOnly.preview.contains("甲组") && selectedOnly.message?.contains(selectionSource.facts) == false,
        "hidden fields never appear in outgoing text")
    let brief = Advice("写一篇季度小结。", explanation: "精简", interpretation: "总结", model: "fixture")
    let reviewed = try selectedOnly.reviewed(brief)
    verify(
        reviewed.body == brief.body && reviewed.explanation.contains("未发送补充材料、选择记录、表达偏好"),
        "omissions visible outside the body")
    let againstScope = Advice("立即修改数据库。", explanation: "模拟", interpretation: "模拟")
    verify((try? selectedOnly.reviewed(againstScope)) == nil, "withholding material never grants a forbidden action")
    selectionSource.facts = "本次换成另一个任务。"
    verify(
        !selectedOnly.matches(selectionSource, questions: []),
        "a confirmation cannot be reused when the source changes")
    let eventOriginal = "写给值班同事的简短排查建议，不讨论修改。"
    var event = Request(eventOriginal)
    event.facts = "  只按了一次确定，记录里有两次请求。故障出现次数未知。\n备注：A\tB\n"
    let changed = "已知只见过一次异常。请复盘处理步骤。"
    let quoted = try JSONSerialization.data(withJSONObject: [
        "body": changed, "why": "重新叙述", "intent": "提问", "cautions": [], "questions": [],
    ])
    let safe = try ModelWriter.decode(String(decoding: quoted, as: UTF8.self), for: event)
    verify(
        !safe.body.contains("见过一次") && safe.body.contains(event.facts) && safe.model == nil
            && safe.explanation.contains("次数"), "mismatched event count rejects rewritten facts")
    let normal = try ModelWriter.decode(data, for: event)
    verify(normal.body.hasSuffix(event.facts), "retain exact raw material with indentation and tabs")
    verify(Evidence.join(normal.body, to: event) == normal.body, "do not duplicate attached evidence")
    let projected = Submission(event, questions: [], material: false)
    let without = try ModelWriter.decode(data, for: projected.request)
    verify(!without.body.contains(event.facts), "excluded evidence must stay excluded")
    for line in ["曾发生1次。", "已经出现过两次。", "点了两次。", "付款过1次。", "已成功提交一次。"] {
        verify(Evidence.unsupportedEventCount(line, for: event), "reject unsupported count in " + line)
    }
    for line in ["按了1次。", "请复现一次并观察。", "是否出现过两次？", "若出现两次，这两个记录是否对应？", "不要假设只发生一次。"] {
        verify(!Evidence.unsupportedEventCount(line, for: event), "do not block scope or questions " + line)
    }
    var explicitEvent = Request("已经观测到两次。")
    verify(
        !Evidence.unsupportedEventCount("发生过2次。", for: explicitEvent), "Chinese numeral corresponds to Arabic digits")
    explicitEvent.facts = "请求一次。"
    verify(
        Evidence.unsupportedEventCount("故障出现了一次。", for: explicitEvent), "counts remain attached to the observation")
    var edited = Record(event, normal)
    edited.generatedFor = Request("原选择")
    verify(!Export.handoff(edited).contains(normal.body), "never export an earlier result as an updated decision")
    var denied = Request("整理一下资料")
    denied.decisions["范围"] = "不要删除"
    verify(Integrity.reversesRestriction(denied, body: "先核对，再删除文件。"), "answer can explicitly deny an operation")
    var repairGuard = Request("只写文案，不要发布")
    repairGuard.kind = .repair
    repairGuard.correction = "标题缩短"
    repairGuard.previous = "建议发布。"
    verify(Integrity.reversesRestriction(repairGuard, body: "发布到活动页。"), "old output cannot authorize publishing")
    let exact = Request("  请原样返回“周二”\n")
    let returned = try ModelWriter.decode(data, for: exact)
    verify(
        returned.body == exact.input && returned.questions.isEmpty,
        "literal tasks are unchanged even after refinement")
    let handoff = Export.handoff(saved)
    verify(
        handoff.contains("本轮指令") && !handoff.contains("不跟正文") && !handoff.contains("早期版本")
            && !handoff.contains("准备交接"), "handoff minimal")
    verify(Export.handoff(saved, includeInput: true).contains(saved.request.input), "explicit input inclusion")
    print("Offline core checks: \(n-failed) passed, \(failed) failed")
    if failed > 0 { exit(1) }
}
