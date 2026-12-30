// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverCustodyTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer Custody Tests
// DESCRIPTION:
// What the helper holds while it looks at the daemon is its own: something else
// under one of its numbers is never closed, a look that still owes something is not
// forgotten, and two threads never look or close at the same time.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverCustodyTests: XCTestCase {
	private typealias Scene = VHIDReportObserverScene
	private typealias Observer = OwnedVirtualHIDDaemonReportObserver
	/// A look while everything is open and the daemon was not answered yet.
	private static let everythingOpen = 40

	private func node(_ descriptor: Int32) -> ino_t? { var value = stat(); return fstat(descriptor, &value) == 0 ? value.st_ino : nil }

	// ===============================
	// ===== What is given back =====
	// ===============================

	/// The rights and one of its numbers are lost at once: it closes the rest, and that one once it is its own again.
	func testSomethingElseUnderItsNumberIsNotClosed() throws {
		let kinds: [(String, (Scene) -> Int32?, Int)] = [
			("the program", { $0.descriptor(of: "App/daemon") }, 1), ("the vendor's folder", { $0.held(mode_t(S_IFDIR)).first }, 1),
			("the socket", { $0.sockets.first }, 2), ("its witness", { $0.sockets.last }, 1),
		]
		for (name, find, left) in kinds {
			try Scene.play { scene in
				var number: Int32 = -1, own: Int32 = -1, other: Int32 = -1
				scene.atLook = { now in
					guard now == Self.everythingOpen else { return }
					scene.afterwards = {
						guard let found = find(scene) else { return XCTFail(name) }
						number = found; own = Darwin.dup(found)
						// Another file of the same volume, or another socket.
						other = name.hasSuffix("socket") || name.hasSuffix("witness") ? Darwin.socket(AF_UNIX, SOCK_STREAM, 0) : Darwin.open(scene.fixture.program.path, O_RDONLY | O_CLOEXEC)
						XCTAssertEqual(Darwin.dup2(other, number), number)
						scene.fixture.users = (501, 501)
					}
				}
				XCTAssertEqual(try scene.look(), "pending authority", name)
				let observer = try XCTUnwrap(scene.observer)
				XCTAssertEqual(node(number), node(other), "\(name): it is not the helper's to close")
				XCTAssertFalse(observer.retired(), name)
				XCTAssertFalse(observer.retire(), name)
				XCTAssertEqual(scene.now().files + scene.now().sockets, left + 2, "\(name): the rest was closed, but for the two of this test")
				XCTAssertEqual(try offMainThread { Scene.word(observer.observe()) }, "pending authority", name)

				XCTAssertEqual(Darwin.dup2(own, number), number)
				Darwin.close(own); Darwin.close(other)
				XCTAssertTrue(observer.retire(), "\(name): its own again")
				XCTAssertTrue(observer.retired(), name)
				XCTAssertEqual(Darwin.fcntl(number, F_GETFD), -1, name)
				XCTAssertEqual(scene.now().files + scene.now().sockets, 0, name)
			}
		}
	}

	/// A file has its number on one volume only: the same number on another is somebody else's.
	func testAFileOfTheSameNumberOnAnotherVolumeIsNotClosed() throws {
		try Scene.play { scene in
			let place = try OtherVolumeFile.sameNumber(as: scene.fixture.vendor.path + "/App/daemon", contents: Data("other".utf8))
			let other = Darwin.open(place, O_RDONLY | O_CLOEXEC)
			XCTAssertEqual(unlink(place), 0)
			var held: Int32 = -1
			scene.atLook = { now in
				guard now == Self.everythingOpen else { return }
				scene.afterwards = {
					guard let found = scene.descriptor(of: "App/daemon") else { return XCTFail("nothing is held") }
					held = found
					XCTAssertEqual(Darwin.dup2(other, found), found)
					scene.fixture.users = (501, 501)
				}
			}
			XCTAssertEqual(try scene.look(), "pending authority")
			XCTAssertNotEqual(Darwin.fcntl(held, F_GETFD), -1, "it is not the helper's to close")
			Darwin.close(other)
		}
	}

	func testAFolderPutBackAsItWasHasStillChanged() throws {
		for name in ["", "App", "rootonly"] {
			try Scene.play { scene in
				let path = scene.fixture.vendor.path + "/" + name, mode: mode_t = name == "rootonly" ? 0o700 : 0o755
				scene.atLook = { now in
					guard now == Self.everythingOpen else { return }
					XCTAssertEqual(chmod(path, 0o500), 0)
					XCTAssertEqual(chmod(path, mode), 0)
				}
				XCTAssertEqual(try scene.look(), "unavailable identity", name)
				XCTAssertEqual(scene.looks, Self.everythingOpen, name)
			}
		}
	}

	/// The helper's own identity is let go with the look, not with the object that remembers the answer.
	func testTheProofOfTheHelperIsLetGoWithTheLook() throws {
		weak var proof: OwnedRuntimePublisherIdentity?
		try Scene.play { scene in
			let installer = scene.fixture.system.installer
			scene.fixture.system.installer = { let found = installer(); proof = found; return found }
			var during = false
			scene.atLook = { if $0 == 1 { during = proof != nil } }
			XCTAssertEqual(try scene.look(), "report")
			XCTAssertTrue(during)
			XCTAssertNotNil(scene.observer)
			XCTAssertNil(proof)
		}
	}

	// ============================
	// ===== One look at once =====
	// ============================

	func testALookAskedForDuringTheLookIsNoSecondOne() throws {
		try Scene.play { scene in
			var inner = ""
			scene.atLook = { if $0 == 10, let observer = scene.observer { inner = Scene.word(observer.observe()) } }
			XCTAssertEqual(try scene.look(), "report")
			XCTAssertEqual(inner, "pending cleanup")
			XCTAssertEqual(scene.looks, 57)
			XCTAssertTrue(scene.observer?.retired() ?? false)
		}
	}

	func testAnotherThreadWaitsForTheLookToEnd() throws {
		let questions: [(String, (Observer) -> String, String)] = [
			("its end", { "\($0.retired())" }, "true"), ("another look", { Scene.word($0.observe()) }, "report"), ("closing", { "\($0.retire())" }, "true"),
		]
		for (name, ask, expected) in questions {
			try Scene.play { scene in
				let answered = DispatchSemaphore(value: 0)
				var answer = "", early = true
				scene.atLook = { now in
					guard now == 10, let observer = scene.observer else { return }
					Thread.detachNewThread { answer = ask(observer); answered.signal() }
					early = answered.wait(timeout: .now() + .milliseconds(100)) == .success
				}
				XCTAssertEqual(try scene.look(), "report", name)
				XCTAssertFalse(early, "\(name) is not answered in the middle of the look")
				XCTAssertEqual(answered.wait(timeout: .now() + 5), .success, name)
				XCTAssertEqual(answer, expected, name)
			}
		}
	}

	// ============================
	// ===== Who is remembered =====
	// ============================

	/// Nobody holds a look that was not closed: it is kept, with what it owes, until it is.
	func testALookThatIsNotClosedIsNotForgotten() throws {
		try Scene.play { scene in
			scene.fixture.users = (501, 501)
			weak var first: Observer?, second: Observer?
			try offMainThread { [system = scene.fixture.system] in
				first = Observer.acquire(in: system); second = Observer.acquire(in: system)
			}
			XCTAssertNotNil(first); XCTAssertNotNil(second)
			XCTAssertEqual(first?.retire(), true)
			XCTAssertNil(first, "it owes nothing")
			XCTAssertNotNil(second, "the end of another is not its own")
			XCTAssertEqual(second?.retire(), true)
			XCTAssertNil(second)
		}
	}

	/// Four threads start each round together, so that they reach the list of open looks at the same instant.
	func testManyLooksAtOnceAreEachRememberedThenAllLetGo() throws {
		final class Weak { weak var observer: Observer?; init(_ observer: Observer) { self.observer = observer } }
		var system = OwnedVHDReportSystem()
		system.surroundings.users = { (501, 501) }
		let crowd = 4, rounds = 40, each = 40, turn = NSLock(), over = DispatchSemaphore(value: 0)
		system.arguments = { [] }
		var arrived = 0, forgotten = 0, seen: [Weak] = []
		/// Waits, without sleeping, until every thread is here.
		func meet() {
			turn.lock(); arrived += 1; let goal = (arrived + crowd - 1) / crowd * crowd; turn.unlock()
			while true { turn.lock(); let now = arrived; turn.unlock(); if now >= goal { return } }
		}
		for _ in 0..<crowd {
			// Threads of their own: a pool may run fewer at once than must meet.
			Thread.detachNewThread { [system] in
				for _ in 0..<rounds {
					meet()
					let looks = (0..<each).map { _ in Weak(Observer.acquire(in: system)) }
					meet()
					// Nobody else holds them: only the list does.
					let closed = looks.filter { $0.observer?.retire() == true }.count
					turn.lock(); seen += looks; forgotten += each - closed; turn.unlock()
				}
				over.signal()
			}
		}
		for _ in 0..<crowd { over.wait() }
		XCTAssertEqual(forgotten, 0)
		XCTAssertEqual(seen.count, crowd * rounds * each)
		XCTAssertEqual(seen.filter { $0.observer != nil }.count, 0, "a closed look is kept by nobody")
	}

	// ======================
	// ===== The start =====
	// ======================

	/// What was wrong when the look was asked for is not looked at again, even when it is right by then.
	func testAWrongStartAsksNothingLater() throws {
		let starts: [(String, (Scene) -> Void, (Scene) -> Void, String)] = [
			("the user", { $0.fixture.users = (501, 501) }, { $0.fixture.users = (0, 0) }, "unavailable authority"),
			("the clock", { scene in
				let clock = scene.fixture.system.clock
				var asked = 0
				scene.fixture.system.clock = { asked += 1; return clock().map { asked == 2 ? $0 + 3_000_000_000 : $0 } }
			}, { _ in }, "unavailable deadline"),
		]
		for (name, wrong, right, expected) in starts {
			try Scene.play { scene in
				var questions = 0
				let users = scene.fixture.system.surroundings.users
				scene.fixture.system.surroundings.users = { questions += 1; return users() }
				wrong(scene)
				let observer = try offMainThread { [system = scene.fixture.system] in Observer.acquire(in: system) }
				right(scene)
				questions = 0
				XCTAssertEqual(try offMainThread { Scene.word(observer.observe()) }, expected, name)
				XCTAssertEqual(questions, 0, name)
				XCTAssertTrue(observer.retired(), name)
			}
		}
	}

	func testALookAskedForOnTheMainThreadStaysRefusedElsewhere() throws {
		try Scene.play { scene in
			let observer = Observer.acquire(in: scene.fixture.system)
			XCTAssertEqual(try offMainThread { Scene.word(observer.observe()) }, "unavailable authority")
			XCTAssertEqual(scene.now().peers, 0)
		}
	}

	func testTheHelpersOwnProofIsAskedAtEveryLook() throws {
		for number in [1, 2, 9, 27, 40, 52] {
			try Scene.play { scene in
				scene.atLook = { if $0 == number { scene.fixture.publisherUsers = (502, 502) } }
				XCTAssertEqual(try scene.look(), "unavailable authority", "\(number)")
				XCTAssertEqual(scene.looks, number, "\(number)")
			}
		}
	}
}
#endif
