import Foundation

/// Машиночитаемая зона: строчки вида P<BLR... внизу паспорта и на обороте ID-карт.
/// Разбор по стандарту ICAO 9303, данные принимаются только с верными контрольными цифрами.
struct MRZ: Equatable {
    var number: String, until: String, personal: String, person: String

    static func parse(_ lines: [String]) -> MRZ? {
        let rows = lines.map(clean).filter { $0.count >= 15 }
        for i in rows.indices {
            if i + 1 < rows.count, let m = passport(rows[i], rows[i + 1]) { return m }
            if i + 2 < rows.count, let m = card(rows[i], rows[i + 1], rows[i + 2]) { return m }
        }
        return nil
    }

    static func clean(_ s: String) -> String {
        var t = s.uppercased()
        for (a, b) in [("«", "<<"), ("‹", "<"), ("≤", "<"), ("〈", "<"), (" ", "")] { t = t.replacingOccurrences(of: a, with: b) }
        return t.allSatisfy({ $0 == "<" || ($0.isASCII && ($0.isLetter || $0.isNumber)) }) ? t : ""
    }

    private static func passport(_ a: String, _ b: String) -> MRZ? {
        guard a.hasPrefix("P"), a.count >= 30, b.count >= 28 else { return nil }
        guard let number = checked(b[0, 9], b[9, 1]), digits(b[13, 6], b[19, 1]) != nil, let until = digits(b[21, 6], b[27, 1]) else { return nil }
        var personal = trim(b[28, 14])
        if b.count >= 43, let ok = checked(b[28, 14], b[42, 1]) { personal = ok }
        return MRZ(number: number, until: date(until), personal: personal, person: name(String(a.dropFirst(5))))
    }
    private static func card(_ a: String, _ b: String, _ c: String) -> MRZ? {
        guard let first = a.first, "IACR".contains(first), a.count >= 15, b.count >= 15 else { return nil }
        guard let number = checked(a[5, 9], a[14, 1]), digits(b[0, 6], b[6, 1]) != nil, let until = digits(b[8, 6], b[14, 1]) else { return nil }
        return MRZ(number: number, until: date(until), personal: trim(a[15, 15]), person: name(c))
    }

    static func checkDigit(_ s: String) -> Int {
        let weights = [7, 3, 1]
        return s.enumerated().reduce(0) { sum, x in
            let v = x.element == "<" ? 0 : x.element.isNumber ? x.element.wholeNumberValue! : Int(x.element.asciiValue! - 55)
            return sum + v * weights[x.offset % 3]
        } % 10
    }
    private static let look: [Character: Character] = ["O": "0", "0": "O", "I": "1", "1": "I", "B": "8", "8": "B", "S": "5", "5": "S", "Z": "2", "2": "Z", "Q": "0", "D": "0", "G": "6", "6": "G"]
    private static func number(_ s: String) -> String { String(s.map { $0.isNumber ? $0 : (look[$0].flatMap { $0.isNumber ? $0 : nil } ?? $0) }) }

    /// Камера путает O и 0, I и 1. Меняем по одному похожему знаку, пока контрольная цифра не сойдётся.
    private static func checked(_ s: String, _ digit: String) -> String? {
        guard let want = Int(number(digit)) ?? (digit == "<" ? 0 : nil), !s.isEmpty else { return nil }
        if checkDigit(s) == want { return trim(s) }
        let chars = Array(s)
        for i in chars.indices { if let other = look[chars[i]] { var c = chars; c[i] = other; if checkDigit(String(c)) == want { return trim(String(c)) } } }
        return nil
    }
    private static func digits(_ s: String, _ digit: String) -> String? {
        let n = number(s)
        guard n.count == 6, n.allSatisfy(\.isNumber), let want = Int(number(digit)), checkDigit(n) == want else { return nil }
        return n
    }
    private static func date(_ s: String) -> String { "20\(s[0, 2])-\(s[2, 2])-\(s[4, 2])" }
    private static func trim(_ s: String) -> String { s.replacingOccurrences(of: "<", with: " ").trimmingCharacters(in: .whitespaces) }
    private static func name(_ s: String) -> String {
        guard let cut = s.range(of: "<<") else { return trim(s).capitalized }
        let rest = String(s[cut.upperBound...]).components(separatedBy: "<<").first ?? ""
        return [trim(rest), trim(String(s[..<cut.lowerBound]))].filter { !$0.isEmpty }.joined(separator: " ").capitalized
    }
}

private extension String {
    subscript(_ from: Int, _ count: Int) -> String {
        guard from < self.count else { return "" }
        let a = index(startIndex, offsetBy: from)
        return String(self[a..<(index(a, offsetBy: count, limitedBy: endIndex) ?? endIndex)])
    }
}
