// apps/ergoptia/src/ios/src/core/files/LanguageFiles.swift

import Foundation

/// The site of the files, or what a test puts in its place.
public protocol FileSite: Sendable {
	/// Reads what is at an address.
	/// - Parameters:
	///   - most: More bytes than that are refused.
	///   - progress: Told how many bytes came so far.
	/// - Throws: FileTrouble.
	func read(_ address: String, most: Int, progress: @escaping @Sendable (Int) -> Void) async throws -> Data
	/// Whether the phone spares data, and whether this network is paid by what goes through it.
	func network() async -> (isSaving: Bool, isMetered: Bool)
}

/// Why nothing came.
public enum FileTrouble: Error, Equatable {
	case network
	/// The site answered that there is nothing there.
	case missing
	/// Something on the way answers in place of the site, as the filter of a company does, or the site refuses.
	case blocked
	case full
}

/// Brings the files of the languages: the words, the hotstrings of each language, the names of the emojis and the rarer
/// layouts. The application does it, and leaves in the folder both share what the keyboard opens at once. Choosing a language
/// is all there is to do. The rules are those of FileKeeper, and everything asked while something comes waits its turn.
public actor LanguageFiles {
	/// Why the look goes on. The greater one wins when several are asked at once.
	public enum Why: Int, Comparable, Sendable {
		/// Something may be missing.
		case needed
		/// The time of the weekly look may have come.
		case idle
		/// The user asked, with the button.
		case asked

		public static func < (a: Why, b: Why) -> Bool { a.rawValue < b.rawValue }
	}

	/// What the user chose.
	public struct Choice: Equatable, Sendable {
		let words: [String]
		let hotstrings: [String]
		let isAutomatic: Bool

		/// - Parameters:
		///   - words: The languages whose words are offered.
		///   - hotstrings: Those of the families that are on: they have switches of their own.
		///   - isAutomatic: Whether newer files come by themselves.
		public init(words: [String], hotstrings: [String], isAutomatic: Bool) {
			(self.words, self.hotstrings, self.isAutomatic) = (words, hotstrings, isAutomatic)
		}
	}

	/// What the pages show.
	public struct Said: Equatable, Sendable {
		public struct Running: Equatable, Sendable {
			public let slot: String
			public let bytes: Int
			public var percent: Int
		}

		/// The file on its way.
		public internal(set) var running: Running?
		public internal(set) var isBusy = false
		/// Why each need has no file.
		public internal(set) var missing: [String: FreshWords.Wait] = [:]
		/// What went wrong last.
		public internal(set) var wrong: FreshWords.Wait?
		/// Whether newer files wait for a network that costs nothing.
		public internal(set) var isNewerWaiting = false
		/// When the catalog was last looked at, in seconds, and of which day each need is served.
		public internal(set) var looked: Int?
		public internal(set) var dates: [String: String] = [:]
		/// Whether something is still to come, which is worth another try.
		public var isMissing: Bool { wrong != nil || missing.values.contains { $0 != .notCarried } }

		public init() {}
	}

	/// What is kept beside the files.
	private struct Kept: Codable {
		var looks = FileKeeper.Looks()
		var dates: [String: String] = [:]
	}

	public static let folder = "language-files"
	private static let kept = "kept.json"
	private static let coming = "coming.part"

	private let folder: URL
	/// The folder of the files that a complete application carries.
	private let carried: URL?
	private let policy: FilePolicy
	private let checks: FileChecks
	private let site: FileSite
	private let charset: String
	private let now: @Sendable () -> Int
	private let changed: @Sendable (Said) -> Void
	private var keeper: FileKeeper?
	private var kept = Kept()
	private var said = Said()
	private var choice = Choice(words: [], hotstrings: [], isAutomatic: true)
	/// What was asked while something came.
	private var next: Why?

	/// - Parameters:
	///   - folder: Where the files go: the one the application and the keyboard share.
	///   - charset: The content of charset.txt.
	///   - changed: Told each time what the pages show changes.
	public init(
		folder: URL, carried: URL?, policy: FilePolicy, checks: FileChecks, site: FileSite, charset: String,
		now: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970) }, changed: @escaping @Sendable (Said) -> Void
	) {
		(self.folder, self.carried, self.policy, self.checks, self.site, self.charset) = (folder, carried, policy, checks, site, charset)
		(self.now, self.changed) = (now, changed)
	}

	/// What the pages show now.
	public var state: Said { said }

	// ======= What the keyboard opens =======

	/// The folder of the file that serves each need, by « words.fr »: what came first, then what a complete application carries.
	public static func served(_ folders: [URL], _ policy: FilePolicy) -> [String: URL] {
		var served: [String: URL] = [:]
		for folder in folders {
			var here: [String: URL] = [:]
			// Two of them for a moment, while the newer one comes: the order of their names, always the same.
			for name in ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() {
				guard let file = LanguageFile.file(of: name), let known = FileName(file), policy.reads(known), here[known.slot] == nil else { continue }
				here[known.slot] = folder.appendingPathComponent(name)
			}
			served.merge(here) { first, _ in first }
		}
		return served
	}

	/// Whether an application carries its files, by the folder it would carry them in.
	public static func isComplete(_ carried: URL, _ policy: FilePolicy) -> Bool {
		FileManager.default.fileExists(atPath: carried.appendingPathComponent(policy.catalog.file).path)
	}

	// ======= The files on the phone =======

	private func names(_ folder: URL) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }

	/// The files a folder holds: as they come, or only what was made of them, which is all a complete application carries.
	private func files(_ folder: URL) -> [String] {
		Set(names(folder).compactMap { FileName($0) == nil ? LanguageFile.file(of: $0) : $0 }).sorted()
	}

	private func place(_ name: String) -> URL { folder.appendingPathComponent(name) }

	/// What the phone holds, read once.
	private func open() throws -> FileKeeper {
		if let keeper { return keeper }
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		if let data = try? Data(contentsOf: place(LanguageFiles.kept)), let read = try? JSONDecoder().decode(Kept.self, from: data) { kept = read }
		(said.looked, said.dates) = (kept.looks.looked, kept.dates)
		var keeper = FileKeeper(policy: policy, checks: checks, wanted: wanted, held: files(folder))
		if let text = try? Data(contentsOf: place(policy.catalog.file)) { _ = keeper.looked(text) }
		if let carried, let text = try? Data(contentsOf: carried.appendingPathComponent(policy.catalog.file)) {
			if keeper.install(text, names: files(carried)) == .newer { write(text, policy.catalog.file) }
		}
		return keeper
	}

	private var wanted: [String] { FileKeeper.wanted(policy, ["words": choice.words, "hotstrings": choice.hotstrings]) }

	/// Without room for it, the next start looks again.
	private func write(_ data: Data, _ name: String) { try? data.write(to: place(name), options: .atomic) }

	private func keep() {
		if let data = try? JSONEncoder().encode(kept) { write(data, LanguageFiles.kept) }
		(said.looked, said.dates) = (kept.looks.looked, kept.dates)
	}

	/// Deletes the files the rules let go of, and what was made from them; nothing whose name is not one of these.
	private func clean(_ keeper: FileKeeper) {
		for name in names(folder) {
			let isLeft = LanguageFile.file(of: name).map { !keeper.held.contains($0) }
				// What another version made is of no use to this one.
				?? (FileName(name).map { _ in !keeper.held.contains(name) } ?? (name == LanguageFiles.coming || name.contains(FileName.packed + ".")))
			if isLeft { try? FileManager.default.removeItem(at: place(name)) }
		}
	}

	// ======= One turn =======

	/// Makes the files follow what the user chose: the missing ones come, the others leave.
	/// - Returns: Whether what the keyboard opens changed.
	@discardableResult
	public func follow(_ choice: Choice, _ why: Why) async -> Bool {
		self.choice = choice
		next = max(next ?? why, why)
		if said.isBusy { return false }
		said.isBusy = true
		var hasChanged = false
		while let why = next {
			next = nil
			if await turn(why) { hasChanged = true }
		}
		said.isBusy = false
		changed(said)
		return hasChanged
	}

	private func turn(_ why: Why) async -> Bool {
		var keeper: FileKeeper
		do { keeper = try open() } catch {
			said.wrong = .full
			return false
		}
		let before = names(folder).sorted()
		keeper.again(wanted)
		clean(keeper)
		remake(&keeper)
		var wrong: FreshWords.Wait?
		// Read apart: Swift 6.0 takes a keeper named in a condition with « && » as shared with the network's task.
		let (isComplete, hasCatalog) = (keeper.isComplete, keeper.catalog != nil)
		if !isComplete && (why == .asked || !hasCatalog || (why == .idle && isDue)) {
			wrong = await network(why).lets(serves: false) ? look(&keeper) : .saver(nil)
			await tell(keeper, wrong, why)
		}
		while !keeper.isTired(await network(why)) {
			let network = await network(why)
			let copied = keeper.copy()
			guard let entry = copied ?? keeper.fetch(network) else { break }
			let trouble = if copied != nil, let carried { copy(entry, from: carried) } else { await take(entry, keeper) }
			// The user may have chosen others while it came.
			keeper.choose(wanted)
			if let trouble {
				keeper.lost()
				wrong = trouble
			} else if keeper.came(.whole) == .whole {
				kept.dates[entry.slot] = entry.date
				keep()
			}
			clean(keeper)
			await tell(keeper, wrong, why)
		}
		self.keeper = keeper
		await tell(keeper, wrong, why)
		return names(folder).sorted() != before
	}

	private var isDue: Bool { kept.looks.wait(policy, now: now(), isAutomatic: choice.isAutomatic, isHeld: true) == 0 }

	private func network(_ why: Why) async -> FileKeeper.Network {
		let (isSaving, isMetered) = await site.network()
		return .init(isAsked: why == .asked, isSaving: isSaving, isMetered: isMetered)
	}

	/// Makes again what an earlier version of the application made otherwise, or did not end.
	private func remake(_ keeper: inout FileKeeper) {
		for file in keeper.held {
			guard let name = FileName(file), policy.reads(name) else { continue }
			if FileManager.default.fileExists(atPath: place(LanguageFile.folder(of: file)).path) { continue }
			do { try prepare(Data(contentsOf: place(file)), file, name) } catch {
				// Not a file this version reads after all: it comes again.
				keeper.forget(file)
				try? FileManager.default.removeItem(at: place(file))
			}
		}
	}

	private func look(_ keeper: inout FileKeeper) async -> FreshWords.Wait? {
		_ = keeper.look()
		changed(said)
		var wrong: FreshWords.Wait?
		do {
			let came = try await site.read(policy.address, most: policy.catalog.mostBytes) { _ in }
			switch keeper.looked(came) {
			case .newer: write(came, policy.catalog.file)
			case .same, .older: break
			case .unknownFormat: wrong = .needsApp
			// What answers in place of the site is signed by nobody.
			case .oversized, .unsigned, .malformed: wrong = .blocked
			}
		} catch {
			keeper.lost()
			wrong = LanguageFiles.why(error)
		}
		kept.looks.tried = now()
		if wrong == nil { (kept.looks.looked, kept.looks.failures) = (now(), 0) } else { kept.looks.failures += 1 }
		keep()
		return wrong
	}

	private static func why(_ error: Error) -> FreshWords.Wait {
		switch error as? FileTrouble {
		case .missing: .unpublished
		case .blocked: .blocked
		case .full: .full
		case .network, nil: .network
		}
	}

	/// Copies what the application carries of a file, made already. The signature of the application covers it.
	private func copy(_ entry: FileCatalog.Entry, from carried: URL) -> FreshWords.Wait? {
		let made = LanguageFile.folder(of: entry.file)
		do {
			try put(made) { try FileManager.default.copyItem(at: carried.appendingPathComponent(made), to: $0) }
			return nil
		} catch { return .full }
	}

	/// Brings a file and makes what the keyboard opens of it. Says why it could not.
	private func take(_ entry: FileCatalog.Entry, _ keeper: FileKeeper) async -> FreshWords.Wait? {
		let came: Data
		do {
			said.running = .init(slot: entry.slot, bytes: entry.bytes, percent: 0)
			changed(said)
			defer { said.running = nil }
			came = try await site.read(policy.address(of: entry), most: entry.bytes) { [weak self] count in
				Task { await self?.progress(entry, count) }
			}
		} catch { return LanguageFiles.why(error) }
		guard keeper.judge(entry, came) == .whole else { return .damaged }
		do {
			try prepare(came, entry.file, entry.name)
			try came.write(to: place(entry.file), options: .atomic)
			return nil
		} catch is KeyboardDataError {
			return .damaged
		} catch {
			return .full
		}
	}

	private func progress(_ entry: FileCatalog.Entry, _ count: Int) {
		let percent = min(100, count * 100 / entry.bytes)
		guard let running = said.running, running.slot == entry.slot, percent > running.percent else { return }
		said.running?.percent = percent
		changed(said)
	}

	/// Writes what the keyboard opens of a file.
	private func prepare(_ data: Data, _ file: String, _ name: FileName) throws {
		let parts = try LanguageFile.prepared(data, name, policy, checks, charset: charset)
		try put(LanguageFile.folder(of: file)) { part in
			try FileManager.default.createDirectory(at: part, withIntermediateDirectories: true)
			for (name, content) in parts { try content.write(to: part.appendingPathComponent(name)) }
		}
	}

	/// Puts a folder among those the keyboard opens, whole or not at all.
	private func put(_ name: String, _ fill: (URL) throws -> Void) throws {
		let (part, whole) = (place(LanguageFiles.coming), place(name))
		let files = FileManager.default
		try? files.removeItem(at: part)
		defer { try? files.removeItem(at: part) }
		try fill(part)
		try? files.removeItem(at: whole)
		try files.moveItem(at: part, to: whole)
	}

	/// Writes down what is missing and why.
	private func tell(_ keeper: FileKeeper, _ wrong: FreshWords.Wait?, _ why: Why) async {
		let (plan, network) = (keeper.plan, await network(why))
		said.wrong = wrong
		said.isNewerWaiting = !keeper.isComplete && plan.fetch.contains { plan.serve[$0.slot] != nil }
		said.missing = [:]
		for entry in plan.fetch where plan.serve[entry.slot] == nil {
			said.missing[entry.slot] = keeper.isComplete ? .notCarried : network.lets(serves: false) ? wrong ?? .soon : .saver(entry.bytes)
		}
		let absent = keeper.isComplete ? FreshWords.Wait.notCarried : .unpublished
		for (slot, lack) in plan.lacks where plan.serve[slot] == nil { said.missing[slot] = lack == .needsApp ? .needsApp : absent }
		changed(said)
	}
}
