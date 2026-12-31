// Sources/ErgoptiPlus/OwnedRuntimeCoreProvisionOwner.swift
// An explicit protected helper transaction starts only the owned Core service, never claiming capture READY.
import CoreFoundation
import Darwin
import Foundation
import Security

final class OwnedRuntimeCoreProvisionOwner {
	private static let runtimeURL = URL(fileURLWithPath: "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)/Runtime", isDirectory: true)
	private static let target = "system/\(Identifiers.ServiceLabels.macosCore)"
	private let creator = getpid()
	private let publisher: OwnedRuntimePublisherIdentity
	private let principal: SecCode, leaf: Data, helper: OwnedRuntimeInstallTree, runtime: OwnedRuntimeInstallTree, payload: OwnedRuntimeInstallTree
	private let lifecycle: OwnedRuntimeServiceLifecycleLock
	private let publicationParent: OwnedRuntimeFirstInstallOwner?
	let site: OwnedRuntimeCoreSite
	private let lock = NSRecursiveLock()
	private var custody: OwnedRuntimeCorePlistCustody?, serviceTouched = false, committed = false, closeAttempted = false, closeRefused = false
	private init(publisher: OwnedRuntimePublisherIdentity, principal: SecCode, leaf: Data, helper: OwnedRuntimeInstallTree, runtime: OwnedRuntimeInstallTree, payload: OwnedRuntimeInstallTree,
		lifecycle: OwnedRuntimeServiceLifecycleLock, publicationParent: OwnedRuntimeFirstInstallOwner?, site: OwnedRuntimeCoreSite) {
		self.site = site; self.publisher = publisher; self.principal = principal; self.leaf = leaf; self.helper = helper; self.runtime = runtime; self.payload = payload; self.lifecycle = lifecycle; self.publicationParent = publicationParent
	}
	/// No paths, signatures, PIDs, flags or serialized receipts can create production provision authority.
	static func acquire(_ site: OwnedRuntimeCoreSite = OwnedRuntimeCoreSite()) -> OwnedRuntimeCoreProvisionOwner? {
		guard !Thread.isMainThread, let lifecycle = OwnedRuntimeServiceLifecycleLock.acquireExclusive(site.helper) else { return nil }
		return acquireOriginalNamespace(lifecycle: lifecycle, publicationParent: nil, site: site)
	}
	/// Only the actual first-publication owner lends its existing native EX custody. No pathname/Boolean parameter is authority.
	static func acquire(afterPublication owner: OwnedRuntimeFirstInstallOwner, _ site: OwnedRuntimeCoreSite = OwnedRuntimeCoreSite()) -> OwnedRuntimeCoreProvisionOwner? {
		do {
			let result = try owner.withPublishedNamespace { acquireOriginalNamespace(lifecycle: $0, publicationParent: owner, site: site) }
			guard let result else { return nil }
			try result.verifyForPlistCustody(); return result
		} catch { OwnedRuntimeInstallTrail.note("core-provision-custody-" + String(describing: error)); return nil }
	}
	private static func acquireOriginalNamespace(lifecycle: OwnedRuntimeServiceLifecycleLock,
		publicationParent: OwnedRuntimeFirstInstallOwner?, site: OwnedRuntimeCoreSite) -> OwnedRuntimeCoreProvisionOwner? {
		var complete = false; defer { if !complete && publicationParent == nil { _ = lifecycle.retire() } }
		let helperSite = site.helper
		guard !Thread.isMainThread, helperSite.isAdministratorHelper() else { OwnedRuntimeInstallTrail.note("core-provision-bundle"); return nil }
		guard let publisher = helperSite.publisher() else { OwnedRuntimeInstallTrail.note("core-provision-publisher"); return nil }
		guard let principal = helperSite.principal(signedBy: publisher) else { OwnedRuntimeInstallTrail.note("core-provision-principal"); return nil }
		let leaf = publisher.leaf, runtimeURL = helperSite.runtime
		guard lifecycle.current(), lifecycle.permitsServiceProvision() else { OwnedRuntimeInstallTrail.note("core-provision-lifecycle"); return nil }
		var step = "trees"
		do {
			let helper = try helperSite.tree(helperSite.surroundings.bundle())
			let runtime = try helperSite.tree(runtimeURL)
			guard let resources = helperSite.resources() else { throw OwnedRuntimeInstallFailure.traced(.source) }
			let payload = try helperSite.tree(resources.appendingPathComponent("OwnedRuntime"))
			step = "payload-match"
			guard try payload.matchesBytes(of: runtime) else { throw OwnedRuntimeInstallFailure.traced(.source) }
			step = "idle-revision"
			guard idleRevision(try Data(contentsOf: runtimeURL.appendingPathComponent("Ergoptia-Remap-Core.app/Contents/Info.plist"))) else { throw OwnedRuntimeInstallFailure.traced(.source) }
			step = "signed-products"
			try helperSite.validateSigned(runtimeURL, leaf)
			step = "verify"
			try helper.verify(); try runtime.verify(); try payload.verify()
			guard publisher.current(), lifecycle.current(), lifecycle.permitsServiceProvision(), helperSite.leaf(of: principal) == leaf else {
				throw OwnedRuntimeInstallFailure.traced(.principal)
			}
			let result = OwnedRuntimeCoreProvisionOwner(publisher: publisher, principal: principal, leaf: leaf, helper: helper,
				runtime: runtime, payload: payload, lifecycle: lifecycle, publicationParent: publicationParent, site: site)
			complete = true; return result
		} catch { OwnedRuntimeInstallTrail.note("core-provision-" + step + "-" + String(describing: error)); return nil }
	}
	deinit { _ = closeOwnedObservations() }
	func verifyForPlistCustody() throws {
		guard !closeAttempted, publisher.current(), getpid() == creator, site.helper.runsAsRoot(), site.helper.leaf(of: principal) == leaf,
			lifecycle.current(), lifecycle.permitsServiceProvision() else { throw OwnedRuntimeInstallFailure.traced(.principal) }
		if let publicationParent {
			guard try publicationParent.withPublishedNamespace({ $0 === lifecycle }) else { throw OwnedRuntimeInstallFailure.traced(.principal) }
		}
		try helper.verify(); try runtime.verify(); try payload.verify()
	}
	func fixedPlistBytes() throws -> Data {
		try verifyForPlistCustody(); return try Self.plistBytes()
	}
	private static func idleRevision(_ bytes: Data) -> Bool {
		guard let fields = try? PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any],
			let revision = fields["ErgoptiOwnedCoreIdleAdmissionRevision"] as? String, revision == "1" else { return false }
		return true
	}
	/// The Core runs from the start of the Mac: launchd loads the job again at each boot, and without RunAtLoad
	/// nothing ever started it after a restart (issue 122). It is safe only because the installed Core is an idle
	/// one (`idleRevision`): it grabs no keyboard before an authenticated Console asks. A Core that ends is not
	/// restarted, so a crash cannot loop.
	private static func plistBytes() throws -> Data {
		let fields: [String: Any] = ["Label": Identifiers.ServiceLabels.macosCore, "ProgramArguments": [runtimeURL.path + "/Ergoptia-Remap-Core.app/Contents/MacOS/Ergoptia-Remap-Core"],
			"UserName": "root", "RunAtLoad": true, "KeepAlive": false]
		return try PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0)
	}
	/// Until native producer admission closes early auto-grab, first start requires actual global config absence.
	/// This is a refusal fence, never configuration, dependency or capture readiness authority.
	private static func configurationAbsent(parent: URL, protected: Bool) throws -> Bool {
		let tree = try OwnedRuntimeInstallTree(root: parent, protected: protected, includeChildren: false)
		let fd = try tree.duplicateRootDescriptor(); defer { Darwin.close(fd) }
		try tree.verifyAnchor(); var value = stat(); errno = 0
		let absent = fstatat(fd, "core.json", &value, AT_SYMLINK_NOFOLLOW) == -1 && errno == ENOENT
		try tree.verifyAnchor(); guard tree.releaseOwnedDescriptors() else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
		return absent
	}
	private static func prepareDirectories(parent: URL, protected: Bool, admission: () throws -> Void) throws {
		let tree = try OwnedRuntimeInstallTree(root: parent, protected: protected, includeChildren: false)
		let root = try tree.duplicateRootDescriptor()
		var rootOwned = true; defer { if rootOwned { Darwin.close(root) } }
		func directory(parent: Int32, name: String) throws -> Int32 {
			try admission(); try tree.verifyAnchor()
			let created = mkdirat(parent, name, 0o700) == 0
			if !created { guard errno == EEXIST else { throw OwnedRuntimeInstallFailure.traced(.copy) } }
			let fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
			guard fd >= 0 else { throw OwnedRuntimeInstallFailure.traced(.protection) }
			var owned = true; defer { if owned { Darwin.close(fd) } }
			if created { guard fchmod(fd, 0o755) == 0, fsync(fd) == 0, fsync(parent) == 0 else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) } }
			var value = stat(), named = stat()
			guard fstat(fd, &value) == 0, fstatat(parent, name, &named, AT_SYMLINK_NOFOLLOW) == 0,
				value.st_dev == named.st_dev, value.st_ino == named.st_ino,
				value.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR), value.st_mode & 0o6022 == 0,
				!protected || value.st_uid == 0 else { throw OwnedRuntimeInstallFailure.traced(.protection) }
			errno = 0
			if let acl = acl_get_fd_np(fd, ACL_TYPE_EXTENDED) {
				defer { acl_free(UnsafeMutableRawPointer(acl)) }; var entry: acl_entry_t?; errno = 0
				guard acl_valid(acl) == 0, acl_get_entry(acl, Int32(ACL_FIRST_ENTRY.rawValue), &entry) == -1, errno == EINVAL else { throw OwnedRuntimeInstallFailure.traced(.protection) }
			} else if errno != ENOENT { throw OwnedRuntimeInstallFailure.traced(.protection) } // Libc answers NULL/ENOENT for a file without an extended ACL (filesec_get_property): that is the empty ACL, not a refusal.
			owned = false; return fd
		}
		let data = try directory(parent: root, name: "RemapRuntime")
		var dataOwned = true; defer { if dataOwned { Darwin.close(data) } }
		let dataTree = try OwnedRuntimeInstallTree(root: parent.appendingPathComponent("RemapRuntime"), protected: protected, includeChildren: false)
		func verifyData() throws {
			try tree.verifyAnchor(); try dataTree.verifyAnchor(); try admission()
			var held = stat(), named = stat()
			guard fstat(data, &held) == 0, fstatat(root, "RemapRuntime", &named, AT_SYMLINK_NOFOLLOW) == 0,
				held.st_dev == named.st_dev, held.st_ino == named.st_ino else { throw OwnedRuntimeInstallFailure.traced(.mutated) }
		}
		for name in ["config", "tmp", "log"] {
			try verifyData()
			let fd = try directory(parent: data, name: name)
			guard Darwin.close(fd) == 0 else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
		}
		try verifyData()
		guard dataTree.releaseOwnedDescriptors() else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
		dataOwned = false; guard Darwin.close(data) == 0 else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
		rootOwned = false; guard Darwin.close(root) == 0, tree.releaseOwnedDescriptors() else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
	}
	func provisionAndStartCore() throws -> OwnedRuntimeCoreServiceOwner {
		try startingCore { try $0.provision() }
	}
	/// Service repair of an already published Runtime (MRT-004): the same start as the first install's, from the
	/// exact owned plist when it is already on disk. A loaded Core job is left as it is and answers nil. The
	/// first-start fence is unchanged: the Core starts only while its system `core.json` is absent, which the app
	/// never writes (it writes the console user's configuration), and a present one is never moved or removed.
	func repairAndStartCore() throws -> OwnedRuntimeCoreServiceOwner? {
		try startingCore { try $0.repair() }
	}
	private func startingCore<T>(_ body: (OwnedRuntimeCoreStart<OwnedRuntimeCoreServiceOwner>) throws -> T) throws -> T {
		guard !Thread.isMainThread else { throw OwnedRuntimeInstallFailure.traced(.principal) }
		lock.lock(); defer { lock.unlock() }
		guard !serviceTouched, !committed, custody == nil else { throw OwnedRuntimeInstallFailure.traced(.destination) }
		let place = site.helper
		return try body(OwnedRuntimeCoreStart(target: Self.target, run: { try self.site.run($0).status },
			verify: { try self.verifyForPlistCustody() },
			prepareCustody: { adoptExisting in
				let custody = try OwnedRuntimeCorePlistCustody.createProduction(owner: self, at: place, adoptExisting: adoptExisting); self.custody = custody
				try custody.prepare()
			},
			prepareDirectories: {
				try Self.prepareDirectories(parent: place.support, protected: place.protected, admission: { try self.verifyForPlistCustody() })
			},
			// Missing ancestors and denied observations refuse. They never become guessed ENOENT grants.
			configurationAbsent: { try Self.configurationAbsent(parent: place.support.appendingPathComponent("RemapRuntime/config"), protected: place.protected) },
			custodyCurrent: { self.custody?.current() == true },
			touch: { self.serviceTouched = true },
			observe: { OwnedRuntimeCoreServiceOwner.acquire(afterProvision: self, self.site) },
			commit: { core in
				guard core.startedCoreObservation(forProvision: self), self.custody?.commitRegistered(core: core, owner: self) == true else { return false }
				self.committed = true; return true
			}))
	}
	/// Whether this provision created or adopted a Core plist custody.
	func holdsPlistCustody() -> Bool { lock.lock(); defer { lock.unlock() }; return custody != nil }
	/// Whether a Core service step already ran, so a failure leaves service debt rather than a clean refusal.
	func touchedService() -> Bool { lock.lock(); defer { lock.unlock() }; return serviceTouched }
	/// Releases a repair's observations when it touched no Core service (the Core job was already loaded).
	func retireUntouchedObservations() -> Bool {
		lock.lock(); defer { lock.unlock() }
		guard !serviceTouched, !committed, custody == nil else { return false }
		do { try verifyForPlistCustody(); return closeOwnedObservations() } catch { return false }
	}
	/// A typed original owner supplies the same kernel EX custody; no second independent lock is acquired.
	func withCoreNamespace<T>(_ body: (OwnedRuntimeServiceLifecycleLock) throws -> T) throws -> T {
		lock.lock(); defer { lock.unlock() }
		guard serviceTouched, !committed, let custody, custody.current() else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
		try verifyForPlistCustody(); return try body(lifecycle)
	}
	/// Releases only this helper's completed provision observations, never the persistent idle Core process.
	func retireCommittedObservations() -> Bool {
		lock.lock(); defer { lock.unlock() }
		if closeAttempted { return !closeRefused }
		guard committed else { return false }
		do { try verifyForPlistCustody(); return closeOwnedObservations() } catch { return false }
	}
	private func closeOwnedObservations() -> Bool {
		if closeAttempted { return !closeRefused }; closeAttempted = true
		if !helper.releaseOwnedDescriptors() { closeRefused = true }
		if !runtime.releaseOwnedDescriptors() { closeRefused = true }
		if !payload.releaseOwnedDescriptors() { closeRefused = true }
		if !publisher.retire() { closeRefused = true }
		if publicationParent == nil && !lifecycle.retire() { closeRefused = true }
		return !closeRefused
	}
	func rollbackUnregisteredPlist() -> Bool {
		lock.lock(); defer { lock.unlock() }
		guard !serviceTouched, !committed, let custody else { return false }
		do { try verifyForPlistCustody(); return custody.rollbackUnregistered() } catch { return false }
	}
	#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	static func fixturePrepareDirectories(parent: URL) throws { try prepareDirectories(parent: parent, protected: false, admission: {}) }
	static func fixtureIdleRevision(_ bytes: Data) -> Bool { idleRevision(bytes) }
	static func fixturePlist() throws -> Data { try plistBytes() }
	static func fixtureRollback(parent: URL, afterPin: (() throws -> Void)? = nil) throws -> Bool {
		try OwnedRuntimeCorePlistCustody.fixtureRollback(parent: parent, bytes: plistBytes(), restart: false, afterPin: afterPin)
	}
	static func fixtureRestartRollback(parent: URL, afterPin: (() throws -> Void)? = nil) throws -> Bool {
		try OwnedRuntimeCorePlistCustody.fixtureRollback(parent: parent, bytes: plistBytes(), restart: true, afterPin: afterPin)
	}
	static func fixtureConfigurationAbsent(parent: URL) throws -> Bool { try configurationAbsent(parent: parent, protected: false) }
	#endif
}

