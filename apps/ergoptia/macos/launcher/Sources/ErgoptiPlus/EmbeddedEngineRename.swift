// Sources/ErgoptiPlus/EmbeddedEngineRename.swift

// ==============================================================================
// MODULE: Embedded Engine Rename
// DESCRIPTION:
// Leaves the Lua runtime a one-time notice when the embedded engine's folder
// (identifiers.json app.engine_bundle) differs from the one the previous start
// ran, so an update that renames the engine tells why macOS may ask again.
//
// FEATURES & RATIONALE:
// 1. One record: the launcher domain keeps the engine folder each start ran. A
//    start without a record (a fresh install, or a build before the record)
//    only writes it: nothing proves a rename happened.
// 2. One notice: a different record means an update renamed the engine. macOS
//    lists its privacy grants under the name it knew, so the runtime explains
//    once and opens the permissions assistant
//    (onboarding/engine/former_identity_notice.lua run_engine_rename). The
//    bundle identifier does not change, so the grants themselves can survive.
// 3. A refused write keeps the old record, so the next start tries again
//    instead of losing the notice.
// ==============================================================================

import Foundation

/// The start-time check of a renamed embedded engine.
enum EmbeddedEngineRename {
	/// The launcher-domain key holding the engine folder the previous start ran.
	static let recordedBundleKey = "ergopti_embedded_engine_bundle"
	/// The hs.settings key (embedded runtime domain) asking the Lua runtime for the notice: the shared logical key in
	/// the runtime's Storage namespace (core/fs/adapters/storage.lua PHYSICAL_PREFIX).
	static let noticeSettingKey = "ergopti." + Identifiers.MacosNotifications.engineRenameNoticeSetting

	/// Whether this start must leave the notice.
	/// - Parameters:
	///   - recorded: The engine folder the previous start recorded, nil when none did.
	///   - current: The engine folder this build ships.
	/// - Returns: True only for a recorded folder other than the current one.
	static func needsNotice(recorded: String?, current: String) -> Bool {
		guard let recorded else { return false }
		return recorded != current
	}

	/// Records this start's engine folder and leaves the notice when it changed.
	/// Runs only in the sole launcher, before the embedded runtime starts.
	/// - Parameter current: The engine folder this build ships.
	static func recordAndNotify(current: String = Identifiers.App.engineBundle) {
		let user = kCFPreferencesCurrentUser, host = kCFPreferencesAnyHost
		let launcher = kErgoptiBundleId as CFString
		let runtime = kEmbeddedHammerspoonBundleId as CFString
		let recorded = CFPreferencesCopyValue(recordedBundleKey as CFString, launcher, user, host) as? String
		if recorded == current { return }
		if let recorded, needsNotice(recorded: recorded, current: current) {
			CFPreferencesSetValue(noticeSettingKey as CFString, true as CFBoolean, runtime, user, host)
			guard CFPreferencesSynchronize(runtime, user, host) else {
				LauncherLog.write("ERROR: the embedded engine rename notice could not be saved; the next start retries")
				return
			}
			LauncherLog.write("embedded engine renamed from \(recorded) to \(current): the runtime explains its permissions once")
		}
		CFPreferencesSetValue(recordedBundleKey as CFString, current as CFString, launcher, user, host)
		if !CFPreferencesSynchronize(launcher, user, host) {
			LauncherLog.write("ERROR: the embedded engine folder could not be recorded; the next start checks again")
		}
	}
}
