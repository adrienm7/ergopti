// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeProvisionScene.swift

// ==============================================================================
// MODULE: Owned Runtime Provision Scene
// DESCRIPTION:
// An administrator's helper that provisions the services, with a moment to act at
// each question it asks about its own rights: what is on the disk then, and what
// can be taken away before its next step.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeProvisionScene {
	typealias Fixture = OwnedRuntimeHelperFixture
	typealias Custody = OwnedRuntimeCorePlistCustody
	let fixture: Fixture, job: Custody.Job
	/// The ledgers lie apart from the helper's lock here, so each folder can change alone.
	let ledgers: URL
	private(set) var questions = 0
	/// What happens when the rights are asked for the n-th time since the last `watch`.
	private var answer: (Int) throws -> Void = { _ in }
	private(set) var owner: OwnedRuntimeCoreProvisionOwner?

	init(_ job: Custody.Job = .core, protected: Bool = false) throws {
		self.job = job
		fixture = try Fixture()
		ledgers = fixture.root.appendingPathComponent("Ledgers", isDirectory: true)
		try FileManager.default.createDirectory(at: ledgers, withIntermediateDirectories: false)
		try fixture.writeProducts(in: fixture.runtime)
		fixture.site.helper.protected = protected
		fixture.site.helper.surroundings.users = { [unowned self] in
			questions += 1
			act()
			return fixture.users
		}
		let site = fixture.site
		owner = try offMainThread { OwnedRuntimeCoreProvisionOwner.acquire(site) }
		XCTAssertNotNil(owner)
	}
	private func act() { do { try answer(questions) } catch { XCTFail("question \(questions): \(error)") } }
	func remove() throws {
		answer = { _ in }; owner = nil
		for folder in [ledgers, fixture.services] { XCTAssertEqual(chmod(folder.path, 0o755), 0) }
		try fixture.remove()
	}
	func releaseOwner() { owner = nil }

	var plist: URL { fixture.services.appendingPathComponent(job.name) }
	var ledger: URL { ledgers.appendingPathComponent(job.ledgerName) }
	var bytes: Data {
		get throws { try job.name == Custody.Job.core.name ? OwnedRuntimeCoreProvisionOwner.fixturePlist() : OwnedRuntimeVirtualHIDProvisionOwner.jobBytes() }
	}
	var place: OwnedRuntimeHelperSite {
		var place = fixture.site.helper
		place.support = ledgers
		return place
	}
	func open(adopt: Bool? = nil) throws -> Custody {
		let owner = try XCTUnwrap(owner)
		if job.name == Custody.Job.core.name {
			guard let adopt else { return try Custody.createProduction(owner: owner, at: place) }
			return try Custody.createProduction(owner: owner, at: place, adoptExisting: adopt)
		}
		guard let adopt else { return try Custody.createProductionVirtualHID(owner: owner, at: place, bytes: bytes) }
		return try Custody.createProductionVirtualHID(owner: owner, at: place, bytes: bytes, adoptExisting: adopt)
	}
	func writePlist(_ data: Data? = nil, mode: mode_t = 0o644) throws {
		try (data ?? bytes).write(to: plist)
		XCTAssertEqual(chmod(plist.path, mode), 0)
	}

	/// Counts the questions from here on, and acts at each of them.
	func watch(_ answer: @escaping (Int) throws -> Void = { _ in }) { questions = 0; self.answer = answer }
	/// The state of the disk at each question asked by the body.
	func seen(during body: () throws -> Void) rethrows -> [String] {
		var states: [String] = []
		watch { _ in states.append(self.disk()) }
		defer { watch() }
		try body()
		return states
	}
	/// What the ledger says, then what the service file holds and its mode.
	func disk() -> String {
		var state = "none"
		if let text = try? String(contentsOf: ledger, encoding: .utf8) {
			let known = ["": "empty", job.tag + "|1|pending\n": "pending"]
			state = known[text] ?? ["owned", "adopted"].first { text.hasPrefix(job.tag + "|1|" + $0 + "|") } ?? "other"
		}
		var value = stat()
		guard lstat(plist.path, &value) == 0 else { return state + ", none" }
		let data = try? Data(contentsOf: plist)
		let held = data == Data() ? "empty" : data == (try? bytes) ? "whole" : "other"
		return state + ", " + held + " " + String(value.st_mode & 0o7777, radix: 8)
	}
}

