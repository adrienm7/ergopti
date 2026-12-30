// Sources/ErgoptiPlus/UserOwnedLocationRelocation.swift

// ==============================================================================
// MODULE: User-Owned Location Relocation
// DESCRIPTION:
// Moves a packaged app that this account cannot update by itself to the
// account's own Applications folder (~/Applications), so that every update
// installs without an administrator password.
//
// FEATURES & RATIONALE:
// 1. The Sparkle rule, mirrored: Sparkle 2 asks for an administrator through
//    its installer launcher (SPUSystemNeedsAuthorizationAccessForBundlePath)
//    whenever the bundle or its folder is not writable by the user, or the
//    bundle's owner and group cannot be given to a new file, that is, when
//    another account owns it. On a work Mac the app sits in /Applications,
//    owned by root or an administrator account: every update then showed
//    "<app> wants permission to update" to an employee with no
//    administrator rights (field report 2026-12-19).
// 2. One copy that the user owns: the first start from such a place copies the
//    bundle to ~/Applications, removes the download quarantine from the copy
//    (Gatekeeper already accepted the running bundle) and starts the copy. The
//    original stays where it is: removing it would need the same rights.
// 3. The newer copy wins: a start from the protected copy hands over to the
//    ~/Applications copy when it is the same or a newer build, and replaces it
//    (older copy to the Trash, recoverable) when the protected one is newer,
//    for instance after an administrator or Homebrew upgraded /Applications.
// 4. No loop, no foreign bundle: a target that is not this app, or that this
//    account could not update either, leaves the app running where it is with
//    an ERROR line; Sparkle then asks for an administrator as before.
// 5. One app left: the ~/Applications copy moves the /Applications copy it
//    replaced (same or older build) to the Trash when the account can, or
//    names it in the launcher log when only an administrator can remove it.
// ==============================================================================

import AppKit
import Darwin
import Foundation

/// The child environment variable that tells the driver whether this account can update the bundle in place:
/// "1" or "0" (updater/engine/release_installer.lua).
let kBundleUpdatableEnvironment = "ERGOPTI_LAUNCHER_BUNDLE_UPDATABLE"

/// The child environment variable naming, once, a copy the relocation left behind that only an administrator can
/// remove (updater/engine/relocation_leftover.lua shows the notice).
let kLeftoverCopyEnvironment = Identifiers.MacosHost.leftoverCopyEnv

/// The first-start move of a bundle this account cannot update to ~/Applications.
enum UserOwnedLocationRelocation {
	/// What the start does with its own bundle.
	enum Plan: Equatable {
		/// The account can update the bundle where it is: nothing to do.
		case keep
		/// Copy the running bundle to the user's folder, then start the copy.
		case install(from: String, to: String)
		/// The user's folder holds an older copy of this app: it goes to the Trash, then the running bundle is copied.
		case replaceOlder(from: String, to: String)
		/// The user's folder holds the same or a newer copy of this app that the account can update: start it.
		case startExisting(String)
		/// The bundle cannot move; the reason is logged and the app runs where it is.
		case blocked(String)
	}

	/// What one bundle path holds, as seen by the relocation.
	struct BundleRecord: Equatable {
		let identifier: String?
		let version: String?
		/// Whether this account could update the bundle there without an administrator.
		let updatableByUser: Bool
	}

	/// The running app and what its start asks of the system. The defaults are the real ones: only a test names others.
	struct Start {
		let path: String, identifier: String?, version: String?
		var home = NSHomeDirectory(), applications = "/Applications"
		/// What a path holds, or nil when it is free.
		var record: (String) -> BundleRecord? = { UserOwnedLocationRelocation.bundleRecord(at: $0) }
		var trash: (String) throws -> Void = { try FileManager.default.trashItem(at: URL(fileURLWithPath: $0), resultingItemURL: nil) }
		/// Runs one system tool: nil once it succeeded, else why it did not.
		var tool: (String, [String]) -> String? = { UserOwnedLocationRelocation.run($0, $1) }
		/// Ends this process once the other copy is open in its place.
		var open: @MainActor (String) -> Bool = { CopyHandover.exitAndOpen($0) }
		var defaults = UserDefaults.standard
		var log: (String) -> Void = { LauncherLog.write($0) }

