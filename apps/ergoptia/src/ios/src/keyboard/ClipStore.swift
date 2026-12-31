// apps/ergoptia/src/ios/src/keyboard/ClipStore.swift

import Foundation
import ImageIO
import KeyboardCore
import UIKit
import UniformTypeIdentifiers

/// The copies of iOS, and those the keyboard keeps in its files.
@MainActor
enum ClipStore {
	/// How applications say that a text is private, a convention of the managers of passwords (nspasteboard.org).
	private static let concealed = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
	/// The count of the copies of iOS when it was read last: a copy is read once, since iOS tells the user each time.
	private static let counted = "clipCount"

	static let files = try! ClipFiles(
		Store.files, ClipFiles.Vault(closed: Vault.closed, opened: Vault.opened, protection: .completeFileProtection))

	static var now: Double { Date().timeIntervalSinceReferenceDate }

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
		let folder = files.folder(isPrivate: isSensitive)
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
		UIPasteboard.general.setData(try Data(contentsOf: files.file(picture), options: .alwaysMapped), forPasteboardType: picture.type)
		UserDefaults.standard.set(UIPasteboard.general.changeCount, forKey: counted)
	}

	/// A picture as small as its card.
	static func small(_ picture: Clips.Picture, side: CGFloat) -> UIImage? {
		guard let source = CGImageSourceCreateWithURL(files.file(picture) as CFURL, nil) else { return nil }
		let options: [CFString: Any] = [
			kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
			kCGImageSourceThumbnailMaxPixelSize: Int(side)
		]
		return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
	}
}
