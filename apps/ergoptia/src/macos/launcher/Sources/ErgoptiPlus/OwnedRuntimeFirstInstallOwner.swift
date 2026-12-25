// Sources/ErgoptiPlus/OwnedRuntimeFirstInstallOwner.swift
// Distinct privileged-helper role: durable copy custody and exact first publication, without service start.
import Darwin
import Foundation
import Security

final class OwnedRuntimeFirstInstallOwner {
	typealias State = OwnedRuntimeFirstPublication.State
	private static let identifier = Identifiers.SigningIds.runtimeInstaller
	private static let parentURL = URL(fileURLWithPath: "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)", isDirectory: true)
	private let lock = NSLock()
	private let publisher: OwnedRuntimePublisherIdentity
	private let principal: SecCode, leaf: Data, payloadURL: URL, helper: OwnedRuntimeInstallTree, source: OwnedRuntimeInstallTree
	private let lifecycle: OwnedRuntimeServiceLifecycleLock
	private lazy var publication = OwnedRuntimeFirstPublication(source: source, place: .init(parent: Self.parentURL),
		verify: { [unowned self] in try verify() },
		validate: { [leaf] in try OwnedRuntimeInstallOwner.validateInstalledProductsForPeer(at: $0, leaf: leaf) })
	private init(publisher: OwnedRuntimePublisherIdentity, principal: SecCode, leaf: Data, payloadURL: URL, helper: OwnedRuntimeInstallTree,
		source: OwnedRuntimeInstallTree, lifecycle: OwnedRuntimeServiceLifecycleLock) {
		self.publisher = publisher; self.principal = principal; self.leaf = leaf; self.payloadURL = payloadURL; self.helper = helper
		self.source = source; self.lifecycle = lifecycle
	}
	/// Production entry is derived only from the executing administrator-staged distinct signed helper.
	static func acquire() -> OwnedRuntimeFirstInstallOwner? {
		guard getuid() == 0, geteuid() == 0, Bundle.main.bundleIdentifier == identifier,
			Bundle.main.bundleURL.pathExtension == "app", let resources = Bundle.main.resourceURL else { return nil }
		guard let publisher = OwnedRuntimePublisherIdentity.currentStagedInstaller() else { return nil }
		var principal: SecCode?
		guard SecCodeCopySelf([], &principal) == errSecSuccess, let principal, let leaf = signingLeaf(principal), leaf == publisher.leaf,
			let lifecycle = OwnedRuntimeServiceLifecycleLock.acquireExclusive() else { return nil }
		var completed = false; defer { if !completed { _ = lifecycle.retire() } }
		do {
			let helper = try OwnedRuntimeInstallTree(root: Bundle.main.bundleURL, protected: true)
			let payload = resources.appendingPathComponent("OwnedRuntime", isDirectory: true)
			let source = try OwnedRuntimeInstallTree(root: payload, protected: true)
			try source.verify(); try helper.verify()
			try OwnedRuntimeInstallOwner.validateInstalledProductsForPeer(at: payload, leaf: leaf)
			try source.verify(); try helper.verify()
			guard publisher.current(), lifecycle.current(), signingLeaf(principal) == leaf else { throw OwnedRuntimeInstallFailure.traced(.principal) }
			let owner = OwnedRuntimeFirstInstallOwner(publisher: publisher, principal: principal, leaf: leaf, payloadURL: payload,
				helper: helper, source: source, lifecycle: lifecycle)
			completed = true; return owner
		} catch { return nil }
	}
	private static func signingLeaf(_ principal: SecCode) -> Data? {
		OwnedRuntimePublisherSignature.currentLeaf(principal, role: .installer)
	}
	private func verify() throws {
		guard publisher.current(), getuid() == 0, geteuid() == 0, Self.signingLeaf(principal) == leaf, lifecycle.current() else { throw OwnedRuntimeInstallFailure.traced(.principal) }
		try source.verify(); try helper.verify()
	}
	/// File publication is performed in this helper's dedicated worker, never a resident Lua/launcher event loop.
	func publishFirstInstallation() throws {
		lock.lock(); defer { lock.unlock() }
		guard !Thread.isMainThread else { throw OwnedRuntimeInstallFailure.traced(.destination) }
		try publication.publish()
	}
	/// Explicit recovery removes only vnodes recorded by this unpublished durable transaction.
	/// After publication-intent it refuses; it never guesses a process/service is gone or rolls back a live Runtime.
	func rollbackUnpublishedFiles() -> Bool {
		lock.lock(); defer { lock.unlock() }
		return publication.rollback()
	}
	/// Original private-factory native publication capability, consumed only by this helper's stage retirement.
	/// No caller-provided boolean/path/receipt can establish this state or replace its EX custody.
	func authorizesBootstrapStageRetirement() -> Bool {
		lock.lock(); defer { lock.unlock() }
		guard publication.state == .filesPublished else { return false }
		do { try verify(); return true } catch { return false }
	}
	/// Lends this exact original EX namespace only after native publication completed; no new lock descriptor or receipt.
	func withPublishedNamespace<T>(_ body: (OwnedRuntimeServiceLifecycleLock) throws -> T) throws -> T {
		lock.lock(); defer { lock.unlock() }
		guard publication.state == .filesPublished else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
		try verify(); return try body(lifecycle)
	}
	func snapshot() -> State { lock.lock(); defer { lock.unlock() }; return publication.state }
	deinit { _ = source.releaseOwnedDescriptors(); _ = helper.releaseOwnedDescriptors(); _ = lifecycle.retire() }
}

