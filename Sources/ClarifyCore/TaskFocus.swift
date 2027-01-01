import Foundation

/// Match the requested deliverable in the instruction, not in the attached material.
enum TaskFocus {
    static func writingFromMaterial(_ text: String) -> Bool {
        text.matches(
            #"(?:整理成|写成|汇总成|提炼成|改成|编成|写一|写个|做成|撰写|起草|生成).{0,12}(?:邮件|周报|月报|汇报|报告|摘要|纪要|短文|简报|通知|文案|总结|演示|PPT)"#)
            && !text.hasAny(["去重", "补齐文件", "移动文件", "归档", "同步文件", "删除文件"])
    }

    static func isRoster(_ text: String) -> Bool {
        text.matches(#"(?:列出|列一下|统计|核对|整理|筛出|查一下|找出|给我|汇总).{0,60}(?:名单|人员清单|谁没|谁还没|哪些人|缺交人员)"#)
            && !text.matches(#"(?:把|将).{0,40}(?:名单|清单).{0,12}(?:写成|做成|整理成|改成|汇总成).{0,12}(?:汇报|报告|邮件|周报|通知)"#)
    }

    static func boundedEdit(_ text: String) -> Bool {
        text.matches(#"(?:改成|改为|改写|压缩|缩短|润色|转成|删减).{0,40}(?:邮件|通知|消息|回复|简报|周报|文案|短文|报告)"#)
            && text.matches(#"(?:[0-9０-９一二三四五六七八九十百]+\s*(?:个?字|句|行|段)|原意不变|原样保留|保持原意|语气不变)"#)
    }

    static func specificQuestion(_ text: String) -> Bool {
        text.matches(#"(?:能不能|能否|是否|可不可以|有没有|是不是|会不会|哪[个种条一组]|为什么|如何判断|怎么判断|意味着什么|说明什么|能说明|比.{1,15}更)"#)
    }

    static func isContinuation(_ text: String) -> Bool {
        Conversation.isFollowUp(text)
    }

    static func asksForTrial(_ text: String) -> Bool {
        text.hasAny(["试用", "自己用", "用一遍", "实际跑", "跑通", "走一遍", "亲自试", "实机", "试一下", "试一次", "试一遍", "实际操作", "自己先试"])
            && !text.matches(
                #"(?:不|别|勿|禁止|无需|不用|不要|不必|不想|暂缓)[^，。；,;\n]{0,8}(?:试|用|跑|操作|执行)|(?:只|仅|先).{0,7}(?:方案|计划|建议|思路|设计稿)"#)
    }

    static func softwareCue(_ text: String) -> (String, String)? {
        if asksForTrial(text) {
            // An explicit ban on publication does not cancel a requested local fix.
            let localScope = text.replacingOccurrences(
                of: #"(?:先|暂时|暂)?(?:别|不要|不|禁止|不得|无需|不用)(?:自行|直接|对外)?(?:发布|部署|外发|上线|上传|上架)"#,
                with: "", options: .regularExpression)
            if text.matches(#"(?:修好|修完|修复|修正|改好|改完|解决掉|修一修|修一下|改掉|排错)"#)
                && !Rules.limitsScope(localScope) && !localScope.matches(#"不.{0,3}(?:改|修)|等.{0,6}确认"#)
            {
                return ("选一个日常任务，从输入一直试到拿到可用结果。记录卡在哪一步、预期和实际表现。修好后用同一份输入重试，说明哪些问题已解决，哪些还没验证。", "把“好用”落到同一次操作的修复前后对比。")
            }
            return ("用一条有代表性的输入走到最终结果，指出具体在哪一步卡住、预期和实际有什么差别。没有跑到的步骤单独说明。", "区分实际试过的步骤和未验证的部分。")
        }
        if text.hasAny(["首屏", "界面", "布局", "找东西", "信息太多", "找不到功能", "入口太多", "操作太多"]),
            text.hasAny(["方案", "简洁", "简单", "好找", "精简", "更方便", "不好找", "难找", "太麻烦", "改版"]),
            !text.hasAny(["启动慢", "很慢", "卡顿", "闪退", "加载慢", "只列问题"])
        {
            return ("用同一个常用操作说明入口在哪里、要经过几步。分清首屏直接显示的内容和展开后才能看到的内容，指出取舍。", "让界面方案能按操作步骤和信息可见性比较。")
        }
        return nil
    }
}
