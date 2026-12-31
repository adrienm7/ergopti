// Sources/ErgoptiPlus/UninstallWorker.swift

// ==============================================================================
// MODULE: Confirmed Application Uninstall Worker
// DESCRIPTION:
// Moves only its own validated application bundle to the Trash after an explicit
// stdin commit and a clean kernel-observed parent exit. Personal data is retained,
// unless the user chose to erase everything: then the application folders, its
// preferences and its Keychain credentials are removed after the bundle.
// ==============================================================================

import AppKit
import Darwin
import Foundation
import Security
import ServiceManagement

/// A failed ownership proof never authorizes filesystem removal.
enum UninstallFailure: Error {
	case invalidBundle, invalidProtocol, parentExit, activeLease, guardian, ownedRuntime
}

/// The Ergopti-owned Karabiner runtime (ADR 011) keeps root-owned files and two
/// launchd jobs outside the application bundle. Trashing the bundle alone would
/// leave them running from a copy nothing owns any more, so the uninstall retires
/// them first, under one administrator prompt, and refuses to go on without it.
///
/// The pqrs VirtualHIDDevice system extension is deliberately not touched: it is
/// shared with every Karabiner on the Mac, and removing a system extension needs the
/// user's own approval in System Settings.
enum OwnedRuntimeUninstall {
	/// The root-owned folder that holds the Runtime and the helper's transaction ledgers.
	static let ownedFolder = "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)"
	static let runtimeDirectory = "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)/Runtime"
	/// The ledgers a first install leaves when it stops half-way: the install journal
	/// (OwnedRuntimeInstallJournal), which the next helper's exclusive create refuses to find, and the two plist
	/// ledgers (OwnedRuntimeCorePlistCustody.Job.core and .virtualHID), which name the plists the stale step removes,
	/// so a helper that found one would read it as debt and stop at cleanup pending. The install journal is listed
	/// last: it is removed last, so an interrupted retirement is still seen as debt.
	static let staleLedgers = [".runtime-service-journal", ".runtime-vhid-service-journal", ".runtime-install-journal"]
	/// The helper's copy stage, `.runtime-install-` and an upper-case UUID (OwnedRuntimeFirstInstallOwner). The
	/// shell's own staged helper, `.runtime-installer-<UUID>`, does not match it.
	static let installStagePattern = ".runtime-install-????????-????-????-????-????????????"
	/// The step a ledger held open by a live helper refuses at: another install is still running.
	static let busyStep = "install_busy"
	/// The Core job, which the first install refuses to find already on disk.
	static let coreJob: (label: String, plist: String) =
		(Identifiers.ServiceLabels.macosCore, "/Library/LaunchDaemons/\(Identifiers.ServiceLabels.macosCore).plist")
	/// Label and property list of each job the owned installer registers.
	static let jobs: [(label: String, plist: String)] = [
		coreJob,
		(Identifiers.ServiceLabels.macosVirtualHid, "/Library/LaunchDaemons/\(Identifiers.ServiceLabels.macosVirtualHid).plist"),
	]

	/// The root-owned folders of the runtimes before the application-named one: 1.1.x's (ErgoptiPlus) and the
	/// 16.3.0-ergopti.8 dev runtime's (Ergopti), each with its Runtime and RemapRuntime trees, its ledgers and any
	/// abandoned `.runtime-installer-<UUID>` stage.
	static let formerFolders = kMacOSFormerOwnedRuntimeSystemFolderNames.map { "/Library/Application Support/" + $0 }
	/// The jobs those runtimes registered, under their former labels. All must go before the rebuilt runtime's
	/// jobs start: a former Core still holds the keyboards, and two VirtualHIDDevice jobs would race for pqrs'
	/// daemon.
	static let formerJobs: [(label: String, plist: String)] = [
		Identifiers.MacosFormer.coreLabel, Identifiers.MacosFormer.virtualHidLabel,
		Identifiers.MacosFormer.interimCoreLabel, Identifiers.MacosFormer.interimVirtualHidLabel,
	].map { ($0, "/Library/LaunchDaemons/\($0).plist") }

	/// True when any owned runtime file is present, however partly, the former runtime's included.
	/// - Parameter exists: Path probe, injectable for tests.
	static func installed(exists: (String) -> Bool) -> Bool {
		return exists(runtimeDirectory) || jobs.contains(where: { exists($0.plist) }) || formerInstalled(exists: exists)
	}

