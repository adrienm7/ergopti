// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportWorkerMomentsTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Worker Moments Tests
// DESCRIPTION:
// The helper listens to the launcher on one thread while it looks at the daemon on
// another. Whatever the launcher does, and whenever its patience ends, it says what
// it knows: a report, that there is none, or that something is still owed.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportWorkerMomentsTests: XCTestCase {
	private typealias Worker = OwnedVirtualHIDDaemonReportWorker
	private var fixture: VHIDReportFixture!
	private var before: Set<Int32> = []
	private let refused: [UInt8] = [1, 1, 2, 0, 0, 0, 0, 0], unknown: [UInt8] = [1, 1, 3, 0, 0, 0, 0, 0]
	private let good = VHIDReportFixture.status([1, 1, 0, 1, 1])
	/// How often the helper proved itself: for the meeting, for its stage, then for the daemon.
	private var proofs = 0
	private var worker: pthread_t?
	/// Asked whenever the launcher's process is looked at once the daemon is: whether that is the listening
	/// thread, and the helper's end of the meeting. False loses the launcher this once.
	private var launcherIsThere: ((_ listening: Bool, _ meeting: Int32) -> Bool)?
	private let guardian = NSLock()

	override func setUpWithError() throws { before = openDescriptors(); try begin() }
	override func tearDownWithError() throws { try end() }
	private func begin() throws {
		fixture = try VHIDReportFixture()
		try fixture.openMeeting()
		proofs = 0; worker = nil; launcherIsThere = nil
		let installer = fixture.system.installer, peer = fixture.system.peer
		fixture.system.installer = { [unowned self] in proofs += 1; if proofs == 3 { worker = pthread_self() }; return installer() }
		fixture.system.peer = { [unowned self] descriptor in
			if let worker, let launcherIsThere, VHIDReportFixture.name(descriptor) == fixture.route,
				!launcherIsThere(pthread_equal(worker, pthread_self()) == 0, descriptor) { return nil }
			return peer(descriptor)
		}
	}
	private func renew() throws { try end(); try begin() }
	private func end() throws { try fixture?.remove(); fixture = nil; VHIDReportFixture.close(since: before) }

	/// Runs the helper; `returned` is called as soon as it gave its status, before the launcher and the daemon are waited for.
	private func run(returned: () -> Void = {}, launcher: @escaping (VHIDReportEnd) throws -> Void, daemon: ((VHIDReportEnd) throws -> Void)? = nil) throws -> Int32 {
		let ends = DispatchGroup(), meeting = try XCTUnwrap(fixture.meeting)
		let waiting = try daemon.map { _ in try fixture.startDaemon() }
		DispatchQueue.global().async(group: ends) { do { try launcher(try meeting.accept()) } catch {} }
		if let waiting, let daemon { DispatchQueue.global().async(group: ends) { do { try daemon(try waiting.accept()) } catch {} } }
		let status = Worker.run(arguments: ["helper", VHIDReportFixture.role], in: fixture.system)
		returned()
		waiting?.finish(); meeting.finish()
		ends.wait()
		return status
	}
	private var stageIsThere: Bool { FileManager.default.fileExists(atPath: fixture.stage.path) }
	/// The helper's sockets to the daemon: they are the ones opened last.
	private func breakTheDaemonsSocket(since opened: Set<Int32>, without others: [Int32]) {
		let sockets = openDescriptors().subtracting(opened).subtracting(others).filter {
			var value = stat(); return fstat($0, &value) == 0 && value.st_mode & mode_t(S_IFMT) == mode_t(S_IFSOCK)
		}
		let own = sockets.filter { VHIDReportFixture.name($0) == fixture.socketPath }.sorted()
		XCTAssertEqual(own.count, 2)
		if let witness = own.last { _ = Darwin.close(witness) }
	}

	// ======================
	// ===== The start =====
	// ======================

	func testSomeoneElseIsRefusedBeforeAnythingIsAsked() {
		var asked = 0
		fixture.system.arguments = { asked += 1; return ["helper", VHIDReportFixture.role] }
		fixture.users = (501, 501)
		XCTAssertEqual(Worker.run(arguments: ["helper", VHIDReportFixture.role], in: fixture.system), 77)
		XCTAssertEqual(asked, 0)
		XCTAssertEqual(proofs, 0)
	}

	/// The launcher is listened to fifty times a second, not without a pause.
	func testTheHelperPausesBetweenTwoLooksForARequest() throws {
		let clock = fixture.system.clock, pauses = 6
		var asked = 0, started = 0.0, spoken = 0.0
		let speak = DispatchSemaphore(value: 0)
		// Each look for the request asks the time twice.
		fixture.system.clock = {
			asked += 1
			if asked == 4 { started = ProcessInfo.processInfo.systemUptime }
			if asked == 4 + 2 * pauses { spoken = ProcessInfo.processInfo.systemUptime; speak.signal() }
			return clock()
		}
		XCTAssertEqual(try run(launcher: { end in speak.wait(); end.send(self.fixture.word(2)); XCTAssertEqual(end.receive(65), self.fixture.frame(self.refused)) }), 77)
		XCTAssertGreaterThanOrEqual(spoken - started, Double(pauses) * 0.020)
	}

	func testTheHelperPausesBetweenTwoLooksForAWithdrawal() throws {
		var questions = 0, started = 0.0, spoken = 0.0
		let speak = DispatchSemaphore(value: 0)
		fixture.system.clock = { 1 }
		launcherIsThere = { listening, _ in
			guard listening else { return true }
			questions += 1
			if questions == 1 { started = ProcessInfo.processInfo.systemUptime }
			// No round asks more than ten times.
			if questions == 100 { spoken = ProcessInfo.processInfo.systemUptime; speak.signal() }
			return true
		}
		XCTAssertEqual(try run(launcher: { $0.send(self.fixture.word(1)); _ = $0.receive(65) }) { end in speak.wait(); end.send(self.good); _ = end.receive(14) }, 0)
		XCTAssertGreaterThanOrEqual(spoken - started, 8 * 0.020)
	}

	/// The meeting place cannot be left: that is owed, even though nobody asked for a report.
	func testAMeetingThatCannotBeLeftIsOwed() throws {
		let opened = openDescriptors()
		XCTAssertEqual(try run(launcher: { end in
			end.send(self.fixture.word(1).prefix(8))
			let own = openDescriptors().subtracting(opened).subtracting([end.descriptor]).filter { VHIDReportFixture.name($0) == self.fixture.route }.sorted()
			XCTAssertFalse(own.isEmpty)
			if let last = own.last { _ = Darwin.close(last) }
			_ = end.receive(1, within: 200)
		}), 75)
		XCTAssertTrue(stageIsThere)
	}

	// ===============================
	// ===== The patience's end =====
	// ===============================

	/// The patience ends while the stage is read: the helper does not even prove itself for the daemon.
	func testAHelperOutOfPatienceBeforeTheDaemonDoesNotBegin() throws {
		let installer = fixture.system.installer, over = DispatchSemaphore(value: 0)
		fixture.system.installer = { [unowned self] in
			let found = installer()
			if proofs == 2 { over.wait() }
			return found
		}
		fixture.system.patience = .seconds(2)
		var heard = Data()
		XCTAssertEqual(try run(returned: { over.signal() }, launcher: { $0.send(self.fixture.word(1)); heard = $0.receive(65) }), 75)
		XCTAssertEqual(heard, fixture.frame(refused))
		XCTAssertEqual(proofs, 2)
		LeaseGuardianFixture.until("the late work removes its stage") { !self.stageIsThere }
	}

	/// The daemon's report is there, but the patience ended before it could be repeated: it is not repeated.
	func testAReportReadyAfterThePatienceIsNotSaid() throws {
		let over = DispatchSemaphore(value: 0)
		var held = false, heard = Data()
		launcherIsThere = { listening, _ in
			if listening && !held { held = true; over.wait() }
			return true
		}
		// Long enough for the daemon to be heard; if this machine is slower, there is no report to repeat either.
		fixture.system.patience = .seconds(2)
		XCTAssertEqual(try run(returned: { over.signal() }, launcher: { $0.send(self.fixture.word(1)); heard = $0.receive(65) }) { end in
			end.send(self.good); _ = end.receive(14)
		}, 75)
		XCTAssertTrue(held)
		XCTAssertEqual(heard, fixture.frame(refused))
		LeaseGuardianFixture.until("the late work removes its stage") { !self.stageIsThere }
	}

	/// The listening thread does not come back: after three seconds the helper leaves everything as it is.
	func testAListenerThatDoesNotEndIsNotWaitedForForever() throws {
		let over = DispatchSemaphore(value: 0), ended = DispatchSemaphore(value: 0)
		// The late listener still asks this fixture afterwards, and nothing tells when it has ended.
		_ = Unmanaged.passRetained(self); _ = Unmanaged.passRetained(fixture)
		var held = false, answered = 0.0, waited = 0.0
		var questions = 0
		launcherIsThere = { listening, _ in
			questions += 1
			if listening && !held { held = true; over.wait() }
			return true
		}
		var heard = Data([1]), tenths = 0, counted: Int?
		XCTAssertEqual(try run(returned: { [unowned self] in
			waited = ProcessInfo.processInfo.systemUptime - answered
			guardian.lock(); counted = tenths; guardian.unlock()
			XCTAssertTrue(self.stageIsThere, "what is not known to be over is not removed")
			over.signal(); ended.signal()
		}, launcher: { $0.send(self.fixture.word(1)); ended.wait(); heard = $0.receive(65, within: 0) }) { end in
			end.send(self.good); _ = end.receive(13); answered = ProcessInfo.processInfo.systemUptime
			// Pauses of a tenth of a second, counted: a busy machine makes them longer, and so fewer.
			for _ in 0..<60 {
				for _ in 0..<5 { usleep(LauncherTimings.vhidReportRequestPoll.microseconds) }
				self.guardian.lock(); tenths += 1; let over = counted != nil; self.guardian.unlock()
				if over { break }
			}
		}, 75)
		XCTAssertLessThan(counted ?? 100, 36)
		XCTAssertGreaterThan(waited, 2.5)
		XCTAssertEqual(heard, Data())
		// It is quiet once it asked nothing during ten of its pauses.
		var before = -1
		while questions != before { before = questions; for _ in 0..<10 { usleep(LauncherTimings.vhidReportRequestPoll.microseconds) } }
	}

	// ==================================
	// ===== What is owed afterwards =====
	// ==================================

	/// The launcher withdraws, or is lost for a moment, while the daemon is looked at. The answer says whether the
	/// helper's own socket was given back.
	func testAWithdrawalSaysWhatIsStillOwed() throws {
		for (name, owed, withdrawn) in [("withdrawn", false, true), ("withdrawn, owed", true, true), ("lost", false, false), ("lost, owed", true, false)] {
			let opened = openDescriptors(), asked = DispatchSemaphore(value: 0)
			var heard = Data(), launcher: Int32 = -1, daemon: Int32 = -1, said = false, done = false, later = 0
			launcherIsThere = { [unowned self] listening, meeting in
				guardian.lock(); defer { guardian.unlock() }
				guard said else { return true }
				if withdrawn {
					// The word was read from the socket, and the listener has not told anybody yet.
					guard listening, VHIDReportObserverScene.pending(meeting) == 0 else { return true }
					later += 1
					guard !done else { return true }
					done = true
					if owed { breakTheDaemonsSocket(since: opened, without: [launcher, daemon]) }
					return true
				}
				if !done { done = true; if owed { breakTheDaemonsSocket(since: opened, without: [launcher, daemon]) } }
				// The working thread is the last to miss the launcher, and finds it again for its answer.
				if !listening { said = false }
				return false
			}
			fixture.system.clock = { 1 }
			let status = try run(launcher: { [unowned self] end in
				launcher = end.descriptor
				end.send(fixture.word(1)); asked.wait()
				// Both at once for the listener, which may read the word before this thread goes on.
				guardian.lock()
				if withdrawn { end.send(fixture.word(2)) }
				said = true
				guardian.unlock()
				heard = end.receive(65)
			}) { end in daemon = end.descriptor; asked.signal(); XCTAssertEqual(end.receive(1), Data(), name) }
			XCTAssertEqual(heard, fixture.frame(owed ? unknown : refused), name)
			XCTAssertEqual(status, owed ? 75 : 77, name)
			XCTAssertFalse(stageIsThere, name)
			// Reading the word ends with one look at the launcher; one that withdrew is not looked at again.
			if withdrawn { XCTAssertEqual(later, 1, name) }
			try renew()
		}
	}
}
#endif
