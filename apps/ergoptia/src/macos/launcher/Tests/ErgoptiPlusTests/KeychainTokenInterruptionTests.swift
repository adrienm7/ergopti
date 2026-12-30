// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/KeychainTokenInterruptionTests.swift

// ==============================================================================
// MODULE: Keychain Token Interruption Tests
// DESCRIPTION:
// A token that crosses a pipe while signals arrive: it comes and goes whole, and
// an input with no end is refused without waiting for one.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

private final class KeptToken: KeychainTokenStoring {
	var secret: Data?
	func write(account: String, secret: Data) -> OSStatus { self.secret = secret; return errSecSuccess }
	func read(account: String) -> (OSStatus, Data?) { (errSecSuccess, secret) }
	func delete(account: String) -> OSStatus { errSecSuccess }
}

final class KeychainTokenInterruptionTests: XCTestCase {
	private let store = KeptToken()
	private let token = Data((0..<60_000).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) })
	private var former: sig_t?

	override func setUp() {
		// A signal that interrupts the call it falls in, as one without automatic restart does.
		former = signal(SIGUSR2) { _ in }
		XCTAssertEqual(siginterrupt(SIGUSR2, 1), 0)
	}
	override func tearDown() { _ = signal(SIGUSR2, former) }

	private func ends() throws -> (reading: Int32, writing: Int32) {
		var both: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&both), 0)
		for descriptor in both { XCTAssertEqual(fcntl(descriptor, F_SETFD, FD_CLOEXEC), 0) }
		return (both[0], both[1])
	}

	/// Interrupts this thread a few times, then does the work from another one.
	private func afterInterruptions(_ work: @escaping () -> Void) -> DispatchSemaphore {
		let waiter = pthread_self(), done = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			for _ in 0..<5 {
				usleep(LauncherTimings.testCensusPoll.microseconds)
				_ = pthread_kill(waiter, SIGUSR2)
			}
			usleep(LauncherTimings.testCensusPoll.microseconds)
			work()
			done.signal()
		}
		return done
	}

	private func pour(_ data: Data, into descriptor: Int32) {
		try? FileHandle(fileDescriptor: descriptor, closeOnDealloc: false).write(contentsOf: data)
	}

	func testATokenIsReadWholeThroughInterruptions() throws {
		let (reading, writing) = try ends()
		let done = afterInterruptions {
			self.pour(self.token, into: writing)
			Darwin.close(writing)
		}
		let status = KeychainTokenWorker.run(arguments: ["launcher", kKeychainTokenWriteFlag, "account"], store: store, input: reading)
		done.wait()
		Darwin.close(reading)
		XCTAssertEqual(status, 0)
		XCTAssertEqual(store.secret, token)
	}

	func testATokenIsGivenWholeThroughInterruptions() throws {
		let (reading, writing) = try ends()
		// The pipe already holds enough for the token not to enter at once.
		let before = Data(repeating: 9, count: 40_000)
		pour(before, into: writing)
		store.secret = token
		var given = Data()
		let expected = before.count + token.count
		let done = afterInterruptions {
			var block = [UInt8](repeating: 0, count: 4_096)
			while given.count < expected {
				let count = Darwin.read(reading, &block, block.count)
				if count <= 0 { break }
				given.append(contentsOf: block.prefix(count))
			}
		}
		let status = KeychainTokenWorker.run(arguments: ["launcher", kKeychainTokenReadFlag, "account"], store: store, output: writing)
		Darwin.close(writing)
		done.wait()
		var more: UInt8 = 0
		XCTAssertEqual(Darwin.read(reading, &more, 1), 0, "nothing follows the token")
		Darwin.close(reading)
		XCTAssertEqual(status, 0)
		XCTAssertEqual(given, before + token)
	}

	func testAnInputPastTheLimitIsRefusedWithoutWaitingForItsEnd() throws {
		let (reading, writing) = try ends()
		let answered = ManagedLocked(false), closed = DispatchSemaphore(value: 0)
		let waited = ManagedLocked(false)
		Thread.detachNewThread {
			self.pour(Data(repeating: 1, count: 65_537), into: writing)
			let deadline = Date(timeIntervalSinceNow: 10)
			while !answered.value && Date() < deadline { usleep(LauncherTimings.testPoll.microseconds) }
			waited.change { $0 = !answered.value }
			Darwin.close(writing)
			closed.signal()
		}
		let status = KeychainTokenWorker.run(arguments: ["launcher", kKeychainTokenWriteFlag, "account"], store: store, input: reading)
		answered.change { $0 = true }
		closed.wait()
		Darwin.close(reading)
		XCTAssertEqual(status, 65)
		XCTAssertNil(store.secret)
		XCTAssertFalse(waited.value, "the end of the input was waited for")
	}
}
