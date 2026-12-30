// tools/mutation/swift/module/MacBundle.swift
//
// The main bundle of a program laid out as a Mac application. Foundation on Linux
// looks for its own layout only, so a launcher a test copies into an application
// would not find the description beside it, and would refuse everything read there.

import Darwin
import Foundation

private let program = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe")).map { URL(fileURLWithPath: $0) }

/// The application whose Contents/MacOS holds this program, or nil for a plain program.
private let macApplication: Bundle? = {
	guard let folder = program?.deletingLastPathComponent() else { return nil }
	let contents = folder.deletingLastPathComponent()
	guard folder.lastPathComponent == "MacOS", contents.lastPathComponent == "Contents" else { return nil }
	return Bundle(path: contents.deletingLastPathComponent().path)
}()

extension Bundle {
	static var main: Bundle { macApplication ?? programBundle() }
	var executableURL: URL? { self === macApplication ? program : bundleExecutable(self) }
	var executablePath: String? { executableURL?.path }
}