		init(path: String, identifier: String?, version: String?) { self.path = path; self.identifier = identifier; self.version = version }
		init(bundle: Bundle) {
			self.init(path: bundle.bundlePath, identifier: bundle.bundleIdentifier, version: bundle.infoDictionary?["CFBundleVersion"] as? String)
		}
	}

	/// The relocation target: the app's bundle name in ~/Applications.
	/// - Parameter home: The account's home folder.
	/// - Returns: Absolute path of the target bundle.
	static func targetPath(home: String) -> String {
		URL(fileURLWithPath: home).appendingPathComponent("Applications")
			.appendingPathComponent(Identifiers.App.bundle).path
	}

	/// Decides the relocation from the running bundle and what the target holds.
	/// - Parameters:
	///   - bundlePath: Absolute path of the running .app.
	///   - bundleIdentifier: The running bundle's identifier.
	///   - bundleVersion: The running bundle's CFBundleVersion.
	///   - updatableByUser: Whether this account can update the running bundle without an administrator.
	///   - home: The account's home folder.
	///   - existing: What a path holds, or nil when it is free (injectable for tests).
	/// - Returns: The plan.
	static func plan(bundlePath: String, bundleIdentifier: String?, bundleVersion: String?,
		updatableByUser: Bool, home: String, existing: (String) -> BundleRecord?) -> Plan {
		guard bundleIdentifier == kErgoptiBundleId, !updatableByUser else { return .keep }
		let target = targetPath(home: home)
		let running = URL(fileURLWithPath: bundlePath).standardizedFileURL.path
		if running == URL(fileURLWithPath: target).standardizedFileURL.path {
			return .blocked("\(target) is the running bundle and this account cannot update it")
		}
		guard let held = existing(target) else { return .install(from: bundlePath, to: target) }
		guard held.identifier == kErgoptiBundleId else {
			return .blocked("\(target) already exists and is not a copy of this app")
		}
		guard held.updatableByUser else {
			return .blocked("\(target) is a copy of this app that this account cannot update either")
		}
		if let mine = bundleVersion, let theirs = held.version,
			mine.compare(theirs, options: .numeric) == .orderedDescending {
			return .replaceOlder(from: bundlePath, to: target)
		}
		return .startExisting(target)
	}

	/// The protected copy a relocation left behind (field report 2026-12-20: Spotlight showed two apps, one in
	/// /Applications and one in ~/Applications). It is /Applications' copy of this app that this account cannot
	/// update, at the same or an older build, seen from the ~/Applications copy; a newer one is an upgrade the
	/// next start from there takes over.
	/// - Parameters:
	///   - bundlePath: Absolute path of the running .app.
	///   - bundleVersion: The running bundle's CFBundleVersion.
	///   - home: The account's home folder.
	///   - applications: The folder every account shares.
	///   - existing: What a path holds, or nil when it is free (injectable for tests).
	/// - Returns: The leftover's path, or nil when there is none.
	static func leftoverPath(bundlePath: String, bundleVersion: String?, home: String, applications: String = "/Applications",
		existing: (String) -> BundleRecord?) -> String? {
		let running = URL(fileURLWithPath: bundlePath).standardizedFileURL.path
		guard running == URL(fileURLWithPath: targetPath(home: home)).standardizedFileURL.path else { return nil }
		let protected = applications + "/" + Identifiers.App.bundle
		// Only a copy this account cannot update is one the relocation replaced; another is the user's own choice.
		guard let held = existing(protected), held.identifier == kErgoptiBundleId, !held.updatableByUser,
			let mine = bundleVersion, let theirs = held.version,
			theirs.compare(mine, options: .numeric) != .orderedDescending else { return nil }
		return protected
	}

