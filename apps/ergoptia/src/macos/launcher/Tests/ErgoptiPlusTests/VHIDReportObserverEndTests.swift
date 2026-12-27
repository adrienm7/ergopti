// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverEndTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer End Tests
// DESCRIPTION:
// The last moments of a look at the daemon: a stop, a lost second or a right that
// cannot be given back still takes the report away; a file that took the number of
// one of the look's own is never closed.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverEndTests: XCTestCase {
	private typealias Observer = OwnedVirtualHIDDaemonReportObserver
	private var fixture: VHIDReportFixture!
	private var before: Set<Int32> = []

	override func setUpWithError() throws { before = openDescriptors(); fixture = try VHIDReportFixture() }
	override func tearDownWithError() throws { try fixture.remove(); fixture = nil; VHIDReportFixture.close(since: before) }

	private func word(_ observation: Observer.Observation) -> String {
		switch observation {
		case .historical: return "report"
		case .unavailable(let failure): return "unavailable \(failure)"
		case .cleanupPending(let failure): return "pending \(failure)"
		}
	}
	private func observer() throws -> Observer { try offMainThread { [system = fixture.system] in Observer.acquire(in: system) } }
	private func look(_ observer: Observer) throws -> String { try offMainThread { [unowned self] in word(observer.observe()) } }

	/// One look whose daemon answers. Once the answer was acknowledged, the time is asked five more times; this
	/// does something at one of them.
	private func lookWhoseTimeQuestion(_ number: Int, afterTheAcknowledgment change: @escaping (Observer) -> Void) throws -> (answer: String, observer: Observer) {
		var daemon: Int32 = -1, questions = 0, observed: Observer?
		let clock = fixture.system.clock
		fixture.system.clock = {
			var item = pollfd(fd: daemon, events: Int16(POLLIN), revents: 0)
			if daemon >= 0, poll(&item, 1, 0) > 0, item.revents & Int16(POLLIN) != 0 {
				questions += 1
				if questions == number, let observed { change(observed) }
			}
			return clock()
		}
		let waiting = try fixture.startDaemon(), ends = DispatchGroup(), done = DispatchSemaphore(value: 0)
		DispatchQueue.global().async(group: ends) {
			guard let end = try? waiting.accept() else { return XCTFail("nobody came") }
			daemon = end.descriptor
			end.send(VHIDReportFixture.status([1, 1, 0, 1, 1]))
			done.wait()
		}
		let observer = try observer()
		observed = observer
		let answer = try look(observer)
		daemon = -1
		done.signal(); waiting.finish(); ends.wait(); waiting.close()
		XCTAssertGreaterThanOrEqual(questions, number)
		return (answer, observer)
	}

	func testALookLeftAloneGivesItsReport() throws {
		XCTAssertEqual(try lookWhoseTimeQuestion(5) { _ in }.answer, "report")
	}

	func testAStopAtTheLastLookTakesTheReportAway() throws {
		XCTAssertEqual(try lookWhoseTimeQuestion(4) { $0.stop() }.answer, "unavailable transport", "nothing is said of the daemon's answer")
	}

	func testTimeThatRunsOutWhileClosingTakesTheReportAway() throws {
		XCTAssertEqual(try lookWhoseTimeQuestion(5) { _ in self.fixture.wait(seconds: 3) }.answer, "unavailable deadline")
	}

	func testAPublisherThatCannotBeClosedLeavesTheLookOwed() throws {
		var publisher: Set<Int32> = []
		let installer = fixture.system.installer, program = fixture.program.path
		fixture.system.installer = {
			var value = stat()
			XCTAssertEqual(lstat(program, &value), 0)
			func held() -> Set<Int32> { openDescriptors().filter { var other = stat(); return fstat($0, &other) == 0 && other.st_ino == value.st_ino } }
			let opened = held(), found = installer()
			publisher = held().subtracting(opened)
			return found
		}
		let result = try lookWhoseTimeQuestion(4) { _ in publisher.forEach { _ = Darwin.close($0) } }
		XCTAssertEqual(publisher.count, 1)
		XCTAssertEqual(result.answer, "pending cleanup")
		XCTAssertFalse(result.observer.retired())
		XCTAssertFalse(result.observer.retire())
	}

	/// What the look opened, found while the daemon holds it waiting.
	private func lookWhileItWaits(_ change: @escaping (_ opened: [Int32]) -> Void) throws -> (answer: String, observer: Observer) {
		let waiting = try fixture.startDaemon(), ends = DispatchGroup(), opened = openDescriptors()
		DispatchQueue.global().async(group: ends) {
			guard let end = try? waiting.accept() else { return XCTFail("nobody came") }
			end.send(VHIDReportFixture.heartbeat.prefix(3))
			for _ in 0..<20 { usleep(LauncherTimings.testFastPoll.microseconds) }
			change(openDescriptors().subtracting(opened).subtracting([end.descriptor]).sorted())
			_ = Darwin.write(end.descriptor, [UInt8(1), 0], 2)
			XCTAssertEqual(end.receive(1), Data())
		}
		let observer = try observer()
		let answer = try look(observer)
		waiting.finish(); ends.wait(); waiting.close()
		XCTAssertEqual(unlink(fixture.socketPath), 0)
		return (answer, observer)
	}
	private func isSocket(_ descriptor: Int32) -> Bool {
		var value = stat(); return fstat(descriptor, &value) == 0 && value.st_mode & mode_t(S_IFMT) == mode_t(S_IFSOCK)
	}

	func testNeitherTheSocketNorItsWitnessIsForgotten() throws {
		for (name, index) in [("the socket", 0), ("its witness", 1)] {
			var found = 0
			let result = try lookWhileItWaits { opened in
				let sockets = opened.filter(self.isSocket)
				found = sockets.count
				if sockets.count == 2 { _ = Darwin.close(sockets[index]) }
			}
			XCTAssertEqual(found, 2, name)
			XCTAssertTrue(result.answer.hasPrefix("pending"), "\(name): \(result.answer)")
			XCTAssertFalse(result.observer.retired(), name)
			XCTAssertFalse(result.observer.retire(), name)
		}
	}

	func testAFileThatTookTheNumberOfOneOfTheLooksIsNotClosed() throws {
		let other = open(fixture.program.path, O_RDONLY | O_CLOEXEC)
		var taken: Int32 = -1
		let result = try lookWhileItWaits { opened in
			let size = off_t(String(repeating: "daemon ", count: 20_000).utf8.count)
			guard let file = opened.first(where: { var value = stat(); return fstat($0, &value) == 0 && value.st_size == size }) else { return }
			taken = file
			XCTAssertEqual(dup2(other, file), file)
		}
		XCTAssertGreaterThanOrEqual(taken, 0)
		XCTAssertNotEqual(fcntl(taken, F_GETFD), -1, "it is not the look's to close")
		XCTAssertTrue(result.answer.hasPrefix("pending"), result.answer)
		Darwin.close(other)
	}

	func testASocketPathMustBeExact() throws {
		let waiting = try fixture.startDaemon()
		defer { waiting.close() }
		for (endpoint, expected) in [("/./rootonly/d.sock", "unavailable transport"), ("rootonly/d.sock", "unavailable transport")] {
			fixture.system.vendor.endpoint = endpoint
			XCTAssertEqual(try look(try observer()), expected, endpoint)
		}
	}

	/// A socket address holds only so many bytes: the longest path that fits reaches its daemon.
	func testTheLongestPathThatFitsAnAddressIsUsed() throws {
		let room = MemoryLayout.size(ofValue: sockaddr_un().sun_path)
		let length = room - 1 - fixture.vendor.path.utf8.count - "//d.sock".utf8.count
		let name = String(repeating: "x", count: length), path = fixture.vendor.path + "/" + name + "/d.sock"
		XCTAssertEqual(path.utf8.count, room - 1)
		try fixture.write("", to: fixture.vendor.appendingPathComponent(name + "/keep"))
		fixture.system.vendor.endpoint = "/" + name + "/d.sock"
		fixture.peer = { var found = $0; found.pid = getppid(); return found }
		let waiting = try VHIDReportEnd.listen(path), ends = DispatchGroup()
		DispatchQueue.global().async(group: ends) {
			guard let end = try? waiting.accept() else { return }
			end.send(VHIDReportFixture.status([1, 1, 0, 1, 1])); _ = end.receive(14)
		}
		XCTAssertEqual(try look(try observer()), "report")
		waiting.finish(); ends.wait()
	}
}
#endif
