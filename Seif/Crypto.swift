import CommonCrypto
import CryptoKit
import Foundation

enum SafeError: LocalizedError {
    case badPassword, wait(Int), broken, notBackup, noFace, noImage
    var errorDescription: String? {
        switch self {
        case .badPassword: return "Пароль не подошёл."
        case .wait(let s): return "Слишком много ошибок. Подождите \(s) с."
        case .broken: return "Запись повреждена."
        case .notBackup: return "Это не копия сейфа или файл повреждён."
        case .noFace: return "Face ID не сработал. Введите пароль."
        case .noImage: return "Не получилось открыть снимок."
        }
    }
}

/// Зашифрованный кусок данных. `ct` вместе с 16-байтной меткой подлинности в конце.
struct Box: Codable, Equatable { var iv: Data; var ct: Data }

/// Только системная криптография: AES-256-GCM и PBKDF2-SHA256.
enum Crypto {
    static let iterations = 600_000

    static func random(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        precondition(SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess)
        return Data(bytes)
    }
    static func newID() -> String { random(12).map { String(format: "%02x", $0) }.joined() }

    static func passwordKey(_ password: String, salt: Data, iterations: Int) -> SymmetricKey {
        let pass = Array(password.precomposedStringWithCompatibilityMapping.utf8), saltBytes = [UInt8](salt)
        var out = [UInt8](repeating: 0, count: 32)
        let status = pass.withUnsafeBufferPointer { p in
            p.withMemoryRebound(to: CChar.self) {
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), $0.baseAddress, pass.count, saltBytes, saltBytes.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations), &out, out.count)
            }
        }
        precondition(status == kCCSuccess)
        return SymmetricKey(data: out)
    }

    /// `aad` привязывает шифротекст к месту: записи нельзя незаметно поменять местами.
    static func seal(_ data: Data, key: SymmetricKey, aad: String = "") throws -> Box {
        let iv = random(12)
        let sealed = try AES.GCM.seal(data, using: key, nonce: AES.GCM.Nonce(data: iv), authenticating: Data(aad.utf8))
        return Box(iv: iv, ct: sealed.ciphertext + sealed.tag)
    }
    static func open(_ box: Box, key: SymmetricKey, aad: String = "") throws -> Data {
        guard box.ct.count >= 16 else { throw SafeError.broken }
        let sealed = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: box.iv), ciphertext: box.ct.dropLast(16), tag: box.ct.suffix(16))
        return try AES.GCM.open(sealed, using: key, authenticating: Data(aad.utf8))
    }
    static func wrap(_ master: SymmetricKey, with key: SymmetricKey) throws -> Box { try seal(master.withUnsafeBytes { Data($0) }, key: key) }
    static func unwrap(_ box: Box, with key: SymmetricKey) throws -> SymmetricKey {
        let raw = try open(box, key: key)
        guard raw.count == 32 else { throw SafeError.broken }
        return SymmetricKey(data: raw)
    }
}
