#if DEBUG
import UIKit

/// Нарисованные образцы для автотестов. В собранное приложение не попадают.
enum Samples {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let demo = arguments.contains("-demo"), fresh = arguments.contains("-fresh"), camera = arguments.contains("-camera")

    @MainActor static func safe() -> Safe {
        let s = Safe(dir: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), keys: MemoryKeys())
        if demo {
            s.openForDemo([
                (Doc(type: .id, f: ["person": "Анна Примерова", "number": "ОБ0000000", "pin": "0000000А000ОБ0", "until": day(2900)], created: 1), [0: card("Карта для пробы", .systemPink), 1: back(.systemPink)]),
                (Doc(type: .licence, f: ["person": "Анна Примерова", "number": "0АА 000000", "cats": "B, B1", "until": day(43)], created: 2), [0: card("Права для пробы", .systemOrange), 1: back(.systemOrange)]),
                (Doc(type: .residence, f: ["person": "Анна Примерова", "number": "ВЖ0000000", "until": day(700)], created: 3), [0: card("Вид на жительство, проба", .systemBlue), 1: back(.systemBlue)]),
            ])
        }
        return s
    }
    static var pages: [UIImage] { [card("Карта для пробы", .systemPink), back(.systemPink)] }
    private static func day(_ n: Int) -> String { Day.iso.string(from: Date().addingTimeInterval(Double(n) * 86400)) }

    /// Правильная машинная зона несуществующей страны Примерия (UTO в стандарте ICAO)
    static var zone: [String] {
        let n = "AB1234567", o = "7010170A001PB6<", b = "900101", e = "350520"
        let first = "I<UTO\(n)\(MRZ.checkDigit(n))\(o)", second = "\(b)\(MRZ.checkDigit(b))F\(e)\(MRZ.checkDigit(e))UTO<<<<<<<<<<<"
        let all = String(first.dropFirst(5)) + second.prefix(7) + second.dropFirst(8).prefix(7) + second.dropFirst(18).prefix(11)
        return [first, second + "\(MRZ.checkDigit(all))", "PRIMEROVA<<ANNA".padding(toLength: 30, withPad: "<", startingAt: 0)]
    }
    static func card(_ title: String, _ tint: UIColor) -> UIImage { draw(tint) { size in
        text(title, 60, 50, 50, .bold)
        tint.withAlphaComponent(0.55).setFill(); UIBezierPath(roundedRect: CGRect(x: 60, y: 160, width: 300, height: 390), cornerRadius: 22).fill()
        UIColor.white.setFill(); UIBezierPath(ovalIn: CGRect(x: 136, y: 238, width: 148, height: 148)).fill(); UIBezierPath(roundedRect: CGRect(x: 96, y: 410, width: 228, height: 130), cornerRadius: 65).fill()
        for (i, row) in [("Имя", "Анна Примерова"), ("Номер", "AB1234567"), ("Страна", "Примерия")].enumerated() { text(row.0, 420, 166 + CGFloat(i) * 118, 27, .regular); text(row.1, 420, 200 + CGFloat(i) * 118, 42, .semibold) }
        text("ОБРАЗЕЦ", 820, size.height - 130, 62, .heavy)
    } }
    static func back(_ tint: UIColor) -> UIImage { draw(tint) { size in
        text("Обратная сторона, образец", 60, 50, 50, .bold); text("Адрес: город Примерный, дом 1", 60, 160, 38, .regular)
        for (i, line) in zone.enumerated() { (line as NSString).draw(at: CGPoint(x: 60, y: size.height - 260 + CGFloat(i) * 72), withAttributes: [.font: UIFont(name: "Menlo-Regular", size: 58)!, .foregroundColor: UIColor.black]) }
    } }
    private static func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ weight: UIFont.Weight) { (s as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: UIColor(red: 0.12, green: 0.1, blue: 0.3, alpha: 1)]) }
    private static func draw(_ tint: UIColor, _ body: (CGSize) -> Void) -> UIImage {
        let size = CGSize(width: 1200, height: 757), format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: size)); tint.withAlphaComponent(0.09).setFill(); context.fill(CGRect(origin: .zero, size: size), blendMode: .normal)
            tint.withAlphaComponent(0.22).setStroke()
            for k in 0..<40 {
                let p = UIBezierPath(), row = CGFloat(k), middle: CGFloat = size.height / 2 + (row - 20) * 28
                for i in 0...60 { let x: CGFloat = CGFloat(i) * 20, wave: CGFloat = 70 * sin(x / 130 + row / 3), point = CGPoint(x: x, y: middle + wave); if i == 0 { p.move(to: point) } else { p.addLine(to: point) } }
                p.stroke()
            }
            body(size)
        }
    }
}
#endif
