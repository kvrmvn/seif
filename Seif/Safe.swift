import CryptoKit
import SwiftUI
import UIKit

struct Meta: Codable {
    var salt: Data, iter: Int, pw: Box, check: Box
    var face = false, lock = 60, fails = 0
    var until: Double = 0, backupAt: Double = 0, changedAt: Double = 0
}

/// Файл копии. Формат общий с веб-версией сейфа.
struct Backup: Codable {
    struct Record: Codable { var id: String; var iv: Data; var ct: Data; var box: Box { Box(iv: iv, ct: ct) } }
    var app = "lichny-seif", v = 1
    var salt: Data, iter: Int, pw: Box, docs: [Record], imgs: [Record]
}

@MainActor final class Safe: ObservableObject {
    enum Phase { case new, locked, open }
    @Published private(set) var phase = Phase.new
    @Published private(set) var docs: [Doc] = []
    @Published private(set) var meta: Meta?
    @Published var toast: String?
    var quiet = false

    private var key: SymmetricKey?
    private let dir: URL, keys: KeyStore, cache = NSCache<NSString, UIImage>()
    private var hiddenAt: Date?
    private var now: Double { (Date().timeIntervalSince1970 * 1000).rounded() }

    init(dir: URL? = nil, keys: KeyStore = Keychain()) {
        self.dir = dir ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Safe")
        self.keys = keys
        for sub in ["docs", "imgs"] { try? FileManager.default.createDirectory(at: self.dir.appendingPathComponent(sub), withIntermediateDirectories: true) }
        if let data = try? Data(contentsOf: self.dir.appendingPathComponent("meta.json")) { meta = try? JSONDecoder().decode(Meta.self, from: data) }
        phase = meta == nil ? .new : .locked
    }

    // MARK: Файлы. Всё, кроме соли и счётчиков, на диске зашифровано.