/// The files of one first publication, from the absent destination to the published folder or its recorded debt.
/// It checks no principal itself: its owner supplies that check, asked again around every irreversible step.
final class OwnedRuntimeFirstPublication {
	enum State { case held, filesPublished, refused, cleanupPending }
	/// Where the runtime is published. Only a test names another place than the system's.
	struct Place {
		let parent: URL
		var daemons = URL(fileURLWithPath: "/Library/LaunchDaemons", isDirectory: true)
		var protected = true
		var createJournal: () -> OwnedRuntimeInstallJournal? = { OwnedRuntimeInstallJournal.create() }
		var finishJournal: (OwnedRuntimeInstallJournal) throws -> Void = { try $0.finishPublished() }
	}
	private let source: OwnedRuntimeInstallTree, place: Place
	private let verify: () throws -> Void, validate: (URL) throws -> Void
	private var journal: OwnedRuntimeInstallJournal?, scratch: OwnedRuntimeInstallScratch?
	private(set) var state: State = .held
	/// - Parameters:
	///   - verify: Refuses once the helper, its rights or its lock changed.
	///   - validate: Refuses a folder that is not exactly the signed products.
	init(source: OwnedRuntimeInstallTree, place: Place, verify: @escaping () throws -> Void, validate: @escaping (URL) throws -> Void) {
		self.source = source; self.place = place; self.verify = verify; self.validate = validate
	}
	func publish() throws {
		guard state == .held else { throw OwnedRuntimeInstallFailure.traced(.destination) }
		do {
			try verify()
			let parent = try folder(place.parent), daemons = try folder(place.daemons)
			try requireAbsent("Runtime", in: parent)
			try requireAbsent(Identifiers.ServiceLabels.macosCore + ".plist", in: daemons)
			guard let journal = place.createJournal() else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
			self.journal = journal
			let (copied, scratch) = try copyStage(journal: journal)
			try verify(); try parent.verifyAnchor()
			try journal.beginPublication()
			try scratch.publishRuntime()
			let installedURL = place.parent.appendingPathComponent("Runtime", isDirectory: true)
			let installed = try OwnedRuntimeInstallTree(root: installedURL, protected: place.protected)
			try validate(installedURL)
			guard try source.matchesBytes(of: installed) else { throw OwnedRuntimeInstallFailure.traced(.mutated) }
			try installed.verify(); try verify(); try parent.verifyAnchor()
			try place.finishJournal(journal)
			for tree in [installed, copied, parent, daemons] {
				guard tree.releaseOwnedDescriptors() else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
			}
			state = .filesPublished
		} catch { state = journal == nil && (error as? OwnedRuntimeInstallFailure) != .cleanupPending ? .refused : .cleanupPending; throw error }
	}
	private func folder(_ url: URL) throws -> OwnedRuntimeInstallTree {
		try OwnedRuntimeInstallTree(root: url, protected: place.protected, includeChildren: false)
	}
	private func requireAbsent(_ name: String, in folder: OwnedRuntimeInstallTree) throws {
		let descriptor = try folder.duplicateRootDescriptor(); defer { Darwin.close(descriptor) }
		var existing = stat(); errno = 0
		guard fstatat(descriptor, name, &existing, AT_SYMLINK_NOFOLLOW) == -1, errno == ENOENT else { throw OwnedRuntimeInstallFailure.traced(.destination) }
	}
	/// Copies the products beside their destination, each created file recorded before the next one.
	private func copyStage(journal: OwnedRuntimeInstallJournal) throws -> (OwnedRuntimeInstallTree, OwnedRuntimeInstallScratch) {
		let name = ".runtime-install-" + UUID().uuidString
		let stage = place.parent.appendingPathComponent(name, isDirectory: true)
		try source.copy(into: stage, custody: { self.scratch = $0 }, afterCreation: { relative, descriptor in
			if relative.isEmpty { try journal.recordRoot(name: name, descriptor: descriptor) }
			else { try journal.recordCreated(relative: relative, descriptor: descriptor) }
		})
		let copied = try OwnedRuntimeInstallTree(root: stage, protected: place.protected)
		try validate(stage)
		try copied.verify(); try copied.synchronize()
		guard let scratch else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
		return (copied, scratch)
	}
	/// Removes only the files this unpublished transaction recorded; refuses once the publication began.
	func rollback() -> Bool {
		guard state == .cleanupPending, let journal else { return false }
		do { try verify(); try journal.retireUnpublished(); self.journal = nil; scratch = nil; state = .refused; return true } catch { return false }
	}
}

