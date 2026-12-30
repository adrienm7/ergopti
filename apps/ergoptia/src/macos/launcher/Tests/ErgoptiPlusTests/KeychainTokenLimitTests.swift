// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/KeychainTokenLimitTests.swift

// ==============================================================================
// MODULE: Keychain Token Limit Tests
// DESCRIPTION:
// The words, exit statuses and sizes the Lua driver relies on when it hands a
// token to the launcher, and the answers of the Keychain that are not a success.
// ==============================================================================

import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class KeychainTokenLimitTests: XCTestCase {
	/// A Keychain that gives one answer to everything.
	private struct Answering: KeychainTokenStoring {
		var status = errSecSuccess
		var secret: Data?
		func write(account: String, secret: Data) -> OSStatus { status }
		func read(account: String) -> (OSStatus, Data?) { (status, secret) }
		func delete(account: String) -> OSStatus { status }
	}

	private func run(_ mode: String, _ account: String = "a", input: Data? = nil, store: Answering = Answering(),
					 writes: Bool = true) -> Int32 {
		KeychainTokenWorker.run(
			arguments: ["launcher", "--keychain-token-" + mode, account], input: input, store: store,
			writeOutput: { _ in writes })
	}

	func testTheThreeModesAreHandledAndNoOther() {
		for mode in ["write", "read", "delete"] {
			XCTAssertTrue(KeychainTokenWorker.handles(arguments: ["launcher", "--keychain-token-" + mode]))
		}
		for other in [[], ["launcher"], ["launcher", ""], ["launcher", "--other", "--keychain-token-read"]] {
			XCTAssertFalse(KeychainTokenWorker.handles(arguments: other))
		}
	}

	func testAnAccountIsABoundedNameWithoutAZeroByte() {
		XCTAssertEqual(run("delete", String(repeating: "a", count: 1_024)), 0)
		for account in ["", "a\0b", String(repeating: "a", count: 1_025)] {
			XCTAssertEqual(run("delete", account), 64)
		}
		XCTAssertEqual(run("delete", "a\u{1}b"), 0, "only the byte that ends a C string is refused")
	}

	func testATokenIsNeverEmptyNorLargerThanItsLimit() {
		XCTAssertEqual(run("write", input: Data(repeating: 1, count: 65_536)), 0)
		for input in [Data(), Data(repeating: 1, count: 65_537)] { XCTAssertEqual(run("write", input: input), 65) }
	}

	func testAReadGivesOnlyATokenTheKeychainConfirmed() {
		let secret = Data("s".utf8)
		XCTAssertEqual(run("read", store: Answering(secret: secret)), 0)
		XCTAssertEqual(run("read", store: Answering(secret: secret), writes: false), 74)
		XCTAssertEqual(run("read", store: Answering(status: errSecItemNotFound)), 69)
		XCTAssertEqual(run("read", store: Answering(status: errSecItemNotFound - 1, secret: secret)), 70)
		XCTAssertEqual(run("read", store: Answering(secret: Data())), 70)
		XCTAssertEqual(run("read", store: Answering()), 70)
	}

	func testADeletionFailsOnlyWhenTheTokenMayStillBeThere() {
		XCTAssertEqual(run("delete", store: Answering()), 0)
		XCTAssertEqual(run("delete", store: Answering(status: errSecItemNotFound)), 0)
		XCTAssertEqual(run("delete", store: Answering(status: errSecItemNotFound - 1)), 70)
		XCTAssertEqual(run("write", input: Data([1]), store: Answering(status: errSecItemNotFound)), 70)
	}

	/// The driver finds the tokens of earlier versions under this service.
	func testTheServiceNameNeverChanges() {
		XCTAssertEqual(kKeychainTokenService, "org.ergopti.llm-api-token")
	}
}
