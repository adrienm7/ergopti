// apps/ergoptia/src/ios/src/core/UserFile.swift

import Foundation

/// A file of what the user chose or taught. A damaged one never stops the keyboard: it is set aside under another name, for
/// nothing of the user is erased in silence, and the keyboard goes on without it.
public enum UserFile {
	private static let mark = "damaged"

	/// What a file holds, or nil when there is none, when it does not open or when it is damaged.
	/// - Parameters:
	///   - movesAside: Whether a damaged file is set aside: not by who may only read it.
	///   - failed: Told what is wrong, and where the file is now; nil when it stays where it was.
	///   - parse: Reads its content, or throws when it is damaged.
	public static func read<Content>(
		_ file: URL, movesAside: Bool = true, failed: (Error, URL?) -> Void, _ parse: (Data) throws -> Content
	) -> Content? {
		guard FileManager.default.fileExists(atPath: file.path) else { return nil }
		let data: Data
		// A file that does not open is not damaged: iOS closes some while the phone is locked. It stays, for the next time.
		do { data = try Data(contentsOf: file) } catch {
			failed(error, nil)
			return nil
		}
		do { return try parse(data) } catch {
			failed(error, movesAside ? setAside(file) : nil)
			return nil
		}
	}

	/// Moves a file under the first free name; an earlier one stays where it is.
	private static func setAside(_ file: URL) -> URL? {
		var place = file.appendingPathExtension(mark)
		var count = 1
		while FileManager.default.fileExists(atPath: place.path) {
			count += 1
			place = file.appendingPathExtension("\(mark)-\(count)")
		}
		do { try FileManager.default.moveItem(at: file, to: place) } catch { return nil }
		return place
	}

	/// The damaged versions of a file that were set aside.
	public static func aside(_ file: URL) -> [URL] {
		let folder = file.deletingLastPathComponent()
		let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
		return names.filter { $0.hasPrefix("\(file.lastPathComponent).\(mark)") }.sorted().map(folder.appendingPathComponent)
	}

	/// Forgets what was written before this date, set aside or not.
	public static func forget(_ file: URL, writtenBy date: Date) throws { try forget([file] + aside(file), date) }

	/// The same for the damaged versions alone.
	public static func forgetAside(_ file: URL, writtenBy date: Date) throws { try forget(aside(file), date) }

	private static func forget(_ files: [URL], _ date: Date) throws {
		for file in files where FileManager.default.fileExists(atPath: file.path) {
			let written = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
			if let written, written <= date { try FileManager.default.removeItem(at: file) }
		}
	}

	/// The text of a file, or an error when it is none.
	public static func text(_ data: Data) throws -> String {
		guard let text = String(data: data, encoding: .utf8) else { throw KeyboardDataError("no text") }
		return text
	}
}
