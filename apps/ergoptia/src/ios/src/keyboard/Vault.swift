// apps/ergoptia/src/ios/src/keyboard/Vault.swift

import CryptoKit
import Foundation
import Security

/// What the private copies and the phrases typed often are written with: a key of this device alone, which no backup holds
/// and which only opens while the device is unlocked. Without it nothing is written.
enum Vault {
	/// iOS gave no key: what is private is not kept rather than written in clear.
	struct NoKey: Error {}

	private static let account = "copies"
	private static let bits = SymmetricKeySize.bits256

	private static var place: [CFString: Any] {
		[kSecClass: kSecClassGenericPassword, kSecAttrService: Bundle.main.bundleIdentifier ?? account, kSecAttrAccount: account]
	}

	/// The key, made the first time; nil when iOS gives none.
	private static let key: SymmetricKey? = {
		var found: CFTypeRef?
		if SecItemCopyMatching(place.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess, let data = found as? Data {
			return SymmetricKey(data: data)
		}
		let key = SymmetricKey(size: bits)
		let data = key.withUnsafeBytes { Data($0) }
		let item = place.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 }
		let status = SecItemAdd(item as CFDictionary, nil)
		if status != errSecSuccess { Store.log.error("no key for the private copies: \(status)") }
		return status == errSecSuccess ? key : nil
	}()

	static func closed(_ data: Data) throws -> Data {
		guard let key else { throw NoKey() }
		return try ChaChaPoly.seal(data, using: key).combined
	}

	/// A print of a text, which only this device can make and which gives nothing of the text back. Its key comes from the
	/// other one, as one key has one use.
	static func print(_ data: Data) throws -> Data {
		guard let key else { throw NoKey() }
		let own = HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("phrases".utf8), outputByteCount: bits.bitCount / 8)
		return Data(HMAC<SHA256>.authenticationCode(for: data, using: own))
	}

	/// What was closed, or nil when the key is another one: it can be read no more.
	static func opened(_ data: Data) -> Data? {
		guard let key, let box = try? ChaChaPoly.SealedBox(combined: data) else { return nil }
		return try? ChaChaPoly.open(box, using: key)
	}
}
