// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/UninstallDecisionTests.swift

// ==============================================================================
// MODULE: Uninstall Decision Tests
// DESCRIPTION:
// What authorizes an uninstall, what still holds it back and what an erasure may
// remove: the word the driver sends, a keyboard session still recorded, the
// folders named by the driver and the bundle itself, each wrong in turn.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class UninstallDecisionTests: XCTestCase {
	private var root: URL!
	override func setUpWithError() throws {
		root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("uninstall " + UUID().uuidString)
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

	private func folder(_ relative: String) throws -> URL {
		let url = root.appendingPathComponent(relative)
		try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
		return url
	}

	// =====================================
	// ===== 1.1) What authorizes it ======
	// =====================================

	private func answer(to message: String?, seconds: TimeInterval = 20) throws -> (accepted: Bool, said: String) {
		let input = Pipe(), output = Pipe()
		if let message { try input.fileHandleForWriting.write(contentsOf: Data(message.utf8)) }
		if seconds > 1 { try input.fileHandleForWriting.close() }
		let accepted = try UninstallWorker.receivesCommit(input: input.fileHandleForReading.fileDescriptor,
			output: output.fileHandleForWriting, seconds: seconds)
		try output.fileHandleForWriting.close()
		return (accepted, String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
	}

	func testOnlyTheWholeWordAuthorizesTheRemoval() throws {
		let accepted = try answer(to: "COMMIT\n")
		XCTAssertTrue(accepted.accepted)
		XCTAssertEqual(accepted.said, "READY\nACK\n")
		for message in ["", "COMMIT", "COMMIT ", "commit\n", "ABORT\n", "\n", "COMMITS\n", "\nCOMMIT\n", "COMMI\n"] {
			let refused = try answer(to: message)
			XCTAssertFalse(refused.accepted, message)
			XCTAssertEqual(refused.said, "READY\n", message)
		}
		XCTAssertTrue(try answer(to: "COMMIT\nmore").accepted, "what follows is not read")
	}

	func testAnUninstallAskedBadlyRemovesNothing() {
		for arguments in [["launcher"], ["launcher", "--uninstall"], ["launcher", "--uninstall", "a"], ["launcher", "--uninstall", "a", "b", "c"],
						  ["launcher", "--uninstall-erase-all", "a", "b", "c"], ["launcher", "--other", "a", "b"]] {
			XCTAssertNil(UninstallWorker.parse(arguments: arguments), "\(arguments)")
			XCTAssertEqual(UninstallWorker.run(arguments: arguments), 64, "\(arguments)")
		}
	}

	func testASilentDriverIsNotWaitedForForever() throws {
		let started = ProcessInfo.processInfo.systemUptime
		let refused = try answer(to: "COMM", seconds: 0.3)
		let elapsed = ProcessInfo.processInfo.systemUptime - started
		XCTAssertFalse(refused.accepted)
		XCTAssertEqual(refused.said, "READY\n")
		XCTAssertGreaterThan(elapsed, 0.25)
		XCTAssertLessThan(elapsed, 10)
		XCTAssertFalse(try answer(to: "COMMIT\n", seconds: 0).accepted, "no time at all")
	}

	func testOnlyACleanEndOfTheDriverIsWaitedFor() {
		func waited(_ exit: EmbeddedProcessExit?, later: Bool = false) -> Bool {
			let observation = UninstallExitObservation()
			if let exit {
				if later { DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { observation.receive(exit) } } else { observation.receive(exit) }
			}
			return observation.wait(seconds: exit == nil ? 0.05 : 20)
		}
		XCTAssertTrue(waited(.exited(code: 0)))
		XCTAssertTrue(waited(.exited(code: 0), later: true))
		XCTAssertFalse(waited(.exited(code: 1)))
		XCTAssertFalse(waited(.signaled(signal: 9)))
		XCTAssertFalse(waited(nil))
	}

	// ======================================
	// ===== 1.2) What holds it back =======
	// ======================================

	func testARecordedSessionHoldsTheUninstallBack() throws {
		let records = root.appendingPathComponent("records").path
		XCTAssertTrue(try UninstallWorker.holdsNoLease(records), "never made")
		_ = try folder("records")
		XCTAssertTrue(try UninstallWorker.holdsNoLease(records))
		try Data().write(to: root.appendingPathComponent("records/session"))
		XCTAssertFalse(try UninstallWorker.holdsNoLease(records))
	}

	func testARecordFolderThatIsNotOneIsNeverEmpty() throws {
		let file = root.appendingPathComponent("file")
		try Data().write(to: file)
		let link = root.appendingPathComponent("link").path
		XCTAssertEqual(symlink(try folder("empty").path, link), 0)
		var refused = [file.path, link, file.path + "/records"]
		// A folder of another user, which this one can read.
		if getuid() != 0 { refused.append("/usr") }
		for records in refused {
			XCTAssertThrowsError(try UninstallWorker.holdsNoLease(records), records) {
				guard case UninstallFailure.activeLease = $0 else { return XCTFail("\($0)") }
			}
		}
	}

	func testAProgramSucceedsOnlyWhenItEndsByItselfWithoutAnError() throws {
		func runs(_ script: String) throws -> Bool { try UninstallWorker.succeeds("/bin/sh", ["-c", script]) }
		XCTAssertTrue(try runs("echo hidden; echo hidden >&2"))
		XCTAssertFalse(try runs("exit 1"))
		XCTAssertFalse(try runs("kill -9 $$"))
		let mark = root.appendingPathComponent("mark").path
		XCTAssertTrue(try runs("sleep 0.2; echo > '\(mark)'"))
		XCTAssertTrue(FileManager.default.fileExists(atPath: mark), "it is waited for")
		XCTAssertThrowsError(try UninstallWorker.succeeds(root.path + "/absent", []))
	}

	func testALinkIsSeenAsItselfNeverAsItsTarget() throws {
		let real = try folder("real")
		XCTAssertEqual(symlink(real.path, root.path + "/link"), 0)
		try Data().write(to: root.appendingPathComponent("file"))
		let found = UninstallWorker.inspect(real.path)
		XCTAssertEqual(found?.directory, true)
		XCTAssertEqual(found?.owned, true)
		XCTAssertEqual(UninstallWorker.inspect(root.path + "/link")?.directory, false)
		XCTAssertEqual(UninstallWorker.inspect(root.path + "/file")?.directory, false)
		XCTAssertNil(UninstallWorker.inspect(root.path + "/absent"))
		if getuid() != 0 { XCTAssertEqual(UninstallWorker.inspect("/usr")?.owned, false) }
	}

	// ========================================
	// ===== 1.3) What an erasure removes =====
	// ========================================

	private func erase(_ folders: [String], keychain: Bool = true, remove: ((String) throws -> Void)? = nil) -> [String] {
		do {
			try UninstallDataErasure.erase(folders: folders, home: root.path, inspect: UninstallWorker.inspect,
				remove: remove ?? { try FileManager.default.removeItem(atPath: $0) }, deleteCredentials: { keychain })
			return []
		} catch { return (error as? UninstallDataRemaining)?.paths ?? ["\(error)"] }
	}

	func testAnErasureRemovesTheApplicationsFoldersAndNothingBeside() throws {
		let ours = try folder(".config/" + kAppFolderName.lowercased()), cache = try folder("Library/Caches/" + kAppFolderName)
		let documents = try folder("Documents"), preferences = try folder("Library/Preferences")
		try Data("mine".utf8).write(to: documents.appendingPathComponent("letter"))
		let own = preferences.appendingPathComponent(kErgoptiBundleId + ".plist"), other = preferences.appendingPathComponent("other.plist")
		for file in [own, other] { try Data("x".utf8).write(to: file) }
		for name in ["Caches", "HTTPStorages"] { _ = try folder("Library/\(name)/\(kErgoptiBundleId)") }
		XCTAssertEqual(erase([ours.path, cache.path, root.path + "/never/" + kAppFolderName]), [])
		let left = Set(try FileManager.default.subpathsOfDirectory(atPath: root.path))
		XCTAssertEqual(left, [".config", "Library", "Library/Caches", "Library/HTTPStorages", "Library/Preferences", "Library/Preferences/other.plist",
							  "Documents", "Documents/letter"])
	}

	func testWhatIsNotTheApplicationsIsNamedAndKept() throws {
		let documents = try folder("Documents"), target = try folder("elsewhere")
		let link = root.appendingPathComponent(kAppFolderName)
		XCTAssertEqual(symlink(target.path, link.path), 0)
		let refused = [documents.path, link.path, "/tmp/" + kAppFolderName, documents.path + "/../" + kAppFolderName,
					   root.path + "/" + kAppFolderName + "/", root.path, documents.path + "\0/" + kAppFolderName]
		XCTAssertEqual(erase(refused), refused)
		XCTAssertTrue(FileManager.default.fileExists(atPath: documents.path))
		XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), target.path)
	}

	func testARemovalThatFailsIsNamedAndTheRestStillGoes() throws {
		let first = try folder("a/" + kAppFolderName), second = try folder("b/" + kAppFolderName)
		let cache = try folder("Library/Caches/" + kErgoptiBundleId)
		var asked: [String] = []
		let left = erase([first.path, second.path], keychain: false) {
			asked.append($0)
			if $0 != second.path { throw POSIXError(.EACCES) }
		}
		XCTAssertEqual(left, [first.path, cache.path, kKeychainTokenService])
		XCTAssertEqual(asked, [first.path, second.path, cache.path], "a folder that is not there is not asked for")
	}

	func testAnotherUsersFolderIsNeverRemoved() {
		var asked: [String] = []
		XCTAssertThrowsError(try UninstallDataErasure.erase(folders: ["/home/me/" + kAppFolderName], home: "/home/me", inspect: {
			$0.hasSuffix(kAppFolderName) ? (true, false) : nil
		}, remove: { asked.append($0) }, deleteCredentials: { true }))
		XCTAssertEqual(asked, [])
	}

	func testAFolderIsAdmittedOnlyUnderARealHome() {
		XCTAssertTrue(UninstallDataErasure.admits("/home/me/" + kAppFolderName, home: "/home/me"))
		XCTAssertFalse(UninstallDataErasure.admits("home/me/" + kAppFolderName, home: "home/me"), "a relative home")
		XCTAssertFalse(UninstallDataErasure.admits("/home/me2/" + kAppFolderName, home: "/home/me"))
	}

	func testTheKeychainIsEmptiedOneItemAtATimeAndNotForever() {
		func deletes(_ statuses: [OSStatus], then last: OSStatus) -> (done: Bool, calls: Int) {
			var calls = 0
			let done = UninstallDataErasure.deleteKeychainItems { calls += 1; return calls <= statuses.count ? statuses[calls - 1] : last }
			return (done, calls)
		}
		XCTAssertTrue(deletes([], then: errSecItemNotFound) == (true, 1))
		XCTAssertTrue(deletes([errSecSuccess, errSecSuccess], then: errSecItemNotFound) == (true, 3))
		XCTAssertTrue(deletes([errSecSuccess], then: errSecAuthFailed) == (false, 2))
		XCTAssertTrue(deletes([], then: errSecSuccess) == (false, 256))
	}

	func testTheMessageNamesWhatIsLeftOnlyOnceTheApplicationIsGone() {
		func text(_ error: Error) -> String {
			UninstallWorker.explanation(for: error, refused: "nothing was removed", incomplete: "remove by hand:\n{1}")
		}
		XCTAssertEqual(text(UninstallFailure.guardian), "nothing was removed")
		XCTAssertEqual(text(UninstallDataRemaining(paths: ["/a", "/b c"])), "remove by hand:\n/a\n/b c")
	}

	// =====================================================
	// ===== 1.4) The arguments and the bundle itself =====
	// =====================================================

	func testTheArgumentsAreWhole() {
		func parse(_ arguments: String...) -> [String]? {
			UninstallWorker.parse(arguments: ["launcher"] + arguments).map { [String($0.erase), $0.incomplete] + $0.folders }
		}
		XCTAssertEqual(parse("--uninstall", "title", "text"), ["false", ""])
		XCTAssertNil(parse("--uninstall", "title"))
		XCTAssertNil(parse("--uninstall"))
		XCTAssertNil(parse("--uninstall", "title", "text", "more"))
		XCTAssertNil(parse("--other", "title", "text", "incomplete", "/a"))
		XCTAssertNil(parse("--uninstall-erase-all", "title", "text", "incomplete"))
		XCTAssertEqual(parse("--uninstall-erase-all", "title", "text", "incomplete", "/a"), ["true", "incomplete", "/a"])
		let most = (1...8).map { "/\($0)" }
		XCTAssertEqual(UninstallWorker.parse(arguments: ["l", "--uninstall-erase-all", "t", "x", "i"] + most)?.folders, most)
		XCTAssertNil(UninstallWorker.parse(arguments: ["l", "--uninstall-erase-all", "t", "x", "i"] + most + ["/9"]))
	}

	func testTheBundleIsTheRunningApplicationInEveryRespect() throws {
		let bundle = root.appendingPathComponent(Identifiers.App.bundle)
		let executable = bundle.appendingPathComponent("Contents/MacOS/\(Identifiers.App.name)")
		_ = try folder(Identifiers.App.bundle + "/Contents/MacOS")
		try Data("program".utf8).write(to: executable)
		let identity = try XCTUnwrap(launcherExecutableFileIdentity(at: executable.path))
		let environment = ["ERGOPTI_LAUNCHER_EXECUTABLE": executable.path, "ERGOPTI_LAUNCHER_DEVICE": identity.device,
						   "ERGOPTI_LAUNCHER_INODE": identity.inode]
		func accepts(_ candidate: URL? = nil, identifier: String? = kErgoptiBundleId, saying changes: [String: String] = [:],
					 identity expected: (device: String, inode: String)? = nil, known: Bool = true) -> Bool {
			do {
				try validateUninstallBundle(bundle: candidate ?? bundle, bundleIdentifier: identifier,
					environment: environment.merging(changes) { $1 }, expectedIdentity: known ? expected ?? identity : nil)
				return true
			} catch { return false }
		}
		XCTAssertTrue(accepts())
		XCTAssertFalse(accepts(identifier: "other"))
		XCTAssertFalse(accepts(identifier: nil))
		for (name, value) in [("EXECUTABLE", executable.path + "2"), ("DEVICE", "0"), ("INODE", "0")] {
			XCTAssertFalse(accepts(saying: ["ERGOPTI_LAUNCHER_" + name: value]), name)
		}
		XCTAssertFalse(accepts(known: false))
		// The program was replaced since it started: the driver and the launcher agree on the former one.
		for changed in [(device: "1", inode: identity.inode), (device: identity.device, inode: "1")] {
			XCTAssertFalse(accepts(saying: ["ERGOPTI_LAUNCHER_DEVICE": changed.device, "ERGOPTI_LAUNCHER_INODE": changed.inode], identity: changed))
		}
		// The same program, elsewhere than in an application.
		let plain = root.appendingPathComponent("Plain")
		XCTAssertEqual(rename(bundle.path, plain.path), 0)
		let moved = plain.appendingPathComponent("Contents/MacOS/\(Identifiers.App.name)").path
		XCTAssertFalse(accepts(plain, saying: ["ERGOPTI_LAUNCHER_EXECUTABLE": moved]))
		XCTAssertEqual(rename(plain.path, bundle.path), 0)
		XCTAssertTrue(accepts())
		// Reached through a link above it.
		let link = root.appendingPathComponent("link")
		XCTAssertEqual(symlink(root.path, link.path), 0)
		let through = link.appendingPathComponent(Identifiers.App.bundle)
		let seen = through.appendingPathComponent("Contents/MacOS/\(Identifiers.App.name)").path
		XCTAssertFalse(accepts(through, saying: ["ERGOPTI_LAUNCHER_EXECUTABLE": seen]))
	}
}
