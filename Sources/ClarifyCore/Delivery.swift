import Foundation

/// Distinguish a request to draft instructions from a request to perform those instructions.
/// User-facing delivery type is explicit and wins over this narrow natural-language detector.
public enum Delivery {
    /// Recognize the outer writing task before examining the commands it contains.
    static func textOnly(_ input: String) -> Bool {
        let lead = String(input.prefix(160))
        guard !lead.matches(#"(?:然后|再|随后|写完后|生成后|接着|直接)(?:照着?|按|按照)?(?:这份|这个|这条|该|上面的)?(?:提示词|指令)?(?:去|来)?执行|(?:不用|不要|无需|不必|别)(?:再|给我|写|给|做){0,3}(?:提示词|指令)"#)
        else { return false }
        return lead.matches(
            #"(?:拟|写|留|代拟|起草|给|改写|生成|优化|润色|只要|只改|整理成).{0,16}(?:提示词(?!优化器|编辑器|管理器|生成器|工具|助手|库)|返工指令|交接稿|文案|一段话|一段文字|代办说明)"#
            + #"|(?:这段|这条|这个)提示词(?:不用|不要|别|无需)(?:你)?执行"#)
    }

    public static func asksForInstructions(_ r: Request) -> Bool {
        guard r.kind == .compose, r.output == .general else { return false }
        // “做一个提示词优化器” asks for software, not for a prompt.
        if textOnly(r.input) && r.input.matches(#"提示词(?!优化器|编辑器|管理器|生成器|工具|助手|库)|(?:写|拟|留).{0,8}一段话.{0,12}(?:给|让|请|交给)"#) {
            return true
        }
        let s = r.input.trim.replacingOccurrences(
            of: #"提示词(?:优化器|编辑器|管理器|生成器|工具|助手|库)|prompt\s+(?:optimizer|manager|editor|generator|library)\b"#,
            with: "工具", options: [.regularExpression, .caseInsensitive])
        if s.matches(#"(?:同时|并且|另外|随后|写完后|生成后|完成后)(?:请|你|也|再|还要|直接){0,4}(?:执行|实施|动手|帮我|落实|修改|开发|完成)"#) {
            return false
        }
        if s.matches(#"(不要|不用|无需|别|不需要)(再|给我|帮我|给|你|一份|写|输出|生成|提供|拟|出|制作|代拟|任何|一段|提示词或|做){0,6}(提示词|指令|交接|任务书|任务单)"#) {
            return false
        }
        if s.matches(
            #"(?:写|拟|生成|出|起草|改写|整理成|改成|给|做|准备|留|生成|要|润色|优化|编).{0,22}(?:提示词|交接(?:说明|单|文档|材料|包)?|接手说明|交班|指令|任务书|任务卡|任务单|派工单|操作说明|返工要求|操作指南|接力说明|工作便条|验收单|prompt\b)"#
        ) {
            return true
        }
        if s.matches(
            #"(?:发给|转发给|转给|给|交给|交由).{0,14}(?:下一位|下一个|下个|同事|同伴|接手人|助手|模型|智能体|代理|开发者|团队|工程师|agent|codex|ai).{0,12}(?:的|能用的|看得懂的)(?:任务|话|要求|说明|文字|消息|一段话|指示|安排)"#
        ) {
            return true
        }
        return s.matches(
            #"\b(?:draft|write|compose|prepare|generate|improve|rewrite)\b.{0,40}\b(?:prompt|instructions?|handoff|hand-over|brief for|task for)\b"#
        )
    }

    public static func directions(_ r: Request) -> String {
        guard asksForInstructions(r) else { return "" }
        return """
            当前原话明确要求目标 AI 代拟一段给另一方的文字。保留“代拟”这一层。body 的首句必须请目标 AI 撰写那份可以直接转交的指令、说明或交接稿，准确说明份数、接收人和要保留的原文。不能把这一步省掉，不能直接写给最终接收人。后续的检查、操作、回传、返修要求属于文稿内容，不能请当前答题者执行、汇报自身能力或交付内层结果。多个收件人拿不到彼此对话时，每份单独带齐必要原始材料和操作边界。
            """
    }
    /// Frame the intended product outside any embedded text. The target can now
    /// distinguish the user's deliverable from instructions intended for a future recipient.
    public static func preserve(_ body: String, for r: Request) -> String {
        guard asksForInstructions(r), body != r.input.trim else { return body }
        let first = String(body.prefix(100))
        let isFramed = first.matches(
            #"(?:(?:写|拟|起草|整理成|改成|生成|编写|提供|输出|给出|撰写|准备|产出|代写).{0,30}(?:给|发|转交|交接|指令|提示词|任务|说明|便条|转发|交班|文案|消息)|\b(?:draft|write|prepare|compose|create|rewrite)\b.{0,40}\b(?:prompt|instructions?|handoff|brief|task|message)\b)"#
        )
        if isFramed { return body }
        let zh = "本轮只请你代拟能直接转交的文字。保留下列要求作为给接收方的任务，不要替接收方执行或汇报结果。"
        let en =
            "Only draft the requested text for the recipient. The work below belongs in that text. Do not perform it or report results on the recipient’s behalf."
        let prefix = r.language == .english ? en : r.language == .both ? (zh + "\n" + en) : zh
        return prefix + "\n\n" + body
    }
    public static func checks(_ r: Request) -> String {
        let s = r.input + "\n" + r.facts
        var priorities = [String]()
        if s.hasAny(["测试", "测量", "复现", "实验", "对照", "试验", "怎么试", "重试", "再试", "试一次", "故障", "日志", "偶发"]) {
            priorities.append("让实施者隔离各次试验的初始状态，避免上一次操作污染下一次。明确变与不变的条件、观察位置和能区分假设的信号。")
        }
        if s.matches(#"[0-9０-９][0-9０-９.,]*\s*(%|％|人|个|次|元|分|件|票|单|组|天|句|张|份|条)|统计|计数|错|重复|占比|涨幅|比例|分母|折扣|口径|平均|同比"#) {
            priorities.append("计算或比较时，让成品交代口径和最容易算错的一步，尤其去重、交叠、样本选择与分母。若用户只要简短文案，先核算再按要求输出，不额外附算式。")
        }
        if s.hasAny([
            "手边", "现有", "只能用", "只有", "只用", "地方小", "空间", "宽", "深度", "高度", "长宽", "通道", "尺寸", "厘米", "米宽", "物料", "手工",
            "布置",
        ]) {
            priorities.append("实际摆放或制作要让人空手按文字走一遍，核对每一步所需的材料、工具、尺寸、位置和可移动范围，不能默认现场另有工具或空间。")
        }
        if TaskBoundary.topic(s).hasAny([
            "通知", "话术", "转述", "口播", "发给", "广播", "对外", "邀请", "短评", "一句", "标识", "指路", "提醒", "看板", "立牌", "告示", "交给",
            "语音",
        ]) {
            priorities.append("把最可能让收件人做错的点放在他首次看见或听见时就能理解的位置。单独转发后不依赖上下文，保留时间、顺序、条件、未定事项和不可更改的原句。")
        }
        if s.hasAny(["复核", "检查", "验收", "验一遍", "核对", "验证", "通过", "版本", "验过", "能不能用"]) {
            priorities.append("未检查、缺证和确实失败要分开。给出可复核的最小观察，区分当前已知与以后要做，原话未授权实施时绝不能代做。")
        }
        return priorities.prefix(3).joined(separator: "\n")
    }
}
