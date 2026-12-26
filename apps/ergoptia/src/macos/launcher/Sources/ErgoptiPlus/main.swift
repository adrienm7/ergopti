// Sources/Ergopti/main.swift

// ==============================================================================
// MODULE: Ergopti macOS Launcher
// DESCRIPTION:
// Tiny Cocoa app that wraps the bundled Hammerspoon binary. The user sees and
// interacts with “Ergopti.app” — Hammerspoon never appears in the Dock, in
// /Applications, or in the menu bar. This launcher's only jobs are:
//
//   1. Point the embedded Hammerspoon at our bundled Lua config dir via the
//      MJConfigDir user-defaults key, isolated by our rebranded bundle id so
//      it never collides with a stock Hammerspoon install the user may run.
//   2. Launch the embedded Hammerspoon app through Launch Services; forward its
//      lifecycle so quitting Ergopti cleanly terminates Hammerspoon, and a
//      Hammerspoon shutdown terminates Ergopti.
//   3. Host Sparkle (SPUUpdater with a catalog-localized user driver) so the
//      in-app updater can offer new releases from the configured appcast.
//   4. Install a private inherited umask before Hammerspoon or a native helper
//      can create configuration-bearing transaction sidecars.
//
// FEATURES & RATIONALE:
//  - Foreground LSUIElement=NO so notification badges work; we hide the
//    launcher's own Dock icon via NSApp.setActivationPolicy(.accessory)
//    so only Hammerspoon's menubar item is visible to the user.
//  - No NSMainNibFile / storyboard: this is a programmatic-only app to keep
//    the binary tiny (~2 MB before Sparkle) and Xcode-project-free.
//  - All paths are derived from Bundle.main so the launcher works correctly
//    whether the .app lives in /Applications or anywhere else.
// ==============================================================================

import Cocoa
import Darwin
import Dispatch
import Sparkle





// ==================================
// ==================================
// ======= 1/ App-Level State =======
// ==================================
// ==================================

// Shared bootstrap constants live in LauncherConstants.swift so XCTest imports
// initialized storage instead of executable-entry-point globals.

/// Installs the process-wide private creation mask before any child is spawned.
/// - Parameter setter: Injectable Darwin boundary used by the launcher tests.
/// - Returns: The process mask that was active before the installation.
@discardableResult
func installPrivateProcessUmask(
	setter: (mode_t) -> mode_t = { Darwin.umask($0) }
) -> mode_t {
	return setter(kPrivateProcessUmask)
}

/// Stable user-writable bootstrap file used by the bundled Lua resolver.
/// The Lua source itself lives inside signed application resources, so deriving
/// paths.toml from MJConfigFile would make every first-run write target the app
/// bundle and lose the override across replacements.
/// - Parameter homeDirectory: Current user's Foundation home directory.
/// - Returns: Absolute path exported to the embedded Hammerspoon process.
func managedPathsFile(homeDirectory: String = NSHomeDirectory()) -> String {
	return homeDirectory + "/" + kMacOSPathsFileHomeRelativePath
}

/// Returns the inherited child environment with the exact live launcher
/// identity replacing any stale values inherited from an ancestor process.
/// - Parameters:
///   - base: Environment inherited by the Swift launcher.
///   - launcherPid: Current Swift launcher process identifier.
///   - launcherBundleId: Current launcher bundle identifier when observable.
///   - loggerEndpoint: Pre-bound native logger authority for this exact child.
/// - Returns: Environment safe to assign to the embedded Hammerspoon child.
/// The clone the field-report collector named when it opened this app (`open --env ERGOPTI_FIELD_RUN_ROOT=…`,
/// tools/dev/field-report/collect-macos-field-report.sh --installed): an absolute folder of the current user, not group- or
/// world-writable, holding the field-run declaration. Anything else is dropped, so the packaged runtime watches nothing.
/// - Parameter candidate: The launcher's inherited value.
/// - Returns: The admitted clone path, or nil.
func fieldRunRoot(_ candidate: String?) -> String? {
	guard let path = candidate, path.hasPrefix("/"), !path.hasSuffix("/"), !path.contains("\0"), !path.contains("\n"),
		!path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else { return nil }
	var info = stat()
	guard lstat(path, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR), info.st_uid == getuid(),
		info.st_mode & 0o022 == 0 else { return nil }
	var declaration = stat()
	guard lstat(path + "/apps/ergoptia/src/macos/diagnostics/data/field_run.json", &declaration) == 0,
		declaration.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), declaration.st_uid == getuid() else { return nil }
	return path
}

func launcherChildEnvironment(
	base: [String: String],
	launcherPid: Int32,
	launcherBundleId: String?,
	loggerEndpoint: LoggerDatagramEndpoint? = nil,
	keyboardGeometry: KeyboardGeometryMap? = nil,
	developerSourceRoot: String? = nil,
	updateConsentToken: String? = nil
) -> [String: String] {
	var environment = base
	// Only a developer build names a clone root; an inherited value would make
	// the packaged Lua believe it runs from source and switch its updates off.
	environment.removeValue(forKey: Identifiers.DevSource.environment)
	if let developerSourceRoot {
		environment[Identifiers.DevSource.environment] = developerSourceRoot
	}
	// The field-report collector's clone reaches the child only once proven a clone of this user.
	environment.removeValue(forKey: Identifiers.FieldReport.environment)
	if let fieldRunRoot = fieldRunRoot(base[Identifiers.FieldReport.environment]) {
		environment[Identifiers.FieldReport.environment] = fieldRunRoot
	}
	// Launch Services injects the outer app identity into its environment.
	// Process inherits it verbatim, but the child is a second GUI bundle: keeping
	// either marker makes AppKit/NSUserDefaults treat embedded Hammerspoon as the
	// launcher, so it misses the MJConfigFile stored under its own bundle ID and
	// can terminate cleanly before loading init.lua. Let the child derive its
	// identity from its own executable and Info.plist.
	environment.removeValue(forKey: "__CFBundleIdentifier")
	environment.removeValue(forKey: "XPC_SERVICE_NAME")
	// Only the original Fresh issuer may add its private route after this ordinary
	// inheritance boundary; inherited text cannot select the first native loader.
	environment.removeValue(forKey: "ERGOPTI_INSTALLED_CAPTURE_CONTROL")
	// The bundled Python helpers run from the app's Resources: a __pycache__
	// written there breaks the bundle's sealed signature, which the managed
	// Ollama guardian then refuses (three folders in the field report of
	// 2026-11-05). Every child inherits this, so no helper writes bytecode.
	environment["PYTHONDONTWRITEBYTECODE"] = "1"
	environment["ERGOPTI_LAUNCHER_PID"] = String(launcherPid)
	environment.removeValue(forKey: "ERGOPTI_LAUNCHER_BUNDLE_ID")
	environment.removeValue(forKey: kLoggerDatagramPortEnvironment)
	environment.removeValue(forKey: kLoggerDatagramTokenEnvironment)
	environment.removeValue(forKey: kKeyboardGeometryEnvironment)
	// Only this launcher's own token may let an install skip Sparkle's prompt.
	environment.removeValue(forKey: kUpdateConsentTokenEnvironment)
	if let updateConsentToken {
		environment[kUpdateConsentTokenEnvironment] = updateConsentToken
	}
	if let launcherBundleId, !launcherBundleId.isEmpty {
		environment["ERGOPTI_LAUNCHER_BUNDLE_ID"] = launcherBundleId
	}
	if let loggerEndpoint {
		environment[kLoggerDatagramPortEnvironment] = String(loggerEndpoint.port)
		environment[kLoggerDatagramTokenEnvironment] = loggerEndpoint.token
	}
	if let keyboardGeometry {
		environment[kKeyboardGeometryEnvironment] = keyboardGeometry.environmentValue
	}
	return environment
}

/// Lists the launcher-owned keys of a child environment by name only, so the
/// startup trail shows what Hammerspoon received without logging a credential.
/// - Parameter environment: Environment assigned to the embedded child.
/// - Returns: Sorted comma-separated `ERGOPTI_*` names, or "none".
func launcherEnvironmentKeySummary(_ environment: [String: String]) -> String {
	let names = environment.keys.filter { $0.hasPrefix("ERGOPTI_") }.sorted()
	return names.isEmpty ? "none" : names.joined(separator: ", ")
}

/// Describes one embedded-process exit for logs and alerts.
/// - Parameter exit: Kernel exit observation.
/// - Returns: "with exit code N", "after signal N" or the unavailable errno.
func embeddedProcessExitDescription(_ exit: EmbeddedProcessExit) -> String {
	switch exit {
	case let .exited(code):
		return "with exit code \(code)"
	case let .signaled(signal):
		return "after signal \(signal)"
	case let .unavailable(errorCode):
		return "with unavailable exit status (errno \(errorCode))"
	}
}

/// Resolves the application bundle that owns an embedded GUI executable.
func embeddedApplicationBundleURL(binaryPath: String) -> URL? {
	let executableURL = URL(fileURLWithPath: binaryPath).standardizedFileURL
	let appURL = executableURL
		.deletingLastPathComponent()
		.deletingLastPathComponent()
		.deletingLastPathComponent()
	guard appURL.pathExtension == "app" else { return nil }
	return appURL
}

