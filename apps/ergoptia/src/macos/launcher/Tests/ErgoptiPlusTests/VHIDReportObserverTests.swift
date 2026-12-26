// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer Tests
// DESCRIPTION:
// One look at the vendor's daemon: a single answer, said again whenever it is
// asked, and every file and socket it opened closed before that answer is given.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverTests: XCTestCase {
	private typealias Observer = OwnedVirtualHIDDaemonReportObserver
	private var fixture: VHIDReportFixture!
	private var files = 0, before: Set<Int32> = []

	override func setUpWithError() throws { before = openDescriptors(); try begin() }
	override func tearDownWithError() throws { try end() }
	private func begin() throws { files = steadyOpenFileCount(); fixture = try VHIDReportFixture() }
	private func renew() throws { try end(); try begin() }
	private func end() throws { try fixture.remove(); fixture = nil; VHIDReportFixture.close(since: before) }

	private func observer() throws -> Observer { try offMainThread { [system = fixture.system] in Observer.acquire(in: system) } }
	/// The answer as one word: the report's five values, or why there is none.
	private func look(_ observer: Observer) throws -> String {
		try offMainThread { Self.word(observer.observe()) }
	}
	private static func word(_ observation: Observer.Observation) -> String {
		switch observation {
		case .historical(let report):
			let values = report.values
			return [values.driverActivated, values.driverConnected, values.driverVersionMismatched, values.virtualHIDKeyboardReady, values.virtualHIDPointingReady]
				.map { $0 ? "1" : "0" }.joined()
		case .unavailable(let failure): return "unavailable \(failure)"
		case .cleanupPending(let failure): return "pending \(failure)"
		}
	}
	private func speaking(_ daemon: @escaping (VHIDReportEnd) throws -> Void, _ body: () throws -> Void) throws {
		let waiting = try fixture.startDaemon(), ends = DispatchGroup()
		DispatchQueue.global().async(group: ends) { do { try daemon(try waiting.accept()) } catch {} }
		defer { waiting.finish(); ends.wait(); waiting.close(); XCTAssertEqual(unlink(fixture.socketPath), 0) }
		try body()
	}
	private func report(_ values: [UInt8]) -> (VHIDReportEnd) -> Void {
		{ end in end.send(VHIDReportFixture.status(values)); _ = end.receive(14) }
	}

	func testOneLookHasOneAnswer() throws {
		try speaking(report([1, 0, 1, 0, 1])) {
			let observer = try observer()
			XCTAssertFalse(observer.retired())
			XCTAssertEqual(try look(observer), "10101")
			XCTAssertTrue(observer.retired())
			XCTAssertEqual(try look(observer), "10101", "said again without a second look")
			XCTAssertTrue(observer.retire())
			XCTAssertEqual(try look(observer), "10101")
		}
		assertOpenFiles(comeBackTo: files, "closed")
	}

	func testEachReasonHasItsOwnWord() throws {
		// The daemon stays until it is left: its own hang-up would be another reason.
		let beats = Data((0..<33).flatMap { _ in VHIDReportFixture.heartbeat })
		let cases: [(String, String, () throws -> Void, (VHIDReportEnd) throws -> Void)] = [
			("not the administrator", "unavailable authority", { self.fixture.users = (501, 501) }, report([1, 1, 1, 1, 1])),
			("other words", "unavailable authority", { self.fixture.system.arguments = { ["helper", "--other"] } }, report([1, 1, 1, 1, 1])),
			("more words", "unavailable authority", { self.fixture.system.arguments = { ["helper", VHIDReportFixture.role, "more"] } }, report([1, 1, 1, 1, 1])),
			("no clock", "unavailable authority", { self.fixture.system.clock = { nil } }, report([1, 1, 1, 1, 1])),
			("no publisher", "pending authority", { self.fixture.system.installer = { nil } }, report([1, 1, 1, 1, 1])),
			("a socket folder others see", "unavailable endpoint", { XCTAssertEqual(chmod(self.fixture.vendor.path + "/rootonly", 0o755), 0) }, report([1, 1, 1, 1, 1])),
			("no such socket", "unavailable endpoint", { self.fixture.system.vendor.endpoint = "/rootonly/other.sock" }, report([1, 1, 1, 1, 1])),
			("no socket", "unavailable endpoint", { self.fixture.system.vendor.endpoint = "/App/daemon" }, report([1, 1, 1, 1, 1])),
			("a socket for all", "unavailable endpoint", { XCTAssertEqual(chmod(self.fixture.socketPath, 0o666), 0) }, report([1, 1, 1, 1, 1])),
			("a changed program", "unavailable signature", { try self.fixture.write(String(repeating: "Daemon ", count: 20_000), to: self.fixture.vendor.appendingPathComponent("App/daemon")) }, report([1, 1, 1, 1, 1])),
			("another signer", "unavailable signature", { self.fixture.daemonStatus = errSecCSReqFailed }, report([1, 1, 1, 1, 1])),
			("another user's daemon", "unavailable identity", { self.fixture.peer = { var found = $0; found.uid += 1; return found } }, report([1, 1, 1, 1, 1])),
			("too many beats", "unavailable protocolFrame", {}, { $0.send(beats); _ = $0.receive(14) }),
			("another word", "unavailable protocolFrame", {}, { $0.send(Data(repeating: 7, count: 24)); _ = $0.receive(14) }),
			("the daemon leaves", "unavailable transport", {}, { $0.close() }),
			("a report cut short", "unavailable transport", {}, { $0.send(VHIDReportFixture.status([1, 1, 1, 1, 1]).dropLast()); $0.close() }),
		]
		for (name, word, change, daemon) in cases {
			try speaking(daemon) {
				try change()
				let observer = try observer()
				XCTAssertEqual(try look(observer), word, name)
				XCTAssertEqual(observer.retired(), !word.hasPrefix("pending"), name)
			}
			assertOpenFiles(comeBackTo: files, name)
			try renew()
		}
	}

	func testAStoppedLookGivesNoReport() throws {
		try speaking({ _ in }) {
			let before = try observer()
			before.stop()
			XCTAssertEqual(try look(before), "unavailable stopped")
			let retired = try observer()
			XCTAssertTrue(retired.retire())
			XCTAssertTrue(retired.retired())
			XCTAssertEqual(try look(retired), "unavailable stopped")
		}
		let asked = DispatchSemaphore(value: 0)
		try speaking({ end in asked.signal(); XCTAssertEqual(end.receive(1), Data()) }) {
			let observer = try observer()
			DispatchQueue.global().async { asked.wait(); observer.stop() }
			XCTAssertEqual(try look(observer), "unavailable stopped")
			XCTAssertTrue(observer.retired())
		}
		assertOpenFiles(comeBackTo: files, "closed")
	}

	func testALateDaemonGivesNoReport() throws {
		try speaking({ end in self.fixture.wait(seconds: 2); XCTAssertEqual(end.receive(1), Data()) }) {
			XCTAssertTrue(["unavailable deadline", "unavailable authority"].contains(try look(try observer())))
		}
		let late = try observer()
		fixture.wait(seconds: 2)
		XCTAssertEqual(try look(late), "unavailable deadline")
	}

	/// A file, a folder or the socket that changes under it ends the look.
	func testAChangeDuringTheLookGivesNoReport() throws {
		func folder(_ name: String) -> String { fixture.vendor.path + "/" + name }
		let changes: [(String, () throws -> Void)] = [
			("the program", { try self.fixture.write("other", to: self.fixture.vendor.appendingPathComponent("App/daemon")) }),
			("its rights", { XCTAssertEqual(chmod(folder("App/daemon"), 0o755), 0) }),
			("a new file beside it", { try self.fixture.write("", to: self.fixture.vendor.appendingPathComponent("App/new")) }),
			("the socket's name", { XCTAssertEqual(rename(self.fixture.socketPath, folder("rootonly/old")), 0) }),
			("the socket's rights", { XCTAssertEqual(chmod(self.fixture.socketPath, 0o640), 0) }),
			("the socket's folder", { XCTAssertEqual(rename(folder("rootonly"), folder("old")), 0) }),
		]
		for (name, change) in changes {
			let waiting = try fixture.startDaemon(), ends = DispatchGroup()
			DispatchQueue.global().async(group: ends) {
				guard let end = try? waiting.accept() else { XCTFail(name); return }
				end.send(VHIDReportFixture.heartbeat.prefix(3))
				for _ in 0..<20 { usleep(LauncherTimings.testFastPoll.microseconds) }
				do { try change() } catch { XCTFail("\(name): \(error)") }
				_ = Darwin.write(end.descriptor, [UInt8(1), 0], 2)
				XCTAssertEqual(end.receive(1), Data(), name)
			}
			let answer = try look(try observer())
			XCTAssertTrue(["unavailable identity", "unavailable endpoint"].contains(answer), "\(name): \(answer)")
			ends.wait(); waiting.close()
			assertOpenFiles(comeBackTo: files, name)
			try renew()
		}
	}

	func testAFileThatCouldNotBeClosedIsStillOwed() throws {
		let before = openDescriptors()
		var mine: Set<Int32> = []
		try speaking({ end in
			for _ in 0..<20 { usleep(LauncherTimings.testFastPoll.microseconds) }
			let held = openDescriptors().subtracting(before).subtracting([end.descriptor])
			mine = held
			// The first file the look opened, now closed under it.
			if let first = held.first(where: { var value = stat(); return fstat($0, &value) == 0 && value.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) && value.st_size > 1000 }) {
				Darwin.close(first)
			}
			XCTAssertEqual(end.receive(1), Data())
		}) {
			let observer = try observer()
			XCTAssertEqual(try look(observer), "pending identity")
			XCTAssertFalse(observer.retired())
			XCTAssertEqual(try look(observer), "pending identity")
		}
		XCTAssertGreaterThan(mine.count, 5)
	}

	/// What was wrong at the start stays wrong, even once it is put right.
	func testALookThatStartedWrongIsNotMadeGood() throws {
		let changes: [(String, () -> Void, () -> Void)] = [
			("the user", { self.fixture.users = (501, 501) }, { self.fixture.users = (0, 0) }),
			("the publisher", {
				let own = self.fixture.system.installer
				self.fixture.system.installer = { let found = own(); self.fixture.publisherUsers = (502, 502); return found }
			}, { self.fixture.publisherUsers = (501, 501) }),
			("the time", {
				let own = self.fixture.system.installer
				self.fixture.system.installer = { defer { self.fixture.wait(seconds: 3) }; return own() }
			}, {}),
		]
		for (name, wrong, right) in changes {
			try speaking(report([1, 1, 1, 1, 1])) {
				wrong()
				let observer = try observer()
				right()
				XCTAssertEqual(try look(observer), name == "the time" ? "unavailable deadline" : "unavailable authority", name)
				XCTAssertTrue(observer.retired(), name)
			}
			try renew()
		}
		XCTAssertEqual(Self.word(Observer.acquire(in: fixture.system).observe()), "unavailable authority", "the main thread is not blocked")
		let later = try observer()
		XCTAssertEqual(Self.word(later.observe()), "unavailable authority", "nor to look")
	}

	func testASocketThatNobodyServesGivesNoReport() throws {
		let waiting = try fixture.startDaemon()
		waiting.close()
		XCTAssertEqual(try look(try observer()), "unavailable transport")
		fixture.system.vendor.endpoint = "/App/../rootonly/d.sock"
		try speakingAnew { XCTAssertEqual(try look(try observer()), "unavailable transport", "a path that climbs") }
		let long = String(repeating: "x", count: 100)
		try fixture.write("", to: fixture.vendor.appendingPathComponent(long + "/keep"))
		XCTAssertEqual(rename(fixture.socketPath, fixture.vendor.path + "/" + long + "/d.sock"), 0)
		fixture.system.vendor.endpoint = "/" + long + "/d.sock"
		XCTAssertEqual(try look(try observer()), "unavailable endpoint", "a path too long for a socket")
		assertOpenFiles(comeBackTo: files, "closed")
	}
	private func speakingAnew(_ body: () throws -> Void) throws {
		XCTAssertEqual(unlink(fixture.socketPath), 0)
		try speaking(report([1, 1, 1, 1, 1]), body)
		try fixture.startDaemon().close()
	}

	func testTheFilesBelongToTheAdministrator() throws {
		fixture.system.administrator = getuid() + 1
		try speaking(report([1, 1, 1, 1, 1])) { XCTAssertEqual(try look(try observer()), "unavailable endpoint") }
	}

	func testTheReportIsWrittenWithItsFiveValues() throws {
		try speaking(report([1, 0, 1, 1, 0])) {
			let observation = try offMainThread { [observer = try observer()] in observer.observe() }
			let text = String(decoding: OwnedVirtualHIDDaemonReportWorker.encoded(observation), as: UTF8.self)
			XCTAssertEqual(text, "{\"state\":\"historical\",\"remoteCleanup\":\"unobserved\",\"driverActivated\":true,\"driverConnected\":false,"
				+ "\"driverVersionMismatched\":true,\"virtualHIDKeyboardReady\":true,\"virtualHIDPointingReady\":false}\n")
		}
	}
}
#endif
