// apps/ergoptia/src/ios/src/core/OwnFile.swift

import Foundation

/// The files the keyboard writes for itself. A damaged one never stops it: it is put aside under another name, never
/// written over, and the keyboard starts without it.
public enum OwnFile {

	/// What a file holds, or nil when it does not exist or was put aside.
	/// - Parameters:
	///   - understand: Reads its content, and throws when it is damaged.
	///   - tell: Is told the name of the damaged file and the one it is kept under, nil when it cannot be moved: a folder
	///     where nothing moves takes no new file either, so the damaged one is not written over.
	public static func read<Content>(
		_ file: URL, tell: (_ damaged: String, _ aside: String?) -> Void, understand: (Data) throws -> Content
	) -> Content? {
		guard FileManager.default.fileExists(atPath: file.path) else { return nil }
		do { return try understand(Data(contentsOf: file)) } catch {
			tell(file.lastPathComponent, try? putAside(file).lastPathComponent)
			return nil
		}
	}

	/// Moves a file to the first free name: « learned.tsv.corrupt », « learned.tsv.corrupt.1 »…, as on the computers.
	static func putAside(_ file: URL) throws -> URL {
		let folder = file.deletingLastPathComponent()
		let name = file.lastPathComponent + ".corrupt"
		var aside = folder.appendingPathComponent(name)
		var count = 0
		while FileManager.default.fileExists(atPath: aside.path) {
			count += 1
			aside = folder.appendingPathComponent("\(name).\(count)")
		}
		try FileManager.default.moveItem(at: file, to: aside)
		return aside
	}
}
