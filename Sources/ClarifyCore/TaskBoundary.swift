import Foundation

/// Distinguish “等我通知” from an office notice and a requested deliverable from optional help.
enum TaskBoundary {
    /// A pending instruction may omit the recipient, object, or even “再传”.
    static let approval = #"(?:等|待|收到|经|听)(?:到|候)?(?:我|本人|用户)?的?(?:明确|再次|另行)?(?:通知|消息|确认|同意|允许|指示|批准)(?:你|您)?"#
    static let waivesWait = #"(?:不用|不必|无需|无须|不等|不要等|不需要|跳过).{0,8}(?:通知|消息|确认|同意|允许|指示|批准)"#
    static let transfer = #"(?:上传|传送|发送|传给|传到|推送|分发|发给|外发|传输|发出去|发出|传过去|发过去|发布|同步|再传|再发|发往|传至|发至|发到)"#

    /// Ignore a waiting condition only when identifying the topic of a writing request.
    static func topic(_ text: String) -> String {
        guard text.contains("通知") else { return text }
        return text.replacingOccurrences(
            of: #"(?:等待?|等到|待|收到|听候?)(?:我|本人|用户)?的?(?:明确|再次|另行|下一步)?通知"#,
            with: "等待指示", options: .regularExpression)
    }

    static func isPackagingHold(_ text: String) -> Bool {
        let s = Conversation.withoutInvocation(Integrity.outsideQuotes(String(text.prefix(600))))
        guard s.hasAny(["打包", "安装包", "压缩包", "导出包", "封装"]), !Delivery.textOnly(s), !s.matches(waivesWait),
              !s.matches(#"(?:写|拟|起草|草拟|生成|发布).{0,8}(?:公告|邮件|通知)|(?:一则|一份|一个|一条)通知(?:[。，,！]|$)|(?:打包|封装)(?:的)?(?:方案|计划|方法|建议|流程|步骤|教程)|不(?:用|要|必)?(?:现在|先|实际)?打包"#)
        else { return false }
        return s.matches(approval + #"(?:[后之了\s，,、]*(?:再|才|才能|可以|方可|允许|进行|开始|实际|把|将|向|去){0,4}[^。！；!?;\n]{0,16}"# + transfer + #"|[。！!\s]*$)"#)
            || s.matches(#"(?:不要|不许|不准|别|不|勿|禁止)(?:直接|自行|自动|先|急着)?"# + transfer)
            || s.matches(#"(?:只在本机|只在本地|只做本地|仅限本机|只需本机).{0,12}打包"#)
    }

    static func isDeliveryRequest(_ text: String) -> Bool {
        let s = Conversation.withoutInvocation(Integrity.outsideQuotes(String(text.prefix(600))))
        guard !Delivery.textOnly(s), s.hasAny(["软件", "工作台", "应用程序", "桌面端", "客户端", "插件", "小程序", "工具", "系统", "平台", "代码", "功能", "网页", "网站"]),
            s.hasAny(["优化", "改进", "做好", "升级", "改好", "实现", "做成", "完成", "开发", "修好", "修复"]),
            !s.hasAny(["先访谈", "先复述", "后续再交", "后面再交", "暂不", "逐题", "先问", "每次只问", "先确认", "先审查", "暂缓", "先看设计", "只读", "不测试", "不要试用", "不用测试"]),
            !s.matches(#"(?:先|只|仅|暂时|先给我|给我|问|写|拟|看看|给出|提供).{0,12}(?:方案|设计稿|建议|思路|提示词|指令|交接稿|报告|计划|评估)|(?:等我|由我|让我).{0,8}(?:同意|确认|决定|通知)|(?:不要|不用|不许|不准|不必|别|禁止|无需|不)(?:再|先|实际|直接|去|进行|动手|做|本次){0,3}(?:改|动|执行|实施|开发|实现|做|交付|试用|测试|验证|实测)|(?:是否|能否|怎么|如何|为什么|能不能|该不该)"#)
        else { return false }
        return s.matches(#"(?:交付|给我|给到|拿到|做成|要看|做出|做个|给出).{0,8}(?:成品|成果|可用版|可用的版本|试用版|可运行的版本|能用的版本)|(?:成品|成果|可用版|可运行版本).{0,8}(?:给我|交付|发我|给到|看到)"#)
    }

    static func cue(_ text: String) -> (String, String)? {
        if isPackagingHold(text) {
            let s = Integrity.outsideQuotes(text)
            if !s.matches(approval) || !s.matches(transfer) {
                let stop = s.matches(approval) ? "等我给出下一步指示。" : "只保留本机文件，不上传或外发。"
                return ("核对包内文件和版本，告诉我保存位置和检查结果。到这里停下，" + stop,
                        "保留本轮的打包范围，不新增传送步骤。")
            }
            return ("核对包内文件和版本，告诉我保存位置和检查结果。到这里停下，等我明确同意后再传。",
                    "保留本机打包和之后传送之间的停止点。")
        }
        if isDeliveryRequest(text) {
            return ("沿用已有要求，完成本轮改动。用一条常用操作从头试到拿到结果，说明已验证和未验证的部分。",
                    "保留成品要求，让接手方实际试用并说明结果。")
        }
        return nil
    }
}
