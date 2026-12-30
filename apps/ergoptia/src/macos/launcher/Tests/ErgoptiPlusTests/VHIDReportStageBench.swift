// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportStageBench.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Stage Bench
// DESCRIPTION:
// The helper's stage with a hand on every moment of its work: at each question it
// asks about who it runs as, a test may change a file, take a held file away or put
// it back. A step is found by what is held or already removed, never by its rank in
// the source.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportStageBench {
	typealias Stage = OwnedVirtualHIDDaemonReportStageOwner
	typealias Root = OwnedVirtualHIDDaemonReportRequestChannel.Root
	let fixture: VHIDReportFixture
	private let before: Set<Int32>
	/// How often the helper asked who it runs as.
	private(set) var asked = 0
	private var moment: (() -> Void)?
	/// What happens when the publisher's own check asks who runs it.
	var publisherMoment: (() -> Void)?
	/// What happens when the helper asks who signed its program.
	var certificateMoment: (() -> Void)?
	/// Whether the planned change took place.
	private(set) var done = true
	/// Why the last capture was refused, in the words of the install trail.
	private(set) var refusal = ""
	/// What the publisher opened for itself.
	private(set) var publisherFiles: Set<Int32> = []
	/// The program the publisher runs from.
	var executable: URL

	init() throws {
		before = openDescriptors()
		fixture = try VHIDReportFixture()
		executable = fixture.program
		let users = fixture.system.surroundings.users
		fixture.system.surroundings.users = { [unowned self] in asked += 1; moment?(); return users() }
		var own = fixture.system.surroundings
		let certificate = own.system.certificate
		fixture.system.surroundings.system.certificate = { [unowned self] in certificateMoment?(); return certificate($0) }
		own.users = { [unowned self] in publisherMoment?(); return fixture.publisherUsers }
		own.executable = { [unowned self] in executable }
		fixture.system.installer = { [unowned self] in
			let opened = openDescriptors()
			let found = try? OwnedRuntimePublisherIdentity.acquire(role: .installer, protected: false, in: own).get()
			publisherFiles = openDescriptors().subtracting(opened)
			return found
		}
	}
	func end() throws { moment = nil; publisherMoment = nil; try fixture.remove(); VHIDReportFixture.close(since: before) }
	/// One bench for one case.
	static func with<T>(_ body: (VHIDReportStageBench) throws -> T) throws -> T {
		let bench = try VHIDReportStageBench()
		do { let result = try body(bench); try bench.end(); return result } catch { try? bench.end(); throw error }
	}

	// ==================
	// ===== Places =====
	// ==================

	var stage: String { fixture.stage.path }
	var support: String { fixture.stage.deletingLastPathComponent().path }
	var app: String { fixture.helper.path }
	var contents: String { file("") }
	func file(_ name: String) -> String { fixture.helper.path + "/Contents" + (name.isEmpty ? "" : "/" + name) }
	func exists(_ path: String) -> Bool { var value = stat(); return lstat(path, &value) == 0 }
	/// Every name left below the stage, with the stage itself.
	func left() -> [String] { exists(stage) ? [""] + ((try? FileManager.default.subpathsOfDirectory(atPath: stage).sorted()) ?? []) : [] }
	static func state(_ path: String) -> stat { var value = stat(); XCTAssertEqual(lstat(path, &value), 0, path); return value }

	// ===================
	// ===== Moments =====
	// ===================

	/// Does these steps at the successive questions, from the first one at which this holds.
	/// The change is made by the last one, unless its rank is given: what puts it back may come too late.
	func when(_ condition: @escaping () -> Bool, change: Int? = nil, _ steps: [() -> Void]) {
		var next = 0
		done = false
		moment = { [unowned self] in
			guard next > 0 || condition() else { return }
			let step = steps[next]
			next += 1
			if next > change ?? steps.count - 1 { done = true }
			if next == steps.count { moment = nil }
			step()
		}
	}
	/// Does this at every question.
	func always(_ step: @escaping () -> Void) { moment = step }
	func never() { moment = nil }

	/// The numbers this process holds this file by.
	func holders(_ path: String) -> [Int32] {
		let wanted = Self.state(path)
		return openDescriptors().subtracting(before).filter {
			var value = stat(); return fstat($0, &value) == 0 && value.st_ino == wanted.st_ino && value.st_dev == wanted.st_dev
		}.sorted()
	}
	/// True once the helper holds this file for itself, beside the first look at the whole stage.
	func isHeld(_ path: String) -> Bool { exists(path) && holders(path).filter { !publisherFiles.contains($0) }.count >= 2 }
	/// Puts another file under every number that names this one, until the returned step gives them back.
	func swap(_ path: String, for other: String, flags: Int32 = O_RDONLY) -> () -> Void {
		let numbers = holders(path), kept = numbers.map { dup($0) }, opened = Darwin.open(other, flags | O_CLOEXEC)
		XCTAssertFalse(numbers.isEmpty, path)
		XCTAssertGreaterThanOrEqual(opened, 0, other)
		for number in numbers { XCTAssertEqual(dup2(opened, number), number) }
		Darwin.close(opened)
		return { for (number, copy) in zip(numbers, kept) { XCTAssertEqual(dup2(copy, number), number); Darwin.close(copy) } }
	}
	/// Closes this number behind its owner's back, until the returned step gives it back.
	static func lose(_ number: Int32) -> () -> Void {
		let kept = dup(number)
		XCTAssertEqual(Darwin.close(number), 0)
		return { XCTAssertEqual(dup2(kept, number), number); Darwin.close(kept) }
	}
	/// Puts something else in the place of this name, and gives what brings the first one back.
	func replace(_ path: String, folder: Bool) -> () -> Void {
		let aside = fixture.root.path + "/aside"
		XCTAssertEqual(Darwin.rename(path, aside), 0)
		if folder { XCTAssertEqual(mkdir(path, 0o755), 0) } else { XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data("words".utf8))) }
		return { [self] in XCTAssertEqual(folder ? Darwin.rmdir(path) : Darwin.unlink(path), 0); XCTAssertEqual(Darwin.rename(aside, path), 0) }
	}
	/// Gives this file another text, in its own place.
	func rewrite(_ path: String, _ text: String) {
		do { try Data(text.utf8).write(to: URL(fileURLWithPath: path)) } catch { XCTFail("\(path): \(error)") }
	}
	/// Takes the rights of the others from the folder above the stage, and gives what brings them back.
	func narrow() -> () -> Void {
		let folder = support, mode = Self.state(folder).st_mode & 0o7777
		XCTAssertEqual(chmod(folder, 0o700), 0)
		return { XCTAssertEqual(chmod(folder, mode), 0) }
	}

	// ====================
	// ===== The work =====
	// ====================

	func capture(_ request: Root.Request) throws -> Stage {
		let (stage, words) = try offMainThread { [system = fixture.system] in
			OwnedRuntimeInstallTrail.clearLastRefusal()
			let stage = Stage.capture(from: request, in: system)
			return (stage, OwnedRuntimeInstallTrail.lastRefusal(or: OwnedRuntimeInstallFailure.cleanupPending))
		}
		refusal = words
		return stage
	}
	/// A capture under these moments, then whether its stage is held once they are over.
	func captures(_ prepare: () throws -> Void) throws -> Bool {
		let (root, request, _) = try fixture.meet()
		try prepare()
		let stage = try capture(request)
		never()
		(fixture.users, fixture.publisherUsers, fixture.launcherSigner) = ((0, 0), (501, 501), fixture.signer)
		let held = stage.captured()
		if !held { XCTAssertFalse(stage.retire(after: try XCTUnwrap(root.retire())), "what is not held is not removed") }
		return held
	}
	func held() throws -> (Stage, Root.Retirement) {
		let (root, request, _) = try fixture.meet()
		let stage = try capture(request)
		XCTAssertTrue(stage.captured(), refusal)
		return (stage, try XCTUnwrap(root.retire()))
	}
}
#endif
