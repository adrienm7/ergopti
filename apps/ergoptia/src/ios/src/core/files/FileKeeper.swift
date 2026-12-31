// apps/ergoptia/src/ios/src/core/files/FileKeeper.swift

import Foundation

/// The rules of the files of the languages: which come, which leave, which serve meanwhile, when to look for newer ones and on
/// which network. language-file-keeper.cjs is their reference, whose cases both keyboards replay. Nothing here reads a file or
/// a network: LanguageFiles.swift does what this says.
public struct FileKeeper {
	/// What became of a transfer.
	public enum Verdict: String, Sendable {
		case whole
		/// The user chose other languages while it came.
		case unwanted
		case cut
		case tooLong = "too_long"
		case altered
	}

	/// Why no file can be downloaded for a need.
	public enum Lack: String, Sendable {
		case notPublished = "not_published"
		case needsApp = "needs_app"
	}

	/// What to do with the files of the phone.
	public struct Plan {
		/// Those to copy from the application, and those to download, in order.
		public fileprivate(set) var take: [FileCatalog.Entry] = []
		public fileprivate(set) var fetch: [FileCatalog.Entry] = []
		public fileprivate(set) var remove: [String] = []
		/// For each need, the file that serves now, and why none can come.
		public fileprivate(set) var serve: [String: String] = [:]
		public fileprivate(set) var lacks: [String: Lack] = [:]
	}

	/// The network there is, and whether the user asked by hand.
	public struct Network: Sendable {
		let isAsked: Bool
		let isSaving: Bool
		let isMetered: Bool

		public init(isAsked: Bool, isSaving: Bool, isMetered: Bool) {
			(self.isAsked, self.isSaving, self.isMetered) = (isAsked, isSaving, isMetered)
		}

		/// A first file comes at once, a newer one waits for a network that costs nothing.
		public func lets(serves: Bool) -> Bool { isAsked || (!isSaving && !(isMetered && serves)) }
	}

	private let policy: FilePolicy
	private let checks: FileChecks
	/// What the user needs now, as « words.fr », in the order it comes.
	private var wanted: [String]
	public internal(set) var catalog: FileCatalog?
	/// The files on the phone, whole.
	public internal(set) var held: [String]
	/// What the files that the application carries are.
	private var inside: [FileCatalog.Entry] = []
	/// Whether the application carries its files: it then asks the network for nothing.
	public private(set) var isComplete = false
	public private(set) var isBusy = false
	/// The file on its way; nil for the catalog.
	private(set) var running: FileCatalog.Entry?
	/// The files that did not come: the others go before them.
	private var failed = Set<String>()

	public init(policy: FilePolicy, checks: FileChecks, wanted: [String], held: [String] = []) {
		(self.policy, self.checks, self.wanted, self.held) = (policy, checks, wanted, held)
	}

	/// What the user needs, in the order it comes.
	/// - Parameter languages: For each kind that has a file for each language, those the user chose: the words of a language are
	///   turned off without its hotstrings, which have switches of their own.
	public static func wanted(_ policy: FilePolicy, _ languages: [String: [String]]) -> [String] {
		policy.kinds.flatMap { kind in
			(kind.byLanguage ? languages[kind.id] ?? [] : [FileName.all]).map { "\(kind.id).\($0)" }
		}
	}

	static func plan(
		_ policy: FilePolicy, _ catalog: FileCatalog?, held: [String], wanted: [String], inside: [FileCatalog.Entry]
	) -> Plan {
		var plan = Plan()
		let mine = held.sorted().compactMap { file in FileName(file).map { (file: file, name: $0) } }
		plan.remove = mine.filter { !wanted.contains($0.name.slot) }.map(\.file)
		for slot in wanted {
			let offers = catalog?.files.filter { $0.slot == slot } ?? []
			let target = offers.first { policy.reads($0.name) }
			let own = mine.filter { $0.name.slot == slot }
			if let target, own.contains(where: { $0.file == target.file }) {
				plan.serve[slot] = target.file
				plan.remove += own.map(\.file).filter { $0 != target.file }
				continue
			}
			let old = own.first { policy.reads($0.name) }
			plan.serve[slot] = old?.file
			let carried = inside.first { $0.slot == slot && policy.reads($0.name) }
			// Older words of the application serve too, when the phone has none and the newest are still to come.
			let isTarget = carried != nil && carried?.file == target?.file
			if let carried, isTarget || old == nil { plan.take.append(carried) }
			if isTarget { continue }
			if let target { plan.fetch.append(target) } else if catalog != nil { plan.lacks[slot] = offers.isEmpty ? .notPublished : .needsApp }
		}
		return plan
	}

	public var plan: Plan { FileKeeper.plan(policy, catalog, held: held, wanted: wanted, inside: inside) }

	private var known: Int { catalog?.sequence ?? 0 }

	/// Forgets what no longer serves; the caller deletes those files.
	private mutating func tidy() {
		let remove = plan.remove
		held.removeAll(where: remove.contains)
	}

