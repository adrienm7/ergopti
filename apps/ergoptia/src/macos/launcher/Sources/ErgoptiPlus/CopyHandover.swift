// Sources/ErgoptiPlus/CopyHandover.swift

// ==============================================================================
// MODULE: Copy Handover
// DESCRIPTION:
// Ends this launcher and opens another copy of the app: the bundle that was just
// renamed, or the copy in the user's own Applications folder.
//
// FEATURES & RATIONALE:
// 1. The app forbids several instances (LSMultipleInstancesProhibited), so
//    Launch Services never starts a copy while this process runs. Asked to, it
//    answers without an error with THIS process, under a new instance request
//    too. The launcher took that answer for a start and exited: an update from a
//    version under the former name left nothing running (measured on macOS
//    15, 2026-12-23).
// 2. A detached shell waits for the end of this process, then opens the copy.
//    Nothing of the app can do it, since the app must have ended.
// 3. A refused opening is tried again, and its last failure is written to the
//    launcher log: no other trace of it would exist.
// ==============================================================================

import Darwin
import Foundation

/// The start of another copy of this app in place of this one.
enum CopyHandover {
	/// Waits for process $1 to end, then has $2 open the bundle $3; $4 is the launcher log.
	/// The openings are a second apart: Launch Services can still be retiring the ended process.
	static let script = """
		while kill -0 "$1" 2>/dev/null; do /bin/sleep 0.1; done
		for attempt in 1 2 3 4 5; do
			failure=$("$2" "$3" 2>&1) && exit 0
			/bin/sleep 1
		done
		printf '%s\\n' "ERROR: the copy at $3 could not be opened: $failure" >> "$4"
		exit 1
		"""

	/// The program that opens a bundle through Launch Services.
	static let systemOpener = "/usr/bin/open"

	/// Starts the shell that opens a bundle once a process has ended.
	/// - Parameters:
	///   - path: The bundle to open.
	///   - pid: The process to wait for.
	///   - opener: The program given the bundle (injectable for tests).
	///   - log: The file that receives a last failure.
	/// - Returns: The running shell.
	static func arm(path: String, after pid: pid_t, opener: String = systemOpener, log: String) throws -> Process {
		let shell = Process()
		shell.executableURL = URL(fileURLWithPath: "/bin/sh")
		shell.arguments = ["-c", script, "copy-handover", String(pid), opener, path, log]
		shell.standardInput = FileHandle.nullDevice
		shell.standardOutput = FileHandle.nullDevice
		shell.standardError = FileHandle.nullDevice
		try shell.run()
		return shell
	}

	/// Ends this process and opens another copy of the app in its place.
	/// - Parameter path: The bundle to open.
	static func exitAndOpen(_ path: String) -> Never {
		do {
			let shell = try arm(path: path, after: getpid(), log: LauncherLog.filePath)
			LauncherLog.write("copy handover: shell \(shell.processIdentifier) opens \(path) once this launcher has ended")
			Darwin.exit(0)
		} catch {
			LauncherLog.write("ERROR: the copy at \(path) could not be opened: \(error.localizedDescription)")
			Darwin.exit(1)
		}
	}
}
