// Tests/ErgoptiPlusTests/OwnedRuntimeFixtureDirectory.swift
// Physical temporary parents for owned-runtime custody fixtures.
import Darwin
import Foundation

enum OwnedRuntimeFixtureDirectory {
	enum Failure: Error { case unresolved }

	/// Creates a fresh directory whose every component is a real directory and
	/// whose path Foundation leaves as it is. A Mac's temporary folder is really
	/// below /private/var, and standardizedFileURL and resolvingSymlinksInPath
	/// strip that /private: what is left goes through the /var alias, which
	/// O_NOFOLLOW custody refuses. The launcher is never installed there, so
	/// these fixtures then live in the caches of the user instead.
	static func create() throws -> URL {
		let caches = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")
		guard let root = physical(FileManager.default.temporaryDirectory) ?? physical(caches) else { throw Failure.unresolved }
		let parent = root.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
		return parent
	}
	/// The POSIX realpath of a folder, or nil when Foundation would spell it in another way.
	private static func physical(_ folder: URL) -> URL? {
		guard let resolved = Darwin.realpath(folder.path, nil) else { return nil }
		defer { free(resolved) }
		let path = String(cString: resolved)
		let url = URL(fileURLWithPath: path, isDirectory: true)
		return url.standardizedFileURL.path == path && url.resolvingSymlinksInPath().path == path ? url : nil
	}
}
