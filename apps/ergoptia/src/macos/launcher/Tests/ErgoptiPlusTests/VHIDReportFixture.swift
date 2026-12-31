// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportFixture.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Fixture
// DESCRIPTION:
// The administrator's helper on its stage, the place where the launcher waits for
// it and the vendor's daemon on its own socket. The files, the sockets and the
// processes are real; who signed them and who owns the computer are the fixture's
// word, and the tests break one of them at a time.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import CryptoKit
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

/// One end of a local connection, as the program on the other side holds it.
final class VHIDReportEnd {
	let descriptor: Int32
	private var closed = false
	init(_ descriptor: Int32) { self.descriptor = descriptor }
	deinit { close() }
	func close() { if !closed { closed = true; Darwin.close(descriptor) } }
	/// Says these bytes, unless the other side has left.
	func send(_ bytes: Data) {
		let count = bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, bytes.count) }, error = errno
		XCTAssertTrue(count == bytes.count || error == EPIPE || error == ECONNRESET, "\(count) \(error)")
	}
	/// What came in this time, up to this size; nothing more once the other side is closed.
	func receive(_ size: Int, within milliseconds: Int32 = 5000) -> Data {
		var received = Data()
		while received.count < size {
			var item = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0), bytes = [UInt8](repeating: 0, count: size - received.count)
			guard poll(&item, 1, milliseconds) > 0 else { return received }
			let count = Darwin.read(descriptor, &bytes, bytes.count)
			guard count > 0 else { return received }
			received.append(contentsOf: bytes.prefix(count))
		}
		return received
	}

	static func address(_ path: String) -> sockaddr_un {
		var address = sockaddr_un()
		address.sun_family = sa_family_t(AF_UNIX)
		XCTAssertLessThan(path.utf8.count, MemoryLayout.size(ofValue: address.sun_path))
		withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
		return address
	}
	private static func through(_ path: String, _ call: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32) throws -> VHIDReportEnd {
		let end = VHIDReportEnd(Darwin.socket(AF_UNIX, SOCK_STREAM, 0))
		var address = address(path)
		let status = withUnsafePointer(to: &address) {
			$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { call(end.descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
		}
		guard status == 0 else { throw POSIXError(.ECONNREFUSED) }
		return end
	}
	static func connect(_ path: String) throws -> VHIDReportEnd { try through(path, Darwin.connect) }
	/// A socket that waits at this path, for its user alone.
	static func listen(_ path: String) throws -> VHIDReportEnd {
		let end = try through(path, Darwin.bind)
		XCTAssertEqual(chmod(path, 0o600), 0)
		XCTAssertEqual(Darwin.listen(end.descriptor, 1), 0)
		return end
	}
	private let lock = NSLock()
	private var finished = false
	/// Nobody else is waited for.
	func finish() { lock.lock(); finished = true; lock.unlock() }
	/// Who connected, until the wait is over; a helper that was refused never comes.
	func accept() throws -> VHIDReportEnd {
		let deadline = ProcessInfo.processInfo.systemUptime + kLongestTestWait
		while true {
			lock.lock(); let over = finished || ProcessInfo.processInfo.systemUptime >= deadline; lock.unlock()
			var item = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
			if poll(&item, 1, over ? 0 : 2) > 0 { break }
			if over { throw POSIXError(.ETIMEDOUT) }
		}
		let accepted = Darwin.accept(descriptor, nil, nil)
		return VHIDReportEnd(try XCTUnwrap(accepted >= 0 ? accepted : nil))
	}
}

final class VHIDReportFixture {
	typealias Channel = OwnedVirtualHIDDaemonReportRequestChannel
	static let role = "--virtual-hid-daemon-report-worker"
	static let programName = "\(Identifiers.App.name)-Runtime-Installer"
	let root: URL, stage: URL, helper: URL, program: URL, vendor: URL, socketPath: String
	/// The helper's side of the report.
	var system = OwnedVHDReportSystem()
	/// Who runs the helper, who signed it and the launcher, and who the publisher's own check sees.
	var users: (uid_t, uid_t) = (0, 0), publisherUsers: (uid_t, uid_t) = (501, 501)
	var signer = Data("one signer".utf8), launcherSigner = Data("one signer".utf8)
	var fields: [String: Any], launcherFields: [String: Any], daemonFields: [String: Any]
	var fileStatus = errSecSuccess, daemonStatus = errSecSuccess
	/// The requirements the vendor's daemon was judged by.
	private(set) var requirements: [String] = []
	/// How much later than the computer's own clock it is, in nanoseconds.
	private let watch = NSLock()
	private var passed: UInt64 = 0
	func wait(seconds: UInt64) { watch.lock(); passed += seconds * 1_000_000_000; watch.unlock() }
	/// The other process, as the kernel names it.
	var peer: (ergopti_vhd_report_peer_identity) -> ergopti_vhd_report_peer_identity? = { $0 }
	private let launcherCode: SecCode, launcherFile: SecStaticCode, daemonCode: SecCode, daemonFile: SecStaticCode
	let nonce = Data(1...32)
	private(set) var meeting: VHIDReportEnd?, route = ""

	/// A path short enough for a socket, whose every folder is a real one and which Foundation leaves as it is:
	/// a Mac's /tmp is really /private/tmp, which `standardizedFileURL` spells /tmp again. The launcher then took
	/// its own helper for another program. The home folder, where the launcher's downloads are, has one name only.
	static func folder() throws -> URL {
		let home = FileManager.default.homeDirectoryForCurrentUser
		guard let base = OwnedRuntimeFixtureDirectory.physical(URL(fileURLWithPath: "/tmp")) ?? OwnedRuntimeFixtureDirectory.physical(home) else { throw POSIXError(.ENOENT) }
		var name = Array((base.path + "/rXXXXXX").utf8CString)
		guard mkdtemp(&name) != nil else { throw POSIXError(.ENOENT) }
		return URL(fileURLWithPath: String(cString: name), isDirectory: true)
	}

	init() throws {
		_ = Darwin.signal(SIGPIPE, SIG_IGN)
		root = try Self.folder()
		stage = root.appendingPathComponent("Support/.runtime-installer-" + UUID().uuidString)
		helper = stage.appendingPathComponent("Helper.app")
		program = helper.appendingPathComponent("Contents/MacOS/" + Self.programName)
		vendor = root.appendingPathComponent("V")
		socketPath = vendor.path + "/rootonly/d.sock"
		(launcherCode, launcherFile) = try OwnedRuntimeFixtureCode.launcher.objects()
		(daemonCode, daemonFile) = try OwnedRuntimeFixtureCode.daemon.objects()
		fields = OwnedRuntimePublisherFixture.fields(Identifiers.SigningIds.runtimeInstaller, program: program)
		launcherFields = OwnedRuntimePublisherFixture.fields(Identifiers.BundleIds.launcher, program: program)
		daemonFields = [kSecCodeInfoCMS as String: Data([1]), kSecCodeInfoUnique as String: Data(repeating: 0xab, count: 20),
						kSecCodeInfoMainExecutable as String: URL(fileURLWithPath: "/App/daemon")]
		try write("helper", to: program, mode: 0o755)
		try write("words", to: helper.appendingPathComponent("Contents/Info.plist"))
		try write("", to: helper.appendingPathComponent("Contents/Resources/empty"))
		try writeVendor()
		fields[kSecCodeInfoCdHashes as String] = [try Self.imageHash()]
		answerWell()
	}
	/// A refused helper keeps what it holds until it ends, and here it does not end.
	static func close(since before: Set<Int32>) { for left in openDescriptors().subtracting(before) { Darwin.close(left) } }
	func remove() throws { meeting = nil; try FileManager.default.removeItem(at: root) }
	func write(_ text: String, to file: URL, mode: mode_t = 0o644) throws {
		try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
		try Data(text.utf8).write(to: file)
		XCTAssertEqual(chmod(file.path, mode), 0)
	}
	/// How the kernel names the program this process runs.
	static func imageHash() throws -> Data {
		var image = ergopti_vhd_report_self_image()
		XCTAssertEqual(ergopti_vhd_report_self_image_capture(&image), 0)
		return withUnsafeBytes(of: &image.cdhash) { Data($0) }
	}

	// =============================
	// ===== The vendor's files =====
	// =============================

	private func writeVendor() throws {
		// Larger than one read.
		let files = ["App/daemon": String(repeating: "daemon ", count: 20_000), "App/Info.plist": "vendor"]
		for (name, text) in files {
			try write(text, to: vendor.appendingPathComponent(name))
		}
		system.vendor = .init(folder: vendor.path, endpoint: "/rootonly/d.sock", executable: "/App/daemon", information: "/App/Info.plist",
							  entries: files.mapValues { text in
								  (false, text.utf8.count, SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined())
							  })
		let folder = vendor.appendingPathComponent("rootonly")
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		XCTAssertEqual(chmod(folder.path, 0o700), 0)
	}
	/// The daemon waits on its socket.
	func startDaemon() throws -> VHIDReportEnd { try VHIDReportEnd.listen(socketPath) }
	/// What the daemon says of its driver, and what it is answered.
	static let identifier: [UInt8] = [9, 8, 7, 6, 5, 4, 3, 2]
	static func status(_ values: [UInt8]) -> Data { Data([0, 0, 0, 19, 4] + identifier + values.enumerated().flatMap { [UInt8($0.offset + 1), $0.element] }) }
	static let acknowledgment = Data([0, 0, 0, 9, 5] + identifier)
	static let heartbeat = Data([0, 0, 0, 1, 0])

	// ==========================
	// ===== The two sides =====
	// ==========================

	func answerWell() {
		var here = OwnedRuntimePublisherIdentity.Surroundings()
		here.users = { [unowned self] in users }
		here.bundle = { [helper] in helper }
		here.identifier = { Identifiers.SigningIds.runtimeInstaller }
		here.principal = { OwnedRuntimeFixtureCode.answer() }
		here.executable = { [program] in program }
		here.path = { [helper] _ in helper }
		here.system.file = { [unowned self] code, text in
			guard code === daemonFile else { return errSecSuccess }
			requirements.append(text); return daemonStatus
		}
		here.system.running = { [unowned self] code, text in
			guard code === daemonCode else { return errSecSuccess }
			requirements.append(text ?? ""); return daemonStatus
		}
		here.system.staticCode = { [unowned self] in
			if $0 === launcherCode { return (errSecSuccess, launcherFile) }
			if $0 === daemonCode { return (fileStatus, fileStatus == errSecSuccess ? daemonFile : nil) }
			return OwnedRuntimeFixtureCode.file(of: $0)
		}
		here.system.information = { [unowned self] in (errSecSuccess, $0 === launcherFile ? launcherFields : $0 === daemonFile ? daemonFields : fields) }
		here.system.certificate = { [unowned self] in
			$0[kSecCodeInfoIdentifier as String] as? String == Identifiers.BundleIds.launcher ? launcherSigner : signer
		}
		system.surroundings = here
		system.arguments = { ["helper", Self.role] }
		system.administrator = getuid()
		system.protected = false
		system.installer = { [unowned self] in
			var user = here
			user.users = { [unowned self] in publisherUsers }
			return try? OwnedRuntimePublisherIdentity.acquire(role: .installer, protected: false, in: user).get()
		}
		system.meetings = root.path
		system.route = { [unowned self] in route }
		// Every end is held by this process: the daemon's is told from the launcher's by its socket.
		let native = system.peer
		system.peer = { [unowned self] descriptor in
			guard var found = native(descriptor) else { return nil }
			if Self.name(descriptor) == socketPath { found.pid = getppid() }
			return peer(found)
		}
		system.clock = { [unowned self] in
			watch.lock(); defer { watch.unlock() }
			return OwnedVirtualHIDDaemonReportClock.now().map { $0 + passed }
		}
		system.guest = { [unowned self] in $0 == getpid() ? launcherCode : $0 == getppid() ? daemonCode : nil }
	}
	static func name(_ descriptor: Int32) -> String {
		var address = sockaddr_un(), size = socklen_t(MemoryLayout<sockaddr_un>.size)
		let status = withUnsafeMutablePointer(to: &address) {
			$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getpeername(descriptor, $0, &size) }
		}
		return status == 0 ? withUnsafeBytes(of: &address.sun_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } : ""
	}

	/// Everything the system may take back, one thing at a time, while the helper works.
	func losses() -> [(name: String, lose: () -> Void)] {
		[("the rights", { self.users = (501, 501) }), ("the effective rights", { self.users = (0, 501) }), ("the real rights", { self.users = (501, 0) }),
		 ("the signer", { self.signer = Data("another".utf8) }), ("the identity's user", { self.publisherUsers = (502, 502) }),
		 ("the time", { self.wait(seconds: 3) })]
	}

	/// The launcher's side: a private folder with a socket that waits for the helper.
	func openMeeting() throws {
		let folder = root.path + "/.ergopti-vhd-report-0123456789abcdef0123456789abcdef"
		XCTAssertEqual(mkdir(folder, 0o700), 0)
		route = folder + "/channel.sock"
		meeting = try VHIDReportEnd.listen(route)
	}
	func closeMeeting() throws {
		meeting = nil
		try FileManager.default.removeItem(atPath: URL(fileURLWithPath: route).deletingLastPathComponent().path)
	}
	/// The helper enters the meeting place and has heard its request.
	func meet() throws -> (root: Channel.Root, request: Channel.Root.Request, end: VHIDReportEnd) {
		try openMeeting()
		let root = try offMainThread { [system] in Channel.Root.acquire(in: system) }
		let end = try XCTUnwrap(meeting).accept()
		end.send(word(1))
		return (root, try XCTUnwrap(root.receiveRequest()), end)
	}
	func word(_ operation: UInt8) -> Data { frame([0, operation, 0, 0, 0, 0, 0, 0]) }
	/// One frame between the launcher and its helper, from its eight free bytes.
	func frame(_ bytes: [UInt8], nonce: Data? = nil) -> Data { Data("EGRVHR01".utf8) + Data(bytes) + Data(count: 16) + (nonce ?? self.nonce) }
}
#endif
