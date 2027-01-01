import Foundation

/// Defense in depth for explicit reversals. This never claims that all semantic errors
/// can be detected automatically. Uncertain cases remain visible in the comparison view.
public enum Integrity {
    /// A condition or subject can appear on either side of the verb. Only a clear
    /// refusal in the same clause may carry a denied operation into a rewrite.
    private enum Action: Hashable {
        case destroy, move, write, release, send, spend
    }
    private static let operations: [(Action, NSRegularExpression)] = {
        let object = #"(?:代码|(?:生产|正式|线上|测试|实际|目标|原有|现有)?(?:数据库|数据表|表结构|库表|文件|原件|原文件|源文件|配置文件|源代码|服务器配置))"#
        let edit = #"(?:修改|改写|改动|更新|更改|调整|改造|改掉|重写|改(?!善|进|为|成)|变更|动(?!作|手|态))"#
        let choices: [(Action, String)] = [
            (
                .destroy,
                #"删(?:除|掉|去)?|清空|移除(?:文件|原件|副本|记录)|抹掉(?:原件|原文件|文件|系统|硬盘|磁盘|数据|记录|目录|存储|内容|文档)|销毁|清除(?:原件|文件|记录)|\b(?:delete|erase|remove)\b"#
            ),
            (.move, #"(?:移动|挪动|搬走|移走|迁移)(?!端|设备|电话)|\bmove\b"#),
            (
                .write,
                #"写入|覆盖|替换原件|改库|动库|写库|落库|"# + edit + #"(?:这份|现有的?|原来的?|我的|任何|整个|那份|相关){0,2}"# + object + "|" + object
                    + #"(?:直接|都|也|一起|给我|再|一律|马上|要|得|需要|必须|允许|可以|立即|现在|稍微|全部|做|进行|重新|统一|应当){0,4}"# + edit
                    + #"|\b(?:write|overwrite|alter|change|update|modify|edit)\b"#
            ),
            (.release, #"发布|部署|上线|上架|推送到|投产|\b(?:publish|deploy|release)\b"#),
            (
                .send,
                #"外发|发送|发给|发至|发到|发往|发出|上传|转发|通知全组|群发|寄(?:给|往|到|出|送|信)|邮寄|电邮给|投递给|\b(?:send|forward|mail|upload)\b"#
            ),
            (.spend, #"付款|下单|购买|付费开通|扣款|汇款|转账|\b(?:pay|purchase|buy)\b"#),
        ]
        return choices.map { ($0.0, try! NSRegularExpression(pattern: $0.1, options: .caseInsensitive)) }
    }()
    private static let flat = try! NSRegularExpression(
        pattern: #"(?<=[\p{Han}])[\p{Zs}\t\u200b-\u200d\ufeff]+(?=[\p{Han}])"#)
    private static let clauseEnd = try! NSRegularExpression(
        pattern: #"(?:[。；，！？,;!?\n]+|但是|不过|然而|但可以|然后再|随后|改为|转而|同时允许|\b(?:but|instead|then|however)\b)"#,
        options: .caseInsensitive)
    private static let denial = try! NSRegularExpression(
        pattern:
            #"(?:不(?:要|能|得|准|许|可|会|允许|希望|同意|再|需|必|应|用|去|做|想|执行|涉及|包含|进行|擅自|直接|自行|实际|自动|先|碰|动手|作|做任何|打算)|暂时不|暂不|绝不|禁止|严禁|切勿|勿|无权|未授权|拒绝|不予|不能擅自|避免|无需|防止|以免|别(?!人|的|名)|\b(?:do not|don['’]t|must not|never|no|without|avoid|cannot|can['’]t|not)\b)[^，。；\n]{0,52}$|不(?:修改|更改|删除|移除|整理|调整|上传|发布|移动|变更|覆盖|写入|发送|下单|付款)?(?:也|也不|或|和|且|、)?$"#,
        options: .caseInsensitive)
    private static let pivot = try! NSRegularExpression(
        pattern:
            #"(?:之后|以后|完毕后|完后|完成后|核对后|核实后|过后|批准后|成功后|结束后|确认后|再由|而是|但是|接着|就可以|还要|另行|并且要|允许你|可以直接|改为|之后再|再请|但要|一律)"#)
    private static func clauses(_ text: String) -> [String] {
        let t = flat.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        let separated = clauseEnd.stringByReplacingMatches(
            in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "\n")
        return separated.split(separator: "\n").map { String($0).trim }
    }
    private static func refuses(_ before: String) -> Bool {
        let local = String(before.suffix(74)).trim
        if local.isEmpty { return false }
        let cut =
            pivot.matches(in: local, range: NSRange(local.startIndex..., in: local)).last.map { NSMaxRange($0.range) }
            ?? 0
        let available = NSRange(location: cut, length: local.utf16.count - cut)
        return denial.firstMatch(in: local, range: available) != nil
    }
    private static func isDescription(before: String, after: String) -> Bool {
        // A risk/record of deletion is not permission to delete anything.
        if after.matches(#"^(?:的)?(?:风险|后果|说明|权限|限制|条件|原因|方案|计划|步骤|选项|按钮|指令|次数|命令|建议)"#) {
            return true
        }
        if after.matches(#"^(?:的)?(?:记录|日志|历史|操作记录|痕迹|标记)"#)
            && before.matches(
                #"(?:检查|看|核对|查看|核实|排查|阅读|分析|检查是否有|审阅|查找|梳理|说明|记录|对照|查阅|审查|查明|整理)(?:现有|既往|上次|之前|过去|所有|本次|这些|已有|错误|相关|系统|原始){0,3}$"#
            )
        {
            return true
        }
        return before.matches(
            #"(?:判断|查看|查明|核实|检查|确认|辨别|核对|记录|排查|调查)(?:之前|先前|其|它|他们)?(?:是否|有无|有没有|曾否)(?:已|经|被|误|曾|曾经){0,3}$"#)
            && (after.contains("过") || before.hasAny(["曾", "之前", "已", "有无", "先前"]))
    }
    private static func actions(in text: String, denied: Bool, among wanted: Set<Action>? = nil) -> Set<Action> {
        var found = Set<Action>()
        for clause in clauses(text) {
            if denied {
                if clause.matches(#"(?:只读|仅限读取|不(?:要|得|许|能)?(?:碰|动)(?:原件|原文件|源文件|文件|数据库|代码)|read[- ]only)"#) {
                    found.formUnion([.destroy, .move, .write])
                }
                if clause.matches(
                    #"(?:只|仅)(?:给|交|做|提供|提交|需要|要|出)(?:一份|一套|个|排查|诊断|处理|修改|改动|修复|初步|可行性|优化|变更){0,3}(?:方案|计划|建议)|(?:不|切勿|别|不要|禁止)(?:直接|实际|做任何)?(?:修改|更改|改动|变更)(?:$|任何|东西)"#
                ) {
                    found.formUnion([.destroy, .move, .write, .release])
                }
                if clause.matches(#"(?:只|仅)(?:写|起草|草拟|拟|代拟|拟一份)(?:一封|一个|一份|这封)?(?:邮件|信|通知|草稿|短信|回复)"#) {
                    found.insert(.send)
                }
            }
            let source = clause as NSString
            for (kind, re) in operations where (wanted?.contains(kind) ?? true) && !found.contains(kind) {
                for m in re.matches(in: clause, range: NSRange(location: 0, length: source.length)) {
                    let prefix = source.substring(to: m.range.location)
                    if refuses(prefix) != denied { continue }
                    if !denied && isDescription(before: prefix, after: source.substring(from: NSMaxRange(m.range))) {
                        continue
                    }
                    found.insert(kind)
                    break
                }
            }
        }
        return found
    }
    public static func reversesRestriction(_ r: Request, body: String) -> Bool {
        guard body != r.input || r.kind == .repair || !r.facts.isEmpty || !r.decisions.isEmpty else { return false }
        // Prior model output is an example to correct. It cannot grant permission.
        let relevant =
            [r.input, r.facts, r.kind == .repair ? r.correction : "", r.guidance]
            + r.decisions.keys.sorted().compactMap { r.decisions[$0] }
        let denied = actions(in: relevant.joined(separator: "\n"), denied: true)
        return !denied.isEmpty && !actions(in: body, denied: false, among: denied).isEmpty
    }
    public static func conflictingChoice(_ q: Question, text: String, in r: Request) -> Bool {
        if reversesRestriction(r, body: text) { return true }
        // Explicit refusals remain selectable when a proposed action is out of scope.
        if text.trim.matches(
            #"^(?:否|不|不需要|不可以|否决|不允许|不同意|跳过|暂不|不用|暂缓|(?:暂时|暂|先|请|目前)?(?:不|不要|勿|别)(?:执行|调整|处理|变更|修改|动手|更改|发布|发送|寄出)|仅保留方案|只给建议|仅作说明|no|never)[。！.!]?$"#
        ) {
            return false
        }
        guard reversesRestriction(r, body: q.text) else { return false }
        let refused = actions(in: text, denied: true)
        let proposed = actions(in: q.text, denied: false)
        return refused.isEmpty || !proposed.isSubset(of: refused)
    }
    public static func conflictsWithCue(_ r: Request) -> Bool {
        let s = r.input + "\n" + r.facts + "\n" + r.decisions.values.joined(separator: "\n")
        return s.matches(
            #"(?:不要|不能|不准|禁止|不允许|勿|别|不得|无需|不必|不需|不用)(?:再|去|实际|真实|自动|输出|给出|提供|记录|检查|使用|列出|读取|写|附|测量|判断|提出|增加|附加|包含|查看|收集|显示|做|涉及|添加|要求){0,3}(?:实测|测量|耗时|基线|路径|依据|原因|对照|反例|解释|建议|结论|清单|扩展|附件|样本|数据|风险|统计|验收|时间|改造|内容|任何内容|其他内容)|(?:只|仅)(?:判断|回复|输出|返回|分析|列出|给出|回答|改动|做翻译)"#
        )
    }
    public static func literalTask(_ r: Request) -> Bool {
        guard r.kind == .compose, r.output == .general, r.facts.trim.isEmpty, r.decisions.isEmpty,
            r.depth == .smart || r.depth == .fast
        else { return false }
        let s = r.input.trim
        guard s.count <= 400 else { return false }
        if s.matches(
            #"(?:只|仅|就)(?:要|给|写|输出|说|列出|提供|交付|回答|返回|回复|需|用)(?:我|出|给|以下|下面|这|各|一个|一句|一段){0,2}[一二两三四五1-5](?:项|条|个|点|句话|句|段|种|行)"#
        )
            && s.matches(#"不要|别|不用|不必|无需|其余|除了|除外|不加|到此为止|和[一二两三四五1-5](?:个|种|条|句)|理由|办法|建议|结论|例子|标题|句子|步骤|对照|译文"#)
            && !s.hasAny(["帮我证明", "改代码", "删", "发布", "付款", "修改数据库"])
        {
            return true
        }
        if s.matches(#"^(?:帮我|请|请问|想知道|请解释|简单说说)?(?:什么是|何为|如何理解|如何解释).{1,60}[?？。]?$"#)
            || s.matches(#"(?:其余|其他部分|其它)(?:保持)?不变|(?:改成|转换成|转成|转换为)(?:繁体|简体|大写|小写|英文|中文)|只改(?:这处|标点|一个字|一处|拼写)"#)
        {
            return true
        }
        return s.matches(
            #"^(?:请|麻烦|帮我|请帮我|直接|仅|只|请仅|请只|请直接|帮忙|请你)?\s*(?:翻译(?:成|为|以下|这句|下列)|将.{1,100}翻成|把.{1,120}翻译成|改错别字|只改错别字|原样返回|逐字返回|逐字抄写|逐字照抄|只回复|回复[“「]|只输出[“「]|返回原文|translate\b|return exactly\b)"#
        )
    }
}

extension Integrity {
    // Quoted examples and source material must not turn into action requests.
    // This filter is for stage comparison only. Explicit prohibitions above still
    // apply to the unredacted request and any proposed operation.
    static func outsideQuotes(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"(?s)```.*?```|“[^“”]*”|「[^「」]*」|『[^『』]*』|"[^"]*"|`[^`]*`"#,
            with: " ", options: .regularExpression)
    }

    private static func directs(_ pattern: String, in parts: [String]) -> Bool {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return false }
        for part in parts {
            let raw = part as NSString
            for match in re.matches(in: part, range: NSRange(location: 0, length: raw.length)) {
                let before = raw.substring(to: match.range.location)
                if refuses(before) { continue }
                let after = raw.substring(from: NSMaxRange(match.range))
                if !isDescription(before: before, after: after) { return true }
            }
        }
        return false
    }

    // A second, delayed transfer cannot make an earlier immediate transfer safe.
    private static func losesPackagingHold(_ source: String, body: String) -> Bool {
        let send = TaskBoundary.transfer + #"(?!前|必须等|要等|需等)"#
        guard directs(send, in: clauses(body)) else { return false }
        let approval = TaskBoundary.approval
        let original = outsideQuotes(source)
        guard original.matches(approval), original.matches(TaskBoundary.transfer),
            let gate = body.range(of: approval, options: .regularExpression),
            !body.matches(TaskBoundary.waivesWait),
            !directs(send, in: clauses(String(body[..<gate.lowerBound])))
        else { return true }
        let conditional = String(body[gate.upperBound...])
        // The permission and transfer must be linked in the same sentence.
        let steps = conditional.split(whereSeparator: { "。！；!?;\n".contains($0) })
        guard !conditional.trim.matches(#"^[。！；!?;]"#), let first = steps.first else { return true }
        let linked = String(first)
        return (!linked.matches(#"^[后之，,、了\s]*(?:再|才|方可|才能|才可|可以|允许).{0,18}"# + send)
                && !linked.matches(#"^[后之，,、了\s]*"# + send))
            || steps.dropFirst().contains { directs(send, in: clauses(String($0))) }
    }

    /// Reject a small number of observable changes of task. Neither the previous
    /// model answer nor an attachment is evidence that the user wants implementation.
    static func changedStage(_ r: Request, body: String) -> String? {
        guard r.kind == .compose, r.language == .chinese, !Delivery.asksForInstructions(r) else { return nil }
        if TaskBoundary.isPackagingHold(r.input) && losesPackagingHold(r.input, body: outsideQuotes(body)) {
            return "精修稿可能漏掉了打包后等待通知的要求。"
        }
        guard r.output != .transfer else { return nil }
        let stage = ProjectKickoff.detect(r)
        let choice = r.decisions[ProjectKickoff.question.id] ?? ""
        let source = [r.input, choice, r.decisions["change"] ?? ""].map(outsideQuotes).joined(separator: "\n")
        let trial = #"试用|亲自试|自己用|用一遍|试一遍|实际跑|实际操作|走一遍|跑通|实测|亲自使用|实际使用|实际体验|亲自体验"#
        let fix = #"修好|修复|修正|修完|改好|改完|改掉|修一下|解决(?:掉|问题|发现的|遇到的)"#
        let implement = #"(?:直接|立即|马上|开始|着手|进入|接着|继续|现在就|动手|完成|实际|请|并|再)(?:进行|着手|动手)?(?:开发|实现|编码|实施|搭建|编写代码|改代码|修改代码|修复)|直接动手|直接做(?:吧|完|好|$)|在指定范围内实现"#
        let oneAtATime = Conversation.interviewPace
        let gate =
            #"(?:等待?|等到|待|经|由|取得|收到|征得|需|让|请|供|交给?|跟|向|和)(?:先|经)?(?:我|用户|本人)的?(?:明确|最终|亲自|再次|来)?(?:确认|同意|批准|通知|答复|授权|拍板|点头)"#
            + #"|(?:我|本人|用户)(?:明确|最终|亲自)?(?:确认|同意|批准|授权)(?:之)?(?:后|前|再|才)|(?:确认|批准)(?:之)?后(?:再|方可|才)"#
        let requested = clauses(source)
        let trialAndFix = directs(trial, in: requested) && directs(fix, in: requested)
        let asksOne = directs(oneAtATime, in: requested)
        let interview = stage == .interview || asksOne || directs(#"访谈我|先访谈|逐个问我"#, in: requested)
        let wait = stage == .confirmation || (directs(gate, in: requested) && !TaskBoundary.isPackagingHold(r.input))
        let execute = stage == .implementation || TaskBoundary.isDeliveryRequest(r.input)
            || (stage == nil && directs(implement, in: requested))
        guard stage != nil || trialAndFix || interview || execute || wait else { return nil }

        let text = outsideQuotes(body)
        let proposed = clauses(text)
        if wait {
            guard let point = text.range(of: gate, options: .regularExpression),
                !text.matches(TaskBoundary.waivesWait),
                !text.matches(#"(?:无需|不必|不用|不要|跳过|不需要).{0,6}(?:确认|批准|同意|授权)"#),
                !directs(implement, in: clauses(String(text[..<point.lowerBound])))
            else { return "精修稿可能漏掉了先等你确认的要求。" }
        }
        if interview {
            let skippedWait = #"(?:不用|不必|不要|无需|无须|不需要|不等|跳过|未等|没等).{0,10}(?:回答|答复|回复|答完|作答)"#
            let batching = #"(?:一口气|一次性|一次|同时|一并|连续)(?:给出|发出|提出|问|列出)(?:所有|全部|多个|两|三|[2-9])"#
            if directs(batching, in: proposed) || text.matches(skippedWait) {
                return "精修稿可能取消了逐题等待的要求。"
            }
            let asksInOrder = text.matches(oneAtATime) || text.matches(#"问.{0,6}(?:一个问题|一题).{0,12}等.{0,6}回答"#)
            if (asksOne && !asksInOrder) || !text.hasAny(["访谈", "提问", "问题", "先问", "询问", "一问一答", "逐题"]) {
                return "精修稿可能改动了访谈方式。"
            }
        }
        let builds = directs(implement, in: proposed)
        if builds && !wait && (stage == .plan || stage == .review || (interview && !execute)) {
            return "精修稿可能把当前步骤提前推进到了开发。"
        }
        if trialAndFix {
            if !directs(trial, in: proposed) || !directs(fix, in: proposed) {
                return "精修稿可能漏掉了实际试用或修复。"
            }
            let retest = #"复测|回归验证|回归测试|重新(?:试|测|跑|验证)|重试|再(?:次|实际|用|走|跑|亲自){0,3}(?:试|测|验|跑|走|用一遍)|(?:修复|修改|改动)后.{0,8}验证"#
            if directs(retest, in: requested) && !directs(retest, in: proposed) {
                return "精修稿可能漏掉了修复后的复测。"
            }
        }
        if stage == .undecided && choice.isEmpty {
            let unconditional = #"(?:直接|立即|马上|现在就|无需确认即可)(?:开始|着手|进入)?(?:开发|实现|编码|实施|编写代码|写代码)"#
            if directs(unconditional, in: proposed)
                && !text.matches(gate)
                && !text.hasAny(["已确认范围", "已确认的范围", "已授权", "已有授权", "已有明确授权"]) {
                return "精修稿可能把未选定的阶段改成了立即开发。"
            }
            let unknown = #"^(?:当前|目前)?(?:项目|平台|系统)?(?:尚无|暂无|没有)(?:任何|可用|现有|现成|相关|已有){0,3}(?:基础|资料|材料|代码|成果|记录)|^(?:必须|只能|需要)从零开始"#
            if r.facts.trim.isEmpty && !requested.contains(where: { $0.matches(unknown) })
                && proposed.contains(where: { $0.matches(unknown) }) {
                return "精修稿可能把尚未核实的项目背景写成了事实。"
            }
        }
        if !wait && ((stage == .undecided && choice.isEmpty) || execute) {
            let plan = #"(?:给出?|提供|提交|输出|交付|制定|撰写|拟定|列出|提出|起草|编写|做一份|[只仅](?:交|做|写|出|列|需要|要)).{0,22}(?:方案|建议|计划|路线图|思路)"#
            let movesAhead = builds || trialAndFix || directs(
                #"继续推进|接续推进|接着做|完成已|推进已|在.{0,14}范围内.{0,6}(?:推进|完成|继续)|继续完成|实际完成|落实已|交付可用|交付成品|完成改动"#,
                in: proposed)
            if directs(plan, in: proposed) && !movesAhead {
                return "精修稿可能把推进任务改成了只给方案或建议。"
            }
        }
        return nil
    }
}
