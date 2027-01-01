import Foundation

public protocol Choice: Sendable, RawRepresentable, CaseIterable, Identifiable, Codable, Hashable
where RawValue == String {}
extension Choice {
    public var id: String { rawValue }
    // Keep the original persisted value so existing preferences and drafts still decode.
    public var displayName: String { (self as? Depth) == .grill ? "逐题访谈" : rawValue }
}

public enum Depth: String, Choice {
    case fast = "极速"
    case smart = "智能"
    case deep = "深度"
    case grill = "Grill Me"
    public var summary: String {
        switch self {
        case .fast: return "无需访谈，保留原意"
        case .smart: return "只问会改变结果的事"
        case .deep: return "分轮核对目标和证据"
        case .grill: return "一次只问一题，答完再继续"
        }
    }
}
public enum Scenario: String, Choice {
    case automatic = "自动识别"
    case software = "软件开发"
    case science = "专业研究"
    case innovation = "创新决策"
    case office = "办公汇报"
    case handoff = "协作交接"
    case life = "生活创意"
    public var icon: String {
        switch self {
        case .automatic: return "scope"
        case .software: return "chevron.left.forwardslash.chevron.right"
        case .science: return "magnifyingglass"
        case .innovation: return "lightbulb"
        case .office: return "doc.text"
        case .handoff: return "arrow.triangle.branch"
        case .life: return "sparkles"
        }
    }
}
public enum Output: String, Choice {
    case general = "普通"
    case agent = "Agent 执行"
    case transfer = "交接"
    case stages = "分阶段"
}
public enum Voice: String, Choice {
    case natural = "自然"
    case professional = "专业严谨"
    case concise = "极简"
    case engineering = "工程指令"
}
public enum OutputLanguage: String, Choice {
    case chinese = "中文"
    case english = "English"
    case both = "中英对照"
}
public enum Target: String, Choice {
    case any = "通用"
    case codex = "Codex"
    case chatgpt = "ChatGPT"
    case claude = "Claude"
    case gemini = "Gemini"
    case deepseek = "DeepSeek"
    case qoder = "QoderWork"
}
public enum Kind: String, Choice {
    case compose = "新需求"
    case repair = "纠偏"
}

