// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ReleaseSwapRefusalTests.swift

// ==============================================================================
// MODULE: Release Swap Refusal Tests
// DESCRIPTION:
// The swap of the application by another release, refused before it touches
// anything. This process holds the lease throughout, so a call the role accepts
// answers « already held » instead of becoming the swap's shell.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ReleaseSwapRefusalTests: XCTestCase {
	/// The role's answers: refused arguments, a system refusal, a refused move, a held lease.
	private let malformed: Int32 = 1, unavailable: Int32 = 2, refused: Int32 = 3, held: Int32 = 4
	private var folder: URL!
	private var app: String { folder.path + "/App.app" }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("release-swap-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	/// Calls the role while this process holds the lease of the named application.
	private func lock(app: String? = nil, script: String = "exit 0", pid: String = "10", staged: String? = nil,
					  previous: String? = nil) -> Int32 {
		let app = app ?? self.app
		let lease = Darwin.open(app + ".release-lock", O_RDWR | O_CREAT | O_NONBLOCK, 0o600)
		defer { Darwin.close(lease) }
		var kind = stat()
		// A Mac locks no pipe.
		if lease >= 0, fstat(lease, &kind) == 0, (kind.st_mode & S_IFMT) == S_IFREG {
			XCTAssertEqual(ergoptiFlock(lease, LOCK_EX | LOCK_NB), 0)
		}
		return ReleaseRenameWorker.run(arguments: ["launcher", kReleaseRenameFlag, "lock", app, script, pid,
			staged ?? folder.path + "/Staged.app", previous ?? app + ".previous"])
	}

	/// What a body writes on one of the standard streams.
	private func captured(_ stream: Int32, _ body: () -> Void) throws -> String {
		let file = folder.path + "/captured"
		let writing = Darwin.open(file, O_RDWR | O_CREAT | O_TRUNC, 0o600), saved = dup(stream)
		dup2(writing, stream)
		body()
		dup2(saved, stream)
		Darwin.close(saved)
		Darwin.close(writing)
		return try String(contentsOfFile: file, encoding: .utf8)
	}

	func testASecondSwapWaitsForNothingAndSaysWhy() throws {
		let filesBefore = openFileCount()
		var status: Int32 = 0
		let text = try captured(STDERR_FILENO) { status = lock() }
		XCTAssertEqual(status, held)
		XCTAssertEqual(text, "Another release replacement owns the installation lease.\n")
		XCTAssertEqual(openFileCount(), filesBefore)
	}

	func testEachArgumentOfASwapIsChecked() {
		for pid in ["9", "90", "4242"] { XCTAssertEqual(lock(pid: pid), held, pid) }
		for pid in ["", "0", "01", "-1", "1x", "1:", "1/", " 1"] { XCTAssertEqual(lock(pid: pid), malformed, pid) }
		XCTAssertEqual(lock(script: "a\u{1}b"), held)
		for script in ["", "a\0b"] { XCTAssertEqual(lock(script: script), malformed) }
		for staged in ["Staged.app", "/", folder.path + "/Staged.app/", folder.path + "/..", "/a\0b"] {
			XCTAssertEqual(lock(staged: staged), malformed, staged)
		}
		for previous in [app, app + ".previous2", folder.path + "/Other.app.previous"] {
			XCTAssertEqual(lock(previous: previous), malformed, previous)
		}
		// The lease of « folder/ » would be a hidden file inside it, not a sibling of an application.
		XCTAssertEqual(lock(app: folder.path + "/"), malformed)
	}

	func testALeaseThatIsNotAPrivateEmptyFileIsRefused() throws {
		let lease = app + ".release-lock"
		let changes: [(String, () throws -> Void)] = [
			("readable by others", { XCTAssertEqual(chmod(lease, 0o644), 0) }),
			("not empty", { try Data("x".utf8).write(to: URL(fileURLWithPath: lease)) }),
			("a second name", { XCTAssertEqual(link(lease, lease + "2"), 0) }),
			("a link", {
				XCTAssertEqual(rename(lease, lease + "2"), 0)
				XCTAssertEqual(symlink(lease + "2", lease), 0)
			}),
			("a pipe", {
				XCTAssertEqual(unlink(lease), 0)
				XCTAssertEqual(mkfifo(lease, 0o600), 0)
			}),
			("a folder", {
				XCTAssertEqual(unlink(lease), 0)
				XCTAssertEqual(mkdir(lease, 0o600), 0)
			}),
		]
		let filesBefore = openFileCount()
		for (name, change) in changes {
			XCTAssertEqual(lock(), held)
			try change()
			XCTAssertEqual(lock(), unavailable, name)
			try? FileManager.default.removeItem(atPath: lease)
			unlink(lease + "2")
		}
		XCTAssertEqual(lock(app: folder.path + "/absent/App.app"), unavailable)
		XCTAssertEqual(openFileCount(), filesBefore, "a refusal closes what it opened")
	}

	// MARK: - The exclusive move

	private func run(_ arguments: String...) -> Int32 {
		ReleaseRenameWorker.run(arguments: ["launcher", kReleaseRenameFlag] + arguments)
	}

	func testAMoveNeedsBothFoldersAndNamesTheReasonOfARefusal() throws {
		let source = folder.path + "/source", destination = folder.path + "/destination"
		try FileManager.default.createDirectory(atPath: source, withIntermediateDirectories: false)
		let filesBefore = openFileCount()
		XCTAssertEqual(run("copy", source, destination), malformed)
		XCTAssertEqual(run("move", folder.path + "/absent/a", destination), unavailable)
		XCTAssertEqual(run("move", source, folder.path + "/absent/a"), unavailable)
		try FileManager.default.createDirectory(atPath: destination, withIntermediateDirectories: false)
		var status: Int32 = 0
		let text = try captured(STDERR_FILENO) { status = run("move", source, destination) }
		XCTAssertEqual(status, refused)
		XCTAssertEqual(text, "Exclusive release rename refused (errno \(EEXIST)).\n")
		XCTAssertEqual(rmdir(destination), 0)
		XCTAssertEqual(run("move", source, destination), 0)
		XCTAssertTrue(FileManager.default.fileExists(atPath: destination))
		XCTAssertEqual(openFileCount(), filesBefore)
	}

	/// A copy would leave two releases behind when it stops halfway: only a rename is tried.
	func testAMoveToAnotherDiskIsNeverTried() throws {
		let source = folder.path + "/source"
		try FileManager.default.createDirectory(atPath: source, withIntermediateDirectories: false)
		XCTAssertEqual(run("move", source, "/dev/release"), unavailable, "devices live on a disk of their own")
		XCTAssertEqual(run("move", "/dev", "/dev/release"), unavailable, "a disk's own folder does not move")
		XCTAssertTrue(FileManager.default.fileExists(atPath: source))
	}

	func testTheProbeAnswersItsOwnNameAndOnlyThisRoleAnswers() throws {
		var status: Int32 = 1
		XCTAssertEqual(try captured(STDOUT_FILENO) { status = run("probe") }, "--release-rename\n")
		XCTAssertEqual(status, 0)
		XCTAssertEqual(ReleaseRenameWorker.run(arguments: ["launcher", "--other", "probe"]), malformed)
		XCTAssertTrue(ReleaseRenameWorker.handles(arguments: ["launcher", "--release-rename"]))
		XCTAssertFalse(ReleaseRenameWorker.handles(arguments: ["launcher"]))
	}
}
