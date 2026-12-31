// apps/ergoptia/src/ios/src/keyboard/ClipStore.swift

import Foundation
import ImageIO
import KeyboardCore
import UIKit
import UniformTypeIdentifiers

/// The copies in the folder of the keyboard: the plain ones in a file, the private ones encrypted in another, and each
/// picture in its own, which is never read whole to be shown.
@MainActor
enum ClipStore {
	/// How applications say that a text is private, a convention of the managers of passwords (nspasteboard.org).
	private static let concealed = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
	/// The count of the copies of iOS when it was read last: a copy is read once, since iOS tells the user each time.
	private static let counted = "clipCount"
	/// The moment of the last copy used or refused, which the bar offers no more.
	private static let closed = "clipOfferedUntil"

	/// The pictures, and those marked as private, which no backup of iOS takes.
	private static let (folder, privateFolder): (URL, URL) = (made(in: Store.ownFolder), made(in: Store.apartFolder))

	private static func made(in place: URL) -> URL {
		let folder = place.appendingPathComponent("pictures")
		try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		return folder
	}

	private static var plainFile: URL { Store.ownFolder.appendingPathComponent("clips.json") }
	private static var privateFile: URL { Store.apartFolder.appendingPathComponent("private.bin") }

	static func file(_ picture: Clips.Picture) -> URL {
		let own = privateFolder.appendingPathComponent(picture.file)
		return FileManager.default.fileExists(atPath: own.path) ? own : folder.appendingPathComponent(picture.file)
	}

	static func read(_ settings: Settings) throws -> Clips {
		func list(_ data: Data) throws -> [Clips.Clip] { try JSONDecoder().decode([Clips.Clip].self, from: data) }
		// Asked in the app since they were written. The plain ones go with their dates, and the pinned ones stay.
		Store.forget(privateFile, asked: settings.forgottenCopies)
		for end in [settings.forgottenCopies, Clips.Limits(settings).end(Date())] { forgetDamaged(end) }
		var kept = Store.kept(plainFile) { try list($0) } ?? []
		// Closed with a key that is gone, they can be read no more; what opens and holds no list is damaged.
		kept += Store.kept(privateFile) { try Vault.opened($0).map { try list($0) } ?? [] } ?? []
		var clips = try Clips(
			kept.sorted { $0.at > $1.at }, limits: .init(settings), rules: ClipRules(json: Store.data("clipboard.json")), now: now)
		clips.offeredUntil = UserDefaults.standard.double(forKey: closed)
		return clips
	}

	/// Forgets the damaged lists written before a date: they hold copied texts, and stay no longer than those.
	static func forgetDamaged(_ end: Date?) {
		guard let end else { return }
		for file in [plainFile, privateFile] {
			do { try UserFile.forgetAside(file, writtenBy: end) } catch { Store.log.error("a damaged list is not forgotten: \(error)") }
		}
	}

	static var now: Double { Date().timeIntervalSinceReferenceDate }

	/// Keeps what the bar may no more offer.
	static func close(_ clips: Clips) { UserDefaults.standard.set(clips.offeredUntil, forKey: closed) }

	static func save(_ clips: Clips) throws {
		close(clips)
		let (hidden, plain) = (clips.all.filter { $0.isSensitive == true }, clips.all.filter { $0.isSensitive != true })
		try JSONEncoder().encode(plain).write(to: plainFile, options: .atomic)
		if hidden.isEmpty {
			if FileManager.default.fileExists(atPath: privateFile.path) { try FileManager.default.removeItem(at: privateFile) }
		} else {
			try Vault.closed(JSONEncoder().encode(hidden)).write(to: privateFile, options: [.atomic, .completeFileProtection])
		}
		// The pictures of a damaged list are not known: they stay with it.
		if !UserFile.aside(plainFile).isEmpty { return }
		for folder in [folder, privateFolder] {
			for file in try FileManager.default.contentsOfDirectory(atPath: folder.path) where !clips.files.contains(file) {
				try FileManager.default.removeItem(at: folder.appendingPathComponent(file))
			}
		}
	}

