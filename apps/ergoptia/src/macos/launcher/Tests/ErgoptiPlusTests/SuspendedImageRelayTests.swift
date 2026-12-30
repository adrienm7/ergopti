// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageRelayTests.swift

// ==============================================================================
// MODULE: Suspended Image Relay Tests
// DESCRIPTION:
// The sign-in relay of the managed daemon, played by a script: what it is
// started with, the one line it may say, and that it never outlives its owner.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageRelayTests: XCTestCase {
	private typealias Relay = SuspendedImageProxyRelay
	private var folder: URL!, files = 0
	private var program: String { folder.appendingPathComponent(Relay.executableName).path }
	private let token = String(repeating: "0", count: 62) + "9f"
	private var line: String { "{\"schema\":1,\"port\":4321,\"token\":\"\(token)\"}" }

	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create(); files = openFileCount() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder); XCTAssertEqual(openFileCount(), files); assertNoChild() }

	private func write(_ script: String) throws {
		try? FileManager.default.removeItem(atPath: program)
		try Data("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n\(script)\n".utf8).write(to: URL(fileURLWithPath: program))
		XCTAssertEqual(chmod(program, 0o755), 0)
	}
	private func request(_ environment: [String: String] = [:]) -> ManagedProxyRelayRequest {
		.init(upstream: "http://proxy:8080", dialMilliseconds: 11, handshakeMilliseconds: 22, idleMilliseconds: 33, environment: environment)
	}
	private func pause() { usleep(LauncherTimings.testFastPoll.microseconds) }
	private func start(_ relay: Relay, _ script: String, _ environment: [String: String] = [:], errors: Int32 = -1, within seconds: TimeInterval = 20) throws -> Relay.Outcome {
		try write(script)
		let deadline = Date(timeIntervalSinceNow: seconds)
		return relay.start(path: program, request: request(environment), home: "/home/me", errorDescriptor: errors, remaining: { Date() < deadline },
						   pause: pause, admission: { $0 == self.program })
	}
	/// No process of this test is left to collect.
	private func assertNoChild(_ message: String = "", line: UInt = #line) {
		var status: Int32 = 0
		XCTAssertEqual(waitpid(-1, &status, WNOHANG), -1, message, line: line)
	}
	private func read(_ name: String) throws -> String { try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }

	func testItIsStartedWithItsProxyItsDelaysAndTheUsersTicketAlone() throws {
		setenv("ERGOPTI_TEST_INHERITED", "yes", 1)
		defer { unsetenv("ERGOPTI_TEST_INHERITED") }
		let relay = Relay()
		let outcome = try start(relay, "printf '%s\\n' \"$@\" > arguments; /usr/bin/env > variables; echo '\(line)'; cat > heard; echo end > ended",
								["KRB5_CONFIG": "/k", "KRB5CCNAME": "FILE:/t"])
		XCTAssertEqual(outcome, .route(port: 4321, token: token))
		XCTAssertEqual(try read("arguments").split(separator: "\n"), ["listen", "--upstream", "http://proxy:8080", "--dial-timeout-ms", "11", "--handshake-timeout-ms", "22", "--idle-timeout-ms", "33"])
		let variables = Set(try read("variables").split(separator: "\n").map(String.init).filter { !$0.hasPrefix("PWD=") && !$0.hasPrefix("_=") && !$0.hasPrefix("SHLVL=") && !$0.hasPrefix("OLDPWD=") })
		XCTAssertEqual(variables, ["HOME=/home/me", "LANG=en_US.UTF-8", "PATH=/usr/bin:/bin:/usr/sbin:/sbin", "KRB5_CONFIG=/k", "KRB5CCNAME=FILE:/t"])
		XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("ended").path), "it serves until its input ends")
		XCTAssertEqual(try start(relay, "echo '\(line)'"), .refused("relay_unavailable"), "one relay at a time")
		XCTAssertEqual(relay.stop(pause: pause), 0)
		XCTAssertEqual(try read("ended"), "end\n"); XCTAssertEqual(try read("heard"), "")
		XCTAssertEqual(relay.stop(pause: pause), 0, "once is enough")
		assertNoChild("no child is left")
	}

	/// The guardian ignores or holds back these signals; the relay it starts must still end by them.
	func testItEndsByTheSignalsItsOwnerIgnores() throws {
		let kinds = [SIGTERM, SIGINT, SIGHUP, SIGPIPE]
		for kind in kinds {
			let old = Darwin.signal(kind, SIG_IGN)
			defer { _ = Darwin.signal(kind, old) }
			XCTAssertEqual(try start(Relay(), "kill -\(kind) $$; echo '\(line)'; cat"), .refused("relay_unavailable"), "ignored \(kind)")
			assertNoChild()
			_ = Darwin.signal(kind, old)
			var held = sigset_t(), before = sigset_t()
			sigemptyset(&held); sigaddset(&held, kind)
			XCTAssertEqual(pthread_sigmask(SIG_BLOCK, &held, &before), 0)
			defer { pthread_sigmask(SIG_SETMASK, &before, nil) }
			XCTAssertEqual(try start(Relay(), "kill -\(kind) $$; echo '\(line)'; cat"), .refused("relay_unavailable"), "held \(kind)")
			assertNoChild()
		}
	}

	func testItsComplaintsGoWhereTheOwnerWants() throws {
		let errors = open(folder.appendingPathComponent("errors").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
		defer { Darwin.close(errors) }
		let relay = Relay()
		XCTAssertEqual(try start(relay, "echo oops >&2; echo '\(line)'; cat", errors: errors), .route(port: 4321, token: token))
		XCTAssertEqual(relay.stop(pause: pause), 0)
		XCTAssertEqual(try read("errors"), "oops\n")
		XCTAssertGreaterThanOrEqual(fcntl(errors, F_GETFD), 0, "it stays its owner's")
	}

	func testAnythingElseThanItsLineRefusesIt() throws {
		let long = String(repeating: "x", count: 300)
		for (script, reason) in [("exit 3", "relay_listen_failed"), ("exit 4", "relay_unavailable"), ("exit 0", "relay_unavailable"), ("kill -9 $$", "relay_unavailable"),
								 ("echo no; cat", "relay_unavailable"), ("printf '%s\\nmore' '\(line)'; cat", "relay_unavailable"), ("printf \(long); cat", "relay_unavailable"),
								 ("echo '\(line)' | tr 1 2; exit 3", "relay_listen_failed"), ("exec >&-; cat", "relay_unavailable")] {
			let relay = Relay()
			XCTAssertEqual(try start(relay, script), .refused(reason), script)
			XCTAssertEqual(relay.stop(pause: pause), 0, "\(script): nothing is left to stop")
			assertNoChild(script)
		}
	}
	func testALineInPiecesIsRead() throws {
		let relay = Relay(), half = line.index(line.startIndex, offsetBy: 20)
		XCTAssertEqual(try start(relay, "printf '%s' '\(line[..<half])'; sleep 0.1; printf '%s\\n' '\(line[half...])'; cat"), .route(port: 4321, token: token))
		XCTAssertEqual(relay.stop(pause: pause), 0)
	}

	func testARelayThatSaysNothingEndsWithTheAdmission() throws {
		let relay = Relay()
		XCTAssertEqual(try start(relay, "cat", within: 0.3), .refused("relay_unavailable"))
		XCTAssertEqual(relay.stop(pause: pause), 0)
		assertNoChild()
	}

	func testARelayThatFailsOrStaysIsSaid() throws {
		let failing = Relay()
		XCTAssertEqual(try start(failing, "echo '\(line)'; cat; exit 1"), .route(port: 4321, token: token))
		XCTAssertEqual(failing.stop(pause: pause), EIO)
		let staying = Relay()
		XCTAssertEqual(try start(staying, "echo '\(line)'; exec sleep 60"), .route(port: 4321, token: token))
		var pauses = 0
		let started = ProcessInfo.processInfo.systemUptime
		XCTAssertEqual(staying.stop { pauses += 1; self.pause() }, ETIMEDOUT)
		XCTAssertGreaterThan(pauses, 0)
		XCTAssertGreaterThanOrEqual(ProcessInfo.processInfo.systemUptime - started, LauncherTimings.proxyRelayStopGrace.seconds)
		assertNoChild("it is ended and collected")
	}

	func testAProgramThatIsRefusedOrCannotRunIsUnavailable() throws {
		try write("echo '\(line)'")
		let relay = Relay()
		XCTAssertEqual(relay.start(path: program, request: request(), home: "/", errorDescriptor: -1, remaining: { true }, pause: pause, admission: { _ in false }), .refused("relay_unavailable"))
		XCTAssertEqual(chmod(program, 0o644), 0)
		XCTAssertEqual(relay.start(path: program, request: request(), home: "/", errorDescriptor: -1, remaining: { true }, pause: pause, admission: { _ in true }), .refused("relay_unavailable"))
		_ = relay.stop(pause: pause)
	}

	// ============================
	// ===== 1.1) Admission =====
	// ============================

	func testOnlyASignedProgramNobodyElseChangesIsAdmitted() throws {
		XCTAssertEqual(Relay.path(beside: "/Apps/A.app/Contents/MacOS/A"), "/Apps/A.app/Contents/MacOS/ergopti-proxy-relay")
		var asked: [String] = []
		func admitted(_ change: (String) throws -> Void = { _ in }, signed: @escaping (String) -> Bool = { _ in true }) throws -> Bool {
			try write(":")
			try change(program)
			return Relay.admitted(program) { asked.append($0); return signed($0) }
		}
		XCTAssertTrue(try admitted()); XCTAssertEqual(asked, [program])
		XCTAssertFalse(try admitted(signed: { _ in false }))
		for mode in [0o775, 0o757, 0o4755, 0o2755, 0o644] as [mode_t] { XCTAssertFalse(try admitted({ XCTAssertEqual(chmod($0, mode), 0) }), String(mode, radix: 8)) }
		for mode in [0o700, 0o500, 0o555] as [mode_t] { XCTAssertTrue(try admitted({ XCTAssertEqual(chmod($0, mode), 0) }), String(mode, radix: 8)) }
		XCTAssertFalse(try admitted({ XCTAssertEqual(unlink($0), 0) }), "absent")
		XCTAssertFalse(try admitted({ XCTAssertEqual(truncate($0, 0), 0) }), "empty")
		XCTAssertTrue(try admitted({ XCTAssertEqual(truncate($0, 1), 0) }), "one byte")
		XCTAssertFalse(try admitted({ XCTAssertEqual(unlink($0), 0); XCTAssertEqual(symlink("/bin/sh", $0), 0) }), "a link")
		XCTAssertFalse(try admitted({ XCTAssertEqual(unlink($0), 0); XCTAssertEqual(mkdir($0, 0o755), 0) }), "a folder")
		XCTAssertFalse(try admitted(signed: { path in
			XCTAssertEqual(rename(path, path + "2"), 0)
			return FileManager.default.createFile(atPath: path, contents: Data("x".utf8))
		}), "replaced while its signature is read")
		XCTAssertFalse(try admitted(signed: { unlink($0) == 0 }), "removed while its signature is read")
	}

	// ==========================================
	// ===== 1.2) The line and the request =====
	// ==========================================

	func testTheLineIsExact() {
		func parsed(_ text: String) -> Relay.Outcome? { Relay.parseLine(Data(text.utf8)) }
		func line(schema: String = "1", port: String = "1", token: String) -> String { "{\"schema\":\(schema),\"port\":\(port),\"token\":\"\(token)\"}" }
		XCTAssertEqual(parsed(line(token: token)), .route(port: 1, token: token))
		XCTAssertEqual(parsed(line(port: "65535", token: token)), .route(port: 65_535, token: token))
		for text in [line(schema: "2", token: token), line(schema: "true", token: token), line(port: "0", token: token), line(port: "65536", token: token), line(port: "-1", token: token),
					 line(port: "1.5", token: token), line(port: "\"1\"", token: token), line(token: token + "0"), line(token: String(token.dropLast())), "[]", "",
					 "{\"schema\":1,\"port\":1}", "{\"schema\":1,\"port\":1,\"token\":\"\(token)\",\"more\":1}"] {
			XCTAssertNil(parsed(text), text)
		}
		for last in ["g", ":", "/", "`", "A"] { XCTAssertNil(parsed(line(token: String(token.dropLast()) + last)), last) }
		for last in ["0", "9", "a", "f"] { XCTAssertNotNil(parsed(line(token: String(token.dropLast()) + last)), last) }
		let base = line(token: token)
		XCTAssertNotNil(parsed(base + String(repeating: " ", count: 256 - base.utf8.count)))
		XCTAssertNil(parsed(base + String(repeating: " ", count: 257 - base.utf8.count)))
	}

	func testTheProxyIsAPlainAddress() {
		for good in ["http://a:1", "http://proxy.corp-1.net:65535/", "http://AZaz09.-:80", "http://" + String(repeating: "a", count: 502) + ":80"] {
			XCTAssertTrue(ManagedProxyRelayRequest.validUpstream(good), good)
		}
		for bad in ["https://a:1", "a:1", "http://a", "http://:80", "http://a:", "http://a:0", "http://a:65536", "http://a:123456", "http://a:+1", "http://a:1:", "http://a:1//", "http://a:x", "http://a:1/x",
					"http://u@a:1", "http://a_b:1", "http://a/b:1", "http://a[:1", "http://a{:1", "http://a,:1", "http://a`:1", "http://a::1", "http://é:1", "http://a:/", "http://a:00001:",
					"http://" + String(repeating: "a", count: 503) + ":80"] {
			XCTAssertFalse(ManagedProxyRelayRequest.validUpstream(bad), bad)
		}
	}

	func testTheRequestFieldsComeTogetherAndBounded() {
		let good: [String: Any] = ["relay_upstream": "http://a:1", "relay_dial_ms": 1, "relay_handshake_ms": 600_000, "relay_idle_ms": 3]
		func parse(_ change: [String: Any?] = [:]) -> ManagedProxyRelayRequest? {
			var fields = good
			for (key, value) in change { fields[key] = value }
			return ManagedProxyRelayRequest.parse(fields) ?? nil
		}
		XCTAssertEqual(parse()?.dialMilliseconds, 1); XCTAssertEqual(parse()?.handshakeMilliseconds, 600_000); XCTAssertEqual(parse()?.environment, [:])
		if case .some(.none) = ManagedProxyRelayRequest.parse(["other": 1]) {} else { XCTFail("no relay is asked") }
		for key in good.keys { XCTAssertNil(parse([key: nil as Any?]), key) }
		XCTAssertNil(ManagedProxyRelayRequest.parse(["relay_environment": ["KRB5CCNAME": "x"]]), "variables alone")
		for key in ["relay_dial_ms", "relay_handshake_ms", "relay_idle_ms"] { for value in [0, 600_001, -1, 1.5, true, "1"] as [Any] { XCTAssertNil(parse([key: value]), "\(key) \(value)") } }
		XCTAssertNil(parse(["relay_dial_ms": Float(2)])); XCTAssertNil(parse(["relay_dial_ms": NSNumber(value: UInt64.max)]))
		let limit = String(repeating: "x", count: 4096)
		XCTAssertEqual(parse(["relay_environment": ["KRB5CCNAME": limit]])?.environment, ["KRB5CCNAME": limit])
		for value in [[:], ["PATH": "x"], ["KRB5CCNAME": ""], ["KRB5CCNAME": limit + "x"], ["KRB5CCNAME": "a\nb"], ["KRB5CCNAME": "a\rb"], ["KRB5CCNAME": "a\0b"], ["KRB5CCNAME": 1], "x"] as [Any] {
			XCTAssertNil(parse(["relay_environment": value]), "\(value)".prefix(60).description)
		}
	}
}
