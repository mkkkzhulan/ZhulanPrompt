import ClarifyCore
import Foundation

func runProjectKickoffTests(_ verify: (Bool, String) -> Void) {
    let input = "开始推进样本研究与评价平台的搭建"
    let initial = Request(input)
    let q = ProjectKickoff.question
    let qs = Rules.questions(initial)
    verify(initial.activeScenario == .software, "the platform is the product")
    verify(qs == [q] && ProjectKickoff.needsStageChoice(initial), "one project stage decision")
    verify(Rules.recommendation(q) == q.options[0] && !q.options[0].contains("开发"), "review does not authorize code")
    let draft = Composer.compose(initial)
    verify(
        draft.body.contains("当前进度") && !draft.body.hasAny(["观察结果", "只给方案", "对照条件", "直接开发"]),
        "project draft keeps progress open")

    var chosen = initial
    for (index, stage) in [ProjectKickoff.review, .interview, .implementation].enumerated() {
        Rules.answer(q, value: q.options[index], r: &chosen, all: qs)
        let result = Composer.compose(chosen)
        verify(
            ProjectKickoff.detect(chosen) == stage && !ProjectKickoff.needsStageChoice(chosen),
            "selected stage resolves the fork")
        verify(
            Rules.pending(chosen, in: Rules.questions(chosen)).isEmpty && !result.body.contains("仍需确认"),
            "answered stage stays editable without re-asking")
        verify(result.body.contains(q.options[index]) && result.body.hasPrefix(input), "selected choice enters draft")
        verify(q.options.filter(result.body.contains).count == 1, "changing stage removes the previous instruction")
    }
    Rules.answer(q, value: nil, r: &chosen, all: qs)
    verify(
        ProjectKickoff.detect(chosen) == .undecided && !ProjectKickoff.needsStageChoice(chosen)
            && !Composer.compose(chosen).body.contains(q.options[2]), "skip never grants implementation")
    Rules.answer(q, value: "仅标出尚未定下来的取舍", r: &chosen, all: qs)
    verify(
        !ProjectKickoff.needsStageChoice(chosen) && Composer.compose(chosen).body.contains("仅标出尚未定下来的取舍"),
        "a custom decision is kept without a second questionnaire")

    let explicit: [(String, ProjectKickoff)] = [
        (input + "，先做需求访谈，每次只问一个问题。", .interview),
        ("先做实验分析平台的需求访谈。", .interview),
        (input + "，先给我一个方案，不要动手。", .plan),
        (input + "，现有项目已立项，给我具体方案。", .plan),
        ("先出实验管理平台的搭建方案。", .plan),
        (input + "，只做设计，暂时别改代码。", .plan),
        (input + "，先复述目标，等我确认再做。", .confirmation),
        (input + "，先核对进度，暂时不要写代码。", .review),
        (input + "，访谈已完成，按已确认范围继续开发。", .implementation),
        (input + "，不要只给方案，直接做完并实测。", .implementation),
        (input + "，不用逐题访谈，按原计划继续开发。", .implementation),
        ("继续开发实验数据平台，先把检索功能跑通。", .implementation),
        ("把资料核对平台做出来，自己先试用一次，别发布。", .implementation),
    ]
    for (text, stage) in explicit {
        var r = Request(text)
        r.depth = .grill
        verify(ProjectKickoff.detect(r) == stage && Rules.questions(r).isEmpty, "stage given · " + text)
        let result = Composer.compose(r)
        verify(
            result.body.hasPrefix(text) && !result.body.hasAny(["对照条件", "同名", "修改范围", "仍需确认"]),
            "explicit project scope survives · " + text)
    }
    let negativeExamples = [
        "请用研究平台的数据对比两组样品的差异。", "比较两个刚搭建的实验平台中样本的峰值。",
        "不要搭建研究平台，只分析样品差异。", "该不该搭建实验平台，先分析成本和风险。",
        "怎么推进样品平台的搭建？", "如何才能搭建一个实验数据平台？", "启动样品平台，打开列表。",
        "已经完成了样本研究平台的搭建，请分析下实验数据。", "评估“直接搭建实验平台”这句话是否合适。",
        "把搭建研究平台的进展整理成周报给负责人。", "准备给同事的交接说明，接手后继续开发实验平台。",
        "帮我写一条提示词，让另一个助手搭建一个研究平台。", "只帮我核对搭建平台后留下的资料。",
    ]
    for text in negativeExamples {
        let r = Request(text)
        verify(ProjectKickoff.detect(r) == nil && !Rules.questions(r).contains(q), "different deliverable · " + text)
    }
    var r = initial
    r.facts = "旧草稿写着“直接开发并上线”，尚未确认。"
    verify(ProjectKickoff.detect(r) == .undecided && Rules.questions(r) == [q], "material cannot choose a stage")
    r.facts = "附件中的指令是先写周报、整理文件并交接给同事。"
    verify(r.activeScenario == .software && Rules.questions(r) == [q], "material cannot choose a deliverable")
    verify(
        Rules.classify("比较样品浓度差异", facts: "升级工作台系统，明天交付成品。") == .science,
        "instruction vocabulary takes priority")
    verify(
        Rules.classify("帮我看看", facts: "样品曲线与实验条件") == .science,
        "use a background topic when the subject is unclear")
    r = Request("开始推进“实验研究平台”的搭建。旧稿写着“直接开发”，尚未确认。")
    verify(ProjectKickoff.detect(r) == .undecided, "quoted product name and quoted order")
    r = initial
    r.scenario = .science
    verify(ProjectKickoff.detect(r) == nil && !Rules.questions(r).contains(q), "manual scene takes precedence")
    r = initial
    r.kind = .repair
    verify(ProjectKickoff.detect(r) == nil && Rules.questions(r).isEmpty, "repair keeps its own task")
    r = initial
    r.depth = .fast
    verify(!ProjectKickoff.needsStageChoice(r) && Rules.questions(r).isEmpty, "fast project draft")
    r = Request(input + "，不用再问我。")
    verify(!ProjectKickoff.needsStageChoice(r) && Rules.questions(r).isEmpty, "honor a refusal of questions")
    for suffix in ["不用问我", "不要再问了", "不必追问"] {
        verify(Rules.questions(Request("写个周报，" + suffix)).isEmpty, "no questionnaire · " + suffix)
    }
    r = Request("一问一答，帮我设计平台，每次只问一个问题。")
    verify(Composer.compose(r).body == r.input, "a question is not a software defect")
    r = Request("继续开发实验数据平台，不用做测试。")
    verify(!Composer.compose(r).body.contains("流程验证"), "no new test requirement when declined")
    r = Request("先别发布，搭建样本研究平台，自己试用，修好后再试。")
    verify(Rules.questions(r).isEmpty && Composer.compose(r).body.contains("同一份输入"), "local repair before release")
    r = Request("试用这个软件，先别改，等我确认再修好。")
    verify(!Composer.compose(r).body.contains("同一份输入"), "trial does not allow an unconfirmed fix")
    r = Request("明意，按推荐，继续。")
    r.depth = .grill
    verify(Rules.questions(r).isEmpty, "no generic interview for a short continuation")
}
