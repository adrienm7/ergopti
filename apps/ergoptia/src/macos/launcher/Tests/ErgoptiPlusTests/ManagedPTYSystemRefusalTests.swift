// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPTYSystemRefusalTests.swift

// ==============================================================================
// MODULE: Managed PTY System Refusal Tests
// DESCRIPTION:
// The copy of an installer, its receipt and the bridge to its guardian when a file
// belongs to somebody else, is replaced between two looks, or when the system
// refuses a folder, memory or a close.
// ==============================================================================

#if os(Linux)
import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPTYSystemRefusalTests: XCTestCase {
	private typealias Change = (inout stat) -> Void
	private var folder: URL!
	private var source: String { path("installer.sh") }
	private var root: String { ManagedPTYSource.root(home: path("home")) }
	private let failed: Int32 = 74
	private let differences: [(String, Change)] = [
		("size", { $0.st_size += 1 }), ("written", { $0.st_mtim.tv_sec += 1 }), ("written by less than a second", { $0.st_mtim.tv_nsec ^= 1 }),
		("changed", { $0.st_ctim.tv_sec += 1 }), ("changed by less than a second", { $0.st_ctim.tv_nsec ^= 1 }),
	]

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("refused " + UUID().uuidString).resolvingSymlinksInPath()
		try FileManager.default.createDirectory(atPath: path("home"), withIntermediateDirectories: true)
		try Data(repeating: 97, count: 5000).write(to: URL(fileURLWithPath: source))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
	private func request(milliseconds: Int = 20_000) throws -> ManagedPTYRequest {
		ManagedPTYRequest(sourcePath: source, sourceSHA256: hash(try Data(contentsOf: URL(fileURLWithPath: source))), environment: [],
			timeoutMilliseconds: milliseconds, receiptPath: path("receipt"), nonce: "a")
	}
	private func isCopy(_ place: String) -> Bool { place.hasPrefix(root + "/op.") && place.hasSuffix("/installer.sh") }
	/// Whether a copy was made under these answers; it is removed again.
	private func isCopied(_ prepare: (SystemAnswer) -> Void = { _ in }) throws -> Bool {
		let request = try request(), place = root
		let copy = SystemAnswer.during(prepare) { _ in ManagedPTYSource.snapshot(request, root: place) { false } }
		if let copy {
			Darwin.close(copy.descriptor)
			XCTAssertTrue(copy.remove())
		}
		return copy != nil
	}

	// ==========================
	// ===== 1.1) The copy =====
	// ==========================

	/// Each folder is asked for; only one that is already there may be refused.
	func testAFolderThatCannotBeMadeIsRefusedThoughAnotherStandsThere() throws {
		XCTAssertTrue(try isCopied())
		let parent = (root as NSString).deletingLastPathComponent, support = (parent as NSString).deletingLastPathComponent
		for place in [root, parent, support, (support as NSString).deletingLastPathComponent] {
			XCTAssertFalse(try isCopied { $0.give(.mkdir, when: { $0.text == place }, .error(EACCES)) }, place)
			XCTAssertTrue(try isCopied { $0.give(.mkdir, when: { $0.text == place }, .error(EEXIST)) }, place)
		}
	}

	/// Folders of this user alone, and folders indeed.
	func testAFolderOfSomebodyElseHoldsNoCopy() throws {
		XCTAssertTrue(try isCopied())
		let parent = (root as NSString).deletingLastPathComponent, changes: [(String, Change)] = [("owner", { $0.st_uid += 1 }), ("kind", { $0.st_mode = S_IFREG | 0o700 })]
		for place in [parent, root] {
			for (name, change) in changes {
				XCTAssertFalse(try isCopied { $0.give(.lstat, when: { $0.text == place }, .status(change)) }, "\(place) \(name)")
			}
		}
		// The folder of the copy itself is read by nobody else either.
		for (name, change) in changes + [("open to its group", { $0.st_mode = S_IFDIR | 0o750 })] {
			let own = root + "/op."
			XCTAssertFalse(try isCopied { $0.give(.lstat, at: 1...1, when: { $0.text.hasPrefix(own) && !$0.text.hasSuffix(".sh") }, .status(change)) }, name)
		}
	}

	/// Zero is a descriptor like another: a launcher started without an input still copies.
	func testTheSourceMayTakeTheFirstDescriptor() throws {
		let saved = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10)
		defer { dup2(saved, STDIN_FILENO); Darwin.close(saved) }
		var first = false
		let isMade = try isCopied { answers in
			answers.give(.open, at: 1...1, when: { $0.text == self.source }, .before { _ in Darwin.close(STDIN_FILENO) })
			answers.give(.fstat, at: 1...1, when: { $0.place == self.source }, .before { first = $0.number == STDIN_FILENO })
		}
		XCTAssertTrue(first, "the source did not take the first descriptor")
		XCTAssertTrue(isMade)
	}

	func testASourceIsAPlainFile() throws {
		XCTAssertFalse(try isCopied { $0.give(.fstat, at: 1...1, when: { $0.place == self.source }, .status { $0.st_mode = S_IFCHR | 0o600 }) })
	}

	/// What was read is what is still there: one file, held and named, that nobody touched meanwhile.
	func testASourceTouchedWhileItWasReadIsRefused() throws {
		for (name, change) in differences {
			XCTAssertFalse(try isCopied { $0.give(.fstat, at: 2...2, when: { $0.place == self.source }, .status(change)) }, name)
		}
		let places: [(String, Change)] = [("disk", { $0.st_dev += 1 }), ("file", { $0.st_ino += 1 })]
		for (name, change) in places {
			XCTAssertFalse(try isCopied { answers in
				answers.give(.fstat, at: 2...2, when: { $0.place == self.source }, .status(change))
				answers.give(.stat, when: { $0.text == self.source }, .status(change))
			}, "another \(name) held than at first")
			XCTAssertFalse(try isCopied { $0.give(.stat, when: { $0.text == self.source }, .status(change)) }, "another \(name) under its name")
		}
	}

	/// The copy opened again is the file that was written, of this user alone.
	func testACopyThatIsNotTheFileWrittenIsRefused() throws {
		let changes: [(String, Change)] = [("disk", { $0.st_dev += 1 }), ("file", { $0.st_ino += 1 }), ("owner", { $0.st_uid += 1 }), ("size", { $0.st_size += 1 }),
			("mode", { $0.st_mode = S_IFREG | 0o600 })]
		for (name, change) in changes {
			XCTAssertFalse(try isCopied { answers in
				answers.give(.fstat, at: 2...9, when: { self.isCopy($0.place) }, .status(change))
				answers.give(.lstat, when: { self.isCopy($0.text) }, .status(change))
			}, name)
		}
	}

	/// Whatever fails, its files are closed and nothing is left.
	func testACopyThatCannotBeMadeLeavesNothing() throws {
		XCTAssertTrue(try isCopied())
		let before = steadyOpenFileCount()
		let refusals: [(String, (SystemAnswer) -> Void)] = [
			("its look", { $0.give(.fstat, at: 1...1, when: { self.isCopy($0.place) }, .error(EIO)) }),
			("its bytes", { $0.give(.fsync, .error(EIO)) }),
			("its end", { $0.give(.close, at: 1...1, when: { self.isCopy($0.place) }, .doneButRefused(EIO)) }),
			("its second look", { $0.give(.fstat, at: 2...2, when: { self.isCopy($0.place) }, .error(EIO)) }),
		]
		for (name, refuse) in refusals {
			XCTAssertFalse(try isCopied(refuse), name)
			assertOpenFiles(comeBackTo: before, name)
			XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root), [], name)
		}
	}

	/// The last look for one more byte has room for one.
	func testTheLastLookAsksForOneByte() throws {
		var sizes: [Int] = []
		XCTAssertTrue(try isCopied { $0.give(.read, when: { $0.place == self.source }, .before { sizes.append($0.size) }) })
		XCTAssertEqual(sizes, [4096, 904, 1])
	}

	func testAReadThatWasInterruptedIsMadeAgain() throws {
		XCTAssertTrue(try isCopied { answers in
			answers.give(.read, at: 1...1, when: { $0.place == self.source }, .error(EINTR))
			answers.give(.pread, at: 1...1, .error(EINTR))
			answers.give(.write, at: 1...1, .error(EINTR))
		})
		XCTAssertFalse(try isCopied { $0.give(.pread, at: 1...1, .error(EIO)) })
	}

	/// More bytes than the file said it has are not that file, even when they are the ones asked for.
	func testACopyLongerThanItsSizeIsNotProven() throws {
		let file = Darwin.open(source, O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(file) }
		var identity = stat()
		XCTAssertEqual(fstat(file, &identity), 0)
		identity.st_size -= 1
		let copy = ManagedPTYSnapshot(descriptor: file, path: source, directory: folder.path, identity: identity), sum = hash(Data(repeating: 97, count: 5000))
		XCTAssertFalse(SystemAnswer.during({ answers in
			for call in [AnsweredCall.fstat, .lstat] { answers.give(call, .status { $0.st_size -= 1 }) }
		}) { _ in copy.verified(sha256: sum) })
	}

	// ==========================================
	// ===== 1.2) What an old copy leaves =====
	// ==========================================

	/// Only a process that is gone for sure leaves its copy, and only a file of this user is removed.
	func testAnOldCopyIsRemovedOnlyWhenItIsOurs() throws {
		let gone = root + "/op.\(Int32.max).abcdef", file = gone + "/installer.sh"
		func isKept(_ prepare: (SystemAnswer) -> Void) throws -> Bool {
			try? FileManager.default.removeItem(atPath: gone)
			try FileManager.default.createDirectory(atPath: gone, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
			XCTAssertEqual(chmod(root, 0o700), 0)
			try Data("x".utf8).write(to: URL(fileURLWithPath: file))
			let place = root
			SystemAnswer.during(prepare) { _ in ManagedPTYSource.sweepStale(root: place) }
			return FileManager.default.fileExists(atPath: file)
		}
		XCTAssertFalse(try isKept { _ in })
		XCTAssertTrue(try isKept { $0.give(.kill, .error(EPERM)) }, "a process of somebody else lives")
		for place in [root, gone, file] {
			XCTAssertTrue(try isKept { $0.give(.lstat, when: { $0.text == place }, .status { $0.st_uid += 1 }) }, "another owner of \(place)")
		}
	}

	// =============================
	// ===== 1.3) The receipt =====
	// =============================

	private func makeReceipt() {
		unlink(path("receipt"))
		XCTAssertTrue(FileManager.default.createFile(atPath: path("receipt"), contents: Data(), attributes: [.posixPermissions: 0o600]))
	}

	func testAReceiptOfSomebodyElseIsNotOpened() throws {
		makeReceipt()
		let before = steadyOpenFileCount()
		let cases: [(String, AnsweredCall, Change)] = [
			("owner", .fstat, { $0.st_uid += 1 }), ("disk under its name", .lstat, { $0.st_dev += 1 }), ("file under its name", .lstat, { $0.st_ino += 1 }),
		]
		for (name, call, change) in cases {
			XCTAssertNil(SystemAnswer.during({ $0.give(call, .status(change)) }) { _ in ManagedPTYReceipt(self.path("receipt")) }, name)
		}
		assertOpenFiles(comeBackTo: before, "refused receipts")
	}

	func testAReceiptIsWrittenOnlyForSureAndInItsPlace() throws {
		makeReceipt()
		let receipt = try XCTUnwrap(ManagedPTYReceipt(path("receipt")))
		defer { Darwin.close(receipt.descriptor) }
		func isPublished(_ call: AnsweredCall, _ answer: SystemAnswer.Answer) -> Bool { SystemAnswer.during({ $0.give(call, answer) }) { _ in receipt.publish(["a": 1]) } }
		XCTAssertFalse(isPublished(.lstat, .status { $0.st_dev += 1 }), "another disk")
		XCTAssertFalse(isPublished(.lstat, .status { $0.st_ino += 1 }), "another file")
		XCTAssertFalse(isPublished(.lseek, .error(EIO)))
		XCTAssertFalse(isPublished(.ftruncate, .error(EIO)))
		XCTAssertFalse(isPublished(.fsync, .error(EIO)), "a receipt may not be lost with the machine")
		XCTAssertTrue(isPublished(.sysconf, .value(0)))
	}

	func testAStopIsSaidAndReadUnderItsLock() {
		let latch = ManagedPTYSignalLatch()
		XCTAssertEqual(SystemAnswer.locks { latch.set() }, 1)
		XCTAssertEqual(SystemAnswer.locks { _ = latch.cancelled }, 1)
		XCTAssertTrue(latch.cancelled)
	}

	// ============================
	// ===== 1.4) The bridge =====
	// ============================

	/// It reads the two lines it is given first: one that left before them would be a bridge without a guardian.
	private let good = "read -r request <&3; read -r start <&3; echo 'RETIRED 0 0 1 0 0' >&3"
	/// The bridge, its guardian played by a script.
	private func bridge(_ body: String, _ system: StoppedGuardianSystem = StoppedGuardianSystem(), _ prepare: (SystemAnswer) -> Void = { _ in }) throws -> (exit: Int32, answers: SystemAnswer?) {
		let program = path("guardian")
		try ("#!/bin/bash\n" + body + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		makeReceipt()
		let receipt = try XCTUnwrap(ManagedPTYReceipt(path("receipt"))), request = try request()
		defer { Darwin.close(receipt.descriptor) }
		var used: SystemAnswer?
		let exit = SystemAnswer.during(prepare) { answers in
			used = answers
			return ManagedPTYWorker.bridge(executable: program, input: Data("x".utf8), request: request, receipt: receipt,
				started: ProcessInfo.processInfo.systemUptime, parent: getppid(), latch: ManagedPTYSignalLatch(), system)
		}
		XCTAssertEqual(waitpid(-1, nil, WNOHANG), -1, "no child is left")
		return (exit, used)
	}
	private var written: String { (try? String(contentsOfFile: path("receipt"), encoding: .utf8)) ?? "" }

	func testAGuardianThatCannotBePreparedIsNeverStarted() throws {
		XCTAssertEqual(try bridge(good).exit, 0)
		let before = steadyOpenFileCount()
		let refusals: [(AnsweredCall, (SystemSubject) -> Bool)] = [
			(.actionsInit, { _ in true }), (.attributesInit, { _ in true }), (.attributesSetFlags, { _ in true }), (.actionsAddDuplicate, { $0.size == 3 }),
			(.actionsAddDuplicate, { $0.size == 1 }), (.actionsAddOpen, { $0.number == 0 }), (.actionsAddOpen, { $0.number == 2 }),
			(.duplicateText, { $0.text == "--managed-pty-guardian" }), (.duplicateText, { $0.text.hasPrefix("PATH=") }),
		]
		for (index, (call, when)) in refusals.enumerated() {
			XCTAssertEqual(try bridge("echo ran > '\(path("ran"))'; " + good) { $0.give(call, when: when, .error(ENOMEM)) }.exit, failed, "\(index) \(call)")
			XCTAssertFalse(FileManager.default.fileExists(atPath: path("ran")), "\(index) \(call)")
			XCTAssertEqual(written, "")
			assertOpenFiles(comeBackTo: before, "\(index) \(call)")
		}
	}

	/// The longest line it may say is read to its own length: what follows it is not counted against it.
	func testTheLongestAnswerIsTakenWhateverFollowsIt() throws {
		let end = " 0 1 0 0\n", line = "RETIRED " + String(repeating: "0", count: 120 - end.utf8.count) + end
		XCTAssertEqual(line.utf8.count, 128)
		XCTAssertEqual(try bridge("read -r request <&3; read -r start <&3; printf '\(line)\n' >&3").exit, 0)
	}

	func testWhatPreparesAGuardianIsGivenBack() throws {
		let answers = try XCTUnwrap(try bridge(good).answers)
		XCTAssertEqual(answers.count(.actionsDestroy), 1)
		XCTAssertEqual(answers.count(.attributesDestroy), 1)
		setenv("ERGOPTI_TEST_LONG", String(repeating: "x", count: 100_000), 1)
		defer { unsetenv("ERGOPTI_TEST_LONG") }
		for _ in 0..<5 { _ = try bridge(good) }
		let before = SystemAnswer.memoryInUse
		for _ in 0..<40 { _ = try bridge(good) }
		XCTAssertLessThan(SystemAnswer.memoryInUse - before, 2_000_000, "the texts of a start")
	}

	/// The name of the guardian is as long as a path may be, so that a text not given back would show.
	func testTheNameOfAGuardianIsGivenBack() throws {
		let request = try request(), name = "/" + String(repeating: "n", count: 200_000)
		makeReceipt()
		let receipt = try XCTUnwrap(ManagedPTYReceipt(path("receipt")))
		defer { Darwin.close(receipt.descriptor) }
		var system = StoppedGuardianSystem()
		let own = try XCTUnwrap(LeaseExecutableIdentity.capture(at: "/bin/true"))
		system.identity = { _ in own }
		func start() -> Int32 {
			ManagedPTYWorker.bridge(executable: name, input: Data(), request: request, receipt: receipt, started: 0, parent: getppid(), latch: ManagedPTYSignalLatch(), system)
		}
		for _ in 0..<5 { XCTAssertEqual(start(), failed) }
		let before = SystemAnswer.memoryInUse
		for _ in 0..<40 { _ = start() }
		XCTAssertLessThan(SystemAnswer.memoryInUse - before, 2_000_000)
	}

	/// A guardian that is not released is collected, though the wait for it was interrupted.
	func testARefusedGuardianIsCollectedAfterAnInterruption() throws {
		var system = StoppedGuardianSystem()
		system.signal = { _, _ in -1 }
		XCTAssertEqual(try bridge(good, system) { $0.give(.waitpid, at: 1...1, when: { $0.size == 0 }, .error(EINTR)) }.exit, failed)
	}

	/// The budget is counted in thousandths: what comes in its last hundredth of a second is still read.
	func testARequestInItsLastHundredthIsRead() {
		for (seconds, isRead) in [(19.99, true), (20, false)] {
			var began: TimeInterval?, looks = 0, reads = 0
			let result = inProcessRole("BAD\n") {
				SystemAnswer.during({ answers in
					answers.give(.read, when: { $0.number == STDIN_FILENO }, .before { _ in reads += 1 })
					answers.pass { now in
						looks += 1
						began = began ?? now.rounded(.up)
						return looks == 1 ? began! : began! + seconds
					}
				}) { _ in ManagedPTYWorker.run(arguments: ["launcher", "--managed-pty-worker", "20000"]) }
			}
			XCTAssertEqual(result.exit, 64)
			XCTAssertEqual(reads > 0, isRead, "\(seconds)")
		}
	}

	/// Its socket is closed once, for sure, before the receipt says that everything is.
	func testASocketThatIsNotSurelyClosedLeavesAnEmptyReceipt() throws {
		var closed = 0
		XCTAssertEqual(try bridge(good) { $0.give(.close, when: { $0.place.hasPrefix("socket:") }, .before { _ in closed += 1 }) }.exit, 0)
		// The last one is its own: those of the guardian and of the preparation go first.
		XCTAssertEqual(try bridge(good) { $0.give(.close, at: closed...closed, when: { $0.place.hasPrefix("socket:") }, .doneButRefused(EIO)) }.exit, failed)
		XCTAssertEqual(written, "")
		var refused = 0
		XCTAssertEqual(try bridge(good) { $0.give(.close, .after { _, result in refused += result == 0 ? 0 : 1 }) }.exit, 0)
		XCTAssertNotEqual(written, "")
		XCTAssertEqual(refused, 0, "nothing is closed twice: another file may have taken its number")
	}

	/// A folder is swept once its guardian is gone: one that lives keeps it, whatever error an earlier call left.
	func testAnOlderErrorDoesNotMakeAGuardianGone() throws {
		XCTAssertTrue(try isCopied())
		let gone = try EndedProcess.identifier(), living = try OwnedRuntimeInstalledPeerFixture.child()
		defer { OwnedRuntimeInstalledPeerFixture.end(living) }
		let folders = [gone, living].map { root + "/op.\($0).a" }
		for folder in folders { XCTAssertEqual(mkdir(folder, 0o700), 0) }
		SystemAnswer.during({ answers in
			answers.give(.kill, .before { _ in errno = ESRCH })
			answers.give(.kill, when: { $0.number == living }, .value(0))
		}) { _ in ManagedPTYSource.sweepStale(root: root) }
		XCTAssertEqual(folders.map { FileManager.default.fileExists(atPath: $0) }, [false, true])
	}

	/// A sweep only asks whether a program lives: no signal reaches it.
	func testASweepSendsNoSignal() throws {
		XCTAssertTrue(try isCopied())
		XCTAssertEqual(mkdir(root + "/op.\(try EndedProcess.identifier()).a", 0o700), 0)
		var sent: [Int] = []
		SystemAnswer.during({ $0.give(.kill, .before { sent.append($0.size) }) }) { _ in ManagedPTYSource.sweepStale(root: root) }
		XCTAssertEqual(sent, [0])
	}

	func testTheBridgeWaitsForItsOnlySocket() throws {
		var waits: Set<Int> = []
		XCTAssertEqual(try bridge("sleep 0.1; " + good) { $0.give(.poll, .before { waits.insert($0.events.count) }) }.exit, 0)
		XCTAssertEqual(waits, [1])
	}
}
#endif
