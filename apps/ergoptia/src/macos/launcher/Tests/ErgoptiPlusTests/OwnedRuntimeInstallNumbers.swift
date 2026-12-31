// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallNumbers.swift

// ==============================================================================
// MODULE: Owned Runtime Install Numbers
// DESCRIPTION:
// What the tests of an install share: the cause a refusal names, the numbers of the
// files an owner holds, and a process with few numbers left for its files.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// The case and the check a refusal names, or "accepted".
func installCause(_ body: () throws -> Void) -> String {
	OwnedRuntimeInstallTrail.clearLastRefusal()
	do { try body() } catch { return OwnedRuntimeInstallTrail.lastRefusal(or: error) }
	return "accepted"
}

/// The numbers of the open files an owner keeps under this name, in their order.
func heldNumbers(_ name: String, of owner: Any) -> [Int32] {
	guard let value = Mirror(reflecting: owner).children.first(where: { $0.label == name })?.value else { return [] }
	if let number = value as? Int32 { return [number] }
	if let numbers = value as? [Int32] { return numbers }
	return Mirror(reflecting: value).children.flatMap { heldNumbers("descriptor", of: $0.value) }
}

/// The lowest numbers the next files of this process get.
func nextNumbers(_ count: Int) -> [Int32] {
	Array((Int32(0)...).lazy.filter { fcntl($0, F_GETFD) == -1 }.prefix(count))
}

// ================================
// ===== 1.1) Few numbers left =====
// ================================

/// Runs the body when this process may open `room` more files and no other.
func withRoom<T>(for room: Int, _ body: () throws -> T) throws -> T {
	var former = rlimit()
	XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
	var tight = rlimit(rlim_cur: rlim_t(try XCTUnwrap(nextNumbers(room + 1).last)), rlim_max: former.rlim_max)
	XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &tight), 0)
	defer { XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0) }
	return try body()
}

/// Runs the body with exactly these numbers free among the first ones, and none above them when it is the last.
func withFree<T>(_ free: Set<Int32>, below end: Int32, last: Bool = false, _ body: () throws -> T) throws -> T {
	var saved: [Int32: Int32] = [:]
	let filler = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)
	XCTAssertGreaterThanOrEqual(filler, 0)
	let high = fcntl(filler, F_DUPFD_CLOEXEC, 200)
	Darwin.close(filler)
	fflush(nil)
	for number in 0..<end {
		if fcntl(number, F_GETFD) != -1 { saved[number] = fcntl(number, F_DUPFD_CLOEXEC, 200) }
		if free.contains(number) { Darwin.close(number) } else if saved[number] == nil { dup2(high, number) }
	}
	var former = rlimit()
	XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
	var tight = rlimit(rlim_cur: rlim_t(end), rlim_max: former.rlim_max)
	if last { XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &tight), 0) }
	defer {
		if last { setrlimit(RLIMIT_NOFILE, &former) }
		for number in 0..<end {
			guard let copy = saved[number] else { Darwin.close(number); continue }
			dup2(copy, number)
			Darwin.close(copy)
		}
		Darwin.close(high)
	}
	return try body()
}
