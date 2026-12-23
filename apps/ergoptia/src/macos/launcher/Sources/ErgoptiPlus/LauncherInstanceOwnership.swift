// Sources/ErgoptiPlus/LauncherInstanceOwnership.swift

/**
 ==============================================================================
 MODULE: Launcher instance ownership
 DESCRIPTION:
 Makes the GUI launcher the single owner of the embedded Hammerspoon runtime:
 one launcher per user holds an exclusive lock, and only that launcher may
 replace a leftover embedded runtime.

 FEATURES & RATIONALE:
 1. LSMultipleInstancesProhibited only stops a launch from another user
    session; `open -n`, a direct exec or an update relaunch racing the old
    process can still start a second launcher, which would start a second
    embedded runtime. An flock(2) on a per-user file is released by the
    kernel when its holder exits, however it exits, so a crash never leaves a
    stale lock behind.
 2. The descriptor is close-on-exec: a helper the launcher spawns must not
    keep the lock alive after the launcher is gone.
 3. Replacement is limited to the embedded runtime's own bundle identifier.
    A Hammerspoon the user installed (org.hammerspoon.Hammerspoon, or any
    other identity) is never selected, so it is never terminated.
 ==============================================================================
 */

import Darwin
import Foundation

/// Per-user lock file; its folder already holds the launcher's paths.toml.
/// - Parameter homeDirectory: Current user's Foundation home directory.
/// - Returns: Absolute lock path.
func launcherInstanceLockPath(homeDirectory: String = NSHomeDirectory()) -> String {
	return homeDirectory + "/" + kMacOSSupportHomeRelativePath + "/launcher.lock"
}

/// Result of one attempt to become the sole launcher.
enum LauncherInstanceLockOutcome: Equatable {
	case acquired
	case heldByAnotherLauncher
	case failed(errorCode: Int32)
}

/// Exclusive per-user launcher lock, held for the whole process lifetime.
final class LauncherInstanceLock {
	let path: String
	private var descriptor: Int32 = -1

	init(path: String) {
		self.path = path
	}

	deinit { release() }

	/// Whether this object currently holds the lock.
	var isHeld: Bool { descriptor >= 0 }

	/// The held descriptor, for tests that verify close-on-exec.
	var heldDescriptor: Int32? { descriptor >= 0 ? descriptor : nil }

	/// Takes the lock without waiting. A second acquire on a held object is a
	/// programming error and is refused rather than opening a second descriptor.
	func acquire() -> LauncherInstanceLockOutcome {
		guard descriptor < 0 else { return .failed(errorCode: EALREADY) }
		let directory = (path as NSString).deletingLastPathComponent
		if Darwin.mkdir(directory, 0o700) != 0 && errno != EEXIST {
			return .failed(errorCode: errno)
		}
		let opened = Darwin.open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
		guard opened >= 0 else { return .failed(errorCode: errno) }
		if ergoptiFlock(opened, LOCK_EX | LOCK_NB) != 0 {
			let failure = errno
			Darwin.close(opened)
			return failure == EWOULDBLOCK ? .heldByAnotherLauncher : .failed(errorCode: failure)
		}
		descriptor = opened
		return .acquired
	}

	/// Releases the lock; releasing when nothing is held is a no-op.
	func release() {
		guard descriptor >= 0 else { return }
		_ = ergoptiFlock(descriptor, LOCK_UN)
		Darwin.close(descriptor)
		descriptor = -1
	}
}

/// Why a second launch did not start; the raw value names its sentence, shared
/// with the Windows and Linux launchers.
enum SecondLaunchRefusal: String {
	/// The running copy was asked to quit and did not leave in time.
	case stillRunning = "still_running"
	/// The lock is held, and no running copy could be asked.
	case unidentified
	/// This launch is an App Cloner clone, and another copy owns the keyboard.
	case clone

	var localeKey: String { "second_launch.\(rawValue)" }
}

/// Prefix of the bundle identifiers App Cloner gives its clones
/// (reserve_bundle.sh, new_bundle_identifier clone): "clone." beside the
/// launcher's own name, under the same root.
let kAppCloneBundlePrefix =
	Identifiers.BundleIds.launcher.split(separator: ".").dropLast().joined(separator: ".") + ".clone."

/// Whether App Cloner's stub started this process: the stub runs the source
/// program under its own bundle identifier. LaunchServices sets the same
/// variable to the identifier of whatever it starts, so only the prefix counts.
/// - Parameter environment: This process's environment.
func launchedByAppCloner(environment: [String: String]) -> Bool {
	return environment["__CFBundleIdentifier"]?.hasPrefix(kAppCloneBundlePrefix) ?? false
}

/// One running application as seen by the stale-runtime scan.
struct RunningRuntimeCandidate: Equatable {
	let processIdentifier: pid_t
	let bundleIdentifier: String?
}

/// Selects the leftover embedded runtimes the sole launcher replaces.
/// - Parameters:
///   - running: Every application the scan observed.
///   - trackedChild: The runtime this launcher started, which is never stale.
///   - embeddedBundleId: The embedded runtime's own bundle identifier.
/// - Returns: Process identifiers to terminate, in scan order.
func staleEmbeddedRuntimes(
	_ running: [RunningRuntimeCandidate],
	trackedChild: pid_t?,
	embeddedBundleId: String = kEmbeddedHammerspoonBundleId
) -> [pid_t] {
	return running
		.filter { candidate in
			candidate.bundleIdentifier == embeddedBundleId
				&& candidate.processIdentifier > 0
				&& candidate.processIdentifier != trackedChild
		}
		.map(\.processIdentifier)
}

/// A launcher being replaced by an update relaunch may still hold the lock for
/// a moment; a genuine second launcher keeps it. 50 tries, [launcher]
/// instance_lock_retry_ms apart (100 ms), tell them apart.
let kLauncherLockRetryAttempts = 50
/// Tries a second launch spends waiting for the launcher it asked to quit: that
/// launcher's controlled exit ([ui] user_quit_deadline_ms) plus its margin, then
/// the update-relaunch window above (MLC-003).
let kLauncherTakeoverRetryAttempts = kLauncherLockRetryAttempts + Int(
	(LauncherTimings.userQuitDeadline.seconds + LauncherTimings.quitHandshakeMargin.seconds)
		/ LauncherTimings.instanceLockRetry.seconds
)
/// Time a leftover embedded runtime gets to run its own teardown after a
/// normal terminate request before it is force-terminated: the bound of its own
/// controlled exit ([ui] user_quit_deadline_ms), so a runtime still inside its
/// quit fence is never killed. A 3 s literal killed it mid-fence (MLC-004).
let kStaleRuntimeTerminateGrace = LauncherTimings.userQuitDeadline
let kStaleRuntimePoll = LauncherTimings.staleRuntimePoll
