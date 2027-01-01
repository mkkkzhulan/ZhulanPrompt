import Foundation

public enum Composer {
    /// A short, lossless local path. No simulated model output when offline.
    private static func cue(_ r: Request) -> (String, String) {
        let s = r.input + "\n" + r.facts
        if r.kind == .repair { return ("", "让执行方只返修偏差，保留已正确的部分。") }
        if Delivery.textOnly(r.input) || Delivery.asksForInstructions(r) {
            return ("", "保留本轮代拟或改写要求，不加入文稿里的执行步骤。")
        }
        if r.decisions["fileScope"] == "只列清单和差异，保留原件" {
            return (
                "只读核对本次指定范围。按相对路径列出缺失项、同名不同内容项和无法核验项，附判断依据。缺少核对清单时先标明缺什么。到此停止，保留原件，不补写、不移动、不删除。", "把清点与补齐分开，避免沿用旧授权。"
            )
        }
        if r.decisions["evidence"] != nil {
            return ("明确比较对象、判断标准和已有证据能支持的范围。若资料不足，标明仍缺的依据。", "把待验证的判断写成假设，避免预设结论。")
        }
        if TaskFocus.boundedEdit(r.input) || TaskFocus.isContinuation(r.input) {
            return ("", "保留原话里的指代和限制。")
        }
        if TaskFocus.isRoster(r.input) {
            if r.input.hasAny(["缺交", "未交", "没交", "未提交", "没提交", "没有提交", "补交", "迟交", "未报"]) {
                return ("按应交名单逐人核对提交记录，区分已补交、仍未交和记录不足。缺少依据时标为待核，不直接算作未交。", "避免把已补交或缺少记录的人算成未交。")
            }
            return ("", "保留名单范围和筛选条件。")
        }
        let clear =
            Integrity.literalTask(r)
            || (s.count < 84
                && s.hasAny([
                    "什么意思", "怎么读", "怎么念", "翻译成", "翻译为", "翻译一下", "是什么", "什么是", "定义", "等于", "帮我算", "改错别字", "只输出", "只回复",
                    "写一句", "多少", "不超过", "简要解释", "润色这句", "用一句话", "翻成英文", "换算", "返回原文",
                ]))
            || s.matches(#"^(\d|[0-9 +\-×÷*/=?？.,()（）%]+)$"#)
            || (s.hasAny(["只", "不要", "别"]) && s.hasAny(["直接", "按原", "原样", "不要扩展", "不要扩写", "逐字", "保留原文"]))
        if clear { return ("", "原话已经清楚，沿用你的表达。") }
        if let boundary = TaskBoundary.cue(r.input) { return boundary }
        if let stage = ProjectKickoff.detect(r) { return stage.cue(for: r) }
        if s.hasAny(["同比", "去年全年", "上年全年", "去年一整年", "同期"]) && !s.hasAny(["不可比", "口径", "不称", "不能叫"]) {
            return ("先核对两组数据的统计周期和计算口径。周期不一致时，明确写出各自的时间范围，避免误称同比。", "比较期不同，变化幅度和同比的含义也不同。")
        }
        if !TaskFocus.writingFromMaterial(r.input) && r.input.hasAny(["外盘", "磁盘", "备份", "附件", "文件夹", "资料", "目录", "照片", "文件"])
            && r.input.hasAny(["去重", "整理", "清理", "核对", "补缺", "归档", "重复", "备份", "比对"])
        {
            if s.hasAny(["只", "不删", "不动", "不改", "仅", "保留", "别动"]) {
                if s.contains("路径") && s.hasAny(["不动", "不删", "禁止", "别", "不改", "仅"]) {
                    return ("", "操作范围和保护要求已经写清楚。")
                }
                return ("每个判断附相对路径和依据。同名但内容不同、无法核验的项目单独标出。", "同名不代表同一份内容，核对路径能避免误判。")
            }
            return ("区分缺失、同名不同内容、可确认重复和无法核验的项目。标出依据，未明确授权的改动留待确认。", "把核对与实际改动分开，避免沿用旧授权。")
        }
        if s.hasAny(["交接", "转移到", "接手", "后续", "迁移", "换电脑"])
            && s.hasAny(["项目", "继续开发", "m1", "m5", "机器", "源码", "智能体", "交接"])
        {
            return ("区分当前环境已验证的结果与接手后仍需验证的项目。路径和依赖按目标环境重新核对，不带入密钥或私人历史。", "交付源码和在另一台机器上成功运行需要分别验证。")
        }
        switch r.activeScenario {
        case .software:
            // “每次只问一个问题” describes the interview, not a reported software defect.
            if ProjectKickoff.asksForInterview(Integrity.outsideQuotes(r.input)) {
                return ("", "保留访谈顺序和提问方式。")
            }
            if let focused = TaskFocus.softwareCue(r.input) { return focused }
            if s.hasAny(["慢", "性能", "卡顿", "速度", "耗时", "内存", "延迟", "不流畅", "有点卡"]) {
                if s.hasAny(["只给方案", "排查方案", "诊断方案", "先给方案", "怎么查", "测量办法", "先讲思路", "先出方案"])
                    || r.decisions["change"] == "先出诊断和建议，暂不改动"
                {
                    return (
                        "本轮只交排查建议，暂不修改。区分已知现象和待验证的原因，说明如何分段定位耗时、记录基线，以及后续怎样用相同数据和操作复测。", "先把慢在哪里和怎样复测写清，保留只出方案的范围。"
                    )
                }
                if s.hasAny(["基线", "前后对比", "对照", "分段测量", "相同数据"]) { return ("", "你已经说明了怎么做对照。") }
                return ("在相同数据和操作条件下记录当前耗时，按阶段定位瓶颈。把实测结果和推测分开，说明怎样复测。", "先保留可复现的基线，才能判断后续改变有没有用。")
            }
            if s.hasAny(["报错", "闪退", "崩溃", "异常", "问题", "修复", "bug", "失效"]) {
                return ("先核对触发条件、预期和实际表现，区分已复现的现象与推测。给出一个验证办法。", "把症状和根因分开，便于验证。")
            }
            if s.hasAny(["界面", "好看", "设计", "高级"]) {
                return ("围绕最常用的操作说明改动理由，用具体的使用前后对比说明效果。", "把视觉感受落实到实际操作。")
            }
            if s.hasAny(["开发", "优化", "实现", "重构", "增加", "新增", "做一个"]) {
                return ("聚焦本次提出的功能，保留无关行为。用一个实际操作说明如何判断目标已达成。", "用真实操作说明完成条件。")
            }
        case .science:
            if s.hasAny(["dsc", "热分析", "热流曲线"]) && !s.hasAny(["升温速率", "测量条件", "归一化"]) {
                return ("先看样品是否可比，核对质量、前处理、温度程序与基线。分开说明曲线上的观察、可能解释和仍需对照的部分。", "DSC 的峰位或峰面积可能受测试条件影响，不能只凭一条曲线下结论。")
            }
            if s.hasAny(["证据", "假设", "混杂", "不确定"]) && s.hasAny(["结论", "对照", "局限"]) { return ("", "已写清证据要求和结论范围。") }
            if s.hasAny(["验证", "因果", "证明", "实验", "dsc", "研究", "结论", "趋势", "最优", "比较", "对比", "数据", "论文"]) {
                return ("把观察结果、可能解释和待验证判断分开。检查对照条件及其他可能解释，指出现有证据能支持到哪一步。", "材料能支持的结论，可能比原来的假设更窄。")
            }
        case .innovation:
            if s.hasAny(["立项", "机会", "值得", "方向", "创新", "可行"]) && !s.hasAny(["只收集", "只整理", "只要清单"]) {
                return ("把已有事实和假设分开。对推荐方向说明可行依据、最有力的反对理由，以及最低成本的验证办法。", "判断一个机会是否值得投入，需要知道什么证据会改变决定。")
            }
            if s.hasAny(["调研", "竞品", "市场", "盘点"]) {
                return ("优先使用能核验的原始资料，标明来源和时间，区分公开信息与推断。", "明确证据来源，避免把调研直接推成立项。")
            }
        case .office:
            if s.hasAny(["汇报", "周报", "总结", "会议", "纪要", "月报", "进度", "报告"]) {
                return ("按读者需要先写结论，分清进展、风险和待定项。没有提供的数字、责任人或时间不自行补全。", "区分已完成和待确认事项，避免虚构进度。")
            }
            if TaskBoundary.topic(s).hasAny(["回复", "邮件", "通知", "消息"]) {
                return ("沿用已有事实和语气，不添加未确认的承诺、时限或收件人。", "保留原有事实和承诺边界。")
            }
        case .handoff:
            if s.hasAny(["自动", "定时", "重复", "每天", "每周"]) {
                return ("说明触发条件、如何避免重复执行、失败时怎样提醒，以及哪一步需要人工确认。", "自动化最容易漏掉重复触发和失败处理。")
            }
        case .life, .automatic:
            if s.hasAny(["旅游", "旅行", "周末", "行程", "亲子", "路线", "游玩", "出行"]) {
                return ("按照可用时间和明确的出行限制来安排。把需要临行确认的信息单列。", "把时间限制和待确认信息分开。")
            }
            if s.hasAny(["参考", "高级", "科技感", "设计", "好看"]) {
                return ("把风格拆成可观察的特征。说明借鉴了哪些细节，未指定的偏好用可选建议表达。", "用可观察的特征表达主观感受。")
            }
        }
        return ("", "没有发现需要改写的关键点，可直接沿用原话。")
    }
    /// A terse answer on an interview card needs its subject when copied on its own.
    private static func answerText(_ value: String, to question: Question) -> String {
        switch question.id {
        case "speed":
            if value == "暂时不确定，分段测量定位" { return "还不确定具体慢在哪一步，请分段定位" }
            if question.options.contains(value) { return "重点关注" + value + "这一段" }
        case "audience":
            if value == "内部同事，方便跟进" { return "写给内部同事，让他们看完就知道下一步跟进什么" }
            if value == "负责人，方便做决定" { return "写给负责人，优先说明需要做什么决定和依据" }
            if value == "外部读者，去掉内部细节" { return "面向外部读者，去掉内部细节" }
            if question.options.contains(where: value.contains) { return "主要读者与用途为" + value }
        case "check":
            if value == "逐项对照原目标与未完成项" { return "完成后逐项对照原目标，标明尚未完成的部分" }
            if question.options.contains(value) { return "完成后请用" + value + "核对结果" }
        case "reference":
            if question.options.contains(value) { return "参考图主要借鉴" + value }
        case "purpose":
            if question.options.contains(value) { return "这次主要希望" + value }
        default: break
        }
        if question.id.hasPrefix("ai.") { return question.text + " " + value }
        return value
    }
    public static func compose(_ r: Request, questions: [Question]? = nil) -> Advice {
        if Conversation.keepInThread(r) {
            return Advice(r.input, explanation: "这句话依赖上文，适合在原对话里用。换对话时请补上选定内容。",
                interpretation: r.input.trim, notes: ["新对话看不到之前的选项。请回到原对话使用，或补上选定内容。"])
        }
        let src = r.input.trim
        let qs = questions ?? Rules.questions(r)
        let chosen = qs.compactMap { q -> String? in
            guard let a = r.decisions[q.id], !a.trim.isEmpty else { return nil }
            return answerText(a, to: q)
        }
        let rest = r.decisions.keys.filter { key in !qs.contains(where: { $0.id == key }) }.sorted()
            .compactMap { r.decisions[$0] }
        let answers = chosen + rest
        let single = Conversation.oneAtATime(r)
        let unresolved = single ? Array(Rules.pending(r, in: qs).prefix(1)) : qs.filter { r.decisions[$0.id] == nil }
        let suggestion = cue(r)
        let omit = Integrity.conflictsWithCue(r) && r.kind == .compose
        let cue = omit ? "" : suggestion.0
        let why = omit ? "保留本次明确范围，没有额外增加执行要求。" : suggestion.1
        var parts = [String]()
        if r.kind == .repair {
            parts += [
                "请沿用上面的工作，只返修以下偏差。", "原要求\n\(src)", "上一版节选（仅作对照）\n\(r.previous.trim)", "本轮纠正\n\(r.correction.trim)",
                "保留未受影响且正确的内容。若无法满足，请说明缺少的条件。",
            ]
        } else if r.decisions["evidence"] != nil {
            parts.append("请把下面的原始判断作为待核验假设。\n" + src)
        } else {
            parts.append(src)
        }
        if !r.facts.trim.isEmpty { parts.append("已提供的材料\n" + r.facts.trim) }
        let visibleAnswers = answers.filter { value in
            if value == "只列清单和差异，保留原件" && cue.contains("只读核对") { return false }
            if value == "先出诊断和建议，暂不改动" && cue.contains("只交排查建议") { return false }
            if value == "还不确定具体慢在哪一步，请分段定位" && cue.contains("分段定位") { return false }
            return true
        }
        if !visibleAnswers.isEmpty {
            if visibleAnswers.count == 1 && r.kind == .compose {
                parts.append(visibleAnswers[0].trimmingCharacters(in: CharacterSet(charactersIn: "。")) + "。")
            } else {
                parts.append("本次已确认\n" + visibleAnswers.map { "- " + $0 }.joined(separator: "\n"))
            }
        }
        if !unresolved.isEmpty {
            parts.append("仍需确认（不要代为决定）\n" + unresolved.map { "- " + $0.text }.joined(separator: "\n"))
        }
        if single && !r.skipped.isEmpty {
            parts.append("跳过的选择仍未确认，请勿代为决定。")
        }
        if !cue.isEmpty && !answers.contains(cue) && !src.contains(cue) { parts.append(cue) }
        if !r.guidance.trim.isEmpty && !Integrity.literalTask(r) && !Rules.limitsScope(r.input) {
            parts.append("表达偏好（以本次要求为准）\n" + r.guidance.trim)
        }
        let main = parts.joined(separator: "\n\n")
        var draft = main
        switch r.output {
        case .general: break
        case .agent:
            draft =
                "本轮任务\n" + main
                + "\n\n执行边界\n以本轮明确要求为限。只要求方案时，停在方案。遇到会改变范围、费用或对外操作的情况，先确认。\n\n回传\n列出实际完成项、可复核的依据和未验证部分。"
        case .transfer:
            draft = "接手说明\n" + main + "\n\n接手时先核对现有材料、版本、路径及上次结论。将已验证、待核与缺失项分开，保留原件。按已授权的下一步推进，回传实际结果、阻断与接续建议。"
        case .stages:
            draft = """
                共同目标与约束
                \(main)

                01  核对范围
                输入：上面的原始需求与材料。
                交付：明确本轮目标、限制与缺失依据。
                验收与接续：目标明确、关键分歧已确认后，将核对结论交给下一步。

                02  完成本轮交付
                输入：共同目标与第 01 步确认的范围。
                交付：在明确范围内完成所需成果，保留未决项。仅要方案时停在方案。
                验收与接续：逐项对应原要求，并附可复核的依据，再交给复核方。

                03  独立检查
                输入：原要求、确认记录、第 02 步成果与依据。
                交付：列明满足、偏差和未验证项。
                验收与接续：只回交未解决部分，保留正确内容，不自行发布或外发。
                """
        }
        if r.output == .agent && (r.target == .codex || r.target == .qoder) && r.activeScenario == .software {
            draft += "\n回报实际核对的文件与验证结果。未运行的检查明确标注，缺少环境时不要假定测试通过。"
        }
        if r.voice == .engineering && r.output == .general && draft != src { draft = "任务与边界\n" + draft }
        if r.voice == .concise {
            let compact = draft.replacingOccurrences(of: "\n\n", with: "\n")
            if r.respectsLock(compact) { draft = compact }
        }
        if r.voice == .professional && draft != src { draft += "\n表述严谨，明确区分事实和建议。" }
        if r.target == .qoder && r.output == .transfer { draft += "\n请核对输入、输出位置及执行顺序，逐项回传验收依据。" }
        var notes = unresolved.map { "待定 · " + $0.text }
        if r.language != .chinese { notes.append("本机保留原语言。使用 Codex 精修后按所选语言生成。") }
        if Rules.demandsAction(src) { notes.append("操作边界 · 明意只处理文字，不执行文中的操作。") }
        if r.activeScenario == .science && r.input.hasAny(["dsc", "热流曲线"]) {
            notes.append("术语 · 基线是用来判断峰形和面积的参照，处理不同会影响比较。")
        }
        if r.activeScenario == .software && cue.contains("基线") { notes.append("术语 · 基线是改动前按相同条件测得的表现，用来判断有没有变快。") }
        if r.activeScenario == .innovation && r.input.hasAny(["方向", "值得", "立项"]) {
            notes.append("反方 · 同类产品多只能提示已有供给，还需要验证需求和选择理由。")
        }
        if r.depth == .fast && r.output == .general && r.kind == .compose && answers.isEmpty && r.facts.trim.isEmpty
            && cue.isEmpty && r.guidance.trim.isEmpty
        {
            draft = src
        }
        let continuation = r.kind == .compose && r.facts.trim.isEmpty && TaskFocus.isContinuation(src)
        if continuation { notes.insert("新对话看不到之前的选项。请回到原对话使用，或补上选定内容。", at: 0) }
        let explanation =
            continuation ? "这句话依赖上文，适合在原对话里用。换对话时请补上选定内容。"
            : !unresolved.isEmpty
            ? "尚未确认的选择单独列出，不作为本次授权。"
            : draft == src
                ? "原话已经清楚，可以直接使用。"
                : (r.output == .stages
                    ? "拆成可接续的三段，各段保留输入、交付和验收条件。" : (!answers.isEmpty && cue.isEmpty ? "已把本次选择写进指令。" : why))
        return Advice(
            draft == src ? r.input : draft, explanation: explanation,
            interpretation: r.kind == .repair ? r.correction.trim : src, notes: notes
        )
    }
}
