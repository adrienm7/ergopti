// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SystemLimitFixture.swift

// ==============================================================================
// MODULE: System Limit Fixture
// DESCRIPTION:
// What a role costs the processor while it waits, and how it behaves when the
// system lets it open hardly any file.
// ==============================================================================

import Darwin
import Foundation
import XCTest

/// Processor time, to tell a wait from a loop that asks again and again.
enum ProcessorTime {
	/// RUSAGE_CHILDREN, whose type is not the same on every system.
	private static let ended: Int32 = -1

	/// The seconds this thread worked during `body`.
	static func ofThisThread(_ body: () throws -> Void) rethrows -> TimeInterval {
		func now() -> TimeInterval {
			var time = timespec()
			XCTAssertEqual(clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time), 0)
			return TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000
		}
		let before = now()
		try body()
		return now() - before
	}

	/// The seconds the children ended during `body` worked, theirs included.
	static func ofChildren(_ body: () throws -> Void) rethrows -> TimeInterval {
		func now() -> TimeInterval {
			var usage = rusage()
			XCTAssertEqual(getrusage(ended, &usage), 0)
			return [usage.ru_utime, usage.ru_stime].reduce(0) { $0 + TimeInterval($1.tv_sec) + TimeInterval($1.tv_usec) / 1_000_000 }
		}
		let before = now()
		try body()
		return now() - before
	}
}

/// The open files this process may still have.
enum DescriptorLimit {
	private static func set(_ number: rlim_t) {
		var limit = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &limit), 0)
		limit.rlim_cur = number
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &limit), 0)
	}
	private static var current: rlim_t {
		var limit = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &limit), 0)
		return limit.rlim_cur
	}

	/// Runs `body` with no file allowed: the system then refuses to open one, and to wait on one.
	static func none<Answer>(_ body: () throws -> Answer) rethrows -> Answer {
		let usual = current
		defer { set(usual) }
		set(0)
		return try body()
	}

	/// Runs `body`, which calls what it is given to leave room for `count` more files only.
	static func during<Answer>(_ body: (_ leave: @escaping (Int32) -> Void) throws -> Answer) rethrows -> Answer {
		let usual = current
		defer { set(usual) }
		return try body { count in
			// The lowest free numbers are the next ones given: the limit stands just after the last allowed one.
			var free: Int32 = 0, number: Int32 = 0
			while free < count || fcntl(number, F_GETFD) >= 0 {
				if fcntl(number, F_GETFD) < 0 { free += 1 }
				number += 1
			}
			set(rlim_t(number))
		}
	}
}