	/// True when a runtime of the builds before the Ergoptia rename is still on disk.
	/// - Parameter exists: Path probe, injectable for tests.
	static func formerInstalled(exists: (String) -> Bool) -> Bool {
		return formerFolders.contains(where: exists) || formerJobs.contains(where: { exists($0.plist) })
	}

	/// Retires the runtime the builds before the Ergoptia rename installed (1.1.x to 1.2.0): each former job is
	/// booted out by its label when loaded and its job file removed, then the whole former folder goes, a link in
	/// its place refusing at `former_runtime`. It runs in the same administrator shell as the install, so the
	/// user meets one prompt. Each step ends with `; ` for the program that follows.
	static func formerRuntimeProgram() -> String {
		var steps = ["task_step=former_runtime"]
		for job in formerJobs {
			steps.append("if /bin/launchctl print system/\(job.label) >/dev/null 2>&1; then /bin/launchctl bootout system/\(job.label); fi")
			steps.append("/bin/rm -f \(job.plist)")
		}
		for folder in formerFolders {
			steps.append("if [ -L '\(folder)' ]; then exit 77; fi")
			steps.append("/bin/rm -rf '\(folder)'")
		}
		return steps.map { $0 + "; " }.joined()
	}

	/// Stops each job by its label, removes its job file, then removes the Runtime folder. It names only the
	/// constants above and holds no caller-supplied text; a job that is not loaded is skipped by an explicit test,
	/// not by ignoring a failed `bootout`.
	/// - Parameter retired: The jobs to retire.
	/// - Returns: The steps, in order, each one shell command.
	static func retirementSteps(_ retired: [(label: String, plist: String)]) -> [String] {
		var steps: [String] = []
		for job in retired {
			steps.append("if /bin/launchctl print system/\(job.label) >/dev/null 2>&1; then /bin/launchctl bootout system/\(job.label); fi")
			steps.append("/bin/rm -f \(job.plist)")
		}
		steps.append("/bin/rm -rf '\(runtimeDirectory)'")
		return steps
	}

	/// The one fixed shell command run with administrator rights, which fails at the first error.
	static func script() -> String {
		return (["set -e"] + retirementSteps(jobs)).joined(separator: "; ") + "; " + formerRuntimeProgram()
	}

	/// Retires what an earlier install left at the Runtime path before the first install runs: the helper refuses
	/// an existing Runtime or Core job by design, and the driver offers the install only when an installed file is
	/// missing or unreadable, so a half-published or older Runtime refused every retry at `refused-destination`
	/// with no way out (field report 2026-11-23). It retires both owned jobs and the Runtime folder with the
	/// uninstall's own steps. The VirtualHIDDevice job goes too: the first-install helper refuses a loaded one
	/// (`OwnedRuntimeVirtualHIDProvisionOwner`, `.destination`) after it has published the files and started the
	/// Core, so every reinstall over a complete install, the one the identity refusal offers, ended
	/// `files-published-service-cleanup-pending` (field report 2026-12-16). Each step ends with `; ` for the staged
	/// program that follows.
	///
	/// It then retires the transaction an earlier helper left (stale_install). Field report 2026-11-24: an install
	/// that stopped after its publication intent kept `.runtime-install-journal`, which no helper ever recovers
	/// (its rollback refuses a published transaction), so once the Runtime was retired every helper refused at its
	/// exclusive journal create (`refused-cleanupPending` at OwnedRuntimeInstallJournal.swift:94) and the user was
	/// stuck. Removing it is safe only when no helper holds it: a live helper keeps it open for its whole
	/// transaction, so the shell first asks `lsof`, before it stops anything, and refuses (status 77) at
	/// `install_busy` unless lsof answers 1 (no process has it open), so a missing lsof refuses too, and when a
	/// ledger is not a plain file; a stage that is not a plain folder refuses at `stale_install`. The runtime of the
	/// builds before the Ergoptia rename (former_runtime) is retired right after that check, so a busy install
	/// refuses before anything, the former runtime included, is stopped.
	static func staleRuntimeProgram() -> String {
		let busy = staleLedgers.map { ledger in
			"task_debt='\(ownedFolder)/\(ledger)'; if [ -e \"$task_debt\" ] || [ -L \"$task_debt\" ]; then "
				+ "[ -f \"$task_debt\" ] && [ ! -L \"$task_debt\" ] || exit 77; task_held=0; "
				+ "/usr/sbin/lsof -t -- \"$task_debt\" >/dev/null 2>&1 || task_held=$?; [ \"$task_held\" = 1 ] || exit 77; fi; "
		}.joined()
		let stages = "for task_stage in '\(ownedFolder)'/\(installStagePattern); do "
			+ "if [ -e \"$task_stage\" ] || [ -L \"$task_stage\" ]; then "
			+ "[ -d \"$task_stage\" ] && [ ! -L \"$task_stage\" ] || exit 77; /bin/rm -rf \"$task_stage\"; fi; done; "
		let ledgers = staleLedgers.map { "/bin/rm -f '\(ownedFolder)/\($0)'; " }.joined()
		return "task_step=\(busyStep); " + busy + formerRuntimeProgram()
			+ "task_step=stale_runtime; " + retirementSteps(jobs).map { $0 + "; " }.joined()
			+ "task_step=stale_install; " + stages + ledgers
	}

