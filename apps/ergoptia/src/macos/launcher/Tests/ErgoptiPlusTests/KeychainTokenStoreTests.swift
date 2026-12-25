// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/KeychainTokenStoreTests.swift

// ==============================================================================
// MODULE: Keychain Token Store Tests
// DESCRIPTION:
// What the launcher asks the Keychain for each token, with recorded answers in
// place of the user's Keychain, and the token's way through the worker's own
// input and output.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class KeychainTokenStoreTests: XCTestCase {
	/// Answers each call from a list, and keeps what it was asked.
	private final class Keychain {
		var asked: [(call: String, query: [CFString: Any], change: [CFString: Any])] = []
		var statuses: [OSStatus] = []
		var found: Any?

		private func answer(_ call: String, _ query: [CFString: Any], _ change: [CFString: Any] = [:]) -> OSStatus {
			asked.append((call, query, change))
			return statuses.removeFirst()
		}

		var store: SystemKeychainTokenStore {
			SystemKeychainTokenStore(calls: KeychainItemCalls(
				update: { self.answer("update", $0, $1) }, add: { self.answer("add", $0) },
				copy: { (self.answer("copy", $0), self.found) }, delete: { self.answer("delete", $0) }))
		}
	}

	private let secret = Data("secret".utf8)

	private func assertNamesTheAccount(_ query: [CFString: Any], line: UInt = #line) {
		XCTAssertEqual(query[kSecClass] as? String, kSecClassGenericPassword as String, line: line)
		XCTAssertEqual(query[kSecAttrService] as? String, kKeychainTokenService, line: line)
		XCTAssertEqual(query[kSecAttrAccount] as? String, "account", line: line)
	}

	func testAWriteUpdatesTheTokenAndAddsItOnlyWhenItIsAbsent() {
		let refused = errSecItemNotFound - 1
		let cases: [([OSStatus], [String], OSStatus)] = [
			([errSecSuccess], ["update"], errSecSuccess),
			([refused], ["update"], refused),
			([errSecItemNotFound, errSecSuccess], ["update", "add"], errSecSuccess),
			([errSecItemNotFound, refused], ["update", "add"], refused),
			([errSecItemNotFound, errSecDuplicateItem, errSecSuccess], ["update", "add", "update"], errSecSuccess),
			([errSecItemNotFound, errSecDuplicateItem, refused], ["update", "add", "update"], refused),
		]
		for (statuses, calls, expected) in cases {
			let keychain = Keychain()
			keychain.statuses = statuses
			XCTAssertEqual(keychain.store.write(account: "account", secret: secret), expected, "\(statuses)")
			XCTAssertEqual(keychain.asked.map(\.call), calls)
			for asked in keychain.asked {
				assertNamesTheAccount(asked.query)
				let holder = asked.call == "add" ? asked.query : asked.change
				XCTAssertEqual(holder[kSecValueData] as? Data, secret)
				XCTAssertEqual(asked.query[kSecValueData] == nil, asked.call == "update", "an update never searches by the token")
			}
		}
	}

	func testAReadAsksForTheBytesOfOneToken() {
		let keychain = Keychain()
		(keychain.statuses, keychain.found) = ([errSecSuccess], secret)
		let (status, found) = keychain.store.read(account: "account")
		XCTAssertEqual(status, errSecSuccess)
		XCTAssertEqual(found, secret)
		assertNamesTheAccount(keychain.asked[0].query)
		XCTAssertEqual(keychain.asked[0].query[kSecReturnData] as? Bool, true)
		XCTAssertEqual(keychain.asked[0].query[kSecMatchLimit] as? String, kSecMatchLimitOne as String)
	}

	func testAReadThatIsNotASuccessGivesNoToken() {
		let keychain = Keychain()
		(keychain.statuses, keychain.found) = ([errSecItemNotFound, errSecSuccess], secret)
		var answer = keychain.store.read(account: "account")
		XCTAssertEqual(answer.0, errSecItemNotFound)
		XCTAssertNil(answer.1)
		keychain.found = "a text"
		answer = keychain.store.read(account: "account")
		XCTAssertEqual(answer.0, errSecDecode)
		XCTAssertNil(answer.1)
	}

	func testADeletionNamesTheAccountOnly() {
		let keychain = Keychain()
		keychain.statuses = [errSecItemNotFound]
		XCTAssertEqual(keychain.store.delete(account: "account"), errSecItemNotFound)
		assertNamesTheAccount(keychain.asked[0].query)
		XCTAssertEqual(keychain.asked[0].query.count, 3)
	}

	// MARK: - The worker's input and output

	/// Runs the worker with a file as its input, and gives its status and output.
	private func run(_ mode: String, input: Data, _ keychain: Keychain) throws -> (Int32, Data) {
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent("token-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		defer { try? FileManager.default.removeItem(at: folder) }
		try input.write(to: folder.appendingPathComponent("in"))
		let reading = Darwin.open(folder.path + "/in", O_RDONLY)
		let writing = Darwin.open(folder.path + "/out", O_WRONLY | O_CREAT, 0o600)
		defer { Darwin.close(reading); Darwin.close(writing) }
		let status = KeychainTokenWorker.run(arguments: ["launcher", "--keychain-token-" + mode, "account"],
			store: keychain.store, input: reading, output: writing)
		return (status, try Data(contentsOf: folder.appendingPathComponent("out")))
	}

	func testATokenReachesTheKeychainWholeOrNotAtAll() throws {
		for size in [1, 4_096, 4_097, 65_536] {
			let keychain = Keychain(), token = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 / 7) })
			keychain.statuses = [errSecSuccess]
			let (status, output) = try run("write", input: token, keychain)
			XCTAssertEqual(status, 0)
			XCTAssertEqual(keychain.asked[0].change[kSecValueData] as? Data, token, "\(size) bytes")
			XCTAssertEqual(output, Data(), "a token written is never repeated")
		}
		for size in [0, 65_537, 200_000] {
			let keychain = Keychain()
			XCTAssertEqual(try run("write", input: Data(repeating: 1, count: size), keychain).0, 65)
			XCTAssertEqual(keychain.asked.count, 0, "\(size) bytes")
		}
	}

	/// A token sent in several parts, as a pipe delivers it, is joined.
	func testATokenArrivingInPartsIsReadToItsEnd() throws {
		let keychain = Keychain(), pipe = Pipe()
		keychain.statuses = [errSecSuccess]
		Thread.detachNewThread {
			for part in ["first ", "second ", "third"] {
				pipe.fileHandleForWriting.write(Data(part.utf8))
				usleep(LauncherTimings.testPoll.microseconds)
			}
			try? pipe.fileHandleForWriting.close()
		}
		XCTAssertEqual(KeychainTokenWorker.run(arguments: ["launcher", "--keychain-token-write", "account"],
			store: keychain.store, input: pipe.fileHandleForReading.fileDescriptor), 0)
		XCTAssertEqual(keychain.asked[0].change[kSecValueData] as? Data, Data("first second third".utf8))
	}

	func testAReadGivesTheTokenAloneAndLeavesTheInput() throws {
		let keychain = Keychain()
		(keychain.statuses, keychain.found) = ([errSecSuccess], secret)
		let (status, output) = try run("read", input: Data("ignored".utf8), keychain)
		XCTAssertEqual(status, 0)
		XCTAssertEqual(output, secret)
	}

	func testAnInputOrOutputThatIsClosedFailsWithItsOwnStatus() throws {
		let keychain = Keychain(), closed: Int32 = 1 << 20
		XCTAssertEqual(KeychainTokenWorker.run(arguments: ["launcher", "--keychain-token-write", "account"],
			store: keychain.store, input: closed), 65)
		XCTAssertEqual(keychain.asked.count, 0)
		(keychain.statuses, keychain.found) = ([errSecSuccess], secret)
		XCTAssertEqual(KeychainTokenWorker.run(arguments: ["launcher", "--keychain-token-read", "account"],
			store: keychain.store, output: closed), 74)
		XCTAssertEqual(KeychainTokenWorker.run(arguments: ["launcher"], store: keychain.store, input: closed), 64)
	}
}
