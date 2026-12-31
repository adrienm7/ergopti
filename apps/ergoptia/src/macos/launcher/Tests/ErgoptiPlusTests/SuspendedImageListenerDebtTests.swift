// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageListenerDebtTests.swift

// ==============================================================================
// MODULE: Suspended Image Listener Debt Tests
// DESCRIPTION:
// The guardian of the local AI engine makes a folder of its own for the word its
// engine says once it listens. When it can neither use that folder nor prove that
// it is still its own, it refuses the engine, tries for a moment to take the folder
// back, and ends: it does not stay for ever.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageListenerDebtTests: XCTestCase {
	private static let shared = "/tmp"
	private var before: Set<String> = []

	/// The folders made for the word, in the shared temporary folder.
	private func folders() -> Set<String> {
		let names = (try? FileManager.default.contentsOfDirectory(atPath: Self.shared)) ?? []
		return Set(names.filter { $0.contains("-listener-") && !$0.contains("native") }.map { Self.shared + "/" + $0 })
	}
	private var made: [String] { folders().subtracting(before).sorted() }
	override func setUp() { before = folders() }
	override func tearDown() {
		for folder in made {
			XCTAssertEqual(chmod(folder, 0o700), 0, folder)
			unlink(folder + "/notice")
			XCTAssertEqual(rmdir(folder), 0, folder)
		}
	}

	/// A guardian whose engine is gone when it wants to start it, and whose folder changed meanwhile: the sign-in
	/// relay comes between the two, and waits for the test.
	/// - Returns: The guardian, once it refused, and its folder.
	private func refused(_ scene: SuspendedImageGuardianScene, line: UInt = #line) throws -> (LauncherRoleProcess, folder: String) {
		scene.request["listener_event"] = true
		try scene.addRelay("echo > '\(scene.home.path)/asked'; while [ ! -e '\(scene.home.path)/go' ]; do sleep 0.02; done; \(scene.relayLine); cat > /dev/null")
		let guardian = try scene.start()
		LeaseGuardianFixture.until("the relay runs") { scene.exists("asked") }
		let folder = try XCTUnwrap(made.first, line: line)
		XCTAssertEqual(chmod(folder, 0o500), 0, line: line)
		XCTAssertEqual(unlink(scene.engine), 0, line: line)
		try scene.write("", scene.home.path + "/go")
		XCTAssertEqual(guardian.next(), "V1 RELAY 4321 " + scene.token, line: line)
		XCTAssertEqual(guardian.next(), "V1 REFUSED \(ENOENT)", line: line)
		return (guardian, folder)
	}

	func testAFolderThatIsNoLongerItsOwnIsLeftAfterAMoment() throws {
		let scene = try SuspendedImageGuardianScene()
		defer { XCTAssertNoThrow(try scene.remove()) }
		let (guardian, folder) = try refused(scene), since = Date()
		defer { guardian.end() }
		XCTAssertEqual(guardian.exit(), 0)
		XCTAssertGreaterThan(Date().timeIntervalSince(since), LauncherTimings.listenerReleaseGrace.seconds / 2, "it tried again")
		XCTAssertEqual(made, [folder], "nothing proves that it is the guardian's")
	}

	/// What was in the way is gone before the moment is over: nothing is left behind.
	func testAFolderThatIsItsOwnAgainIsTakenBack() throws {
		let scene = try SuspendedImageGuardianScene()
		defer { XCTAssertNoThrow(try scene.remove()) }
		let (guardian, folder) = try refused(scene)
		defer { guardian.end() }
		XCTAssertEqual(chmod(folder, 0o700), 0)
		XCTAssertEqual(guardian.exit(), 0)
		XCTAssertEqual(made, [])
	}

	/// The same at the end of an engine that ran: its end is told, and the folder left behind makes it a failure.
	func testTheEndOfAnEngineIsToldThoughItsFolderIsNoLongerItsOwn() throws {
		let scene = try SuspendedImageGuardianScene()
		defer { XCTAssertNoThrow(try scene.remove()) }
		scene.request["listener_event"] = true
		try scene.serve("echo > '\(scene.home.path)/ran'; exec sleep 60")
		let guardian = try scene.start()
		defer { guardian.end() }
		XCTAssertEqual(guardian.next()?.hasPrefix("V1 IMAGE_READY "), true)
		try scene.release()
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.next(), "V1 ACTIVE")
		LeaseGuardianFixture.until("the engine runs") { scene.exists("ran") }
		let folder = try XCTUnwrap(made.first)
		XCTAssertEqual(chmod(folder, 0o500), 0)
		guardian.say("CANCEL\n")
		let said = guardian.rest().filter { !$0.hasPrefix("V1 PENDING ") }
		XCTAssertEqual(said.dropLast(), ["V1 BOOTSTRAP_CLOSED 0", "V1 OUTGOING_CLOSED 0"])
		XCTAssertEqual(said.last?.hasPrefix("V1 RETIRED "), true)
		XCTAssertEqual(guardian.exit(), 74)
		XCTAssertEqual(made, [folder])
	}
}
#endif