	/// Starts the Core job after a service repair that succeeded. The helper of a runtime up to .11 leaves a loaded
	/// job as it is, and launchd starts nothing at boot from the plist that runtime installed: after a Mac restart
	/// its Core stayed stopped, and no repair started it (issue 122). kickstart refuses a job that already runs,
	/// so its status decides nothing here: the driver's next admission reads whether the Core runs.
	static func coreStartProgram() -> String {
		"if [ \"$task_status\" = 0 ]; then /bin/launchctl kickstart system/\(Identifiers.ServiceLabels.macosCore) >/dev/null 2>&1 || :; fi; "  // system-api: a command of launchd
	}

	/// The AppleScript that asks macOS for the administrator prompt.
	static func appleScript() -> String {
		return "do shell script \"\(script())\" with administrator privileges"
	}

	/// Retires the owned runtime when it is installed.
	/// - Parameters:
	///   - exists: Path probe.
	///   - runAsAdministrator: Runs the AppleScript; throws or returns false on refusal.
	static func retire(
		exists: (String) -> Bool,
		runAsAdministrator: (String) throws -> Bool
	) throws {
		guard installed(exists: exists) else { return }
		guard try runAsAdministrator(appleScript()) else { throw UninstallFailure.ownedRuntime }
	}
}

/// The erase-everything choice names the folders the driver resolved (its
/// configuration, logs, cache and support root, overrides included). The worker
/// does not trust that list: it removes a folder only when the folder is an
/// absolute, normalized path strictly inside the home folder, is a real directory
/// owned by this user (never a link), and is named after the application, current
/// or former, so a configuration folder the user pointed at ~/Documents is never
/// emptied. What it refuses or fails to remove is reported, never skipped.
struct UninstallDataRemaining: Error {
	let paths: [String]
}

enum UninstallDataErasure {
	/// The most folders one uninstall may name.
	static let maximumFolders = 8

	/// Folder names the application owns: the current one, its lower-case XDG form, and every former name.
	static var applicationFolderNames: Set<String> {
		Set([kAppFolderName, kAppFolderName.lowercased()] + kMacOSFormerAppFolderNames)
	}

	/// Files macOS keeps for the bundle identifier, as the Homebrew cask zap lists them.
	/// - Parameter home: The home folder.
	static func bundleIdentifierPaths(home: String) -> [String] {
		return [
			"\(home)/Library/Preferences/\(kErgoptiBundleId).plist",
			"\(home)/Library/Caches/\(kErgoptiBundleId)",
			"\(home)/Library/HTTPStorages/\(kErgoptiBundleId)",
		]
	}

	/// True when a caller-named folder may be erased at all, before any file is read.
	/// - Parameters:
	///   - path: The folder the driver named.
	///   - home: The absolute home folder.
	static func admits(_ path: String, home: String) -> Bool {
		guard home.hasPrefix("/"), home != "/", path.hasPrefix(home + "/"),
			!path.hasSuffix("/"),
			(path as NSString).standardizingPath == path,
			!path.contains("\0")
		else { return false }
		return applicationFolderNames.contains((path as NSString).lastPathComponent)
	}

