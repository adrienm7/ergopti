// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeFaultProofTests.swift

// ==============================================================================
// MODULE: Owned Runtime Fault Proof Tests
// DESCRIPTION:
// Faults the launcher had, each said as what should happen. Most of them first
// show that the same work without the trouble ends well, so that what turns red is
// the trouble and not the test.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeFaultProofTests: XCTestCase {
	private typealias Desk = VHIDReportMainDesk
	private struct Refused: Error {}

	/// A copy that cannot begin gives its numbers back once: a number given back twice closes the file of whoever got it meanwhile.
	func testACopyThatCannotBeginClosesNobodyElsesFile() throws {
		for refused in [false, true] {
			let parent = try OwnedRuntimeFixtureDirectory.create()
			defer { try? FileManager.default.removeItem(at: parent) }
			try AdministratorRoom.run(as: .sameUser) { room in
				var watching = false, taken: Set<Int32> = [], struck: [Int32] = []
				room.answers([.close]) { _, arguments in
					let number = Int32(truncatingIfNeeded: arguments[0])
					guard watching else { return .usual }
					if taken.contains(number) { struck.append(number); return .usual }
					// Given back: another thread opens a file at once, and gets this very number.
					Darwin.close(number)
					let other = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)
					if other != number { dup2(other, number); Darwin.close(other) }
					taken.insert(number)
					return .gives(0)
				}
				do {
					let scratch = try OwnedRuntimeInstallScratch(destination: parent.appendingPathComponent("Copy"), protected: false, afterCreation: { _, _ in
						if refused { watching = true; throw Refused() }
					})
					watching = true
					withExtendedLifetime(scratch) {}
				} catch is Refused {}
				watching = false
				room.check(!taken.isEmpty, "refused: \(refused), its numbers were given back")
				room.equal(struck, [], "refused: \(refused), files of others it closed")
			}
		}
	}

	/// A helper that was asked its purpose and does not answer in time is gone when the launcher gives up, even if it does not listen.
	func testAHelperOutOfTimeIsGoneEvenWhenItDoesNotListen() throws {
		for deaf in [false, true] {
			let before = openDescriptors(), desk = try Desk(), mark = desk.fixture.root.path + "/started"
			defer { VHIDReportFixture.close(since: before) }
			try desk.fixture.writeHelper("\(deaf ? "trap '' TERM" : ":"); echo $$ > '\(mark).new'; mv '\(mark).new' '\(mark)'; exec sleep 60")
			let clock = desk.fixture.system.report.clock
			// The desk's own child is collected with the desk, which a clock that holds it would keep for ever.
			desk.fixture.system.report.clock = { [unowned desk] in if desk.exists(mark) { desk.fixture.wait(seconds: 3) }; return clock() }
			try desk.begin()
			let child = try XCTUnwrap(pid_t(String(contentsOfFile: mark, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
			_ = desk.retire()
			XCTAssertTrue(ends(child), "deaf: \(deaf), the helper is still there")
			collect(child)
			try desk.remove()
		}
	}

	/// The launcher cannot close its own end of the pipe just after it made the helper: the helper, which never ran, is not left there.
	func testAHelperThatIsNotStartedIsNotLeftSuspended() throws {
		let before = openDescriptors(), desk = try Desk(), foreign = Desk.pipe().writer
		defer { VHIDReportFixture.close(since: before) }
		var times = 0, made: pid_t?
		let clock = desk.fixture.system.report.clock
		desk.fixture.system.report.clock = { [unowned desk] in
			times += 1
			if made == nil, desk.operation != nil { made = desk.asked }
			let pipes: [OwnedVHDReportDescriptor] = desk.operation.flatMap { Desk.part($0, "queryDescriptors") } ?? []
			if times == 2 { XCTAssertEqual(pipes.count, 6); if pipes.count == 6 { Desk.replace(pipes[1].number, by: foreign) } }
			return clock()
		}
		try desk.begin()
		// It is still held only when it was left there.
		let child = try XCTUnwrap(made ?? desk.asked, "it was made")
		_ = desk.retire()
		XCTAssertTrue(ends(child), "the helper is still there, suspended")
		collect(child)
		try desk.remove()
	}

	/// A stage says that it is over only when it closed everything, also after its place was lost for one moment.
	func testAStageThatIsOverHoldsNoFile() throws {
		try VHIDReportStageSystem.run { room, system in
			for lost in [false, true] {
				try VHIDReportStageBench.with { bench in
					let (stage, retirement) = try bench.held(), file = bench.file("Info.plist"), numbers = bench.holders(file)
					let place = VHIDReportStageBench.state(bench.support).st_ino
					system.removed = { name in
						if lost && name == "Info.plist" { system.look = { _, value in if value.st_ino == place { value.st_ino += 1 } } }
					}
					let first = stage.retire(after: retirement)
					system.usual()
					room.equal(first, !lost, "lost: \(lost), the first try")
					room.check(!bench.exists(file), "lost: \(lost), the file went")
					let over = stage.retire(after: retirement)
					let open = numbers.filter { fcntl($0, F_GETFD) >= 0 }
					room.check(!numbers.isEmpty, "lost: \(lost), it was held")
					room.check(!over || open.isEmpty, "lost: \(lost), it says that it is over and still holds \(open)")
				}
			}
		}
	}

	/// Whether this process is gone, or only waits to be collected, within some seconds.
	private func ends(_ child: pid_t) -> Bool {
		let limit = Date(timeIntervalSinceNow: 5)
		while Date() < limit {
			let seen = ergopti_owned_program_observe(child)
			if seen.nonlive || seen.error_code != 0 { return true }
			usleep(LauncherTimings.testPoll.microseconds)
		}
		return false
	}
	private func collect(_ child: pid_t) { kill(child, SIGKILL); var status: Int32 = 0; waitpid(child, &status, 0) }
}
#endif
