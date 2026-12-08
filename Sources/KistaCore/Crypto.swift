import CommonCrypto
import CryptoKit
import Foundation

public enum CryptoError: Error, LocalizedError {
  case badFormat, kdf
  public var errorDescription: String? {
    self == .badFormat ? "not a Kista backup file" : "could not derive a key from the password"
  }
}

public enum Crypto {
  /// AES-256-GCM; the output carries the nonce and the tag.
  public static func seal(_ data: Data, key: SymmetricKey) throws -> Data {
    try AES.GCM.seal(data, using: key).combined! // combined is only nil for non-standard nonce sizes
  }

  public static func open(_ data: Data, key: SymmetricKey) throws -> Data {
    try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key)
  }

  // Backup: "KISTA1" + salt(16) + AES-GCM with key = PBKDF2-SHA256(password, salt).
  static let magic = Data("KISTA1".utf8)
  public static let iterations: UInt32 = 600_000 // OWASP recommendation for PBKDF2-SHA256

  public static func backup(_ data: Data, password: String) throws -> Data {
    let salt = SymmetricKey(size: .init(bitCount: 128)).withUnsafeBytes { Data($0) }
    return magic + salt + (try seal(data, key: deriveKey(password, salt: salt)))
  }

  /// Wrong password or tampered file → throws (the GCM tag does not match).
  public static func restore(_ blob: Data, password: String) throws -> Data {
    let blob = Data(blob) // zero-based indices
    guard blob.count > magic.count + 16, blob.prefix(magic.count) == magic else { throw CryptoError.badFormat }
    let salt = blob.subdata(in: magic.count..<magic.count + 16)
    return try open(blob.subdata(in: magic.count + 16..<blob.count), key: deriveKey(password, salt: salt))
  }

  static func deriveKey(_ password: String, salt: Data) throws -> SymmetricKey {
    var out = [UInt8](repeating: 0, count: 32)
    let status = salt.withUnsafeBytes { s in
      CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count,
                           s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                           CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations, &out, out.count)
    }
    guard status == kCCSuccess else { throw CryptoError.kdf }
    return SymmetricKey(data: out)
  }
}