	/// Moves the leftover to the Trash when this account can (it may write the copy and its folder), so one app
	/// remains; otherwise names it in the launcher log, since removing it needs an administrator.
	/// - Parameter start: The running app.
	static func retireLeftover(_ start: Start) {
		guard let leftover = leftoverPath(bundlePath: start.path, bundleVersion: start.version, home: start.home,
			applications: start.applications, existing: start.record) else { return }
		let parent = URL(fileURLWithPath: leftover).deletingLastPathComponent().path
		guard access(leftover, W_OK) == 0, access(parent, W_OK) == 0 else {
			start.log("WARNING: user-owned relocation left \(leftover) behind, an older or same copy of this app; "
				+ "this account cannot remove it, an administrator can delete it")
			announceOnce(leftover, start)
			return
		}
		do {
			try start.trash(leftover)
			start.log("user-owned relocation: moved the copy left in \(leftover) to the Trash")
		} catch {
			start.log("ERROR: user-owned relocation could not move the copy left in \(leftover) to the Trash: "
				+ error.localizedDescription)
		}
	}

	/// The leftover the driver tells the user about at this start, or nil (main.swift exports it).
	static private(set) var leftoverToAnnounce: String?
	/// The UserDefaults key of the leftover already announced, as `<path>@<build>`.
	static let announcedLeftoverKey = "UserOwnedLocationRelocation.announcedLeftover"

	/// Whether a leftover needs its notice: once per path and build, so a later relocation's copy is told again.
	/// - Parameters:
	///   - marker: The leftover as `<path>@<build>`.
	///   - announced: The marker of the leftover last announced.
	/// - Returns: True when the notice was not shown for this marker.
	static func needsAnnouncement(_ marker: String, announced: String?) -> Bool { marker != announced }

	/// Marks the leftover for the driver's one notice.
	/// - Parameters:
	///   - leftover: The leftover's path.
	///   - start: The running app.
	private static func announceOnce(_ leftover: String, _ start: Start) {
		let defaults = start.defaults, build = start.record(leftover)?.version ?? "unknown"
		let marker = leftover + "@" + build
		guard needsAnnouncement(marker, announced: defaults.string(forKey: announcedLeftoverKey)) else { return }
		defaults.set(marker, forKey: announcedLeftoverKey)
		leftoverToAnnounce = leftover
	}

	/// Whether this account can update a bundle in place without an administrator: Sparkle 2's rule
	/// (writable bundle and folder, and the bundle's owner and group are ones a new file can be given).
	/// - Parameters:
	///   - path: Absolute path of the bundle.
	///   - uid: The account's user id.
	///   - groups: The groups the account belongs to.
	/// - Returns: False when Sparkle would ask for an administrator.
	static func updatableByUser(_ path: String, uid: uid_t = getuid(), groups: Set<gid_t> = accountGroups()) -> Bool {
		let parent = URL(fileURLWithPath: path).deletingLastPathComponent().path
		guard access(path, W_OK) == 0, access(parent, W_OK) == 0 else { return false }
		var attributes = stat()
		guard stat(path, &attributes) == 0 else { return false }
		return ownershipAllowsUpdate(owner: attributes.st_uid, group: attributes.st_gid, uid: uid, groups: groups)
	}

	/// Whether a file owned by `owner:group` can be recreated with that ownership by a non-root account.
	/// - Parameters:
	///   - owner: The bundle's owner.
	///   - group: The bundle's group.
	///   - uid: The account's user id.
	///   - groups: The groups the account belongs to.
	/// - Returns: True when chown to that owner and group would succeed.
	static func ownershipAllowsUpdate(owner: uid_t, group: gid_t, uid: uid_t, groups: Set<gid_t>) -> Bool {
		uid == 0 || (owner == uid && groups.contains(group))
	}

	/// The account's primary and supplementary groups.
	static func accountGroups() -> Set<gid_t> {
		var result: Set<gid_t> = [getgid(), getegid()]
		let count = getgroups(0, nil)
		if count > 0 {
			var list = [gid_t](repeating: 0, count: Int(count))
			let read = getgroups(count, &list)
			if read > 0 { result.formUnion(list.prefix(Int(read))) }
		}
		return result
	}

	/// Reads what a path holds: nil when nothing is there.
	/// - Parameter path: Absolute path.
	/// - Returns: The record.
	static func bundleRecord(at path: String) -> BundleRecord? {
		var attributes = stat()
		if lstat(path, &attributes) != 0 && errno == ENOENT { return nil }
		let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist")
		return BundleRecord(identifier: info?["CFBundleIdentifier"] as? String,
			version: info?["CFBundleVersion"] as? String, updatableByUser: updatableByUser(path))
	}

