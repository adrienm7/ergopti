// apps/ergoptia/src/ios/src/core/ClipFiles.swift

import Foundation

/// The copies in the folder of the keyboard: the plain ones in a file, the private ones encrypted in another, and each
/// picture in its own, which is never read whole to be shown.
public struct ClipFiles: Sendable {
	/// How the private copies are written: with a key of the device, which the system holds.
	public struct Vault: Sendable {
		let closed: @Sendable (Data) throws -> Data
		/// Nil when the key is another one: what was closed can be read no more.
		let opened: @Sendable (Data) -> Data?
		let protection: Data.WritingOptions

		public init(
			closed: @escaping @Sendable (Data) throws -> Data, opened: @escaping @Sendable (Data) -> Data?, protection: Data.WritingOptions
		) { (self.closed, self.opened, self.protection) = (closed, opened, protection) }
	}

	private let files: KeyboardFiles
	private let vault: Vault
	/// Where the pictures are, and those marked as private, which no backup takes.
	private let folder, privateFolder: URL

	public init(_ files: KeyboardFiles, _ vault: Vault) throws {
		(self.files, self.vault) = (files, vault)
		(folder, privateFolder) = (files.own.appendingPathComponent("pictures"), files.apart.appendingPathComponent("pictures"))
		for folder in [folder, privateFolder] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
	}

	private var plainFile: URL { files.own.appendingPathComponent("clips.json") }
	private var privateFile: URL { files.apart.appendingPathComponent("private.bin") }

	/// Where a picture goes.
	public func folder(isPrivate: Bool) -> URL { isPrivate ? privateFolder : folder }

	public func file(_ picture: Clips.Picture) -> URL {
		let own = privateFolder.appendingPathComponent(picture.file)
		return FileManager.default.fileExists(atPath: own.path) ? own : folder.appendingPathComponent(picture.file)
	}

	public func read(_ settings: Settings, now: Date) throws -> Clips {
		// Asked in the app since they were written. The plain ones go with their dates, and the pinned ones stay.
		files.forget(privateFile, asked: settings.forgottenCopies)
		for end in [settings.forgottenCopies, Clips.Limits(settings).end(now)] { forgetDamaged(end) }
		let kept = files.kept(plainFile) { try list($0) } ?? []
		// Closed with a key that is gone, they can be read no more; what opens and holds no list is damaged.
		let hidden = files.kept(privateFile, hidden)
		var clips = try Clips(
			(kept + (hidden ?? [])).sorted { $0.at > $1.at }, limits: .init(settings), rules: ClipRules(json: files.carried.data("clipboard.json")),
			now: now.timeIntervalSinceReferenceDate)
		clips.isPartial = hidden == nil && FileManager.default.fileExists(atPath: privateFile.path)
		return clips
	}

	private func list(_ data: Data) throws -> [Clips.Clip] { try JSONDecoder().decode([Clips.Clip].self, from: data) }

	private func hidden(_ data: Data) throws -> [Clips.Clip] { try vault.opened(data).map(list) ?? [] }

	/// Forgets the damaged lists written before a date: they hold copied texts, and stay no longer than those.
	public func forgetDamaged(_ end: Date?) {
		for file in [plainFile, privateFile] { files.forgetAside(file, asked: end) }
	}

	public func save(_ clips: Clips) throws {
		var hidden = clips.all.filter { $0.isSensitive == true }
		try JSONEncoder().encode(clips.all.filter { $0.isSensitive != true }).write(to: plainFile, options: .atomic)
		if clips.isPartial {
			// The phone was locked when they were read. While it still is they stay, with their pictures.
			guard let closed = try? Data(contentsOf: privateFile) else { return }
			let here = Set(hidden.map(\.id))
			hidden += try self.hidden(closed).filter { !here.contains($0.id) }
		}
		if !hidden.isEmpty {
			try vault.closed(JSONEncoder().encode(hidden)).write(to: privateFile, options: vault.protection.union(.atomic))
		} else if FileManager.default.fileExists(atPath: privateFile.path) {
			try FileManager.default.removeItem(at: privateFile)
		}
		// The pictures of a damaged list are not known: they stay with it.
		if [plainFile, privateFile].contains(where: { !UserFile.aside($0).isEmpty }) { return }
		let pictures = clips.files.union(hidden.compactMap { $0.picture?.file })
		for folder in [folder, privateFolder] {
			for file in try FileManager.default.contentsOfDirectory(atPath: folder.path) where !pictures.contains(file) {
				try FileManager.default.removeItem(at: folder.appendingPathComponent(file))
			}
		}
	}

	/// The bytes the copies take.
	public func weight(_ clips: Clips) -> Int {
		let lists = [plainFile, privateFile].compactMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int }
		return (lists + clips.all.compactMap { $0.picture?.bytes }).reduce(0, +)
	}
}
