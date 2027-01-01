import Foundation

/// Identifies a request to build a product and what the user wants to do next.
/// The subject of a platform and the contents of an attachment are not instructions.
public enum ProjectKickoff: Sendable, Equatable {
    case undecided, review, interview, plan, confirmation, implementation

    public static let question = Question(
        "projectStage", "这次想先把项目推进到哪一步？",
        [
            "先梳理已有材料、当前进度和下一步",
            "先复述目标，再从一个真实场景开始访谈，每次只问我一个问题，等我回答后再继续",
            "在已确认的范围内开发，用实际流程验证",
        ],
        "先接上已有进度。选定这一步后，明意会把相应要求写进指令。")

    // A construction verb and its object must be in the same clause.
    // “用分析平台研究样品” and “搭建样品研究平台” should take different paths.
    private static let product = #"(?:平台|系统|工作台|软件|网站|小程序|应用程序|数据库|工具)"#
    private static let boundary =
        #"(?:$|[，。！？；：、,!?;:\s（(]|并(?:验证|测试|试用|跑通)|的?(?:搭建|建设|开发|原型|需求|功能|项目|框架|版本|第一版|一期|二期|落地|做出来|做起来|搭起来|建起来))"#
    private static let build =
        #"(?:搭建|建设|建立|构建|开发|搭一个|搭个|建一个|建个|做一个|做个|做一套|做一款|做出|推进|继续做|接着做)(?!(?:好|过|完)?的)[^，。！？；：,!?;:\n]{0,48}?"#
        + product + boundary
    private static let buildAfterTarget =
        product + #"(?:的|先|给我|继续|直接|先给我|先把它)?"#
        + #"(?:(?:搭建|建设|开发)(?:方案|规划|计划|思路|设计稿)?|需求访谈|做出来|做起来|搭起来|建起来|做成可用版|落地)"# + boundary

