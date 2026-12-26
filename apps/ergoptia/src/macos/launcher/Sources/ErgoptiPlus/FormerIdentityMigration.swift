// Sources/ErgoptiPlus/FormerIdentityMigration.swift

// ==============================================================================
// MODULE: Former Identity Migration
// DESCRIPTION:
// Moves an install of the builds before the Ergoptia rename (v1.1.x, with the
// former bundle name and identifiers of macos_former) to the new identity on its
// first start.
//
// FEATURES & RATIONALE:
// 1. Bundle rename: Sparkle installs an update over the host's own path, so a
//    1.1.x copy updated by Sparkle keeps the former bundle file name with the
//    new bundle id inside. The first start renames that bundle to Ergoptia.app
//    in place (rename without replacing) and starts the renamed copy, so only
//    one bundle stays in its folder. A copy of this app already holding the new
//    name (an earlier download or test install) is not a reason to stay on the
//    former name: the older of the two goes to the Trash, recoverable, and the
//    newer one runs under the new name. Sparkle cannot do this itself: the copy
//    that installs the update is the former build's own Sparkle, which always
//    writes over the host's path.
// 2. Preferences: a new bundle id is a new preferences domain. The launcher's
//    and the embedded Hammerspoon's former domains are copied once, key by key,
//    into the new ones without replacing a key already set there, so the
//    hs.settings state (update channel, menu choices) survives the rename.
// 3. One notice: the copy leaves a one-time flag for the Lua runtime, which
//    explains that macOS asks for its permissions again (TCC grants follow the
//    designated requirement, whose identifier changed).
// 4. A visible refusal: a rename that cannot happen (a translocated copy, a
//    folder this account cannot write, a foreign app under the new name)
//    leaves its reason for the Lua runtime, which tells the user how to finish
//    it, instead of a launcher log line nobody reads.
// ==============================================================================

import AppKit
import Darwin
import Foundation

/// The first-start moves from the former identity to the Ergoptia one.
enum FormerIdentityMigration {
	/// What the first start does with its own bundle.
	enum BundlePlan: Equatable {
		/// Not a former bundle name, or not this build's identity: nothing to do.
		case keep
		/// Rename the running bundle to the new name in the same folder.
		case rename(from: String, to: String)
		/// The new name holds an older copy of this app: it goes to the Trash, then the running bundle is renamed.
		case replaceOlder(from: String, to: String)
		/// The new name holds a newer copy of this app: the running former-name copy goes to the Trash and the
		/// newer one is started.
		case startNewer(retire: String, start: String)
		/// A former bundle name that cannot be renamed; the reason is logged.
		case blocked(String)
	}

	/// The hs.settings key (embedded Hammerspoon domain) that asks the Lua runtime for the one-time notice: the
	/// logical key of the shared identifiers in the runtime's Storage namespace (core/fs/adapters/storage.lua
	/// PHYSICAL_PREFIX), which the Lua side reads through its Storage owner.
	static let noticeSettingKey = "ergopti." + Identifiers.MacosNotifications.formerIdentityNoticeSetting
	/// The hs.settings key (embedded Hammerspoon domain) holding why the bundle kept its former name, read once by
	/// the Lua runtime's notice (onboarding/engine/former_identity_notice.lua).
	static let renameFailureSettingKey = "ergopti." + Identifiers.MacosNotifications.formerBundleRenameFailureSetting
	/// The launcher domain key recording that the former preferences were copied, so the copy runs once.
	static let migratedKey = "ergopti_former_identity_migrated"
	/// Keys never copied: the launcher writes them itself for the bundle that runs now.
	static let launcherOwnedKeys: Set<String> = [kHammerspoonConfigKey]