	/// The bytes the copies take.
	static func weight(_ clips: Clips) -> Int {
		let files = [plainFile, privateFile].compactMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }
		return (files + clips.all.compactMap { $0.picture?.bytes }).reduce(0, +)
	}

	// ======= Copies of iOS =======

	/// Whether something was copied since the last time.
	static var isNew: Bool { UIPasteboard.general.changeCount != UserDefaults.standard.integer(forKey: counted) }

	/// What was copied elsewhere.
	enum Copy {
		case text(String)
		case picture(Clips.Picture)
	}

	/// Reads what was copied last. A picture comes later: iOS writes it in a file, so that its weight never enters memory.
	/// - Parameter add: Keeps the copy, and is told whether its application marked it as private.
	static func take(keepsPictures: Bool, _ add: @escaping @MainActor (_ copy: Copy, _ isSensitive: Bool) -> Void) {
		let board = UIPasteboard.general
		UserDefaults.standard.set(board.changeCount, forKey: counted)
		let isSensitive = board.contains(pasteboardTypes: concealed)
		if board.hasStrings, let text = board.string { return add(.text(text), isSensitive) }
		guard keepsPictures, board.hasImages, let source = board.itemProviders.first,
			let type = source.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) ?? false })
		else { return }
		let folder = isSensitive ? privateFolder : folder
		source.loadFileRepresentation(forTypeIdentifier: type) { @Sendable file, _ in
			guard let file else { return }
			// The file of iOS goes with this call.
			let name = "\(UUID().uuidString).\(file.pathExtension)"
			let own = folder.appendingPathComponent(name)
			guard (try? FileManager.default.copyItem(at: file, to: own)) != nil else { return }
			let bytes = (try? own.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
			Task { @MainActor in add(.picture(Clips.Picture(file: name, type: type, bytes: bytes)), isSensitive) }
		}
	}

	/// Puts a picture back among the copies of iOS, for the application to paste: a keyboard may insert none itself.
	static func copy(_ picture: Clips.Picture) throws {
		// Mapped, its bytes are read as they are taken, not all at once.
		UIPasteboard.general.setData(try Data(contentsOf: file(picture), options: .alwaysMapped), forPasteboardType: picture.type)
		UserDefaults.standard.set(UIPasteboard.general.changeCount, forKey: counted)
	}

	/// Empties the clipboard of iOS itself.
	/// - Parameter all: The copies kept: a picture comes back from there, never held in memory.
	/// - Returns: What puts its content back, unless something was copied since; nil when it held nothing.
	static func emptyBoard(_ all: [Clips.Clip]) -> (@MainActor () -> Void)? {
		let board = UIPasteboard.general
		guard board.numberOfItems > 0 else { return nil }
		let picture = board.hasStrings || isNew ? nil : all.first?.picture
		let items = !board.hasImages ? board.items : board.string.map { [[UTType.utf8PlainText.identifier: $0]] } ?? []
		board.items = []
		let count = board.changeCount
		UserDefaults.standard.set(count, forKey: counted)
		return {
			guard UIPasteboard.general.changeCount == count else { return }
			if let picture {
				do { try copy(picture) } catch { Store.log.error("the last picture is not put back: \(error)") }
			} else if !items.isEmpty {
				// On this phone alone: how far the first copy could go is not known.
				UIPasteboard.general.setItems(items, options: [.localOnly: true])
				UserDefaults.standard.set(UIPasteboard.general.changeCount, forKey: counted)
			}
		}
	}

	/// A picture as small as its card.
	static func small(_ picture: Clips.Picture, side: CGFloat) -> UIImage? {
		guard let source = CGImageSourceCreateWithURL(file(picture) as CFURL, nil) else { return nil }
		let options: [CFString: Any] = [
			kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
			kCGImageSourceThumbnailMaxPixelSize: Int(side)
		]
		return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
	}
}
