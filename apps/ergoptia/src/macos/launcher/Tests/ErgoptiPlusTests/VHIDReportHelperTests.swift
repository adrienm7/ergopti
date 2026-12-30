// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportHelperTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Helper Tests
// DESCRIPTION:
// The administrator's helper meets the launcher that asked for it, reads what the
// vendor's daemon says of its driver, repeats it once and removes its own stage.
// Whatever is not in order gives no report, and never one that looks good.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportHelperTests: XCTestCase {
	private typealias Worker = OwnedVirtualHIDDaemonReportWorker
	private typealias Root = OwnedVirtualHIDDaemonReportRequestChannel.Root
	private var fixture: VHIDReportFixture!
	private var files = 0, before: Set<Int32> = []

	override func setUpWithError() throws { before = openDescriptors(); try begin() }
	override func tearDownWithError() throws { try end() }
	private func begin() throws { fixture = try VHIDReportFixture(); try fixture.openMeeting(); files = steadyOpenFileCount() }
	private func renew() throws { try end(); try begin() }
	private func end() throws { try fixture.remove(); fixture = nil; VHIDReportFixture.close(since: before) }

	/// Runs the helper while the launcher and the daemon play their part.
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

	func testTheReportIsReadOnceRepeatedAndTheStageRemoved() throws {
		for values in [[1, 1, 0, 1, 1], [1, 0, 0, 0, 0], [0, 1, 0, 0, 0], [0, 0, 1, 0, 0], [0, 0, 0, 1, 0], [0, 0, 0, 0, 1]] as [[UInt8]] {
			var answer = Data(), acknowledged = Data()
			let status = try run(launcher: { end in
				end.send(self.fixture.word(1))
				answer = end.receive(65)
			}, daemon: { end in
				end.send(VHIDReportFixture.heartbeat)
				end.send(VHIDReportFixture.status(values))
				acknowledged = end.receive(14)
			})
			XCTAssertEqual(status, 0)
			XCTAssertEqual(answer, fixture.frame([1, 1, 1] + values))
			XCTAssertEqual(acknowledged, VHIDReportFixture.acknowledgment, "answered once, then closed")
			XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.stage.path), "nothing of the helper stays")
			XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.stage.deletingLastPathComponent().path))
			XCTAssertEqual(Set(fixture.requirements), [
				"anchor apple generic and identifier \"org.pqrs.Karabiner-VirtualHIDDevice-Daemon\" and certificate leaf[subject.OU] = \"G43BCU2T37\"",
				"anchor apple generic and identifier \"org.pqrs.Karabiner-VirtualHIDDevice-Daemon\" and certificate leaf[subject.OU] = \"G43BCU2T37\""
					+ " and cdhash H\"" + String(repeating: "ab", count: 20) + "\"",
			])
			try renew()
		}
	}

	private let refused: [UInt8] = [1, 1, 2, 0, 0, 0, 0, 0], unknown: [UInt8] = [1, 1, 3, 0, 0, 0, 0, 0]
	private var stageIsThere: Bool { FileManager.default.fileExists(atPath: fixture.program.path) }

	/// The launcher asks once and gets this answer; the helper ends with this status.
	private func assertAnswer(_ answer: [UInt8], _ status: Int32, _ name: String, stays: Bool = false, line: UInt = #line, daemon: ((VHIDReportEnd) throws -> Void)?) throws {
		var heard = Data()
		let ended = try run(launcher: { end in end.send(self.fixture.word(1)); heard = end.receive(65) }, daemon: daemon)
		XCTAssertEqual(ended, status, name, line: line)
		XCTAssertEqual(heard, fixture.frame(answer), name, line: line)
		XCTAssertEqual(stageIsThere, stays, name, line: line)
		if !stays { assertOpenFiles(comeBackTo: files, name, line: line) }
		try renew()
	}

	// ==========================
	// ===== The daemon =====
	// ==========================

	func testADaemonThatSpeaksOtherwiseGivesNoReport() throws {
		let good = VHIDReportFixture.status([1, 1, 0, 1, 1]), beat = VHIDReportFixture.heartbeat
		func changed(_ index: Int, _ value: UInt8) -> Data { var bytes = good; bytes[index] = value; return bytes }
		let words: [(String, Data)] = [
			("nothing", Data()), ("a part", good.prefix(10)), ("a part of its length", good.prefix(3)), ("another kind", changed(4, 5)), ("another length", changed(3, 18)),
			("another field", changed(13, 2)), ("no yes or no", changed(14, 2)), ("a beat of another kind", beat.dropLast() + Data([1])),
			("a beat cut short", beat.dropLast()), ("too many beats", Data((0..<33).flatMap { _ in beat }) + good),
		]
		for (name, bytes) in words {
			var answered = Data()
			try assertAnswer(refused, 77, name) { end in
				if !bytes.isEmpty { end.send(bytes) }
				shutdown(end.descriptor, SHUT_WR)
				answered = end.receive(1)
			}
			XCTAssertEqual(answered, Data(), "\(name): it is not answered")
		}
	}

	func testAReportMayComeInPiecesAfterManyBeats() throws {
		let bytes = Data((0..<32).flatMap { _ in VHIDReportFixture.heartbeat }) + VHIDReportFixture.status([0, 1, 1, 0, 0])
		try assertAnswer([1, 1, 1, 0, 1, 1, 0, 0], 0, "in pieces") { end in
			for start in stride(from: 0, to: bytes.count, by: 50) {
				end.send(bytes.dropFirst(start).prefix(50))
				usleep(LauncherTimings.testFastPoll.microseconds)
			}
			XCTAssertEqual(end.receive(14), VHIDReportFixture.acknowledgment)
		}
	}

	func testASilentDaemonIsNotWaitedFor() throws {
		let started = ProcessInfo.processInfo.systemUptime
		try assertAnswer(refused, 77, "silent") { end in
			self.fixture.wait(seconds: 1)
			end.send(VHIDReportFixture.heartbeat)
			self.fixture.wait(seconds: 1)
			XCTAssertEqual(end.receive(1), Data())
		}
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 5)
	}

	func testWithoutADaemonThereIsNoReport() throws { try assertAnswer(refused, 77, "no socket", daemon: nil) }

	func testOnlyTheVendorsOwnDaemonIsAsked() throws {
		let other = Data("other".utf8)
		func file(_ name: String) -> URL { fixture.vendor.appendingPathComponent(name) }
		let changes: [(String, () throws -> Void)] = [
			("another program", { try self.fixture.write(String(repeating: "Daemon ", count: 20_000), to: file("App/daemon")) }),
			("a longer program", { try self.fixture.write(String(repeating: "daemon ", count: 20_001), to: file("App/daemon")) }),
			("no program", { try FileManager.default.removeItem(at: file("App/daemon")) }),
			("other words", { try self.fixture.write("Vendor", to: file("App/Info.plist")) }),
			("a program anyone may change", { XCTAssertEqual(chmod(file("App/daemon").path, 0o666), 0) }),
			("a folder anyone may change", { XCTAssertEqual(chmod(file("App").path, 0o777), 0) }),
			("a folder of the group", { XCTAssertEqual(chmod(file("App").path, 0o775), 0) }),
			("the root anyone may change", { XCTAssertEqual(chmod(self.fixture.vendor.path, 0o777), 0) }),
			("a socket folder others see", { XCTAssertEqual(chmod(file("rootonly").path, 0o755), 0) }),
			("a program unknown to the list", { self.fixture.system.vendor.entries["App/daemon"] = nil }),
			("a program known as a folder", { self.fixture.system.vendor.entries["App/daemon"]?.directory = true }),
			("a path that climbs", { self.fixture.system.vendor.executable = "/App/../App/daemon" }),
			("a path from nowhere", { self.fixture.system.vendor.executable = "App/daemon" }),
			("a link", {
				try FileManager.default.moveItem(at: file("App/daemon"), to: file("App/real"))
				try FileManager.default.createSymbolicLink(at: file("App/daemon"), withDestinationURL: file("App/real"))
			}),
			("another owner", { self.fixture.system.administrator = getuid() + 1 }),
			("a signature refused", { self.fixture.daemonStatus = errSecCSReqFailed }),
			("no code", { self.fixture.fileStatus = errSecCSStaticCodeNotFound }),
			("no running code", { let own = self.fixture.system.guest; self.fixture.system.guest = { $0 == getpid() ? own($0) : nil } }),
			("run from elsewhere", { self.fixture.daemonFields[kSecCodeInfoMainExecutable as String] = URL(fileURLWithPath: "/App/other") }),
			("no signature", { self.fixture.daemonFields[kSecCodeInfoCMS as String] = Data() }),
			("no signature at all", { self.fixture.daemonFields[kSecCodeInfoCMS as String] = nil }),
			("no hash", { self.fixture.daemonFields[kSecCodeInfoUnique as String] = nil }),
			("a longer hash", { self.fixture.daemonFields[kSecCodeInfoUnique as String] = Data(count: 32) }),
			("another user's daemon", { self.fixture.peer = { var found = $0; if found.pid == getppid() { found.uid += 1 }; return found } }),
			("a daemon the kernel does not name", { self.fixture.peer = { $0.pid == getppid() ? nil : $0 } }),
		]
		for (name, change) in changes {
			try change()
			let stays = name == "another owner"
			var spoken = other
			try assertAnswer(stays ? unknown : refused, stays ? 75 : 77, name, stays: stays) { end in
				end.send(VHIDReportFixture.status([1, 1, 0, 1, 1]))
				spoken = end.receive(1)
			}
			XCTAssertTrue(spoken == other || spoken.isEmpty, "\(name): it is not answered")
		}
	}

	/// The daemon's process is the same one from the first word to the last.
	func testADaemonThatIsReplacedGivesNoReport() throws {
		let changes: [(inout ergopti_vhd_report_peer_identity) -> Void] = [{ $0.pid += 1 }, { $0.uid += 1 }, { $0.start_seconds += 1 }, { $0.start_microseconds += 1 }]
		for (index, change) in changes.enumerated() {
			var asked = 0
			fixture.peer = { found in
				guard found.pid == getppid() else { return found }
				asked += 1
				var other = found
				if asked > 1 { change(&other) }
				return other
			}
			try assertAnswer(refused, 77, "\(index)") { end in
				end.send(VHIDReportFixture.status([1, 1, 0, 1, 1]))
				XCTAssertEqual(end.receive(1), Data())
			}
		}
	}

	func testTheHelperDoesNotWaitForever() throws {
		fixture.system.patience = .milliseconds(30)
		let started = ProcessInfo.processInfo.systemUptime
		XCTAssertEqual(try run(launcher: { _ = $0.receive(1) }), 75)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 1)
		XCTAssertTrue(stageIsThere)
		assertOpenFiles(comeBackTo: files, "it leaves the meeting place afterwards")
		try renew()
		fixture.system.patience = .milliseconds(300)
		XCTAssertEqual(try run(launcher: { $0.send(self.fixture.word(1)); _ = $0.receive(1) }) { _ = $0.receive(1) }, 75, "the daemon says nothing")
		assertOpenFiles(comeBackTo: files, "it leaves the daemon too")
		XCTAssertFalse(stageIsThere)
	}

	func testOnlyTheAdministratorRunsTheHelper() {
		XCTAssertEqual(Worker.run(arguments: ["helper", "--other"], in: fixture.system), 64)
		for users in [(501, 501), (0, 501), (501, 0)] as [(uid_t, uid_t)] {
			fixture.users = users
			XCTAssertEqual(Worker.run(arguments: ["helper", VHIDReportFixture.role], in: fixture.system), 77)
		}
	}

	// ============================
	// ===== The launcher =====
	// ============================

	func testWithoutAProperRequestNothingIsAskedAndNothingRemoved() throws {
		let words: [(String, (VHIDReportEnd) -> Void)] = [
			("another word", { $0.send(self.fixture.word(3)) }), ("an answer", { $0.send(self.fixture.frame([1, 1, 1, 0, 0, 0, 0, 0])) }),
			("half a word", { $0.send(self.fixture.word(1).prefix(20)) }), ("nothing", { _ in }), ("silence", { end in self.fixture.wait(seconds: 2); _ = end.receive(1) }),
			("a word cut by silence", { end in
				end.send(self.fixture.word(1).prefix(20)); for _ in 0..<3 { usleep(LauncherTimings.vhidReportRequestPoll.microseconds) }; self.fixture.wait(seconds: 2); _ = end.receive(1)
			}),
		]
		for (name, speak) in words {
			XCTAssertEqual(try run(launcher: speak) { _ in XCTFail("\(name): the daemon is not asked") }, 77, name)
			XCTAssertTrue(stageIsThere, name)
			assertOpenFiles(comeBackTo: files, name)
			try renew()
		}
	}

	func testALauncherThatWithdrawsGetsNoReport() throws {
		var heard = Data()
		XCTAssertEqual(try run(launcher: { end in end.send(self.fixture.word(2)); heard = end.receive(65) }) { _ in XCTFail("the daemon is not asked") }, 77)
		XCTAssertEqual(heard, fixture.frame(refused))
		XCTAssertFalse(stageIsThere)
		try renew()

		let asked = DispatchSemaphore(value: 0)
		XCTAssertEqual(try run(launcher: { end in
			end.send(self.fixture.word(1)); asked.wait(); end.send(self.fixture.word(2)); heard = end.receive(65)
		}) { end in asked.signal(); XCTAssertEqual(end.receive(1), Data(), "it is left before it spoke") }, 77)
		XCTAssertEqual(heard, fixture.frame(refused))
		XCTAssertFalse(stageIsThere)
		assertOpenFiles(comeBackTo: files, "withdrawn")
	}

	func testALauncherThatLeavesOrSaysMoreGetsNoReport() throws {
		for more in [nil, fixture.word(3), fixture.frame([0, 1, 0, 0, 0, 0, 0, 0], nonce: Data(2...33))] {
			let asked = DispatchSemaphore(value: 0)
			XCTAssertEqual(try run(launcher: { end in
				end.send(self.fixture.word(1)); asked.wait()
				if let more { end.send(more); XCTAssertEqual(end.receive(65), Data()) } else { end.close() }
			}) { end in asked.signal(); XCTAssertEqual(end.receive(1), Data()) }, 75, "\(more?.count ?? 0)")
			try renew()
		}
	}

	func testAWrongMeetingPlaceIsNotEntered() throws {
		func folder() -> String { URL(fileURLWithPath: self.fixture.route).deletingLastPathComponent().path }
		let changes: [(String, () throws -> Void)] = [
			("the user", { self.fixture.users = (501, 501) }), ("the real user", { self.fixture.users = (501, 0) }), ("the effective user", { self.fixture.users = (0, 501) }),
			("other words", { self.fixture.system.arguments = { ["helper", "--other"] } }), ("more words", { self.fixture.system.arguments = { ["helper", VHIDReportFixture.role, "more"] } }),
			("no place", { self.fixture.system.route = { nil } }),
			("another place", { self.fixture.system.meetings = "/private/other" }), ("a place seen by others", { XCTAssertEqual(chmod(folder(), 0o755), 0) }),
			("a socket for others", { XCTAssertEqual(chmod(self.fixture.route, 0o666), 0) }), ("no socket", { XCTAssertEqual(unlink(self.fixture.route), 0) }),
			("a file", { XCTAssertEqual(unlink(self.fixture.route), 0); try self.fixture.write("", to: URL(fileURLWithPath: self.fixture.route), mode: 0o600) }),
			("another user", { self.fixture.peer = { var found = $0; found.uid += 1; return found } }), ("no user", { self.fixture.peer = { _ in nil } }),
			("no code", { self.fixture.system.guest = { _ in nil } }), ("another signer", { self.fixture.launcherSigner = Data("another".utf8) }),
			("no signature", { self.fixture.launcherFields[kSecCodeInfoCMS as String] = Data() }), ("no clock", { self.fixture.system.clock = { nil } }),
		]
		for (name, change) in changes {
			try change()
			let root = try offMainThread { [system = fixture.system] in Root.acquire(in: system) }
			XCTAssertFalse(root.current(), name)
			XCTAssertNil(root.receiveRequest(), name)
			XCTAssertFalse(root.send(observation: .unavailable(.stopped)), name)
			XCTAssertFalse(root.retired(), name)
			let retirement = root.retire()
			XCTAssertNotNil(retirement, name)
			XCTAssertTrue(root.retired(), name)
			XCTAssertNotNil(root.retire(), "\(name): a second end")
			assertOpenFiles(comeBackTo: files, name)
			try renew()
		}
		fixture.system.installer = { nil }
		let unproven = try offMainThread { [system = fixture.system] in Root.acquire(in: system) }
		XCTAssertFalse(unproven.current())
		XCTAssertNil(unproven.retire(), "what was held for the publisher's check is not known to be closed")
		try renew()
		let own = fixture.system.installer
		fixture.system.installer = { let found = own(); self.fixture.publisherUsers = (502, 502); return found }
		let late = try offMainThread { [system = fixture.system] in Root.acquire(in: system) }
		fixture.publisherUsers = (501, 501)
		XCTAssertFalse(late.current(), "a publisher that was not proven at the start")
		XCTAssertNotNil(late.retire())
		try renew()
		let main = Root.acquire(in: fixture.system)
		XCTAssertFalse(main.current(), "the main thread is not blocked")
		XCTAssertNotNil(main.retire())
	}

	/// Enters the meeting place and hears the launcher's first word.
	private func met() throws -> (Root, VHIDReportEnd) {
		let root = try offMainThread { [system = fixture.system] in Root.acquire(in: system) }
		return (root, try XCTUnwrap(fixture.meeting).accept())
	}

	func testTheRequestLastsWhileNothingChanges() throws {
		let (root, end) = try met()
		XCTAssertTrue(root.current())
		XCTAssertNil(root.receiveRequest(), "nothing was said yet")
		XCTAssertFalse(root.send(observation: .unavailable(.stopped)), "to whom?")
		end.send(fixture.word(1))
		let request = try XCTUnwrap(root.receiveRequest())
		XCTAssertTrue(request.current()); XCTAssertFalse(request.withdrawn()); XCTAssertTrue(request.stageCaptureCurrent())
		XCTAssertNil(root.receiveRequest())
		let changes: [(String, () -> Void, () -> Void)] = [
			("the user", { self.fixture.publisherUsers = (502, 502) }, { self.fixture.publisherUsers = (501, 501) }),
			("the launcher's signer", { self.fixture.launcherSigner = Data() }, { self.fixture.launcherSigner = Data("one signer".utf8) }),
			("the process", { self.fixture.peer = { var found = $0; found.pid += 1; return found } }, { self.fixture.peer = { $0 } }),
			("its user", { self.fixture.peer = { var found = $0; found.uid += 1; return found } }, { self.fixture.peer = { $0 } }),
			("its birth", { self.fixture.peer = { var found = $0; found.start_seconds += 1; return found } }, { self.fixture.peer = { $0 } }),
			("its exact birth", { self.fixture.peer = { var found = $0; found.start_microseconds += 1; return found } }, { self.fixture.peer = { $0 } }),
			("the place", { XCTAssertEqual(chmod(self.fixture.route, 0o644), 0) }, { XCTAssertEqual(chmod(self.fixture.route, 0o600), 0) }),
			("its folder", { XCTAssertEqual(chmod(URL(fileURLWithPath: self.fixture.route).deletingLastPathComponent().path, 0o755), 0) },
			 { XCTAssertEqual(chmod(URL(fileURLWithPath: self.fixture.route).deletingLastPathComponent().path, 0o700), 0) }),
		]
		for (name, change, back) in changes {
			change()
			XCTAssertFalse(root.current(), name); XCTAssertFalse(request.current(), name); XCTAssertFalse(request.stageCaptureCurrent(), name)
			XCTAssertNil(root.receiveRequest(), name)
			back()
			XCTAssertTrue(request.current(), name)
		}
		fixture.wait(seconds: 3)
		XCTAssertTrue(request.current())
		end.send(fixture.word(2))
		XCTAssertTrue(root.receiveRequest() === request)
		XCTAssertTrue(request.withdrawn()); XCTAssertFalse(request.current()); XCTAssertTrue(request.stageCaptureCurrent(), "its stage may still be read, to be removed")
		XCTAssertTrue(root.send(observation: .unavailable(.stopped)))
		XCTAssertEqual(end.receive(64), fixture.frame(refused))
		XCTAssertFalse(root.send(observation: .unavailable(.stopped)), "one answer")
		let retirement = try XCTUnwrap(root.retire())
		XCTAssertTrue(retirement.matches(request))
		XCTAssertEqual(end.receive(1), Data())
		XCTAssertFalse(root.current())

		try fixture.closeMeeting(); try fixture.openMeeting()
		let (second, other) = try met()
		other.send(fixture.word(1))
		let next = try XCTUnwrap(second.receiveRequest())
		XCTAssertFalse(retirement.matches(next), "the end of another request")
		XCTAssertTrue(second.send(observation: .cleanupPending(.stopped)))
		XCTAssertEqual(other.receive(64), fixture.frame(unknown))
		XCTAssertTrue(try XCTUnwrap(second.retire()).matches(next))
		other.close(); end.close()
		assertOpenFiles(comeBackTo: files, "both")
	}

	func testAnEndThatCouldNotBeClosedIsNotOver() throws {
		let before = openDescriptors()
		let (root, end) = try met()
		let held = openDescriptors().subtracting(before).subtracting([end.descriptor]).sorted()
		XCTAssertGreaterThan(held.count, 3)
		XCTAssertEqual(Darwin.close(held[0]), 0)
		XCTAssertNil(root.retire())
		XCTAssertFalse(root.retired())
		for left in openDescriptors().subtracting(before) where left != end.descriptor { Darwin.close(left) }
	}

	// ==============================
	// ===== At any moment =====
	// ==============================

	/// Whatever is lost while the helper works, there is no report that looks good.
	func testALossAtAnyMomentGivesNoReport() throws {
		func work(_ lose: ((Int) -> Void)?) throws -> (status: Int32, asked: Int, heard: Data) {
			var asked = 0, heard = Data()
			let lock = NSLock(), users = fixture.system.surroundings.users
			fixture.system.surroundings.users = {
				lock.lock(); asked += 1; let now = asked; lock.unlock()
				lose?(now)
				return users()
			}
			let status = try run(launcher: { end in end.send(self.fixture.word(1)); heard = end.receive(65) }) { end in
				end.send(VHIDReportFixture.status([1, 1, 0, 1, 1])); _ = end.receive(14)
			}
			return (status, asked, heard)
		}
		let whole = try work(nil)
		XCTAssertEqual(whole.status, 0)
		XCTAssertGreaterThan(whole.asked, 50)
		try renew()
		// Time lost before the request or the daemon is asked costs nothing: it is counted from there.
		for index in fixture.losses().indices where fixture.losses()[index].name != "the time" {
			for step in stride(from: 1 + index, to: whole.asked / 2, by: 11) {
				let name = fixture.losses()[index].name
				let result = try work { [unowned self] in if $0 == step { fixture.losses()[index].lose() } }
				XCTAssertNotEqual(result.status, 0, "\(name) at \(step)")
				XCTAssertNotEqual(result.heard.dropFirst(10).first, 1, "\(name) at \(step)")
				try renew()
			}
		}
	}
}
#endif
