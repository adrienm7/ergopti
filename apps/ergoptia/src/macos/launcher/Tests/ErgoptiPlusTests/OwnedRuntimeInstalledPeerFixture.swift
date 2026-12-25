// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstalledPeerFixture.swift

// ==============================================================================
// MODULE: Owned Runtime Installed Peer Fixture
// DESCRIPTION:
// An installed runtime on the disk, its lifecycle lock and a real child process
// that the system says runs one of its programs. The files, the lock and the
// process are real; who signed them is the fixture's word.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstalledPeerFixture {
	typealias Peer = OwnedRuntimeInstalledPeerOwner
	let launcher: OwnedRuntimePublisherFixture
	let runtime: URL, locks: URL
	var installation = Peer.Installation()
	/// What Security says of the child: its signing information, its place and its signer.
	var guestFields: [String: Any] = [:], guestPlace: URL?, guestLeaf: Data?
	var guest: SecCode?
	private var guestCode: SecStaticCode?
	private(set) var asked: [String] = []

	init() throws {
		launcher = try OwnedRuntimePublisherFixture()
		runtime = launcher.parent.appendingPathComponent("Runtime")
		locks = launcher.parent.appendingPathComponent("Locks")
		try FileManager.default.createDirectory(at: locks, withIntermediateDirectories: false)
		for image in [Peer.Image.console, .cli] { try write(image) }
		answerWell()
	}
	func remove() throws { try launcher.remove() }

	func write(_ image: Peer.Image, _ text: String = "program") throws {
		let program = image.program(in: runtime)
		try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
		try Data(text.utf8).write(to: program)
		XCTAssertEqual(chmod(program.path, 0o755), 0)
	}
	func answerWell() {
		asked = []
		var here = launcher.surroundings()
		let own = here.system, place = here.path
		here.system.staticCode = { $0 === self.guest ? (errSecSuccess, self.guestCode) : own.staticCode($0) }
		here.system.information = { $0 === self.guestCode ? (errSecSuccess, self.guestFields) : own.information($0) }
		here.path = { $0 === self.guestCode ? self.guestPlace : place($0) }
		here.system.certificate = { fields in
			(fields[kSecCodeInfoIdentifier as String] as? String) == Identifiers.BundleIds.launcher ? own.certificate(fields) : self.guestLeaf
		}
		installation = Peer.Installation(surroundings: here)
		installation.runtime = runtime
		installation.protected = false
		installation.owner = getuid()
		installation.lifecycle = { try? OwnedRuntimeServiceLifecycleLock.fixtureAcquire(parent: self.locks, exclusive: false, create: true) }
		installation.validate = { self.asked.append("\($0.path) \(String(decoding: $1, as: UTF8.self))") }
		installation.guest = { process in self.asked.append("guest \(process)"); return self.guest }
	}
	func acquire() -> Peer? { Peer.acquire(installation) }

	/// From here on, any process asked about is a certified copy of this program.
	func recognize(_ image: Peer.Image) throws {
		var code: SecCode?, file: SecStaticCode?
		let attributes = [kSecGuestAttributePid as String: NSNumber(value: getpid())] as CFDictionary
		XCTAssertEqual(SecCodeCopyGuestWithAttributes(nil, attributes, [], &code), errSecSuccess)
		guest = try XCTUnwrap(code)
		XCTAssertEqual(SecCodeCopyStaticCode(try XCTUnwrap(guest), [], &file), errSecSuccess)
		guestCode = try XCTUnwrap(file)
		guestFields = OwnedRuntimePublisherFixture.fields(image.role.rawValue, program: image.program(in: runtime))
		guestPlace = image.program(in: runtime)
		guestLeaf = launcher.leaf
	}
	/// Security no longer knows the child's file.
	func forgetGuestFile() { guestCode = nil }

	/// A child of the tests that waits, leader of its own group or not.
	static func child(ownGroup: Bool = true) throws -> pid_t {
		var attributes: posix_spawnattr_t?, child: pid_t = 0
		XCTAssertEqual(posix_spawnattr_init(&attributes), 0)
		defer { posix_spawnattr_destroy(&attributes) }
		if ownGroup {
			XCTAssertEqual(posix_spawnattr_setpgroup(&attributes, 0), 0)
			XCTAssertEqual(posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP)), 0)
		}
		var arguments: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sleep"), strdup("60"), nil]
		defer { arguments.forEach { free($0) } }
		var environment: [UnsafeMutablePointer<CChar>?] = [nil]
		XCTAssertEqual(posix_spawn(&child, "/bin/sleep", nil, &attributes, &arguments, &environment), 0)
		guard child > 0 else { throw POSIXError(.ECHILD) }
		return child
	}
	static func end(_ child: pid_t) {
		kill(child, SIGKILL)
		var status: Int32 = 0
		while waitpid(child, &status, 0) < 0 && errno == EINTR {}
	}
}
#endif
