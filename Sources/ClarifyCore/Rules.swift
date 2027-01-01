import Foundation

/// Deterministic, on-device checks. A suggestion only becomes part of the user's goal after selection.
public enum Rules {
    public static func classify(_ text: String) -> Scenario {
        classify(text, facts: "")
    }

    public static func classify(_ text: String, facts: String) -> Scenario {
        // An explicit deliverable beats background nouns, such as “测试” inside a weekly report.
        let original = Integrity.outsideQuotes(String(text.prefix(200)))
        let lead = TaskBoundary.topic(original)
        if TaskBoundary.isPackagingHold(original) { return .handoff }
        if TaskBoundary.isDeliveryRequest(original) { return .software }
        if TaskFocus.isRoster(lead) { return .office }
        if lead.matches(
            #"(?:整理成|写成|拟|出一份|生成|写|准备|发|做|润色|改成|汇总成|起草).{0,12}(?:周报|月报|会议纪要|汇报|邮件|通知|简报|演示文稿|发言稿|邀请函)|^(?:周报|月报|会议纪要|邮件草稿)"#
        ) {
            return .office
        }
        if lead.matches(
            #"(?i)交接(?:包|说明|文档|材料|指令)|接手(?:说明|人)|(?:换到|迁到|迁移|移到|转移到|交给).{0,15}(?:M[1-9]|机器|同事|智能体|继续开发|接着做)"#
        ) {
            return .handoff
        }
        if ProjectKickoff.isBuildRequest(text) { return .software }
        if lead.matches(#"(?:外盘|目录|文件夹|备份).{0,12}(?:清理|去重|归档|整理|核对|缺|同步|重复)"#) {
            return .handoff
        }
        if lead.hasAny(["提示词优化器", "本轮只诊断", "启动慢", "打开有点慢", "界面卡", "复现步骤", "运行报错", "工作台打开", "崩溃", "闪退"]) { return .software }
        if lead.hasAny(["是否立项", "新品机会", "竞品分析", "竞品调研", "市场调研"]) { return .innovation }
        if lead.hasAny(["最优", "对照组", "因果关系", "实验分析", "开题", "样品差异"]) { return .science }
        let vocabulary: [(Scenario, [String])] = [
            (
                .handoff,
                [
                    "交接", "接手", "继续开发", "迁移", "移交", "同步", "定时", "自动化", "智能体", "资料整理", "整理资料", "清理", "外盘", "工作流", "回传",
                    "归档", "交给", "去重", "备份", "迁到", "agent", "rsync",
                ]
            ),
            (
                .software,
                [
                    "工作台", "首屏", "界面布局", "软件试用", "排错", "程序", "软件", "性能", "报错", "卡顿", "开发", "网页", "页面", "界面", "功能", "打开慢", "很慢", "代码", "数据库", "耗时", "闪退",
                    "崩溃", "提速", "网站", "平台", "重构", "bug", "debug", "macos", "swift", "app", "api", "登录", "浏览器",
                ]
            ),
            (
                .innovation,
                ["竞品", "创新", "市场", "立项", "赛道", "概念", "消费者", "新品", "商机", "产品机会", "差异化", "卖点", "研发方向", "选品"]
            ),
            (
                .science,
                [
                    "曲线", "稳定性", "研究", "实验", "样本", "分析", "数据", "论文", "浓度", "峰值", "因果", "机理", "机制", "含量", "文献", "温度", "测试", "样品",
                    "最优", "原料", "dsc", "统计", "定量", "对照组", "相关性", "显著",
                ]
            ),
            (
                .office,
                [
                    "邮件", "周报", "月报", "汇报", "演示", "通知", "同事", "领导", "发言", "ppt", "会议", "纪要", "回复", "海报", "excel",
                    "报表", "公文", "客户", "公告", "翻译", "润色", "简报", "老板", "老板看", "报告", "转发", "总结",
                ]
            ),
            (
                .life,
                [
                    "智能家居", "旅游", "行程", "家人", "旅行", "装修", "家里", "菜单", "健身", "晚餐", "周末", "孩子", "学习", "攻略", "家庭", "绘画",
                    "故事", "视频", "设计", "家居", "海边",
                ]
            ),
        ]
        // Only consult background vocabulary if the instruction has no subject of its own.
        func subject(_ source: String) -> Scenario? {
            guard !source.isEmpty else { return nil }
            let data = Data(source.lowercased().utf8)
            let scored = vocabulary.map { (cat, terms) in
                (cat, terms.reduce(0) { $0 + (data.range(of: Data($1.utf8)) != nil ? (2 + min($1.count, 4)) : 0) })
            }
            guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 > 0 else { return nil }
            return best.0
        }
        return subject(TaskBoundary.topic(text)) ?? subject(facts) ?? .life
    }

