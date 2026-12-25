// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeHelperFixture.swift

// ==============================================================================
// MODULE: Owned Runtime Helper Fixture
// DESCRIPTION:
// The administrator's staged helper with the runtime it carries, the folders it
// installs into and a launchd that starts real processes. The files, the locks
// and the processes are real; who signed them, who runs them and what launchd
// answers are the fixture's word.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeHelperFixture {
	typealias Answer = OwnedRuntimeCoreLaunchctl.Observation
	static let coreName = "\(Identifiers.App.name)-Remap-Core"
	static let coreTarget = "system/\(Identifiers.ServiceLabels.macosCore)"
	static let daemonTarget = "system/\(Identifiers.ServiceLabels.macosVirtualHid)"
	static let corePlist = Identifiers.ServiceLabels.macosCore + ".plist"
	static let daemonPlist = Identifiers.ServiceLabels.macosVirtualHid + ".plist"
	/// Where the installed Core is on a real Mac: launchd and Security name this place.
	static let coreProgram = "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)/Runtime/\(coreName).app/Contents/MacOS/\(coreName)"

	let root: URL, support: URL, services: URL, stage: URL, helper: URL, program: URL
	var site = OwnedRuntimeCoreSite()
	/// Who runs the helper, under which name, and who signed it; `publisherUsers` is what its identity sees.
	var users: (uid_t, uid_t) = (0, 0), publisherUsers: (uid_t, uid_t) = (501, 501)
	var identifier: String? = Identifiers.SigningIds.runtimeInstaller, leaf = Data("one signer".utf8)
	/// Security's word on the running helper and on the running Core.
	var helperStatus = errSecSuccess, coreStatus = errSecSuccess, principalStatus = errSecSuccess, fileStatus = errSecSuccess
	/// The signing information of the helper and of the running Core, their places and the Core's signer.
	var helperFields: [String: Any], coreFields: [String: Any], corePlace: URL?, coreLeaf: Data?, helperPlace: URL?
	/// What launchd was asked, the jobs it knows, and an answer that replaces its own.
	private(set) var asked: [String] = []
	var loaded: Set<String> = [], core: pid_t?
	var instead: ([String]) throws -> Answer? = { _ in nil }
	private let coreCode: SecCode, coreFile: SecStaticCode

	init() throws {
		root = try OwnedRuntimeFixtureDirectory.create()
		support = root.appendingPathComponent("Support", isDirectory: true)
		services = root.appendingPathComponent("Services", isDirectory: true)
		stage = support.appendingPathComponent(".runtime-installer-" + UUID().uuidString)
		helper = stage.appendingPathComponent("Helper.app")
		program = helper.appendingPathComponent("Contents/MacOS/program")
		var code: SecCode?, file: SecStaticCode?
		let attributes = [kSecGuestAttributePid as String: NSNumber(value: getpid())] as CFDictionary
		XCTAssertEqual(SecCodeCopyGuestWithAttributes(nil, attributes, [], &code), errSecSuccess)
		coreCode = try XCTUnwrap(code)
		XCTAssertEqual(SecCodeCopyStaticCode(coreCode, [], &file), errSecSuccess)
		coreFile = try XCTUnwrap(file)
		helperFields = OwnedRuntimePublisherFixture.fields(Identifiers.SigningIds.runtimeInstaller, program: program)
		coreFields = OwnedRuntimePublisherFixture.fields(Identifiers.SigningIds.remapCore, program: URL(fileURLWithPath: Self.coreProgram))
		corePlace = URL(fileURLWithPath: Self.coreProgram); coreLeaf = leaf; helperPlace = helper
		try FileManager.default.createDirectory(at: services, withIntermediateDirectories: true)
		try Self.write("helper", to: program, mode: 0o755)
		try writeProducts(in: payload)
		answerWell()
	}
	/// Everything the system may take back, one thing at a time, while the helper works.
	func losses() -> [(name: String, lose: () throws -> Void)] {
		let core = runtime.appendingPathComponent(Self.coreName + ".app/Contents/MacOS/" + Self.coreName)
		return [
			("the rights", { self.users = (501, 501) }), ("the effective rights", { self.users = (0, 501) }), ("the real rights", { self.users = (501, 0) }),
			("the signer", { self.leaf = Data("another".utf8) }), ("the signature", { self.helperStatus = errSecCSReqFailed }),
			("the identity's user", { self.publisherUsers = (502, 502) }),
			("a file of the helper", { XCTAssertEqual(chmod(self.program.path, 0o700), 0) }),
			("a file it carries", { XCTAssertEqual(chmod(self.payload.appendingPathComponent("licence").path, 0o600), 0) }),
			("a file of the runtime", { XCTAssertEqual(chmod(core.path, 0o700), 0) }),
			("the lock", { XCTAssertEqual(unlink(self.support.path + "/.runtime-service-lifecycle-lock"), 0) }),
		]
	}
	/// Ends the Core it started and removes everything.
	func remove() throws { endCore(); try FileManager.default.removeItem(at: root) }

	var payload: URL { helper.appendingPathComponent("Contents/Resources/OwnedRuntime") }
	var runtime: URL { support.appendingPathComponent("Runtime") }
	static func write(_ text: String, to file: URL, mode: mode_t = 0o644) throws {
		try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
		try Data(text.utf8).write(to: file)
		XCTAssertEqual(chmod(file.path, mode), 0)
	}
	func writeProducts(in folder: URL, revision: String = "1") throws {
		let contents = folder.appendingPathComponent(Self.coreName + ".app/Contents")
		try Self.write("core", to: contents.appendingPathComponent("MacOS/" + Self.coreName), mode: 0o755)
		let fields = ["ErgoptiOwnedCoreIdleAdmissionRevision": revision]
		try PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
		try Self.write("licence", to: folder.appendingPathComponent("licence"))
	}
	/// A runtime published by an earlier install, with its service file.
	func writeInstalled() throws {
		try writeProducts(in: runtime)
		try OwnedRuntimeCoreProvisionOwner.fixturePlist().write(to: services.appendingPathComponent(Self.corePlist))
		XCTAssertEqual(chmod(services.appendingPathComponent(Self.corePlist).path, 0o644), 0)
	}
	func contents(_ folder: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

	// ==============================
	// ===== 1.1) The system =====
	// ==============================

	func answerWell() {
		var here = OwnedRuntimePublisherIdentity.Surroundings()
		let own = here.system
		here.users = { [unowned self] in users }
		here.bundle = { [helper] in helper }
		here.identifier = { [unowned self] in identifier }
		here.executable = { [program] in program }
		here.path = { [unowned self] in $0 === coreFile ? corePlace : helperPlace }
		here.system.file = { _, _ in errSecSuccess }
		let principal = here.principal
		here.principal = { [unowned self] in principalStatus == errSecSuccess ? principal() : (principalStatus, nil) }
		here.system.running = { [unowned self] code, _ in code === coreCode ? coreStatus : helperStatus }
		here.system.staticCode = { [unowned self] in
			$0 === coreCode ? (fileStatus, fileStatus == errSecSuccess ? coreFile : nil) : own.staticCode($0)
		}
		here.system.information = { [unowned self] in (errSecSuccess, $0 === coreFile ? coreFields : helperFields) }
		here.system.certificate = { [unowned self] fields in
			fields[kSecCodeInfoIdentifier as String] as? String == Identifiers.SigningIds.remapCore ? coreLeaf : leaf
		}
		site = OwnedRuntimeCoreSite()
		site.helper.surroundings = here
		site.helper.publisher = { [unowned self] in
			var user = here
			user.users = { [unowned self] in publisherUsers }
			return try? OwnedRuntimePublisherIdentity.acquire(role: .installer, protected: false, in: user).get()
		}
		site.helper.resources = { [helper] in helper.appendingPathComponent("Contents/Resources") }
		site.helper.support = support
		site.helper.services = services
		site.helper.protected = false
		site.helper.validateInstalled = { _, _ in }
		site.helper.validateSigned = { _, _ in }
		site.run = { [unowned self] in try launchd($0) }
		site.guest = { [unowned self] in $0 == core ? coreCode : nil }
		site.daemonInstalled = { true }
	}
	/// Where the fixture's own files are published; the end of a real journal asks for the real folders.
	func place() -> OwnedRuntimeFirstPublication.Place {
		let helper = site.helper
		return .init(parent: support, daemons: services, protected: false, createJournal: { OwnedRuntimeInstallJournal.create(helper) },
					 finishJournal: { try $0.fixtureFinishPublished() })
	}

	private func launchd(_ arguments: [String]) throws -> Answer {
		asked.append(arguments.joined(separator: " "))
		if let answer = try instead(arguments) { return answer }
		let target = arguments[0] == "bootstrap" ? "system/" + URL(fileURLWithPath: arguments[2]).deletingPathExtension().lastPathComponent : arguments[1]
		switch arguments[0] {
		case "print":
			guard loaded.contains(target) else { return Answer(status: 113, bytes: Data()) }
			return Answer(status: 0, bytes: Data(target == Self.coreTarget ? Self.description(of: core).utf8 : "".utf8))
		case "bootstrap": loaded.insert(target)
		case "kickstart": try startCore()
		case "bootout": loaded.remove(target); stopCore()
		default: XCTFail("launchd was asked \(arguments)")
		}
		return Answer(status: 0, bytes: Data())
	}
	func forgetAsked() { asked = [] }
	func startCore() throws { loaded.insert(Self.coreTarget); core = try OwnedRuntimeInstalledPeerFixture.child() }
	func endCore() { if let core { OwnedRuntimeInstalledPeerFixture.end(core) }; core = nil }
	/// Ends the Core as launchd does: it is gone, and its parent has not taken its last word yet.
	func stopCore() {
		guard let core else { return }
		kill(core, SIGKILL)
		var information = siginfo_t()
		while waitid(P_PID, id_t(core), &information, WEXITED | WNOWAIT) < 0 && errno == EINTR {}
	}
	/// What launchctl prints for the Core's job.
	static func description(of process: pid_t?) -> String {
		let state = process.map { ["\tstate = running", "\tpid = \($0)"] } ?? ["\tstate = waiting"]
		return ([coreTarget + " = {", "\tpath = /Library/LaunchDaemons/\(corePlist)", "\tprogram = \(coreProgram)",
				 "\targuments = {", "\t\t\(coreProgram)", "\t}"] + state + ["}", ""]).joined(separator: "\n")
	}
}

/// Runs the body away from the main thread: the helper's owners refuse to block it.
func offMainThread<T>(_ body: @escaping () throws -> T) throws -> T {
	let done = DispatchSemaphore(value: 0)
	var result: Result<T, Error>?, work: (() throws -> T)? = body
	// The body goes before the wait ends: what it holds must not outlive this call.
	Thread.detachNewThread { result = work.map { body in Result { try body() } }; work = nil; done.signal() }
	done.wait()
	defer { result = nil }
	return try XCTUnwrap(result).get()
}
/// The files open once the process that just started has closed its own passing ones.
func steadyOpenFileCount() -> Int {
	(0..<5).map { _ in usleep(LauncherTimings.testFastPoll.microseconds); return openFileCount() }.min() ?? 0
}
/// Fails unless the files open now come back to this count: a queue lets go of its last block just after its answer.
func assertOpenFiles(comeBackTo count: Int, _ message: String, line: UInt = #line, file: StaticString = #filePath) {
	let deadline = ProcessInfo.processInfo.systemUptime + 5
	while openFileCount() != count && ProcessInfo.processInfo.systemUptime < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
	XCTAssertEqual(openFileCount(), count, message, file: file, line: line)
}
#endif
