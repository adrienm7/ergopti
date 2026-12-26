// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportLauncherFixture.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Launcher Fixture
// DESCRIPTION:
// A launcher that asks for the virtual keyboard's report, the helper it was given
// and an administrator prompt played by the test: it connects where the launcher
// waits, as the staged helper does, and ends as a real process with a real status.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

/// A child that ends with the status it is told.
final class VHIDReportChild {
	let identifier: pid_t
	private let word: Int32
	private var ended = false
	init() throws {
		var ends: [Int32] = [-1, -1], actions: posix_spawn_file_actions_t?, child: pid_t = 0
		XCTAssertEqual(pipe(&ends), 0)
		for end in ends { XCTAssertEqual(fcntl(end, F_SETFD, FD_CLOEXEC), 0) }
		XCTAssertEqual(posix_spawn_file_actions_init(&actions), 0)
		defer { posix_spawn_file_actions_destroy(&actions); Darwin.close(ends[0]) }
		XCTAssertEqual(posix_spawn_file_actions_adddup2(&actions, ends[0], STDIN_FILENO), 0)
		var arguments: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sh"), strdup("-c"), strdup("read status; exit $status"), nil]
		defer { arguments.forEach { free($0) } }
		var environment: [UnsafeMutablePointer<CChar>?] = [nil]
		XCTAssertEqual(posix_spawn(&child, "/bin/sh", &actions, nil, &arguments, &environment), 0)
		identifier = child; word = ends[1]
	}
	/// Ends it and waits until the kernel says so; its status stays to be read.
	func end(_ status: Int32) {
		guard !ended else { return }
		ended = true
		let line = Array("\(status)\n".utf8)
		XCTAssertEqual(Darwin.write(word, line, line.count), line.count)
		Darwin.close(word)
		var information = siginfo_t()
		while waitid(P_PID, id_t(identifier), &information, WEXITED | WNOWAIT) < 0 && errno == EINTR {}
	}
	func kill() {
		guard !ended else { return }
		ended = true
		Darwin.kill(identifier, SIGKILL); Darwin.close(word)
		var information = siginfo_t()
		while waitid(P_PID, id_t(identifier), &information, WEXITED | WNOWAIT) < 0 && errno == EINTR {}
	}
	deinit {
		kill()
		var status: Int32 = 0
		while waitpid(identifier, &status, 0) < 0 && errno == EINTR {}
	}
}

final class VHIDReportLauncherFixture {
	typealias Operation = OwnedVirtualHIDDaemonReportMainOperation
	static let role = "--request-virtual-hid-daemon-report"
	static let reply = "OWNED_VHD_DAEMON_REPORT_PURPOSE|1|readonly-historical"
	let launcher: OwnedRuntimePublisherFixture, root: URL, helper: URL, program: URL
	var system = Operation.System()
	var users: (uid_t, uid_t) = (501, 501), publisherUsers: (uid_t, uid_t) = (501, 501)
	/// The downloaded helper's signing information, its signer, the hash of each of its two parts and where it runs from.
	var fields: [String: Any], signer: Data, slices: [String: Data] = ["arm64": Data(repeating: 0xaa, count: 20), "x86_64": Data(repeating: 0xbb, count: 20)]
	var place: URL?
	var peer: (ergopti_vhd_report_peer_identity) -> ergopti_vhd_report_peer_identity? = { $0 }
	/// What the administrator's prompt does: it is given the place to meet and answers AppleScript's error.
	var prompted: (VHIDReportLauncherFixture) throws -> NSDictionary? = { _ in nil }
	private(set) var scripts: [String] = [], written: [String] = [], logged: [String] = [], route = "", stage: URL?
	let child: VHIDReportChild
	private var passed: UInt64 = 0
	private let lock = NSLock(), helperCode: SecCode, helperFile: SecStaticCode, parts: [String: SecStaticCode]

