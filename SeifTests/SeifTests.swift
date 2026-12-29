import XCTest
@testable import Seif

@MainActor final class SeifTests: XCTestCase {
    private var dir: URL!
    override func setUp() async throws { dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    private let password = "верная лошадь"

    func testVaultLifecycle() async throws {
        let keys = MemoryKeys(), safe = Safe(dir: dir, keys: keys)
        XCTAssertEqual(safe.phase, .new)
        try await safe.create(password: password)
        var doc = Doc(type: .id); doc[.number] = "AB7654321"; doc[.person] = "Иван Секретов"
        let saved = try safe.save(doc, fresh: [0: Samples.card("Проба", .systemPink)])
        XCTAssertNotNil(safe.image(saved.sides[0]))

        // на диске нет открытых данных
        let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)!.compactMap { $0 as? URL }.filter { !$0.hasDirectoryPath }
        XCTAssertGreaterThanOrEqual(files.count, 3)
        for f in files { let raw = try Data(contentsOf: f); for s in ["AB7654321", "Секретов", password, "JFIF"] { XCTAssertNil(raw.range(of: Data(s.utf8)), "\(s) виден в \(f.lastPathComponent)") } }

        // новый запуск: закрыт, чужой пароль не подходит, свой и Face ID открывают
        let again = Safe(dir: dir, keys: keys)
        XCTAssertEqual(again.phase, .locked); XCTAssertTrue(again.docs.isEmpty); XCTAssertNil(again.image(saved.sides[0]))
        do { try await again.unlock(password: "не тот пароль"); XCTFail("открылся чужим паролем") } catch {}
        try await again.unlock(password: password)
        XCTAssertEqual(again.docs.first?[.number], "AB7654321"); XCTAssertNotNil(again.image(saved.sides[0]))
        again.lock(); XCTAssertEqual(again.phase, .locked); XCTAssertTrue(again.docs.isEmpty)
        try await again.unlockWithFace(); XCTAssertEqual(again.docs.count, 1)

        // смена пароля
        try await again.changePassword(from: password, to: "другая длинная фраза"); again.lock()
        do { try await again.unlock(password: password); XCTFail("старый пароль ещё работает") } catch {}
        try await again.unlock(password: "другая длинная фраза"); XCTAssertEqual(again.docs.count, 1)

        // удаление документа забирает и снимок
        again.delete(again.docs[0]); XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("imgs").path).count, 0)
        again.wipe(); XCTAssertEqual(again.phase, .new)
    }
    func testPauseAfterFiveMistakes() async throws {
        let safe = Safe(dir: dir, keys: MemoryKeys()); try await safe.create(password: password); safe.lock()
        for _ in 0..<5 { try? await safe.unlock(password: "мимо мимо") }
        do { try await safe.unlock(password: password); XCTFail("паузы нет") } catch SafeError.wait(let s) { XCTAssertTrue((20...30).contains(s)) }
    }
    func testBackupRoundTrip() async throws {
        let safe = Safe(dir: dir, keys: MemoryKeys()); try await safe.create(password: password)
        var doc = Doc(type: .licence); doc[.number] = "7AB 123"; try safe.save(doc, fresh: [0: Samples.card("Проба", .systemOrange), 1: Samples.back(.systemOrange)])
        XCTAssertTrue(safe.needsBackup)
        let data = try safe.backupData(); safe.backupSaved(); XCTAssertFalse(safe.needsBackup)
        let other = Safe(dir: dir.appendingPathComponent("other"), keys: MemoryKeys()), backup = try Safe.readBackup(data)
        do { try await other.restore(backup, password: "не тот пароль"); XCTFail("копия открылась чужим паролем") } catch {}
        XCTAssertEqual(other.phase, .new)
        try await other.restore(backup, password: password)
        XCTAssertEqual(other.docs.first?[.number], "7AB 123"); XCTAssertNotNil(other.image(other.docs[0].sides[1]))
        try await other.restore(backup, password: password); XCTAssertEqual(other.docs.count, 1, "повторное восстановление не плодит копии")
    }
    func testWebBackupOpens() async throws {
        let url = try XCTUnwrap(Bundle(for: SeifTests.self).url(forResource: "web-copy", withExtension: "json"))
        let safe = Safe(dir: dir, keys: MemoryKeys())
        try await safe.restore(Safe.readBackup(Data(contentsOf: url)), password: password)
        XCTAssertEqual(safe.docs.first?[.number], "AB7654321"); XCTAssertEqual(safe.docs.first?[.until], "2031-05-20"); XCTAssertNotNil(safe.image(safe.docs[0].sides[0]))
    }
    func testDamagedFilesAreRejected() {
        XCTAssertThrowsError(try Safe.readBackup(Data("{}".utf8)))
        let key = Crypto.passwordKey("а", salt: Data([1]), iterations: 1000), box = try! Crypto.seal(Data("тайна".utf8), key: key, aad: "doc:1")
        XCTAssertThrowsError(try Crypto.open(box, key: key, aad: "doc:2"), "запись нельзя переставить на чужое место")
        var broken = box; broken.ct[broken.ct.startIndex] ^= 1; XCTAssertThrowsError(try Crypto.open(broken, key: key, aad: "doc:1"))
    }
    /// Известный пример PBKDF2-HMAC-SHA256: password / salt / 4096
    func testKnownPBKDF2() { XCTAssertEqual(Crypto.passwordKey("password", salt: Data("salt".utf8), iterations: 4096).withUnsafeBytes { Data($0) }.map { String(format: "%02x", $0) }.joined(), "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a") }

    // Образцы из стандарта ICAO 9303
    func testPassportZone() {
        let m = MRZ.parse(["P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<", "L898902C36UTO7408122F1204159ZE184226B<<<<<10"])
        XCTAssertEqual(m, MRZ(number: "L898902C3", until: "2012-04-15", personal: "ZE184226B", person: "Anna Maria Eriksson"))
    }
    func testCardZone() {
        let m = MRZ.parse(["лишняя строка", "I<UTOD231458907<<<<<<<<<<<<<<<", "7408122F1204159UTO<<<<<<<<<<<6", "ERIKSSON<<ANNA<MARIA<<<<<<<<<<"])
        XCTAssertEqual(m?.number, "D23145890"); XCTAssertEqual(m?.until, "2012-04-15"); XCTAssertEqual(m?.person, "Anna Maria Eriksson")
    }
    func testZoneFixesConfusedLetters() { XCTAssertEqual(MRZ.parse(["P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<", "L8989O2C36UTO74O8122F12O4159ZE184226B<<<<<10"])?.number, "L898902C3") }
    func testZoneRejectsWrongDigits() { XCTAssertNil(MRZ.parse(["P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<", "L898902C36UTO7408122F1304159ZE184226B<<<<<10"])) }
    func testSampleZone() { XCTAssertEqual(MRZ.parse(Samples.zone), MRZ(number: "AB1234567", until: "2035-05-20", personal: "7010170A001PB6", person: "Anna Primerova")) }

    func testExpiryNotes() {
        let now = Day.iso.date(from: "2026-12-29")!
        XCTAssertEqual(Day.warning("2027-01-01", from: now), "ещё 3 дня"); XCTAssertEqual(Day.warning("2027-01-19", from: now), "ещё 21 день"); XCTAssertEqual(Day.warning("2027-01-09", from: now), "ещё 11 дней")
        XCTAssertEqual(Day.warning("2026-12-28", from: now), "срок истёк"); XCTAssertEqual(Day.warning("2026-12-29", from: now), "последний день"); XCTAssertNil(Day.warning("2027-06-01", from: now)); XCTAssertNil(Day.warning("", from: now))
    }
    func testReadsTextFromPicture() async throws {
        let found = await Reader.read(Samples.back(.systemPink))
        if found.text.isEmpty { throw XCTSkip("в этом симуляторе распознавание недоступно") }
        XCTAssertEqual(found.mrz?.number, "AB1234567"); XCTAssertEqual(found.mrz?.until, "2035-05-20")
    }
}
