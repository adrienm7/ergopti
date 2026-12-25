// Sources/ErgoptiPlus/KeychainTokenWorker.swift

// ==============================================================================
// MODULE: Keychain Token Worker
// DESCRIPTION:
// Provides three headless modes in the signed ErgoptiPlus executable for
// generic-password write, read, and delete operations. Secret bytes cross only
// stdin/stdout; command-line arguments contain an opaque account identifier.
// ==============================================================================

import Darwin
import Foundation
import Security

let kKeychainTokenWriteFlag = "--keychain-token-write"
let kKeychainTokenReadFlag = "--keychain-token-read"
let kKeychainTokenDeleteFlag = "--keychain-token-delete"
let kKeychainTokenService = "org.ergopti.llm-api-token"

private let kMaximumKeychainTokenBytes = 65_536
private let kMaximumKeychainAccountBytes = 1_024

enum KeychainTokenWorkerExit: Int32 {
	case success = 0
	case invalidArguments = 64
	case inputFailure = 65
	// A read of an item the Keychain does not hold: a restored entry whose key
	// was deleted with it, which the driver then asks for again.
	case itemNotFound = 69
	case keychainFailure = 70
	case outputFailure = 74
}

enum KeychainTokenInvocation: Equatable {
	case write(account: String)
	case read(account: String)
	case delete(account: String)

	static func parse(arguments: [String]) -> KeychainTokenInvocation? {
		guard arguments.count == 3 else { return nil }
		let account = arguments[2]
		guard !account.isEmpty,
			account.utf8.count <= kMaximumKeychainAccountBytes,
			!account.utf8.contains(0)
		else { return nil }
		switch arguments[1] {
		case kKeychainTokenWriteFlag:
			return .write(account: account)
		case kKeychainTokenReadFlag:
			return .read(account: account)
		case kKeychainTokenDeleteFlag:
			return .delete(account: account)
		default:
			return nil
		}
	}
}

protocol KeychainTokenStoring {
	func write(account: String, secret: Data) -> OSStatus
	func read(account: String) -> (OSStatus, Data?)
	func delete(account: String) -> OSStatus
}

/// The four Keychain calls of the store, passed in so its decisions are judged without a Keychain.
struct KeychainItemCalls {
	var update: ([CFString: Any], [CFString: Any]) -> OSStatus
	var add: ([CFString: Any]) -> OSStatus
	var copy: ([CFString: Any]) -> (OSStatus, Any?)
	var delete: ([CFString: Any]) -> OSStatus

	static let system = KeychainItemCalls(
		update: { SecItemUpdate($0 as CFDictionary, $1 as CFDictionary) },
		add: { SecItemAdd($0 as CFDictionary, nil) },
		copy: { query in
			var result: CFTypeRef?
			let status = SecItemCopyMatching(query as CFDictionary, &result)
			return (status, result)
		},
		delete: { SecItemDelete($0 as CFDictionary) }
	)
}

struct SystemKeychainTokenStore: KeychainTokenStoring {
	var calls = KeychainItemCalls.system

	private func query(account: String) -> [CFString: Any] {
		return [
			kSecClass: kSecClassGenericPassword,
			kSecAttrService: kKeychainTokenService,
			kSecAttrAccount: account,
		]
	}

	func write(account: String, secret: Data) -> OSStatus {
		let match = query(account: account)
		let update: [CFString: Any] = [kSecValueData: secret]
		let updateStatus = calls.update(match, update)
		if updateStatus != errSecItemNotFound { return updateStatus }

		var add = match
		add[kSecValueData] = secret
		let addStatus = calls.add(add)
		// Another exact helper may have won the add race after our lookup.
		return addStatus == errSecDuplicateItem ? calls.update(match, update) : addStatus
	}

	func read(account: String) -> (OSStatus, Data?) {
		var match = query(account: account)
		match[kSecReturnData] = true
		match[kSecMatchLimit] = kSecMatchLimitOne
		let (status, result) = calls.copy(match)
		guard status == errSecSuccess else { return (status, nil) }
		guard let secret = result as? Data else { return (errSecDecode, nil) }
		return (errSecSuccess, secret)
	}

