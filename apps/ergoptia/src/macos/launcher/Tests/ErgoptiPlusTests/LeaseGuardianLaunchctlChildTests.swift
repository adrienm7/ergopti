// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianLaunchctlChildTests.swift

// ==============================================================================
// MODULE: Lease Guardian Launchctl Child Tests
// DESCRIPTION:
// The child that stands for launchctl is started from a process that may have no
// standard streams, or that ignores its children: its exact end is reported all
// the same, and no stream of the launcher is left taken.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianLaunchctlChildTests: XCTestCase {
	/// Runs a child that ends with 7 while these standard streams are closed, then puts them back.
	private func status(without streams: [Int32]) -> (status: Int32?, leftOpen: [Int32]) {
		fflush(stdout)
		let saved = streams.map { fcntl($0, F_DUPFD_CLOEXEC, 100) }
		streams.forEach { Darwin.close($0) }
		let status = PosixGuardianLaunchctlRunner(program: "/bin/sh", timeout: 20).exitStatus(arguments: ["-c", "exit 7"])
		let leftOpen = streams.filter { fcntl($0, F_GETFD) != -1 }
		for (stream, copy) in zip(streams, saved) {
			_ = dup2(copy, stream)
			Darwin.close(copy)
		}
		return (status, leftOpen)
	}

	func testAChildIsStartedEvenWithoutTheStandardStreams() {
		for streams in [[STDIN_FILENO], [STDERR_FILENO], [STDIN_FILENO, STDOUT_FILENO]] {
			let result = status(without: streams)
			XCTAssertEqual(result.status, 7, "without \(streams)")
			XCTAssertEqual(result.leftOpen, [], "without \(streams)")
		}
	}

	/// An ignored child is collected by the system before its end can be read.
	func testAnIgnoredChildSignalDoesNotLoseTheEndOfTheChild() {
		let previous = Darwin.signal(SIGCHLD, SIG_IGN)
		defer { _ = Darwin.signal(SIGCHLD, previous) }
		XCTAssertEqual(PosixGuardianLaunchctlRunner(program: "/bin/sh", timeout: 20).exitStatus(arguments: ["-c", "exit 7"]), 7)
	}
}