	/// The preferences of the current user, on every computer.
	struct Preferences {
		var keys: (_ domain: String) -> [String] = { domain in
			CFPreferencesCopyKeyList(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? []
		}
		var value: (_ key: String, _ domain: String) -> CFTypeRef? = { key, domain in
			CFPreferencesCopyValue(key as CFString, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
		}
		var set: (_ key: String, _ value: CFTypeRef, _ domain: String) -> Void = { key, value, domain in
			CFPreferencesSetValue(key as CFString, value, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
		}
		var synchronize: (_ domain: String) -> Void = { domain in
			CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
		}
		/// Sets one value and keeps it.
		func write(_ key: String, _ value: CFTypeRef, _ domain: String) { set(key, value, domain); synchronize(domain) }
	}

	/// What the migration asks of the system. The defaults are a real Mac.
	struct System {
		var preferences = Preferences()
		/// Runs a program without its output and answers its status.
		var run: (_ program: String, _ arguments: [String]) throws -> Int32 = { program, arguments in
			let process = Process()
			process.executableURL = URL(fileURLWithPath: program)
			process.arguments = arguments
			process.standardOutput = FileHandle.nullDevice
			process.standardError = FileHandle.nullDevice
			try process.run()
			process.waitUntilExit()
			return process.terminationStatus
		}
		var trash: (_ path: String) -> String? = { trashBundle($0) }
		/// Opens another copy in place of this process, which ends: on a real Mac this never returns.
		var open: (_ path: String) -> Void = { CopyHandover.exitAndOpen($0) }
	}

	/// What one bundle path holds, read without following a final symlink.
	struct BundleRecord: Equatable {
		let identifier: String?
		let version: String?
	}

	/// Decides the bundle rename from the running bundle's path and identifier.
	/// - Parameters:
	///   - bundlePath: Absolute path of the running .app.
	///   - bundleIdentifier: The running bundle's identifier.
	///   - bundleVersion: The running bundle's CFBundleVersion.
	///   - existing: What the new path already holds, or nil when it is free (injectable for tests).
	/// - Returns: The plan.
	static func bundlePlan(bundlePath: String, bundleIdentifier: String?, bundleVersion: String?,
		existing: (String) -> BundleRecord?) -> BundlePlan {
		let url = URL(fileURLWithPath: bundlePath)
		guard url.lastPathComponent == Identifiers.MacosFormer.bundle, bundleIdentifier == kErgoptiBundleId else {
			return .keep
		}
		// Gatekeeper's translocated copy is a read-only mount: renaming it would rename nothing the user sees.
		if bundlePath.contains("/AppTranslocation/") { return .blocked("the app runs from a translocated copy") }
		let target = url.deletingLastPathComponent().appendingPathComponent(Identifiers.App.bundle).path
		guard let held = existing(target) else { return .rename(from: bundlePath, to: target) }
		let ours: Set<String> = [kErgoptiBundleId, Identifiers.MacosFormer.launcherBundleId]
		guard let identifier = held.identifier, ours.contains(identifier) else {
			return .blocked("\(target) already exists and is not a copy of this app")
		}
		if let theirs = held.version, let mine = bundleVersion,
			theirs.compare(mine, options: .numeric) == .orderedDescending {
			return .startNewer(retire: bundlePath, start: target)
		}
		return .replaceOlder(from: bundlePath, to: target)
	}

	/// Reads what a path holds: nil when nothing is there, else the bundle's identifier and version (nil fields
	/// for anything that is not a readable bundle).
	/// - Parameter path: Absolute path.
	/// - Returns: The record.
	static func bundleRecord(at path: String) -> BundleRecord? {
		var attributes = stat()
		if lstat(path, &attributes) != 0 && errno == ENOENT { return nil }
		let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist")
		return BundleRecord(identifier: info?["CFBundleIdentifier"] as? String,
			version: info?["CFBundleVersion"] as? String)
	}

	/// Leaves why the bundle kept its former name for the Lua runtime's notice.
	/// - Parameters:
	///   - reason: English detail, logged and shown inside the localized notice.
	///   - preferences: The user's preferences.
	static func recordRenameFailure(_ reason: String, in preferences: Preferences = Preferences()) {
		preferences.write(renameFailureSettingKey, reason as CFString, kEmbeddedHammerspoonBundleId)
	}

	/// Moves one bundle to the Trash, where the user can still recover it.
	/// - Parameter path: The bundle.
	/// - Returns: nil on success, else the failure text.
	static func trashBundle(_ path: String) -> String? {
		do {
			try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
			return nil
		} catch {
			return error.localizedDescription
		}
	}

	/// Renames the bundle without ever replacing an existing target.
	/// - Parameters:
	///   - from: The running bundle.
	///   - to: The new bundle path, in the same folder.
	/// - Returns: nil on success, else the errno text.
	static func renameBundle(from: String, to: String) -> String? {
		if renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 { return nil }
		return String(cString: strerror(errno))
	}

	/// Copies every key of a former preferences domain the new domain does not hold yet.
	/// - Parameters:
	///   - former: The former domain (bundle id).
	///   - current: The new domain.
	///   - skipping: Keys never copied.
	///   - preferences: The user's preferences.
	/// - Returns: The number of keys copied.
	@discardableResult
	static func copyPreferences(from former: String, to current: String, skipping: Set<String> = [],
		in preferences: Preferences = Preferences()) -> Int {
		let keys = preferences.keys(former)
		guard !keys.isEmpty else { return 0 }
		var copied = 0
		for key in keys where !skipping.contains(key) {
			guard preferences.value(key, current) == nil, let value = preferences.value(key, former) else { continue }
			preferences.set(key, value, current)
			copied += 1
		}
		preferences.synchronize(current)
		return copied
	}

	/// Copies the former preferences once and leaves the notice flag for the Lua runtime.
	/// Runs only in the sole launcher, before the embedded runtime starts.
	/// - Parameter system: The system's answers.
	static func migratePreferencesOnce(in system: System = System()) {
		let preferences = system.preferences, done = true as CFBoolean
		guard preferences.value(migratedKey, kErgoptiBundleId) == nil else { return }
		guard [Identifiers.MacosFormer.launcherBundleId, Identifiers.MacosFormer.hammerspoonBundleId].contains(where: { !preferences.keys($0).isEmpty }) else {
			preferences.write(migratedKey, done, kErgoptiBundleId)
			return
		}
		LauncherLog.write("former identity migration started: copying the former preferences")
		retireGuardian(label: Identifiers.MacosFormer.remapGuardianLabel, in: system)
		let launcherCopied = copyPreferences(from: Identifiers.MacosFormer.launcherBundleId, to: kErgoptiBundleId, in: preferences)
		let runtimeCopied = copyPreferences(from: Identifiers.MacosFormer.hammerspoonBundleId, to: kEmbeddedHammerspoonBundleId,
			skipping: launcherOwnedKeys, in: preferences)
		preferences.write(noticeSettingKey, done, kEmbeddedHammerspoonBundleId)
		preferences.write(migratedKey, done, kErgoptiBundleId)
		LauncherLog.write("former identity migration succeeded: \(launcherCopied) launcher and \(runtimeCopied) runtime preferences copied")
	}

	/// The launcher domain key recording that the 16.3.0-ergopti.8 dev builds' guardian label was retired.
	static let interimGuardianRetiredKey = "ergopti_interim_guardian_retired"

	/// Boots out, once, the remap guardian the dev builds before the runtime took the application's namespace
	/// registered under its interim label: its job still names this bundle's executable, so it would run
	/// a second guardian beside the current one.
	/// - Parameter system: The system's answers.
	static func retireInterimGuardianOnce(in system: System = System()) {
		guard system.preferences.value(interimGuardianRetiredKey, kErgoptiBundleId) == nil else { return }
		retireGuardian(label: Identifiers.MacosFormer.interimRemapGuardianLabel, in: system)
		system.preferences.write(interimGuardianRetiredKey, true as CFBoolean, kErgoptiBundleId)
	}

	/// Boots out a remap guardian agent registered under a former label, which would otherwise keep pointing at a
	/// bundle path that no longer holds it. A label that is not loaded is skipped.
	private static func retireGuardian(label: String, in system: System) {
		let target = "gui/\(getuid())/\(label)"
		do {
			let status = try system.run("/bin/launchctl", ["bootout", target])
			LauncherLog.write("former remap guardian \(target): bootout status \(status)")
		} catch {
			LauncherLog.write("former remap guardian \(target) could not be booted out: \(error.localizedDescription)")
		}
	}

	/// Renames a former bundle, or finds a newer copy, and ends this process so that copy opens in its place
	/// (CopyHandover). Returns false when it keeps running from where it is.
	/// - Parameters:
	///   - bundle: The running bundle.
	///   - system: The system's answers.
	@MainActor
	static func renameAndRelaunchIfNeeded(bundle: Bundle = .main, in system: System = System()) -> Bool {
		start(bundlePlan(bundlePath: bundle.bundlePath, bundleIdentifier: bundle.bundleIdentifier,
			bundleVersion: bundle.infoDictionary?["CFBundleVersion"] as? String, existing: bundleRecord(at:)),
			from: bundle.bundlePath, in: system)
	}

	/// Carries a plan out. Returns true once another copy opens in this one's place.
	/// - Parameters:
	///   - plan: The plan.
	///   - path: The running bundle.
	///   - system: The system's answers.
	@MainActor
	static func start(_ plan: BundlePlan, from path: String, in system: System) -> Bool {
		switch plan {
		case .keep:
			return false
		case let .blocked(reason):
			return keepFormerName(path, reason: reason, in: system)
		case let .replaceOlder(from, to):
			LauncherLog.write("former bundle rename: an older copy holds \(to); moving it to the Trash")
			if let failure = system.trash(to) {
				return keepFormerName(from, reason: "the older copy \(to) could not be moved to the Trash: \(failure)", in: system)
			}
			return rename(from: from, to: to, in: system)
		case let .startNewer(retire, start):
			LauncherLog.write("former bundle rename: a newer copy holds \(start); retiring \(retire) and starting it")
			if let failure = system.trash(retire) {
				return keepFormerName(retire, reason: "\(retire) could not be moved to the Trash: \(failure)", in: system)
			}
			system.open(start)
			return true
		case let .rename(from, to):
			return rename(from: from, to: to, in: system)
		}
	}

	@MainActor
	private static func rename(from: String, to: String, in system: System) -> Bool {
		LauncherLog.write("former bundle rename started: \(from) -> \(to)")
		if let failure = renameBundle(from: from, to: to) {
			return keepFormerName(from, reason: "the rename to \(to) failed: \(failure)", in: system)
		}
		LauncherLog.write("former bundle rename succeeded: starting \(to)")
		system.open(to)
		return true
	}

	/// Logs and records a rename that cannot happen; the app keeps running under its former name.
	private static func keepFormerName(_ path: String, reason: String, in system: System) -> Bool {
		LauncherLog.write("former bundle rename failed: \(reason); the app keeps running from \(path)")
		recordRenameFailure(reason, in: system.preferences)
		return false
	}
}
