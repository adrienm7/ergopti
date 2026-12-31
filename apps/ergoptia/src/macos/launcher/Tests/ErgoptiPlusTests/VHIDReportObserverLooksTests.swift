// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverLooksTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer Looks Tests
// DESCRIPTION:
// The helper works with the administrator's rights on files and a socket that are
// not its own, so it looks at everything it holds again after each step and before
// the next. Whatever is lost at one of these looks stops it there: nothing more is
// opened, reached, asked, read or answered.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverLooksTests: XCTestCase {
	private typealias Scene = VHIDReportObserverScene
	private static let looksOfOneReport = 57

	/// What changed from one sight to the next, in words.
	private func step(_ old: Scene.Sight, _ new: Scene.Sight) -> [String] {
		var steps: [String] = []
		if new.files > old.files { steps.append("file") }
		if new.files < old.files { steps.append("closed") }
		if new.sockets > old.sockets { steps.append("socket") }
		if new.patient && !old.patient { steps.append("no waiting") }
		if new.reached && !old.reached { steps.append("reached") }
		if new.peers > 0 && old.peers == 0 { steps.append("who") }
		if new.codes > old.codes { steps.append("signature") }
		if new.runs > old.runs { steps.append("still it") }
		if old.unread > new.unread && old.reached && new.reached { steps.append("read") }
		if new.answered > old.answered { steps.append("answered") }
		return steps
	}

	/// Each step is alone between two looks. The number is how often the helper looked since the step before: at
	/// least before and after each of the three reads of the program and the one of its description, and at both
	/// ends of each check of the daemon.
	func testEverythingIsLookedAtAgainBetweenTwoSteps() throws {
		let checked: [(String, Int)] = [("still it", 2)]
		var expected: [(String, Int)] = [
			("file", 3), ("file", 1), // The vendor's folder, the folder of the socket.
			("file", 4), ("file", 1), ("file", 2), // The same folder for the program, its own, the program.
			("file", 9), ("file", 1), ("file", 2), // Again for its description.
			("socket", 5), ("socket", 1), ("no waiting", 3), ("reached", 3), ("who", 1), ("signature", 1),
		]
		expected += [("still it", 1), ("still it", 2), ("still it", 2), ("read", 1), ("still it", 1)]
		expected += checked
		expected += [("read", 1), ("still it", 1)]
		expected += checked
		expected += checked
		expected += [("answered", 1), ("still it", 1)]
		expected += checked
		expected += [("closed", 1)]
		try Scene.play { scene in
			XCTAssertEqual(try scene.look(), "report")
			var seen: [(String, Int)] = [], last = 0
			for index in 1..<scene.sights.count {
				let steps = step(scene.sights[index - 1], scene.sights[index])
				XCTAssertLessThanOrEqual(steps.count, 1, "\(steps) without a look between them")
				guard let one = steps.first else { continue }
				seen.append((one, index + 1 - (last == 0 ? 0 : last)))
				last = index + 1
			}
			XCTAssertEqual(seen.map { "\($0.0) \($0.1)" }, expected.map { "\($0.0) \($0.1)" })
			XCTAssertEqual(scene.looks, Self.looksOfOneReport)
		}
	}

	/// The helper loses its rights as soon as a look is over: at most the step that look allowed still happens.
	func testRightsLostAtAnyLookStopTheNextStep() throws {
		for number in 1...Self.looksOfOneReport {
			try Scene.play { scene in
				scene.isNoting = false
				var lost: Scene.Sight?, noticed: Scene.Sight?
				scene.atLook = { now in
					guard now == number else { return }
					lost = scene.now()
					scene.fixture.users = (501, 501)
					scene.afterwards = { noticed = scene.now() }
				}
				// The last two looks have nothing after them that needs a right.
				XCTAssertEqual(try scene.look(), number > Self.looksOfOneReport - 2 ? "report" : "unavailable authority", "\(number)")
				XCTAssertEqual(scene.looks, max(number, number == Self.looksOfOneReport - 1 ? number + 1 : number), "\(number)")
				if let lost, let noticed { XCTAssertLessThanOrEqual(step(lost, noticed).count, 1, "\(number)") }
				XCTAssertEqual(scene.now().files + scene.now().sockets, 0, "\(number): everything is closed")
			}
		}
	}

	/// The vendor's folder changes at a look: that look sees it, and nothing is asked any more.
	func testAChangeOfTheFolderIsSeenByTheVeryLook() throws {
		// While the files are opened and read, and then around each kind of step.
		for number in Array(3...19) + [28, 29, 30, 32, 34, 35, 36, 38, 43, 49, 53, 56] {
			try Scene.play { scene in
				scene.isNoting = false
				var changed: Scene.Sight?
				scene.atLook = { now in
					guard now == number else { return }
					changed = scene.now()
					XCTAssertEqual(chmod(scene.fixture.vendor.path, 0o711), 0)
				}
				let answer = try scene.look()
				XCTAssertEqual(answer, "unavailable identity", "\(number)")
				// The first look at a path is only one at the rights: the folder is then opened, and seen to have changed.
				XCTAssertEqual(scene.looks, [7, 19].contains(number) ? number + 1 : number, "\(number)")
				XCTAssertEqual(scene.asked.runs, changed?.runs, "\(number)")
				XCTAssertEqual(scene.now().answered, changed?.answered, "\(number)")
			}
		}
	}

	func testAStopAtAnyLookIsHeard() throws {
		for number in stride(from: 1, through: Self.looksOfOneReport, by: 4) {
			try Scene.play { scene in
				scene.isNoting = false
				scene.atLook = { if $0 == number { scene.observer?.stop() } }
				let answer = try scene.look()
				XCTAssertEqual(answer, number == Self.looksOfOneReport ? "report" : "unavailable stopped", "\(number)")
				XCTAssertEqual(scene.looks, number, "\(number)")
			}
		}
	}

	func testTimeThatRunsOutAtAnyLookEndsIt() throws {
		for number in stride(from: 1, through: Self.looksOfOneReport, by: 4) {
			try Scene.play { scene in
				scene.isNoting = false
				scene.atLook = { if $0 == number { scene.fixture.wait(seconds: 3) } }
				XCTAssertEqual(try scene.look(), "unavailable deadline", "\(number)")
				XCTAssertEqual(scene.looks, number, "\(number)")
			}
		}
	}
}
#endif
