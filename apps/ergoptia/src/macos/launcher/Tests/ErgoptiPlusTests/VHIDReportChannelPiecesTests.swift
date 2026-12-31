// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportChannelPiecesTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Channel Pieces Tests
// DESCRIPTION:
// One word of sixty-four bytes goes through a socket that may be full, slow,
// interrupted or replaced. It arrives whole and once, or it is said not to have
// arrived; nothing is ever written to, or read from, another connection.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportChannelPiecesTests: XCTestCase {
	private typealias Channel = OwnedVirtualHIDDaemonReportRequestChannel
	private typealias Held = OwnedVHDReportDescriptor
	private let whole: Data = {
		let text: [UInt8] = Array("EGRVHR01".utf8), order: [UInt8] = [0, 1, 0, 0, 0, 0, 0, 0], nonce: [UInt8] = Array(1...32)
		return Data(text) + Data(order) + Data(count: 16) + Data(nonce)
	}()
	private var folder: URL!, opened: [Int32] = [], formerPipe: sig_t?

	override func setUpWithError() throws {
		folder = try OwnedRuntimeFixtureDirectory.create()
		formerPipe = Darwin.signal(SIGPIPE, SIG_IGN)
	}
	override func tearDownWithError() throws {
		opened.forEach { _ = Darwin.close($0) }
		opened = []
		guard let folder else { return }
		_ = Darwin.signal(SIGPIPE, formerPipe)
		try FileManager.default.removeItem(at: folder)
	}

	private func hold(_ number: Int32) throws -> Held {
		let held = Held(try XCTUnwrap(number >= 0 ? number : nil))
		opened.append(number)
		XCTAssertTrue(held.capture())
		return held
	}
	/// Two ends of one connection; the held one does not wait, unless asked to.
	private func pair(waits: Bool = false) throws -> (held: Held, end: Int32) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
		XCTAssertEqual(fcntl(ends[1], F_SETFL, O_NONBLOCK), 0)
		opened.append(ends[1])
		let held = try hold(ends[0])
		if !waits { XCTAssertTrue(Channel.configure(held)) }
		return (held, ends[1])
	}
	private func send(_ bytes: Data, _ end: Int32) { XCTAssertEqual(bytes.withUnsafeBytes { Darwin.write(end, $0.baseAddress, bytes.count) }, bytes.count) }
	/// All that waits at this end.
	private func drain(_ end: Int32) -> Data {
		var received = Data(), bytes = [UInt8](repeating: 0, count: 65_536)
		while true {
			let count = Darwin.read(end, &bytes, bytes.count)
			guard count > 0 else { return received }
			received.append(contentsOf: bytes.prefix(count))
		}
	}
	/// Fills the socket until not one byte more is taken.
	private func fill(_ held: Held) {
		let flags = fcntl(held.number, F_GETFL)
		XCTAssertEqual(fcntl(held.number, F_SETFL, flags | O_NONBLOCK), 0)
		for size in [65_536, 64, 1] {
			let filler = [UInt8](repeating: 7, count: size)
			while Darwin.write(held.number, filler, size) > 0 {}
		}
		XCTAssertEqual(fcntl(held.number, F_SETFL, flags), 0)
	}
	private var buffer = Data(), start: UInt64?, refused = false
	private func read(_ held: Held, current: () -> Bool = { true }) -> Data? {
		Channel.read(fd: held, buffer: &buffer, start: &start, refused: &refused, current: current)
	}

	// =====================
	// ===== To write =====
	// =====================

	/// A file at its largest size takes a part of the word, then nothing until it may grow again.
	func testAWordTakenInTwoPartsIsWrittenOnce() throws {
		let largest: off_t = 1 << 30, previous = signal(SIGXFSZ, SIG_IGN)
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &former), 0)
		defer { setrlimit(RLIMIT_FSIZE, &former); _ = signal(SIGXFSZ, previous) }
		for part in [1, 10, 63] {
			let path = folder.appendingPathComponent("file-\(part)").path, held = try hold(Darwin.open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600))
			let from = largest - off_t(part)
			XCTAssertEqual(lseek(held.number, from, SEEK_SET), from)
			var tight = former
			tight.rlim_cur = rlim_t(largest)
			XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &tight), 0)
			var asked = 0
			XCTAssertTrue(Channel.write(whole, fd: held) {
				asked += 1
				if asked == 3 { XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &former), 0) }
				return true
			}, "\(part)")
			XCTAssertGreaterThanOrEqual(asked, 3, "it was not taken at once")
			var bytes = [UInt8](repeating: 0, count: 256)
			XCTAssertEqual(pread(held.number, &bytes, bytes.count, from), 64, "\(part)")
			XCTAssertEqual(Data(bytes.prefix(64)), whole, "\(part)")
		}
	}

	func testAWriteThatCannotBeIsGivenUpAtOnce() throws {
		let largest: off_t = 1 << 30, previous = signal(SIGXFSZ, SIG_IGN)
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &former), 0)
		defer { setrlimit(RLIMIT_FSIZE, &former); _ = signal(SIGXFSZ, previous) }
		let held = try hold(Darwin.open(folder.appendingPathComponent("full").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600))
		XCTAssertEqual(lseek(held.number, largest, SEEK_SET), largest)
		var tight = former
		tight.rlim_cur = rlim_t(largest)
		XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &tight), 0)
		var asked = 0
		XCTAssertFalse(Channel.write(whole, fd: held) { asked += 1; return asked < 50 })
		XCTAssertEqual(asked, 2, "it is not tried again")
	}

	func testAnotherConnectionUnderTheSameNumberIsToldNothing() throws {
		let (held, _) = try pair(), other = try pair()
		XCTAssertEqual(dup2(other.held.number, held.number), held.number)
		XCTAssertFalse(Channel.write(whole, fd: held) { true })
		XCTAssertEqual(drain(other.end), Data())
	}

	func testAWordWaitsForRoomThenArrivesWhole() throws {
		let (held, end) = try pair()
		fill(held)
		var asked = 0
		XCTAssertTrue(Channel.write(whole, fd: held) { [self] in
			asked += 1
			if asked == 7 { XCTAssertEqual(drain(end).filter { $0 != 7 }.count, 0) }
			return true
		})
		XCTAssertGreaterThan(asked, 7)
		XCTAssertEqual(drain(end), whole)
	}

	func testAWordStopsWaitingWhenItsReasonIsLost() throws {
		for lost in 1...4 {
			let (held, end) = try pair()
			fill(held)
			var asked = 0
			XCTAssertFalse(Channel.write(whole, fd: held) { asked += 1; return asked != lost }, "\(lost)")
			XCTAssertEqual(asked, lost)
			XCTAssertEqual(drain(end).filter { $0 != 7 }.count, 0)
		}
		// Its number is given to another connection, which has room, while it waits.
		let (held, _) = try pair(), other = try pair()
		fill(held)
		var asked = 0
		XCTAssertFalse(Channel.write(whole, fd: held) { asked += 1; if asked == 2 { dup2(other.held.number, held.number) }; return true })
		XCTAssertEqual(asked, 2)
		XCTAssertEqual(drain(other.end), Data())
	}

	/// Interrupts this thread again and again while the work lasts, then lets it end.
	private func interrupted<T>(until enough: @escaping () -> Bool, then finish: @escaping () -> Void, _ work: () throws -> T) rethrows -> T {
		let previous = signal(SIGUSR2) { _ in }
		XCTAssertEqual(siginterrupt(SIGUSR2, 1), 0)
		let thread = pthread_self(), over = DispatchSemaphore(value: 0), ended = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			while !enough() && over.wait(timeout: .now() + 0.002) == .timedOut { _ = pthread_kill(thread, SIGUSR2) }
			finish(); ended.signal()
		}
		defer { over.signal(); ended.wait(); _ = signal(SIGUSR2, previous) }
		return try work()
	}
	private final class Count {
		private let lock = NSLock()
		private var number = 0
		func add() { lock.lock(); number += 1; lock.unlock() }
		var value: Int { lock.lock(); defer { lock.unlock() }; return number }
	}

	func testASignalWhileItWaitsForRoomLosesNothing() throws {
		// Waiting inside the write itself, then between two writes.
		for waits in [true, false] {
			let (held, end) = try pair(waits: waits), asked = Count()
			fill(held)
			var before = Data()
			let sent = interrupted(until: { asked.value > 24 }, then: { [self] in before = drain(end) }) {
				Channel.write(whole, fd: held) { asked.add(); return true }
			}
			XCTAssertTrue(sent, "waits: \(waits)")
			XCTAssertEqual((before + drain(end)).filter { $0 != 7 }, whole.filter { $0 != 7 }, "waits: \(waits)")
		}
	}

	// ====================
	// ===== To read =====
	// ====================

	func testASignalWhileItReadsIsNoRefusal() throws {
		let (held, end) = try pair(waits: true)
		XCTAssertNil(interrupted(until: { false }, then: {}) { read(held) })
		XCTAssertFalse(refused)
		send(whole, end)
		XCTAssertEqual(read(held), whole)
	}

	func testAnotherConnectionUnderTheSameNumberIsNotHeard() throws {
		let (held, _) = try pair(), other = try pair()
		send(whole, other.end)
		XCTAssertEqual(dup2(other.held.number, held.number), held.number)
		XCTAssertNil(read(held))
		XCTAssertTrue(refused)
		var bytes = [UInt8](repeating: 0, count: 80)
		XCTAssertEqual(Darwin.read(other.held.number, &bytes, bytes.count), 64, "its word is left to its owner")
	}

	/// The number changes hands while the read waits: what then comes was not said to the held connection.
	func testAWordHeardWhileTheNumberChangedHandsIsRefused() throws {
		let (held, end) = try pair(waits: true), other = try pair(), entered = DispatchSemaphore(value: 0), ended = DispatchSemaphore(value: 0)
		let kept = dup(held.number)
		opened.append(kept)
		Thread.detachNewThread { [self] in
			entered.wait()
			for _ in 0..<20 { usleep(LauncherTimings.testFastPoll.microseconds) }
			dup2(other.held.number, held.number)
			send(whole, end); ended.signal()
		}
		var asked = 0
		XCTAssertNil(read(held) { asked += 1; if asked == 1 { entered.signal() }; return true })
		ended.wait()
		XCTAssertTrue(refused)
	}

	func testOneByteIsAPiece() throws {
		let (held, end) = try pair()
		for index in 0..<63 {
			send(Data([whole[index]]), end)
			XCTAssertNil(read(held))
			XCTAssertFalse(refused, "\(index)")
			XCTAssertEqual(buffer, whole.prefix(index + 1))
		}
		send(whole.suffix(1), end)
		XCTAssertEqual(read(held), whole)
	}

	func testAnEndIsNotTakenForALaterWord() throws {
		let (held, end) = try pair()
		XCTAssertEqual(Darwin.shutdown(end, SHUT_WR), 0)
		XCTAssertNil(read(held) { errno = EAGAIN; return true }) // An older answer, which says nothing about this read.
		XCTAssertTrue(refused)
	}

	func testWhatCannotBeReadIsRefused() throws {
		let held = try hold(Darwin.open(folder.path, O_RDONLY | O_CLOEXEC))
		XCTAssertNil(read(held))
		XCTAssertTrue(refused)
	}

	// ==========================
	// ===== A held number =====
	// ==========================

	func testANumberWithoutAnyFlagNoLongerWaits() throws {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(Darwin.pipe(&ends), 0)
		opened.append(ends[1])
		let held = try hold(ends[0])
		XCTAssertEqual(fcntl(held.number, F_GETFL), 0)
		_ = Channel.configure(held)
		XCTAssertEqual(fcntl(held.number, F_GETFL) & O_NONBLOCK, O_NONBLOCK)
	}

	func testWhatCouldNotBeHeldSaysWhy() throws {
		let never = Held(-1)
		XCTAssertFalse(never.closed)
		XCTAssertFalse(never.capture())
		XCTAssertNil(never.identity)
		XCTAssertEqual(never.error, EBADF)
		let file = Held(Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC), socket: true)
		opened.append(file.number)
		XCTAssertFalse(file.capture())
		XCTAssertEqual(file.error, ENOTSOCK)
	}

	/// Two folders of two disks may have the same number; they are not the same folder.
	func testTheSameNumberOnAnotherDiskIsAnotherFolder() throws {
		var known: [ino_t: (path: String, device: dev_t)] = [:], found: (String, String)?
		for parent in ["/", "/System/Volumes/"] {
			for name in [""] + ((try? FileManager.default.contentsOfDirectory(atPath: parent).sorted()) ?? []) {
				var value = stat()
				guard lstat(parent + name, &value) == 0, value.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR), access(parent + name, R_OK) == 0 else { continue }
				let other = known[value.st_ino]
				if let other, other.device != value.st_dev { found = found ?? (other.path, parent + name) } else { known[value.st_ino] = (parent + name, value.st_dev) }
			}
		}
		let (first, second) = try XCTUnwrap(found), held = try hold(Darwin.open(first, O_RDONLY | O_CLOEXEC)), other = try hold(Darwin.open(second, O_RDONLY | O_CLOEXEC))
		XCTAssertEqual(held.identity?.st_ino, other.identity?.st_ino)
		XCTAssertEqual(dup2(other.number, held.number), held.number)
		XCTAssertFalse(held.current())
		XCTAssertEqual(held.error, ESTALE)
	}

	private func socket() throws -> Held {
		let held = Held(try XCTUnwrap({ $0 >= 0 ? $0 : nil }(Darwin.socket(AF_UNIX, SOCK_STREAM, 0))), socket: true)
		opened.append(held.number)
		XCTAssertTrue(held.capture())
		return held
	}
	func testAReplacedSocketIsGivenNoWitness() throws {
		let one = try socket(), other = try socket()
		XCTAssertEqual(dup2(other.number, one.number), one.number)
		let files = steadyOpenFileCount()
		XCTAssertFalse(one.retainSocketWitness())
		XCTAssertEqual(openFileCount(), files)
	}

	/// The second hold may be given any number, the first one too.
	func testAWitnessNumberedZeroIsAWitness() throws {
		let saved = dup(STDIN_FILENO)
		defer { dup2(saved, STDIN_FILENO); Darwin.close(saved) }
		let one = try socket()
		Darwin.close(STDIN_FILENO)
		XCTAssertTrue(one.retainSocketWitness())
		var value = stat()
		XCTAssertEqual(fstat(STDIN_FILENO, &value), 0)
		XCTAssertEqual(value.st_ino, one.identity?.st_ino)
		XCTAssertTrue(one.current())
		opened.removeAll { $0 == one.number }
		XCTAssertTrue(one.close())
		XCTAssertEqual(fcntl(STDIN_FILENO, F_GETFD), -1, "both were closed")
	}

	func testAWitnessThatNoNumberIsLeftForSaysWhy() throws {
		let one = try socket()
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		var narrow = former
		narrow.rlim_cur = min(former.rlim_cur, 128)
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &narrow), 0)
		defer { setrlimit(RLIMIT_NOFILE, &former) }
		while true { let number = dup(one.number); if number < 0 { break }; opened.append(number) }
		XCTAssertFalse(one.retainSocketWitness())
		XCTAssertEqual(one.error, EMFILE)
	}
}
