// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportAfterPromptTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report After Prompt Tests
// DESCRIPTION:
// Once the administrator agreed: which helper is heard, when its report is
// believed, what it is told when the report is no longer wanted, and that a right
// which cannot be given back is never counted as a clean end.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportAfterPromptTests: XCTestCase {
	private typealias Fixture = VHIDReportLauncherFixture
	private typealias Operation = OwnedVirtualHIDDaemonReportMainOperation
	private var fixture: VHIDReportLauncherFixture!
	private var before: Set<Int32> = []
	private let report: [UInt8] = [1, 1, 1, 1, 0, 1, 0, 1]
	private let cancelled: NSDictionary = [NSAppleScript.errorNumber: -128]

	override func setUpWithError() throws {
		before = openDescriptors()
		fixture = try Fixture(root: VHIDReportFixture.folder())
		try XCTSkipUnless(fixture.system.isolate(), "the test program must lead its own session")
	}
	override func tearDownWithError() throws { try end() }
	private func end() throws { try fixture.remove(); fixture = nil; VHIDReportFixture.close(since: before) }
	private func renew() throws { try end(); fixture = try Fixture(root: VHIDReportFixture.folder()) }
	private func run() throws -> Int32 {
		try offMainThread { [system = fixture.system] in Operation.run(arguments: ["launcher", Fixture.role], in: system) }
	}
	private func acquire() throws -> Operation { try offMainThread { [system = fixture.system] in Operation.acquire(in: system) } }
	private func follow(_ operation: Operation) throws -> String {
		var answer = "pending"
		LeaseGuardianFixture.until("it ends") { answer = (try? offMainThread { String(describing: operation.poll()) }) ?? ""; return answer != "pending" }
		return answer
	}
	private var place: String { URL(fileURLWithPath: fixture.route).deletingLastPathComponent().path }
	private func pause() { for _ in 0..<40 { usleep(LauncherTimings.testFastPoll.microseconds) } }

	func testAHelperThatConnectsLaterIsStillHeard() throws {
		fixture.prompted = { [unowned self] fixture in pause(); try fixture.answer(report, 0); return nil }
		XCTAssertEqual(try run(), 0)
		XCTAssertEqual(fixture.written.count, 1)
	}

	/// The helper may be seen running from its executable, not only from its bundle.
	func testTheStagedProgramItselfMayAnswer() throws {
		fixture.prompted = { [unowned self] fixture in
			fixture.place = fixture.stage?.appendingPathComponent("Contents/MacOS/\(Identifiers.App.name)-Runtime-Installer")
			try fixture.answer(report, 0); return nil
		}
		XCTAssertEqual(try run(), 0)
	}

	/// The helper says its report, then does this.
	private func speak(then finish: @escaping (Fixture, VHIDReportEnd) -> Void) {
		fixture.prompted = { [unowned self] fixture in
			let end = try VHIDReportEnd.connect(fixture.route), request = end.receive(64)
			XCTAssertEqual(request.count, 64)
			end.send(Fixture.frame(report, to: request))
			finish(fixture, end)
			return nil
		}
	}

	func testAHelperThatWasKilledIsNotBelieved() throws {
		speak { fixture, _ in fixture.child.kill() }
		XCTAssertEqual(try run(), 75)
		XCTAssertEqual(fixture.written, [])
	}

	func testAReportThatArrivesAfterAStopIsNotSaid() throws {
		var operation: Operation?
		speak { fixture, _ in operation?.requestStop(); fixture.child.end(0) }
		operation = try acquire()
		let request = try XCTUnwrap(operation)
		XCTAssertTrue(try offMainThread { request.start() })
		XCTAssertEqual(try follow(request), "cleanupPending")
	}

	/// Stopped while the password is still asked: the helper that comes afterwards is only told to give up.
	func testAHelperThatComesAfterAStopIsToldSo() throws {
		var operation: Operation?, word: UInt8 = 0
		fixture.prompted = { fixture in
			operation?.requestStop()
			let end = try VHIDReportEnd.connect(fixture.route), request = end.receive(64, within: 2000)
			if request.count == 64 {
				word = request[request.startIndex + 9]
				end.send(Fixture.frame([1, 1, 2, 0, 0, 0, 0, 0], to: request))
			}
			fixture.child.end(77); return nil
		}
		operation = try acquire()
		let request = try XCTUnwrap(operation)
		XCTAssertTrue(try offMainThread { request.start() })
		XCTAssertEqual(try follow(request), "unavailable")
		XCTAssertEqual(word, 2)
	}

	/// The helper's identity is asked when it comes, then again before anything is said to it.
	func testNothingIsSaidToAProcessThatChangedSinceItCame() throws {
		let changes: [(String, (inout ergopti_vhd_report_peer_identity) -> Void)] = [
			("process", { $0.pid += 1 }), ("user", { $0.uid += 1 }), ("birth", { $0.start_seconds += 1 }), ("exact birth", { $0.start_microseconds += 1 }),
		]
		for (name, change) in changes {
			var asked = 0, heard: Data?
			fixture.peer = { var found = $0; asked += 1; if asked > 3 { change(&found) }; return found }
			fixture.prompted = { fixture in
				heard = try VHIDReportEnd.connect(fixture.route).receive(64, within: 500)
				return nil
			}
			XCTAssertEqual(try run(), 75, name)
			XCTAssertEqual(heard, Data(), name)
			try renew()
		}
	}

	func testNothingIsSaidOnceTheMeetingPlaceChanged() throws {
		var asked = 0, heard: Data?
		fixture.peer = { [unowned self] found in
			asked += 1
			if asked == 3 { XCTAssertEqual(chmod(place, 0o755), 0) }
			return found
		}
		fixture.prompted = { fixture in heard = try VHIDReportEnd.connect(fixture.route).receive(64, within: 500); return nil }
		XCTAssertEqual(try run(), 75)
		XCTAssertEqual(heard, Data())
	}

	/// A request that could not be sent ends the meeting: what that helper says afterwards is not read.
	func testAHelperThatTakesNoRequestIsNotBelieved() throws {
		fixture.prompted = { [unowned self] fixture in
			let end = try VHIDReportEnd.connect(fixture.route)
			XCTAssertEqual(shutdown(end.descriptor, SHUT_RD), 0)
			pause()
			// The launcher's number for this request is not known to a helper that hears nothing.
			fixture.child.end(0)
			return nil
		}
		XCTAssertEqual(try run(), 75)
		XCTAssertEqual(fixture.written, [])
	}

	func testAnAnswerThatIsNoFrameEndsTheMeeting() throws {
		fixture.prompted = { [unowned self] fixture in
			let end = try VHIDReportEnd.connect(fixture.route), request = end.receive(64)
			XCTAssertEqual(request.count, 64)
			end.send(Data(repeating: 7, count: 64))
			pause()
			end.send(Fixture.frame(report, to: request))
			fixture.child.end(0)
			return nil
		}
		XCTAssertEqual(try run(), 75)
		XCTAssertEqual(fixture.written, [])
	}

	// ==========================================
	// ===== What cannot be given back =====
	// ==========================================

	/// The password prompt is closed, and this happened while it was open.
	private func assertOwedAfterACancel(_ name: String, _ change: @escaping (Fixture) throws -> Void, line: UInt = #line) throws {
		fixture.prompted = { [unowned self] fixture in try change(fixture); return cancelled }
		XCTAssertEqual(try run(), 75, name, line: line)
	}

	func testACancelledPromptWithEverythingInOrderEndsCleanly() throws {
		fixture.prompted = { [unowned self] _ in cancelled }
		XCTAssertEqual(try run(), 1)
	}

	func testAFileInThePlaceOfTheSocketIsNotACleanEnd() throws {
		try assertOwedAfterACancel("socket") { fixture in
			XCTAssertEqual(unlink(fixture.route), 0)
			try Data("foreign".utf8).write(to: URL(fileURLWithPath: fixture.route))
		}
		XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.route))
	}

	func testAnotherFolderInThePlaceOfTheMeetingIsNotACleanEnd() throws {
		try assertOwedAfterACancel("folder") { [unowned self] fixture in
			XCTAssertEqual(rename(place, fixture.root.path + "/moved"), 0)
			XCTAssertEqual(mkdir(place, 0o700), 0)
		}
		XCTAssertTrue(FileManager.default.fileExists(atPath: place))
	}

	func testASocketOfTheMeetingThatCannotBeClosedIsOwed() throws {
		try assertOwedAfterACancel("witness") { fixture in
			let mine = openDescriptors().filter { descriptor in
				var address = sockaddr_un(), size = socklen_t(MemoryLayout<sockaddr_un>.size)
				let status = withUnsafeMutablePointer(to: &address) {
					$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &size) }
				}
				return status == 0 && withUnsafeBytes(of: &address.sun_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } == fixture.route
			}.sorted()
			XCTAssertEqual(mine.count, 2, "the socket and its witness")
			if let witness = mine.last { XCTAssertEqual(Darwin.close(witness), 0) }
		}
	}

	func testAPublisherThatCannotBeClosedIsOwed() throws {
		let program = fixture.launcher.program.path, launcher = fixture.system.launcher
		var held: Set<Int32> = []
		fixture.system.launcher = {
			var value = stat()
			XCTAssertEqual(lstat(program, &value), 0)
			func on() -> Set<Int32> { openDescriptors().filter { var other = stat(); return fstat($0, &other) == 0 && other.st_ino == value.st_ino } }
			let opened = on(), found = launcher()
			held = on().subtracting(opened)
			return found
		}
		try assertOwedAfterACancel("publisher") { _ in
			XCTAssertEqual(held.count, 1)
			held.forEach { _ = Darwin.close($0) }
		}
	}

	/// A folder that was not empty stays owed; once it is, the rest of the end is done.
	func testAnEndThatStoppedAtTheFolderIsFinishedLater() throws {
		var extra = ""
		fixture.prompted = { [unowned self] _ in
			extra = place + "/extra"
			XCTAssertTrue(FileManager.default.createFile(atPath: extra, contents: nil))
			return cancelled
		}
		let operation = try acquire()
		XCTAssertTrue(try offMainThread { operation.start() })
		XCTAssertEqual(try follow(operation), "cleanupPending")
		XCTAssertFalse(operation.retired())
		XCTAssertEqual(unlink(extra), 0)
		XCTAssertTrue(operation.retire())
		XCTAssertFalse(FileManager.default.fileExists(atPath: place))
	}

	/// After the administrator agreed and no helper came, its stage is not known to be gone.
	func testAHelperThatNeverCameIsNeverCountedAsEnded() throws {
		fixture.prompted = { _ in nil }
		let operation = try acquire()
		XCTAssertTrue(try offMainThread { operation.start() })
		XCTAssertEqual(try follow(operation), "cleanupPending")
		XCTAssertFalse(operation.retire())
		XCTAssertFalse(operation.retired())
	}
}
#endif
