// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeFixtureCode.swift

// ==============================================================================
// MODULE: Owned Runtime Fixture Code
// DESCRIPTION:
// The code objects by which the fixtures name their programs. Each one is this
// very process, and only which object it is tells the programs apart. They are
// made once for the whole run: on a Mac each keeps the running program open for
// as long as it lives, and some owners under test are never let go on purpose.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

enum OwnedRuntimeFixtureCode: CaseIterable {
	/// The program that runs, and those it asks Security about.
	case principal, core, installed, launcher, daemon, helper, helperArm, helperIntel

	private static let lock = NSLock()
	private nonisolated(unsafe) static var known: [Self: (running: SecCode, file: SecStaticCode)] = [:]

	/// The code object of this name, and that of its file.
	func objects() throws -> (running: SecCode, file: SecStaticCode) {
		Self.lock.lock()
		defer { Self.lock.unlock() }
		if let made = Self.known[self] { return made }
		var code: SecCode?, file: SecStaticCode?
		let attributes = [kSecGuestAttributePid as String: NSNumber(value: getpid())] as CFDictionary
		XCTAssertEqual(SecCodeCopyGuestWithAttributes(nil, attributes, [], &code), errSecSuccess)
		let running = try XCTUnwrap(code)
		XCTAssertEqual(SecCodeCopyStaticCode(running, [], &file), errSecSuccess)
		let made = (running, try XCTUnwrap(file))
		Self.known[self] = made
		return made
	}

	/// Makes them all again, in a copy of the process they describe: at once, before a test changes what the system says.
	static func renew() throws {
		lock.withLock { known = [:] }
		for name in allCases { _ = try name.objects() }
	}

	/// What Security answers when a program asks for its own code.
	static func answer() -> (OSStatus, SecCode?) {
		guard let own = try? principal.objects() else { return (errSecCSStaticCodeNotFound, nil) }
		return (errSecSuccess, own.running)
	}
	/// What it answers when that program asks for the file of its code; any other code has none here.
	static func file(of code: SecCode) -> (OSStatus, SecStaticCode?) {
		guard let own = try? principal.objects(), code === own.running else { return (errSecCSStaticCodeNotFound, nil) }
		return (errSecSuccess, own.file)
	}
}
