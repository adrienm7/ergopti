// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeFirstInstallSystemTests.swift

// ==============================================================================
// MODULE: Owned Runtime First Install System Tests
// DESCRIPTION:
// A first publication, and the check of the built keyboard module, when the disk
// keeps nothing or a number will not close: neither is ever reported as done.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeFirstInstallSystemTests: XCTestCase {
	private typealias Rules = OwnedRuntimeSystemRules
	private var root: URL!

	override func setUpWithError() throws { root = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { if let root { try FileManager.default.removeItem(at: root) }; root = nil }

	private func folder() throws -> URL {
		let folder = root.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		return folder
	}
	/// What happens at each step of a publication.
	private struct Steps {
		var parent: (URL) -> Void = { _ in }, look: () -> Void = {}, validate: () -> Void = {}, refused: (Error) -> Void = { _ in }
		var finish: (OwnedRuntimeInstallJournal) throws -> Void = { try $0.fixtureFinishPublished() }
	}
	/// A publication of two small products, and whether it was done.
	private func publication(_ steps: Steps = Steps()) throws -> () -> Bool {
		let source = try folder(), parent = try folder(), daemons = try folder()
		for name in ["early", "late"] { try Data(name.utf8).write(to: source.appendingPathComponent(name)) }
		let publication = OwnedRuntimeFirstPublication(source: try OwnedRuntimeInstallTree(root: source, protected: false),
			place: .init(parent: parent, daemons: daemons, protected: false,
						 createJournal: { steps.parent(parent); return try? OwnedRuntimeInstallJournal.fixtureCreate(parent: parent) }, finishJournal: steps.finish),
			verify: steps.look, validate: { _ in steps.validate() })
		return {
			do { try publication.publish() } catch { steps.refused(error); return publication.state == .filesPublished }
			return publication.state == .filesPublished
		}
	}
	/// Changes a file that was already looked at, at the n-th look at a later one.
	private func change(_ early: @escaping () -> URL?, atLook turn: Int, of late: String, _ rules: Rules) -> (looks: () -> Int, start: () -> Void) {
		var looks = 0, started = false
		rules.rule = { _, arguments in
			guard started, Rules.name(arguments) == late else { return .usual }
			looks += 1
			if looks == turn, let place = early() { _ = Darwin.chmod(place.path, 0o600) }
			return .usual
		}
		return ({ looks }, { started = true })
	}

	func testNoRuntimeIsPublishedThatTheDiskDidNotKeep() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.fsync])
			try rules.everyFailure(of: .fsync, "a publication") { try publication() }
		}
	}

	/// The copy was written, then checked: the disk must have kept what was checked.
	func testACopyIsKeptByTheDiskAfterItsCheck() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.fsync])
			var checked = false, failed = false, refusal: Error?
			rules.rule = { _, _ in
				guard checked, !failed else { return .usual }
				failed = true
				return .fails(EIO)
			}
			let publish = try publication(Steps(validate: { checked = true }, refused: { refusal = $0 }))
			room.check(!publish(), "not published")
			room.equal(refusal as? OwnedRuntimeInstallFailure, .copy, "the copy itself")
		}
	}

	/// Each look goes from file to file: one that changes behind its back is seen by the next look.
	func testAFileChangedBehindALookIsNotPublished() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.stat])
			// After its check, the copy is looked at twice; the runtime itself, after the products it is compared with, twice too.
			for (check, turn) in [(1, 1), (2, 2)] {
				var parent: URL?, checks = 0, refusal: Error?
				let changing = change({
					guard let parent, let names = try? FileManager.default.contentsOfDirectory(atPath: parent.path) else { return nil }
					let folder = names.first { $0 == "Runtime" || $0.hasPrefix(".runtime-install-") && $0 != ".runtime-install-journal" }
					return folder.map { parent.appendingPathComponent($0 + "/early") }
				}, atLook: turn, of: "late", rules)
				let publish = try publication(Steps(parent: { parent = $0 }, validate: { checks += 1; if checks == check { changing.start() } }, refused: { refusal = $0 }))
				let done = publish()
				rules.rule = { _, _ in .usual }
				room.check(changing.looks() >= turn, "\(changing.looks()) looks")
				room.check(!done, "check \(check)")
				room.equal(refusal as? OwnedRuntimeInstallFailure, .mutated, "check \(check)")
			}
		}
	}

	/// Others may write in the support folder for one moment, before the ledger is told of a publication.
	func testAFolderOpenToOthersForAMomentReceivesNoRuntime() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.fstat])
			var parent: URL?, own: [Int32] = [], looks = 0, open = false
			rules.rule = { _, arguments in
				guard open, let parent, !own.contains(Int32(arguments[0])), descriptorNumbers(of: parent).contains(Int32(arguments[0])) else { return .usual }
				// The ledger looks at the folder by a number of its own: it is as it was again.
				open = Darwin.chmod(parent.path, 0o755) != 0
				return .usual
			}
			let publish = try publication(Steps(parent: { parent = $0; own = descriptorNumbers(of: $0) },
												look: { looks += 1; if looks == 2, let parent { open = Darwin.chmod(parent.path, 0o775) == 0 } }))
			let done = publish()
			rules.rule = { _, _ in .usual }
			room.check(!done, "not published")
			room.equal(looks, 2, "looks")
			if let parent { room.check(access(parent.path + "/Runtime", F_OK) != 0, "no runtime") }
		}
	}

	/// The signatures are asked for files that are still those of the helper, not for whatever took their place.
	func testChangedFilesAreNotHandedToTheSignatureCheck() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.stat])
			for part in ["none", "helper", "products"] {
				let fixture = try OwnedRuntimeHelperFixture()
				defer { do { try fixture.remove() } catch { room.check(false, "removed: \(error)") } }
				let resources = fixture.root.appendingPathComponent("Carried"), helper = fixture.root.appendingPathComponent("Same.app")
				let products = resources.appendingPathComponent("OwnedRuntime"), leased = fixture.helper
				for (folder, name) in [(helper, "early"), (helper, "later"), (products, "early"), (products, "latest")] {
					try OwnedRuntimeHelperFixture.write(name, to: folder.appendingPathComponent(name))
				}
				_ = OwnedRuntimeTakenIdentities(fixture)
				var answers = 0, checks = 0
				fixture.site.helper.surroundings.bundle = { answers += 1; return answers <= 2 ? leased : helper }
				fixture.site.helper.resources = { resources }
				fixture.site.helper.validateInstalled = { _, _ in checks += 1 }
				// A tree is read, then looked at once more: the file changes at that second look.
				let changing = change({ part == "none" ? nil : (part == "helper" ? helper : products).appendingPathComponent("early") },
									  atLook: 2, of: part == "helper" ? "later" : "latest", rules)
				changing.start()
				let owner = OwnedRuntimeFirstInstallOwner.acquire(fixture.site.helper, place: fixture.place())
				rules.rule = { _, _ in .usual }
				room.equal(owner == nil, part != "none", "\(part) changed")
				room.equal(checks, part == "none" ? 1 : 0, "signature checks, \(part) changed")
			}
		}
	}

	/// From the end of its ledger on, every number the publication closes is one it held.
	func testNoRuntimeIsPublishedWhileANumberIsNotClosed() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.close])
			var ended = false, made = 0, failing: Int?
			/// Publishes once, and answers whether it was done and how many numbers it closed at its end.
			func publish() throws -> (done: Bool, closed: Int) {
				let work = try publication(Steps(finish: { try $0.fixtureFinishPublished(); ended = true }))
				(ended, made) = (false, 0)
				rules.rule = { _, arguments in
					guard ended else { return .usual }
					defer { made += 1 }
					guard made == failing else { return .usual }
					Darwin.close(Int32(arguments[0]))
					return .fails(EIO)
				}
				defer { rules.rule = { _, _ in .usual } }
				return (work(), made)
			}
			let good = try publish()
			room.check(good.done, "published")
			// Each of the four folders holds itself and what is above it.
			room.check(good.closed > 8, "\(good.closed) numbers")
			for turn in 0..<good.closed {
				failing = turn
				room.check(try !publish().done, "number \(turn + 1) of \(good.closed)")
			}
		}
	}

	/// The folder of the module is looked through, then let go of: the build says so when it could not.
	func testAModuleWhoseFolderWasNotLetGoOfIsRefused() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.close]), module = try folder().appendingPathComponent("installed_physical_source.so")
			var image = OwnedRuntimeImageFixture()
			for index in image.slices.indices { image.slices[index].type = 8 }
			for index in image.slices.indices { image.slices[index].commands.removeAll { $0.code == 0xe } }
			try image.data().write(to: module)
			var signatures = OwnedRuntimeInstallOwner.Signatures()
			signatures.leaf = { _, _ in Data("leaf".utf8) }
			signatures.strictlyNamed = { _, _ in true }
			let folder = module.deletingLastPathComponent()
			func check() throws { try OwnedRuntimeInstallOwner.validateSignedInstalledSourceForBuild(at: module, leaf: Data("leaf".utf8), signatures: signatures) }
			try check()
			let made = try rules.run(.close, failingAt: nil, check)
			let last = (try? rules.run(.close, failingAt: made - 1) { room.equal(room.refusal(check) as? OwnedRuntimeInstallFailure, .cleanupPending, "the last number") }) ?? 0
			room.equal(last, made, "numbers of \(folder.lastPathComponent)")
		}
	}

	/// The lock is given back last: the next helper finds nothing of this one still open.
	func testTheLockIsGivenBackAfterEveryFile() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.close]), fixture = try OwnedRuntimeHelperFixture()
			defer { do { try fixture.remove() } catch { room.check(false, "removed: \(error)") } }
			var owner = OwnedRuntimeFirstInstallOwner.acquire(fixture.site.helper, place: fixture.place())
			func child(_ name: String, of object: Any?) -> Any? { object.flatMap { Mirror(reflecting: $0).children.first { $0.label == name }?.value } }
			let lock = child("descriptor", of: child("lifecycle", of: owner)) as? Int32
			let trees = ["source", "helper"].map { ($0, child("ancestors", of: child($0, of: owner)) as? [Int32] ?? []) }
			guard let lock, trees.allSatisfy({ !$0.1.isEmpty && $0.1.allSatisfy { Rules.isOpen(Int($0)) } }) else { return room.check(false, "it holds its files") }
			var left: [String]?
			rules.rule = { _, arguments in
				if arguments[0] == Int(lock), left == nil { left = trees.filter { $0.1.contains { Rules.isOpen(Int($0)) } }.map(\.0) }
				return .usual
			}
			owner = nil
			rules.rule = { _, _ in .usual }
			room.equal(left, [], "still open when the lock goes")
			room.check(!Rules.isOpen(Int(lock)), "the lock is given back")
		}
	}

	/// A module beside a changed file is not even handed to the signature check.
	func testAModuleWhoseFolderChangedIsNotHandedToTheSignatureCheck() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.stat]), folder = try folder(), module = "installed_physical_source.so"
			for name in ["early", module] { try Data(name.utf8).write(to: folder.appendingPathComponent(name)) }
			var signatures = OwnedRuntimeInstallOwner.Signatures(), checks = 0
			signatures.strictlyNamed = { _, _ in checks += 1; return false }
			func check() throws {
				try OwnedRuntimeInstallOwner.validateSignedInstalledSourceForBuild(at: folder.appendingPathComponent(module), leaf: Data(), signatures: signatures)
			}
			room.equal(room.refusal(check) as? OwnedRuntimeInstallFailure, .signature, "not signed")
			room.equal(checks, 1, "asked once")
			let changing = change({ folder.appendingPathComponent("early") }, atLook: 2, of: module, rules)
			changing.start()
			let refusal = room.refusal(check) as? OwnedRuntimeInstallFailure
			rules.rule = { _, _ in .usual }
			room.equal(refusal, .mutated, "changed")
			room.equal(checks, 1, "not asked again")
		}
	}
}
#endif