/// Every identity a helper takes, in their order: each can lose its user alone, as they share nothing on a Mac.
final class OwnedRuntimeTakenIdentities {
	private(set) var taken = 0
	var lost: Set<Int> = []
	/// What happens when an identity asks for its user.
	var asked: (Int) -> Void = { _ in }

	init(_ fixture: OwnedRuntimeHelperFixture) {
		let surroundings = fixture.site.helper.surroundings
		fixture.site.helper.publisher = {
			let number = self.taken
			self.taken += 1
			var here = surroundings
			here.users = { self.asked(number); return self.lost.contains(number) ? (502, 502) : (501, 501) }
			return try? OwnedRuntimePublisherIdentity.acquire(role: .installer, protected: false, in: here).get()
		}
	}
}

/// A number an owner keeps for itself: only a test takes a descriptor away behind its back.
func heldDescriptor(_ name: String, of owner: Any) throws -> Int32 {
	try XCTUnwrap(Mirror(reflecting: owner).children.first { $0.label == name }?.value as? Int32, name)
}
/// Every number this process holds on that folder or file, in order.
func descriptorNumbers(of place: URL) -> [Int32] {
	var wanted = stat()
	guard stat(place.path, &wanted) == 0 else { return [] }
	return (0..<min(getdtablesize(), 4096)).filter {
		var value = stat()
		return fstat($0, &value) == 0 && value.st_dev == wanted.st_dev && value.st_ino == wanted.st_ino
	}
}
/// Puts a pipe under this number, as if the folder were gone from it.
func replaceByPipe(_ descriptor: Int32) {
	var ends: [Int32] = [-1, -1]
	XCTAssertEqual(Darwin.pipe(&ends), 0)
	XCTAssertEqual(Darwin.dup2(ends[0], descriptor), descriptor)
	ends.forEach { _ = Darwin.close($0) }
}
/// Runs the body, which may free number 0, and answers whether it left that number free.
func withStandardInputToTake(_ body: () throws -> Void) rethrows -> Bool {
	let saved = Darwin.dup(STDIN_FILENO)
	XCTAssertGreaterThan(saved, STDERR_FILENO)
	defer { Darwin.dup2(saved, STDIN_FILENO); Darwin.close(saved) }
	try body()
	return fcntl(STDIN_FILENO, F_GETFD) == -1
}
/// Runs the body with only so many more files to open.
func withFilesLeft<T>(_ count: Int, _ body: () throws -> T) throws -> T {
	var former = rlimit(), fillers: [Int32] = []
	XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
	let highest = (0..<min(getdtablesize(), 4096)).last { fcntl($0, F_GETFD) != -1 } ?? STDERR_FILENO
	var limit = former
	limit.rlim_cur = rlim_t(highest + 1)
	defer { XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0); fillers.forEach { _ = Darwin.close($0) } }
	XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &limit), 0)
	while true {
		let next = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)
		guard next >= 0 else { break }
		fillers.append(next)
	}
	limit.rlim_cur += rlim_t(count)
	XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &limit), 0)
	return try body()
}
/// Lets the system refuse every byte written to a file until the answer is called, which puts all back as it was.
func refuseWrites() -> () -> Void {
	var former = rlimit()
	XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &former), 0)
	let handler = signal(SIGXFSZ, SIG_IGN)
	var limit = former
	limit.rlim_cur = 0
	XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &limit), 0)
	return {
		XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &former), 0)
		signal(SIGXFSZ, handler)
	}
}
/// The refusals the helper names on its trail, with the check each comes from.
func refusals(of body: () throws -> Void) throws -> [String] {
	let former = OwnedRuntimeInstallTrail.recordsRefusalsForTests
	OwnedRuntimeInstallTrail.recordsRefusalsForTests = true
	defer { OwnedRuntimeInstallTrail.recordsRefusalsForTests = former }
	return try capturingInstallTrail { do { try body() } catch {} }.trail.filter { $0.hasPrefix("refused-") }
}
#endif