	/// Erases every admitted folder, the bundle-identifier files and the Keychain credentials.
	/// - Parameters:
	///   - folders: The folders the driver named.
	///   - home: The absolute home folder.
	///   - inspect: lstat probe: nil when absent, else (is a directory, owned by this user).
	///   - remove: Removes one path permanently.
	///   - deleteCredentials: Deletes every Keychain item of the application; false on failure.
	/// - Throws: UninstallDataRemaining naming every path or store left behind.
	static func erase(
		folders: [String],
		home: String,
		inspect: (String) -> (directory: Bool, owned: Bool)?,
		remove: (String) throws -> Void,
		deleteCredentials: () -> Bool
	) throws {
		var remaining: [String] = []
		for folder in folders {
			guard admits(folder, home: home) else { remaining.append(folder); continue }
			guard let found = inspect(folder) else { continue }
			guard found.directory, found.owned else { remaining.append(folder); continue }
			do { try remove(folder) } catch { remaining.append(folder) }
		}
		for path in bundleIdentifierPaths(home: home) where inspect(path) != nil {
			do { try remove(path) } catch { remaining.append(path) }
		}
		if !deleteCredentials() { remaining.append(kKeychainTokenService) }
		if !remaining.isEmpty { throw UninstallDataRemaining(paths: remaining) }
	}

	/// Deletes every generic password of the token service, one item per call until none is left.
	/// - Parameter delete: SecItemDelete over the service query.
	static func deleteKeychainItems(delete: () -> OSStatus) -> Bool {
		for _ in 0..<256 {
			let status = delete()
			if status == errSecItemNotFound { return true }
			if status != errSecSuccess { return false }
		}
		return false
	}
}

/// Revalidates the immutable bundle target without following aliases or accepting
/// a source checkout. Environment identity comes from the running outer launcher.
func validateUninstallBundle(
	bundle: URL,
	bundleIdentifier: String?,
	environment: [String: String],
	expectedIdentity: (device: String, inode: String)?
) throws {
	let executable = bundle.appendingPathComponent("Contents/MacOS/Ergoptia").path
	var attributes = stat()
	guard bundleIdentifier == kErgoptiBundleId,
		bundle.pathExtension == "app",
		bundle.resolvingSymlinksInPath().path == bundle.path,
		environment["ERGOPTI_LAUNCHER_EXECUTABLE"] == executable,
		let expectedIdentity,
		expectedIdentity.device == environment["ERGOPTI_LAUNCHER_DEVICE"],
		expectedIdentity.inode == environment["ERGOPTI_LAUNCHER_INODE"],
		Darwin.lstat(executable, &attributes) == 0,
		(attributes.st_mode & S_IFMT) == S_IFREG,
		String(attributes.st_dev) == expectedIdentity.device,
		String(attributes.st_ino) == expectedIdentity.inode
	else { throw UninstallFailure.invalidBundle }
	var ancestor = bundle
	while ancestor.path != "/" {
		let marker = ancestor.appendingPathComponent(".git").path
		if Darwin.lstat(marker, &attributes) == 0 { throw UninstallFailure.invalidBundle }
		if errno != ENOENT { throw UninstallFailure.invalidBundle }
		ancestor.deleteLastPathComponent()
	}
}

/// STOPPED precedes record retirement, so a clean driver exit may briefly race
/// the already-fenced worker's final unlink. Never delete its record ourselves.
func waitForUninstallLeaseRetirement(
	isEmpty: () throws -> Bool,
	now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
	pause: () -> Void = { usleep(LauncherTimings.uninstallLeasePoll.microseconds) },
	timeout: TimeInterval = 5
) throws -> Bool {
	let deadline = now() + timeout
	while try !isEmpty() {
		guard now() < deadline else { return false }
		pause()
	}
	return true
}

