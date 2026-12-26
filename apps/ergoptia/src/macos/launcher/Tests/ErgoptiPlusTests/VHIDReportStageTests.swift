// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportStageTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Stage Tests
// DESCRIPTION:
// The administrator's helper removes the folder it was copied to, and only that
// one: every file must still be the one it recorded when it started. A folder that
// changed meanwhile stays whole, for nobody knows what it holds.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportStageTests: XCTestCase {
	private typealias Stage = OwnedVirtualHIDDaemonReportStageOwner
	private var fixture: VHIDReportFixture!
	private var files = 0, before: Set<Int32> = []

	override func setUpWithError() throws { before = openDescriptors(); try begin() }
	override func tearDownWithError() throws { try end() }
	private func begin() throws { files = steadyOpenFileCount(); fixture = try VHIDReportFixture() }
	private func renew() throws { try end(); try begin() }
	private func end() throws { try fixture.remove(); fixture = nil; VHIDReportFixture.close(since: before) }
	private func file(_ name: String) -> URL { fixture.helper.appendingPathComponent("Contents/" + name) }
	private func capture(_ request: VHIDReportFixture.Channel.Root.Request) throws -> Stage {
		try offMainThread { [system = fixture.system] in Stage.capture(from: request, in: system) }
	}
	/// Every file of the stage with its text.
	private func contents() throws -> [String: Data] {
		var found: [String: Data] = [:]
		for name in try FileManager.default.subpathsOfDirectory(atPath: fixture.stage.path) {
			let path = fixture.stage.appendingPathComponent(name), kind = try FileManager.default.attributesOfItem(atPath: path.path)[.type] as? FileAttributeType
			found[name] = kind == .typeRegular ? try Data(contentsOf: path) : Data("\(String(describing: kind))".utf8)
		}
		return found
	}

	func testTheStageIsHeldThenRemovedWhole() throws {
		let (root, request, end) = try fixture.meet()
		try fixture.write(String(repeating: "large ", count: 30_000), to: file("Resources/large"))
		let neighbour = fixture.stage.deletingLastPathComponent().appendingPathComponent("neighbour")
		try fixture.write("kept", to: neighbour)
		let stage = try capture(request)
		XCTAssertTrue(stage.captured())
		XCTAssertFalse(stage.retired())
		let retirement = try XCTUnwrap(root.retire())
		XCTAssertTrue(stage.retire(after: retirement))
		XCTAssertTrue(stage.retired()); XCTAssertFalse(stage.captured())
		XCTAssertTrue(stage.retire(after: retirement), "a second end")
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: neighbour.deletingLastPathComponent().path), ["neighbour"])
		end.close(); fixture.meeting?.close()
		assertOpenFiles(comeBackTo: files, "everything is closed")
	}

	func testAStageThatIsNotInOrderIsNotHeld() throws {
		let program = VHIDReportFixture.programName
		let changes: [(String, () throws -> Void)] = [
			("the user", { self.fixture.users = (501, 501) }), ("other words", { self.fixture.system.arguments = { ["helper", "--other"] } }),
			("more words", { self.fixture.system.arguments = { ["helper", VHIDReportFixture.role, "more"] } }),
			("no publisher", { self.fixture.system.installer = { nil } }),
			("no code", { self.fixture.system.surroundings.principal = { (errSecCSStaticCodeNotFound, nil) } }),
			("another neighbour", { try self.fixture.write("", to: self.fixture.stage.appendingPathComponent("extra")) }),
			("another name", {
				try FileManager.default.moveItem(at: self.fixture.helper, to: self.fixture.stage.appendingPathComponent("Other.app"))
				let publisher = self.fixture.system.installer()
				self.fixture.system.installer = { publisher }
			}),
			("a link", { try FileManager.default.createSymbolicLink(atPath: self.file("Resources/link").path, withDestinationPath: "empty") }),
			("two names", { XCTAssertEqual(link(self.file("Resources/empty").path, self.file("Resources/second").path), 0) }),
			("a pipe", { XCTAssertEqual(mkfifo(self.file("Resources/pipe").path, 0o644), 0) }),
			("a file anyone may change", { XCTAssertEqual(chmod(self.file("Resources/empty").path, 0o666), 0) }),
			("a folder of the group", { XCTAssertEqual(chmod(self.file("Resources").path, 0o775), 0) }),
			("a file with more rights", { XCTAssertEqual(chmod(self.file("MacOS/" + program).path, 0o4755), 0) }),
			("another owner", { self.fixture.system.administrator = getuid() + 1 }),
			("another image", { self.fixture.fields[kSecCodeInfoCdHashes as String] = [Data(repeating: 1, count: 20)] }),
			("no hash", { self.fixture.fields[kSecCodeInfoCdHashes as String] = nil }),
			("no program", {
				let publisher = self.fixture.system.installer()
				self.fixture.system.installer = { publisher }
				try FileManager.default.moveItem(at: self.file("MacOS/" + program), to: self.file("MacOS/other"))
			}),
		]
		for (name, change) in changes {
			let (root, request, _) = try fixture.meet()
			try change()
			let before = try contents()
			let stage = try capture(request)
			XCTAssertFalse(stage.captured(), name)
			let retirement = root.retire()
			XCTAssertFalse(stage.retire(after: try XCTUnwrap(retirement)), name)
			XCTAssertFalse(stage.retired(), name)
			XCTAssertEqual(try contents(), before, "\(name): nothing is removed")
			try renew()
		}
		let (root, request, _) = try fixture.meet()
		XCTAssertFalse(Stage.capture(from: request, in: fixture.system).captured(), "the main thread is not blocked")
		_ = root.retire()
		XCTAssertFalse(try capture(request).captured(), "a request that is over")
	}

	func testAStageThatStartedWrongIsNotMadeGood() throws {
		let changes: [(String, () -> Void, () -> Void)] = [
			("the user", { self.fixture.users = (501, 501) }, { self.fixture.users = (0, 0) }),
			("the publisher", {
				let own = self.fixture.system.installer
				self.fixture.system.installer = { let found = own(); self.fixture.publisherUsers = (502, 502); return found }
			}, { self.fixture.publisherUsers = (501, 501) }),
		]
		for (name, wrong, right) in changes {
			let (root, request, _) = try fixture.meet()
			wrong()
			let stage = try capture(request)
			right()
			XCTAssertFalse(stage.captured(), name)
			XCTAssertFalse(stage.retire(after: try XCTUnwrap(root.retire())), name)
			XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.program.path), name)
			try renew()
		}
	}

	func testTheWholeHashOfTheProgramIsAlsoItsHash() throws {
		let (root, request, _) = try fixture.meet()
		fixture.fields[kSecCodeInfoCdHashes as String] = [Data(repeating: 1, count: 20), try VHIDReportFixture.imageHash() + Data(count: 12)]
		let stage = try capture(request)
		XCTAssertTrue(stage.captured())
		XCTAssertTrue(stage.retire(after: try XCTUnwrap(root.retire())))
	}

	func testAStageThatChangedIsLeftAsItIs() throws {
		let changes: [(String, () throws -> Void)] = [
			("a new file", { try self.fixture.write("", to: self.file("Resources/new")) }),
			("a new file beside", { try self.fixture.write("", to: self.fixture.stage.appendingPathComponent("new")) }),
			("another text of the same length", { try Data("Words".utf8).write(to: self.file("Info.plist")) }),
			("a longer text", { try Data("words and words".utf8).write(to: self.file("Info.plist")) }),
			("no more file", { try FileManager.default.removeItem(at: self.file("Info.plist")) }),
			("other rights", { XCTAssertEqual(chmod(self.file("Resources/empty").path, 0o600), 0) }),
			("another file of the same name", {
				try FileManager.default.removeItem(at: self.file("Resources/empty")); try self.fixture.write("", to: self.file("Resources/empty"))
			}),
			("a second name", { XCTAssertEqual(link(self.file("Resources/empty").path, self.fixture.root.path + "/second"), 0) }),
			("another folder of the same name", {
				try FileManager.default.moveItem(at: self.file("Resources"), to: self.file("Old")); try self.fixture.write("", to: self.file("Resources/empty"))
			}),
			("another stage of the same name", {
				try FileManager.default.moveItem(at: self.fixture.stage, to: self.fixture.root.appendingPathComponent("old"))
				try self.fixture.write("", to: self.fixture.stage.appendingPathComponent("mine"))
			}),
			("the user", { self.fixture.users = (501, 501) }), ("the signer", { self.fixture.signer = Data("another".utf8) }),
			("the publisher", { self.fixture.publisherUsers = (502, 502) }), ("the image", { self.fixture.fields[kSecCodeInfoCdHashes as String] = [Data(repeating: 1, count: 20)] }),
		]
		for (name, change) in changes {
			let (root, request, _) = try fixture.meet()
			let stage = try capture(request)
			XCTAssertTrue(stage.captured(), name)
			let retirement = try XCTUnwrap(root.retire())
			try change()
			let before = try contents()
			XCTAssertFalse(stage.retire(after: retirement), name)
			XCTAssertFalse(stage.retired(), name)
			XCTAssertEqual(try contents(), before, "\(name): nothing is removed")
			try renew()
		}
	}

	func testTheStageOutlivesTheRequestOfAnother() throws {
		let (first, _, _) = try fixture.meet()
		let foreign = try XCTUnwrap(first.retire())
		try fixture.closeMeeting()
		let (root, request, _) = try fixture.meet()
		let stage = try capture(request)
		XCTAssertFalse(stage.retire(after: foreign))
		XCTAssertTrue(stage.captured())
		XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.program.path))
		XCTAssertTrue(stage.retire(after: try XCTUnwrap(root.retire())))
	}

	/// What changes while the files go one by one stops the removal there.
	func testALossDuringTheRemovalStopsIt() throws {
		func remove(_ lose: ((Int) -> Void)?) throws -> (gone: Bool, asked: Int, left: Int) {
			let (root, request, _) = try fixture.meet()
			let stage = try capture(request), retirement = try XCTUnwrap(root.retire())
			var asked = 0
			observed = { asked += 1; lose?(asked) }
			defer { observed = nil }
			let gone = stage.retire(after: retirement)
			return (gone, asked, FileManager.default.fileExists(atPath: fixture.stage.path) ? try contents().count + 1 : 0)
		}
		func watch() {
			let users = fixture.system.surroundings.users
			fixture.system.surroundings.users = { [unowned self] in observed?(); return users() }
		}
		watch()
		let whole = try remove(nil)
		XCTAssertTrue(whole.gone); XCTAssertEqual(whole.left, 0)
		XCTAssertGreaterThan(whole.asked, 20)
		for step in 1...whole.asked {
			try renew(); watch()
			let result = try remove { [unowned self] in if $0 == step { fixture.users = (501, 501) } }
			XCTAssertFalse(result.gone, "\(step) of \(whole.asked)")
			if step < whole.asked - 1 { XCTAssertGreaterThan(result.left, 0, "\(step)") }
		}
	}
	private var observed: (() -> Void)?
}
#endif
