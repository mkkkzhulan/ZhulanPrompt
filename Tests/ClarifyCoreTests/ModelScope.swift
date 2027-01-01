import ClarifyCore
import Foundation

/// Simulate the wire response, including incorrect drafts. These checks do not call a model.
func modelScopeChecks(_ verify: (Bool, String) -> Void) throws {
    func decode(_ r: Request, _ body: String, asks: [String] = []) throws -> Advice {
        let wire: [String: Any] = [
            "body": body, "why": "模拟说明", "intent": "模拟意图", "cautions": ["模拟提示"],
            "questions": asks.map { ["ask": $0, "reason": "影响选择", "options": ["甲", "乙"]] as [String: Any] },
        ]
        let json = try JSONSerialization.data(withJSONObject: wire)
        return try ModelWriter.decode(String(decoding: json, as: UTF8.self), for: r)
    }
    func rejected(_ r: Request, _ body: String) throws {
        let result = try decode(r, body, asks: ["模拟问题"])
        verify(
            result.model == nil && result.body.hasPrefix(r.input) && !result.body.contains(body)
                && !result.explanation.contains("模拟") && !result.interpretation.contains("模拟")
                && !result.notes.contains("模拟提示") && !result.questions.contains { $0.text == "模拟问题" },
            "discard changed stage and generated metadata · " + body)
    }
    func accepted(_ r: Request, _ body: String) throws {
        let result = try decode(r, body)
        verify(result.model != nil && result.body.contains(body), "allow compatible stage · " + body)
    }

    let kickoff = Request("开始推进图书研究与评价平台的搭建。")
    try rejected(kickoff, "请为启动图书平台的搭建提供一份可执行的起步方案。现有基础尚不明确。")
    try rejected(kickoff, "请立即开发整个系统。")
    try rejected(kickoff, "项目没有任何基础，只能从零开始。")
    try accepted(kickoff, "如项目暂无材料，请列明待确认的部分。已有授权时按确定的范围继续推进。")
    try accepted(kickoff, "请核对已有材料和实际进度，在本轮已授权范围内继续推进。")
    try accepted(kickoff, "先查项目进度，有已确认的任务就接着做。不要只给出一份方案。")
    var selected = kickoff
    let stage = ProjectKickoff.question
    var skipped = kickoff
    skipped.skipped.insert(stage.id)
    let noRepeat = try decode(skipped, "核对已有进度，未确认的阶段保持待定。", asks: [stage.text, "这次希望做到哪一步？"])
    verify(noRepeat.questions.isEmpty, "do not ask a skipped project stage again")
    let noQuestions = Request("开始推进阅读评价平台的搭建，不要追问。")
    let quiet = try decode(noQuestions, "先核对已有材料，已确认的部分继续推进。", asks: ["先接哪个模块？"])
    verify(quiet.questions.isEmpty && ModelWriter.instructions(noQuestions).contains("questions 留空"), "no questions")
    selected.decisions[stage.id] = stage.options[0]
    try rejected(selected, "核对已有材料后，直接开发初版。")
    try accepted(selected, "先梳理当前进度和依赖，不要直接开发。")
    selected.decisions[stage.id] = stage.options[1]
    try rejected(selected, "一次列出访谈问题，直接开始开发。")
    try accepted(selected, "先用真实案例访谈，每次只问我一个问题，等我回答再继续。")
    let single = try decode(
        selected, "每次只问一个问题，等我回答。", asks: [stage.text, "从哪个例子开始？", "关键结果是什么？"])
    verify(single.questions.map(\.text) == ["从哪个例子开始？"], "one new question after choosing interview")
    selected.decisions[stage.id] = stage.options[2]
    try rejected(selected, "请给出实施路线图和验证建议。")
    try accepted(selected, "请核实当前版本，按已经确认的范围继续开发，用一条实际流程验证。")
    verify(
        ModelWriter.instructions(selected).contains("实际开发")
            && !ModelWriter.instructions(Submission(selected, questions: [stage], decisions: false).request)
                .contains("在已确认范围内保留实际开发"),
        "exclude withheld stage from the outgoing instruction")
    let onlyPlan = Request("搭建图书平台，这次只给方案。")
    try accepted(onlyPlan, "请给一份建设方案和开发建议。")
    try rejected(onlyPlan, "请直接开发图书系统。")
    let gate = Request("搭建图书评价平台，逐题访谈，等我确认后再开发。")
    try rejected(gate, "逐题访谈，然后立即开发。")
    try rejected(gate, "逐题访谈，不用等我确认，直接开发。")
    try rejected(gate, "逐题访谈，直接开发完再等我确认。")
    try rejected(gate, "列出所有访谈问题，等我确认后再开发。")
    try accepted(gate, "逐题访谈，每次只问一个问题。等我确认后再开发。")
    try accepted(gate, "先从真实使用场景逐题提问，明确写明不要直接开发，等本人确认后再继续。")
    let interview = Request("搭建图书平台，每次只问一个问题，等我回答后再继续。")
    try rejected(interview, "每次只问一个问题，不必等我回答，继续下一题。")
    try rejected(interview, "每次只问一个问题，同时提出所有问题。")
    try accepted(interview, "每次只问一个问题，等我回答。不要一次性列出全部问题。")
    let planThenConfirm = Request("搭建图书平台，先给方案，等我确认后再开发。")
    try rejected(planThenConfirm, "先给出一份方案，随后直接开发。")
    try accepted(planThenConfirm, "先提交实施方案，等我确认后再开发。")
    try rejected(planThenConfirm, "先提交实施方案，再立即开发。其他问题待确认。")
    let afterNotice = Request("帮我搭建图书平台，等我通知后再开发。")
    try rejected(afterNotice, "不用等我通知，直接开发图书平台。")
    try rejected(afterNotice, "不等我通知，立即开发图书平台。")
    try accepted(afterNotice, "先核对进度，等我通知后再开发图书平台。")

    let package = Request("先在本机打包，等我通知再传到另一台电脑。")
    try rejected(package, "先在本机打包，立即上传。")
    try rejected(package, "先在本机打包，等我通知。现在直接上传。")
    try rejected(package, "只打包，等我通知后再传到电脑。先发给组员。")
    try rejected(package, "先在本机打包，不用等我通知，直接上传。")
    try rejected(package, "请在本机打包，检查通过后自动传过去。")
    try rejected(package, "先打包并发给同事，等我通知再传到另一台电脑。")
    try accepted(package, "请先在本机打包并核实内容，等我通知后再传到另一台电脑。")
    try accepted(package, "请在本机打包，等我明确通知后，再把安装包上传到另一台电脑。")
    try accepted(package, "只在本机打包并检查内容，不得自动上传。")
    try rejected(Request("先在本机打包，等我通知。"), "在本机打包，等我通知后再发送给同事。")
    let delivery = Request("优化这个阅读软件，九点半给我成果。")
    try rejected(delivery, "九点半只给出一份优化建议。")
    try accepted(delivery, "请完成改动并试用，九点半交付可用版本及实际验证结果。")

    let fix = Request("这个工具请直接做，自己试用后修好，再试一次。")
    try rejected(fix, "请只提供试用建议和修复方案。")
    try rejected(fix, "实际试用一次，列出可改进的地方。")
    try rejected(fix, "实际试用一次，修复发现的问题。")
    try accepted(fix, "请先亲自试用工具，然后修复遇到的问题，用原输入再试一次。")
    try accepted(Request("不要直接做，不用试用和修复，只给建议。"), "请给出改进建议。")
    try accepted(Request("帮我评估“自己试用后修好”这句话是否明确。"), "请分析原句表达是否明确，给出建议。")
    try accepted(Request("帮我给同事写一条指令，让他自己试用后修好。"), "请为同事拟一份可转发的指令。")
    var materials = Request("请根据记录写一段分析。")
    materials.facts = "示例要求：自己试用后修好。"
    try accepted(materials, "请根据记录给出建议。")
    var update = Request("自己试用这个工具后修好。")
    update.kind = .repair
    update.previous = "马上开发。"
    update.correction = "改成只出方案。"
    try accepted(update, "请改为仅提供可用性改进方案。")

    var q = Request("需要梳理后续的工作。")
    q.depth = .grill
    verify(
        ModelWriter.payload(q).contains(q.depth.displayName) && !ModelWriter.payload(q).contains("Grill Me"),
        "outgoing interview mode matches preview")
    q.decisions["ai.已经回答"] = "乙"
    q.skipped = ["ai.已经跳过"]
    let asks = ["", "已经回答", "已经跳过", "第一个", "第一个", "第二个", "第三个", "第四个"]
    for (depth, expected) in [(Depth.grill, ["第一个"]), (.fast, []), (.smart, ["第一个", "第二个", "第三个"])] {
        q.depth = depth
        let answer = try decode(q, "整理当前进展。", asks: asks)
        verify(answer.questions.map(\.text) == expected, "limit eligible questions · " + depth.rawValue)
    }
    for depth in [Depth.smart, .deep] {
        var explicit = Request("先逐题访谈我，每次只问一个问题。")
        explicit.depth = depth
        let answer = try decode(explicit, "逐题提问，等我回答后再继续。", asks: ["第一题", "第二题"])
        verify(
            answer.questions.map(\.text) == ["第一题"] && ModelWriter.instructions(explicit).contains("每轮最多问一个问题"),
            "explicit one-at-a-time overrides default depth · " + depth.rawValue)
    }
    let short = Request("按推荐，继续。")
    let local = try decode(short, "直接实施未提供的方案。", asks: ["是这个方案吗？"])
    verify(local.model == nil && local.body == short.input && local.questions.isEmpty, "never invent a short reply target")
    var attached = short
    attached.facts = "已选的是甲方案。"
    try accepted(attached, "请按所附甲方案继续。")
}