/// The order in which the Core service is started, apart from what each step asks the system.
struct OwnedRuntimeCoreStart<Core> {
	/// launchctl's status for a label it does not know.
	private static var unknownService: Int32 { 113 }
	private static var observationTimeout: TimeInterval { 10 }
	let target: String
	/// The one closed door to launchd: it refuses any command outside the owned services.
	var run: ([String]) throws -> Int32 = { try OwnedRuntimeCoreLaunchctl.run(arguments: $0).status }
	let verify: () throws -> Void
	/// Creates, or adopts when asked, the exact plist and its ledger.
	let prepareCustody: (Bool) throws -> Void
	let prepareDirectories: () throws -> Void
	let configurationAbsent: () throws -> Bool
	let custodyCurrent: () -> Bool
	/// From here a failure leaves service debt, never a clean refusal.
	let touch: () -> Void
	let observe: () -> Core?
	let commit: (Core) -> Bool
	var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
	var pause: () -> Void = { usleep(LauncherTimings.ownedRuntimeCoreServicePoll.microseconds) }

	/// The first install's start: a Core job launchd already knows is refused.
	func provision() throws -> Core {
		try verify()
		let status = try run(["print", target])
		guard status == Self.unknownService else { throw refusal("print", status, .destination) }
		return try start(adoptExisting: false)
	}
	/// The repair's start: a loaded Core job is left as it is and answers nil.
	func repair() throws -> Core? {
		try verify()
		let status = try run(["print", target])
		if status == 0 { OwnedRuntimeInstallTrail.note("core-already-loaded"); return nil }
		guard status == Self.unknownService else { throw refusal("print", status, .destination) }
		return try start(adoptExisting: true)
	}
	private func refusal(_ step: String, _ status: Int32, _ failure: OwnedRuntimeInstallFailure) -> OwnedRuntimeInstallFailure {
		OwnedRuntimeInstallTrail.note("core-" + step + "-" + String(status))
		return .traced(failure)
	}
	private func requireUnchanged() throws {
		try verify()
		guard try configurationAbsent() else { throw OwnedRuntimeInstallFailure.traced(.source) }
		guard custodyCurrent() else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
	}
	private func start(adoptExisting: Bool) throws -> Core {
		try prepareCustody(adoptExisting)
		try prepareDirectories()
		try requireUnchanged()
		touch()
		let bootstrap = try run(["bootstrap", "system", "/Library/LaunchDaemons/\(Identifiers.ServiceLabels.macosCore).plist"])
		guard bootstrap == 0 else { throw refusal("bootstrap", bootstrap, .cleanupPending) }
		try requireUnchanged()
		let kickstart = try run(["kickstart", target])
		// The bootstrap already started a job that runs at load: launchd then answers EALREADY to the kickstart.
		guard kickstart == 0 || kickstart == EALREADY else { throw refusal("kickstart", kickstart, .cleanupPending) }
		// Real dynamic code, kernel birth, launchd observation and native exit monitor are required separately.
		let deadline = uptime() + Self.observationTimeout
		while true {
			try verify(); guard custodyCurrent() else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
			if let core = observe() {
				guard commit(core) else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
				return core
			}
			if uptime() >= deadline { OwnedRuntimeInstallTrail.note("core-observation-timeout"); throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
			pause()
		}
	}
}

/// What an install or a repair asks of a provision, in the order it asks: the Core, the keyboard daemon, the end.
struct OwnedRuntimeServiceSteps {
	/// Starts the Core, and answers what releases this helper's observations once both services run.
	let startCore: () throws -> () -> Bool
	let startVirtualHID: () throws -> Void
	let touchedService: () -> Bool
	let holdsPlistCustody: () -> Bool
	let rollbackUnregisteredPlist: () -> Bool
}
extension OwnedRuntimeServiceSteps {
	/// The first install's services, inside its own publication.
	init(installing provision: OwnedRuntimeCoreProvisionOwner) {
		self.init(provision, startCore: {
			let core = try provision.provisionAndStartCore()
			return { core.retireStartedObservation(forProvision: provision) && provision.retireCommittedObservations() }
		}, adoptExisting: false)
	}
	/// A repair's services: the exact plists already on disk are adopted, and a loaded job is left alone.
	init(repairing provision: OwnedRuntimeCoreProvisionOwner) {
		self.init(provision, startCore: {
			guard let core = try provision.repairAndStartCore() else { return provision.retireUntouchedObservations }
			return { core.retireStartedObservation(forProvision: provision) && provision.retireCommittedObservations() }
		}, adoptExisting: true)
	}
	private init(_ provision: OwnedRuntimeCoreProvisionOwner, startCore: @escaping () throws -> () -> Bool, adoptExisting: Bool) {
		self.init(startCore: startCore,
			startVirtualHID: { try OwnedRuntimeVirtualHIDProvisionOwner.provision(within: provision, adoptExisting: adoptExisting) },
			touchedService: provision.touchedService, holdsPlistCustody: provision.holdsPlistCustody,
			rollbackUnregisteredPlist: provision.rollbackUnregisteredPlist)
	}
}