	/// Takes the catalog an application carries, when it is newer than the one known.
	/// - Parameters:
	///   - text: Nil for a light application, which carries none.
	///   - names: The files it carries: all of those of its catalog, or some languages.
	/// - Returns: What its catalog is worth, nil when the one known stays or for a light application.
	@discardableResult
	public mutating func install(_ text: Data?, names: [String]) -> FileCatalog.Verdict? {
		isBusy = false
		inside = []
		// Even one whose own catalog is refused: what is wrong with it is mended by the next application.
		isComplete = text != nil
		guard let text else { return nil }
		// Its own files are listed by its own catalog, even once a newer one is known.
		let (verdict, carried) = FileCatalog.open(text, policy: policy, checks: checks, known: 0)
		guard let carried else { return verdict }
		inside = carried.files.filter { names.contains($0.file) }
		let isNewer = carried.sequence > known
		if isNewer { catalog = carried }
		tidy()
		return isNewer ? .newer : nil
	}

	/// A file that cannot be read after all.
	mutating func forget(_ file: String) { held.removeAll { $0 == file } }

	/// The files of the languages chosen now; what failed before is tried once more.
	public mutating func again(_ now: [String]) {
		failed = []
		choose(now)
	}

	public mutating func choose(_ now: [String]) {
		wanted = now
		tidy()
	}

	/// The files that may be downloaded on this network, in order.
	private func allowed(_ network: Network) -> [FileCatalog.Entry] {
		if isComplete { return [] }
		let plan = plan
		return plan.fetch.filter { network.lets(serves: plan.serve[$0.slot] != nil) }
	}

	/// Whether every file that may come was tried and failed: they wait before they are tried again.
	public func isTired(_ network: Network) -> Bool {
		let all = plan.take + allowed(network)
		return !all.isEmpty && all.allSatisfy { failed.contains($0.file) }
	}

	/// Starts to look at the catalog; false while something else comes, and in an application that asks for nothing.
	public mutating func look() -> Bool {
		if isBusy || isComplete { return false }
		(isBusy, running) = (true, nil)
		return true
	}

	/// Starts to copy the next file from the application; nil when there is none, or while something comes.
	public mutating func copy() -> FileCatalog.Entry? { isBusy ? nil : next(plan.take) }

	/// Starts to download the next file.
	public mutating func fetch(_ network: Network) -> FileCatalog.Entry? { isBusy ? nil : next(allowed(network)) }

	private mutating func next(_ all: [FileCatalog.Entry]) -> FileCatalog.Entry? {
		// One file that never comes must not hold back the others: it waits until each was tried.
		if all.allSatisfy({ failed.contains($0.file) }) { failed = [] }
		guard let next = all.first(where: { !failed.contains($0.file) }) else { return nil }
		(isBusy, running) = (true, next)
		return next
	}

	/// Ends the look with what answered.
	public mutating func looked(_ came: Data) -> FileCatalog.Verdict {
		isBusy = false
		let (verdict, newer) = FileCatalog.open(came, policy: policy, checks: checks, known: known)
		if let newer { catalog = newer }
		tidy()
		return verdict
	}

	/// Whether what came is the file of the catalog.
	public func judge(_ entry: FileCatalog.Entry, _ bytes: Data) -> Verdict {
		if bytes.count != entry.bytes { return bytes.count < entry.bytes ? .cut : .tooLong }
		return checks.digest(bytes) == entry.digest ? .whole : .altered
	}

	/// Ends the transfer of a file with what it is worth: it is held from now on when it is whole.
	@discardableResult
	public mutating func came(_ verdict: Verdict) -> Verdict {
		isBusy = false
		guard let running else { preconditionFailure("no file was on its way") }
		guard verdict == .whole else {
			failed.insert(running.file)
			return verdict
		}
		// The user may have changed their mind while it came.
		if !wanted.contains(running.slot) { return .unwanted }
		held.append(running.file)
		tidy()
		return verdict
	}

	/// Ends what was on its way without anything: no network, no room, or a refusal.
	public mutating func lost() {
		isBusy = false
		if let running { failed.insert(running.file) }
	}

	/// What the look at the catalog goes by. All moments are in seconds, nil for never.
	public struct Looks: Codable, Equatable, Sendable {
		public var looked: Int?
		public var tried: Int?
		public var failures = 0

		public init() {}

		/// How long until the next look, in seconds; nil for never.
		/// - Parameters:
		///   - isAutomatic: The switch of the user.
		///   - isHeld: Whether the phone has a catalog.
		public func wait(_ policy: FilePolicy, now: Int, isAutomatic: Bool, isHeld: Bool) -> Int? {
			// Without a catalog no language has any words: it is needed as they are, switched off or not.
			if !isHeld { return 0 }
			if !isAutomatic { return nil }
			// Never yet, or a clock set back since: a date to come would silence the keyboard for years.
			guard let from = failures > 0 ? tried : looked, from <= now else { return 0 }
			let retries = policy.look.retrySeconds
			let wait = failures > 0 ? retries[min(failures, retries.count) - 1] : policy.look.everySeconds
			return max(0, from + wait - now)
		}
	}
}