    private func write<T: Encodable>(_ value: T, _ path: String) throws { try JSONEncoder().encode(value).write(to: dir.appendingPathComponent(path), options: [.atomic, .completeFileProtection]) }
    private func box(_ path: String) throws -> Box { try JSONDecoder().decode(Box.self, from: Data(contentsOf: dir.appendingPathComponent(path))) }
    private func remove(_ path: String) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(path)) }
    private func list(_ sub: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent(sub).path)) ?? []).filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) } }
    private func update(_ change: (inout Meta) -> Void) { guard var m = meta else { return }; change(&m); meta = m; try? write(m, "meta.json") }

    // MARK: Вход

    static func weakness(_ p: String) -> String? {
        if p.count < 8 { return "Нужно не меньше 8 знаков." }
        let low = p.lowercased()
        return Set(p).count == 1 || ["12345678", "87654321", "qwertyui", "password", "йцукенгш"].contains(where: low.hasPrefix) ? "Такой пароль подберут первым. Возьмите другой." : nil
    }
    private func derive(_ password: String, _ salt: Data, _ iter: Int) async -> SymmetricKey { await Task.detached(priority: .userInitiated) { Crypto.passwordKey(password, salt: salt, iterations: iter) }.value }

    func create(password: String) async throws {
        let salt = Crypto.random(16), master = SymmetricKey(size: .bits256), kek = await derive(password, salt, Crypto.iterations)
        var m = Meta(salt: salt, iter: Crypto.iterations, pw: try Crypto.wrap(master, with: kek), check: try Crypto.seal(Data("ok".utf8), key: master))
        m.face = keys.save(master.withUnsafeBytes { Data($0) })
        try write(m, "meta.json")
        meta = m; key = master; docs = []; phase = .open
    }
    /// Общая проверка пароля: после пяти ошибок пауза растёт
    private func master(for password: String) async throws -> SymmetricKey {
        guard let m = meta else { throw SafeError.broken }
        if m.until > now { throw SafeError.wait(Int(((m.until - now) / 1000).rounded(.up))) }
        let kek = await derive(password, m.salt, m.iter)
        guard let k = try? Crypto.unwrap(m.pw, with: kek) else {
            update { $0.fails += 1; if $0.fails >= 5 { $0.until = now + min(3600, 30 * pow(2, Double($0.fails - 5))) * 1000 } }
            throw SafeError.badPassword
        }
        update { $0.fails = 0; $0.until = 0 }
        return k
    }
    func unlock(password: String) async throws { open(with: try await master(for: password)) }
    func unlockWithFace() async throws {
        let k = SymmetricKey(data: try await keys.load())
        guard let m = meta, (try? Crypto.open(m.check, key: k)) != nil else { throw SafeError.noFace }
        open(with: k)
    }
    private func open(with k: SymmetricKey) { key = k; load(); phase = .open }
    /// `quiet`: закрыли сами, поэтому сразу просить Face ID не нужно
    func lock(quiet: Bool = false) { guard phase == .open else { return }; self.quiet = quiet; key = nil; docs = []; cache.removeAllObjects(); phase = .locked }

    func setFace(_ on: Bool, password: String = "") async throws {
        if !on { keys.clear(); update { $0.face = false }; return }
        let k = try await master(for: password), ok = keys.save(k.withUnsafeBytes { Data($0) })
        update { $0.face = ok }
        toast = ok ? "Готово: сейф открывается по лицу" : "Включите на iPhone код-пароль, без него Face ID не работает"
    }
    func changePassword(from old: String, to new: String) async throws {
        let k = try await master(for: old), salt = Crypto.random(16), kek = await derive(new, salt, Crypto.iterations), wrapped = try Crypto.wrap(k, with: kek)
        update { $0.salt = salt; $0.iter = Crypto.iterations; $0.pw = wrapped; $0.changedAt = now }
        toast = "Пароль изменён. Старые копии открываются старым"
    }
    func setLock(_ seconds: Int) { update { $0.lock = seconds } }
    func wipe() {
        keys.clear(); key = nil; docs = []; cache.removeAllObjects()
        for sub in ["docs", "imgs"] { list(sub).forEach { remove("\(sub)/\($0).json") } }
        remove("meta.json"); meta = nil; phase = .new
    }
    func scene(_ active: Bool) {
        if !active { if hiddenAt == nil { hiddenAt = Date() }; return }
        if let t = hiddenAt, Date().timeIntervalSince(t) > Double(meta?.lock ?? 60) { lock() }
        hiddenAt = nil
    }

    // MARK: Документы

    private func load() {
        guard let key else { return }
        var bad = 0
        docs = list("docs").compactMap { id -> Doc? in
            guard let data = try? Crypto.open(box("docs/\(id).json"), key: key, aad: "doc:" + id), var d = try? JSONDecoder().decode(Doc.self, from: data) else { bad += 1; return nil }
            d.id = id; return d
        }.sorted { $0.created < $1.created }
        if bad > 0 { toast = "Часть записей повреждена. Восстановите их из копии" }
    }
    func image(_ side: Side?) -> UIImage? {
        guard let side, let key else { return nil }
        if let hit = cache.object(forKey: side.id as NSString) { return hit }
        guard let data = try? Crypto.open(box("imgs/\(side.id).json"), key: key, aad: "img:" + side.id), let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: side.id as NSString); return image
    }
    @discardableResult func save(_ doc: Doc, fresh: [Int: UIImage] = [:]) throws -> Doc {
        guard let key else { throw SafeError.broken }
        var d = doc, old: [String] = []
        if d.id.isEmpty { d.id = Crypto.newID(); d.created = now }
        for (i, image) in fresh {
            guard let jpeg = image.jpegData(compressionQuality: 0.86) else { throw SafeError.noImage }
            let id = Crypto.newID()
            try write(Crypto.seal(jpeg, key: key, aad: "img:" + id), "imgs/\(id).json")
            if let was = d.sides[i] { old.append(was.id) }
            d.sides[i] = Side(id: id, w: Int(image.size.width * image.scale), h: Int(image.size.height * image.scale))
        }
        d.updated = now
        try write(Crypto.seal(JSONEncoder().encode(d), key: key, aad: "doc:" + d.id), "docs/\(d.id).json")
        old.forEach { remove("imgs/\($0).json") }
        if let i = docs.firstIndex(where: { $0.id == d.id }) { docs[i] = d } else { docs.append(d) }
        update { $0.changedAt = now }
        return d
    }
    func delete(_ doc: Doc) {
        remove("docs/\(doc.id).json"); doc.sides.compactMap { $0 }.forEach { remove("imgs/\($0.id).json") }
        docs.removeAll { $0.id == doc.id }; update { $0.changedAt = now }
    }
    var needsBackup: Bool { guard let m = meta else { return false }; return !docs.isEmpty && m.changedAt > m.backupAt }

    // MARK: Копия

    func backupData() throws -> Data {
        guard let m = meta else { throw SafeError.broken }
        func records(_ sub: String) throws -> [Backup.Record] { try list(sub).map { let b = try box("\(sub)/\($0).json"); return Backup.Record(id: $0, iv: b.iv, ct: b.ct) } }
        return try JSONEncoder().encode(Backup(salt: m.salt, iter: m.iter, pw: m.pw, docs: records("docs"), imgs: records("imgs")))
    }
    func backupSaved() { update { $0.backupAt = now }; toast = "Копия сохранена" }
    static func readBackup(_ data: Data) throws -> Backup {
        guard let b = try? JSONDecoder().decode(Backup.self, from: data), b.app == "lichny-seif", b.v == 1, (100_000...5_000_000).contains(b.iter),
              (b.docs + b.imgs).allSatisfy({ $0.id.count == 24 && $0.id.allSatisfy(\.isHexDigit) }) else { throw SafeError.notBackup }
        return b
    }
    /// На новом телефоне сейф создаётся с паролем от копии, в существующий документы добавляются.
    func restore(_ b: Backup, password: String) async throws {
        let kek = await derive(password, b.salt, b.iter)
        guard let theirs = try? Crypto.unwrap(b.pw, with: kek) else { throw SafeError.badPassword }
        let empty = phase == .new
        if empty { try await create(password: password) }
        guard let key else { throw SafeError.broken }
        let images = Dictionary(b.imgs.map { ($0.id, $0.box) }, uniquingKeysWith: { a, _ in a })
        var good = 0, bad = 0
        for r in b.docs {
            do {
                let d = try JSONDecoder().decode(Doc.self, from: Crypto.open(r.box, key: theirs, aad: "doc:" + r.id)), mine = docs.first { $0.id == r.id }
                if let mine, mine.updated >= d.updated { continue }
                let ids = d.sides.compactMap { $0?.id }
                guard d.sides.count == 2 else { throw SafeError.broken }
                let plain = try ids.map { id -> (String, Data) in guard let i = images[id] else { throw SafeError.broken }; return (id, try Crypto.open(i, key: theirs, aad: "img:" + id)) }
                for (id, data) in plain { try write(Crypto.seal(data, key: key, aad: "img:" + id), "imgs/\(id).json") }
                try write(Crypto.seal(JSONEncoder().encode(d), key: key, aad: "doc:" + r.id), "docs/\(r.id).json")
                mine?.sides.compactMap { $0?.id }.filter { !ids.contains($0) }.forEach { remove("imgs/\($0).json") }
                good += 1
            } catch { bad += 1 }
        }
        cache.removeAllObjects(); load()
        update { $0.changedAt = now; if empty { $0.backupAt = now } }
        toast = bad > 0 ? "Восстановлено: \(good). Повреждено: \(bad)" : good > 0 ? "Восстановлено документов: \(good)" : "Новых документов в копии нет"
    }

    #if DEBUG
    func openForDemo(_ samples: [(Doc, [Int: UIImage])]) {
        let k = SymmetricKey(size: .bits256)
        guard let w = try? Crypto.wrap(k, with: k), let c = try? Crypto.seal(Data("ok".utf8), key: k) else { return }
        meta = Meta(salt: Crypto.random(16), iter: Crypto.iterations, pw: w, check: c, face: keys.save(k.withUnsafeBytes { Data($0) })); key = k; phase = .open
        for (doc, images) in samples { _ = try? save(doc, fresh: images) }
    }
    #endif
}