/// Creates the Launch Services request used for the embedded GUI runtime.
func embeddedApplicationOpenConfiguration(
	environment: [String: String]
) -> NSWorkspace.OpenConfiguration {
	let configuration = NSWorkspace.OpenConfiguration()
	configuration.activates = false
	configuration.addsToRecentItems = false
	configuration.createsNewApplicationInstance = true
	configuration.environment = environment
	return configuration
}

/// Captures the exact on-disk identity of the running launcher executable.
/// Hammerspoon rechecks these values before it may spawn a headless lease role,
/// so a same-named developer wrapper or replaced helper path fails closed.
/// - Parameter path: Current launcher executable path.
/// - Returns: Decimal device/inode strings, or nil when lstat fails.
func launcherExecutableFileIdentity(
	at path: String?
) -> (device: String, inode: String)? {
	guard let path, !path.isEmpty else { return nil }
	var attributes = stat()
	guard path.withCString({ Darwin.lstat($0, &attributes) }) == 0 else { return nil }
	return (String(attributes.st_dev), String(attributes.st_ino))
}




// =====================================
// =====================================
// ======= 1.1) Persistent Logging =====
// =====================================
// =====================================

// Before this (F-MED-30), the only diagnostic artifact on any launcher failure
// was a single NSLog call — invisible in any headless/automated launch (no
// Console.app session watching, no attached debugger). A user reporting "it
// just doesn't start" gave us nothing to go on. LauncherLog appends a
// timestamped line to a small on-disk file next to every NSAlert/failure path
// (and a few success milestones) so a post-mortem is always possible.
/// Writes every byte through one injectable POSIX operation. Retrying EINTR and
/// advancing after a short write prevents a diagnostic from becoming a torn
/// record merely because the kernel accepted only a prefix.
/// - Parameters:
///   - data: Complete UTF-8 log record.
///   - descriptor: Already-open append-only regular-file descriptor.
///   - writeOperation: POSIX write boundary, injectable for deterministic tests.
/// - Returns: Whether every byte reached the kernel.
func writeLauncherLogData(
	_ data: Data,
	descriptor: Int32,
	writeOperation: (
		Int32,
		UnsafeRawPointer?,
		Int
	) -> Int = { Darwin.write($0, $1, $2) }
) -> Bool {
	return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Bool in
		guard let base = bytes.baseAddress else { return data.isEmpty }
		var offset = 0
		while offset < bytes.count {
			let written = writeOperation(
				descriptor,
				base.advanced(by: offset),
				bytes.count - offset
			)
			if written > 0 {
				offset += written
				continue
			}
			if written == -1 && errno == EINTR { continue }
			return false
		}
		return true
	}
}

enum LauncherLog {
	// Standard macOS per-app log location (~/Library/Logs/<app folder>, from the
	// shared application-folders registry), readable by the user without
	// special permissions and the default folder of the Lua logs too. It is
	// written before any configuration is read, so a LogsDirPath override never
	// moves it. Every launch, every boot stage until the native logger commits
	// and every slow native-logger reply append here, so the file is bounded:
	// past maximumFileBytes it becomes launcher.1.log, which replaces the
	// previous rotation.
	private static let logDirectory = NSHomeDirectory() + "/" + kMacOSLogsHomeRelativePath
	private static let logFileName = kLauncherLogFileName
	private static let rotatedFileName = "launcher.1.log"
	/// Size past which launcher.log is rotated before the next append.
	static let maximumFileBytes: off_t = 1_048_576
	private static let queue = DispatchQueue(label: "fr.ergopti.launcher-log")
	private static let lockTimeoutSeconds: TimeInterval = 0.25
	private static let lockRetryMicroseconds = LauncherTimings.fileLockRetry.microseconds

	/// Absolute launcher.log path, exported so the Lua runtime can append its
	/// own fatal line and named in every fatal alert.
	static var filePath: String { return logDirectory + "/" + logFileName }

	/// Per-launch fatal report written by Lua before it exits (see
	/// EmbeddedFatalReport.swift); kept beside launcher.log for the user.
	static var fatalReportPath: String { return logDirectory + "/" + kFatalReportFileName }

	private static let dateFormatter: DateFormatter = {
		let f = DateFormatter()
		f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
		return f
	}()

	/// Appends one timestamped line to ~/Library/Logs/<app folder>/launcher.log.
	/// Best-effort: a logging failure must never prevent the launcher from
	/// proceeding, so every step here is wrapped defensively.
	static func write(_ message: String) {
		queue.sync {
			// A lost launcher.log line must still reach the unified log, or a
			// refused directory or a lock timeout erases the only diagnostic.
			_ = writeUnlocked(message, directoryPath: logDirectory, onFailure: { step, errorCode in
				NSLog("ErgoptiPlus launcher.log %@ failed (errno %d): %@", step, errorCode, message)
			})
		}
	}

	#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	/// Exercises the production append path in a private SwiftPM subprocess.
	/// Release builds expose no caller-controlled logging destination.
	static func writeForTesting(
		_ message: String,
		directoryPath: String,
		beforeLock: (() -> Void)? = nil,
		onFailure: ((String, Int32) -> Void)? = nil,
		maximumBytes: off_t = LauncherLog.maximumFileBytes
	) -> Bool {
		guard isValidTestLogDirectory(directoryPath) else {
			onFailure?("validate-test-directory", EINVAL)
			return false
		}
		return queue.sync {
			writeUnlocked(
				message,
				directoryPath: directoryPath,
				maximumBytes: maximumBytes,
				beforeLock: beforeLock,
				onFailure: onFailure
			)
		}
	}

	/// Restricts the debug-only path override to one owned 0700 temp directory.
	static func isValidTestLogDirectory(_ directoryPath: String) -> Bool {
		guard directoryPath.hasPrefix("/") else { return false }
		let temporaryRoot = FileManager.default.temporaryDirectory
			.standardizedFileURL
			.resolvingSymlinksInPath()
		let candidate = URL(fileURLWithPath: directoryPath, isDirectory: true)
			.standardizedFileURL
		let resolvedCandidate = candidate.resolvingSymlinksInPath()
		let rootPrefix = temporaryRoot.path.hasSuffix("/")
			? temporaryRoot.path
			: temporaryRoot.path + "/"
		guard resolvedCandidate.path.hasPrefix(rootPrefix),
			candidate.lastPathComponent.hasPrefix("ergopti-launcher-log-")
		else { return false }

		var attributes = stat()
		return candidate.path.withCString({ Darwin.lstat($0, &attributes) }) == 0
			&& (attributes.st_mode & S_IFMT) == S_IFDIR
			&& (attributes.st_mode & 0o777) == 0o700
			&& attributes.st_uid == geteuid()
	}
	#endif

	/// Opens the user-owned log directory through the same resolver as the Lua
	/// log sink, so a symlinked ~/Library/Logs layout is honoured identically.
	static func openLogDirectory(
		_ directoryPath: String,
		onFailure: ((String, Int32) -> Void)?
	) -> Int32 {
		switch OwnedLogDirectoryResolver.open(directoryPath) {
		case let .success(directory):
			return directory.descriptor
		case let .failure(failure):
			switch failure.refusal {
			case .notDirectory, .notOwned:
				onFailure?("validate-directory", EINVAL)
			case let .cannotSetPermissions(errorCode):
				onFailure?("chmod-directory", errorCode)
			case let .accessDenied(errorCode), let .cannotCreate(errorCode), let .unavailable(errorCode):
				onFailure?("open-directory", errorCode)
			case .invalidPath, .danglingSymlink:
				onFailure?("open-directory", ENOENT)
			}
			return -1
		}
	}

	/// Opens only `launcher.log` relative to the already-validated directory.
	static func openLogFile(
		directoryDescriptor: Int32,
		onFailure: ((String, Int32) -> Void)?,
		openFile: (Int32, UnsafePointer<CChar>, Int32, mode_t) -> Int32 = {
			Darwin.openat($0, $1, $2, $3)
		}
	) -> Int32 {
		let (descriptor, openError) = logFileName.withCString { name in
			let flags = O_WRONLY | O_APPEND | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK
			var result = openFile(
				directoryDescriptor,
				name,
				flags | O_CREAT,
				S_IRUSR | S_IWUSR
			)
			// Concurrent first writers can lose the creation lookup with ENOENT.
			// Open only the winner's existing file once; retain every ownership
			// check below and propagate any failure of that lookup.
			if result < 0 && errno == ENOENT {
				result = openFile(directoryDescriptor, name, flags, S_IRUSR | S_IWUSR)
			}
			return (result, result < 0 ? errno : 0)
		}
		guard descriptor >= 0 else {
			#if ERGOPTI_GUARDIAN_TEST_SUPPORT
			if onFailure != nil {
				var directoryAttributes = stat()
				let directoryStatus = Darwin.fstat(directoryDescriptor, &directoryAttributes)
				let diagnostic = "Logger open failure pid=\(getpid()) errno=\(openError) "
					+ "directoryStatus=\(directoryStatus) directoryInode=\(directoryAttributes.st_ino) "
					+ "directoryLinks=\(directoryAttributes.st_nlink).\n"
				_ = writeLauncherLogData(Data(diagnostic.utf8), descriptor: STDERR_FILENO)
			}
			#endif
			onFailure?("open-file", openError)
			return -1
		}
		var attributes = stat()
		guard Darwin.fstat(descriptor, &attributes) == 0 else {
			onFailure?("stat-file", errno)
			Darwin.close(descriptor)
			return -1
		}
		guard (attributes.st_mode & S_IFMT) == S_IFREG,
			attributes.st_uid == geteuid(),
			attributes.st_nlink == 1
		else {
			onFailure?("validate-file", EINVAL)
			Darwin.close(descriptor)
			return -1
		}
		guard Darwin.fchmod(descriptor, S_IRUSR | S_IWUSR) == 0 else {
			onFailure?("chmod-file", errno)
			Darwin.close(descriptor)
			return -1
		}
		return descriptor
	}