/// Orders all destructive work behind both authorization and exact clean exit.
func performConfirmedUninstall(
	validate: () throws -> Void,
	authorize: () throws -> Bool,
	waitForCleanExit: () -> Bool,
	checkLeaseRetirement: () throws -> Void = {},
	retireOwnedRuntime: () throws -> Void = {},
	unregister: () throws -> Void,
	trash: () throws -> Void,
	eraseData: () throws -> Void = {}
) throws {
	try validate()
	guard try authorize() else { throw UninstallFailure.invalidProtocol }
	guard waitForCleanExit() else { throw UninstallFailure.parentExit }
	try validate()
	try checkLeaseRetirement()
	try retireOwnedRuntime()
	try unregister()
	try validate()
	try trash()
	// Only once the application itself is gone: a refused step above keeps every file.
	try eraseData()
}

/// Pins the callback result across the kernel monitor's background queue.
final class UninstallExitObservation {
	private let lock = NSLock()
	private let semaphore = DispatchSemaphore(value: 0)
	private var result: EmbeddedProcessExit?

	func receive(_ result: EmbeddedProcessExit) {
		lock.lock()
		self.result = result
		lock.unlock()
		semaphore.signal()
	}

	/// Whether the watched process ended by itself, without an error, in time.
	func wait(seconds: TimeInterval = 60) -> Bool {
		guard semaphore.wait(timeout: .now() + seconds) == .success else { return false }
		lock.lock()
		defer { lock.unlock() }
		return result == .exited(code: 0)
	}
}

/// Headless role of the signed launcher; no caller-selected deletion path exists.
enum UninstallWorker {
	static let keepDataFlag = "--uninstall"
	static let eraseAllFlag = "--uninstall-erase-all"

	static func handles(arguments: [String]) -> Bool {
		let flag = arguments.dropFirst().first
		return flag == keepDataFlag || flag == eraseAllFlag
	}

	/// The erase-everything request: its incomplete-erasure text and its folders, or nil for keep-data.
	/// - Returns: nil for a malformed vector, else (erase, incomplete text, folders).
	static func parse(arguments: [String]) -> (erase: Bool, incomplete: String, folders: [String])? {
		guard arguments.count >= 4 else { return nil }
		if arguments[1] == keepDataFlag { return arguments.count == 4 ? (false, "", []) : nil }
		guard arguments[1] == eraseAllFlag, arguments.count >= 6,
			arguments.count - 5 <= UninstallDataErasure.maximumFolders else { return nil }
		return (true, arguments[4], Array(arguments[5...]))
	}

	/// Says it is ready, then waits for the one word that authorizes the removal.
	/// - Parameters:
	///   - input: Where the driver writes COMMIT, or closes to give up.
	///   - seconds: How long the driver has.
	static func receivesCommit(input: Int32, output: FileHandle, seconds: TimeInterval = 30) throws -> Bool {
		let expected = Data("COMMIT\n".utf8)
		try output.write(contentsOf: Data("READY\n".utf8))
		var message = Data()
		let deadline = ProcessInfo.processInfo.systemUptime + seconds
		while message.count < expected.count {
			let remaining = deadline - ProcessInfo.processInfo.systemUptime
			guard remaining > 0 else { return false }
			var event = pollfd(fd: input, events: Int16(POLLIN), revents: 0)
			let ready = Darwin.poll(&event, 1, Int32(remaining * 1000))
			if ready < 0 && errno == EINTR { continue }
			guard ready > 0 else { return false }
			var byte: UInt8 = 0
			guard Darwin.read(input, &byte, 1) == 1 else { return false }
			message.append(byte)
			if byte == 10 { break }
		}
		guard message == expected else { return false }
		try output.write(contentsOf: Data("ACK\n".utf8))
		return true
	}

	/// Whether no keyboard session is recorded any more. An unreadable or foreign record folder is never empty.
	static func holdsNoLease(_ records: String) throws -> Bool {
		var attributes = stat()
		if Darwin.lstat(records, &attributes) != 0 {
			if errno == ENOENT { return true }
			throw UninstallFailure.activeLease
		}
		guard attributes.st_mode & S_IFMT == S_IFDIR,
			attributes.st_uid == getuid() else { throw UninstallFailure.activeLease }
		return try FileManager.default.contentsOfDirectory(atPath: records).isEmpty
	}

	/// What stands at a path, a link never followed: nil when nothing does.
	static func inspect(_ path: String) -> (directory: Bool, owned: Bool)? {
		var attributes = stat()
		guard Darwin.lstat(path, &attributes) == 0 else { return nil }
		return ((attributes.st_mode & S_IFMT) == S_IFDIR, attributes.st_uid == getuid())
	}

