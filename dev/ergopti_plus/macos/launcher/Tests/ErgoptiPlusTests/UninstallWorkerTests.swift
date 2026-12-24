// Tests/ErgoptiPlusTests/UninstallWorkerTests.swift

// ==============================================================================
// MODULE: Uninstall Authorization Tests
// DESCRIPTION:
// Proves filesystem removal cannot precede authorization, clean exit and renewed
// ownership validation. All capabilities are inert closures, including Trash.
// ==============================================================================

import Security
import XCTest
@testable import ErgoptiPlus

private final class UninstallLaunchctlStub: GuardianLaunchctlRunning {
	var calls: [[String]] = []
	var bootoutAllowed = true
	func run(arguments: [String]) -> Bool {
		calls.append(arguments)
		return arguments.first != "bootout" || bootoutAllowed
	}
}

final class UninstallWorkerTests: XCTestCase {
	func testBundleValidationRejectsAliasesSourceTreesAndChangedExecutable() throws {
		let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: temporary) }
		let root = temporary.resolvingSymlinksInPath()
		let bundle = root.appendingPathComponent(Identifiers.App.bundle)
		let executable = bundle.appendingPathComponent("Contents/MacOS/\(Identifiers.App.name)")
		try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(),
			withIntermediateDirectories: true)
		try Data("owned executable".utf8).write(to: executable)
		let identity = try XCTUnwrap(launcherExecutableFileIdentity(at: executable.path))
		let environment = [
			"ERGOPTI_LAUNCHER_EXECUTABLE": executable.path,
			"ERGOPTI_LAUNCHER_DEVICE": identity.device,
			"ERGOPTI_LAUNCHER_INODE": identity.inode,
		]
		func validate(_ candidate: URL) throws {
			try validateUninstallBundle(bundle: candidate, bundleIdentifier: kErgoptiBundleId,
				environment: environment, expectedIdentity: identity)
		}
		XCTAssertNoThrow(try validate(bundle))
		let alias = root.appendingPathComponent("Alias.app")
		try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: bundle)
		XCTAssertThrowsError(try validate(alias))
		let marker = root.appendingPathComponent(".git")
		try Data("gitdir: elsewhere".utf8).write(to: marker)
		XCTAssertThrowsError(try validate(bundle))
		try FileManager.default.removeItem(at: marker)
		// Keep the old inode alive so filesystem reuse cannot obscure replacement.
		try FileManager.default.moveItem(at: executable, to: root.appendingPathComponent("old"))
		try Data("replacement executable".utf8).write(to: executable)
		XCTAssertThrowsError(try validate(bundle))
	}

	func testLegacyRemovalChecksExactBytesAndBootoutBeforeUnlink() throws {
		let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		let agents = home.appendingPathComponent("Library/LaunchAgents")
		try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: home) }
		let plist = agents.appendingPathComponent(kRemapGuardianPlistName)
		let executable = "/Applications/\(Identifiers.App.bundle)/Contents/MacOS/\(Identifiers.App.name)"
		let runner = UninstallLaunchctlStub()
		try Data("foreign agent".utf8).write(to: plist)
		XCTAssertFalse(removeLegacyRemapGuardian(
			executablePath: executable, runner: runner, homeDirectory: home.path
		))
		XCTAssertTrue(runner.calls.isEmpty)
		try Data(legacyGuardianPlist(executablePath: executable).utf8).write(to: plist)
		runner.bootoutAllowed = false
		XCTAssertFalse(removeLegacyRemapGuardian(
			executablePath: executable, runner: runner, homeDirectory: home.path
		))
		XCTAssertTrue(FileManager.default.fileExists(atPath: plist.path))
		runner.bootoutAllowed = true
		XCTAssertTrue(removeLegacyRemapGuardian(
			executablePath: executable, runner: runner, homeDirectory: home.path
		))
		XCTAssertFalse(FileManager.default.fileExists(atPath: plist.path))
	}

	func testLeaseRetirementAllowsTransientRecordsButRefusesPersistentOnes() throws {
		var clock: TimeInterval = 0
		XCTAssertTrue(try waitForUninstallLeaseRetirement(
			isEmpty: { clock >= 2 }, now: { clock }, pause: { clock += 1 }, timeout: 5
		))
		XCTAssertEqual(clock, 2)
		XCTAssertFalse(try waitForUninstallLeaseRetirement(
			isEmpty: { false }, now: { clock }, pause: { clock += 1 }, timeout: 5
		))
		XCTAssertEqual(clock, 7)
	}

	func testSuccessfulRemovalOrdersEveryOwnershipBoundary() throws {
		var calls: [String] = []
		try performConfirmedUninstall(
			validate: { calls.append("validate") },
			authorize: { calls.append("authorize"); return true },
			waitForCleanExit: { calls.append("exit"); return true },
			unregister: { calls.append("unregister") },
			trash: { calls.append("trash") }
		)
		XCTAssertEqual(calls, ["validate", "authorize", "exit", "validate", "unregister", "validate", "trash"])
	}

	func testRefusedAuthorizationOrUncleanExitNeverUnregistersOrRemoves() {
		for authorized in [false, true] {
			var destructiveCalls = 0
			XCTAssertThrowsError(try performConfirmedUninstall(
				validate: {}, authorize: { authorized }, waitForCleanExit: { false },
				unregister: { destructiveCalls += 1 }, trash: { destructiveCalls += 1 }
			))
			XCTAssertEqual(destructiveCalls, 0)
		}
	}

	func testChangedApplicationAtEitherRevalidationNeverReachesTrash() {
		for failedValidation in 1...3 {
			var validations = 0
			var removals = 0
			XCTAssertThrowsError(try performConfirmedUninstall(
				validate: {
					validations += 1
					if validations == failedValidation { throw UninstallFailure.invalidBundle }
				}, authorize: { true }, waitForCleanExit: { true }, unregister: {},
				trash: { removals += 1 }
			))
			XCTAssertEqual(removals, 0)
		}
	}
	// MARK: Owned runtime (ADR 011)

	func testOwnedRuntimeIsRetiredBeforeTheGuardianAndTheBundle() throws {
		var calls: [String] = []
		try performConfirmedUninstall(
			validate: { calls.append("validate") },
			authorize: { true },
			waitForCleanExit: { true },
			checkLeaseRetirement: { calls.append("lease") },
			retireOwnedRuntime: { calls.append("owned") },
			unregister: { calls.append("unregister") },
			trash: { calls.append("trash") }
		)
		XCTAssertEqual(calls, ["validate", "validate", "lease", "owned", "unregister", "validate", "trash"])
	}

	func testActiveLeasePreventsRuntimeRetirementAndRemoval() {
		var destructiveCalls = 0
		XCTAssertThrowsError(try performConfirmedUninstall(
			validate: {}, authorize: { true }, waitForCleanExit: { true },
			checkLeaseRetirement: { throw UninstallFailure.activeLease },
			retireOwnedRuntime: { destructiveCalls += 1 },
			unregister: { destructiveCalls += 1 }, trash: { destructiveCalls += 1 }
		))
		XCTAssertEqual(destructiveCalls, 0)
	}

	func testRefusedOwnedRuntimeRetirementNeverReachesTheBundle() {
		var destructiveCalls = 0
		XCTAssertThrowsError(try performConfirmedUninstall(
			validate: {}, authorize: { true }, waitForCleanExit: { true },
			retireOwnedRuntime: { throw UninstallFailure.ownedRuntime },
			unregister: { destructiveCalls += 1 }, trash: { destructiveCalls += 1 }
		))
		XCTAssertEqual(destructiveCalls, 0)
	}

	func testNothingIsAskedWhenNoOwnedRuntimeIsInstalled() throws {
		var prompts = 0
		try OwnedRuntimeUninstall.retire(exists: { _ in false }, runAsAdministrator: { _ in prompts += 1; return true })
		XCTAssertEqual(prompts, 0)
	}

	func testAnyOwnedFileIsEnoughToAskForRetirement() throws {
		for present in [OwnedRuntimeUninstall.runtimeDirectory] + OwnedRuntimeUninstall.jobs.map({ $0.plist }) {
			var scripts: [String] = []
			try OwnedRuntimeUninstall.retire(exists: { $0 == present }, runAsAdministrator: { scripts.append($0); return true })
			XCTAssertEqual(scripts, [OwnedRuntimeUninstall.appleScript()], present)
		}
	}

	func testADeclinedAdministratorPromptIsANamedRefusal() {
		XCTAssertThrowsError(try OwnedRuntimeUninstall.retire(exists: { _ in true }, runAsAdministrator: { _ in false })) { error in
			XCTAssertEqual(error as? UninstallFailure, UninstallFailure.ownedRuntime)
		}
	}

	func testTheAdministratorScriptNamesOnlyTheOwnedRuntime() {
		let script = OwnedRuntimeUninstall.script()
		XCTAssertTrue(script.hasPrefix("set -e; "), "the first failure must stop the script")
		XCTAssertTrue(script.contains("launchctl bootout system/\(Identifiers.ServiceLabels.macosCore)"))
		XCTAssertTrue(script.contains("launchctl bootout system/\(Identifiers.ServiceLabels.macosVirtualHid)"))
		XCTAssertTrue(script.contains("/bin/rm -rf '/Library/Application Support/\(kOwnedRuntimeSystemFolderName)/Runtime'"))
		XCTAssertTrue(script.contains("/bin/rm -f /Library/LaunchDaemons/\(Identifiers.ServiceLabels.macosCore).plist"))
		XCTAssertFalse(script.contains("org.pqrs"), "the official Karabiner is never touched")
		XCTAssertFalse(script.contains("||"), "no failure is swallowed")
		XCTAssertFalse(script.contains("\""), "the AppleScript string holds no double quote")
		XCTAssertEqual(
			OwnedRuntimeUninstall.appleScript(),
			"do shell script \"\(script)\" with administrator privileges"
		)
	}

	/// 1.1.x (and the 16.3.0-ergopti.8 dev builds) to the application-named runtime: the first install must retire
	/// every former runtime, under its former labels and system folders, before the helper publishes the new one.
	func testTheFirstInstallRetiresTheFormerRuntimesBeforeTheHelper() {
		let former = OwnedRuntimeUninstall.formerRuntimeProgram()
		let folders = kMacOSFormerOwnedRuntimeSystemFolderNames.map { "/Library/Application Support/" + $0 }
		XCTAssertEqual(OwnedRuntimeUninstall.formerFolders, folders)
		XCTAssertFalse(kMacOSFormerOwnedRuntimeSystemFolderNames.isEmpty, "every former application folder is retired")
		XCTAssertFalse(folders.contains(OwnedRuntimeUninstall.ownedFolder), "the current folder is never retired")
		let labels = [Identifiers.MacosFormer.coreLabel, Identifiers.MacosFormer.virtualHidLabel,
			Identifiers.MacosFormer.interimCoreLabel, Identifiers.MacosFormer.interimVirtualHidLabel]
		for label in labels {
			XCTAssertFalse([Identifiers.ServiceLabels.macosCore, Identifiers.ServiceLabels.macosVirtualHid].contains(label), label)
			XCTAssertTrue(former.contains("if /bin/launchctl print system/\(label) >/dev/null 2>&1; then /bin/launchctl bootout system/\(label); fi; "), label)
			XCTAssertTrue(former.contains("/bin/rm -f /Library/LaunchDaemons/\(label).plist; "), label)
		}
		for folder in folders {
			XCTAssertTrue(former.contains("if [ -L '\(folder)' ]; then exit 77; fi; /bin/rm -rf '\(folder)'; "), folder)
		}
		let stale = OwnedRuntimeUninstall.staleRuntimeProgram()
		// The busy check stays first (OwnedRuntimeServiceRepairTests): a live install refuses before anything,
		// the former runtime included, is stopped. The former runtime goes next, before the current one.
		guard let busy = stale.range(of: "/usr/sbin/lsof"), let formerStep = stale.range(of: former),
			let current = stale.range(of: "task_step=stale_runtime; ") else {
			return XCTFail(stale)
		}
		XCTAssertTrue(stale.hasPrefix("task_step=" + OwnedRuntimeUninstall.busyStep + "; "), stale)
		XCTAssertLessThan(busy.lowerBound, formerStep.lowerBound, "the busy check comes before the former runtime")
		XCTAssertLessThan(formerStep.lowerBound, current.lowerBound, "the former runtime goes in the same administrator shell")
		XCTAssertTrue(OwnedRuntimeUninstall.script().hasSuffix(former), "the uninstall retires them too")
	}

	func testAFormerRuntimeAloneCountsAsInstalled() {
		for job in OwnedRuntimeUninstall.formerJobs {
			XCTAssertTrue(OwnedRuntimeUninstall.installed(exists: { $0 == job.plist }), job.label)
		}
		for folder in OwnedRuntimeUninstall.formerFolders {
			XCTAssertTrue(OwnedRuntimeUninstall.installed(exists: { $0 == folder }), folder)
		}
		XCTAssertFalse(OwnedRuntimeUninstall.installed(exists: { _ in false }))
	}

	func testEveryBootoutIsGuardedByALoadedCheck() {
		for job in OwnedRuntimeUninstall.jobs {
			let print = "if /bin/launchctl print system/\(job.label) >/dev/null 2>&1; then /bin/launchctl bootout system/\(job.label); fi"
			XCTAssertTrue(OwnedRuntimeUninstall.script().contains(print), job.label)
		}
	}

	// (uninstall-erase-data) The erase-everything choice runs after the bundle is trashed, never before.
	func testDataErasureFollowsTheTrashedBundle() throws {
		var calls: [String] = []
		try performConfirmedUninstall(
			validate: { calls.append("validate") },
			authorize: { true },
			waitForCleanExit: { true },
			unregister: { calls.append("unregister") },
			trash: { calls.append("trash") },
			eraseData: { calls.append("erase") }
		)
		XCTAssertEqual(calls.suffix(2), ["trash", "erase"])
		calls = []
		XCTAssertThrowsError(try performConfirmedUninstall(
			validate: {}, authorize: { true }, waitForCleanExit: { true },
			unregister: {}, trash: { throw UninstallFailure.invalidBundle },
			eraseData: { calls.append("erase") }
		))
		XCTAssertEqual(calls, [], "a bundle that stays keeps every data folder")
	}

	func testDataErasureRemovesOnlyOwnedFoldersAndReportsTheRest() {
		let home = "/Users/tester"
		let owned = "\(home)/.config/\(kAppFolderName.lowercased())", logs = "\(home)/Library/Logs/\(kAppFolderName)"
		let foreign = "\(home)/Documents", link = "\(home)/Linked/\(kAppFolderName)"
		let outside = "/Volumes/Data/\(kAppFolderName)", relative = "\(home)/x/../\(kAppFolderName)"
		var removed: [String] = []
		XCTAssertThrowsError(try UninstallDataErasure.erase(
			folders: [owned, logs, foreign, link, outside, relative, "\(home)/Absent/\(kAppFolderName)"],
			home: home,
			inspect: { path in
				if path == link { return (false, true) }
				if path.hasSuffix("Absent/\(kAppFolderName)") || path.contains("/Library/Preferences/") { return nil }
				return (true, true)
			},
			remove: { removed.append($0) },
			deleteCredentials: { true }
		)) { error in
			XCTAssertEqual((error as? UninstallDataRemaining)?.paths, [foreign, link, outside, relative])
		}
		XCTAssertEqual(Array(removed.prefix(2)), [owned, logs])
		XCTAssertFalse(removed.contains(foreign), "a folder of another name is never emptied")
		XCTAssertTrue(removed.contains("\(home)/Library/Caches/\(kErgoptiBundleId)"))
	}

	func testFailedKeychainDeletionIsReported() {
		XCTAssertThrowsError(try UninstallDataErasure.erase(
			folders: [], home: "/Users/tester", inspect: { _ in nil }, remove: { _ in },
			deleteCredentials: { false }
		)) { error in
			XCTAssertEqual((error as? UninstallDataRemaining)?.paths, [kKeychainTokenService])
		}
		var statuses: [OSStatus] = [errSecSuccess, errSecSuccess, errSecItemNotFound]
		XCTAssertTrue(UninstallDataErasure.deleteKeychainItems(delete: { statuses.removeFirst() }))
		XCTAssertFalse(UninstallDataErasure.deleteKeychainItems(delete: { errSecAuthFailed }))
	}

	func testUninstallArgumentsSelectKeepOrErase() {
		XCTAssertEqual(UninstallWorker.parse(arguments: ["app", "--uninstall", "T", "F"])?.erase, false)
		XCTAssertNil(UninstallWorker.parse(arguments: ["app", "--uninstall", "T", "F", "/x"]))
		XCTAssertNil(UninstallWorker.parse(arguments: ["app", "--uninstall-erase-all", "T", "F", "I"]))
		let erase = UninstallWorker.parse(arguments: ["app", "--uninstall-erase-all", "T", "F", "I", "/a", "/b"])
		XCTAssertEqual(erase?.erase, true)
		XCTAssertEqual(erase?.incomplete, "I")
		XCTAssertEqual(erase?.folders, ["/a", "/b"])
		XCTAssertTrue(UninstallWorker.handles(arguments: ["app", "--uninstall-erase-all"]))
	}
}