	private static func file(_ code: SecCode) throws -> SecStaticCode {
		var file: SecStaticCode?
		XCTAssertEqual(SecCodeCopyStaticCode(code, [], &file), errSecSuccess)
		return try XCTUnwrap(file)
	}
	init(root: URL) throws {
		_ = Darwin.signal(SIGPIPE, SIG_IGN)
		self.root = root
		launcher = try OwnedRuntimePublisherFixture()
		child = try VHIDReportChild()
		helper = root.appendingPathComponent("Downloaded.app")
		program = helper.appendingPathComponent("Contents/MacOS/\(Identifiers.App.name)-Runtime-Installer")
		var code: SecCode?
		let attributes = [kSecGuestAttributePid as String: NSNumber(value: getpid())] as CFDictionary
		XCTAssertEqual(SecCodeCopyGuestWithAttributes(nil, attributes, [], &code), errSecSuccess)
		helperCode = try XCTUnwrap(code)
		helperFile = try Self.file(helperCode)
		parts = ["arm64": try Self.file(helperCode), "x86_64": try Self.file(helperCode)]
		fields = OwnedRuntimePublisherFixture.fields(Identifiers.SigningIds.runtimeInstaller, program: program)
		fields[kSecCodeInfoCdHashes as String] = [Data(repeating: 7, count: 32)]
		signer = launcher.leaf; place = helper
		try writeHelper()
		answerWell()
	}
	func remove() throws { try launcher.remove(); try FileManager.default.removeItem(at: root) }
	/// The downloaded helper: it answers what it is for, and ends.
	func writeHelper(_ text: String = "[ \"$*\" = --query-vhd-daemon-report-purpose ] && [ \"$PATH\" = /usr/bin:/bin:/usr/sbin:/sbin ] && echo '\(reply)'") throws {
		try? FileManager.default.removeItem(at: program)
		try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
		try Data(("#!/bin/sh\n" + text + "\n").utf8).write(to: program)
		XCTAssertEqual(chmod(program.path, 0o755), 0)
	}
	func wait(seconds: UInt64) { lock.lock(); passed += seconds * 1_000_000_000; lock.unlock() }

	private func answerWell() {
		var here = launcher.surroundings()
		let own = here.system, native = system.report.peer, bundle = here.path, user = here
		here.users = { [unowned self] in users }
		here.path = { [unowned self] in $0 === helperFile ? place : bundle($0) }
		here.system.staticCode = { [unowned self] in $0 === helperCode ? (errSecSuccess, helperFile) : own.staticCode($0) }
		here.system.information = { [unowned self] asked in
			if asked === helperFile { return (errSecSuccess, fields) }
			guard let part = parts.first(where: { $0.value === asked })?.key else { return own.information(asked) }
			return (errSecSuccess, slices[part].map { [kSecCodeInfoUnique as String: $0] } ?? [:])
		}
		here.system.certificate = { [unowned self] in
			$0[kSecCodeInfoIdentifier as String] as? String == Identifiers.SigningIds.runtimeInstaller ? signer : own.certificate($0)
		}
		system.report.surroundings = here
		system.report.arguments = { ["launcher", Self.role] }
		system.report.administrator = getuid()
		system.report.meetings = root.path
		system.report.clock = { [unowned self] in
			lock.lock(); defer { lock.unlock() }
			return OwnedVirtualHIDDaemonReportClock.now().map { $0 + passed }
		}
		// The test holds the helper's end; the kernel is taken to name the child instead.
		system.report.peer = { [unowned self] in native($0).flatMap { var found = $0; found.pid = child.identifier; return peer(found) } }
		system.report.guest = { [unowned self] _ in helperCode }
		system.launcher = { [unowned self] in
			var there = user
			there.users = { [unowned self] in publisherUsers }
			return try? OwnedRuntimePublisherIdentity.acquire(role: .launcher, protected: false, in: there).get()
		}
		system.shape = { !$0.isEmpty }
		system.request.surroundings = here
		system.request.helper = { [helper] in .success(helper) }
		system.request.code = { [unowned self] _, part in part.map { slices[$0] == nil ? nil : parts[$0] } ?? helperFile }
		system.request.write = { [unowned self] in written.append(String(decoding: $0, as: UTF8.self)) }
		system.request.log = { [unowned self] in logged.append($0) }
		system.prompt = { [unowned self] script in
			scripts.append(script)
			route = Self.found(root.path + "/.ergopti-vhd-report-[0-9a-f]{32}/channel.sock", in: script)
			stage = URL(fileURLWithPath: Self.found("/Library/Application Support/[^/]*/.runtime-installer-[0-9A-F-]{36}/Helper.app", in: script))
			return { [unowned self] in
				place = stage
				do { return try prompted(self) } catch { XCTFail("\(error)"); return nil }
			}
		}
	}
	private static func found(_ pattern: String, in text: String) -> String {
		text.range(of: pattern, options: .regularExpression).map { String(text[$0]) } ?? ""
	}

	/// The staged helper hears its request, says this and ends with this status.
	func answer(_ bytes: [UInt8], _ status: Int32) throws {
		let end = try VHIDReportEnd.connect(route)
		let request = end.receive(64)
		XCTAssertEqual(request.count, 64)
		guard request.count == 64 else { return }
		XCTAssertEqual(request.prefix(32), Data("EGRVHR01".utf8) + Data([0, 1]) + Data(count: 22))
		end.send(Self.frame(bytes, to: request))
		child.end(status)
	}
	static func frame(_ bytes: [UInt8], to request: Data) -> Data { Data("EGRVHR01".utf8) + Data(bytes) + Data(count: 16) + request.suffix(32) }
}
#endif
