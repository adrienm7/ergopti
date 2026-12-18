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
	/// - Parameter reason: English detail, logged and shown inside the localized notice.
	static func recordRenameFailure(_ reason: String) {
		let user = kCFPreferencesCurrentUser, host = kCFPreferencesAnyHost
		CFPreferencesSetValue(renameFailureSettingKey as CFString, reason as CFString,
			kEmbeddedHammerspoonBundleId as CFString, user, host)
		CFPreferencesSynchronize(kEmbeddedHammerspoonBundleId as CFString, user, host)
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
	/// - Returns: The number of keys copied.
	@discardableResult
	static func copyPreferences(from former: String, to current: String, skipping: Set<String> = []) -> Int {
		let user = kCFPreferencesCurrentUser, host = kCFPreferencesAnyHost
		guard let keys = CFPreferencesCopyKeyList(former as CFString, user, host) as? [String], !keys.isEmpty else {
			return 0
		}
		var copied = 0
		for key in keys where !skipping.contains(key) {
			guard CFPreferencesCopyValue(key as CFString, current as CFString, user, host) == nil,
				let value = CFPreferencesCopyValue(key as CFString, former as CFString, user, host) else { continue }
			CFPreferencesSetValue(key as CFString, value, current as CFString, user, host)
			copied += 1
		}
		CFPreferencesSynchronize(current as CFString, user, host)
		return copied
	}

	/// True when the former launcher or Hammerspoon domain holds any preference.
	static func formerPreferencesPresent() -> Bool {
		let user = kCFPreferencesCurrentUser, host = kCFPreferencesAnyHost
		for domain in [Identifiers.MacosFormer.launcherBundleId, Identifiers.MacosFormer.hammerspoonBundleId] {
			if let keys = CFPreferencesCopyKeyList(domain as CFString, user, host) as? [String], !keys.isEmpty {
				return true
			}
		}
		return false
	}

	/// Copies the former preferences once and leaves the notice flag for the Lua runtime.
	/// Runs only in the sole launcher, before the embedded runtime starts.
	static func migratePreferencesOnce() {
		let user = kCFPreferencesCurrentUser, host = kCFPreferencesAnyHost
		let launcher = kErgoptiBundleId as CFString
		guard CFPreferencesCopyValue(migratedKey as CFString, launcher, user, host) == nil else { return }
		guard formerPreferencesPresent() else {
			CFPreferencesSetValue(migratedKey as CFString, true as CFBoolean, launcher, user, host)
			CFPreferencesSynchronize(launcher, user, host)
			return
		}
		LauncherLog.write("former identity migration started: copying the former preferences")
		retireFormerGuardian()
		let launcherCopied = copyPreferences(from: Identifiers.MacosFormer.launcherBundleId, to: kErgoptiBundleId)
		let runtimeCopied = copyPreferences(
			from: Identifiers.MacosFormer.hammerspoonBundleId, to: kEmbeddedHammerspoonBundleId,
			skipping: launcherOwnedKeys)
		CFPreferencesSetValue(noticeSettingKey as CFString, true as CFBoolean,
			kEmbeddedHammerspoonBundleId as CFString, user, host)
		CFPreferencesSynchronize(kEmbeddedHammerspoonBundleId as CFString, user, host)
		CFPreferencesSetValue(migratedKey as CFString, true as CFBoolean, launcher, user, host)
		CFPreferencesSynchronize(launcher, user, host)
		LauncherLog.write("former identity migration succeeded: \(launcherCopied) launcher and \(runtimeCopied) runtime preferences copied")
	}

	/// Boots out the remap guardian agent the former bundle registered under its former label, which would
	/// otherwise keep pointing at a bundle path that no longer holds it. A label that is not loaded is skipped.
	static func retireFormerGuardian() {
		retireGuardian(label: Identifiers.MacosFormer.remapGuardianLabel)
	}

	/// The launcher domain key recording that the 16.3.0-ergopti.8 dev builds' guardian label was retired.
	static let interimGuardianRetiredKey = "ergopti_interim_guardian_retired"

	/// Boots out, once, the remap guardian the dev builds before the runtime took the application's namespace
	/// registered under its interim label: its job still names this bundle's executable, so it would run
	/// a second guardian beside the current one.
	static func retireInterimGuardianOnce() {
		let user = kCFPreferencesCurrentUser, host = kCFPreferencesAnyHost, launcher = kErgoptiBundleId as CFString
		guard CFPreferencesCopyValue(interimGuardianRetiredKey as CFString, launcher, user, host) == nil else { return }
		retireGuardian(label: Identifiers.MacosFormer.interimRemapGuardianLabel)
		CFPreferencesSetValue(interimGuardianRetiredKey as CFString, true as CFBoolean, launcher, user, host)
		CFPreferencesSynchronize(launcher, user, host)
	}

	private static func retireGuardian(label: String) {
		let target = "gui/\(getuid())/\(label)"
		let process = Process()
		process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
		process.arguments = ["bootout", target]
		process.standardOutput = FileHandle.nullDevice
		process.standardError = FileHandle.nullDevice
		do {
			try process.run()
			process.waitUntilExit()
			LauncherLog.write("former remap guardian \(target): bootout status \(process.terminationStatus)")
		} catch {
			LauncherLog.write("former remap guardian \(target) could not be booted out: \(error.localizedDescription)")
		}
	}

	/// Renames a former bundle and starts the renamed copy. Returns true when this process must exit because the
	/// renamed (or newer) copy was asked to start; false when it keeps running from where it is.
	/// - Parameter bundle: The running bundle.
	@MainActor
	static func renameAndRelaunchIfNeeded(bundle: Bundle = .main) -> Bool {
		let plan = bundlePlan(bundlePath: bundle.bundlePath, bundleIdentifier: bundle.bundleIdentifier,
			bundleVersion: bundle.infoDictionary?["CFBundleVersion"] as? String, existing: bundleRecord(at:))
		switch plan {
		case .keep:
			return false
		case let .blocked(reason):
			return keepFormerName(bundle.bundlePath, reason: reason)
		case let .replaceOlder(from, to):
			LauncherLog.write("former bundle rename: an older copy holds \(to); moving it to the Trash")
			if let failure = trashBundle(to) {
				return keepFormerName(from, reason: "the older copy \(to) could not be moved to the Trash: \(failure)")
			}
			return rename(from: from, to: to)
		case let .startNewer(retire, start):
			LauncherLog.write("former bundle rename: a newer copy holds \(start); retiring \(retire) and starting it")
			if let failure = trashBundle(retire) {
				return keepFormerName(retire, reason: "\(retire) could not be moved to the Trash: \(failure)")
			}
			return startCopy(start)
		case let .rename(from, to):
			return rename(from: from, to: to)
		}
	}

	@MainActor
	private static func rename(from: String, to: String) -> Bool {
		LauncherLog.write("former bundle rename started: \(from) -> \(to)")
		if let failure = renameBundle(from: from, to: to) {
			return keepFormerName(from, reason: "the rename to \(to) failed: \(failure)")
		}
		LauncherLog.write("former bundle rename succeeded: starting \(to)")
		return startCopy(to)
	}

	/// Logs and records a rename that cannot happen; the app keeps running under its former name.
	private static func keepFormerName(_ path: String, reason: String) -> Bool {
		LauncherLog.write("former bundle rename failed: \(reason); the app keeps running from \(path)")
		recordRenameFailure(reason)
		return false
	}

	@MainActor
	private static func startCopy(_ path: String) -> Bool {
		let configuration = NSWorkspace.OpenConfiguration()
		configuration.createsNewApplicationInstance = true
		NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: configuration) { _, error in
			if let error { LauncherLog.write("the renamed app could not be started: \(error.localizedDescription)") }
			Darwin.exit(error == nil ? 0 : 1)
		}
		return true
	}
}
