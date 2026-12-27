// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportBeforePromptTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Before Prompt Tests
// DESCRIPTION:
// Every last look before the administrator's password is asked: a meeting place
// that was touched, a helper that is not the verified one or a pipe that cannot
// be closed opens no prompt.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportBeforePromptTests: XCTestCase {
	private typealias Fixture = VHIDReportLauncherFixture
	private typealias Operation = OwnedVirtualHIDDaemonReportMainOperation
	private var fixture: VHIDReportLauncherFixture!
	private var before: Set<Int32> = []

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
	private var mark: String { fixture.root.path + "/started" }
	/// The meeting place, once it is made.
	private func meeting() -> String? {
		((try? FileManager.default.contentsOfDirectory(atPath: fixture.root.path)) ?? []).first { $0.hasPrefix(".ergopti") }.map { fixture.root.path + "/" + $0 }
	}

	/// The meeting place is looked at again after the helper's two parts were read, just before the prompt is made.
	private func assertNoPrompt(_ name: String, after change: @escaping (String) throws -> Void, line: UInt = #line) throws {
		let code = fixture.system.request.code
		var done = false
		fixture.system.request.code = { [unowned self] helper, part in
			if part != nil, !done, let place = meeting() { done = true; do { try change(place) } catch { XCTFail("\(error)") } }
			return code(helper, part)
		}
		XCTAssertNotEqual(try run(), 0, name, line: line)
		XCTAssertTrue(done, name, line: line)
		XCTAssertEqual(fixture.scripts, [], name, line: line)
	}

	func testAMeetingPlaceThatOthersMaySeeGetsNoPrompt() throws {
		try assertNoPrompt("rights") { XCTAssertEqual(chmod($0, 0o755), 0) }
	}

	func testAnotherFileInThePlaceOfTheSocketGetsNoPrompt() throws {
		try assertNoPrompt("socket") { place in
			XCTAssertEqual(unlink(place + "/channel.sock"), 0)
			try Data().write(to: URL(fileURLWithPath: place + "/channel.sock"))
		}
	}

	/// The socket is still the one that was made, under the same name: only the folder is another.
	func testAnotherFolderWithTheSameSocketGetsNoPrompt() throws {
		try assertNoPrompt("folder") { [unowned self] place in
			let aside = fixture.root.path + "/aside"
			XCTAssertEqual(rename(place, aside), 0)
			XCTAssertEqual(mkdir(place, 0o700), 0)
			XCTAssertEqual(link(aside + "/channel.sock", place + "/channel.sock"), 0)
		}
	}

	/// The system is not even asked about a child of a helper that is not the verified one.
	func testNoChildOfAForeignHelperIsLookedAt() throws {
		fixture.signer = Data("another".utf8)
		let guest = fixture.system.report.guest
		var looks = 0
		fixture.system.report.guest = { looks += 1; return guest($0) }
		XCTAssertEqual(try run(), 77)
		XCTAssertEqual(looks, 0)
	}

	/// A child that is not the helper at the first look is never let run, even if it is found right afterwards.
	func testAChildNotKnownAtOnceNeverRuns() throws {
		try fixture.writeHelper("echo > '\(mark)'; echo '\(Fixture.reply)'")
		let guest = fixture.system.report.guest
		var looks = 0
		fixture.system.report.guest = { process in
			looks += 1
			guard looks == 1 else { return guest(process) }
			// Long enough for a helper that was let run to have written its mark.
			for _ in 0..<40 { usleep(LauncherTimings.testFastPoll.microseconds) }
			return nil
		}
		XCTAssertEqual(try run(), 77)
		XCTAssertEqual(fixture.scripts, [])
		XCTAssertFalse(FileManager.default.fileExists(atPath: mark))
	}

	/// The pipe the helper answers through is kept by a second descriptor: one that cannot be closed is a debt.
	func testAPipeThatCannotBeClosedStopsBeforeThePrompt() throws {
		let guest = fixture.system.report.guest
		var closed = false
		let opened = openDescriptors()
		fixture.system.report.guest = { process in
			if !closed {
				var pipes: [ino_t: [Int32]] = [:]
				for descriptor in openDescriptors().subtracting(opened).sorted() {
					var value = stat()
					if fstat(descriptor, &value) == 0, value.st_mode & mode_t(S_IFMT) == mode_t(S_IFIFO), fcntl(descriptor, F_GETFL) & O_ACCMODE == O_RDONLY {
						pipes[value.st_ino, default: []].append(descriptor)
					}
				}
				if let pair = pipes.values.first(where: { $0.count == 2 }) { closed = Darwin.close(pair[1]) == 0 }
			}
			return guest(process)
		}
		XCTAssertEqual(try run(), 75)
		XCTAssertTrue(closed)
		XCTAssertEqual(fixture.scripts, [])
	}

	private func acquire() throws -> Operation { try offMainThread { [system = fixture.system] in Operation.acquire(in: system) } }
	private func follow(_ operation: Operation) throws -> String {
		var answer = "pending"
		LeaseGuardianFixture.until("it ends") { answer = (try? offMainThread { String(describing: operation.poll()) }) ?? ""; return answer != "pending" }
		return answer
	}

	/// The time allowed never runs out here: the stop itself ends the helper that was asked what it is for.
	func testAStopEndsTheHelperThatIsAsked() throws {
		try fixture.writeHelper("echo $$ > '\(mark).new'; mv '\(mark).new' '\(mark)'; exec sleep 60")
		fixture.system.report.clock = { 1 }
		let operation = try acquire()
		XCTAssertTrue(try offMainThread { operation.start() })
		LeaseGuardianFixture.until("the helper runs") { FileManager.default.fileExists(atPath: mark) }
		XCTAssertFalse(operation.retire(), "it is at work")
		XCTAssertFalse(operation.retired())
		operation.requestStop()
		XCTAssertEqual(try follow(operation), "unavailable")
		XCTAssertEqual(fixture.scripts, [])
		let child = try XCTUnwrap(pid_t(String(contentsOfFile: mark, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
		LeaseGuardianFixture.until("it is gone") { var status: Int32 = 0; _ = waitpid(child, &status, WNOHANG); return kill(child, 0) != 0 }
	}

	func testAnotherSignerFoundAfterTheStartOfTheRequestEndsIt() throws {
		let certificate = fixture.system.report.surroundings.system.certificate
		var replaced = false
		fixture.system.report.surroundings.system.certificate = { replaced ? Data("another".utf8) : certificate($0) }
		let operation = try acquire()
		replaced = true
		XCTAssertFalse(try offMainThread { operation.start() })
		XCTAssertEqual(fixture.scripts, [])
	}
}
#endif
