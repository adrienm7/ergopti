// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverQueueTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer Queue Tests
// DESCRIPTION:
// Others already wait at the daemon's socket. Some systems then ask the helper to
// come back, others refuse it. It waits once, asks how its connection ended, and
// goes on only with a connection that is really there.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverQueueTests: XCTestCase {
	private typealias Scene = VHIDReportObserverScene
	/// The look after the helper asked for its connection, and the one that ends just before it waits.
	private static let asked = 35, beforeWaiting = 36

	private func connect(_ descriptor: Int32, to path: String) -> Int32 {
		var address = VHIDReportEnd.address(path)
		address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
		return withUnsafePointer(to: &address) {
			$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
		}
	}
	/// Fills the daemon's queue: who waits there, and whether the system asks the next one to come back.
	private func crowd(_ scene: Scene) -> (waiting: [VHIDReportEnd], comeBack: Bool) {
		var others: [VHIDReportEnd] = []
		while others.count < 100 {
			let other = VHIDReportEnd(Darwin.socket(AF_UNIX, SOCK_STREAM, 0))
			XCTAssertEqual(Darwin.fcntl(other.descriptor, F_SETFL, O_NONBLOCK), 0)
			if connect(other.descriptor, to: scene.fixture.socketPath) != 0 { return (others, errno == EAGAIN || errno == EINPROGRESS) }
			others.append(other)
		}
		XCTFail("a queue without an end")
		return (others, false)
	}
	/// The answer when the queue was full, `change` being done at each look from the first after the request on.
	private func look(_ change: @escaping (Scene, Int, _ makeRoom: () -> Void) -> Void) throws -> (answer: String, scene: (looks: Int, asked: Scene.Sight), comeBack: Bool) {
		try Scene.play { scene in
			let (others, comeBack) = crowd(scene)
			scene.atLook = { now in
				guard now >= Self.asked else { return }
				change(scene, now) {
					for _ in others { if (try? scene.waiting?.accept()) == nil { XCTFail("nobody waits") } }
					if let first = scene.sockets.first { XCTAssertEqual(self.connect(first, to: scene.fixture.socketPath), 0) }
				}
			}
			let answer = try scene.look()
			return (answer, (scene.looks, scene.asked), comeBack)
		}
	}

	func testAConnectionThatSucceedsDuringTheWaitIsUsed() throws {
		let result = try look { _, now, makeRoom in if now == Self.beforeWaiting { makeRoom() } }
		XCTAssertEqual(result.answer, result.comeBack ? "report" : "unavailable transport")
		// Before and after the wait, before and after the question how it ended.
		XCTAssertEqual(result.scene.looks, result.comeBack ? 57 + 4 : Self.asked)
	}

	func testADaemonThatStaysBusyIsLeft() throws {
		let result = try look { _, _, _ in }
		XCTAssertEqual(result.answer, "unavailable transport")
		XCTAssertEqual(result.scene.looks, result.comeBack ? Self.beforeWaiting + 1 : Self.asked, "a socket that is not connected is not asked for more")
		XCTAssertEqual(result.scene.asked.peers, 0)
	}

	/// The connection is made, then broken before the helper asks how it ended.
	func testAConnectionThatBrokeIsNotUsed() throws {
		let result = try look { scene, now, makeRoom in
			if now == Self.beforeWaiting { makeRoom() }
			guard now == Self.beforeWaiting + 2, let first = scene.sockets.first else { return }
			XCTAssertEqual(Darwin.write(first, "a", 1), 1)
			scene.end?.close()
		}
		XCTAssertEqual(result.answer, "unavailable transport")
		XCTAssertEqual(result.scene.looks, result.comeBack ? Self.beforeWaiting + 3 : Self.asked)
		XCTAssertEqual(result.scene.asked.peers, 0, "nobody is asked who it was")
	}

	func testRightsLostAroundTheWaitEndIt() throws {
		for number in Self.asked...(Self.beforeWaiting + 3) {
			let result = try look { scene, now, makeRoom in
				if now == Self.beforeWaiting { makeRoom() }
				if now == number { scene.fixture.users = (501, 501) }
			}
			XCTAssertEqual(result.answer, result.comeBack ? "unavailable authority" : "unavailable transport", "\(number)")
			if result.comeBack { XCTAssertEqual(result.scene.looks, number, "\(number)") }
		}
	}
}
#endif
