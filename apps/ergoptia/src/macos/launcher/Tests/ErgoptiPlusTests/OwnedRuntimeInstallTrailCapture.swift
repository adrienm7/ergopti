// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallTrailCapture.swift

// ==============================================================================
// MODULE: Owned Runtime Install Trail Capture
// DESCRIPTION:
// Reads the steps an install helper names on its error output: a report from a
// user's Mac holds nothing else to say where it stopped.
// ==============================================================================

import Darwin
import Foundation

/// Runs the body and answers its result with the steps it wrote, in order.
func capturingInstallTrail<T>(_ body: () throws -> T) throws -> (result: T, trail: [String]) {
	let file = FileManager.default.temporaryDirectory.appendingPathComponent("trail " + UUID().uuidString)
	defer { try? FileManager.default.removeItem(at: file) }
	let output = Darwin.open(file.path, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC | O_APPEND, 0o600)
	guard output >= 0 else { throw POSIXError(.EIO) }
	defer { Darwin.close(output) }
	fflush(nil)
	let original = fcntl(STDERR_FILENO, F_DUPFD_CLOEXEC, 3)
	guard original >= 0, dup2(output, STDERR_FILENO) == STDERR_FILENO else { throw POSIXError(.EIO) }
	defer { _ = dup2(original, STDERR_FILENO); Darwin.close(original) }
	let result = try body()
	let prefix = "OWNED_RUNTIME_INSTALL_TRAIL|"
	let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
	return (result, lines.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) })
}
