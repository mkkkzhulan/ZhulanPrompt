import Foundation

/// A short reply needs its original conversation. Never borrow an unrelated local record.
public enum Conversation {
    private static let invocation = try! NSRegularExpression(
        pattern: #"^\s*(?:\$mingyi(?![a-z0-9_-])|[/／]明意|明意(?=[，,：:\s]))[，,：:\s]*"#,
        options: .caseInsensitive)

    /// Only used for recognition. The original string, attachments and locked spans stay intact.
    public static func withoutInvocation(_ text: String) -> String {
        invocation.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "").trim
    }

    public static func isFollowUp(_ text: String) -> Bool {
        guard text.count <= 100 else { return false }
        let s = withoutInvocation(text)
        guard !s.isEmpty, s.count <= 64 else { return false }
        // Recognize a standalone answer, but not a new task such as “按推荐剂量计算”.
        let acknowledgement = #"^(?:(?:好[的啊]?|可以|确认|行|嗯)[，,。！!\s]*){0,3}"#
        let opener = #"(?:那就|我|你|请|先|就|还是|后续|全部|都|直接){0,5}"#
        let ending = #"(?=$|[，,。！!\s]|吧|来|做|改|继续|执行|处理|推进|选择|进行|的来|的做|的改|的方案)"#
        let choice = #"(?:选|用|按|采纳|换成|改用)第[一二三四五六七八九十0-9]+[版种个条项套步](?:方案|选项|版本|思路|方向)?"#
        let approval = #"(?:按照?|照着?)(?:你|你的)?推荐(?:的)?|按你说的|按之前的|接着上次|继续上一步|照上次|按上一版"#
        if s.matches(acknowledgement + opener + "(?:" + approval + "|" + choice + ")" + ending) { return true }
        if s.matches(acknowledgement + opener + #"(?:继续|接着)(?:做|推进|执行|改|吧)?[吧。！!\s]*$"#) {
            return true
        }
        if s.matches(
            acknowledgement + opener + #"(?:帮我|麻烦)?(?:再|继续|重新|接着)(?:给我|帮我)?"#
                + #"(?:优化|改|调整|修|试|做|检查|验证|看)(?:一下|一次|一遍|下|改|看)?(?:看看)?[吧呢啊。！!\s]*$"#)
        { return true }
        let reference = #"(?:刚刚|刚才|上面|上次|之前|这个|这份|这段|上一条|你推荐|你的推荐)"#
        let target = #"(?:的|那份|那个|这份|方案|思路|提示词|内容|变更|修改|调整|要求|建议|结果|决定|选择|更新|回答|设计|版本|代码|都|来|直接){0,7}"#
        let action = #"(?:来|改|做|继续|选择|更新|执行|修改|优化|修好|推送|改好|运行|落实|推进|打包|打开|实现|验证|部署)"#
        return s.matches(acknowledgement + opener + #"(?:帮我|再|把|将|按|按照|照|用){0,3}"# + reference + target + action)
    }

    static let interviewPace =
        #"逐题(?:访谈|提问|询问|问我|发问|问)|逐个问题|一问一答|一个一个问|一题一题问|一个问题一个问题|问完一题.{0,9}再"#
        + #"|(?:每次|一次|每轮|一轮|先|只)(?:请|就|只|先|向我|提|问我|问|提问){0,4}[一1](?:个?问题|件事|题|问)"#

    /// Keep display, bulk acceptance and model question limits aligned.
    public static func oneAtATime(_ r: Request) -> Bool {
        guard r.kind == .compose, r.depth != .fast else { return false }
        if r.depth == .grill || ProjectKickoff.detect(r) == .interview { return true }
        let s = Integrity.outsideQuotes(r.input)
        guard !s.matches(#"(?:不用|不必|不需要|不要|无需|别)(?:再)?(?:逐题|一次|每次|每轮|一题一题)"#)
        else { return false }
        return s.matches(interviewPace)
    }

    public static func keepInThread(_ r: Request) -> Bool {
        r.kind == .compose && r.output == .general && r.language == .chinese
            && r.facts.trim.isEmpty && r.decisions.isEmpty && r.skipped.isEmpty
            && isFollowUp(r.input)
    }

    /// A copy operation only. Do not attach off-screen material, past choices or an execution verb.
    public static func forOriginalChat(_ body: String) -> String {
        guard !body.trim.isEmpty else { return "" }
        if invocation.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)) != nil
            || body.matches(#"(?m)^[ \t]*(?:\$mingyi(?![a-z0-9_-])|[/／]明意)(?:[，,：:\s]|$)"#)
            || body.matches(#"^\s*(?:!?\[[^\]\n]*\]\([^\n)]+\)\s*)+(?:\$mingyi(?![a-z0-9_-])|[/／]明意)(?:[，,：:\s]|$)"#)
        { return body }
        return "$mingyi " + body
    }
}