    static func isBuildRequest(_ text: String) -> Bool {
        // A quoted product name can identify the object. A quoted command cannot select an action.
        let raw = String(text.prefix(200))
        guard raw.matches(product) else { return false }
        let named = raw.replacingOccurrences(
            of: #"[“「『"][^”」』"\n]{0,36}("# + product + #")[”」』"](?=的?(?:搭建|建设|开发))"#,
            with: "$1", options: .regularExpression)
        let lead = Integrity.outsideQuotes(named).trim
        guard let intent = lead.range(of: build + "|" + buildAfterTarget, options: .regularExpression)
        else { return false }
        let prefix = String(lead[..<intent.lowerBound].suffix(20))
        let qualifier = #"(?:不要|无需|不用|别|禁止|并非|不是|不需要|是否|要不要|该不该|有没有必要|值不值得|能不能|可否|能否|怎么|怎样|如何|为何|为什么|以后想)"#
        let modifier = #"(?:再|去|让|你|要|先|帮我|直接|实际|考虑|开始|才能|能|来|更好地){0,3}$"#
        return !prefix.matches(qualifier + modifier)
            && !prefix.matches(#"(?:完成了|已完成|已结束)[^，。；,\n]{0,16}$"#)
            && !lead.matches(#"(?:平台|系统|工作台|软件|工具)(?:的)?(?:建设|搭建|开发)(?:应该|该|要)?(?:怎么|如何|怎样)"#)
    }

    /// Keep the original question available when editing an answer or restoring a draft.
    /// Neither a suggested option nor a skipped question is a user decision.
    static func originalStage(_ r: Request) -> ProjectKickoff? {
        guard r.kind == .compose, isBuildRequest(r.input), r.activeScenario == .software,
            !Delivery.asksForInstructions(r), !Integrity.literalTask(r),
            !r.facts.trim.isEmpty || !Conversation.isFollowUp(r.input)
        else { return nil }
        return stage(in: Integrity.outsideQuotes(r.input))
    }

    public static func detect(_ r: Request) -> ProjectKickoff? {
        guard let original = originalStage(r) else { return nil }
        guard original == .undecided, let answer = r.decisions[question.id] else { return original }
        switch answer {
        case question.options[0]: return .review
        case question.options[1]: return .interview
        case question.options[2]: return .implementation
        default: return stage(in: Integrity.outsideQuotes(answer))
        }
    }

    static func declinesQuestions(_ text: String) -> Bool {
        Integrity.outsideQuotes(text)
            .matches(
                #"(?:不要|不用|不必|无需|别|不需要|禁止)(?:再|向我|对我|继续|提出){0,3}(?:提问|追问|问我|问(?:任何|什么|其他|更多|其它|这些)?问题|问了|问(?=[。！,，；;\s]|$))|不提问|不追问"#)
    }

    public static func needsStageChoice(_ r: Request) -> Bool {
        r.depth != .fast && r.decisions[question.id] == nil && !r.skipped.contains(question.id)
            && !declinesQuestions(r.input) && originalStage(r) == .undecided
    }

    static func asksForInterview(_ text: String) -> Bool {
        let singleQuestion = text.matches(Conversation.interviewPace)
        let interview =
            text.matches(#"访谈|先聊聊需求|先聊需求|先问我"#)
            && !text.matches(#"不.{0,4}访谈|跳过访谈|访谈(?:已|结束|完成|做完|记录|纪要|结论|后|不是|平台|系统|工具|提纲|问卷)|已.{0,5}访谈"#)
        return (singleQuestion || interview) && !declinesQuestions(text)
            && !text.matches(#"(?:不用|不必|不需要|不要|无需|别)(?:再)?(?:逐题|一次|每次|每轮|一题一题|访谈)"#)
    }

    private static func stage(in text: String) -> ProjectKickoff {
        if asksForInterview(text) { return .interview }
        let plan =
            text.matches(
                #"(?:仅|只|先|给我|给|出|写|提供|要|看|制定)(?:给我|给|一份|一个|一版|一张|个|出|做|要|看|初步|具体|详细|完整|可执行|可落地|的|整体|建设|开发|搭建|设计|架构|规划|产品|实施){0,5}(?:方案|规划|设计|计划|思路|路线图|流程图|需求文档)"#
            )
            || text.matches(product + #"的?(?:搭建|建设|开发)(?:方案|规划|计划|思路|设计稿)(?:$|[。，,！\n])"#)
        if plan && !text.matches(#"(?:不要|不用|不必|无需|别|不需要|不想).{0,6}(?:方案|规划|设计|计划|思路)"#) {
            return .plan
        }
        if text.matches(
            #"(?:等(?:待)?我|经我|由我|让我|待我|我来|我先).{0,12}(?:确认|同意|拍板|点头|通知|回复|指示|批准)|(?:先|只)(?:跟我|和我|向我)?确认|确认后再|先复述"#)
            && !text.matches(TaskBoundary.waivesWait)
        {
            return .confirmation
        }
        if text.matches(
            #"只读|(?:先|只|仅)(?:核对|分析|调研|梳理|盘点|看现状|查进度|看进度|理清|想清楚|沟通)|暂缓开发|(?:不|别|不要|不用|禁止|无需|先不)(?:先|直接|去|实际|动手|做|进行|开始|考虑){0,3}(?:开发|执行|实施|(?:写|改|动|修改)(?:任何|现有|原有|我的)?代码|动手|编码|实现|编程|做[，。！,]?$)"#
        ) {
            return .review
        }
        if text.matches(
            #"(?:直接|马上|立即|现在就|接着|继续|正在|已经在|已在|动手|请|帮我)(?:按.{0,10}|进入)?(?:做|开发|搭建|实现|写代码|动手|建设|落地|实施)|先写代码|开始开发|做出来|搭起来|建起来|跑通|完成开发|可运行|可试用|实现.{1,12}功能"#
        )
            || text.matches(#"按.{0,12}(?:已确认|已定|原定|定好|原有|原计划|原方案).{0,12}(?:继续|开发|推进|实现|执行|做)"#)
            || (TaskFocus.asksForTrial(text) && text.hasAny(["修好", "修完", "改好", "修复", "改完", "做完"]))
            || TaskBoundary.isDeliveryRequest(text)
        {
            return .implementation
        }
        if text.contains("需求整理") { return .review }
        return .undecided
    }

    func cue(for r: Request) -> (String, String) {
        let selected = r.decisions[Self.question.id] != nil
        switch self {
        case .undecided:
            if selected { return ("", "保留这次补充的推进方式。") }
            return ("先核对已有项目材料和当前进度，沿用已确认的要求。下一步已有约定时，在本轮授权范围内接着做。", "先接上已有进度，避免把项目搭建改成泛泛的分析。")
        case .review:
            return ("区分已经完成、仍缺依据和需要我决定的事项。现有材料能核实的内容不用再问。", "将已有进度和待定事项分开。")
        case .interview:
            if selected {
                return ("已有材料和已确认的决定直接沿用，只问会改变下一步的问题。", "从实际场景逐题确认，沿用已有决定。")
            }
            return ("先看已有材料，从一个实际使用场景问起。每次只问一个会改变下一步的问题，等我回答后再继续。", "保留逐题访谈的节奏，避免提前定方案。")
        case .plan:
            return ("结合已有进度，说明优先解决什么、先后顺序和还需要确认的取舍。", "让方案接上已有进度。")
        case .confirmation:
            return ("先核对已有材料，只做到约定的停止点。等我明确确认后再继续。", "保留确认后才能继续的要求。")
        case .implementation:
            if selected {
                return ("先核对现有版本和已完成的部分，从未完成处接着做。说明实际结果和未验证项。", "接上既有工作，按本轮选择验证。")
            }
            if r.input.matches(#"(?:不用|不要|无需|先不|不必|别|不做|暂不)(?:再|做|去|实际|进行){0,2}(?:测试|实测|验证|试用|验收|跑)"#) {
                return ("先核对已有进度，从未完成处接着做。", "保留本轮明确的开发范围。")
            }
            if let trial = TaskFocus.softwareCue(r.input) { return trial }
            return ("先核对已有进度，从未完成处接着做。用一条实际使用流程验证结果，说明哪些步骤尚未验证。", "保留实际开发要求，说明如何验证结果。")
        }
    }
}
