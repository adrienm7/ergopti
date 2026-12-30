// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedOllamaRolePatienceTests.swift

// ==============================================================================
// MODULE: Managed Ollama Role Patience Tests
// DESCRIPTION:
// The local AI's role while it waits: interrupted, orphaned, refused a file by
// the system, or in front of a server and a reader that never answer.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedOllamaRolePatienceTests: XCTestCase {
	private let home = "/private/home"
	private var formerHome = ""
	private var formerSignals: [(Int32, sigaction)] = []
	private var opened: [Int32] = []
	private let probeFlag = ManagedOllamaAPIWorker.probeFlag, requestFlag = ManagedOllamaAPIWorker.requestFlag

	override func setUp() {
		formerHome = String(cString: getenv("HOME"))
		setenv("HOME", home, 1)
		// The role run in this process ignores these for good: each test gives them back.
		for number in [SIGTERM, SIGINT, SIGHUP, SIGPIPE] {
			var former = sigaction()
			XCTAssertEqual(sigaction(number, nil, &former), 0)
			formerSignals.append((number, former))
		}
		signal(SIGPIPE, SIG_IGN)
	}
	override func tearDown() {
		for descriptor in opened { Darwin.close(descriptor) }
		for (number, former) in formerSignals { var former = former; sigaction(number, &former, nil) }
		setenv("HOME", formerHome, 1)
	}

	private func makePipe() -> (read: Int32, write: Int32) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		for end in ends { XCTAssertEqual(fcntl(end, F_SETFD, FD_CLOEXEC), 0) }
		return (ends[0], ends[1])
	}
	private func with<Answer>(input: Int32, output: Int32? = nil, _ body: () throws -> Answer) rethrows -> Answer {
		fflush(nil)
		let savedInput = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10), savedOutput = fcntl(STDOUT_FILENO, F_DUPFD_CLOEXEC, 10)
		dup2(input, STDIN_FILENO)
		if let output { dup2(output, STDOUT_FILENO) }
		defer { dup2(savedInput, STDIN_FILENO); dup2(savedOutput, STDOUT_FILENO); Darwin.close(savedInput); Darwin.close(savedOutput) }
		return try body()
	}
	private func file(_ text: String) throws -> Int32 {
		let path = NSTemporaryDirectory() + "ollama-input-" + UUID().uuidString
		try Data(text.utf8).write(to: URL(fileURLWithPath: path))
		defer { unlink(path) }
		opened.append(Darwin.open(path, O_RDONLY | O_CLOEXEC))
		return opened.last!
	}
	private func run(_ arguments: String...) -> Int32 { ManagedOllamaAPIWorker.run(arguments: ["launcher"] + arguments) }
	/// A port of this computer. With a `queue`, the number of callers it lets wait, it is held until the test ends;
	/// without one it is given back, because only a port nobody holds refuses at once on every system.
	private func port(queue: Int32? = nil) -> UInt16 {
		let descriptor = socket(AF_INET, SOCK_STREAM, 0)
		_ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
		defer { if queue == nil { Darwin.close(descriptor) } else { opened.append(descriptor) } }
		var address = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
		address.sin_family = sa_family_t(AF_INET)
		address.sin_addr.s_addr = in_addr_t(INADDR_LOOPBACK).bigEndian
		withUnsafeMutablePointer(to: &address) { pointer in
			pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
				XCTAssertEqual(Darwin.bind(descriptor, $0, size), 0)
				XCTAssertEqual(getsockname(descriptor, $0, &size), 0)
			}
		}
		if let queue { XCTAssertEqual(listen(descriptor, queue), 0) }
		return UInt16(bigEndian: address.sin_port)
	}
	private func probe(_ port: UInt16, _ milliseconds: Int) throws -> String {
		String(decoding: try JSONSerialization.data(withJSONObject: ["version": 1,
			"executable": home + "/\(kMacOSSupportHomeRelativePath)/ollama-native-http/ollama", "device": "1", "inode": "2",
			"port": Int(port), "timeout_ms": milliseconds] as [String: Any]), as: UTF8.self) + "\n"
	}
	private func reason(_ said: Data) throws -> String? {
		guard said.count > 5 else { return nil }
		return (try JSONSerialization.jsonObject(with: Data(said.dropFirst(5))) as? [String: Any])?["reason"] as? String
	}

	// MARK: - Its input

	func testAnInterruptedWaitForTheRequestGoesOn() throws {
		let text = try probe(port(), 20_000), feed = makePipe(), silent = makePipe()
		defer { [feed.read, feed.write, silent.read, silent.write].forEach { Darwin.close($0) } }
		let status = try with(input: feed.read, output: silent.write) {
			try InterruptedCall.during({ self.run(self.probeFlag, "20000") }, release: { _ = text.withCString { Darwin.write(feed.write, $0, strlen($0)) } })
		}
		XCTAssertEqual(status, 74, "the request was read, and its port is closed")
	}

	func testAnEndAfterAnInterruptionIsAnEnd() throws {
		let feed = makePipe()
		defer { Darwin.close(feed.read) }
		let began = ProcessInfo.processInfo.systemUptime
		let status = try with(input: feed.read) {
			try InterruptedCall.during({ self.run(self.probeFlag, "20000") }, release: { Darwin.close(feed.write) })
		}
		XCTAssertEqual(status, 64)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 10)
	}

	/// An input nobody can read is refused, not asked again until the time is over.
	func testAFolderInThePlaceOfTheInputIsRefusedAtOnce() {
		let folder = Darwin.open(NSTemporaryDirectory(), O_RDONLY | O_CLOEXEC), began = ProcessInfo.processInfo.systemUptime
		opened.append(folder)
		XCTAssertEqual(with(input: folder) { run(probeFlag, "20000") }, 64)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 10)
	}

	/// The system may refuse the wait itself: its end is then the role's.
	func testAWaitTheSystemRefusesEndsIt() {
		let feed = makePipe(), over = DispatchSemaphore(value: 0), restored = DispatchSemaphore(value: 0)
		defer { Darwin.close(feed.read); Darwin.close(feed.write) }
		let status = with(input: feed.read) { () -> Int32 in
			Thread.detachNewThread {
				usleep(LauncherTimings.testGuardianSettle.microseconds)
				DescriptorLimit.none { over.wait() }
				restored.signal()
			}
			defer { over.signal(); restored.wait() }
			return run(probeFlag, "20000")
		}
		XCTAssertEqual(status, 64)
	}

	func testARequestNeedsItsOwnWords() {
		XCTAssertEqual(ManagedOllamaAPIWorker.run(arguments: ["launcher"]), 64)
	}

	/// A budget that is no budget is refused on the words alone: the input still belongs to its next reader.
	func testAWrongBudgetIsRefusedBeforeTheInputIsRead() throws {
		let input = try file(String(repeating: " ", count: 100))
		for budget in ["2147483648", "0", "-1"] {
			XCTAssertEqual(with(input: input) { run(requestFlag, "5000", budget) }, 64, budget)
			XCTAssertEqual(lseek(input, 0, SEEK_CUR), 0, budget)
		}
	}

	/// One thousandth is short, and it is a time: some of these many calls begin to read within it.
	func testTheShortestTimesAreTimes() throws {
		let input = try file(String(repeating: " ", count: 100))
		for arguments in [[probeFlag, "1"], [requestFlag, "5000", "1"], [requestFlag, "1", "none"]] {
			var read: off_t = 0
			for _ in 0..<200 where read == 0 {
				XCTAssertEqual(with(input: input) { ManagedOllamaAPIWorker.run(arguments: ["launcher"] + arguments) }, 64)
				read = lseek(input, 0, SEEK_CUR)
			}
			XCTAssertGreaterThan(read, 0, "\(arguments)")
			XCTAssertEqual(lseek(input, 0, SEEK_SET), 0)
		}
	}

	func testNothingIsReadPastTheFirstByteTooMany() throws {
		let input = try file(String(repeating: " ", count: 131_200))
		XCTAssertEqual(with(input: input) { run(probeFlag, "60000") }, 64)
		XCTAssertEqual(lseek(input, 0, SEEK_CUR), 131_073)
	}

	// MARK: - Its connection

	/// The role reads its request, then finds no room for its connection.
	func testNoRoomForAConnectionIsItsOwnEnd() throws {
		let text = try probe(port(), 20_000), feed = makePipe(), answer = makePipe()
		defer { Darwin.close(feed.read); Darwin.close(feed.write); Darwin.close(answer.read) }
		let status = with(input: feed.read, output: answer.write) {
			DescriptorLimit.during { leave in
				Thread.detachNewThread {
					usleep(LauncherTimings.testGuardianSettle.microseconds)
					leave(0)
					_ = text.withCString { Darwin.write(feed.write, $0, strlen($0)) }
				}
				return run(probeFlag, "20000")
			}
		}
		Darwin.close(answer.write)
		var byte: UInt8 = 0
		XCTAssertEqual(Darwin.read(answer.read, &byte, 1), 0, "it has nothing to say without a connection")
		XCTAssertEqual(status, 74)
	}

	/// A server that lets no more callers in does not hold the role past its time.
	func testAServerWithNoRoomIsLeftAtTheTime() throws {
		let number = port(queue: 0)
		var address = sockaddr_in()
		address.sin_family = sa_family_t(AF_INET)
		address.sin_addr.s_addr = in_addr_t(INADDR_LOOPBACK).bigEndian
		address.sin_port = number.bigEndian
		#if !os(Linux)
		address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
		#endif
		for _ in 0..<200 {
			let caller = socket(AF_INET, SOCK_STREAM, 0)
			opened.append(caller)
			_ = fcntl(caller, F_SETFL, O_NONBLOCK)
			_ = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(caller, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
		}
		let input = try file(try probe(number, 1000)), answer = makePipe()
		let status = with(input: input, output: answer.write) { run(probeFlag, "1000") }
		Darwin.close(answer.write)
		var said = [UInt8](repeating: 0, count: 1024)
		let count = Darwin.read(answer.read, &said, said.count)
		Darwin.close(answer.read)
		XCTAssertEqual(try reason(Data(said.prefix(max(0, count)))), "deadline")
		XCTAssertEqual(status, 124)
	}

	/// Nobody reads its output, already full: its last word is lost, its end is not.
	func testAFullOutputDoesNotHoldItsEnd() throws {
		let input = try file(try probe(port(), 5000)), full = makePipe(), block = [UInt8](repeating: 7, count: 4096)
		defer { Darwin.close(full.read); Darwin.close(full.write) }
		_ = fcntl(full.write, F_SETFL, O_NONBLOCK)
		while Darwin.write(full.write, block, block.count) > 0 {}
		_ = fcntl(full.write, F_SETFL, 0)
		XCTAssertEqual(with(input: input, output: full.write) { run(probeFlag, "5000") }, 74)
	}

	/// Between two looks for its server it sleeps.
	func testItWaitsForItsServerWithoutBurningTheProcessor() throws {
		let input = try file(try probe(port(queue: 4), 1500)), silent = makePipe()
		defer { Darwin.close(silent.read); Darwin.close(silent.write) }
		let began = ProcessInfo.processInfo.systemUptime
		var status: Int32 = -1
		let worked = ProcessorTime.ofThisThread { status = with(input: input, output: silent.write) { run(probeFlag, "1500") } }
		XCTAssertEqual(status, 124)
		XCTAssertLessThan(worked, (ProcessInfo.processInfo.systemUptime - began) / 2)
	}

	// MARK: - Its caller

	/// A role whose caller dies ends at once, whether it was still reading or already connected.
	func testARoleWhoseCallerDiesEnds() throws {
		for connected in [false, true] {
			let number = port(queue: 4), server = opened.last!
			let shell = Process(), input = Pipe(), output = Pipe()
			shell.executableURL = URL(fileURLWithPath: "/bin/sh")
			shell.arguments = ["-c", "exec 3<&0; \"$0\" \"$@\" <&3 & exec 3<&- >/dev/null; wait", try OwnedProgramForwardingTests.launcherExecutable().path, probeFlag, "20000"]
			shell.standardInput = input
			shell.standardOutput = output
			try shell.run()
			try input.fileHandleForReading.close()
			try output.fileHandleForWriting.close()
			if connected {
				try input.fileHandleForWriting.write(contentsOf: Data(try probe(number, 20_000).utf8))
				let accepted = accept(server, nil, nil)
				XCTAssertGreaterThanOrEqual(accepted, 0)
				opened.append(accepted)
			} else {
				usleep(LauncherTimings.testGuardianSettle.microseconds)
			}
			let began = ProcessInfo.processInfo.systemUptime
			XCTAssertEqual(kill(shell.processIdentifier, SIGKILL), 0)
			let said = output.fileHandleForReading.readDataToEndOfFile()
			XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 10, "connected: \(connected)")
			XCTAssertEqual(try reason(said), connected ? "cancelled" : nil)
			shell.waitUntilExit()
			try input.fileHandleForWriting.close()
		}
	}
}