	/// Takes a bounded advisory lock so partial writes from two processes cannot
	/// interleave. A stopped writer can delay diagnostics by at most 250 ms.
	private static func acquireLogLock(_ descriptor: Int32) -> Bool {
		let deadline = ProcessInfo.processInfo.systemUptime + lockTimeoutSeconds
		while true {
			if ergoptiFlock(descriptor, LOCK_EX | LOCK_NB) == 0 { return true }
			let lockError = errno
			guard lockError == EINTR || lockError == EAGAIN || lockError == EWOULDBLOCK,
				ProcessInfo.processInfo.systemUptime < deadline
			else { return false }
			if lockError != EINTR { usleep(lockRetryMicroseconds) }
		}
	}

	@discardableResult
	private static func writeUnlocked(
		_ message: String,
		directoryPath: String,
		maximumBytes: off_t = LauncherLog.maximumFileBytes,
		beforeLock: (() -> Void)? = nil,
		onFailure: ((String, Int32) -> Void)? = nil
	) -> Bool {
		let timestamp = dateFormatter.string(from: Date())
		let line = "[\(timestamp)] \(message)\n"
		guard let data = line.data(using: .utf8) else { return false }

		let directoryDescriptor = openLogDirectory(directoryPath, onFailure: onFailure)
		guard directoryDescriptor >= 0 else { return false }
		defer { Darwin.close(directoryDescriptor) }
		return appendRecord(
			data,
			directoryDescriptor: directoryDescriptor,
			maximumBytes: maximumBytes,
			mayRotate: true,
			beforeLock: beforeLock,
			onFailure: onFailure
		)
	}

	/// Appends one record under the file lock. When this writer holds the file
	/// the name still points to and the record would take it past the cap, the
	/// file is first renamed to launcher.1.log and the record goes to a fresh
	/// launcher.log. A writer that waited behind a rotation finds its inode no
	/// longer named launcher.log and appends to the current file instead.
	private static func appendRecord(
		_ data: Data,
		directoryDescriptor: Int32,
		maximumBytes: off_t,
		mayRotate: Bool,
		beforeLock: (() -> Void)?,
		onFailure: ((String, Int32) -> Void)?
	) -> Bool {
		let logDescriptor = openLogFile(
			directoryDescriptor: directoryDescriptor,
			onFailure: onFailure
		)
		guard logDescriptor >= 0 else { return false }
		defer { Darwin.close(logDescriptor) }
		beforeLock?()
		guard acquireLogLock(logDescriptor) else {
			onFailure?("lock-file", errno)
			return false
		}
		defer { _ = ergoptiFlock(logDescriptor, LOCK_UN) }

		if mayRotate {
			var held = stat()
			var named = stat()
			let heldKnown = Darwin.fstat(logDescriptor, &held) == 0
			let namedKnown = logFileName.withCString { name in
				Darwin.fstatat(directoryDescriptor, name, &named, AT_SYMLINK_NOFOLLOW)
			} == 0
			let holdsNamedFile = heldKnown && namedKnown
				&& held.st_dev == named.st_dev && held.st_ino == named.st_ino
			let appendToFreshFile: Bool
			if !holdsNamedFile {
				appendToFreshFile = true
			} else if held.st_size > 0 && held.st_size + off_t(data.count) > maximumBytes {
				appendToFreshFile = logFileName.withCString { current in
					rotatedFileName.withCString { previous in
						Darwin.renameat(directoryDescriptor, current, directoryDescriptor, previous)
					}
				} == 0
				// A failed rename keeps the line: it matters more than the size bound.
				if !appendToFreshFile { onFailure?("rotate-file", errno) }
			} else {
				appendToFreshFile = false
			}
			if appendToFreshFile {
				return appendRecord(
					data,
					directoryDescriptor: directoryDescriptor,
					maximumBytes: maximumBytes,
					mayRotate: false,
					beforeLock: nil,
					onFailure: onFailure
				)
			}
		}

		let written = writeLauncherLogData(data, descriptor: logDescriptor)
		if !written { onFailure?("write-file", errno) }
		return written
	}
}




// =====================================
// =====================================
// ======= 2/ AppDelegate ==============
// =====================================
// =====================================

// Write Hammerspoon preference overrides directly via CFPreferencesSetValue.
// This writes into ~/Library/Preferences/<bundleId>.plist synchronously,
// bypassing the cfprefsd async pipeline that `defaults write` goes through.
// Hammerspoon reads its prefs via [NSUserDefaults standardUserDefaults] under
// its own bundle ID (rewritten to kEmbeddedHammerspoonBundleId at build time);
// the outer bundle prohibits duplicate instances, so the GUI child must keep
// a distinct Launch Services identity. The plist is flushed before each
// runtime launch so HS sees the correct path on the very first read, even on
// first-ever launch, and a user who moved the .app sees the new path.
/// - Parameter initLuaPath: The init.lua this launcher's runtime must load.
func seedEmbeddedHammerspoonConfig(initLuaPath: String) {
	let appId = kEmbeddedHammerspoonBundleId as CFString
	let user  = kCFPreferencesCurrentUser
	let host  = kCFPreferencesAnyHost

	// Point HS at our bundled init.lua — MJConfigFile takes the full file path.
	CFPreferencesSetValue(
		kHammerspoonConfigKey as CFString,
		initLuaPath as CFString,
		appId, user, host)

	// Suppress the native Hammerspoon hammer menubar icon and Dock icon.
	// Ergopti provides its own menubar item via hs.menubar; the HS default
	// icons are redundant and reveal the underlying dependency.
	for key in kHammerspoonHiddenIconKeys {
		CFPreferencesSetValue(
			key as CFString,
			false as CFBoolean,
			appId, user, host)
	}

	// Flush synchronously so the plist is on disk before we exec Hammerspoon.
	CFPreferencesSynchronize(appId, user, host)
}

/// Asks the embedded runtime with this process id for its controlled exit
/// (core/lifecycle/engine/launcher_guard.lua listens for it); the object names the runtime so
/// another copy's runtime ignores it.
/// - Parameter runtimePid: Process id of this launcher's embedded runtime.
func postEmbeddedRuntimeQuitRequest(_ runtimePid: pid_t) {
	DistributedNotificationCenter.default().postNotificationName(
		NSNotification.Name(Identifiers.MacosNotifications.launcherQuitRequest),
		object: String(runtimePid),
		userInfo: nil,
		deliverImmediately: true
	)
}

final class AppDelegate: NSObject, NSApplicationDelegate {