	func delete(account: String) -> OSStatus {
		return calls.delete(query(account: account))
	}
}

enum KeychainTokenWorker {
	static func handles(arguments: [String]) -> Bool {
		guard arguments.count > 1 else { return false }
		return arguments[1] == kKeychainTokenWriteFlag
			|| arguments[1] == kKeychainTokenReadFlag
			|| arguments[1] == kKeychainTokenDeleteFlag
	}

	/// The worker's process: the token crosses the two given descriptors only.
	static func run(
		arguments: [String],
		store: KeychainTokenStoring = SystemKeychainTokenStore(),
		input: Int32 = STDIN_FILENO,
		output: Int32 = STDOUT_FILENO
	) -> Int32 {
		var secret: Data?
		if case .write = KeychainTokenInvocation.parse(arguments: arguments) {
			secret = readBoundedInput(input)
		}
		return run(arguments: arguments, input: secret, store: store) { writeOutput($0, to: output) }
	}

	/// Testable operation boundary. The input is supplied separately from argv so
	/// a regression that places a secret in process arguments cannot hide here.
	static func run(
		arguments: [String],
		input: Data?,
		store: KeychainTokenStoring,
		writeOutput: (Data) -> Bool
	) -> Int32 {
		guard let invocation = KeychainTokenInvocation.parse(arguments: arguments) else {
			return KeychainTokenWorkerExit.invalidArguments.rawValue
		}
		return execute(
			invocation: invocation,
			input: input,
			store: store,
			writeOutput: writeOutput
		)
	}

	private static func execute(
		invocation: KeychainTokenInvocation,
		input: Data?,
		store: KeychainTokenStoring,
		writeOutput: (Data) -> Bool
	) -> Int32 {
		switch invocation {
		case .write(let account):
			guard let secret = input,
				!secret.isEmpty,
				secret.count <= kMaximumKeychainTokenBytes
			else { return KeychainTokenWorkerExit.inputFailure.rawValue }
			return store.write(account: account, secret: secret) == errSecSuccess
				? KeychainTokenWorkerExit.success.rawValue
				: KeychainTokenWorkerExit.keychainFailure.rawValue

		case .read(let account):
			let (status, secret) = store.read(account: account)
			if status == errSecItemNotFound { return KeychainTokenWorkerExit.itemNotFound.rawValue }
			guard status == errSecSuccess, let secret, !secret.isEmpty else {
				return KeychainTokenWorkerExit.keychainFailure.rawValue
			}
			return writeOutput(secret)
				? KeychainTokenWorkerExit.success.rawValue
				: KeychainTokenWorkerExit.outputFailure.rawValue

		case .delete(let account):
			let status = store.delete(account: account)
			return status == errSecSuccess || status == errSecItemNotFound
				? KeychainTokenWorkerExit.success.rawValue
				: KeychainTokenWorkerExit.keychainFailure.rawValue
		}
	}

	/// The whole input, or nil when it cannot be read or passes the token's limit.
	private static func readBoundedInput(_ descriptor: Int32) -> Data? {
		var result = Data()
		var buffer = [UInt8](repeating: 0, count: 4_096)
		while true {
			let count = Darwin.read(descriptor, &buffer, buffer.count)
			if count == 0 { return result }
			if count < 0 && errno == EINTR { continue }
			guard count > 0 else { return nil }
			if result.count + count > kMaximumKeychainTokenBytes { return nil }
			result.append(contentsOf: buffer[0..<count])
		}
	}

	private static func writeOutput(_ data: Data, to descriptor: Int32) -> Bool {
		return data.withUnsafeBytes { rawBuffer in
			var offset = 0
			while offset < rawBuffer.count {
				let written = Darwin.write(
					descriptor,
					rawBuffer.baseAddress?.advanced(by: offset),
					rawBuffer.count - offset
				)
				if written < 0 && errno == EINTR { continue }
				guard written > 0 else { return false }
				offset += written
			}
			return true
		}
	}
}
