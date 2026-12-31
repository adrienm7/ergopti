// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportStageCaptureTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Stage Capture Tests
// DESCRIPTION:
// The helper holds each file of its stage before it may remove any. What was wrong
// for one moment only of that work, or is not a file it accepts, leaves the stage
// not held for good: a stage is never held on a look that failed once.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportStageCaptureTests: XCTestCase {
	private typealias Bench = VHIDReportStageBench

	func testWhatWasWrongOnlyAtTheStartIsStillRefused() throws {
		let cases: [(String, (Bench) -> Void)] = [
			("the user", { bench in bench.when({ true }, [{ bench.fixture.users = (501, 501) }, { bench.fixture.users = (0, 0) }]) }),
			("the launcher", { bench in
				let installer = bench.fixture.system.installer
				bench.when({ true }, [{ bench.fixture.launcherSigner = Data("another".utf8) }])
				bench.fixture.system.installer = { bench.fixture.launcherSigner = bench.fixture.signer; return installer() }
			}),
			("the publisher", { bench in
				let installer = bench.fixture.system.installer, principal = bench.fixture.system.surroundings.principal
				bench.fixture.system.installer = { let found = installer(); bench.fixture.publisherUsers = (502, 502); return found }
				bench.fixture.system.surroundings.principal = { bench.fixture.publisherUsers = (501, 501); return principal() }
			}),
		]
		for (name, change) in cases {
			try Bench.with { bench in
				let whole = bench.left()
				XCTAssertFalse(try bench.captures { change(bench) }, name)
				XCTAssertEqual(bench.left(), whole, name)
			}
		}
		XCTAssertTrue(try Bench.with { try $0.captures {} }, "nothing was wrong")
	}

	/// Each loss lasts from one question to the next: the look between the two must have seen it.
	func testALossOfOneMomentWhileTheStageIsReadIsNotForgotten() throws {
		var undo: () -> Void = {}
		let restore = { undo() }, wait = {}
		let cases: [(String, (Bench) -> Void)] = [
			("the folder above, before a file is opened", { bench in
				bench.when({ bench.isHeld(bench.contents) }, [{ undo = bench.narrow() }, restore])
			}),
			("the folder above, while a file is read", { bench in
				bench.when({ bench.isHeld(bench.file("Info.plist")) }, [wait, { undo = bench.narrow() }, restore])
			}),
			("a held folder above, between two files", { bench in
				bench.when({ bench.isHeld(bench.file("Info.plist")) }, [wait, { undo = bench.swap(bench.stage, for: bench.fixture.root.path) }, restore])
			}),
			("the file, while it is read", { bench in
				bench.when({ bench.isHeld(bench.file("large")) }, [{ undo = bench.swap(bench.file("large"), for: bench.fixture.root.path + "/copy") }, restore])
			}),
			("the file, between two reads", { bench in
				bench.when({ bench.isHeld(bench.file("large")) }, [wait, { undo = bench.swap(bench.file("large"), for: bench.fixture.root.path + "/copy") }, restore])
			}),
			("the right to read the file", { bench in
				bench.when({ bench.isHeld(bench.file("large")) }, [{ undo = bench.swap(bench.file("large"), for: bench.file("large"), flags: O_WRONLY) }, restore])
			}),
			("the publisher", { bench in bench.when({ bench.isHeld(bench.contents) }, [{ bench.fixture.publisherUsers = (502, 502) }]) }),
			("the user, once all is read", { bench in
				bench.fixture.peer = { if bench.isHeld(bench.file("Resources/empty")) { bench.fixture.users = (501, 501) }; return $0 }
			}),
			("a file already read", { bench in
				bench.when({ bench.isHeld(bench.file("Resources")) }, [{ bench.rewrite(bench.file("Info.plist"), "Words") }])
			}),
		]
		for (name, change) in cases {
			undo = {}
			try Bench.with { bench in
				let text = String(repeating: "large ", count: 30_000)
				try bench.fixture.write(text, to: URL(fileURLWithPath: bench.file("large")))
				try bench.fixture.write(text, to: bench.fixture.root.appendingPathComponent("copy"))
				let whole = bench.left()
				XCTAssertFalse(try bench.captures { change(bench) }, name)
				XCTAssertEqual(bench.left(), whole, name)
			}
		}
	}

	/// What is not accepted is refused before its text is read: no question follows.
	func testAFileThatIsRefusedIsNotRead() throws {
		let limit: off_t = 268_435_456
		let cases: [(name: String, words: String, read: Bool, change: (String) -> Void)] = [
			("the largest file", "mutated", true, { XCTAssertEqual(truncate($0, limit), 0) }),
			("a larger one", "source", false, { XCTAssertEqual(truncate($0, limit + 1), 0) }),
			("a file anyone may change", "mutated", false, { XCTAssertEqual(chmod($0, 0o666), 0) }),
			("a file nobody may read", "source", false, { XCTAssertEqual(chmod($0, 0), 0) }),
			("a pipe", "source", false, { XCTAssertEqual(Darwin.unlink($0), 0); XCTAssertEqual(mkfifo($0, 0o644), 0) }),
		]
		for (name, words, read, change) in cases {
			try Bench.with { bench in
				let path = bench.file("Info.plist")
				var asked = 0
				XCTAssertFalse(try bench.captures {
					bench.when({ bench.isHeld(bench.contents) }, [
						{ asked = bench.asked; change(path) },
						// The first question of the reading ends it: nobody waits for so many bytes.
						{ asked = -1; bench.fixture.users = (501, 501) },
					])
				}, name)
				XCTAssertEqual(asked == -1, read, name)
				XCTAssertEqual(bench.refusal, words, name)
				if name == "a pipe" { XCTAssertEqual(bench.holders(path), [], "it is not even opened") }
			}
		}
	}

	/// A stage of 4096 names is the largest that is held: the one that came later is refused as such.
	func testANameTooManyIsNotHeld() throws {
		let limit = 4096, needed = rlim_t(2 * limit + 512)
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		var wide = former
		wide.rlim_cur = max(former.rlim_cur, needed)
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &wide), 0)
		defer { (0..<Int32(needed)).filter { $0 >= 4096 }.forEach { _ = Darwin.close($0) }; setrlimit(RLIMIT_NOFILE, &former) }
		try Bench.with { bench in
			let folder = bench.file("Resources"), last = bench.file("Shared")
			XCTAssertEqual(mkdir(last, 0o755), 0)
			for number in 0..<(limit - bench.left().count) { try bench.fixture.write("", to: URL(fileURLWithPath: "\(folder)/\(number)")) }
			XCTAssertEqual(bench.left().count, limit)
			XCTAssertFalse(try bench.captures {
				// The whole stage was looked at once, and most of it is held a second time: the last folder is still to come.
				bench.when({ fcntl(Int32(2 * limit - 1000), F_GETFD) >= 0 }, [{ XCTAssertTrue(FileManager.default.createFile(atPath: last + "/more", contents: Data())) }])
			})
			XCTAssertTrue(bench.done)
			XCTAssertEqual(bench.refusal, "source")
		}
	}

	func testAFileThatEndsEarlyIsNotReadForEver() throws {
		try Bench.with { bench in
			let path = bench.file("Info.plist")
			var questions = 0
			XCTAssertFalse(try bench.captures {
				bench.always {
					guard bench.isHeld(path) else { return }
					questions += 1
					if questions == 1 { XCTAssertEqual(truncate(path, 0), 0) }
					if questions == 40 { bench.fixture.users = (501, 501) }
					errno = EINTR // An older refusal, which says nothing about this read.
				}
			})
			XCTAssertLessThan(questions, 10)
			XCTAssertEqual(bench.refusal, "source")
		}
	}

	/// The helper is not the administrator when it first looks, and is a moment later: it was started by somebody else.
	func testRightsThatComeLaterAreNotTheRights() throws {
		try Bench.with { bench in
			XCTAssertFalse(try bench.captures {
				let installer = bench.fixture.system.installer
				bench.fixture.users = (501, 501)
				bench.fixture.system.installer = { bench.fixture.users = (0, 0); return installer() }
			})
		}
	}

	func testAnOlderInterruptionDoesNotStopTheReading() throws {
		try Bench.with { bench in
			XCTAssertTrue(try bench.captures {
				bench.always {
					if bench.asked > 100 { bench.fixture.users = (501, 501) }
					errno = EINTR
				}
			})
		}
	}

	func testAProgramUnderAnotherNameIsNotTheHelper() throws {
		try Bench.with { bench in
			let other = URL(fileURLWithPath: bench.file("MacOS/Other"))
			XCTAssertEqual(Darwin.rename(bench.fixture.program.path, other.path), 0)
			bench.executable = other
			bench.fixture.fields[kSecCodeInfoMainExecutable as String] = other
			XCTAssertFalse(try bench.captures {})
			XCTAssertEqual(bench.refusal, "principal", "the publisher itself is in order")
		}
	}

	func testNamesAndSizesOfEveryKindAreHeldThenRemoved() throws {
		try Bench.with { bench in
			for (name, text) in [("?", "x"), ("...", "xy"), ("a b", ""), ("exact", String(repeating: "x", count: 65_536)), ("more", String(repeating: "x", count: 65_537))] {
				try bench.fixture.write(text, to: URL(fileURLWithPath: bench.file("Resources/" + name)))
			}
			let (stage, retirement) = try bench.held()
			XCTAssertTrue(stage.retire(after: retirement))
			XCTAssertEqual(bench.left(), [])
		}
	}

	/// An empty file is never read, so only its own look at the helper's rights stands between two files.
	func testTheRightsAreLookedAtForEveryFileThenTwiceBeforeItGoes() throws {
		func questions(_ more: Int?) throws -> (capture: Int, removal: Int) {
			try Bench.with { bench in
				if let more { try bench.fixture.write(String(repeating: "x", count: more), to: URL(fileURLWithPath: bench.file("Resources/more"))) }
				let (stage, retirement) = try bench.held()
				let captured = bench.asked
				XCTAssertTrue(stage.retire(after: retirement))
				return (captured, bench.asked - captured)
			}
		}
		let few = try questions(nil), many = try questions(0)
		XCTAssertGreaterThanOrEqual(many.capture - few.capture, 1)
		XCTAssertGreaterThanOrEqual(many.removal - few.removal, 2, "before it is compared, then just before it is removed")
		let piece = try questions(65_536), pieces = try questions(65_537)
		XCTAssertEqual(pieces.capture - piece.capture, 2, "before and after each piece of 64 KiB")
		XCTAssertEqual(pieces.removal - piece.removal, 2)
	}

	func testAFileNumberedZeroIsHeldAsAnyOther() throws {
		let saved = dup(STDIN_FILENO)
		defer { dup2(saved, STDIN_FILENO); Darwin.close(saved) }
		try Bench.with { bench in
			bench.when({ bench.isHeld(bench.contents) }, [{ Darwin.close(STDIN_FILENO) }])
			let (stage, retirement) = try bench.held()
			XCTAssertTrue(bench.done)
			XCTAssertEqual(fcntl(STDIN_FILENO, F_GETFD) & FD_CLOEXEC, FD_CLOEXEC, "it was given to a file of the stage")
			XCTAssertTrue(stage.retire(after: retirement))
			XCTAssertEqual(fcntl(STDIN_FILENO, F_GETFD), -1)
		}
	}

	/// One number is left when the program is opened: its second hold cannot be had.
	func testAProgramThatCannotBeHeldTwiceIsRefused() throws {
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		defer { setrlimit(RLIMIT_NOFILE, &former) }
		try Bench.with { bench in
			XCTAssertFalse(try bench.captures {
				bench.when({ bench.isHeld(bench.file("MacOS")) }, [{
					let next = dup(STDERR_FILENO)
					Darwin.close(next)
					var tight = former
					tight.rlim_cur = rlim_t(next) + 1
					XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &tight), 0)
				}])
			})
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0)
			XCTAssertEqual(bench.refusal, "source")
		}
	}
}
#endif