	private var hsApplication: NSRunningApplication?
	private var hsExitMonitor: EmbeddedProcessExitMonitoring?
	private var hsExitMonitorGeneration: UInt64 = 0
	private var hsLaunchContext: (
		binaryPath: String,
		guardianStatus: RemapGuardianRegistrationStatus
	)?
	private var hsBootstrapReady = false
	private var hsBootstrapRecoveryUsed = false
	private var hsLogFolderRefusal: LogDirectoryFailure?
	private var loggerWorker: LoggerDatagramServing?
	private var updater: SPUUpdater?
	/// The menu reading-font faces this launch holds for the session.
	private var menuFontFiles: [URL] = []
	// Decided once: the signed payload, or the clone of a developer build.
	private lazy var luaSource = LuaSourceSelection.resolve(
		infoDictionary: Bundle.main.infoDictionary,
		bundlePath: Bundle.main.bundlePath,
		fileExists: { FileManager.default.fileExists(atPath: $0) }
	)
	// Retained here: Sparkle keeps its delegate weakly.
	private let updateChannelFeed = UpdateChannelFeed()
	// One token per launcher process: a reloaded or restarted child keeps it, and no other process receives it.
	private let updaterCommandRouter = UpdaterCommandRouter(
		consentToken: UpdateConsentToken.generate(),
		log: { LauncherLog.write($0) }
	)
	private let launcherIdentityReader: (String?) -> (device: String, inode: String)?
	private let applicationLauncher: (
		URL,
		NSWorkspace.OpenConfiguration,
		@escaping (NSRunningApplication?, Error?) -> Void
	) -> Void
	private let fatalReporter: ((String) -> Void)?
	private let applicationTerminator: (Any?) -> Void
	private let loggerWorkerFactory: () -> LoggerDatagramServing?
	private let processExitMonitorFactory: EmbeddedProcessExitMonitorFactory
	private let fatalReportStore: EmbeddedFatalReportStore
	private let childActivity: EmbeddedChildActivity
	private let instanceLock: LauncherInstanceLock
	private let runningApplicationsReader: (String) -> [NSRunningApplication]
	/// Seeds MJConfigFile; only the sole launcher calls it, before each runtime launch.
	private let hammerspoonConfigSeeder: (String) -> Void
	/// Asks every other running launcher to quit; returns how many were asked.
	private let launcherQuitRequester: () -> Int
	/// Tells the user why this second launch does not start; nil shows an alert.
	private let secondLaunchReporter: ((SecondLaunchRefusal) -> Void)?
	/// Whether App Cloner's stub started this process.
	private let isAppClone: Bool
	/// Reads the form of every keyboard model before the runtime starts.
	private let keyboardGeometryReader: () throws -> KeyboardGeometryMap
	/// How long a runtime asked to end may take: a leftover one, then this launcher's own during a quit.
	private let endingBounds: (leftover: TimeInterval, quit: TimeInterval)
	private var applicationIsTerminating = false
	/// True while a quit from outside waits for the runtime's controlled exit.
	private var quitHandshakePending = false
	/// Asks the embedded runtime, by its process id, for its controlled exit.
	private let quitRequestPoster: (pid_t) -> Void
	/// Answers a deferred `applicationShouldTerminate`.
	private let terminationReplier: (Bool) -> Void
	// Monotonic origin of this launcher's startup trail.
	private let launcherStartUptime = ProcessInfo.processInfo.systemUptime

	/// Milliseconds since the launcher process started its delegate.
	private func elapsedMilliseconds() -> Int {
		return Int((ProcessInfo.processInfo.systemUptime - launcherStartUptime) * 1000)
	}

	/// Creates the production delegate or an injected launcher boundary for tests.
	/// - Parameters:
	///   - launcherIdentityReader: Captures the running launcher's exact file identity.
	///   - applicationLauncher: Starts embedded Hammerspoon through Launch Services.
	///   - fatalReporter: Test-only observer replacing the modal fatal UI.
	///   - applicationTerminator: Ends AppKit after a clean child shutdown.
	///   - loggerWorkerFactory: Binds the native loopback logger before child start.
	///   - processExitMonitorFactory: Acquires the child's kernel exit-status owner.
	///   - fatalReportStore: Per-launch report the Lua runtime writes before a fatal exit.
	///   - childActivity: Keeps App Nap off the launcher while its child runs.
	///   - instanceLock: Per-user lock that makes this process the sole launcher.
	///   - runningApplicationsReader: Lists running applications by bundle identifier.
	///   - hammerspoonConfigSeeder: Points the embedded runtime at this launcher's init.lua.
	///   - quitRequestPoster: Asks the embedded runtime for its controlled exit.
	///   - terminationReplier: Answers a quit deferred for that exit.
	///   - launcherQuitRequester: Asks the running launcher to quit for a restart;
	///     nil terminates every other running launcher found by bundle identifier.
	///   - secondLaunchReporter: Test-only observer replacing the refused launch's alert.
	///   - environment: Read once, for App Cloner's mark.
	///   - keyboardGeometryReader: Reads the form of every keyboard model.
	///   - endingBounds: How long a leftover runtime, then this launcher's own, may take to end.
	init(
		launcherIdentityReader: @escaping (String?) -> (device: String, inode: String)? =
			launcherExecutableFileIdentity,
		applicationLauncher: @escaping (
			URL,
			NSWorkspace.OpenConfiguration,
			@escaping (NSRunningApplication?, Error?) -> Void
		) -> Void = { url, configuration, completion in
			NSWorkspace.shared.openApplication(
				at: url,
				configuration: configuration,
				completionHandler: completion
			)
		},
		fatalReporter: ((String) -> Void)? = nil,
		applicationTerminator: @escaping (Any?) -> Void = { NSApp.terminate($0) },
		loggerWorkerFactory: @escaping () -> LoggerDatagramServing? = {
			LoggerDatagramWorker()
		},
		processExitMonitorFactory: @escaping EmbeddedProcessExitMonitorFactory =
			makeEmbeddedProcessExitMonitor,
		fatalReportStore: EmbeddedFatalReportStore =
			EmbeddedFatalReportStore(path: LauncherLog.fatalReportPath),
		childActivity: EmbeddedChildActivity = EmbeddedChildActivity(),
		instanceLock: LauncherInstanceLock = LauncherInstanceLock(path: launcherInstanceLockPath()),
		runningApplicationsReader: @escaping (String) -> [NSRunningApplication] = {
			NSRunningApplication.runningApplications(withBundleIdentifier: $0)
		},
		hammerspoonConfigSeeder: @escaping (String) -> Void = { seedEmbeddedHammerspoonConfig(initLuaPath: $0) },
		quitRequestPoster: @escaping (pid_t) -> Void = postEmbeddedRuntimeQuitRequest,
		terminationReplier: @escaping (Bool) -> Void = { NSApp.reply(toApplicationShouldTerminate: $0) },
		launcherQuitRequester: (() -> Int)? = nil,
		secondLaunchReporter: ((SecondLaunchRefusal) -> Void)? = nil,
		environment: [String: String] = ProcessInfo.processInfo.environment,
		keyboardGeometryReader: @escaping () throws -> KeyboardGeometryMap = { try KeyboardGeometryMap.capture() },
		endingBounds: (leftover: TimeInterval, quit: TimeInterval) = (
			kStaleRuntimeTerminateGrace.seconds,
			LauncherTimings.userQuitDeadline.seconds + LauncherTimings.quitHandshakeMargin.seconds
		)
	) {
		self.launcherIdentityReader = launcherIdentityReader
		self.applicationLauncher = applicationLauncher
		self.fatalReporter = fatalReporter
		self.applicationTerminator = applicationTerminator
		self.loggerWorkerFactory = loggerWorkerFactory
		self.processExitMonitorFactory = processExitMonitorFactory
		self.fatalReportStore = fatalReportStore
		self.childActivity = childActivity
		self.instanceLock = instanceLock
		self.runningApplicationsReader = runningApplicationsReader
		self.hammerspoonConfigSeeder = hammerspoonConfigSeeder
		self.quitRequestPoster = quitRequestPoster
		self.terminationReplier = terminationReplier
		self.secondLaunchReporter = secondLaunchReporter
		self.isAppClone = launchedByAppCloner(environment: environment)
		self.keyboardGeometryReader = keyboardGeometryReader
		self.endingBounds = endingBounds
		self.launcherQuitRequester = launcherQuitRequester ?? {
			let ownPid = ProcessInfo.processInfo.processIdentifier
			let others = runningApplicationsReader(kErgoptiBundleId).filter { $0.processIdentifier != ownPid }
			for other in others { _ = other.terminate() }
			return others.count
		}
		super.init()
	}




	// =====================================
	// ===== 2.1) NSApplicationDelegate ====
	// =====================================

	func applicationDidFinishLaunching(_ notification: Notification) {
		LauncherLog.write("launcher startup started — version \(bundleVersionString())")
		// A 1.1.x copy updated by Sparkle still carries the former bundle name: rename it and start the
		// renamed copy before anything is owned (FormerIdentityMigration).
		if FormerIdentityMigration.renameAndRelaunchIfNeeded() { return }
		// A packaged copy this account cannot update (a work Mac's /Applications) moves to ~/Applications, so
		// Sparkle never asks for an administrator (UserOwnedLocationRelocation). A developer build stays put.
		if case .packaged = luaSource, UserOwnedLocationRelocation.relocateIfNeeded() { return }
		acquireSoleLauncherOwnership(attempt: 0) { [weak self] in
			self?.finishLaunchingAsSoleLauncher()
		}
	}

