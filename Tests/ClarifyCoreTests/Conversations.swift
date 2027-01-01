import ClarifyCore
import Foundation

func conversationChecks(_ verify: (Bool, String) -> Void) throws {
    let replies = [
        "你再优化一下", "/明意 你再优化一下", "$mingyi 确认，继续", "可以，就按这个方案改", "选第二个，其余不动。",
        "请按照这个提示词来执行吧", "按推荐继续", "把刚刚的调整都更新到另一台测试机上", "后续都按照你推荐的来选择，直接做成成品给我看",
        "明意，继续", "你就按这个做，先不要发布", "按上一版，保留 2.00 g。", "继续试一次", "我选第二个", "后续都按推荐来", "全部按照你推荐的来",
        "你再试一次看看", "请再优化一下看看",
    ]
    for s in replies {
        let r = Request(s)
        let a = Composer.compose(r)
        verify(Conversation.keepInThread(r) && Rules.questions(r).isEmpty, "recognize continuation · " + s)
        verify(a.body == s && a.explanation.contains("上文"), "no invented content · " + s)
    }
    for s in ["可以检查附件吗？", "继续调查软件卡顿的原因", "请改进一下下面的原文", "写一条通知，提醒我继续推进。",
              "第一版还是第二版更合适？", "只改这句话里的标点。", "做一个提示词优化器", "按推荐剂量计算各组用量。",
              "请帮我再优化一下这份文件里的标题。", "请介绍明意的用法", "请用第二个句子作标题。第一句是收获，第二句是成长。"] {
        verify(!Conversation.keepInThread(Request(s)), "self-contained task · " + s)
    }
    var reply = Request("你再优化一下")
    reply.guidance = "注明前提和对照条件"
    reply.voice = .engineering
    verify(Composer.compose(reply).body == reply.input, "saved guidance cannot expand a contextless reply")
    reply.facts = "上一版已说明读者和截止日期。"
    verify(!Conversation.keepInThread(reply), "supplied context can be refined")
    reply.facts = ""
    reply.language = .english
    verify(!Conversation.keepInThread(reply), "do not override language")
    reply.language = .chinese
    reply.output = .transfer
    verify(!Conversation.keepInThread(reply), "do not override handover")
    for s in ["$mingyi 保留 2.00 g。", "/明意 这句不要改。", "  /明意\n继续", "【附件】\n/明意 比对两版",
              "[资料](file:///sample) /明意 比对两版", "![图](file:///sample) $mingyi 提取图中内容"] {
        verify(Conversation.forOriginalChat(s) == s, "do not duplicate invocation")
    }
    for s in ["保留 2.00 g。", "文中的“/明意”原样保留。", "明意的功能有哪些？", "$mingyi-helper 这段代码的用途"] {
        verify(Conversation.forOriginalChat(s) == "$mingyi " + s, "prefix leaves visible text intact")
    }
    verify(Conversation.forOriginalChat("  ").isEmpty, "no empty invocation")
    verify(Conversation.oneAtATime(Request("我们先访谈，每次只问我一个问题。")), "explicit one question")
    var early = Request("工作台打开有点慢，帮我优化一下")
    early.depth = .grill
    let all = Rules.questions(early)
    let firstDraft = Composer.compose(early)
    verify(all.count > 1 && all.filter { firstDraft.body.contains($0.text) }.count == 1,
           "early interview draft asks only the next question")
    if let first = all.first {
        Rules.answer(first, value: nil, r: &early, all: all)
        let draft = Composer.compose(early)
        verify(!draft.body.contains(first.text) && draft.body.contains("仍未确认"), "skipped answer stays open without repeating")
    }
    verify(!Conversation.oneAtATime(Request("不用逐题访谈，直接列出三个问题")), "negative interview")
    let old = try JSONDecoder().decode(Depth.self, from: Data(#""Grill Me""#.utf8))
    verify(old == .grill && old.displayName == "逐题访谈", "legacy depth still decodes")
    let hold = Request("先在本机打包，等我通知再传到另一台电脑。")
    verify(hold.activeScenario == .handoff && Rules.questions(hold).isEmpty, "wait for notice, not a memo")
    verify(Composer.compose(hold).body.contains("到这里停下"), "local verification is the stop")
    verify(!Composer.compose(Request("先在本机打包，不用等我通知，直接上传。")).body.contains("到这里停下"),
           "explicit refusal of a wait is not a wait")
    for s in ["暂时等我通知。", "先给我一份打包计划，等我通知后再实际操作。", "做一份资料打包方案，等我通知后再上传。"] {
        let r = Request(s)
        verify(!Rules.questions(r).contains { $0.id == "audience" } && !Composer.compose(r).body.contains("收件人"),
               "notice as condition outside a transfer · " + s)
    }
    for s in ["只在本机打包，不要上传。", "只在本地打包。", "先在本机打包，等我通知。"] {
        verify(!Composer.compose(Request(s)).body.contains("再传"), "no invented future transfer · " + s)
    }
    verify(Rules.questions(Request("帮我写一则通知，等我通知后再发。")).contains { $0.id == "audience" },
           "real notice and waiting condition coexist")
    let memo = Request("给同事写一则通知，提醒大家先打包，等我通知后再传。")
    verify(memo.activeScenario == .office && !Composer.compose(memo).body.contains("到这里停下"), "real notice")
    let request = Request("优化读书软件和技能，8点半给到成果，可以开多个子智能体。")
    verify(request.activeScenario == .software && Rules.questions(request).isEmpty, "deliverable wins over helper")
    verify(Composer.compose(request).body.contains("常用操作"), "usable result not a plan")
    for s in ["帮我设计软件，先访谈，确认后再做成成品。", "先给我一个优化软件的方案，再决定是不是做成成品。",
              "只改写这条提示词，优化软件并交付成品。", "帮我想一下怎么优化软件，后续再交付成品。"] {
        verify(!Composer.compose(Request(s)).body.contains("完成本轮改动"), "no implicit permission · " + s)
    }
    verify(RevisionDiff.missingMeasures(in: "明早8点半，下午三点交付。", comparedWith: "明早8点，下午三点交付。") == ["明早8点半"],
           "half-hour deadline")
    verify(RevisionDiff.missingMeasures(in: "再简单一点，留一点空间", comparedWith: "简化并留白").isEmpty, "not a time")
    for text in ["先在本机打包，等我通知。", "先在本机打包，等我通知你再传。", "先在本机打包，等通知再传。","先打包，等我消息再发给其他人。", "把项目打包，等我的通知。"] {
        let r = Request(text)
        verify(r.activeScenario == .handoff && Rules.questions(r).isEmpty && Composer.compose(r).body.contains("到这里停下"),
               "package and hold · " + text)
    }
    for text in ["帮我搭建图书管理系统，先别执行。", "帮我搭建图书平台，等我通知后再开发。",
                 "帮我搭建一个图书平台，这轮只梳理已有资料。", "优化软件，先不要做，明天给我成果。",
                 "改进这个阅读软件，明早给我成果，不要实际测试。"] {
        let body = Composer.compose(Request(text)).body
        verify(!body.hasAny(["完成本轮改动", "从未完成处接着做", "实际使用流程验证"]), "respect a pause · " + text)
    }
    for text in ["只写一段话，让同事改进软件并交付成品。", "优化文案“明天优化软件，交付成品”。",
                 "这段提示词不用执行，帮我优化：改好读书软件，下午把成品给我看。"] {
        verify(Composer.compose(Request(text)).body == text && Rules.questions(Request(text)).isEmpty,
               "do not execute or extend the contents of a draft · " + text)
    }
    for text in ["搭建图书平台，不要再问任何问题。", "搭建图书平台，不用问，自己判断。"] {
        verify(Rules.questions(Request(text)).isEmpty && !ProjectKickoff.needsStageChoice(Request(text)),
               "no forced questions · " + text)
    }
    for text in ["软件很慢，帮我优化一下，逐题提问，等我回答后再继续。", "搭建图书平台，一题一题问我，等我答完再继续。"] {
        verify(Conversation.oneAtATime(Request(text)), "explicit interview · " + text)
    }
    var picked = Request("开始搭建图书管理平台。")
    let stage = ProjectKickoff.question
    picked.decisions[stage.id] = stage.options[1]
    let partial = Submission(picked, questions: [stage], decisions: false)
    verify(!(partial.message ?? "").contains(stage.options[1]), "withheld choice absent on the wire")
    let incompatible = Advice("现在开发。", explanation: "模拟", interpretation: "模拟")
    do {
        _ = try partial.reviewed(incompatible)
        verify(false, "withheld stage cannot be reversed locally")
    } catch ModelProblem.reversedScope { verify(true, "withheld stage checked offline") }
}
