// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportHelperEndTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Helper End Tests
// DESCRIPTION:
// What happens at the edges of the helper's work: a request that comes too late, a
// launcher that leaves or is replaced while the daemon is silent, a right that
// cannot be given back. No report then looks good, and nothing is waited for.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportHelperEndTests: XCTestCase {
	private typealias Worker = OwnedVirtualHIDDaemonReportWorker
	private typealias Observer = OwnedVirtualHIDDaemonReportObserver
	private typealias Root = OwnedVirtualHIDDaemonReportRequestChannel.Root
	private var fixture: VHIDReportFixture!
	private var before: Set<Int32> = []
	private let refused: [UInt8] = [1, 1, 2, 0, 0, 0, 0, 0], unknown: [UInt8] = [1, 1, 3, 0, 0, 0, 0, 0]

	override func setUpWithError() throws { before = openDescriptors(); try begin() }
	override func tearDownWithError() throws { try end() }
	private func begin() throws { fixture = try VHIDReportFixture(); try fixture.openMeeting() }
	private func renew() throws { try end(); try begin() }
	private func end() throws { try fixture.remove(); fixture = nil; VHIDReportFixture.close(since: before) }

	private func run(launcher: @escaping (VHIDReportEnd) throws -> Void, daemon: ((VHIDReportEnd) throws -> Void)? = nil) throws -> Int32 {
		let ends = DispatchGroup(), meeting = try XCTUnwrap(fixture.meeting)
		let waiting = try daemon.map { _ in try fixture.startDaemon() }
		DispatchQueue.global().async(group: ends) { do { try launcher(try meeting.accept()) } catch {} }
		if let waiting, let daemon { DispatchQueue.global().async(group: ends) { do { try daemon(try waiting.accept()) } catch {} } }
		let status = Worker.run(arguments: ["helper", VHIDReportFixture.role], in: fixture.system)
		waiting?.finish(); meeting.finish()
		ends.wait()
		return status
	}
	/// The folder itself: a removal under way has already lost the program while the rest is still there.
	private var stageIsThere: Bool { FileManager.default.fileExists(atPath: fixture.stage.path) }
	private func met() throws -> (Root, VHIDReportEnd) {
		let root = try offMainThread { [system = fixture.system] in Root.acquire(in: system) }
		return (root, try XCTUnwrap(fixture.meeting).accept())
	}
	/// The sockets this process opened since then, but for these.
	private func sockets(since opened: Set<Int32>, without others: [Int32]) -> [Int32] {
		openDescriptors().subtracting(opened).subtracting(others).filter {
			var value = stat(); return fstat($0, &value) == 0 && value.st_mode & mode_t(S_IFMT) == mode_t(S_IFSOCK)
		}.sorted()
	}

	// ===============================
	// ===== The launcher's word =====
	// ===============================

	func testARequestThatComesTooLateIsNotHeard() throws {
		let (root, end) = try met()
		XCTAssertNil(root.receiveRequest())
		fixture.wait(seconds: 3)
		end.send(fixture.word(1))
		XCTAssertNil(root.receiveRequest())
		XCTAssertFalse(root.current(), "the meeting is over")
	}

	func testARequestCutByTimeEndsTheMeeting() throws {
		let (root, end) = try met()
		end.send(fixture.word(1).prefix(20))
		XCTAssertNil(root.receiveRequest())
		XCTAssertTrue(root.current())
		let limit = try XCTUnwrap(OwnedVirtualHIDDaemonReportClock.now())
		while OwnedVirtualHIDDaemonReportClock.remains(limit) { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertNil(root.receiveRequest())
		XCTAssertFalse(root.current())
	}

	func testAnAnswerNobodyCanHearEndsTheMeeting() throws {
		let (root, end) = try met()
		end.send(fixture.word(1))
		XCTAssertNotNil(root.receiveRequest())
		#if os(Linux)
		// The meeting still stands, and only what is said fails.
		XCTAssertEqual(shutdown(end.descriptor, SHUT_RD), 0)
		#else
		// A Mac says nothing to who writes to an end that only stopped reading.
		end.close()
		#endif
		XCTAssertFalse(root.send(observation: .unavailable(.stopped)))
		XCTAssertFalse(root.current())
	}

	func testAWithdrawnRequestIsNotGivenAReport() throws {
		let waiting = try fixture.startDaemon(), ends = DispatchGroup()
		DispatchQueue.global().async(group: ends) {
			guard let end = try? waiting.accept() else { return XCTFail("nobody came") }
			end.send(VHIDReportFixture.status([1, 1, 1, 1, 1])); _ = end.receive(14)
		}
		let observation = try offMainThread { [system = fixture.system] in Observer.acquire(in: system).observe() }
		waiting.finish(); ends.wait()
		guard case .historical = observation else { return XCTFail("no report to send") }
		let (root, end) = try met()
		end.send(fixture.word(2))
		XCTAssertNotNil(root.receiveRequest())
		XCTAssertFalse(root.send(observation: observation))
		XCTAssertNotNil(root.retire())
		XCTAssertEqual(end.receive(1), Data(), "nothing was said")
	}

	func testEachOfItsFilesThatCannotBeClosedKeepsTheRequestOwed() throws {
		var publisher: Set<Int32> = []
		var count = 0, index = 0
		repeat {
			let installer = fixture.system.installer
			fixture.system.installer = {
				let opened = openDescriptors(), found = installer()
				publisher = openDescriptors().subtracting(opened)
				return found
			}
			let opened = openDescriptors()
			let (root, end) = try met()
			let own = openDescriptors().subtracting(opened).subtracting(publisher).subtracting([end.descriptor]).sorted()
			count = own.count
			XCTAssertEqual(Darwin.close(own[index]), 0)
			XCTAssertNil(root.retire(), "\(index) of \(count)")
			XCTAssertFalse(root.retired(), "\(index) of \(count)")
			index += 1
			try renew()
		} while index < count
		XCTAssertGreaterThanOrEqual(count, 3, "the folder, the socket and its witness")
	}

	// =================================
	// ===== While it is at work =====
	// =================================

	/// Time stands still, so that only what the launcher does can end the look at a silent daemon.
	private func assertLeftAtOnce(_ name: String, status: Int32, line: UInt = #line, after change: @escaping (VHIDReportEnd) -> Void) throws {
		fixture.system.clock = { 1 }
		fixture.system.patience = .seconds(4)
		let asked = DispatchSemaphore(value: 0), started = ProcessInfo.processInfo.systemUptime
		let ended = try run(launcher: { end in
			end.send(self.fixture.word(1)); asked.wait(); change(end); _ = end.receive(65)
		}) { end in asked.signal(); XCTAssertEqual(end.receive(1), Data(), name, line: line) }
		XCTAssertEqual(ended, status, name, line: line)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 3, name, line: line)
	}

	func testASilentDaemonIsLeftAsSoonAsTheLauncherWithdraws() throws {
		try assertLeftAtOnce("withdrawn", status: 77) { $0.send(self.fixture.word(2)) }
	}

	func testASilentDaemonIsLeftAsSoonAsTheLauncherIsAnother() throws {
		try assertLeftAtOnce("replaced", status: 75) { _ in self.fixture.launcherSigner = Data("another".utf8) }
	}

	func testAHelperOutOfPatienceLeavesTheDaemonAtOnce() throws {
		fixture.system.clock = { 1 }
		fixture.system.patience = .milliseconds(300)
		var waited = 10.0
		XCTAssertEqual(try run(launcher: { $0.send(self.fixture.word(1)); _ = $0.receive(1) }) { end in
			let started = ProcessInfo.processInfo.systemUptime
			XCTAssertEqual(end.receive(1), Data())
			waited = ProcessInfo.processInfo.systemUptime - started
		}, 75)
		XCTAssertLessThan(waited, 3)
		LeaseGuardianFixture.until("the late work removes its stage") { !self.stageIsThere }
	}

	/// The patience may run out while the helper is still proving who it is: the daemon is then not asked at all.
	func testAHelperThatRanOutOfPatienceAsksNothingLater() throws {
		let installer = fixture.system.installer
		var proofs = 0
		fixture.system.installer = {
			proofs += 1
			if proofs == 3 { for _ in 0..<100 { usleep(LauncherTimings.testFastPoll.microseconds) } }
			return installer()
		}
		fixture.system.patience = .milliseconds(100)
		let waiting = try fixture.startDaemon()
		var reached = false
		let listening = DispatchGroup()
		DispatchQueue.global().async(group: listening) { reached = (try? waiting.accept()) != nil }
		XCTAssertEqual(try run(launcher: { $0.send(self.fixture.word(1)); _ = $0.receive(65) }), 75)
		LeaseGuardianFixture.until("the late work removes its stage") { !self.stageIsThere }
		waiting.finish(); listening.wait()
		XCTAssertEqual(proofs, 3)
		XCTAssertFalse(reached)
	}

	/// The launcher is lost between the capture of the stage and the look at the daemon.
	func testALauncherLostAfterTheCaptureLeavesTheDaemonAlone() throws {
		// A first run counts the questions about rights asked before the publisher is proven for the daemon.
		func work(losingAt lost: Int?) throws -> (status: Int32, asked: Int, reached: Bool, heard: Data) {
			var proofs = 0, questions = 0, asked = 0, reached = false, heard = Data()
			let users = fixture.system.surroundings.users, installer = fixture.system.installer
			fixture.system.installer = { [unowned self] in
				proofs += 1
				// The third proof is for the daemon: the launcher is found again, so that a report would be heard.
				if proofs == 3 { asked = questions; fixture.launcherSigner = fixture.signer }
				return installer()
			}
			fixture.system.surroundings.users = { [unowned self] in
				if proofs == 2 {
					questions += 1
					if questions == lost { fixture.launcherSigner = Data("another".utf8) }
				}
				return users()
			}
			let waiting = try fixture.startDaemon(), ends = DispatchGroup()
			DispatchQueue.global().async(group: ends) {
				guard let end = try? waiting.accept() else { return }
				reached = true; end.send(VHIDReportFixture.status([1, 1, 1, 1, 1])); _ = end.receive(14)
			}
			let status = try run(launcher: { $0.send(self.fixture.word(1)); heard = $0.receive(65) })
			waiting.finish(); ends.wait()
			return (status, asked, reached, heard)
		}
		let whole = try work(losingAt: nil)
		XCTAssertEqual(whole.status, 0)
		XCTAssertTrue(whole.reached)
		try renew()
		// The last question before the daemon's publisher is the observer's own; the one before it ends the capture.
		let result = try work(losingAt: whole.asked - 1)
		XCTAssertEqual(result.status, 75)
		XCTAssertFalse(result.reached)
		XCTAssertEqual(result.heard, Data())
		XCTAssertFalse(stageIsThere, "the stage was held before the loss, and is removed")
	}

	func testWithoutAClockForItsOwnWaitTheHelperLeavesAtOnce() throws {
		let clock = fixture.system.clock
		var asked = 0
		// The meeting asks the time twice: for the connection, then for the request's wait.
		fixture.system.clock = { asked += 1; return asked == 3 ? nil : clock() }
		let opened = openDescriptors()
		var end: VHIDReportEnd?
		XCTAssertEqual(try run(launcher: { end = $0; _ = $0.receive(1) }), 75)
		XCTAssertTrue(stageIsThere)
		end?.close()
		XCTAssertEqual(openDescriptors().subtracting(opened), [], "the meeting place was left")
	}

	func testAStageThatChangedWhileTheDaemonWasAskedEndsAsUnknown() throws {
		let status = try run(launcher: { $0.send(self.fixture.word(1)); _ = $0.receive(65) }) { end in
			try self.fixture.write("", to: self.fixture.helper.appendingPathComponent("Contents/Resources/new"))
			end.send(VHIDReportFixture.status([1, 1, 0, 1, 1])); _ = end.receive(14)
		}
		XCTAssertEqual(status, 75)
		XCTAssertTrue(stageIsThere)
	}

	/// A socket to the daemon that cannot be closed is a debt, said as such to the launcher.
	func testAnEndStillOwedToTheDaemonIsSaidAsUnknown() throws {
		var heard = Data()
		let opened = openDescriptors()
		var launcher: Int32 = -1
		let status = try run(launcher: { end in launcher = end.descriptor; end.send(self.fixture.word(1)); heard = end.receive(65) }) { end in
			end.send(VHIDReportFixture.heartbeat.prefix(3))
			for _ in 0..<20 { usleep(LauncherTimings.testFastPoll.microseconds) }
			// The last socket opened is the witness of the one to the daemon.
			if let last = self.sockets(since: opened, without: [end.descriptor, launcher]).last { _ = Darwin.close(last) }
			_ = Darwin.write(end.descriptor, [UInt8(1), 0], 2)
			XCTAssertEqual(end.receive(1), Data())
		}
		XCTAssertEqual(heard, fixture.frame(unknown))
		XCTAssertEqual(status, 75)
	}
}
#endif