	/// Becomes the only launcher of this user, or hands over to the one that is.
	/// Everything that can start an embedded runtime runs only after this.
	/// - Parameters:
	///   - attempt: Retries already spent on a held lock.
	///   - proceed: Continues startup once the lock is held.
	///   - takingOver: Whether the running launcher was asked to quit for this one.
	@MainActor
	func acquireSoleLauncherOwnership(
		attempt: Int,
		takingOver: Bool = false,
		then proceed: @escaping @MainActor () -> Void
	) {
		switch instanceLock.acquire() {
		case .acquired:
			LauncherLog.write("launcher stage: sole-launcher lock held at \(instanceLock.path)")
			proceed()
		case .heldByAnotherLauncher
			where attempt < (takingOver ? kLauncherTakeoverRetryAttempts : kLauncherLockRetryAttempts):
			// A second launch restarts the running app, as Windows'
			// #SingleInstance Force does (MLC-003, decided by the maintainer on
			// 2026-11-11): the running launcher is asked to quit, which runs its
			// runtime's controlled exit, and this one takes the lock it releases.
			// The running copy is found by its bundle identifier, so a renamed or
			// moved copy finds it too. An App Cloner clone is another application:
			// it asks nobody, and its own identifier keeps it from being asked.
			var takeover = takingOver
			if attempt == 0 && !takingOver && !isAppClone {
				let asked = launcherQuitRequester()
				if asked > 0 {
					LauncherLog.write("another ErgoptiPlus launcher runs; asked it to quit so this launch restarts the app")
					takeover = true
				}
			}
			Task { @MainActor [weak self] in
				try? await Task.sleep(nanoseconds: LauncherTimings.instanceLockRetry.nanoseconds)
				self?.acquireSoleLauncherOwnership(attempt: attempt + 1, takingOver: takeover, then: proceed)
			}
		case .heldByAnotherLauncher:
			// A second launcher would start a second embedded runtime beside the first.
			// The running copy has no window to bring forward: say why nothing starts.
			let refusal: SecondLaunchRefusal = isAppClone ? .clone : (takingOver ? .stillRunning : .unidentified)
			LauncherLog.write(
				"another ErgoptiPlus launcher holds \(instanceLock.path); this launch is refused (\(refusal.rawValue))"
			)
			reportSecondLaunch(refusal)
			applicationIsTerminating = true
			applicationTerminator(self)
		case let .failed(errorCode):
			fail("The \(Identifiers.App.displayName) instance lock \(instanceLock.path) could not be taken (errno \(errorCode)).")
		}
	}

	/// Shows why a second launch does not start.
	/// - Parameter refusal: The reason, whose text is a `second_launch.*` key.
	private func reportSecondLaunch(_ refusal: SecondLaunchRefusal) {
		if let secondLaunchReporter {
			secondLaunchReporter(refusal)
			return
		}
		let localization = LauncherLocalization.load()
		let alert = NSAlert()
		alert.messageText = localization?.text("launcher.fatal.title") ?? kFatalBootTitleFallback
		alert.informativeText = localization?.text(refusal.localeKey) ?? refusal.rawValue
		alert.addButton(withTitle: localization?.text("launcher.fatal.quit") ?? "Quit")
		NSApp.activate(ignoringOtherApps: true)
		alert.runModal()
	}

	/// Startup that only the sole launcher performs.
	@MainActor
	private func finishLaunchingAsSoleLauncher() {
		// Hide the launcher from the Dock — Hammerspoon's own menubar item
		// is the only UI affordance the user should see.
		NSApp.setActivationPolicy(.accessory)

		// Decide where the Lua comes from before anything is started for it.
		switch luaSource {
		case let .refused(reason):
			fail(reason)
			return
		case let .developer(root, _):
			LauncherLog.write("launcher stage: developer source mode; Lua runs from \(root)")
		case .packaged:
			break
		}
		// The former identity's preferences move once, before the runtime reads them.
		FormerIdentityMigration.migratePreferencesOnce()
		FormerIdentityMigration.retireInterimGuardianOnce()
		// An update that renamed the embedded engine explains its permissions once.
		EmbeddedEngineRename.recordAndNotify()
		// Tell the embedded Hammerspoon where to read its Lua config from, before
		// anything (Sparkle included) can fail: only the lock holder writes it.
		seedHammerspoonConfig()
		// A developer app is never updated in place: Sparkle would replace it.
		if luaSource.developerRoot == nil {
			startSparkleUpdater()
		} else {
			LauncherLog.write("launcher stage: Sparkle updater not started: a developer source build is never updated")
		}


		// Spawn the embedded Hammerspoon binary; if it cannot be located we
		// surface a hard error rather than silently degrading.
		guard let hsBinary = locateEmbeddedHammerspoonBinary() else {
			fail("Embedded runtime binary not found inside the .app bundle.")
			return
		}

		// Hammerspoon itself tolerates a missing/invalid MJConfigFile by starting
		// normally with no Lua loaded — no crash, exit code 0. Without this check
		// a partial unzip, a disk-full install, or a build-script regression that
		// silently drops the Lua tree would all produce an app that launches,
		// shows nothing wrong, and remaps nothing (F-HIGH-28). Fail loudly instead.
		guard FileManager.default.fileExists(atPath: bundledInitLuaPath()) else {
			fail("Bundled configuration (init.lua) not found inside the .app bundle.")
			return
		}
		LauncherLog.write("launcher stage: embedded Hammerspoon and bundled init.lua found at \(hsBinary)")
		// Before the runtime starts: its first menu build may already name a face.
		registerMenuFonts()
		startManagedHammerspoon(at: hsBinary)
	}

	/// Retires the older `.previous` copies once this start has proven itself: only a packaged app, and only
	/// while its runtime still runs after the delay (PreviousCopyRetirement).
	private func schedulePreviousCopyRetirement() {
		guard case .packaged = luaSource, !isAppClone else { return }
		Task { @MainActor [weak self] in
			try? await Task.sleep(nanoseconds: LauncherTimings.previousCopyRetireDelay.nanoseconds)
			guard let self, self.hsBootstrapReady, !self.applicationIsTerminating else { return }
			let path = Bundle.main.bundlePath
			let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
			DispatchQueue.global(qos: .utility).async {
				PreviousCopyRetirement.retireOlderCopies(bundlePath: path, bundleVersion: version)
			}
		}
	}

	/// Registers the tray menu's reading-font faces for the login session, so
	/// the embedded runtime can draw its menu in them (MenuFontRegistration).
	/// A failure is logged and the app still starts: the menu builder checks
	/// the face itself and reports the system font it then keeps.
	private func registerMenuFonts() {
		let directory = MenuFontRegistration.fontsDirectory(configDir: bundledConfigDir())
		LauncherLog.write("launcher stage: registering the menu reading fonts from \(directory.path)")
		let urls: [URL]
		do {
			urls = try MenuFontRegistration.faceURLs(fontsDirectory: directory)
		} catch {
			LauncherLog.write("ERROR: menu reading fonts not registered: \(error); the tray menu keeps the system font")
			return
		}
		let outcomes = MenuFontRegistration.register(urls)
		for outcome in outcomes {
			if case let .refused(url, code) = outcome {
				LauncherLog.write("ERROR: Core Text refused the menu reading font \(url.path) (error \(code.map(String.init) ?? "none"))")
			}
		}
		menuFontFiles = MenuFontRegistration.held(outcomes)
		LauncherLog.write(
			"launcher stage: \(menuFontFiles.count) of \(urls.count) menu reading font(s) registered for the session"
		)
	}

	/// Releases the session's menu reading-font faces this launch holds.
	private func unregisterMenuFonts() {
		guard !menuFontFiles.isEmpty else { return }
		LauncherLog.write("launcher stage: unregistering \(menuFontFiles.count) menu reading font(s)")
		var released = 0
		for url in menuFontFiles {
			let result = MenuFontRegistration.sessionUnregistrar(url)
			if result.succeeded {
				released += 1
			} else {
				LauncherLog.write("ERROR: Core Text kept the menu reading font \(url.path) (error \(result.errorCode.map(String.init) ?? "none"))")
			}
		}
		menuFontFiles = []
		LauncherLog.write("launcher stage: \(released) menu reading font(s) unregistered")
	}