    public static func demandsAction(_ s: String) -> Bool {
        s.hasAny(["删除", "清空", "移动文件", "发布", "代发", "覆盖", "修改数据库", "上传", "直接发", "发给", "下单", "付款", "部署", "投产"])
    }
    public static func limitsScope(_ s: String) -> Bool {
        s.matches(
            #"仅|只[需看许做要读列改给写输出]|[不先暂]要?动|不要|不许|先不|(?<![识分个区类级性特差鉴])别(?!扭|人|的|名)|不删|不改|不发|禁止|不得|无须|勿|暂时|不要执行|先给.{0,8}方案|先.{0,6}诊断|只做|不操作|不执行|不实施|不需要|不发布|不实际|暂缓"#
        )
    }

    public static func questions(_ request: Request) -> [Question] {
        let s = (request.input + "\n" + request.facts + (request.kind == .repair ? "\n" + request.correction : ""))
            .trim
        let deep = request.depth == .deep || request.depth == .grill
        guard request.depth != .fast, !s.isEmpty, request.kind != .repair, !Integrity.literalTask(request),
            !ProjectKickoff.declinesQuestions(request.input)
        else {
            return []
        }
        var qs: [Question] = []
        func add(_ id: String, _ text: String, _ options: [String], _ why: String, dependent: String? = nil) {
            qs.append(Question(id, text, options, why, after: dependent))
        }
        let instruction = request.input.trim
        if Delivery.textOnly(instruction) || Delivery.asksForInstructions(request) { return [] }
        if request.facts.trim.isEmpty && TaskFocus.isContinuation(instruction) { return [] }
        if let stage = ProjectKickoff.originalStage(request) {
            return stage == .undecided ? [ProjectKickoff.question] : []
        }
        let files = instruction.hasAny(["文件", "资料", "外盘", "硬盘", "目录", "附件", "照片", "备份", "磁盘", "文件夹"])
        if files && !TaskFocus.writingFromMaterial(instruction) && instruction.hasAny(["清理", "去重", "整理", "归档", "同步", "收拾", "补齐", "处理一下"])
            && !s.hasAny([
                "列清单", "列出", "只读", "不动", "不要动", "不删除", "不移动", "先别", "只补缺", "不要改", "先给方案", "先出方案", "不改", "只看", "只要",
                "只能", "清单就好", "只归类", "分类建议",
            ]) && !demandsAction(s)
        {
            add(
                "fileScope", "这批资料，这次做到哪一步？", ["只列清单和差异，保留原件", "先给归类方案和示例", "给出补缺计划，写入前停下"], "先区分清点和实际改动，避免沿用上次的操作权限。"
            )
        }
        if s.hasAny(["最优", "最有效", "一定是", "证明", "最好的", "肯定是", "必然是", "一定能", "就是因为", "肯定能", "直接证明", "绝对"])
            && !s.hasAny(["是否", "反证", "能否", "不一定", "不足以", "其他解释", "不能证明", "不证明"])
            && request.activeScenario != .software
        {
            add(
                "evidence", "要验证这个判断，还是只梳理已有依据？", ["同时检查支持和反对证据，不预设结论", "仅梳理已有证据和局限", "设计能区分其他解释的对照"],
                "证据可能支持不止一种解释，不宜把待验证判断写成事实。")
        }
        let cat = request.activeScenario
        switch cat {
        case .software:
            if s.hasAny(["很慢", "卡顿", "打开慢", "太慢", "有点慢", "优化速度", "很卡", "不流畅", "反应慢", "加快", "提升性能", "性能优化", "有点卡"])
                && !s.hasAny(["首屏", "启动", "列表", "网络", "搜索", "数据库查询", "点击后", "加载时", "哪一步", "测量", "复现"])
            {
                add(
                    "speed", "慢主要发生在哪一步？", ["暂时不确定，分段测量定位", "应用启动到首屏", "列表加载与搜索", "点击后到界面响应"], "先确定测量起止点，才知道优化有没有效果。")
            }
            let action = instruction.replacingOccurrences(of: "优化器", with: "工具")
            if action.hasAny(["优化", "升级", "重做", "好用", "改进", "改一下", "改造"]) && !limitsScope(s)
                && !TaskBoundary.isDeliveryRequest(instruction)
                && !s.hasAny([
                    "写代码", "直接修", "改好", "改代码", "落地", "实现", "执行", "只", "完成", "修改", "改完", "修复", "修好", "修完", "试用", "跑通", "用一遍", "给方案", "出方案", "设计稿",
                    "诊断", "动手",
                ])
            {
                add("change", "需要先评估，还是直接动手？", ["先出诊断和建议，暂不改动", "给出可试用的小样", "在指定范围内实现并自测"], "明确停在哪一步，可以避免过早改动。")
            }
        case .innovation:
            if !s.hasAny([
                "立项", "新品方向", "判断", "搜集", "收集", "列表", "清单", "给建议", "差异化", "改进", "现有产品", "盘点", "是否值得", "决策", "排个序",
                "只",
            ]) {
                add(
                    "purpose", "看完结果，你希望做什么决定？", ["筛出值得进一步验证的机会", "只了解市场现状", "改进现有产品", "寻找有依据的新技术"],
                    "同一份竞品资料，盘点和立项需要不同的证据。")
            }
        case .science:
            if !TaskFocus.specificQuestion(instruction) && s.hasAny(["分析一下", "帮我看看", "研究一下", "对比一下", "分析下", "看看这个", "研究下"])
                && !s.hasAny(["验证", "问题", "原因", "结论", "差异", "证明", "最优", "变化", "对照", "趋势", "比较"])
            {
                add("study", "最想从这份材料中知道什么？", ["提炼可靠结论与局限", "比较差异并列出可能的解释", "为下一步验证提出建议"], "先分清观察、解释和验证。")
            }
        case .office:
            if !TaskFocus.isRoster(instruction) && !TaskFocus.boundedEdit(instruction) && !s.hasAny([
                "上级", "领导", "同事", "组内", "团队", "内部", "客户", "消费者", "总监", "经理", "老板", "主管", "家长", "部门", "全员", "员工",
                "供应商", "老板", "收件人", "对外", "同学", "给我本人", "我自己看", "评委", "董事", "读者", "负责人", "给搭档", "收件方", "给家人",
            ]) && TaskBoundary.topic(instruction).hasAny(["周报", "报告", "汇报", "演示", "通知", "发言", "ppt", "邮件", "月报", "总结"]) {
                add("audience", "这份内容主要给谁看？", ["内部同事，方便跟进", "负责人，方便做决定", "外部读者，去掉内部细节"], "受众会决定信息密度和能公开的范围。")
            }
        case .handoff:
            if s.hasAny(["定时", "自动化", "自动发", "自动整理", "自动回复"]) && !limitsScope(s)
                && !s.hasAny(["审批", "手动确认", "先预览", "模拟", "直接发送", "人工确认"])
            {
                add("review", "在哪个环节交还给你确认？", ["先生成草稿，本人确认后再执行", "只生成本地清单", "先模拟一轮，不接真实系统"], "区分草拟、试运行和真实对外操作。")
            }
        case .life, .automatic:
            if s.hasAny(["高级", "好看", "有质感", "科技感", "参考这个", "漂亮点"])
                && !s.hasAny(["只参考", "只借鉴", "配色", "布局", "光影", "字体", "动效", "交互"])
            {
                add("reference", "你想借鉴哪部分？", ["整体布局和信息层次", "配色与材质", "动效和交互方式"], "指定参考范围，避免照搬示例里的内容。")
            }
        }
        if s.count < 12 && qs.isEmpty
            && !s.hasAny(["什么意思", "是什么", "翻译", "改错", "几号", "几点", "多少", "谁是", "怎么读", "拼写", "解释", "定义", "英译", "计算"])
        {
            if s.hasAny(["改改", "弄一下", "看看", "整一下", "做个东西", "优化一下", "搞一下", "弄个", "帮我写", "处理下", "帮我做", "帮我弄"]) {
                add("deliverable", "最终希望拿到什么？", ["先给一份可选择的方案", "一份可直接使用的成稿", "指出问题并给修改建议"], "同一句描述可以对应不同的交付物。")
            }
        }
        if deep {
            if !s.hasAny(["验收", "标准", "衡量", "判定", "不能", "保留", "约束", "优先", "必须"]) {
                add(
                    "priority", "哪一项最值得优先保证？", ["保留已有正确内容，先解决主要问题", "结论可核对，重要判断附依据", "操作简单，能直接拿来用"],
                    "明确最重要的取舍，减少无关扩展。")
            }
            if !s.hasAny(["示例", "表格", "格式", "清单", "列表", "验收", "验证", "截图", "对照"]) {
                add(
                    "check", "你更愿意用什么检验完成度？", ["一个能独立核对的实际例子", "逐项对照原目标与未完成项", "一份简短的前后差异说明"], "让“好用”能通过实际结果观察。",
                    dependent: qs.first?.id)
            }
            if request.depth == .grill {
                add(
                    "challenge", "有什么情况值得先停下来重新判断？", ["关键假设缺少证据时先标出不确定性", "范围会扩大时先让我选择", "存在成本更低的路径时先比较"],
                    "提前约定遇到分歧时怎么处理。", dependent: qs.last?.id)
            }
        }
        return Array(qs.prefix(deep ? 8 : 3))
    }
    /// Bulk acceptance can never turn a model-suggested operation into authorization.
    /// For permission choices, ask the person to answer explicitly or leave it open.
    public static func recommendation(_ q: Question) -> String? {
        guard let initial = q.options.first else { return nil }
        guard q.id.hasPrefix("ai.") else { return initial }
        // Both sides need to be known. A permission can be hidden in the action
        // surrounding a perfectly ordinary answer like "the team lead".
        let readers: Set<String> = [
            "组内", "项目组", "项目成员", "团队", "内部同事", "同事", "组员", "同学", "负责人", "内部读者", "技术读者", "普通读者", "非专业读者", "自己", "自己看",
            "其他人", "甲组", "乙组", "丙组", "A组", "B组",
        ]
        let styles: Set<String> = [
            "简明", "简洁", "正式", "轻松", "自然", "专业", "中性", "客观", "口语化", "书面语", "简短", "精简", "详细", "一句话", "一段话", "分点", "短句",
            "短段落", "列表", "表格", "中文", "英文", "中英对照",
        ]
        let stem = q.text.trim.replacingOccurrences(of: #"[\s？?。]+$"#, with: "", options: .regularExpression)
        let document = #"(?:这(?:篇|段|份|封|条)|该|本)?(?:诊断报告|报告|总结|说明|周报|月报|通知|文章|文案|信件|邮件|短文|内容|信息|文字|稿件)?"#
        let audience =
            #"^(?:谁(?:来|将|会|在|负责|要)?(?:看|读|阅读)"# + document + "|" + document
            + #"(?:给谁看|写给谁|面向谁|由谁阅读|谁来读|(?:的)?(?:主要)?(?:读者|受众)(?:是|有)?谁))$"#
        if stem.matches(audience), q.options.allSatisfy({ readers.contains($0.trim) }) { return initial }
        if stem.matches(
            #"^(?:(?:用|采用|选择|使用|想要|需要|希望|希望用|偏好)?(?:什么|哪种|怎样的|哪一种)?(?:语气|文风|篇幅|详略|语言|段落|排版|呈现形式|标题风格|格式)|(?:语气|文风|篇幅|语言|格式)(?:怎么选|如何选择|有什么要求))$"#
        ),
            q.options.allSatisfy({ styles.contains($0.trim) })
        {
            return initial
        }
        return nil
    }
    public static func pending(_ r: Request, in all: [Question]) -> [Question] {
        all.filter { q in
            guard r.decisions[q.id]?.trim.isEmpty != false && !r.skipped.contains(q.id) else { return false }
            if let p = q.prerequisite { return r.decisions[p] != nil }
            return true
        }
    }
    public static func answer(_ q: Question, value: String?, r: inout Request, all: [Question]) {
        let trimmed = value?.trim ?? ""
        if !trimmed.isEmpty && r.decisions[q.id] == trimmed { return }
        if trimmed.isEmpty && r.skipped.contains(q.id) { return }
        var ids = Set([q.id])
        for _ in 0..<all.count {
            for followup in all where ids.contains(followup.prerequisite ?? "") { ids.insert(followup.id) }
        }
        for key in ids {
            r.decisions[key] = nil
            r.skipped.remove(key)
        }
        if let v = value, !v.trim.isEmpty { r.decisions[q.id] = v.trim } else { r.skipped.insert(q.id) }
    }
}
