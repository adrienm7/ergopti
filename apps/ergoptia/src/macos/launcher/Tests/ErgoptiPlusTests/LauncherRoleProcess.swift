// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherRoleProcess.swift

// ==============================================================================
// MODULE: Launcher Role Process
// DESCRIPTION:
// The real launcher in one of its headless roles, with its streams held by the
// test. Its first argument can name another program: a role that starts itself
// again then starts that one, so a script can play the other side badly.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LauncherRoleProcess {
	let process: pid_t
	/// The test's ends: what the role reads, what it writes, and the socket it finds at descriptor 3.
	private(set) var input: Int32, output: Int32, control: Int32
	private var status: Int32?

	/// - Parameters:
	///   - arguments: What follows the program's name.
	///   - name: The program's name when it is not its own path.
	///   - withoutInput: Starts it with no standard input at all.
	///   - socket: Gives it a socket at descriptor 3, the one the test then talks through.
	///   - withoutControl: Leaves descriptor 3 closed, whatever this process holds there.
	///   - errors: The file its error output goes to.
	///   - place: Another copy of the launcher to start, for a role that looks at its own bundle.
	///   - changes: Variables added to the test's own environment.
	init(_ arguments: [String], named name: String? = nil, withoutInput: Bool = false, socket: Bool = false, withoutControl: Bool = false, errors: String? = nil, at place: String? = nil,
		 changes: [String: String] = [:]) throws {
		let program = try place ?? OwnedProgramForwardingTests.launcherExecutable().path
		var feed: [Int32] = [-1, -1], read: [Int32] = [-1, -1], pair: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&feed), 0)
		XCTAssertEqual(pipe(&read), 0)
		if socket { XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0) }
		// High numbers, so that no source of a copy below is another one's target.
		func raise(_ descriptor: Int32) -> Int32 {
			guard descriptor >= 0 else { return -1 }
			let high = fcntl(descriptor, F_DUPFD_CLOEXEC, 10)
			Darwin.close(descriptor)
			return high
		}
		let theirs = [raise(feed[0]), raise(read[1]), raise(pair[1])]
		input = raise(feed[1]); output = raise(read[0]); control = raise(pair[0])
		var actions: posix_spawn_file_actions_t?, child: pid_t = 0
		XCTAssertEqual(posix_spawn_file_actions_init(&actions), 0)
		defer { posix_spawn_file_actions_destroy(&actions); theirs.filter { $0 >= 0 }.forEach { Darwin.close($0) } }
		XCTAssertEqual(withoutInput ? posix_spawn_file_actions_addclose(&actions, STDIN_FILENO)
			: posix_spawn_file_actions_adddup2(&actions, theirs[0], STDIN_FILENO), 0)
		XCTAssertEqual(posix_spawn_file_actions_adddup2(&actions, theirs[1], STDOUT_FILENO), 0)
		if socket { XCTAssertEqual(posix_spawn_file_actions_adddup2(&actions, theirs[2], 3), 0) }
		if withoutControl {
			// Opened first: closing a number that is not open is an error on a Mac.
			XCTAssertEqual(posix_spawn_file_actions_adddup2(&actions, theirs[0], 3), 0)
			XCTAssertEqual(posix_spawn_file_actions_addclose(&actions, 3), 0)
		}
		if let errors { XCTAssertEqual(posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, errors, O_WRONLY | O_CREAT | O_TRUNC, 0o600), 0) }
		var argv = ([name ?? program] + arguments).map { strdup($0) } + [nil]
		var envp = ProcessInfo.processInfo.environment.merging(changes) { $1 }.map { strdup($0.key + "=" + $0.value) } + [nil]
		defer { (argv + envp).forEach { free($0) } }
		let error = posix_spawn(&child, program, &actions, nil, &argv, &envp)
		guard error == 0 else { throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO) }
		process = child
	}
	deinit { end() }

	func say(_ text: String, line: UInt = #line) {
		let target = control >= 0 ? control : input
		XCTAssertEqual(text.withCString { Darwin.write(target, $0, strlen($0)) }, text.utf8.count, line: line)
	}
	func hangUp() {
		if control >= 0 { _ = shutdown(control, Int32(SHUT_WR)) } else { Darwin.close(input); input = -1 }
	}
	/// Closes both ways of its socket, as a driver that was killed does.
	func vanish() { Darwin.close(control); control = -1 }
	/// Closes the end that reads what it writes, as an interface that went away does.
	func stopListening() { Darwin.close(output); output = -1 }
	/// The next line it says, or nil once it says nothing more.
	func next() -> String? {
		var line: [UInt8] = [], byte: UInt8 = 0
		let source = control >= 0 ? control : output
		while true {
			var event = pollfd(fd: source, events: Int16(POLLIN), revents: 0)
			guard Darwin.poll(&event, 1, 20_000) > 0, Darwin.read(source, &byte, 1) == 1 else { return line.isEmpty ? nil : String(decoding: line, as: UTF8.self) }
			if byte == 10 { return String(decoding: line, as: UTF8.self) }
			line.append(byte)
		}
	}
	func rest() -> [String] {
		var lines: [String] = []
		while let line = next() { lines.append(line) }
		return lines
	}
	/// Its exit code, or the negated signal that ended it; nil when it never ends.
	func exit() -> Int32? {
		let deadline = Date(timeIntervalSinceNow: 20)
		while status == nil && Date() < deadline {
			var raw: Int32 = 0
			if waitpid(process, &raw, WNOHANG) == process { status = raw & 0x7f == 0 ? (raw >> 8) & 0xff : -(raw & 0x7f); break }
			usleep(LauncherTimings.testFastPoll.microseconds)
		}
		return status
	}
	/// Ends it whatever it does, and closes the test's ends.
	func end() {
		for descriptor in [input, output, control] where descriptor >= 0 { Darwin.close(descriptor) }
		input = -1; output = -1; control = -1
		guard status == nil else { return }
		kill(process, SIGKILL)
		var raw: Int32 = 0
		while waitpid(process, &raw, 0) == -1 && errno == EINTR {}
		status = -SIGKILL
	}
}