	/// Starts the retained Sparkle controller of a packaged app.
	@MainActor
	private func startSparkleUpdater() {
		// Lua owns the check cadence; Sparkle handles authenticated installation.
		// Prove the consent policy before starting the localized user driver.
		// The feed delegate serves the channel selected in the menu.
		let userDriver = CatalogUpdateUserDriver(
			textsProvider: { LauncherLocalization.load().flatMap(UpdatePromptTexts.init(localization:)) },
			presenter: UpdatePromptPanel(),
			currentVersion: { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" },
			log: { LauncherLog.write($0) }
		)
		let sparkle = SPUUpdater(
			hostBundle: Bundle.main,
			applicationBundle: Bundle.main,
			userDriver: userDriver,
			delegate: updateChannelFeed
		)
		// A persisted Sparkle preference overrides the bundle's default.
		sparkle.automaticallyChecksForUpdates = false
		if let refusal = UpdateConsentPolicy.refusal(for: sparkle) {
			LauncherLog.write("ERROR: Sparkle updater not started: \(refusal)")
		} else {
			do {
				try sparkle.start()
				updater = sparkle
				updaterCommandRouter.bind(sparkle, channelSelector: updateChannelFeed, installConsent: userDriver)
				LauncherLog.write("launcher stage: Sparkle updater wired (+\(elapsedMilliseconds()) ms)")
			} catch {
				let failure = error as NSError
				LauncherLog.write("ERROR: Sparkle updater could not start: \(failure.domain) \(failure.code)")
			}
		}
	}

	/// Routes the private menu commands to the retained Sparkle controller.
	func application(_ application: NSApplication, open urls: [URL]) {
		for url in urls where updaterCommandRouter.route(url) {
			LauncherLog.write("accepted native updater command \(UpdaterCommandRouter.loggedPath(url))")
		}
	}

	/// Starts Hammerspoon without registering the remap guardian. The driver
	/// registers it through the headless `--register-remap-guardian` role, and
	/// only once it has read « Ergopti uses Karabiner » = on: while it is off
	/// no new Background Item is registered. Turning it off later does not
	/// unregister one registered earlier.
	func startManagedHammerspoon(at hsBinary: String) {
		LauncherLog.write(
			"launcher stage: remap guardian registration left to the driver's Karabiner switch"
		)
		replaceStaleEmbeddedRuntimes { [weak self] in
			self?.launchHammerspoon(at: hsBinary, remapGuardianStatus: .notRequested)
		}
	}

	/// Ends every embedded runtime this launcher did not start, then proceeds.
	/// Only the embedded bundle identity is scanned, so a Hammerspoon the user
	/// installed is never touched. Runs after the sole-launcher lock, so a
	/// runtime found here has no live launcher of its own.
	/// - Parameter proceed: Starts this launcher's own runtime.
	private func replaceStaleEmbeddedRuntimes(then proceed: @escaping () -> Void) {
		let running = runningApplicationsReader(kEmbeddedHammerspoonBundleId)
		let stalePids = Set(staleEmbeddedRuntimes(
			running.map {
				RunningRuntimeCandidate(processIdentifier: $0.processIdentifier, bundleIdentifier: $0.bundleIdentifier)
			},
			trackedChild: hsApplication?.processIdentifier
		))
		let stale = running.filter { stalePids.contains($0.processIdentifier) }
		guard !stale.isEmpty else {
			proceed()
			return
		}
		for application in stale {
			LauncherLog.write("replacing a leftover embedded Hammerspoon (pid \(application.processIdentifier))")
			application.terminate()
		}
		waitForStaleRuntimes(
			stale,
			deadline: Date().addingTimeInterval(endingBounds.leftover),
			then: proceed
		)
	}

	/// Polls the terminated runtimes, force-terminating any past the grace period.
	/// - Parameters:
	///   - stale: Runtimes asked to terminate.
	///   - deadline: End of their grace period.
	///   - proceed: Starts this launcher's own runtime.
	private func waitForStaleRuntimes(
		_ stale: [NSRunningApplication],
		deadline: Date,
		then proceed: @escaping () -> Void
	) {
		let alive = stale.filter { !$0.isTerminated }
		if alive.isEmpty {
			LauncherLog.write("launcher stage: leftover embedded Hammerspoon ended")
			proceed()
			return
		}
		if Date() >= deadline {
			for application in alive {
				LauncherLog.write(
					"leftover embedded Hammerspoon pid \(application.processIdentifier) ignored terminate; forcing it"
				)
				application.forceTerminate()
			}
			proceed()
			return
		}
		DispatchQueue.main.asyncAfter(deadline: .now() + kStaleRuntimePoll.seconds) { [weak self] in
			self?.waitForStaleRuntimes(stale, deadline: deadline, then: proceed)
		}
	}

	/// Defers a quit from outside (Sparkle's relaunch, a logout, osascript) until
	/// the booted runtime has run its controlled exit: a plain terminate ran only
	/// its inert shutdown callback, left the LLM helpers and the detached MLX
	/// server running and lost its shutdown log (MLC-002). Its own deadline
	/// ([ui] user_quit_deadline_ms) plus a margin bounds the wait.
	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
		if quitHandshakePending { return .terminateLater }
		guard hsBootstrapReady, let application = hsApplication, !application.isTerminated else {
			return .terminateNow
		}
		return beginQuitHandshake(runtimePid: application.processIdentifier)
	}

	/// Asks the booted runtime for its controlled exit and defers the quit until
	/// it exits or its bound passes.
	/// - Parameter runtimePid: Process id of the booted embedded runtime.
	/// - Returns: `.terminateLater`, answered through the termination replier.
	func beginQuitHandshake(runtimePid: pid_t) -> NSApplication.TerminateReply {
		if quitHandshakePending { return .terminateLater }
		quitHandshakePending = true
		applicationIsTerminating = true
		LauncherLog.write(
			"quit requested from outside; asking embedded Hammerspoon pid \(runtimePid) for its controlled exit"
		)
		quitRequestPoster(runtimePid)
		DispatchQueue.main.asyncAfter(deadline: .now() + endingBounds.quit) { [weak self] in
			guard let self, self.quitHandshakePending else { return }
			LauncherLog.write("embedded Hammerspoon did not finish its controlled exit in time; quitting anyway")
			self.finishQuitHandshake()
		}
		return .terminateLater
	}

	/// Answers the deferred quit once, after the runtime exited or its bound passed.
	private func finishQuitHandshake() {
		guard quitHandshakePending else { return }
		quitHandshakePending = false
		terminationReplier(true)
	}

	func applicationWillTerminate(_ notification: Notification) {
		applicationIsTerminating = true
		LauncherLog.write("applicationWillTerminate; stopping embedded Hammerspoon")
		cancelEmbeddedHammerspoonExitMonitoring()
		// Forward the quit to the child so Hammerspoon shuts down cleanly.
		if let application = hsApplication, !application.isTerminated {
			application.terminate()
		}
		// The DispatchSource cancel handler is asynchronous. Explicitly relinquish
		// the logger socket while AppKit is still alive instead of assuming process
		// teardown will eventually run the worker's deinitializer.
		loggerWorker?.stop()
		loggerWorker = nil
		childActivity.release()
		unregisterMenuFonts()
	}




	// =====================================
	// ===== 2.2) Hammerspoon Discovery ====
	// =====================================

	// Locate the embedded Hammerspoon binary inside our bundle. The build
	// script places it under Contents/Frameworks, named by identifiers.json
	// (app.engine_bundle, app.engine_executable), so it does not pollute
	// Contents/MacOS (which Apple reserves for the host executable).
	private func locateEmbeddedHammerspoonBinary() -> String? {
		let bundlePath = Bundle.main.bundlePath
		let candidate = "\(bundlePath)/Contents/Frameworks/\(Identifiers.App.engineBundle)/Contents/MacOS/"
			+ Identifiers.App.engineExecutable
		return FileManager.default.isExecutableFile(atPath: candidate) ? candidate : nil
	}

	// Full path to the bundled init.lua that Hammerspoon reads via MJConfigFile.
	// MJConfigFile is the actual preference key HS uses (see variables.m); the
	// directory is derived from the file path by HS internally, so every Lua
	// require() and hs.configdir resolve correctly from this single override.
	private func bundledConfigDir() -> String {
		switch luaSource {
		case let .packaged(configDir), let .developer(_, configDir):
			return configDir
		case let .refused(reason):
			// finishLaunchingAsSoleLauncher() stops on a refusal before any caller.
			preconditionFailure("Lua source refused before launch: \(reason)")
		}
	}

	private func bundledInitLuaPath() -> String {
		return bundledConfigDir() + "/init.lua"
	}

	/// Seeds MJConfigFile with this launcher's init.lua and logs it.
	private func seedHammerspoonConfig() {
		hammerspoonConfigSeeder(bundledInitLuaPath())
		LauncherLog.write("launcher stage: \(kHammerspoonConfigKey) seeded to \(bundledInitLuaPath())")
	}




	// =====================================
	// ===== 2.3) Hammerspoon Lifecycle ====
	// =====================================