	/// Moves the running bundle to ~/Applications when this account cannot update it where it is.
	/// Ends this process when the user-owned copy opens in its place (CopyHandover); returns false otherwise.
	/// - Parameter start: The running app.
	@MainActor
	static func relocateIfNeeded(_ start: Start = Start(bundle: .main)) -> Bool {
		let path = start.path
		let decision = plan(bundlePath: path, bundleIdentifier: start.identifier, bundleVersion: start.version,
			updatableByUser: updatableByUser(path), home: start.home, existing: start.record)
		switch decision {
		case .keep:
			retireLeftover(start)
			return false
		case let .blocked(reason):
			start.log("ERROR: user-owned relocation failed: \(reason); updates of \(path) need an administrator")
			return false
		case let .startExisting(target):
			start.log("user-owned relocation: \(path) needs an administrator to update; starting \(target)")
			return start.open(target)
		case let .replaceOlder(from, to):
			start.log("user-owned relocation: an older copy holds \(to); moving it to the Trash")
			do {
				try start.trash(to)
			} catch {
				start.log("ERROR: user-owned relocation failed: the older copy \(to) could not be moved to "
					+ "the Trash: \(error.localizedDescription); updates of \(from) need an administrator")
				return false
			}
			return install(from: from, to: to, start)
		case let .install(from, to):
			return install(from: from, to: to, start)
		}
	}

	@MainActor
	private static func install(from: String, to: String, _ start: Start) -> Bool {
		start.log("user-owned relocation started: \(from) -> \(to)")
		if let failure = copyBundle(from: from, to: to, tool: start.tool) {
			start.log("ERROR: user-owned relocation failed: \(failure); updates of \(from) need an administrator")
			return false
		}
		start.log("user-owned relocation succeeded: starting \(to)")
		return start.open(to)
	}

	/// Copies the bundle into a staging name beside the target, clears its quarantine and renames it into place
	/// without replacing anything, so a half-written copy never holds the target name.
	/// - Parameters:
	///   - from: The running bundle.
	///   - to: The target bundle path.
	///   - tool: Runs one system tool, nil once it succeeded.
	/// - Returns: nil on success, else the failure text.
	static func copyBundle(from: String, to: String, tool: (String, [String]) -> String? = { run($0, $1) }) -> String? {
		let folder = URL(fileURLWithPath: to).deletingLastPathComponent()
		do {
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		} catch {
			return "\(folder.path) could not be created: \(error.localizedDescription)"
		}
		let staging = folder.appendingPathComponent(".\(Identifiers.App.bundle).relocating-\(UUID().uuidString)").path
		defer { try? FileManager.default.removeItem(atPath: staging) }
		if let failure = tool("/usr/bin/ditto", [from, staging]) { return "copying the bundle failed: \(failure)" }
		if let failure = tool("/usr/bin/xattr", ["-dr", Identifiers.MacosHost.quarantineAttribute, staging]) {
			return "clearing the quarantine of the copy failed: \(failure)"
		}
		if renamex_np(staging, to, UInt32(RENAME_EXCL)) != 0 {
			return "moving the copy to \(to) failed: \(String(cString: strerror(errno)))"
		}
		return nil
	}

	/// Runs one system tool and waits for it.
	/// - Parameters:
	///   - tool: Absolute path of the tool.
	///   - arguments: Its arguments.
	/// - Returns: nil on exit status 0, else the failure text.
	static func run(_ tool: String, _ arguments: [String]) -> String? {
		let process = Process()
		process.executableURL = URL(fileURLWithPath: tool)
		process.arguments = arguments
		process.standardOutput = FileHandle.nullDevice
		process.standardError = FileHandle.nullDevice
		do {
			try process.run()
		} catch {
			return "\(tool) could not start: \(error.localizedDescription)"
		}
		process.waitUntilExit()
		return process.terminationStatus == 0 ? nil : "\(tool) exited with status \(process.terminationStatus)"
	}
}
