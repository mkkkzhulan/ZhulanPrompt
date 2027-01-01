#if DEBUG
    import AppKit
    import SwiftUI
    import ClarifyCore

    /// Debug-only smoke and regression checks. Only renders windows created by this instance,
    /// using a separate store and synthetic requests. Never reads from other applications.
    @MainActor
    final class WindowChecks {
        let base: URL
        let host: AppDelegate
        let store: Library
        var errors = [String]()
        var passed = 0
        init(base: URL, host: AppDelegate) {
            self.base = base
            self.host = host
            self.store = Library(root: base.appendingPathComponent(UUID().uuidString, isDirectory: true))
        }
        func check(_ condition: Bool, _ message: String) {
            if condition {
                passed += 1
            } else {
                errors.append(message)
                print("FAIL", message)
            }
        }
        private func settle(_ ms: UInt64 = 220) async {
            try? await Task.sleep(nanoseconds: ms * 1_000_000)
        }
        func shot(_ w: NSWindow, _ name: String) async {
            await settle()
            guard let v = w.contentView else {
                check(false, name + " missing view")
                return
            }
            v.layoutSubtreeIfNeeded()
            w.displayIfNeeded()
            let frame = v.bounds
            guard let bitmap = v.bitmapImageRepForCachingDisplay(in: frame) else {
                check(false, name + " bitmap")
                return
            }
            v.cacheDisplay(in: frame, to: bitmap)
            let scaled = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(frame.width), pixelsHigh: Int(frame.height), bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: scaled)
            bitmap.draw(in: frame)
            NSGraphicsContext.restoreGraphicsState()
            do {
                guard let data = scaled.representation(using: .png, properties: [:]) else {
                    throw LibraryIssue.unreadable
                }
                try data.write(to: base.appendingPathComponent(name + ".png"), options: .atomic)
                check(data.count > 4400, name + " blank")
            } catch { check(false, "writing screenshot " + name) }
        }
        func run() async {
            NSApp.setActivationPolicy(.accessory)
            do { try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true) } catch {
                print("Invalid output")
                exit(3)
            }
            if CommandLine.arguments.contains("--live-journey") {
                await liveJourney()
                print("Live window checks: \(passed) passed, \(errors.count) failed")
                exit(errors.isEmpty ? 0 : 2)
            }
            let desk = Desk(store: store)
            let main = host.window(for: desk)
            main.orderBack(nil)
            await shot(main, "home")
            check(main.isVisible, "window opened")
            check((main.firstResponder as? NSTextView)?.isEditable == true, "text editor focused")
            if let editor = main.firstResponder as? NSTextView {
                editor.insertText("测试第一行\n测试第二行", replacementRange: NSRange(location: 0, length: 0))
                await settle()
                check(desk.request.input == "测试第一行\n测试第二行", "multiline input bound to source")
                editor.selectAll(nil)
                editor.insertText("替换后的需求", replacementRange: editor.selectedRange())
                check(desk.request.input == "替换后的需求", "editing existing content")
                editor.setMarkedText(
                    "li", selectedRange: NSRange(location: 2, length: 0), replacementRange: editor.selectedRange())
                check(editor.hasMarkedText(), "native composition is marked")
                if let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                    windowNumber: main.windowNumber, context: nil, characters: "\r",
                    charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)
                {
                    _ = main.performKeyEquivalent(with: event)
                    check(
                        desk.phase == .write && desk.result == nil && editor.hasMarkedText(),
                        "command return waits for composition")
                } else {
                    check(false, "native composition event")
                }
                editor.unmarkText()
            }
            desk.reset()
            desk.prefs.appearance = .light
            await shot(main, "home-light")
            check(main.appearance?.name == .aqua, "forced light theme")
            desk.request.input = "只回复收到"
            if let e = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: main.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                isARepeat: false, keyCode: 36)
            {
                check(
                    main.performKeyEquivalent(with: e) && desk.phase == .review,
                    "command return submits in owned window")
            } else {
                check(false, "command return event")
            }
            let plain = NSPasteboard.withUniqueName()
            defer { plain.releaseGlobally() }
            check(
                desk.copy(desk.result?.body ?? "", board: plain) && plain.string(forType: .string) == "只回复收到",
                "copy exact body to private test board")
            check(plain.types?.contains(.rtf) == false, "copy plain text only")
            desk.loading = true
            if let e = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: main.windowNumber,
                context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false,
                keyCode: 53)
            {
                main.sendEvent(e)
                check(!desk.loading, "escape cancels even inside native editor")
            }
            desk.useSample(.software)
            desk.notice = ""
            desk.local()
            check(desk.phase == .ask && !desk.questions.isEmpty, "ambiguous software opens questionnaire")
            await shot(main, "interview")
            desk.recommended()
            check(desk.outstanding.isEmpty && desk.phase == .review, "recommendations finish without extra click")
            desk.finishLocal()
            check(desk.usable && desk.phase == .review, "usable result")
            await shot(main, "review")
            desk.reformat(.agent)
            check(desk.previousBodies.count == 1, "keeps previous draft")
            desk.previous()
            check(!desk.result!.body.contains("本轮任务"), "previous version restored")
            let refinedBody = desk.result?.body
            let decisions = desk.request.decisions
            check(desk.canUseOriginal, "can choose original from review")
            desk.useOriginal()
            check(
                !desk.canUseOriginal && desk.request.decisions == decisions
                    && desk.result?.body.hasPrefix(desk.request.input) == true
                    && decisions.values.allSatisfy({ desk.result?.body.contains($0) == true }),
                "original retains confirmed constraints")
            await shot(main, "original")
            desk.previous()
            check(
                desk.result?.body == refinedBody && desk.usable,
                "return to the exact editable draft after choosing original")
            desk.phase = .write
            let savedID = desk.current
            desk.request.input = "新的问题"
            desk.changedInput()
            desk.save()
            check(
                savedID != desk.current && desk.history.contains { $0.id == savedID && $0.result != nil },
                "historical result preserved while editing a new request")
            check(!desk.usable && !desk.canUseOriginal, "no submission of stale generation")
            desk.useSample(.fix)
            desk.notice = ""
            await shot(main, "repair")
            desk.local()
            check(desk.result?.body.contains("同名不一定") == true, "repair keeps correction")
            main.setContentSize(NSSize(width: 855, height: 570))
            desk.prefs.appearance = .dark
            desk.reset()
            await shot(main, "small-dark")
            check(main.appearance?.name == .darkAqua, "forced dark theme")
            desk.useSample(.brief)
            desk.notice = ""
            desk.local()
            check(
                desk.phase == .ask && desk.questions.first?.id == "audience", "office deliverable outranks background"
            )
            await shot(main, "small-ask")
            desk.recommended()
            desk.finishLocal()
            await shot(main, "small-review")
            let copyBefore = desk.result?.body
            desk.result?.body = "合成收件箱地址：demo@example"
            check(desk.privacyNotice != nil && desk.privateNow, "partial sensitive edit is visible")
            await shot(main, "small-private")
            desk.result?.body = copyBefore ?? ""
            check(desk.privacyNotice == nil && !desk.privateNow, "restoring plain draft clears notice")
            main.setContentSize(NSSize(width: 1080, height: 733))
            desk.reset()
            desk.prefs.appearance = .light
            let m1 = Desk(store: store)
            check(m1.history.count > 0 && m1.history.contains { $0.result != nil }, "fresh desk recovers results")
            let privateToken = "PRIVATE-" + UUID().uuidString
            desk.togglePrivate()
            desk.request.input = privateToken
            desk.local()
            desk.save()
            desk.endSession()
            check(desk.request.input.isEmpty && desk.result == nil, "closing private clears visible content")
            check(
                !(Desk(store: store).history.contains { $0.request.input.contains(privateToken) }),
                "no private data on reopen")
            let quick = Desk(store: store, quick: true)
            let panel = host.window(for: quick)
            panel.orderBack(nil)
            await shot(panel, "quick")
            quick.useSample(.transfer)
            quick.notice = ""
            quick.local()
            quick.useService = { _ in }
            await shot(panel, "quick-result")
            check(quick.privateNow && quick.history.isEmpty, "quick is separate")
            let text = "选区📝"
            let range = CFRange(location: 12, length: text.utf16.count)
            check(
                SelectionTicket.unchanged(old: text, now: text, oldRange: range, newRange: range),
                "matched UTF16 selection")
            check(
                !SelectionTicket.unchanged(old: text, now: text + "2", oldRange: range, newRange: range),
                "changed content rejected")
            check(
                !SelectionTicket.unchanged(
                    old: text, now: text, oldRange: range, newRange: CFRange(location: 13, length: range.length)),
                "moved range rejected")
            panel.close()
            func captureSheet<V: View>(_ name: String, _ content: V) async {
                let view = NSHostingView(rootView: content)
                let w = NSWindow(
                    contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: [.titled],
                    backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false
                w.contentView = view
                w.orderBack(nil)
                await shot(w, name)
                w.close()
            }
            desk.useSample(.software)
            await captureSheet("preview", CloudSheet(desk: desk))
            await captureSheet("preferences", PreferencesView(desk: desk, settings: desk.prefs))
            await captureSheet("help", HelpView(desk: desk))
            desk.finishLocal()
            await captureSheet("export", ExportView(desk: desk))
            desk.reset(Request("写一份给同事的通知，80 字以内，周五 15:00 开会。"))
            desk.local()
            let before = desk.result?.body ?? ""
            desk.result?.body = "给同事写一份 100 字以内的通知，说明周五 16:00 开会。"
            check(desk.missingMeasures == ["80 字", "15:00"], "edited quantity and time are visible")
            await shot(main, "measure-warning")
            await captureSheet("changes", RevisionSheet(desk: desk))
            desk.result?.body = before
            check(desk.missingMeasures.isEmpty, "restoring values clears warning")
            desk.reset(Request("测试🙂 按 0.50% 记录，先给界面方案，不改代码。"))
            await settle()
            if let editor = desk.sourceEditor {
                let selected = "按 0.50% 记录"
                editor.setSelectedRange((editor.string as NSString).range(of: selected))
                desk.lockSelection()
                check(desk.request.lockedPhrase == selected, "select Chinese text after emoji and lock")
                await shot(main, "locked")
                desk.local()
                check(desk.usable && desk.result?.body.contains(selected) == true, "local preserves lock")
                let body = desk.result?.body
                desk.result?.body = "擅自改成 0.5%"
                check(!desk.usable, "a manual change cannot copy or replace a broken lock")
                await shot(main, "locked-edit")
                desk.result?.body = body ?? ""
                desk.save()
                let reopened = Desk(store: store)
                if let row = reopened.history.first(where: { $0.id == desk.current }) {
                    reopened.open(row)
                    check(reopened.request.lockedPhrase == selected && reopened.usable, "lock survives history")
                } else { check(false, "locked history saved") }
                desk.phase = .write
                desk.request.input = "改用另一段原话"
                check(desk.request.lockedPhrase == nil, "deleted phrase no longer retained")
            } else { check(false, "source editor connected") }
            desk.reset(Request("请给我两个界面方案，先别改代码。"))
            if let key = previewKey(main) {
                check(main.performKeyEquivalent(with: key) && desk.modal == .cloud && !desk.loading, "preview hotkey never sends")
                desk.modal = nil
            } else { check(false, "preview event") }
            desk.reset(Request("这份说明只在本机处理，不要上传。"))
            if let key = previewKey(main) {
                _ = main.performKeyEquivalent(with: key)
                check(desk.modal == nil && !desk.loading && !desk.error.isEmpty, "private text cannot use preview hotkey")
            }
            desk.reset(Request("整理后交接"))
            let ask = Question("ai.读者", "谁会阅读？", ["项目组", "其他人"], "受众影响格式")
            desk.publish(Advice("已有精修稿", explanation: "测试", interpretation: "交接", model: "Fixture", questions: [ask]))
            desk.beginAnswers()
            desk.answer(ask, "项目组")
            desk.finishLocal()
            check(
                desk.result?.body.contains("已有精修稿") == true && desk.result?.body.contains("项目组") == true,
                "local follow-up keeps refined result")
            desk.reset(Request("用两个版本验收"))
            desk.publish(Advice("已核对的稿子", explanation: "演示", interpretation: "两版", model: "Fixture"))
            desk.useOriginal()
            desk.previous()
            check(desk.result?.model == "Fixture", "version restores its source label")
            desk.reset(Request("为下一步做好准备"))
            let scope = Question("ai.权限", "是否同意部署？", ["立即部署", "先预览"], "需要确认")
            desk.publish(
                Advice("草案", explanation: "核对", interpretation: "目标", model: "Fixture", questions: [scope, ask]))
            desk.beginAnswers()
            desk.recommended()
            check(
                desk.request.decisions[scope.id] == nil && desk.phase == .ask
                    && desk.request.decisions[ask.id] == "项目组", "bulk never authorizes operation")
            check(
                host.responds(to: NSSelectorFromString("clarifySelection:userData:error:")),
                "exported Services selector")
            serviceChecks()
            revisionChecks()
            confirmationChecks()
            await conversationChecks()
            main.close()
            print("Native UI checks: \(passed) passed, \(errors.count) failed")
            exit(errors.isEmpty ? 0 : 2)
        }
        /// Exercise both launch paths with a synthetic request. The private pasteboard never
        /// replaces a person's clipboard, and send is never called from the offline suite.
        private func conversationChecks() async {
            let d = Desk(store: store)
            let window = host.window(for: d)
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally(); window.close() }
            window.orderBack(nil)
            d.prefs.appearance = .light
            d.useSample(.kickoff)
            d.notice = ""
            await shot(window, "project-input")
            let q = ProjectKickoff.question
            d.local()
            check(d.phase == .ask && d.visibleQuestions == [q] && !d.preparingRefinement, "project has one stage question")
            await shot(window, "project-stage")
            d.answer(q, q.options[1])
            d.finishLocal()
            let prompt = d.result?.body ?? ""
            check(d.usable && prompt.contains("每次只问我一个问题") && !prompt.contains("对照条件"), "interview instruction")
            check(!d.suggestStages, "no stage split for interview")
            await shot(window, "project-interview")
            check(d.copyForChat(board: board) && board.string(forType: .string) == "$mingyi " + prompt,
                  "return only visible draft and invocation to chat")
            let recordID = d.current
            d.beginAnswers()
            d.answer(q, q.options[2])
            check(!d.usable && !d.copyForChat(board: board) && board.string(forType: .string) == "$mingyi " + prompt,
                  "do not copy stale text while changing stage")
            d.finishLocal()
            check(d.usable && d.previousBodies.last == prompt && d.result?.body.contains(q.options[2]) == true,
                  "change stage, retain previous draft")
            d.previous()
            check(d.request.decisions[q.id] == q.options[1] && d.result?.body == prompt, "restore exact interview decision")
            let next = Desk(store: store)
            if let saved = next.history.first(where: { $0.id == recordID }) {
                next.open(saved)
                check(next.request.decisions[q.id] == q.options[1] && next.result?.body == prompt, "reopen stage in history")
            } else { check(false, "no stored project") }
            d.reset(Sample.kickoff.request)
            d.local()
            d.answer(q, q.options[2])
            let follow = Question("ai.module", "先实现哪个功能？", ["导入清单", "导出清单"], "决定开发范围")
            d.publish(Advice("开发示例", explanation: "模拟", interpretation: "示例", model: "Fixture", questions: [follow]))
            d.beginAnswers()
            d.answer(follow, follow.options[0])
            d.finishLocal()
            d.beginAnswers()
            d.answer(q, q.options[2])
            check(d.request.decisions[follow.id] == follow.options[0], "reselecting the stage retains its answers")
            d.answer(q, q.options[1])
            let revised = Submission(d.request, questions: d.questions)
            check(d.questions == [q] && d.request.decisions[follow.id] == nil && !revised.preview.contains(follow.options[0])
                    && !(revised.message ?? "").contains(follow.text), "changing the stage leaves its old questions out of preview")
            d.save()
            let restart = Desk(store: store)
            if let row = restart.history.first(where: { $0.id == d.current }) {
                restart.open(row)
                check(restart.questions == [q] && restart.request.decisions[follow.id] == nil, "reopening pending edit isolates stages")
                restart.discardRevision()
                check(restart.questions.contains(follow) && restart.request.decisions[follow.id] == follow.options[0],
                      "undo restores stage-specific answers")
            } else { check(false, "missing pending stage") }
            d.finishLocal()
            check(d.result?.body.contains(follow.options[0]) == false, "no carryover into interview draft")
            d.previous()
            check(d.request.decisions[follow.id] == follow.options[0] && d.questions.contains(follow), "previous version retains original stage")
            d.beginAnswers()
            d.answer(q, nil)
            check(d.request.decisions[follow.id] == nil && d.request.skipped.contains(q.id), "skipping drops dependent answers")
            d.discardRevision()
            d.reset(Sample.kickoff.request)
            if let key = previewKey(window) {
                check(window.performKeyEquivalent(with: key) && d.phase == .ask && d.preparingRefinement
                        && d.modal == nil && !d.loading, "cloud shortcut asks stage before transmission")
            } else { check(false, "project shortcut") }
            d.answer(q, q.options[1])
            await shot(window, "project-refine")
            d.preview()
            await settle(420)
            let plan = Submission(d.request, questions: d.questions)
            check(d.modal == .cloud && !d.loading && plan.preview.contains(q.options[1])
                    && (plan.message?.contains(q.options[1]) ?? false), "chosen stage travels in inspected payload only")
            if let sheet = window.attachedSheet { await shot(sheet, "project-preview") }
            else { check(false, "project preview shown") }
            d.modal = nil
            await settle(250)
            d.answer(q, nil)
            d.preview()
            check(d.modal == .cloud && !d.loading && !plan.matches(d.request, questions: d.questions),
                  "explicit skip is respected and invalidates old payload")
            d.modal = nil
            await settle(250)
            d.reset(Request("工作台打开有点慢，帮我优化一下。"))
            d.request.depth = .grill
            d.local()
            check(d.outstanding.count > 1 && d.visibleQuestions.count == 1, "one prompt on the screen")
            let active = d.visibleQuestions.first
            d.recommended()
            check(d.phase == .ask && d.answerSet.count == 1 && d.answerSet.first == active
                    && d.visibleQuestions.count == 1 && d.visibleQuestions.first != active, "accept only the visible question")
            await shot(window, "single-round")
            d.isEditingAnswers = true
            check(d.visibleQuestions == d.answerSet, "revising answers does not show unseen questions")
            d.isEditingAnswers = false
            d.reset(Request("/明意 你再优化一下"))
            d.preview()
            check(d.phase == .review && !d.loading && d.modal == nil && d.result?.body == d.request.input
                    && d.questions.isEmpty, "short follow-up stays local without context")
            check(d.copyForChat(board: board) && board.string(forType: .string) == d.request.input, "single invocation only")
            d.result?.body = "/明意 再优化一下，保留标题。"
            d.preview()
            check(d.result?.body == "/明意 再优化一下，保留标题。", "preserve manual follow-up edits")
            d.notice = ""
            await shot(window, "follow-up")
            d.phase = .write
            d.request.facts = "前文是一个清单。"
            d.preview()
            check(d.modal == .cloud && !d.loading, "context restores optional model preview")
            d.modal = nil
            await settle(250)
            d.reset(Sample.kickoff.request)
            d.local()
            d.answer(q, q.options[0])
            d.finishLocal()
            window.setContentSize(NSSize(width: 855, height: 570))
            d.prefs.appearance = .dark
            await shot(window, "project-small")
        }

        private func previewKey(_ window: NSWindow) -> NSEvent? {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift, .command], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                isARepeat: false, keyCode: 36)
        }

        /// Explicit, synthetic, debug-only. No user history, system clipboard, or other app's input.
        private func liveJourney() async {
            let d = Desk(store: store)
            let w = host.window(for: d)
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally(); w.close() }
            w.orderBack(nil)
            d.prefs.appearance = .light
            await settle(450)
            let input = "这个读书清单的首屏找东西太麻烦了。想简单一点，但书名、作者和阅读进度都得能找到。先给我两个界面方案，别改代码。"
            guard let editor = w.firstResponder as? NSTextView, editor.isEditable,
                let key = previewKey(w) else { check(false, "input focus"); return }
            editor.insertText(input, replacementRange: NSRange(location: 0, length: 0))
            await shot(w, "01-input")
            guard d.request == Request(input) else { check(false, "isolated synthetic request"); return }
            let literal = "书名、作者和阅读进度"
            editor.setSelectedRange((input as NSString).range(of: literal))
            d.lockSelection()
            var expected = Request(input)
            expected.lock(literal)
            guard d.request == expected else { check(false, "lock selected range"); return }
            await shot(w, "01-locked")
            check(w.performKeyEquivalent(with: key) && d.modal == .cloud && !d.loading, "preview only")
            await settle(420)
            guard let sheet = w.attachedSheet else { check(false, "preview sheet presentation"); return }
            await shot(sheet, "02-preview")
            let plan = Submission(d.request, questions: d.questions)
            guard plan.request == expected, plan.preview.contains("逐字保留的原句"), plan.custom.isEmpty, d.questions.isEmpty, plan.message != nil
                else { check(false, "unexpected transmission fields"); return }
            d.send(plan)
            check(d.loading, "started")
            let start = ProcessInfo.processInfo.systemUptime
            while d.loading && ProcessInfo.processInfo.systemUptime - start < 110 { await settle(150) }
            guard let result = d.result, result.model == Codex.model, d.phase == .review, d.usable else {
                check(false, "no live result " + d.error); return
            }
            await shot(w, "03-refined")
            print("Real response (synthetic input only)", result.body)
            print("Elapsed", ProcessInfo.processInfo.systemUptime - start)
            check(result.body.contains(literal), "live locked phrase")
            check((result.usage?.output ?? 0) > 0, "actual output tokens")
            check(result.body.hasAny(["两", "2"]) && result.body.hasAny(["书名", "书籍名称"]) && result.body.contains("作者")
                && result.body.contains("进度") && result.body.contains("代码") && Rules.limitsScope(result.body), "named constraints")
            check(d.copy(result.body, board: board) && board.string(forType: .string) == result.body, "copy only refined text")
            d.notice = ""
            d.modal = .changes
            await settle(450)
            if let comparison = w.attachedSheet { await shot(comparison, "04-compare") }
            else { check(false, "compare sheet") }
            d.modal = nil
            await settle(300)
            d.useOriginal()
            check(d.result?.body == input && d.previousBodies.last == result.body, "use original while retaining model version")
            d.previous()
            check(d.result?.body == result.body && d.usable && d.result?.model == Codex.model, "restore model text and origin")
            d.endSession()
            let reload = Desk(store: store)
            guard let record = reload.history.first else { check(false, "history"); return }
            reload.open(record)
            check(reload.result?.body == result.body && reload.request.input == input, "reopen text and source")
        }

        private func confirmationChecks() {
            let d = Desk(store: store)
            let q = Question("ai.读者问题", "谁阅读？", ["策划组", "运营组"], "明确收件人")
            let conflict = Question("ai.混合操作", "谁会阅读报告并调整数据表？", ["负责人", "不调整"], "合成示例")
            d.reset(Request("只交排查方案，不要修改数据库。"))
            d.publish(
                Advice("先交排查方案。", explanation: "验证", interpretation: "排查", model: "Fixture", questions: [conflict]))
            d.beginAnswers()
            d.answer(conflict, "负责人")
            check(
                d.request.decisions[conflict.id] == nil && !d.error.isEmpty,
                "a manual reader choice cannot activate a denied action")
            d.answer(conflict, "不调整")
            check(d.request.decisions[conflict.id] == "不调整" && d.error.isEmpty, "a refusal is selectable")
            d.reset(Request("请整理这次交接要点"))
            d.publish(Advice("请整理交接要点。", explanation: "合成", interpretation: "交接", model: "Fixture", questions: [q]))
            d.beginAnswers()
            d.answer(q, "策划组")
            d.finishLocal()
            let before = d.result!.body
            d.result?.body = before + "和制片组"
            check(d.editedConfirmation, "an appended word is a manual edit of the answer")
            d.result?.body = before + "\n\n手写后记，保留这一段。"
            check(!d.editedConfirmation, "a separate later paragraph can be preserved")
            d.beginAnswers()
            d.answer(q, "运营组")
            d.finishLocal()
            check(
                d.result?.body.contains("手写后记") == true && d.result?.body.contains("策划组") == false,
                "preserve text after the original supplement")
            let manual = d.result!.body.replacingOccurrences(of: "运营组", with: "运营组的指定负责人")
            d.result?.body = manual
            d.save()
            let id = d.current
            let again = Desk(store: store)
            guard let entry = again.history.first(where: { $0.id == id }) else {
                check(false, "changed answer on disk")
                return
            }
            again.open(entry)
            again.beginAnswers()
            check(
                again.phase == .review && !again.error.isEmpty && !again.canUseOriginal,
                "manual confirmation guarded after relaunch")
            again.reformat(.stages)
            check(
                again.request.output == .general && !again.dirty && again.result?.body == manual,
                "changing delivery cannot resurrect old choices")
            again.preview()
            check(again.modal == nil, "avoid stale confirmation in model preview")
            again.rebuildChoices()
            check(
                again.phase == .ask && again.mayDiscardRevision && again.request.decisions[q.id] == nil,
                "deliberate rebuild clears the stale answer")
            again.discardRevision()
            check(
                again.result?.body == manual && again.editedConfirmation && again.request.decisions[q.id] == "运营组",
                "cancellation restores the manual draft")
            again.rebuildChoices()
            again.answer(q, "策划组")
            again.finishLocal()
            check(
                again.usable && again.result?.body.contains("策划组") == true
                    && again.result?.body.contains("运营组") == false && again.previousBodies.last == manual,
                "rebuild has a single answer and archives the unmodified manual draft")
            again.previous()
            check(
                again.result?.body == manual && again.editedConfirmation,
                "restoring the manual draft also restores the guard")
            again.previous()
            check(
                !again.editedConfirmation && again.request.decisions[q.id] == "策划组",
                "return to the rebuilt version without stale answers")
            let old = Submission(again.request, questions: again.questions)
            again.result?.body = "当前文字别发出去"
            again.preview()
            check(again.modal == nil && again.privateNow, "newly entered privacy instructions prevent a new preview")
            again.send(old)
            check(
                !again.loading && !again.error.isEmpty, "the final send guard rechecks privacy after a stale preview")
        }
        private func revisionChecks() {
            let stale = Desk(store: store)
            stale.reset(Request("讨论下一次行程"))
            let outgoing = Submission(stale.request, questions: [])
            stale.request.input = "讨论另外一份计划"
            stale.send(outgoing)
            check(!stale.loading && stale.error.contains("重新核对"), "never send a stale preview")
            let guarded = Desk(store: store)
            guarded.request.input = "请原样返回合成标题"
            guarded.local()
            check(!guarded.privateNow && guarded.usable, "screened public content")
            guarded.result?.body = "token=EXAMPLE_ONLY"
            check(guarded.privateNow && !guarded.usable, "newly typed credential immediately changes eligibility")
            guarded.result?.body = "普通标题"
            check(!guarded.privateNow && guarded.usable, "public edit rechecked")
            guarded.previousBodies = ["旧稿包含内部资料"]
            check(guarded.privateNow, "earlier versions participate in privacy checks")
            guarded.previousBodies = []
            guarded.request.facts = "请勿上传"
            check(guarded.privateNow && guarded.privacy == .internalData, "new material invalidates cached result")
            guarded.endSession()
            check(
                guarded.request.input.isEmpty && !guarded.privateNow && guarded.privacy == .normal,
                "no stale privacy verdict on reset")
            let d = Desk(store: store)
            let question = Question("ai.面向谁", "面向谁", ["甲组", "乙组"], "决定用语")
            d.reset(Request("请整理本周变更记录"))
            d.publish(
                Advice("稿件主体", explanation: "模拟", interpretation: "改稿", model: "Fixture", questions: [question]))
            d.beginAnswers()
            d.answer(question, "甲组")
            d.finishLocal()
            d.result?.body = "我补充的写法\n" + (d.result?.body ?? "")
            let id = d.current
            d.save()
            let after = Desk(store: store)
            guard let saved = after.history.first(where: { $0.id == id }) else {
                check(false, "revision saved")
                return
            }
            after.open(saved)
            after.beginAnswers()
            after.answer(question, "乙组")
            after.save()
            let middle = Desk(store: store)
            guard let interrupted = middle.history.first(where: { $0.id == id }) else {
                check(false, "revision recovered")
                return
            }
            middle.open(interrupted)
            check(
                middle.mayDiscardRevision && !middle.usable && interrupted.generatedFor != nil,
                "copy and discard state after restart")
            middle.discardRevision()
            check(
                middle.request.decisions[question.id] == "甲组" && middle.usable
                    && middle.result?.body.contains("我补充的写法") == true,
                "cancel pending revision including custom edits")
            middle.beginAnswers()
            middle.answer(question, "乙组")
            middle.finishLocal()
            let body = middle.result?.body ?? ""
            check(
                body.contains("我补充的写法") && body.contains("乙组") && !body.contains("甲组") && body.contains("稿件主体"),
                "restart preserves handwritten parts and only replaces generated choices")
            check(middle.previousChoicesDiffer, "history detects version with a different answer")
            let last = Desk(store: store)
            guard let archived = last.history.first(where: { $0.id == id }) else {
                check(false, "version reopened")
                return
            }
            last.open(archived)
            last.previous()
            check(
                last.request.decisions[question.id] == "甲组" && last.result?.body.contains("甲组") == true
                    && last.usable, "restore version and choices atomically")
            check(last.previousBodies.last == body, "restore keeps later handwritten draft")
            last.previous()
            check(
                last.request.decisions[question.id] == "乙组" && last.result?.body == body,
                "restore the newer version without losing its answer")
            let timeline = Desk(store: store)
            timeline.reset(Request("整理练习"))
            let color = Question("ai.色调", "哪种色调？", ["暖色", "冷色"], "影响配色")
            for index in 0...14 {
                let q = index == 3 ? color : question
                timeline.publish(
                    Advice(
                        "第" + String(index) + "份", explanation: "本机回归", interpretation: "整理练习", model: "Fixture",
                        questions: [q]))
            }
            check(
                timeline.previousBodies.count == 12 && timeline.previousBodies.first == "第2份", "version history bound"
            )
            timeline.previous(10)
            check(
                timeline.result?.body == "第3份" && timeline.questions == [color]
                    && timeline.previousBodies.last == "第14份", "nonadjacent restore synchronizes the old question set"
            )
            let relaunched = Desk(store: store)
            if let row = relaunched.history.first(where: { $0.id == timeline.current }) {
                relaunched.open(row)
                relaunched.previous()
                check(
                    relaunched.result?.body == "第14份" && relaunched.questions == [question]
                        && relaunched.previousBodies.last == "第3份", "restart preserves navigated versions")
            } else {
                check(false, "relaunch multiple revisions")
            }
            last.startCopy(archived)
            check(
                last.request.decisions.isEmpty && last.request.facts.isEmpty && last.request.skipped.isEmpty
                    && last.current != id, "no answers even when cloning the exact same input")
            last.open(archived)
            last.phase = .write
            last.request.input = "只回复春天"
            last.local()
            check(
                last.result?.body == "只回复春天" && last.request.decisions.isEmpty && last.previousBodies.isEmpty,
                "submit before view notification still isolates the task")
            let provisional = Desk(store: store)
            provisional.request.input = "未提交的记录"
            provisional.save(typing: true)
            let pending = provisional.current
            check(
                !Desk(store: store).history.contains { $0.id == pending }, "keystrokes never save a new draft to disk"
            )
            provisional.endSession()
            check(Desk(store: store).history.contains { $0.id == pending }, "closing flushes a regular draft")
            let edited = Desk(store: store)
            if let draft = edited.history.first(where: { $0.id == pending }) {
                edited.open(draft)
                edited.request.input = "临时文字"
                edited.save(typing: true)
                edited.togglePrivate()
                check(
                    edited.history.contains { $0.id == pending && $0.request.input == "未提交的记录" },
                    "switching privacy restores the previously committed draft")
            } else {
                check(false, "editing regular draft")
            }
        }
        private func serviceChecks() {
            let board = NSPasteboard.withUniqueName()
            defer {
                board.releaseGlobally()
                host.serviceFixture = nil
            }
            let source = "请把下面一句话翻译成英文。"
            board.clearContents()
            board.setString(source, forType: .string)
            var reason: NSString?
            host.serviceFixture = { d, _ in
                self.check(
                    d.quick && d.incognito && d.request.input == source && d.phase == .review,
                    "selected service input")
                d.finishLocal()
                d.result?.body = "经过人工核对的正文"
                d.replace()
                if d.error != "" { NSApp.abortModal() }
            }
            host.clarifySelection(board, userData: nil, error: &reason)
            check(
                reason == nil && board.string(forType: .string) == "经过人工核对的正文",
                "only explicit replacement returned to service")
            board.clearContents()
            board.setString(source, forType: .string)
            host.serviceFixture = { d, _ in NSApp.abortModal() }
            host.clarifySelection(board, userData: nil, error: &reason)
            check(
                reason != nil && board.string(forType: .string) == source, "cancelling a service preserves original")
            reason = nil
            host.serviceFixture = { d, pb in
                d.finishLocal()
                pb.clearContents()
                pb.setString("原位置已改变", forType: .string)
                d.replace()
                self.check(!d.error.isEmpty, "changed service selection rejected")
                NSApp.abortModal()
            }
            host.clarifySelection(board, userData: nil, error: &reason)
            check(reason != nil && board.string(forType: .string) == "原位置已改变", "stale service reply discarded")
        }
    }
#endif