	// Launch the embedded Hammerspoon through Launch Services. A nested AppKit
	// bundle cannot be bootstrapped reliably by executing its inner Mach-O: on
	// headless and fresh sessions it may receive a clean termination request
	// before setup.lua loads. NSWorkspace supplies the application launch context
	// while the returned NSRunningApplication preserves the fused lifecycle.
	func launchHammerspoon(
		at binaryPath: String,
		remapGuardianStatus: RemapGuardianRegistrationStatus = .notRequested
	) {
		guard let launcherPath = Bundle.main.executablePath,
			!launcherPath.isEmpty,
			let launcherIdentity = launcherIdentityReader(launcherPath)
		else {
			fail("Running launcher executable identity is unavailable.")
			return
		}
		// A report left by an earlier launch would be misattributed to this one.
		guard fatalReportStore.clear() else {
			fail("Stale embedded fatal report \(fatalReportStore.path) could not be removed.")
			return
		}
		guard let activeLoggerWorker = loggerWorker ?? loggerWorkerFactory() else {
			fail("Native runtime logger transport could not be started.")
			return
		}
		loggerWorker = activeLoggerWorker
		LauncherLog.write(
			"launcher stage: native logger worker bound on loopback port \(activeLoggerWorker.endpoint.port)"
		)
		// From the configure handshake on, a late ACK counts against the Lua
		// transport's stall budget: keep App Nap off until the child is gone.
		childActivity.hold()
		hsLaunchContext = (binaryPath, remapGuardianStatus)
		hsLogFolderRefusal = nil
		activeLoggerWorker.setConfigureRefusalHandler { [weak self] failure in
			let record = {
				guard let self else { return }
				self.hsLogFolderRefusal = failure
				LauncherLog.write("embedded Hammerspoon log folder refused: \(failure.diagnostic)")
			}
			if Thread.isMainThread { record() }
			else { DispatchQueue.main.async(execute: record) }
		}
		activeLoggerWorker.setBootstrapReadyHandler { [weak self] in
			let markReady = {
				guard let self else { return }
				self.hsBootstrapReady = true
				LauncherLog.write(
					"embedded Hammerspoon bootstrap logger configured (+\(self.elapsedMilliseconds()) ms)"
				)
				self.schedulePreviousCopyRetirement()
			}
			if Thread.isMainThread { markReady() }
			else { DispatchQueue.main.async(execute: markReady) }
		}

		// Inherit our environment and add a marker the bundled Lua config can
		// optionally read to know it is running under the Ergopti launcher.
		let keyboardGeometry: KeyboardGeometryMap
		do {
			keyboardGeometry = try keyboardGeometryReader()
		} catch {
			loggerWorker?.stop()
			loggerWorker = nil
			childActivity.release()
			fail("Native keyboard geometry could not be captured.")
			return
		}
		// Part of the launcher authority the runtime requires whole (launcher_environment.lua).
		guard let updateConsentToken = updaterCommandRouter.childConsentToken else {
			loggerWorker?.stop()
			loggerWorker = nil
			childActivity.release()
			fail("The update consent token could not be drawn from the system random generator.")
			return
		}
		var env = launcherChildEnvironment(
			base: ProcessInfo.processInfo.environment,
			launcherPid: ProcessInfo.processInfo.processIdentifier,
			launcherBundleId: Bundle.main.bundleIdentifier,
			loggerEndpoint: activeLoggerWorker.endpoint,
			keyboardGeometry: keyboardGeometry,
			developerSourceRoot: luaSource.developerRoot,
			updateConsentToken: updateConsentToken
		)
		env["ERGOPTI_LAUNCHER_VERSION"]       = bundleVersionString()
		env["ERGOPTI_CONFIG_DIR"]             = bundledConfigDir()
		env["ERGOPTI_PATHS_FILE"]             = managedPathsFile()
		env["ERGOPTI_LAUNCHER_EXECUTABLE"]     = launcherPath
		// The driver installs a chosen release beside the bundle: it refuses up front when this account cannot
		// write there (the Sparkle rule the relocation reads), instead of failing after the download.
		env[kBundleUpdatableEnvironment] = UserOwnedLocationRelocation.updatableByUser(Bundle.main.bundlePath) ? "1" : "0"
		// A copy the relocation left that only an administrator can remove: the driver says so once.
		if let leftover = UserOwnedLocationRelocation.leftoverToAnnounce { env[kLeftoverCopyEnvironment] = leftover }
		else { env.removeValue(forKey: kLeftoverCopyEnvironment) }
		env["ERGOPTI_REMAP_GUARDIAN_STATUS"]  = remapGuardianStatus.rawValue
		env[kFatalReportEnvironment]          = fatalReportStore.path
		env[kLauncherLogEnvironment]          = LauncherLog.filePath
		env.removeValue(forKey: "ERGOPTI_LAUNCHER_DEVICE")
		env.removeValue(forKey: "ERGOPTI_LAUNCHER_INODE")
		env["ERGOPTI_LAUNCHER_DEVICE"] = launcherIdentity.device
		env["ERGOPTI_LAUNCHER_INODE"] = launcherIdentity.inode
		guard let applicationURL = embeddedApplicationBundleURL(binaryPath: binaryPath) else {
			loggerWorker?.stop()
			loggerWorker = nil
			childActivity.release()
			fail("Embedded runtime application bundle path is invalid.")
			return
		}

		LauncherLog.write("launcher stage: child environment exports \(launcherEnvironmentKeySummary(env))")
		let configuration = embeddedApplicationOpenConfiguration(environment: env)
		LauncherLog.write("launcher stage: launch requested for \(applicationURL.path)")
		applicationLauncher(applicationURL, configuration) { [weak self] application, error in
			let finishLaunch = {
				guard let self else { return }
				guard let application else {
					self.loggerWorker?.stop()
					self.loggerWorker = nil
					self.childActivity.release()
					self.fail(
						"Failed to launch the embedded runtime: "
							+ (error?.localizedDescription ?? "Launch Services returned no application.")
					)
					return
				}
				self.trackEmbeddedHammerspoon(
					application,
					applicationURL: applicationURL,
					guardianStatus: remapGuardianStatus
				)
			}
			if Thread.isMainThread { finishLaunch() }
			else { DispatchQueue.main.async(execute: finishLaunch) }
		}
	}

	func trackEmbeddedHammerspoon(
		_ application: NSRunningApplication,
		applicationURL: URL,
		guardianStatus: RemapGuardianRegistrationStatus
	) {
		hsApplication = application
		LauncherLog.write(
			"embedded Hammerspoon launched at \(applicationURL.path) "
				+ "(pid \(application.processIdentifier), +\(elapsedMilliseconds()) ms)"
		)
		guard !application.isTerminated else {
			hsApplication = nil
			handleEmbeddedHammerspoonExit(
				.unavailable(errorCode: ESRCH),
				guardianStatus: guardianStatus
			)
			return
		}
		guard beginEmbeddedHammerspoonExitMonitoring(
			processIdentifier: application.processIdentifier,
			guardianStatus: guardianStatus
		) else { return }
		LauncherLog.write(
			"launcher startup complete: exit monitoring attached to pid \(application.processIdentifier) "
				+ "(+\(elapsedMilliseconds()) ms)"
		)
		// Close the launch-completion-to-kqueue race without fabricating success.
		// Once the monitor is attached, every later exit edge carries a real status.
		guard !application.isTerminated else {
			cancelEmbeddedHammerspoonExitMonitoring()
			hsApplication = nil
			handleEmbeddedHammerspoonExit(
				.unavailable(errorCode: ESRCH),
				guardianStatus: guardianStatus
			)
			return
		}
	}

	/// Acquires the authoritative kernel status stream for one embedded process.
	@discardableResult
	func beginEmbeddedHammerspoonExitMonitoring(
		processIdentifier: pid_t,
		guardianStatus: RemapGuardianRegistrationStatus
	) -> Bool {
		cancelEmbeddedHammerspoonExitMonitoring()
		hsExitMonitorGeneration &+= 1
		let generation = hsExitMonitorGeneration
		guard let monitor = processExitMonitorFactory(processIdentifier, { [weak self] exit in
			DispatchQueue.main.async {
				self?.finishEmbeddedHammerspoonExitMonitoring(
					exit,
					guardianStatus: guardianStatus,
					generation: generation
				)
			}
		}) else {
			fail(
				"Embedded runtime exit-status monitoring could not attach to process "
					+ "\(processIdentifier)."
			)
			return false
		}
		hsExitMonitor = monitor
		return true
	}

	private func finishEmbeddedHammerspoonExitMonitoring(
		_ exit: EmbeddedProcessExit,
		guardianStatus: RemapGuardianRegistrationStatus,
		generation: UInt64
	) {
		guard generation == hsExitMonitorGeneration, hsExitMonitor != nil else { return }
		let monitor = hsExitMonitor
		hsExitMonitor = nil
		monitor?.cancel()
		hsApplication = nil
		LauncherLog.write(
			"embedded Hammerspoon terminated \(embeddedProcessExitDescription(exit)) "
				+ "(bootstrap logger configured: \(hsBootstrapReady), +\(elapsedMilliseconds()) ms)"
		)
		handleEmbeddedHammerspoonExit(exit, guardianStatus: guardianStatus)
	}

	private func cancelEmbeddedHammerspoonExitMonitoring() {
		hsExitMonitorGeneration &+= 1
		let monitor = hsExitMonitor
		hsExitMonitor = nil
		monitor?.cancel()
	}

	/// Surfaces unexpected child death with the exact independent guardian state.
	func handleEmbeddedHammerspoonExit(
		_ exit: EmbeddedProcessExit,
		guardianStatus: RemapGuardianRegistrationStatus
	) {
		// The child is gone; a bootstrap retry below holds the activity again.
		childActivity.release()
		guard !applicationIsTerminating else {
			// A quit from outside waited for this exit: answer it now.
			if quitHandshakePending {
				LauncherLog.write("embedded Hammerspoon finished its controlled exit; quitting")
				finishQuitHandshake()
				return
			}
			applicationTerminator(self)
			return
		}
		// A refused log folder is deterministic: a retry would fail identically,
		// and the child exit status cannot say why (Hammerspoon reports 0 even
		// after Lua calls os.exit(1)). Name the folder and the cause instead.
		if !hsBootstrapReady, let refusal = hsLogFolderRefusal {
			fail(
				"Log folder refused: \(refusal.diagnostic).",
				alertText: logFolderRefusalAlertText(refusal, localization: LauncherLocalization.load())
			)
			return
		}
		// Checked before the clean-exit branch: exit status 0 after the logger
		// handshake is also what a fatal Lua abort looks like, and treating it as
		// a Quit made v0.0.0-dev.128 vanish with no dialog and no log.
		if let report = fatalReportStore.read() {
			let localization = LauncherLocalization.load()
			fail(
				report.diagnostic,
				alertText: embeddedFatalAlertText(
					report,
					logPath: LauncherLog.filePath,
					localization: localization
				),
				title: embeddedFatalAlertTitle(report, localization: localization)
			)
			return
		}
		if case .exited(code: 0) = exit, hsBootstrapReady {
			applicationTerminator(self)
			return
		}
		if case .exited(code: 0) = exit,
			!hsBootstrapRecoveryUsed,
			let launchContext = hsLaunchContext
		{
			hsBootstrapRecoveryUsed = true
			hsBootstrapReady = false
			LauncherLog.write(
				"embedded Hammerspoon exited before bootstrap readiness; retrying once"
			)
			// Another launcher may have rewritten the preference meanwhile.
			seedHammerspoonConfig()
			launchHammerspoon(
				at: launchContext.binaryPath,
				remapGuardianStatus: launchContext.guardianStatus
			)
			return
		}

		fail(
			"Embedded runtime stopped unexpectedly \(embeddedProcessExitDescription(exit)). "
				+ remapGuardianExitDiagnostic(guardianStatus)
		)
	}

