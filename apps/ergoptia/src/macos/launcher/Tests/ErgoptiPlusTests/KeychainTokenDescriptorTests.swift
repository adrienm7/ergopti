// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/KeychainTokenDescriptorTests.swift

// ==============================================================================
// MODULE: Keychain Token Descriptor Tests
// DESCRIPTION:
// The token as it crosses the worker's two descriptors: whole up to its limit,
// refused one byte past it, and given back down to a single byte. The Keychain
// is played.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

private final class HeldToken: KeychainTokenStoring {
	var secret: Data?
	func write(account: String, secret: Data) -> OSStatus { self.secret = secret; return errSecSuccess }
	func read(account: String) -> (OSStatus, Data?) { (errSecSuccess, secret) }
	func delete(account: String) -> OSStatus { errSecSuccess }
}

final class KeychainTokenDescriptorTests: XCTestCase {
	private var folder: URL!
	private let store = HeldToken()

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("token-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func run(_ flag: String, input: Data = Data()) throws -> (status: Int32, output: Data) {
		let source = folder.appendingPathComponent("input"), result = folder.appendingPathComponent("output")
		try input.write(to: source)
		let reading = open(source.path, O_RDONLY), writing = open(result.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
		defer { Darwin.close(reading); Darwin.close(writing) }
		let status = KeychainTokenWorker.run(arguments: ["launcher", flag, "account"], store: store, input: reading, output: writing)
		return (status, try Data(contentsOf: result))
	}

	func testATokenOfTheLargestSizeArrivesWholeAndOneByteMoreIsRefused() throws {
		let largest = Data((0..<65_536).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) })
		XCTAssertEqual(try run(kKeychainTokenWriteFlag, input: largest).status, 0)
		XCTAssertEqual(store.secret, largest)
		store.secret = nil
		XCTAssertEqual(try run(kKeychainTokenWriteFlag, input: largest + Data([1])).status, 65)
		XCTAssertNil(store.secret)
	}

	func testATokenOfOneByteIsGivenBack() throws {
		store.secret = Data([7])
		let read = try run(kKeychainTokenReadFlag)
		XCTAssertEqual(read.status, 0)
		XCTAssertEqual(read.output, Data([7]))
	}
}