/// Headless minimal-helper entry. Main/build enrollment is deliberately external to this source owner.
/// Exit zero is permitted only after the actual first-install owner verified and discharged exact publication custody.
/// It does not mean Core, Console, capture or VirtualHID is running or available.
enum OwnedRuntimeInstallerEntry {
	enum Result: String {
		case filesPublishedStagingRetired = "files-published-staging-retired"
		case filesPublishedCleanupPending = "files-published-cleanup-pending"
		case refused, cleanupPending = "cleanup-pending"
	}
	static func runFirstInstallation() -> Result {
		guard let owner = OwnedRuntimeFirstInstallOwner.acquire() else { return .refused }
		let done = DispatchSemaphore(value: 0)
		var result: Result = .cleanupPending
		DispatchQueue(label: Identifiers.ServiceLabels.macosCore + ".first-install", qos: .userInitiated).async {
			defer { done.signal() }
			do {
				try owner.publishFirstInstallation()
				guard owner.snapshot() == .filesPublished else { return }
				result = .filesPublishedCleanupPending
				if let stage = OwnedRuntimeBootstrapStageOwner.acquire(afterPublication: owner), stage.retire() {
					result = .filesPublishedStagingRetired
				}
			} catch {
				// A refusal before the journal wrote nothing to roll back (OwnedRuntimeIdleServiceEntry.unpublishedResult).
				result = owner.snapshot() == .refused || owner.rollbackUnpublishedFiles() ? .refused : .cleanupPending
			}
		}
		done.wait(); return result
	}
}
