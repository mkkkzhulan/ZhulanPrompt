import Foundation

/// The same projection is used by the review sheet and the transport.
public struct Submission: Sendable {
    // The source stays in memory for a final freshness and authorization check.
    // Only the projected request and selected questions are passed to ModelWriter.
    private let source: Request
    public let request: Request
    public let custom: [Question]
    public init(
        _ source: Request, questions: [Question], material: Bool = true, preference: Bool = true,
        decisions: Bool = true
    ) {
        self.source = source
        var r = source
        if !material { r.facts = "" }
        if !preference { r.guidance = "" }
        if !decisions {
            r.decisions = [:]
            r.skipped = []
        }
        request = r
        custom = decisions ? questions.filter { $0.id.hasPrefix("ai.") } : []
    }
    public func matches(_ current: Request, questions: [Question]) -> Bool {
        guard source == current else { return false }
        if request.decisions.isEmpty && request.skipped.isEmpty { return true }
        return custom == questions.filter { $0.id.hasPrefix("ai.") }
    }
    public var omitted: [String] {
        var fields = [String]()
        if request.facts != source.facts { fields.append("补充材料") }
        if request.decisions != source.decisions || request.skipped != source.skipped { fields.append("选择记录") }
        if request.guidance != source.guidance { fields.append("表达偏好") }
        return fields
    }
    public func reviewed(_ response: Advice) throws -> Advice {
        guard !omitted.isEmpty else { return response }
        // A choice can be withheld from the network without granting a forbidden action locally.
        if Integrity.reversesRestriction(source, body: response.body)
            || Integrity.changedStage(source, body: response.body) != nil
        {
            throw ModelProblem.reversedScope
        }
        var draft = response
        let note = "本次未发送" + omitted.joined(separator: "、") + "。请对照原话核对。"
        draft.notes.insert(note, at: 0)
        draft.explanation = note + " " + response.explanation
        return draft
    }
    public var message: String? { try? ModelWriter.prepare(request, custom: custom) }
    public var preview: String {
        let r = request
        var rows = ["原话\n" + r.input.trim]
        if let phrase = r.lockedPhrase { rows.append("逐字保留的原句\n" + phrase) }
        if r.kind == .repair { rows += ["上一版\n" + r.previous.trim, "本次纠正\n" + r.correction.trim] }
        if !r.facts.trim.isEmpty { rows.append("补充材料\n" + r.facts.trim) }
        if !r.decisions.isEmpty || !r.skipped.isEmpty {
            let all = Rules.questions(r) + custom
            var lines = [String]()
            for (id, value) in r.decisions.sorted(by: { $0.key < $1.key }) {
                if let q = all.first(where: { $0.id == id })?.text { lines.append(q) }
                lines.append("· " + value)
            }
            lines += all.filter { r.skipped.contains($0.id) }.map { "跳过 · " + $0.text }
            if !lines.isEmpty { rows.append("选择记录\n" + lines.joined(separator: "\n")) }
        }
        if !r.guidance.trim.isEmpty { rows.append("表达偏好\n" + r.guidance.trim) }
        rows.append(
            "本次设置\n"
                + [
                    r.activeScenario.rawValue, r.depth.displayName, r.output.rawValue, r.target.rawValue,
                    r.voice.rawValue, r.language.rawValue,
                ]
                .joined(separator: " · "))
        return rows.joined(separator: "\n\n")
    }
}
