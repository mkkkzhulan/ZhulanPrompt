import Foundation

/// Literal text comparison for review. Never changes the copied prompt.
public struct RevisionDiff {
    public struct Part: Equatable {
        public let text: String
        public let changed: Bool
    }
    public let before: [Part]
    public let after: [Part]
    public let removed: Int
    public let inserted: Int
    public let coarse: Bool

    public init(_ old: String, _ current: String) {
        // Trim identical edges first. Bound worst-case diff memory for long pasted documents.
        let a = Array(old)
        let b = Array(current)
        let common = min(a.count, b.count)
        var start = 0
        var tail = 0
        while start < common && a[start] == b[start] { start += 1 }
        while tail < common - start && a[a.count - tail - 1] == b[b.count - tail - 1] { tail += 1 }
        let left = a[start..<(a.count - tail)]
        let right = b[start..<(b.count - tail)]
        let large = left.count + right.count > 1800
        coarse = large && !left.isEmpty && !right.isEmpty
        var deleted = IndexSet()
        var added = IndexSet()
        if large {
            deleted.insert(integersIn: left.indices)
            added.insert(integersIn: right.indices)
        } else {
            for change in right.difference(from: left) {
                switch change {
                case .insert(let i, _, _): added.insert(i + start)
                case .remove(let i, _, _): deleted.insert(i + start)
                }
            }
        }
        removed = deleted.count
        inserted = added.count
        before = Self.parts(a, marked: deleted)
        after = Self.parts(b, marked: added)
    }

    private static func parts(_ chars: [Character], marked: IndexSet) -> [Part] {
        var result = [Part]()
        var offset = 0
        for range in marked.rangeView {
            if range.lowerBound > offset {
                result.append(Part(text: String(chars[offset..<range.lowerBound]), changed: false))
            }
            result.append(Part(text: String(chars[range]), changed: true))
            offset = range.upperBound
        }
        if offset < chars.count { result.append(Part(text: String(chars[offset...]), changed: false)) }
        return result
    }

    // Require a time-of-day qualifier or minutes for bare Chinese numerals. “改简单一点” has no deadline.
    private static let clock =
        #"(?:(?:早上|上午|中午|下午|晚上|凌晨|明早|今晚|早晨)(?:[0-9]{1,2}|[零〇一二两三四五六七八九十]{1,3})点"#
        + #"|[0-9]{1,2}点|[零〇一二两三四五六七八九十]{1,3}点(?=半|整|[零〇一二三四五六七八九十0-9]))"#
        + #"(?:半|整|[0-9零〇一二三四五六七八九十]{1,3}分?)?(?![0-9项个])"#
    private static let measures = try! NSRegularExpression(
        pattern:
            #"(?<![0-9.])(?:(?:至少|最多|至多|不少于|不超过|不高于|不低于|低于|高于|大于|小于|≥|≤|<|>)[ \t]{0,8})?[+−-]?(?:"# + clock
            + #"|[0-9]{1,2}[:：][0-9]{2}(?::[0-9]{2})?|[0-9]+(?:\.[0-9]+)?[ \t]*(?:°C|℃|%|％|毫升|毫克|千克|公斤|厘米|毫米|小时|分钟|万元|元|字|人|组|件|份|本|张|天|周|秒|次|条|页|段|行|批|克|(?:mg|kg|ml|mm|cm|g|μl|μm|µm|ppm|rpm)(?![a-z])))"#,
        options: .caseInsensitive)

    /// Not a semantic verdict. Point out missing quantities with their original units.
    public static func missingMeasures(in source: String, comparedWith draft: String) -> [String] {
        func tokens(_ text: String) -> [String] {
            let value = text as NSString
            return measures.matches(in: text, range: NSRange(location: 0, length: value.length))
                .map { value.substring(with: $0.range).trim }
        }
        func key(_ s: String) -> String {
            s.lowercased().filter { !$0.isWhitespace }
                .replacingOccurrences(of: "：", with: ":").replacingOccurrences(of: "％", with: "%")
                .replacingOccurrences(of: "℃", with: "°c")
        }
        var seen = Set(tokens(draft).map(key))
        return tokens(source).filter { seen.insert(key($0)).inserted }
    }
}