	private func remapGuardianExitDiagnostic(
		_ status: RemapGuardianRegistrationStatus
	) -> String {
		switch status {
		case .ready:
			return "The independent remap guardian is enforcing \(Identifiers.App.displayName) remap revocation."
		case .requiresApproval:
			return "The independent remap guardian requires user approval; \(Identifiers.App.displayName) rules remain inert."
		case .unavailable:
			return "The independent remap guardian is unavailable; \(Identifiers.App.displayName) rules remain inert."
		case .notRequested:
			return "The remap guardian is registered by the driver only while \(Identifiers.App.displayName) uses Karabiner."
		}
	}




	// ===================================
	// ===== 2.4) Failure handling =======
	// ===================================

	// Surface a fatal error to the user before quitting; running with no
	// Hammerspoon to spawn means the .app is broken and we must not pretend
	// otherwise (fail-fast principle from copilot-instructions.md).
	//
	// Also persisted to LauncherLog (F-MED-30) — the NSAlert is the only
	// diagnostic surface in an interactive session, but a headless/automated
	// launch (Sparkle's silent-update relaunch, a CI smoke test, a script
	// wrapping the app) never sees it. Without a durable artifact a failure in
	// that context left literally nothing to investigate after the fact.
	//
	// The alert chrome and any cause-specific text come from the bundled locale
	// catalog. When that catalog is itself unreadable (a damaged bundle), the
	// English developer diagnostic is shown instead: the documented pre-i18n
	// fatal-modal exception.
	private func fail(_ message: String, alertText: String? = nil, title: String? = nil) {
		if let fatalReporter {
			fatalReporter(message)
			return
		}

		LauncherLog.write("FATAL: \(message)")

		let localization = LauncherLocalization.load()
		let alert = NSAlert()
		// A runtime stop brings its own title; every other failure is a failed start.
		alert.messageText = title ?? localization?.text("launcher.fatal.title") ?? kFatalBootTitleFallback
		alert.informativeText = alertText ?? message
		alert.alertStyle = .critical
		alert.addButton(withTitle: localization?.text("launcher.fatal.quit") ?? "Quit")
		// The launcher runs as an accessory app that was never activated after
		// launch; without this the modal can open behind the frontmost window,
		// which to the user is indistinguishable from no dialog at all.
		// Activation alone brings it forward: no level keeps it above other apps.
		NSApp.activate(ignoringOtherApps: true)
		alert.runModal()
		NSApp.terminate(nil)
	}

	private func bundleVersionString() -> String {
		let info = Bundle.main.infoDictionary
		let short  = info?["CFBundleShortVersionString"] as? String
		let build  = info?["CFBundleVersion"]            as? String
		return [short, build].compactMap { $0 }.joined(separator: "+")
	}
}




// =====================================
// =====================================
// ======= 3/ App Bootstrap ============
// =====================================
// =====================================

// The launcher binary also serves every headless native lease role.
// Branch before touching NSApplication, CFPreferences or Sparkle so a helper
// spawned by Hammerspoon owns no GUI/application lifecycle.
installPrivateProcessUmask()

// Explicit diagnostic only. The genuine signed helper query refuses unavailable profiles before admin staging.
if OwnedVirtualHIDDaemonReportMainOperation.handles(arguments: CommandLine.arguments) {
	let reportResult = DispatchSemaphore(value: 0)
	DispatchQueue.global(qos: .userInitiated).async {
		// Darwin.exit never returns: the main thread pumps the run loop until it ends the process.
		Darwin.exit(OwnedVirtualHIDDaemonReportMainOperation.run(arguments: CommandLine.arguments))
	}
	while reportResult.wait(timeout: .now() + 0.02) == .timedOut { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02)) }
}

// The user's confirmed first install of the owned runtime (Tap-Holds row), behind the administrator prompt.
if OwnedRuntimeInstallMainOperation.handles(arguments: CommandLine.arguments) {
	let installResult = DispatchSemaphore(value: 0)
	DispatchQueue.global(qos: .userInitiated).async {
		// Darwin.exit never returns: the main thread pumps the run loop until it ends the process.
		Darwin.exit(OwnedRuntimeInstallMainOperation.run(arguments: CommandLine.arguments))
	}
	while installResult.wait(timeout: .now() + 0.02) == .timedOut { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02)) }
}


if OwnedSuspendedImageGuardian.handles(arguments: CommandLine.arguments) {
	Darwin.exit(OwnedSuspendedImageGuardian.run(arguments: CommandLine.arguments))
}

if ManagedOllamaAPIWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(ManagedOllamaAPIWorker.run(arguments: CommandLine.arguments))
}

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
if OwnedListenerEventFixture.handles(arguments: CommandLine.arguments) {
	Darwin.exit(OwnedListenerEventFixture.run(arguments: CommandLine.arguments))
}
if ManagedOllamaListenerFixture.handles(arguments: CommandLine.arguments) {
	Darwin.exit(ManagedOllamaListenerFixture.run(arguments: CommandLine.arguments))
}
#endif

if ManagedPTYWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(ManagedPTYWorker.run(arguments: CommandLine.arguments))
}

if ReleaseRenameWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(ReleaseRenameWorker.run(arguments: CommandLine.arguments))
}

if ManagedBootstrapDownload.handles(arguments: CommandLine.arguments) {
	guard ManagedCertificateAuthorities.dropInheritedTrustVariables() else { Darwin.exit(78) }
	Darwin.exit(ManagedBootstrapDownload.run(arguments: CommandLine.arguments))
}

if ManagedHTTPWorker.handles(arguments: CommandLine.arguments) {
	guard ManagedCertificateAuthorities.dropInheritedTrustVariables() else { Darwin.exit(78) }
	Darwin.exit(ManagedHTTPWorker.run(arguments: CommandLine.arguments))
}

if ManagedProxyRouteWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(ManagedProxyRouteWorker.run(arguments: CommandLine.arguments))
}

if OwnedAutomationQueryWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(OwnedAutomationQueryWorker.run(arguments: CommandLine.arguments))
}

if OwnedProgramWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(OwnedProgramWorker.run(arguments: CommandLine.arguments))
}

if InputSourceUpgradeWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(InputSourceUpgradeWorker.run(arguments: CommandLine.arguments))
}

if InputSourceSelectionWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(InputSourceSelectionWorker.run(arguments: CommandLine.arguments))
}

if KeyboardSourceProbeWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(KeyboardSourceProbeWorker.run(arguments: CommandLine.arguments))
}

if NumberRowSourceProbeWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(NumberRowSourceProbeWorker.run(arguments: CommandLine.arguments))
}

if LoginStartupWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(LoginStartupWorker.run(arguments: CommandLine.arguments))
}

if InputMonitoringAccessWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(InputMonitoringAccessWorker.run(arguments: CommandLine.arguments))
}

if PrivacyAccessWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(PrivacyAccessWorker.run(arguments: CommandLine.arguments))
}

// The permissions assistant's drag icon: an accessory process holding one
// borderless panel over the assistant's guided row until its parent lets go.
if PermissionDragPanel.handles(arguments: CommandLine.arguments) {
	Darwin.exit(PermissionDragPanel.run(arguments: CommandLine.arguments))
}

if UninstallWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(UninstallWorker.run(arguments: CommandLine.arguments))
}

if KeychainTokenWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(KeychainTokenWorker.run(arguments: CommandLine.arguments))
}

if ScreenVisionWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(ScreenVisionWorker.run(arguments: CommandLine.arguments))
}

if KarabinerLeaseWorker.handles(arguments: CommandLine.arguments) {
	Darwin.exit(KarabinerLeaseWorker.run(arguments: CommandLine.arguments))
}

// The owned runtime's capture stream and, through it, its Console user server
// (ADR 011, decision 8). It authenticates the installed runtime itself and
// refuses with a closed status when none is installed, so reaching it changes
// nothing for a Mac without the owned runtime.
if InstalledPhysicalSourceBridge.handles(arguments: CommandLine.arguments) {
	Darwin.exit(InstalledPhysicalSourceBridge.run())
}

// MJConfigFile is seeded only once this process holds the sole-launcher lock
// (finishLaunchingAsSoleLauncher) and again before each runtime launch: an
// early write here let a second launcher repoint the running copy's runtime at
// its own bundle before finding the lock held (MLC-001).

let app      = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
