// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeBuildCertificateReadTests.swift

// ==============================================================================
// MODULE: Owned Runtime Build Certificate Read Tests
// DESCRIPTION:
// The last check of a release when the system answers otherwise: a certificate
// that changes while it is read or that cannot be read, a file closed twice, and
// an administrator, who must not run it.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeBuildCertificateReadTests: XCTestCase {
	private typealias Scene = OwnedRuntimeInstallSystemScene
	private struct NotRead: Error {}
	private var folder: URL!
	private var leaf: String { folder.path + "/leaf.cer" }

	override func setUpWithError() throws {
		folder = try OwnedRuntimeFixtureDirectory.create()
		try Data(repeating: 7, count: 4096).write(to: URL(fileURLWithPath: leaf))
	}
	override func tearDownWithError() throws { if let folder { try FileManager.default.removeItem(at: folder) } }

	/// Reads the certificate; the check goes no further.
	private func read() throws {
		var bytes: Data?
		_ = OwnedRuntimeBuildValidationEntry.validate(arguments: ["validator", "--products", folder.path + "/none", leaf],
			admitsCertificate: { bytes = $0; return false })
		guard let bytes else { throw NotRead() }
		XCTAssertEqual(bytes, Data(repeating: 7, count: 4096))
	}

	/// The file is looked at before and after its reading: whatever differs then is a refusal, but its owner and its names.
	func testACertificateIsTheSameBeforeAndAfterItsReading() throws {
		for change in OwnedRuntimeLookChange.allCases {
			try AdministratorRoom.run(as: .sameUser) { room in
				let missed = try Scene(room).overlooked(change, "read") { { try self.read() } }
				room.equal(missed, [.links, .account, .group].contains(change) ? [0, 1] : [], "\(change)")
			}
		}
	}

	/// The same part of another second is another time.
	func testACertificateOfAnotherSecondIsAnotherOne() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			for written in [true, false] {
				let end = Scene(room).run([.fstat], at: 1, { try self.read() }, turn: { _, arguments in
					guard let look = UnsafeMutablePointer<stat>(bitPattern: arguments[1]), fstat(Int32(arguments[0]), look) == 0 else { return .fails(errno) }
					if written { look.pointee.st_mtimespec.tv_sec += 1 } else { look.pointee.st_ctimespec.tv_sec += 1 }
					return .gives(0)
				})
				room.check(end.met && end.cause == "source", "\(end) \(written)")
			}
		}
	}

	/// A folder has a size too; nothing is asked of its contents.
	func testAFolderIsNoCertificate() throws {
		let place = folder.path
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room), arguments = ["validator", "--products", place + "/none", place]
			var known: Bool?
			let reads = scene.number(of: [.pread]) { known = OwnedRuntimeBuildValidationEntry.validate(arguments: arguments, admitsCertificate: { _ in true }) }
			room.equal(known, false, "refused")
			room.equal(reads, 0, "readings")
		}
	}

	func testACertificateThatCannotBeReadIsRefusedAndClosed() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let causes = try Scene(room).refusesEveryFailure("read") { { try self.read() } }
			room.equal(causes, [String](repeating: "source", count: 4), "opened, looked at, read, looked at again")
		}
	}

	/// The number of a closed file goes to the next one opened: closing it again would close the file of another thread.
	func testACertificateIsClosedOnce() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room)
			for (failing, cause) in [(false, "accepted"), (true, "cleanupPending")] {
				var closed: [Int] = [], opened = -1
				let end = scene.run([.openat, .close], { try self.read() }, turn: { call, arguments in
					if call == .openat {
						opened = Int(Darwin.open(self.leaf, O_RDONLY | O_CLOEXEC))
						return .gives(opened)
					}
					closed.append(arguments[0])
					return failing ? .fails(EIO) : .usual
				})
				room.equal(end.cause, cause, "\(failing)")
				room.equal(closed, [opened], "what was opened, and once")
			}
		}
	}

	/// What never opened is not closed, and a file that gives less than its size is not whole.
	func testACertificateThatIsNotThereOrNotWholeIsRefused() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room)
			var closed: [Int] = []
			let missing = scene.run([.openat, .close], { try self.read() }, turn: { call, arguments in
				if call == .close { closed.append(arguments[0]) }
				return call == .openat ? .fails(ENOENT) : .usual
			})
			room.equal(missing.cause, "source", "nothing there")
			room.equal(closed, [], "nothing to close")
			let short = scene.run([.pread], { try self.read() }, turn: { _, arguments in
				.gives(pread(Int32(arguments[0]), UnsafeMutableRawPointer(bitPattern: arguments[1]), arguments[2], off_t(arguments[3])) - 1)
			})
			room.equal(short.cause, "source", "one byte less")
		}
	}

	func testACertificateIsReadUnderNumberZero() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			try Scene(room).takesNumberZero("read") { { try self.read() } }
		}
	}

	/// The installed module of the capture, in a folder of its own, and its check.
	private func module() throws -> URL {
		var image = OwnedRuntimeImageFixture()
		for index in 0..<2 { image.slices[index].type = 8 }
		let module = folder.appendingPathComponent("module/installed_physical_source.so")
		try FileManager.default.createDirectory(at: module.deletingLastPathComponent(), withIntermediateDirectories: false)
		try image.data().write(to: module)
		return module
	}
	private func validates(_ option: String, _ module: URL, signed: Bool = true) -> Bool {
		var signatures = OwnedRuntimeInstallOwner.Signatures()
		signatures.leaf = { _, _ in signed ? Data(repeating: 7, count: 4096) : nil }
		signatures.strictlyNamed = { _, _ in true }
		return OwnedRuntimeBuildValidationEntry.validate(arguments: ["validator", option, module.path, leaf], admitsCertificate: { _ in true },
			signatures: signatures)
	}

	func testAnOptionNobodyKnowsChecksNothing() throws {
		let module = try module()
		XCTAssertTrue(validates("--installed-source", module))
		for option in ["--installed", "", "--Installed-source"] {
			XCTAssertFalse(validates(option, module), option)
			let arguments = ["validator", option, module.path, leaf]
			XCTAssertFalse(OwnedRuntimeBuildValidationEntry.validate(arguments: arguments, admitsCertificate: { _ in
				XCTFail("the certificate is not even read"); return true
			}), option)
		}
	}

	/// The artifact is looked at again before its signature is asked: one that changed is said to have changed.
	func testAnArtifactThatChangedIsNotJudged() throws {
		let module = try module(), place = module.deletingLastPathComponent()
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room)
			room.check(installCause { _ = self.validates("--installed-source", module, signed: false) } == "accepted", "it answers, and throws nothing")
			room.check(OwnedRuntimeInstallTrail.lastRefusal(or: NotRead()) != "mutated", "refused for its signature")
			let taken = scene.number(of: [.fstat, .stat]) { try self.read() } + scene.number(of: [.fstat, .stat]) {
				_ = try OwnedRuntimeInstallTree(root: place, protected: false)
			}
			_ = scene.run([.fstat, .stat], at: taken, { _ = self.validates("--installed-source", module, signed: false) }, turn: { _, _ in
				room.check((try? Data().write(to: place.appendingPathComponent("added"))) != nil, "changed once it is held")
				return .usual
			})
			room.equal(OwnedRuntimeInstallTrail.lastRefusal(or: NotRead()), "mutated", "refused as changed")
		}
	}

	/// The check belongs to the account that builds; the administrator, by either of its two users, has none.
	func testTheAdministratorValidatesNothing() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room), user = Int(getuid())
			for (real, effective, read) in [(user, user, true), (0, 0, false), (0, user, false), (user, 0, false), (1, 1, true)] {
				let end = scene.run([.getuid, .geteuid], { try self.read() }, turn: { call, _ in .gives(call == .getuid ? real : effective) })
				room.equal(end.cause == "accepted", read, "\(real) \(effective)")
			}
		}
	}
}
#endif
