// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportStageResumeTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Stage Resume Tests
// DESCRIPTION:
// The helper removes its stage as the administrator, one file at a time. A removal
// that was stopped goes on later; what was put in the place of a file or of a
// folder between two looks is not removed.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportStageResumeTests: XCTestCase {
	private typealias Stage = OwnedVirtualHIDDaemonReportStageOwner
	private var fixture: VHIDReportFixture!
	private var before: Set<Int32> = []
	/// What happens when the helper asks who it runs as, which it does before and during each step.
	private var moment: (() -> Void)?

	override func setUpWithError() throws {
		before = openDescriptors()
		fixture = try VHIDReportFixture()
		let users = fixture.system.surroundings.users
		fixture.system.surroundings.users = { [unowned self] in moment?(); return users() }
	}
	override func tearDownWithError() throws { moment = nil; try fixture.remove(); fixture = nil; VHIDReportFixture.close(since: before) }

	private func file(_ name: String) -> URL { fixture.helper.appendingPathComponent("Contents/" + name) }
	private func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: file(name).path) }
	private func capture(_ request: VHIDReportFixture.Channel.Root.Request) throws -> Stage {
		try offMainThread { [system = fixture.system] in Stage.capture(from: request, in: system) }
	}
	private func held() throws -> (Stage, VHIDReportFixture.Channel.Root.Retirement) {
		let (root, request, _) = try fixture.meet()
		let stage = try capture(request)
		XCTAssertTrue(stage.captured())
		return (stage, try XCTUnwrap(root.retire()))
	}
	/// Does this once, at the given question after the condition first holds.
	private func once(when condition: @escaping () -> Bool, question: Int = 1, do change: @escaping () -> Void) {
		var asked = 0
		moment = { [unowned self] in
			guard condition() else { return }
			asked += 1
			if asked == question { moment = nil; change() }
		}
	}
	/// The descriptors this process holds on the file with this number.
	private func descriptors(of number: ino_t) -> [Int32] {
		openDescriptors().subtracting(before).filter { var value = stat(); return fstat($0, &value) == 0 && value.st_ino == number }
	}

	func testARemovalThatWasStoppedGoesOnLater() throws {
		let (stage, retirement) = try held()
		once(when: { !self.exists("Resources/empty") }) { self.fixture.users = (501, 501) }
		XCTAssertFalse(stage.retire(after: retirement))
		XCTAssertFalse(stage.retired())
		XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.program.path))
		fixture.users = (0, 0)
		XCTAssertTrue(stage.retire(after: retirement), "what is already gone is not looked for again")
		XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.stage.path))
		XCTAssertTrue(stage.retired())
	}

	/// The copy of the program kept for the whole removal is its proof: without it nothing more is removed.
	func testARemovalDoesNotGoOnWithoutItsProgram() throws {
		var value = stat()
		XCTAssertEqual(lstat(fixture.program.path, &value), 0)
		let number = value.st_ino
		let (stage, retirement) = try held()
		once(when: { !self.exists("MacOS") }) { self.fixture.users = (501, 501) }
		XCTAssertFalse(stage.retire(after: retirement))
		fixture.users = (0, 0)
		let kept = descriptors(of: number)
		XCTAssertFalse(kept.isEmpty, "the removed program is still held")
		kept.forEach { _ = Darwin.close($0) }
		XCTAssertFalse(stage.retire(after: retirement))
		XCTAssertTrue(exists("Info.plist"))
	}

	/// The folder is compared, then compared again just before it is removed.
	func testAFolderPutInThePlaceOfAnotherIsNotRemoved() throws {
		let (stage, retirement) = try held()
		let folder = file("Resources").path, aside = fixture.root.path + "/aside"
		let emptied = { !self.exists("Resources/empty") && self.exists("Resources") }
		once(when: emptied, question: 2) {
			XCTAssertEqual(rename(folder, aside), 0)
			XCTAssertEqual(mkdir(folder, 0o755), 0)
			XCTAssertEqual(chmod(folder, 0o755), 0)
		}
		XCTAssertFalse(stage.retire(after: retirement))
		XCTAssertTrue(FileManager.default.fileExists(atPath: aside), "the change happened")
		XCTAssertTrue(exists("Resources"), "the other folder is not the helper's to remove")
	}

	func testAChangeAboveTheStageWhileAFileIsReadAgainStopsBeforeIt() throws {
		let (stage, retirement) = try held()
		let support = fixture.stage.deletingLastPathComponent().path
		once(when: { !self.exists("MacOS") }, question: 2) { XCTAssertEqual(chmod(support, 0o700), 0) }
		XCTAssertFalse(stage.retire(after: retirement))
		XCTAssertTrue(exists("Info.plist"))
		XCTAssertFalse(stage.retired())
	}

	/// The helper's right to its own program could not be given back: nothing is removed, and the stage is not held.
	func testAPublisherThatCannotBeClosedEndsTheStage() throws {
		var value = stat()
		XCTAssertEqual(lstat(fixture.program.path, &value), 0)
		let number = value.st_ino
		var asked: Int?, publishers: Set<Int32> = []
		let installer = fixture.system.installer
		fixture.system.installer = { [unowned self] in
			let opened = Set(descriptors(of: number)), found = installer()
			publishers = Set(descriptors(of: number)).subtracting(opened)
			return found
		}
		let answer = fixture.system.surroundings.system.staticCode
		fixture.system.surroundings.system.staticCode = { code in
			// The removal asks for the helper's code twice before it takes a file: who signed it, then its image.
			asked = asked.map { $0 + 1 }
			if asked == 2 { publishers.forEach { _ = Darwin.close($0) } }
			return answer(code)
		}
		let (root, request, _) = try fixture.meet()
		let stage = try capture(request)
		XCTAssertTrue(stage.captured())
		XCTAssertEqual(publishers.count, 1, "the publisher's own hold on the program")
		let retirement = try XCTUnwrap(root.retire())
		asked = 0
		XCTAssertFalse(stage.retire(after: retirement))
		XCTAssertFalse(stage.captured(), "it is not held any more")
		XCTAssertFalse(stage.retired())
		XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.program.path))
	}

	func testALauncherLostAtTheEndOfTheCaptureLeavesItIncomplete() throws {
		let (root, request, _) = try fixture.meet()
		var lost = false
		let answer = fixture.system.surroundings.system.staticCode
		fixture.system.surroundings.system.staticCode = { [unowned self] code in
			if lost { fixture.launcherSigner = Data("another".utf8) }
			return answer(code)
		}
		// The last step of a capture asks for the helper's own code.
		var questions = 0
		moment = { questions += 1; lost = questions > 3 }
		let stage = try capture(request)
		moment = nil
		fixture.launcherSigner = fixture.signer
		XCTAssertFalse(stage.captured())
		XCTAssertFalse(stage.retire(after: try XCTUnwrap(root.retire())))
		XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.program.path))
	}

	func testWhatStandsBesideTheStageDoesNotPreventItsRemoval() throws {
		let beside = fixture.stage.deletingLastPathComponent().appendingPathComponent("Runtime")
		try FileManager.default.createDirectory(at: beside, withIntermediateDirectories: false)
		XCTAssertEqual(mkfifo(beside.path + "/pipe", 0o644), 0)
		let (stage, retirement) = try held()
		XCTAssertTrue(stage.retire(after: retirement))
		XCTAssertTrue(FileManager.default.fileExists(atPath: beside.path + "/pipe"))
	}

	func testAFileCutShortWhileItIsReadIsNotHeld() throws {
		let large = file("Resources/large")
		try fixture.write(String(repeating: "large ", count: 2_000_000), to: large)
		let (root, request, _) = try fixture.meet()
		var questions = 0
		moment = { questions += 1; if questions == 150 { XCTAssertEqual(truncate(large.path, 1), 0) } }
		let stage = try capture(request)
		moment = nil
		XCTAssertGreaterThanOrEqual(questions, 150)
		XCTAssertFalse(stage.captured())
		XCTAssertFalse(stage.retire(after: try XCTUnwrap(root.retire())))
	}
}
#endif
