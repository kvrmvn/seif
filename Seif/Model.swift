import Foundation
import SwiftUI

enum Field: String, CaseIterable {
    case person, number, pin, cats, issued, until, plate, vin, company, phone
    var title: String {
        switch self {
        case .person: return "Имя и фамилия"
        case .number: return "Номер"
        case .pin: return "Личный номер"
        case .cats: return "Категории"
        case .issued: return "Дата выдачи"
        case .until: return "Действует до"
        case .plate: return "Госномер"
        case .vin: return "VIN"
        case .company: return "Компания"
        case .phone: return "Телефон"
        }
    }
    var isDate: Bool { self == .until || self == .issued }
    var isCode: Bool { ![.person, .company].contains(self) }
}

enum Kind: String, Codable, CaseIterable, Identifiable {
    case id, licence, residence, passport, car, insurance, other
    var title: String {
        switch self {
        case .id: return "ID-карта"
        case .licence: return "Водительские права"
        case .residence: return "Вид на жительство"
        case .passport: return "Паспорт"
        case .car: return "Техпаспорт"
        case .insurance: return "Страховка"
        case .other: return "Другой документ"
        }
    }
    var sides: [String] {
        switch self {
        case .passport: return ["Страница с фото", "Другая страница"]
        case .insurance, .other: return ["Первая сторона", "Вторая сторона"]
        default: return ["Лицевая сторона", "Обратная сторона"]
        }
    }
    var fields: [Field] {
        switch self {
        case .id, .residence: return [.person, .number, .pin, .until]
        case .licence: return [.person, .number, .cats, .until]
        case .passport: return [.person, .number, .pin, .issued, .until]
        case .car: return [.plate, .vin, .number]
        case .insurance: return [.company, .number, .phone, .until]
        case .other: return [.person, .number, .until]
        }
    }
    var color: Color {
        switch self {
        case .id: return Color(hex: 0xFFB0C4)
        case .licence: return Color(hex: 0xFFD39A)
        case .residence: return Color(hex: 0xBCD3FF)
        case .passport: return Color(hex: 0x141F7C)
        case .car: return Color(hex: 0xFF8A66)
        case .insurance: return .white
        case .other: return Color(hex: 0xD9DCEE)
        }
    }
    var textColor: Color {
        switch self {
        case .id: return Color(hex: 0x3A0716)
        case .licence: return Color(hex: 0x3B1D00)
        case .residence: return Color(hex: 0x0B1C52)
        case .passport: return .white
        case .car: return Color(hex: 0x3A0C00)
        case .insurance, .other: return .text
        }
    }
}

struct Side: Codable, Equatable { var id: String; var w: Int; var h: Int }

struct Doc: Codable, Identifiable, Equatable {
    var id = ""
    var type: Kind
    var name = ""
    var f: [String: String] = [:]
    var sides: [Side?] = [nil, nil]
    var created: Double = 0
    var updated: Double = 0
    /// Текст, прочитанный со снимков: по списку строк на каждую сторону
    var text: [[String]]?

    enum CodingKeys: String, CodingKey { case type, name, f, sides, created, updated, text }
    subscript(_ field: Field) -> String { get { f[field.rawValue] ?? "" } set { f[field.rawValue] = newValue.isEmpty ? nil : newValue } }
    var note: String { get { f["note"] ?? "" } set { f["note"] = newValue.isEmpty ? nil : newValue } }
    var title: String { type == .other && !name.isEmpty ? name : type.title }
}

enum Day {
    static let iso: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "yyyy-MM-dd"; f.isLenient = false; return f }()
    static let shown: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = "dd.MM.yyyy"; return f }()
    static func show(_ s: String) -> String { iso.date(from: s).map(shown.string(from:)) ?? s }
    static func left(_ s: String, from now: Date = Date()) -> Int? {
        guard let date = iso.date(from: s) else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day
    }
    /// Отметка, когда до конца срока 60 дней и меньше
    static func warning(_ s: String, from now: Date = Date()) -> String? {
        guard let d = left(s, from: now), d <= 60 else { return nil }
        if d < 0 { return "срок истёк" }
        if d == 0 { return "последний день" }
        return "ещё \(d) \(plural(d, "день", "дня", "дней"))"
    }
    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let m = n % 100, k = n % 10
        if (11...19).contains(m) { return many }
        return k == 1 ? one : (2...4).contains(k) ? few : many
    }
}

extension Color {
    init(hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    static let ink = Color(hex: 0x2438D0), deep = Color(hex: 0x141F7C), text = Color(hex: 0x0F1230), mute = Color(hex: 0x5D6184)
    static let line = Color(hex: 0xDFE1EF), field = Color(hex: 0xEEF0F8), pink = Color(hex: 0xFFB0C4), sky = Color(hex: 0x9FC3FF), alarm = Color(hex: 0xFF5A3C), bad = Color(hex: 0xC32A10)
}
