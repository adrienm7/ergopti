// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InstalledPhysicalSourceWordsTests.swift

// ==============================================================================
// MODULE: Installed Physical Source Words Tests
// DESCRIPTION:
// Which words of the capture program the bridge takes for its own end, what it
// still forwards after a word it refused, and how much it holds while the other
// side does not read.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

extension InstalledPhysicalSourceBoundaryTests {
	private func words(preparation: String, incarnation: String = "one", cohort: String = "3") -> (String, String) {
		(#"{"version":1,"kind":"prepared","coverage":"pending","incarnation":"\#(incarnation)","preparation":"\#(preparation)"}"#,
			#"{"version":1,"kind":"cohort_retired","incarnation":"\#(incarnation)","preparation":"\#(preparation)","cohort":"\#(cohort)"}"#)
	}

	func testEveryDigitIsANumber() throws {
		let (one, two) = words(preparation: "109", cohort: "90")
		XCTAssertEqual(try run(say(one, two)).exit, 0)
	}

	/// Both words agree here, so only the form of the value can refuse them.
	func testAValueBothWordsShareMustStillBeANumberAndAName() throws {
		let refused: [(String, String)] = [("+7", "one"), ("07", "one"), ("7x", "one"), ("", "one"),
			("99999999999999999999", "one"), ("7", "")]
		for (preparation, incarnation) in refused {
			let (one, two) = words(preparation: preparation, incarnation: incarnation)
			XCTAssertEqual(try run(say(one, two)).exit, 70, "\(preparation)/\(incarnation)")
			try renew()
		}
	}

	func testARefusedRetirementIsNotAnEnd() throws {
		let refusal = #"{"version":1,"kind":"cohort_retirement_refused","incarnation":"one","preparation":"7","cohort":"3"}"#
		XCTAssertEqual(try run(say(prepared, refusal, retired)).exit, 70)
	}

	func testARefusedWordCannotBeMadeGoodByALaterOne() throws {
		let badPreparation = prepared.replacingOccurrences(of: "\"7\"", with: "\"x\"")
		let badCohort = retired.replacingOccurrences(of: "\"3\"", with: "\"x\"")
		for lines in [[badPreparation, prepared, retired], [prepared, badCohort, retired]] {
			let script = lines.map { say($0) }.joined(separator: "; sleep 0.3; ")
			XCTAssertEqual(try run(script).exit, 70, lines.joined())
			try renew()
		}
	}

	func testNothingIsForwardedAfterALineThatIsNotAWord() throws {
		let later = #"{"kind":"later"}"#
		let (said, exit) = try run("\(say(prepared)); sleep 0.3; \(say("x")); sleep 0.3; \(say(later))")
		XCTAssertEqual(exit, 70)
		XCTAssertEqual(said, [prepared])
	}

	func testAWordBegunAfterTheEndSpoilsIt() throws {
		let script = "\(say(prepared, retired)); sleep 0.3; printf '%s' '{\"kind\"'"
		XCTAssertEqual(try run(script).exit, 70)
	}

	func testAComplaintAfterTheEndSpoilsIt() throws {
		// The program ignores the request to stop, so its status stays a clean one.
		let script = "trap '' TERM\n\(say(prepared, retired)); sleep 0.3; echo x >&2"
		XCTAssertEqual(try run(script).exit, 70)
	}

	/// A line of exactly this many bytes, its end included.
	private func line(_ length: Int) -> String {
		let start = #"{"kind":"key","pad":""#, end = #""}"#
		return start + String(repeating: "a", count: length - start.count - end.count - 1) + end
	}

	func testTheLongestLineIsSixtyFourKilobytesWithItsEnd() throws {
		for (length, status) in [(65_536, Int32(0)), (65_537, Int32(70)), (70_000, Int32(70))] {
			let long = line(length)
			try Data((long + "\n").utf8).write(to: folder.appendingPathComponent("long"))
			let (said, exit) = try run("\(say(prepared)); cat long; sleep 0.3; \(say(retired))")
			XCTAssertEqual(exit, status, "\(length)")
			// One byte over, only the end of the line is missing from what was already passed on.
			if length != 65_537 { XCTAssertEqual(said.contains(long), status == 0, "\(length)") }
			try renew()
		}
	}

	private func flood(_ lines: Int) throws {
		let filler = line(1000)
		try Data((0..<lines).map { _ in filler + "\n" }.joined().utf8).write(to: folder.appendingPathComponent("flood"))
	}

	/// A reader that reads nothing for this many turns of the tests' poll.
	private func stayAway(polls: Int) {
		for _ in 0..<polls { usleep(LauncherTimings.testPoll.microseconds) }
	}

	func testAReaderThatIsSlowLosesNothing() throws {
		try flood(72)
		var slept = false
		let (said, exit) = try run("\(say(prepared)); cat flood; \(say(retired))", react: { _ in
			if !slept { slept = true; self.stayAway(polls: 50) }
			return nil
		})
		XCTAssertEqual(exit, 0)
		XCTAssertEqual(said.count, 74)
		XCTAssertEqual(said.last, retired)
	}

	func testAReaderThatStaysAwayIsNotServedWithoutEnd() throws {
		try flood(400)
		var slept = false
		let (said, exit) = try run("trap '' TERM\n\(say(prepared)); cat flood; \(say(retired))", react: { _ in
			if !slept { slept = true; self.stayAway(polls: 200) }
			return nil
		})
		XCTAssertEqual(exit, 70)
		XCTAssertLessThan(said.count, 402)
	}
}
#endif
