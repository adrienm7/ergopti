// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeConsoleChildSignalTests.swift

// ==============================================================================
// MODULE: Owned Runtime Console Child Signal Tests
// DESCRIPTION:
// A caller that ignores the end of its children hands that on. The Console's owner
// takes it back before it prepares the Console: the system would otherwise collect
// it by itself, and its owner would wait for its end for ever.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeConsoleChildSignalTests: XCTestCase {
	private typealias Console = OwnedRuntimeUserConsoleOwner

	func testTheConsolesEndCanBeReadThoughTheCallerIgnoresItsChildren() throws {
		let fixture = try OwnedRuntimeInstalledPeerFixture()
		defer { XCTAssertNoThrow(try fixture.remove()) }
		var configuration = Console.Configuration(), session = Console.Session(), program = Console.Program()
		let root = fixture.launcher.parent.path
		configuration.acquire = { OpaquePointer(bitPattern: 0x10) }
		configuration.route = { _ in (getpid(), 501, root) }
		configuration.capture = { _ in true }
		configuration.current = { _ in true }
		configuration.release = { _ in true }
		session.leader = { true }
		session.users = { (501, 501) }
		session.console = { ("someone", 501) }
		session.account = { ($0, "someone", "/home/someone") }
		// No Console is started: its owner is asked what it would have been started with.
		let asked = DispatchSemaphore(value: 0)
		var seen: Int32 = -1
		program.prepare = { _, _, _ in seen = ergopti_owned_child_reaping_observe(); asked.signal(); return (ENOEXEC, nil) }
		try fixture.recognize(.console)
		let peer = try XCTUnwrap(fixture.acquire())
		let console = try XCTUnwrap(Console.acquire(peer: peer, configuration: configuration, session: session, program: program))
		let former = Darwin.signal(SIGCHLD, SIG_IGN)
		defer { _ = Darwin.signal(SIGCHLD, former) }
		XCTAssertTrue(console.requestStart())
		XCTAssertEqual(asked.wait(timeout: .now() + 20), .success)
		XCTAssertEqual(seen, 1)
		let deadline = Date(timeIntervalSinceNow: 20)
		while !console.retired() && Date() < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertTrue(console.retired())
		peer.requestRetirement()
		XCTAssertTrue(peer.retired())
	}
}
#endif
