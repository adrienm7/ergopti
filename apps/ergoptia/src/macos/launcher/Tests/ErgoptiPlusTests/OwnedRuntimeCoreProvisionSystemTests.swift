// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreProvisionSystemTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Provision System Tests
// DESCRIPTION:
// The Core's data folders and the end of a provision when the system answers
// otherwise: a disk that keeps nothing, a number that will not close, and another
// program that acts just between two looks of the helper.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreProvisionSystemTests: XCTestCase {
	private typealias Provision = OwnedRuntimeCoreProvisionOwner
	private typealias Rules = OwnedRuntimeSystemRules
	private var root: URL!

	override func setUpWithError() throws { root = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { if let root { try FileManager.default.removeItem(at: root) }; root = nil }

	private func folder(_ mode: mode_t = 0o755) throws -> URL {
		let folder = root.appendingPathComponent(UUID().uuidString)
		guard Darwin.mkdir(folder.path, mode) == 0 else { throw POSIXError(.EPERM) }
		return folder
	}
	private func prepares(_ parent: URL) -> Bool { do { try Provision.fixturePrepareDirectories(parent: parent); return true } catch { return false } }
	private func names(_ folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

	// =================================
	// ===== 1.1) The data folders =====
	// =================================

	func testNoDataFolderIsReadyWhenTheDiskOrANumberFailed() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.fsync, .close])
			// Each of the four folders is kept by the disk, and so is the list it was added to.
			for (call, calls) in [(SystemCall.fsync, 8), (.close, nil)] as [(SystemCall, Int?)] {
				try rules.everyFailure(of: call, "the data folders, \(call)", calls: calls) {
					let parent = try folder()
					return { self.prepares(parent) }
				}
			}
		}
	}

	/// A number closed twice would close a file of another thread.
	func testEachNumberIsClosedOnce() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.close]), parent = try folder()
			var twice = 0
			rules.rule = { _, arguments in if !Rules.isOpen(arguments[0]) { twice += 1 }; return .usual }
			room.check(prepares(parent), "the folders are made")
			room.check(prepares(parent), "and found again")
			room.equal(twice, 0, "closed twice")
		}
	}

	/// Others may write in a folder from one moment on: nothing more is made in it.
	func testNothingIsMadeOnceOthersMayWrite() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.fcntl, .close])
			/// Prepares the folders while something happens before the n-th call of a kind.
			func prepare(_ call: SystemCall, _ turn: Int, opening name: String) throws -> [String]? {
				let parent = try folder()
				var made = 0
				rules.rule = { asked, arguments in
					guard asked == call, call != .fcntl || Int32(arguments[1]) == F_DUPFD_CLOEXEC else { return .usual }
					made += 1
					if made == turn { room.equal(chmod(parent.appendingPathComponent(name).path, 0o775), 0, "chmod") }
					return .usual
				}
				room.check(!prepares(parent), "\(call) \(turn), \(name)")
				rules.rule = { _, _ in .usual }
				room.check(made >= turn, "\(made) calls")
				return name.isEmpty && !names(parent).contains("RemapRuntime") ? nil : names(parent.appendingPathComponent("RemapRuntime"))
			}
			// The support folder is opened twice in a row: as itself, then once more to work in.
			room.equal(try prepare(.fcntl, 2, opening: ""), nil, "nothing at all")
			// Each data folder is closed before the next one is made.
			for name in ["", "RemapRuntime"] {
				room.equal(try prepare(.close, 1, opening: name), ["config"], "after the first, \(name)")
				room.equal(try prepare(.close, 3, opening: name), ["config", "log", "tmp"], "after the last, \(name)")
			}
		}
	}

	/// Others may write in the support folder for one moment only, when it is looked at for the last time.
	func testAMomentOpenToOthersIsEnoughToRefuse() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.close, .fstat]), parent = try folder(), data = parent.appendingPathComponent("RemapRuntime")
			var closed = 0, open = false
			rules.rule = { call, arguments in
				if call == .close {
					closed += 1
					if closed == 3 { open = chmod(parent.path, 0o775) == 0 }
				} else if open {
					var wanted = stat(), held = stat()
					// The next folder is looked at: the first one is as it was again.
					if stat(data.path, &wanted) == 0, fstat(Int32(arguments[0]), &held) == 0, wanted.st_ino == held.st_ino { open = chmod(parent.path, 0o755) != 0 }
				}
				return .usual
			}
			let ready = prepares(parent)
			rules.rule = { _, _ in .usual }
			room.check(closed >= 3, "\(closed) closed")
			room.check(!ready, "not ready")
		}
	}

	func testADataFolderExchangedAsItIsOpenedIsRefused() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.openat, .stat, .fstat])
			for volume in [false, true] {
				let parent = try folder(), other = parent.appendingPathComponent("RemapRuntime/config")
				var opened = false, changed = false
				rules.rule = { call, arguments in
					if call == .openat { opened = Rules.name(arguments) == "config" }
					if call == .fstat && opened && volume { changed = true; opened = false; return Rules.onAnotherVolume(arguments) }
					if call == .stat && opened && !volume && !changed && Rules.name(arguments) == "config" {
						changed = Darwin.rename(other.path, other.path + "-former") == 0 && Darwin.mkdir(other.path, 0o755) == 0
					}
					return .usual
				}
				let refusal = room.refusal { try Provision.fixturePrepareDirectories(parent: parent) } as? OwnedRuntimeInstallFailure
				rules.rule = { _, _ in .usual }
				room.check(changed, "exchanged")
				room.equal(refusal, .protection, volume ? "of another volume" : "of another number")
				room.check(!names(parent.appendingPathComponent("RemapRuntime")).contains("tmp"), "nothing after it")
			}
		}
	}

	/// The folder that was opened gives way to a plain file, under its name and under its number alike.
	func testAPlainFileInPlaceOfADataFolderIsRefused() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.openat, .fstat]), parent = try folder(), log = parent.appendingPathComponent("RemapRuntime/log")
			var opened = false, exchanged = false
			rules.rule = { call, arguments in
				if call == .openat { opened = Rules.name(arguments) == "log"; return .usual }
				guard opened, !exchanged else { return .usual }
				let moved = Darwin.rename(log.path, log.path + "-former") == 0
				let file = Darwin.open(log.path, O_RDONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
				exchanged = moved && file >= 0 && fchmod(file, 0o644) == 0 && Darwin.dup2(file, Int32(arguments[0])) == Int32(arguments[0])
				if file >= 0 { Darwin.close(file) }
				return .usual
			}
			let refusal = room.refusal { try Provision.fixturePrepareDirectories(parent: parent) } as? OwnedRuntimeInstallFailure
			rules.rule = { _, _ in .usual }
			room.check(exchanged, "exchanged")
			room.equal(refusal, .protection, "a file is not a folder")
		}
	}

	/// An access list that cannot be read is not the absence of one.
	func testADataFolderWhoseAccessListCannotBeReadIsRefused() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.fcntl]), parent = try folder(), config = parent.appendingPathComponent("RemapRuntime/config")
			var asked = false
			rules.rule = { _, arguments in
				var wanted = stat(), held = stat()
				guard Int32(arguments[1]) == F_GETFD, stat(config.path, &wanted) == 0, fstat(Int32(arguments[0]), &held) == 0,
					wanted.st_ino == held.st_ino else { return .usual }
				asked = true
				return .fails(EIO)
			}
			let refusal = room.refusal { try Provision.fixturePrepareDirectories(parent: parent) } as? OwnedRuntimeInstallFailure
			rules.rule = { _, _ in .usual }
			room.check(asked, "its list was asked for")
			room.equal(refusal, .protection, "refused")
			room.check(prepares(parent), "and taken once it has none")
		}
	}

	// ==================================
	// ===== 1.2) The configuration =====
	// ==================================

	func testTheConfigurationIsAbsentOnlyFromAFolderThatStayedTheSame() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.fcntl, .stat, .close])
			func absent(_ folder: URL) -> Bool? { try? Provision.fixtureConfigurationAbsent(parent: folder) }
			// The last number closed is the one it looked through, once the answer is known.
			try rules.everyFailure(of: .close, "the configuration's folder", last: 1) {
				let place = try folder()
				return { absent(place) == true }
			}
			for before in [false, true] {
				let place = try folder()
				var looks = 0, numbers = 0
				rules.rule = { call, arguments in
					if call == .fcntl && Int32(arguments[1]) == F_DUPFD_CLOEXEC {
						numbers += 1
						if before && numbers == 2 { room.equal(chmod(place.path, 0o775), 0, "chmod") }
					}
					if call == .stat && Rules.name(arguments) == "core.json" {
						looks += 1
						room.equal(chmod(place.path, before ? 0o755 : 0o775), 0, "chmod")
					}
					return .usual
				}
				let answer = absent(place)
				rules.rule = { _, _ in .usual }
				room.equal(answer, nil, "open to others \(before ? "before" : "after") the look")
				room.equal(looks, before ? 0 : 1, "looks")
			}
		}
	}

	// ========================
	// ===== 1.3) The end =====
	// ========================

	/// The first number of each part it holds is not closed: the provision says so, and its numbers are gone.
	func testAProvisionSaysWhichEndFailed() throws {
		let fixtures = try (0..<4).map { _ in try OwnedRuntimeHelperFixture() }
		defer { for fixture in fixtures { XCTAssertNoThrow(try fixture.remove()) } }
		try fixtures.forEach { try $0.writeInstalled() }
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.close])
			for (fixture, part) in zip(fixtures, ["helper", "runtime", "payload", "publisher"]) {
				let site = fixture.site
				guard let owner = try offMainThread({ Provision.acquire(site) }) else { return room.check(false, "acquired") }
				func child(_ name: String, of object: Any) -> Any? { Mirror(reflecting: object).children.first { $0.label == name }?.value }
				let held = child(part, of: owner)
				let number = part == "publisher" ? held.flatMap { child("descriptor", of: $0) } as? Int32
					: (held.flatMap { child("ancestors", of: $0) } as? [Int32])?.first
				guard let number else { return room.check(false, "\(part) holds a number") }
				var refused = 0
				rules.rule = { _, arguments in
					guard arguments[0] == Int(number) else { return .usual }
					refused += 1
					Darwin.close(number)
					return .fails(EIO)
				}
				room.check(!owner.retireUntouchedObservations(), "\(part) was not closed")
				room.equal(refused, 1, "\(part) is closed once")
				rules.rule = { _, _ in .usual }
			}
		}
	}
}
#endif