public struct Request: Sendable, Equatable, Codable {
    public var kind: Kind = .compose
    public var input = "" {
        didSet {
            if let phrase = lockedPhrase, input.range(of: phrase, options: .literal) == nil { lockedPhrase = nil }
        }
    }
    // Optional for older saved records. Only substrings of this request can be locked.
    public private(set) var lockedPhrase: String?
    @discardableResult public mutating func lock(_ selection: String?) -> Bool {
        guard let selection else { lockedPhrase = nil; return true }
        let phrase = selection.trim
        guard kind == .compose, !phrase.isEmpty, phrase.count <= 300,
            input.range(of: phrase, options: .literal) != nil else { return false }
        lockedPhrase = phrase
        return true
    }
    public func respectsLock(_ body: String) -> Bool {
        guard let lockedPhrase else { return true }
        return body.range(of: lockedPhrase, options: .literal) != nil
    }
    public var previous = ""
    public var correction = ""
    public var facts = ""
    public var depth: Depth = .smart
    public var output: Output = .general
    public var scenario: Scenario = .automatic
    public var voice: Voice = .natural
    public var target: Target = .any
    public var language: OutputLanguage = .chinese
    public var decisions: [String: String] = [:]
    public var skipped = Set<String>()
    public var guidance = ""
    public init(_ input: String = "") { self.input = input }
    public var content: String {
        ([input, facts] + (kind == .repair ? [previous, correction] : [])
            + decisions.sorted(by: { $0.key < $1.key }).map(\.value) + [guidance])
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }
    public var valid: Bool {
        !input.trim.isEmpty && (kind == .compose || (!correction.trim.isEmpty && !previous.trim.isEmpty))
    }
    public var issue: String? {
        if !valid { return kind == .compose ? "先写下想做的事。" : "请补齐原需求、上次结果和希望修正的地方。" }
        if let phrase = lockedPhrase, kind != .compose || phrase.trim.isEmpty || phrase.count > 300 || !respectsLock(input) {
            return "锁定的原句与当前需求不一致，请解除锁定后重选。"
        }
        if content.count > 16000 { return "这段材料较长。请先截取与本轮有关的 16,000 字以内内容。" }
        return nil
    }
    public var title: String {
        String(input.trim.split(whereSeparator: \.isNewline).first.map(String.init)?.prefix(48) ?? "")
    }
    public var activeScenario: Scenario { scenario == .automatic ? Rules.classify(input, facts: facts) : scenario }
}
extension String {
    public var trim: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    public func hasAny(_ terms: [String]) -> Bool {
        if utf8.count < 360 { return terms.contains { localizedCaseInsensitiveContains($0) } }
        let data = Data(lowercased().utf8)
        return terms.contains { data.range(of: Data($0.lowercased().utf8)) != nil }
    }
    public func matches(_ pattern: String) -> Bool {
        range(of: pattern, options: [.caseInsensitive, .regularExpression]) != nil
    }
}
public struct Question: Sendable, Identifiable, Equatable, Codable {
    public let id: String
    public let text: String
    public let options: [String]
    public let reason: String
    public let prerequisite: String?
    public init(
        _ id: String, _ text: String, _ options: [String], _ reason: String, after prerequisite: String? = nil
    ) {
        self.id = id
        self.text = text
        self.options = options
        self.reason = reason
        self.prerequisite = prerequisite
    }
}
public struct Usage: Sendable, Codable, Equatable {
    public let input: Int
    public let output: Int
    public init(_ input: Int, _ output: Int) {
        self.input = input
        self.output = output
    }
}
public struct Advice: Sendable, Codable, Equatable {
    public var body: String
    public var explanation: String
    public var interpretation: String
    public var notes: [String]
    public var model: String?
    public var usage: Usage?
    public var questions: [Question] = []
    public init(
        _ body: String, explanation: String, interpretation: String, notes: [String] = [], model: String? = nil,
        questions: [Question] = []
    ) {
        self.body = body
        self.explanation = explanation
        self.interpretation = interpretation
        self.notes = notes
        self.model = model
        self.questions = questions
    }
}
/// A version never carries a different source document. Store only settings and the
/// choices that accompanied the body, so a restore never mixes old and new decisions.
public struct DraftContext: Codable, Equatable {
    public let output: Output, depth: Depth, voice: Voice, target: Target, language: OutputLanguage
    public let decisions: [String: String], skipped: Set<String>
    public var questions: [Question]?
    public var sourceModel: String?
    public let lockedPhrase: String?
    public init(_ r: Request) {
        lockedPhrase = r.lockedPhrase
        output = r.output
        depth = r.depth
        voice = r.voice
        target = r.target
        language = r.language
        decisions = r.decisions
        skipped = r.skipped
    }
    public func applying(to r: Request) -> Request {
        var next = r
        next.lock(lockedPhrase)
        next.output = output
        next.depth = depth
        next.voice = voice
        next.target = target
        next.language = language
        next.decisions = decisions
        next.skipped = skipped
        return next
    }
    public var sensitive: Bool {
        var fields = Array(decisions.keys) + Array(decisions.values) + Array(skipped)
        if let lockedPhrase { fields.append(lockedPhrase) }
        if let sourceModel { fields.append(sourceModel) }
        if let questions {
            fields += questions.flatMap { [$0.id, $0.text, $0.prerequisite ?? "", $0.reason] + $0.options }
        }
        return fields.contains { Privacy.assess($0) != .normal || Privacy.unfinishedPrivateField($0) }
    }
}
public struct Supplement: Codable, Equatable {
    public let base: DraftContext
    public let text: String
    public init(base: Request, text: String) {
        self.base = DraftContext(base)
        self.text = text
    }
}
public struct Record: Identifiable, Codable, Equatable {
    public var id = UUID()
    public var modified = Date()
    public var request: Request
    public var result: Advice?
    /// The last finished draft may belong to earlier choices during a pending revision.
    public var generatedFor: Request?
    public var draftContexts: [DraftContext?]?
    public var draftSupplements: [Supplement?]?
    public var supplement: Supplement?
    public var starred = false
    public var drafts: [String] = []
    public init(_ r: Request, _ a: Advice? = nil) {
        request = r
        result = a
    }
    public var sensitive: Bool { currentSensitive || versionsSensitive }
    public var versionsSensitive: Bool {
        if draftContexts?.contains(where: { $0?.sensitive == true }) == true { return true }
        if draftSupplements?.compactMap({ $0 })
            .contains(where: { $0.base.sensitive || !Privacy.canShare($0.text) }) == true
        {
            return true
        }
        var seen = Set<String>()
        return drafts.contains {
            !$0.isEmpty && seen.insert($0).inserted
                && (Privacy.assess($0) != .normal || Privacy.unfinishedPrivateField($0))
        }
    }
    public var currentSensitive: Bool {
        if supplement?.base.sensitive == true { return true }
        // Only the current input may have a provisional sidebar entry while typing.
        // Library.save and load still reject incomplete fields in that entry.
        if Privacy.assess(request.content) != .normal { return true }
        var texts = [request.previous, request.correction, request.lockedPhrase ?? ""]
        if let supplement { texts.append(supplement.text) }
        if let old = generatedFor {
            texts += [old.content, old.previous, old.correction, old.lockedPhrase ?? ""] + Array(old.skipped) + Array(old.decisions.keys)
        }
        texts += Array(request.skipped) + Array(request.decisions.keys)
        if let a = result {
            let metadata =
                [a.interpretation, a.explanation] + a.notes
                + a.questions.flatMap { [$0.text, $0.reason, $0.id, $0.prerequisite ?? ""] + $0.options }
            texts += [a.body] + metadata
        }
        var seen = Set<String>()
        return texts.contains { !$0.isEmpty && seen.insert($0).inserted && !Privacy.canShare($0) }
    }
}