	/// Runs a program to its end, silently: true only when it ended by itself without an error.
	static func succeeds(_ program: String, _ arguments: [String]) throws -> Bool {
		let process = Process()
		process.executableURL = URL(fileURLWithPath: program)
		process.arguments = arguments
		process.standardOutput = FileHandle.nullDevice
		process.standardError = FileHandle.nullDevice
		try process.run()
		process.waitUntilExit()
		return process.terminationReason == .exit && process.terminationStatus == 0
	}

	/// The text under the alert's title. When the application is gone, it names what is left to remove by hand.
	/// - Parameters:
	///   - refused: The driver's text for an uninstall that kept everything.
	///   - incomplete: The driver's text for an incomplete erasure, with `{1}` in place of the list.
	static func explanation(for error: Error, refused: String, incomplete: String) -> String {
		guard let remaining = error as? UninstallDataRemaining else { return refused }
		return incomplete.replacingOccurrences(of: "{1}", with: remaining.paths.joined(separator: "\n"))
	}

	static func run(arguments: [String]) -> Int32 {
		guard let request = parse(arguments: arguments) else { return 64 }
		let bundle = Bundle.main.bundleURL.standardizedFileURL
		let executable = bundle.appendingPathComponent("Contents/MacOS/Ergoptia").path
		let environment = ProcessInfo.processInfo.environment
		let expectedIdentity = launcherExecutableFileIdentity(at: executable)
		let observation = UninstallExitObservation()
		guard getppid() > 1, let monitor = makeEmbeddedProcessExitMonitor(
			processIdentifier: getppid(), completion: observation.receive
		) else { return 70 }
		defer { monitor.cancel() }

		do {
			try performConfirmedUninstall(validate: {
				try validateUninstallBundle(bundle: bundle,
					bundleIdentifier: Bundle.main.bundleIdentifier,
					environment: environment, expectedIdentity: expectedIdentity)
			}, authorize: {
				try receivesCommit(input: STDIN_FILENO, output: .standardOutput)
			}, waitForCleanExit: { observation.wait() }, checkLeaseRetirement: {
				let records = LeaseGuardianPaths().records
				guard try waitForUninstallLeaseRetirement(isEmpty: { try holdsNoLease(records) }) else { throw UninstallFailure.activeLease }
			}, retireOwnedRuntime: {
				try OwnedRuntimeUninstall.retire(exists: { inspect($0) != nil }, runAsAdministrator: { try succeeds("/usr/bin/osascript", ["-e", $0]) })
			}, unregister: {
				guard removeLegacyRemapGuardian(executablePath: executable) else {
					throw UninstallFailure.guardian
				}
				if #available(macOS 13.0, *) {
					let login = SMAppService.mainApp
					if login.status == .enabled || login.status == .requiresApproval { try login.unregister() }
					let service = SMAppService.agent(plistName: kRemapGuardianPlistName)
					if service.status != .notRegistered { try service.unregister() }
				}
			}, trash: {
				try FileManager.default.trashItem(at: bundle, resultingItemURL: nil)
			}, eraseData: {
				guard request.erase else { return }
				let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
				try UninstallDataErasure.erase(folders: request.folders, home: home, inspect: inspect, remove: { path in
					try FileManager.default.removeItem(atPath: path)
				}, deleteCredentials: {
					UninstallDataErasure.deleteKeychainItems(delete: {
						SecItemDelete([
							kSecClass: kSecClassGenericPassword,
							kSecAttrService: kKeychainTokenService,
						] as CFDictionary)
					})
				})
			})
			LauncherLog.write(request.erase
				? "Confirmed uninstall completed; personal data erased"
				: "Confirmed uninstall completed; personal data retained")
			return 0
		} catch {
			LauncherLog.write("Uninstall refused: \(error)")
			let app = NSApplication.shared
			app.setActivationPolicy(.accessory)
			app.activate(ignoringOtherApps: true)
			let alert = NSAlert()
			alert.messageText = arguments[2]
			alert.informativeText = explanation(for: error, refused: arguments[3], incomplete: request.incomplete)
			alert.alertStyle = .critical
			alert.runModal()
			return 70
		}
	}
}
