// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InterruptedCallFixture.swift

// ==============================================================================
// MODULE: Interrupted Call Fixture
// DESCRIPTION:
// Signals the calling thread while it waits in a system call, as a child's end
// or a debugger does, then lets the call answer; and the descriptor a component
// holds on a file, so a test can put another opening behind it.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

enum InterruptedCall {
	/// Enough signals that at least one lands after the call has begun to wait.
	private static let signals = 50

	/// Runs `body` on this thread, interrupts it again and again, then calls `release` once.
	/// - Parameters:
	///   - release: Ends the wait of `body`, from another thread.
	///   - body: The code whose system call waits.
	static func during<Answer>(_ body: () throws -> Answer, release: @escaping () -> Void) throws -> Answer {
		var action = sigaction(), previous = sigaction()
		XCTAssertEqual(sigaction(SIGUSR2, nil, &previous), 0)
		defer { sigaction(SIGUSR2, &previous, nil) }
		signal(SIGUSR2, { _ in })
		XCTAssertEqual(sigaction(SIGUSR2, nil, &action), 0)
		// Without SA_RESTART the waiting call answers EINTR.
		action.sa_flags = 0
		XCTAssertEqual(sigaction(SIGUSR2, &action, nil), 0)
		let waiting = pthread_self()
		let finished = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			for _ in 0..<signals {
				pthread_kill(waiting, SIGUSR2)
				usleep(LauncherTimings.testFastPoll.microseconds)
			}
			release()
			finished.signal()
		}
		defer { finished.wait() }
		return try body()
	}
}

extension InterruptedCall {
	/// Runs a role whose standard output is full: its first write waits, is interrupted, then finds a reader.
	/// - Returns: The role's status and every byte it wrote.
	static func whileOutputIsFull(_ role: () throws -> Int32) throws -> (status: Int32, said: Data) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		for end in ends { XCTAssertEqual(fcntl(end, F_SETFD, FD_CLOEXEC), 0) }
		let reader = ends[0], block = [UInt8](repeating: 7, count: 4096)
		_ = fcntl(ends[1], F_SETFL, O_NONBLOCK)
		var filled = 0
		while case let count = Darwin.write(ends[1], block, block.count), count > 0 { filled += count }
		_ = fcntl(ends[1], F_SETFL, 0)
		fflush(nil)
		let saved = fcntl(STDOUT_FILENO, F_DUPFD_CLOEXEC, 10), ended = DispatchSemaphore(value: 0)
		XCTAssertEqual(dup2(ends[1], STDOUT_FILENO), STDOUT_FILENO)
		Darwin.close(ends[1])
		var heard = Data()
		let status = Result { try during(role) {
			Thread.detachNewThread {
				var part = [UInt8](repeating: 0, count: 65_536)
				while case let count = Darwin.read(reader, &part, part.count), count > 0 { heard.append(contentsOf: part.prefix(count)) }
				ended.signal()
			}
		} }
		XCTAssertEqual(dup2(saved, STDOUT_FILENO), STDOUT_FILENO)
		Darwin.close(saved)
		ended.wait()
		Darwin.close(reader)
		return (try status.get(), Data(heard.dropFirst(filled)))
	}
}

enum HeldDescriptor {
	/// The first descriptor of this process open on the file or folder at `path`.
	static func of(_ path: String) throws -> Int32 {
		var named = stat()
		XCTAssertEqual(lstat(path, &named), 0, path)
		return try XCTUnwrap((0..<min(getdtablesize(), 4096)).first { number in
			var held = stat()
			return fstat(number, &held) == 0 && held.st_dev == named.st_dev && held.st_ino == named.st_ino
		})
	}

	/// Whether this process has the file or folder at `path` open.
	static func isOpen(_ path: String) -> Bool {
		var named = stat()
		guard lstat(path, &named) == 0 else { return false }
		return (0..<min(getdtablesize(), 4096)).contains { number in
			var held = stat()
			return fstat(number, &held) == 0 && held.st_dev == named.st_dev && held.st_ino == named.st_ino
		}
	}

	/// Makes `number` stand for what `other` is open on, and closes `other`.
	static func replace(_ number: Int32, by other: Int32) {
		XCTAssertGreaterThanOrEqual(other, 0)
		XCTAssertEqual(dup2(other, number), number)
		Darwin.close(other)
	}
}

enum HeldSocket {
	/// The sockets this process has open.
	static func all() -> Set<Int32> {
		Set((0..<min(getdtablesize(), 4096)).filter { number in
			var held = stat()
			return fstat(number, &held) == 0 && held.st_mode & S_IFMT == S_IFSOCK
		})
	}
}
