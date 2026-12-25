// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/UserOwnedLocationStartTests.swift

// ==============================================================================
// MODULE: User-Owned Location Start Tests
// DESCRIPTION:
// The first start from a folder the account cannot write, on real folders: the
// copy lands whole or not at all, the older one is only put aside, and nothing
// opens when a step failed.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class UserOwnedLocationStartTests: XCTestCase {
	private typealias Relocation = UserOwnedLocationRelocation
	private var folder: URL!, suite = ""
	private var applications: URL { folder.appendingPathComponent("Applications") }
	private var home: URL { folder.appendingPathComponent("Home") }
	private var shared: URL { applications.appendingPathComponent(Identifiers.App.bundle) }
	private var own: URL { home.appendingPathComponent("Applications/" + Identifiers.App.bundle) }
	private var opened: [String] = [], trashed: [String] = [], logged: [String] = [], tools: [[String]] = []

	override func setUpWithError() throws {
		folder = try OwnedRuntimeFixtureDirectory.create(); suite = "relocation " + UUID().uuidString
		opened = []; trashed = []; logged = []; tools = []
		try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
		try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
	}
	override func tearDownWithError() throws {
		chmod(applications.path, 0o755); chmod(home.path, 0o755); chmod(own.deletingLastPathComponent().path, 0o755)
		UserDefaults.standard.removePersistentDomain(forName: suite)
		try FileManager.default.removeItem(at: folder)
	}

	private func write(_ bundle: URL, _ version: String, identifier: String = kErgoptiBundleId, program: String = "program") throws {
		let contents = bundle.appendingPathComponent("Contents")
		try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
		let fields = ["CFBundleIdentifier": identifier, "CFBundleVersion": version]
		try PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
		try Data(program.utf8).write(to: contents.appendingPathComponent("program"))
	}
	/// The app started from this place; the system's tools are played, and what it opens and trashes is noted.
	private func start(_ bundle: URL, _ version: String? = "100") throws -> Relocation.Start {
		var start = Relocation.Start(path: bundle.path, identifier: kErgoptiBundleId, version: version)
		start.home = home.path; start.applications = applications.path
		start.defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
		start.trash = { [unowned self] in trashed.append($0); try FileManager.default.removeItem(atPath: $0) }
		start.open = { [unowned self] in opened.append($0); return true }
		start.log = { [unowned self] in logged.append($0) }
		start.tool = { [unowned self] tool, arguments in
			tools.append([tool] + arguments)
			if tool == "/usr/bin/ditto" { do { try FileManager.default.copyItem(atPath: arguments[0], toPath: arguments[1]) } catch { return "copy" } }
			return nil
		}
		return start
	}
	private func lock(_ url: URL) { XCTAssertEqual(chmod(url.path, 0o555), 0) }
	private func names(_ url: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: url.path).sorted() }
	private func program(_ bundle: URL) throws -> String { try String(contentsOf: bundle.appendingPathComponent("Contents/program"), encoding: .utf8) }

	@MainActor func testAProtectedAppIsCopiedThenOpened() throws {
		try write(shared, "100", program: "new"); lock(applications)
		XCTAssertTrue(Relocation.relocateIfNeeded(try start(shared)))
		XCTAssertEqual(opened, [own.path]); XCTAssertEqual(trashed, [])
		XCTAssertEqual(try program(own), "new"); XCTAssertEqual(try names(own.deletingLastPathComponent()), [Identifiers.App.bundle])
		XCTAssertEqual(try program(shared), "new", "the first one stays")
		XCTAssertEqual(tools.map { $0[0] }, ["/usr/bin/ditto", "/usr/bin/xattr"])
		XCTAssertEqual(tools[0][1], shared.path); XCTAssertEqual(tools[1], ["/usr/bin/xattr", "-dr", "com.apple.quarantine", tools[0][2]])
		XCTAssertTrue(tools[0][2].hasPrefix(own.deletingLastPathComponent().path + "/." + Identifiers.App.bundle + ".relocating-"), "never under its final name")
		XCTAssertEqual(logged, ["user-owned relocation started: \(shared.path) -> \(own.path)", "user-owned relocation succeeded: starting \(own.path)"])
	}

	@MainActor func testAnAppTheAccountCanUpdateStays() throws {
		try write(shared, "100")
		XCTAssertFalse(Relocation.relocateIfNeeded(try start(shared)))
		XCTAssertEqual(opened, []); XCTAssertEqual(tools, []); XCTAssertEqual(logged, []); XCTAssertEqual(try names(home), [])
	}

	@MainActor func testANewerOrSameCopyIsOpenedAsItIs() throws {
		try write(shared, "100", program: "old"); try write(own, "100", program: "mine"); lock(applications)
		XCTAssertTrue(Relocation.relocateIfNeeded(try start(shared)))
		XCTAssertEqual(opened, [own.path]); XCTAssertEqual(try program(own), "mine"); XCTAssertEqual(tools, []); XCTAssertEqual(trashed, [])
		XCTAssertEqual(logged, ["user-owned relocation: \(shared.path) needs an administrator to update; starting \(own.path)"])
	}

	@MainActor func testAnOlderCopyGoesToTheTrashFirst() throws {
		try write(shared, "100", program: "new"); try write(own, "99", program: "old"); lock(applications)
		XCTAssertTrue(Relocation.relocateIfNeeded(try start(shared)))
		XCTAssertEqual(trashed, [own.path]); XCTAssertEqual(opened, [own.path]); XCTAssertEqual(try program(own), "new")
		XCTAssertEqual(logged.first, "user-owned relocation: an older copy holds \(own.path); moving it to the Trash")
	}
	@MainActor func testAnOlderCopyThatCannotBeTrashedStays() throws {
		try write(shared, "100", program: "new"); try write(own, "99", program: "old"); lock(applications)
		var start = try start(shared)
		start.trash = { _ in throw CocoaError(.fileWriteNoPermission) }
		XCTAssertFalse(Relocation.relocateIfNeeded(start))
		XCTAssertEqual(opened, []); XCTAssertEqual(try program(own), "old"); XCTAssertEqual(tools, [])
		XCTAssertTrue(logged.last?.hasPrefix("ERROR: user-owned relocation failed: the older copy \(own.path) could not be moved to the Trash: ") == true, "\(logged)")
	}

	@MainActor func testABlockedMoveSaysWhy() throws {
		try write(shared, "100"); lock(applications)
		func reason(_ change: () throws -> Void) throws -> String? {
			logged = []
			try change()
			XCTAssertFalse(Relocation.relocateIfNeeded(try start(shared)))
			XCTAssertEqual(opened, []); XCTAssertEqual(tools, [])
			return logged.first
		}
		let tail = "; updates of \(shared.path) need an administrator", head = "ERROR: user-owned relocation failed: \(own.path) "
		XCTAssertEqual(try reason { try write(own, "99", identifier: "org.other") }, head + "already exists and is not a copy of this app" + tail)
		XCTAssertEqual(try reason { try write(own, "99"); lock(own.deletingLastPathComponent()) }, head + "is a copy of this app that this account cannot update either" + tail)
		logged = []
		XCTAssertFalse(Relocation.relocateIfNeeded(try start(own)))
		XCTAssertEqual(logged, [head + "is the running bundle and this account cannot update it; updates of \(own.path) need an administrator"])
	}

	@MainActor func testAFailedStepOpensNothingAndLeavesNoHalfCopy() throws {
		try write(shared, "100"); lock(applications)
		for (tool, reason) in [("/usr/bin/ditto", "copying the bundle failed: broken"), ("/usr/bin/xattr", "clearing the quarantine of the copy failed: broken")] {
			var start = try start(shared)
			let play = start.tool
			start.tool = { let answer = play($0, $1); return $0 == tool ? "broken" : answer }
			logged = []
			XCTAssertFalse(Relocation.relocateIfNeeded(start))
			XCTAssertEqual(opened, []); XCTAssertEqual(try names(own.deletingLastPathComponent()), [], tool)
			XCTAssertEqual(logged.last, "ERROR: user-owned relocation failed: \(reason); updates of \(shared.path) need an administrator")
		}
		var racing = try start(shared)
		let play = racing.tool
		racing.tool = { [own] in if $0 == "/usr/bin/xattr" { try? self.write(own, "1", program: "theirs") }; return play($0, $1) }
		XCTAssertFalse(Relocation.relocateIfNeeded(racing))
		XCTAssertEqual(try program(own), "theirs", "a copy that came meanwhile is never replaced")
		XCTAssertEqual(try names(own.deletingLastPathComponent()), [Identifiers.App.bundle])
		XCTAssertTrue(logged.last?.contains("moving the copy to \(own.path) failed: ") == true, "\(logged)")
		try FileManager.default.removeItem(at: own.deletingLastPathComponent())
		lock(home)
		XCTAssertFalse(Relocation.relocateIfNeeded(try start(shared)))
		XCTAssertTrue(logged.last?.contains("\(own.deletingLastPathComponent().path) could not be created: ") == true, "\(logged)")
	}

	func testARealToolSaysHowItEnded() {
		XCTAssertNil(Relocation.run("/bin/sh", ["-c", "exit 0"]))
		XCTAssertEqual(Relocation.run("/bin/sh", ["-c", "exit 3"]), "/bin/sh exited with status 3")
		XCTAssertTrue(Relocation.run("/absent/tool", [])?.hasPrefix("/absent/tool could not start: ") == true)
	}

	// =================================
	// ===== 1.1) The copy it left =====
	// =================================

	@MainActor func testACopyInApplicationsThatCanBeUpdatedIsLeftAlone() throws {
		try write(own, "100"); try write(shared, "99")
		XCTAssertFalse(Relocation.relocateIfNeeded(try start(own)))
		XCTAssertEqual(trashed, [], "a copy the account can update is its own choice"); XCTAssertEqual(logged, [])
	}

	@MainActor func testTheCopyLeftInApplicationsIsSaidOncePerBuild() throws {
		try write(own, "100"); try write(shared, "99"); lock(applications)
		let warning = "WARNING: user-owned relocation left \(shared.path) behind, an older or same copy of this app; this account cannot remove it, an administrator can delete it"
		let start = try start(own)
		XCTAssertFalse(Relocation.relocateIfNeeded(start))
		XCTAssertEqual(logged, [warning]); XCTAssertEqual(trashed, [])
		XCTAssertEqual(Relocation.leftoverToAnnounce, shared.path)
		XCTAssertEqual(start.defaults.string(forKey: Relocation.announcedLeftoverKey), shared.path + "@99")
		start.defaults.set("other", forKey: Relocation.announcedLeftoverKey)
		Relocation.retireLeftover(start)
		XCTAssertEqual(start.defaults.string(forKey: Relocation.announcedLeftoverKey), shared.path + "@99")
		XCTAssertEqual(logged, [warning, warning])
	}

	/// Another account owns the copy, in a folder this one may write: it can be put aside, not updated.
	@MainActor func testTheCopyLeftInApplicationsIsTrashedWhenItCanBe() throws {
		try write(own, "100"); try write(shared, "100")
		var start = try start(own)
		start.record = { [shared] in $0 == shared.path ? .init(identifier: kErgoptiBundleId, version: "100", updatableByUser: false) : Relocation.bundleRecord(at: $0) }
		let trash = start.trash
		start.trash = { _ in throw CocoaError(.fileWriteNoPermission) }
		XCTAssertFalse(Relocation.relocateIfNeeded(start))
		XCTAssertTrue(logged.last?.hasPrefix("ERROR: user-owned relocation could not move the copy left in \(shared.path) to the Trash: ") == true, "\(logged)")
		start.trash = trash
		XCTAssertFalse(Relocation.relocateIfNeeded(start))
		XCTAssertEqual(trashed, [shared.path]); XCTAssertEqual(logged.last, "user-owned relocation: moved the copy left in \(shared.path) to the Trash")
		XCTAssertNil(start.defaults.string(forKey: Relocation.announcedLeftoverKey), "nothing is left to say")
		try write(shared, "100"); lock(shared); trashed = []
		XCTAssertFalse(Relocation.relocateIfNeeded(start))
		XCTAssertEqual(trashed, [], "it is not writable itself"); XCTAssertTrue(logged.last?.hasPrefix("WARNING: ") == true)
		XCTAssertEqual(chmod(shared.path, 0o755), 0)
	}

	func testWhatAPathHoldsIsReadFromTheDisk() throws {
		XCTAssertNil(Relocation.bundleRecord(at: shared.path))
		try write(shared, "12")
		XCTAssertEqual(Relocation.bundleRecord(at: shared.path), .init(identifier: kErgoptiBundleId, version: "12", updatableByUser: true))
		XCTAssertEqual(chmod(shared.path, 0o555), 0)
		XCTAssertEqual(Relocation.bundleRecord(at: shared.path)?.updatableByUser, false)
		XCTAssertEqual(chmod(shared.path, 0o755), 0)
		try FileManager.default.removeItem(at: shared)
		XCTAssertEqual(symlink("absent", shared.path), 0)
		XCTAssertEqual(Relocation.bundleRecord(at: shared.path), .init(identifier: nil, version: nil, updatableByUser: false), "a dead link holds the name")
		XCTAssertNotNil(Relocation.bundleRecord(at: "/dev/null/x"), "a place that cannot be read is not free")
	}

	func testTheAccountsGroupsAreTheSystems() throws {
		let groups = Relocation.accountGroups()
		XCTAssertTrue(groups.contains(getgid()))
		var list = [gid_t](repeating: 0, count: 256)
		let count = getgroups(256, &list)
		XCTAssertEqual(groups, Set(list.prefix(Int(count))).union([getgid(), getegid()]))
		XCTAssertTrue(Relocation.ownershipAllowsUpdate(owner: 5, group: 5, uid: 0, groups: []), "root updates anything")
		XCTAssertFalse(Relocation.ownershipAllowsUpdate(owner: 5, group: 5, uid: 1, groups: [5]))
	}
}
