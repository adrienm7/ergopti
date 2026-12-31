// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageListenerFaultTests.swift

// ==============================================================================
// MODULE: Suspended Image Listener Fault Tests
// DESCRIPTION:
// The guardian of a local engine when its channel cannot be opened, and while it
// waits for a folder that is no longer its own.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageListenerFaultTests: XCTestCase {
	private static let shared = "/tmp"
	private var scene: SuspendedImageGuardianScene!
	private var before: Set<String> = []

	/// The folders made for the word, in the shared temporary folder.
	private func folders() -> Set<String> {
		let names = (try? FileManager.default.contentsOfDirectory(atPath: Self.shared)) ?? []
		return Set(names.filter { $0.contains("-listener-") && !$0.contains("native") }.map { Self.shared + "/" + $0 })
	}
	private var made: [String] { folders().subtracting(before).sorted() }

	override func setUpWithError() throws {
		before = folders()
		scene = try SuspendedImageGuardianScene()
		scene.request["listener_event"] = true
	}
	override func tearDownWithError() throws {
		for folder in made {
			XCTAssertEqual(chmod(folder, 0o700), 0, folder)
			unlink(folder + "/notice")
			XCTAssertEqual(rmdir(folder), 0, folder)
		}
		try scene.remove()
	}

	/// However few files it may open, it says that it refuses and why, until it has enough of them to start.
	func testAGuardianShortOfFilesSaysThatItRefuses() throws {
		let program = try OwnedProgramForwardingTests.launcherExecutable().path
		var said: [String] = []
		for files in 7...40 {
			let guardian = try LauncherRoleProcess(["-c", "ulimit -n \(files); exec \"$0\" \"$1\"", program, OwnedSuspendedImageGuardian.flag], at: "/bin/sh")
			defer { guardian.end() }
			guardian.say(try scene.line())
			let first = guardian.next() ?? "nothing with \(files) files"
			said.append(first)
			if first.hasPrefix("V1 IMAGE_READY ") { break }
		}
		XCTAssertEqual(said.last?.hasPrefix("V1 IMAGE_READY "), true)
		XCTAssertEqual(said.filter { $0.hasPrefix("nothing") }, [])
		// Before it gets to its channel, a Mac's own check of the image may lack a file too, and only says « not valid ».
		let channel = try XCTUnwrap(said.firstIndex(of: "V1 REFUSED \(EMFILE)"), "\(said)")
		XCTAssertFalse(said[channel...].contains("V1 REFUSED \(ESTALE)"), "\(said)")
		#if os(Linux)
		XCTAssertFalse(said.contains("V1 REFUSED \(ESTALE)"), "\(said)")
		#endif
	}

	/// A folder that is no longer its own is waited for without working, also once nobody talks to it any more.
	func testTheWaitForItsFolderCostsNothing() throws {
		try scene.addRelay("echo > '\(scene.home.path)/asked'; while [ ! -e '\(scene.home.path)/go' ]; do sleep 0.02; done; \(scene.relayLine); cat > /dev/null")
		let guardian = try scene.start()
		defer { guardian.end() }
		LeaseGuardianFixture.until("the relay runs") { self.scene.exists("asked") }
		XCTAssertEqual(chmod(try XCTUnwrap(made.first), 0o500), 0)
		XCTAssertEqual(unlink(scene.engine), 0)
		try scene.write("", scene.home.path + "/go")
		XCTAssertEqual(guardian.next(), "V1 RELAY 4321 " + scene.token)
		XCTAssertEqual(guardian.next(), "V1 REFUSED \(ENOENT)")
		guardian.hangUp()
		let worked = ProcessorTime.ofChildren { XCTAssertEqual(guardian.exit(), 0) }
		XCTAssertLessThan(worked, LauncherTimings.listenerReleaseGrace.seconds / 2)
	}
}
#endif
