// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverFaultTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer Fault Tests
// DESCRIPTION:
// The system refuses something in the middle of a look at the daemon: a file, a
// read, a socket. The helper names the first thing that went wrong, stops there
// and gives everything back.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import CryptoKit
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverFaultTests: XCTestCase {
	private typealias Scene = VHIDReportObserverScene

	/// Leaves this process no number for another file, until the answer is called.
	private func refuseNewFiles() -> () -> Void {
		var usual = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &usual), 0)
		let free = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)
		XCTAssertGreaterThanOrEqual(free, 0)
		Darwin.close(free)
		var lowered = usual
		lowered.rlim_cur = rlim_t(free)
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &lowered), 0)
		return { var usual = usual; XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &usual), 0) }
	}

	func testAFileThatCannotBeOpenedEndsTheLook() throws {
		// The look just before each: the vendor's folder, the socket's, the program, the socket and its witness.
		for (name, number) in [("the first folder", 2), ("a folder", 3), ("a file", 10), ("the socket", 27), ("its witness", 28)] {
			try Scene.play { scene in
				var restore: (() -> Void)?
				scene.atLook = { if $0 == number { restore = self.refuseNewFiles() } }
				let answer = try scene.look()
				restore?()
				XCTAssertEqual(answer, "unavailable transport", name)
				XCTAssertEqual(scene.looks, number, name)
				XCTAssertEqual(scene.now().files + scene.now().sockets, 0, name)
			}
		}
	}

	/// A program started without its usual files gives the first one it opens the number 0.
	func testTheNumberZeroIsAFileLikeAnother() throws {
		let input = Darwin.dup(STDIN_FILENO)
		defer { if input >= 0 { XCTAssertEqual(Darwin.dup2(input, STDIN_FILENO), STDIN_FILENO); Darwin.close(input) } }
		try Scene.play { scene in
			var taken = false
			scene.atLook = { number in
				if number == 2 { Darwin.close(STDIN_FILENO) }
				if number == 3 { taken = Darwin.fcntl(STDIN_FILENO, F_GETFD) != -1 }
			}
			XCTAssertEqual(try scene.look(), "report")
			XCTAssertTrue(taken)
			XCTAssertEqual(Darwin.fcntl(STDIN_FILENO, F_GETFD), -1, "and it is closed again")
		}
	}

	/// The same file under the same number, but opened to be written: it is held, and cannot be read.
	func testAProgramThatCannotBeReadIsNotVerified() throws {
		// Before each of its three reads.
		for number in [12, 14, 16] {
			try Scene.play { scene in
				let path = scene.fixture.vendor.path + "/App/daemon"
				scene.atLook = { now in
					guard now == number, let held = scene.descriptor(of: "App/daemon") else { return }
					let other = Darwin.open(path, O_WRONLY | O_CLOEXEC)
					XCTAssertEqual(Darwin.dup2(other, held), held)
					Darwin.close(other)
				}
				XCTAssertEqual(try scene.look(), "unavailable signature", "\(number)")
				XCTAssertEqual(scene.looks, number + 1, "\(number)")
			}
		}
	}

	/// The vendor's program with exactly this many bytes; the answer and how often the helper looked.
	private func look(atProgramOf size: Int, announced: Int? = nil) throws -> (answer: String, looks: Int) {
		try Scene.play { scene in
			let text = String(repeating: "d", count: size)
			try scene.fixture.write(text, to: scene.fixture.vendor.appendingPathComponent("App/daemon"))
			scene.fixture.system.vendor.entries["App/daemon"] = (false, announced ?? size, SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined())
			return (try scene.look(), scene.looks)
		}
	}

	/// The helper reads at most 64 KiB of a file between two looks at it.
	func testALongProgramIsLookedAtAroundEveryPiece() throws {
		let piece = 64 * 1024, one = try look(atProgramOf: 1)
		XCTAssertEqual(one.answer, "report")
		for (size, pieces) in [(piece, 1), (piece + 1, 2), (2 * piece, 2), (2 * piece + 1, 3)] {
			let long = try look(atProgramOf: size)
			XCTAssertEqual(long.answer, "report", "\(size)")
			XCTAssertEqual(long.looks - one.looks, 2 * (pieces - 1), "before and after each piece of \(size)")
		}
		XCTAssertEqual(try look(atProgramOf: piece, announced: piece + 1).answer, "unavailable signature")
	}

	/// Each refusal has its own word, and the helper asks nothing after it.
	func testTheFirstThingWrongIsTheOneNamed() throws {
		func path(_ scene: Scene, _ name: String) -> String { scene.fixture.vendor.path + "/" + name }
		let cases: [(String, (Scene) throws -> Void, String, Int)] = [
			("a vendor's folder anyone may write", { XCTAssertEqual(chmod(path($0, ""), 0o722), 0) }, "unavailable endpoint", 2),
			("a vendor's folder of another", { $0.fixture.system.administrator = getuid() + 1 }, "unavailable endpoint", 2),
			("a program anyone may write", { XCTAssertEqual(chmod(path($0, "App/daemon"), 0o622), 0) }, "unavailable identity", 10),
			("a folder in the program's place", {
				XCTAssertEqual(unlink(path($0, "App/daemon")), 0); XCTAssertEqual(mkdir(path($0, "App/daemon"), 0o755), 0)
			}, "unavailable identity", 10),
			("a description anyone may write", { XCTAssertEqual(chmod(path($0, "App/Info.plist"), 0o666), 0) }, "unavailable identity", 22),
			("a program unknown to the list", { $0.fixture.system.vendor.entries["App/daemon"] = nil }, "unavailable signature", 6),
			("another program", { try $0.fixture.write(String(repeating: "Daemon ", count: 20_000), to: URL(fileURLWithPath: path($0, "App/daemon"))) }, "unavailable signature", 17),
			("no program", { XCTAssertEqual(unlink(path($0, "App/daemon")), 0) }, "unavailable transport", 10),
			("another description", { try $0.fixture.write("Vendor", to: URL(fileURLWithPath: path($0, "App/Info.plist"))) }, "unavailable signature", 25),
			("no code", { $0.fixture.system.guest = { _ in nil } }, "unavailable signature", 36),
			("a code of no file", { $0.fixture.fileStatus = errSecCSStaticCodeNotFound }, "unavailable signature", 36),
			("another signer", { $0.fixture.daemonStatus = errSecCSReqFailed }, "unavailable signature", 36),
			("no signature", { $0.fixture.daemonFields[kSecCodeInfoCMS as String] = Data() }, "unavailable signature", 36),
			("nobody", { $0.fixture.peer = { _ in nil } }, "unavailable identity", 35),
			("another user", { $0.fixture.peer = { var found = $0; found.uid += 1; return found } }, "unavailable identity", 35),
		]
		for (name, change, answer, looks) in cases {
			try Scene.play { scene in
				try change(scene)
				XCTAssertEqual(try scene.look(), answer, name)
				XCTAssertEqual(scene.looks, looks, name)
				XCTAssertEqual(scene.now().files + scene.now().sockets, 0, name)
			}
		}
	}

	/// A path the helper does not understand is not even begun.
	func testAPathThatIsNotExactOpensNothing() throws {
		for endpoint in ["rootonly/d.sock", "/", "", "/./rootonly/d.sock", "/rootonly/../rootonly/d.sock", "/rootonly/.", "/rootonly/.."] {
			try Scene.play { scene in
				scene.fixture.system.vendor.endpoint = endpoint
				XCTAssertEqual(try scene.look(), "unavailable transport", endpoint)
				XCTAssertEqual(scene.looks, 1, "\(endpoint): nothing was looked at")
			}
		}
	}

	/// Others may not write to the socket; what else they may do with it does not matter in its closed folder.
	func testOnlyTheRightToWriteTheSocketCounts() throws {
		for (mode, answer) in [(0o701, "report"), (0o744, "report"), (0o620, "unavailable endpoint"), (0o602, "unavailable endpoint")] as [(mode_t, String)] {
			try Scene.play { scene in
				XCTAssertEqual(chmod(scene.fixture.socketPath, mode), 0)
				XCTAssertEqual(try scene.look(), answer, String(mode, radix: 8))
			}
		}
	}

	/// The rights of the socket itself belong to nobody's name: only the connection must stay the same.
	func testTheOpenSocketMayChangeItsOwnMode() throws {
		try Scene.play { scene in
			// Not every system lets a socket have one.
			scene.atLook = { if $0 == 38, let first = scene.sockets.first { _ = Darwin.fchmod(first, 0o700) } }
			XCTAssertEqual(try scene.look(), "report")
		}
	}
}
#endif
