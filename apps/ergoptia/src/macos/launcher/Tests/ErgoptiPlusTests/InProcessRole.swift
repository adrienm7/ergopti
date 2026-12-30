// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/InProcessRole.swift

// ==============================================================================
// MODULE: In-Process Role
// DESCRIPTION:
// Runs one of the launcher's headless roles inside the test's own process, so
// that what it asks of the system can be answered by the test. Its standard
// input and output are pipes the test holds meanwhile.
// ==============================================================================

import Darwin
import Foundation
import XCTest

/// Runs the role and gives the lines it wrote, with its exit status.
/// - Parameters:
///   - words: What is already written on its input when it starts.
///   - hangsUp: Closes its input after these words.
///   - react: Sees everything written so far after each piece; its answer is written on the input, and "" closes it.
func inProcessRole(_ words: String = "", hangsUp: Bool = false, react: @escaping (String) -> String? = { _ in nil },
				   _ role: () -> Int32) -> (said: [String], exit: Int32) {
	var feed: [Int32] = [-1, -1], ends: [Int32] = [-1, -1]
	XCTAssertEqual(pipe(&feed), 0); XCTAssertEqual(pipe(&ends), 0)
	for descriptor in feed + ends { XCTAssertEqual(fcntl(descriptor, F_SETFD, FD_CLOEXEC), 0) }
	fflush(stdout)
	let output = fcntl(STDOUT_FILENO, F_DUPFD_CLOEXEC, 10), input = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10)
	XCTAssertEqual(dup2(feed[0], STDIN_FILENO), STDIN_FILENO); XCTAssertEqual(dup2(ends[1], STDOUT_FILENO), STDOUT_FILENO)
	Darwin.close(feed[0]); Darwin.close(ends[1])
	func write(_ text: String) { _ = text.withCString { Darwin.write(feed[1], $0, strlen($0)) } }
	write(words)
	if hangsUp { Darwin.close(feed[1]); feed[1] = -1 }
	let done = DispatchSemaphore(value: 0)
	var said = Data()
	Thread.detachNewThread {
		var bytes = [UInt8](repeating: 0, count: 65_536)
		while true {
			let count = Darwin.read(ends[0], &bytes, bytes.count)
			if count <= 0 { break }
			said.append(contentsOf: bytes.prefix(count))
			guard feed[1] >= 0, let answer = react(String(decoding: said, as: UTF8.self)) else { continue }
			if answer.isEmpty { Darwin.close(feed[1]); feed[1] = -1 } else { write(answer) }
		}
		done.signal()
	}
	// A role ignores the signals it answers itself: every program a later test starts would inherit that.
	let signals = [SIGTERM, SIGINT]
	var former = Array(repeating: sigaction(), count: signals.count)
	for (index, number) in signals.enumerated() { XCTAssertEqual(sigaction(number, nil, &former[index]), 0) }
	defer { for (index, number) in signals.enumerated() { XCTAssertEqual(sigaction(number, &former[index], nil), 0) } }
	let status = role()
	XCTAssertEqual(dup2(output, STDOUT_FILENO), STDOUT_FILENO); XCTAssertEqual(dup2(input, STDIN_FILENO), STDIN_FILENO)
	done.wait()
	for descriptor in [output, input, ends[0], feed[1]] where descriptor >= 0 { Darwin.close(descriptor) }
	return (String(decoding: said, as: UTF8.self).split(separator: "\n").map(String.init), status)
}

extension XCTestCase {
	/// Refuses, until this test ends, the signal that a write to a reader who left would raise: every role of the
	/// launcher does so first. Without it one such write kills the process, and with it every test that follows.
	func ignoreBrokenPipesAsARole() {
		let former = signal(SIGPIPE, SIG_IGN)
		addTeardownBlock { _ = signal(SIGPIPE, former) }
	}
}
