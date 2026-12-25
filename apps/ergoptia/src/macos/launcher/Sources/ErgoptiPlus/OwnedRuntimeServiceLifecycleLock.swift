// Sources/ErgoptiPlus/OwnedRuntimeServiceLifecycleLock.swift
// Kernel namespace custody: CLI inherits the same flock open-file-description, including after launcher death.
import Darwin
import Foundation
import Security

@_silgen_name("ergopti_owned_runtime_lifecycle_child_descriptor")
private func ownedRuntimeLifecycleChildDescriptor() -> Int32

/// What a program of this product works on, and what the system answers it. The defaults are the administrator's
/// staged helper on a real Mac: only a test names other places or another system.
struct OwnedRuntimeHelperSite {
	var surroundings = OwnedRuntimePublisherIdentity.Surroundings()
	var publisher: () -> OwnedRuntimePublisherIdentity? = { OwnedRuntimePublisherIdentity.currentStagedInstaller() }
	var resources: () -> URL? = { Bundle.main.resourceURL }
	/// The product's folder and the system's service files, and whether both must belong to root.
	var support = URL(fileURLWithPath: "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)", isDirectory: true)
	var services = URL(fileURLWithPath: "/Library/LaunchDaemons", isDirectory: true), protected = true
	/// Refuse a folder that is not exactly the signed products: as published, and as the build signed them.
	var validateInstalled: (URL, Data) throws -> Void = { try OwnedRuntimeInstallOwner.validateInstalledProductsForPeer(at: $0, leaf: $1) }
	var validateSigned: (URL, Data) throws -> Void = { try OwnedRuntimeInstallOwner.validateSignedProductsForBuild(at: $0, leaf: $1) }
	var runtime: URL { support.appendingPathComponent("Runtime", isDirectory: true) }

	func runsAsRoot() -> Bool { surroundings.users() == (0, 0) }
	/// Whether root runs the staged helper's own bundle.
	func isAdministratorHelper() -> Bool {
		runsAsRoot() && surroundings.identifier() == Identifiers.SigningIds.runtimeInstaller && surroundings.bundle().pathExtension == "app"
	}
	/// The certificate the running helper is validly signed with now.
	func leaf(of principal: SecCode) -> Data? {
		OwnedRuntimePublisherSignature.currentLeaf(principal, role: .installer, system: surroundings.system)
	}
	/// The running helper's own code, when this publisher signed it.
	func principal(signedBy publisher: OwnedRuntimePublisherIdentity) -> SecCode? {
		let (copied, running) = surroundings.principal()
		guard copied == errSecSuccess, let principal = running, leaf(of: principal) == publisher.leaf else { return nil }
		return principal
	}
	func tree(_ root: URL, includeChildren: Bool = true) throws -> OwnedRuntimeInstallTree {
		try OwnedRuntimeInstallTree(root: root, protected: protected, includeChildren: includeChildren)
	}
}

/// Shared image leases prevent a cooperating root installer from replacing live images.
/// Neither holding a lock nor releasing it proves process/capture/VHD readiness or retirement.
final class OwnedRuntimeServiceLifecycleLock {
	// This original OFD remains rooted until every native debt acknowledges, independently of caller ARC.
	private static let rootLock = NSLock()
	private static var active: [ObjectIdentifier: OwnedRuntimeServiceLifecycleLock] = [:]
	private static func retained(_ owner: OwnedRuntimeServiceLifecycleLock) -> OwnedRuntimeServiceLifecycleLock {
		rootLock.lock(); active[ObjectIdentifier(owner)] = owner; rootLock.unlock(); return owner
	}
	private static let name = ".runtime-service-lifecycle-lock"
	private let lock = NSLock()
	private let parent: OwnedRuntimeInstallTree, parentDescriptor: Int32, descriptor: Int32
	private let identity: stat, protected: Bool, exclusive: Bool
	private let admission: () throws -> Void
	private let admissionTree: OwnedRuntimeInstallTree?
	private let publisher: OwnedRuntimePublisherIdentity?, installedPublisher: OwnedRuntimeInstalledPublisher?
	private var revoked = false, closeRefused = false
	#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private final class InitializerRetirementObservation { var result: Bool? }
	private static let initializerObservationKey = "fr.ergopti.tests.lifecycle-initializer-retirement"
	private var initializerRetirementObservation: InitializerRetirementObservation?
	#endif

	/// Normal signed launcher obtains shared namespace custody; no caller options or image paths are accepted.
	static func acquireShared(_ site: OwnedRuntimeHelperSite = OwnedRuntimeHelperSite(publisher: { OwnedRuntimePublisherIdentity.currentLauncher() }),
		installed: () -> OwnedRuntimeInstalledPublisher? = { OwnedRuntimeInstalledPublisher.acquire() }) -> OwnedRuntimeServiceLifecycleLock? {
		guard let publisher = site.publisher(), let installed = installed(), installed.leaf == publisher.leaf else { return nil }
		return acquire(site, publisher: publisher, installed: installed)
	}
	/// Only the distinct protected privileged helper obtains exclusive replacement/service namespace custody.
	static func acquireExclusive(_ site: OwnedRuntimeHelperSite = OwnedRuntimeHelperSite()) -> OwnedRuntimeServiceLifecycleLock? {
		site.publisher().flatMap { acquire(site, publisher: $0, installed: nil) }
	}
	private static func acquire(_ site: OwnedRuntimeHelperSite, publisher: OwnedRuntimePublisherIdentity,
		installed: OwnedRuntimeInstalledPublisher?) -> OwnedRuntimeServiceLifecycleLock? {
		let exclusive = installed == nil
		do {
			let image = try OwnedRuntimeInstallTree(root: site.surroundings.bundle(), protected: exclusive && site.protected, includeChildren: exclusive)
			let admission = {
				guard publisher.current(), installed?.current() != false else { throw OwnedRuntimeInstallFailure.traced(.principal) }
				try image.verifyAnchor()
				if exclusive { try image.verify() }
				guard publisher.current(), installed?.current() != false else { throw OwnedRuntimeInstallFailure.traced(.principal) }
			}
			return retained(try OwnedRuntimeServiceLifecycleLock(parentURL: site.support, protected: site.protected,
				exclusive: exclusive, create: exclusive, admissionTree: image, publisher: publisher, installedPublisher: installed, admission: admission))
		} catch { return nil }
	}
	private static func signingLeaf(_ principal: SecCode, identifier: String) -> Data? {
		guard let role = OwnedRuntimePublisherSignature.Role(rawValue: identifier),
			role == .launcher || role == .installer else { return nil }
		// The original publisher checks real CMS, all slices and the exact same leaf.
		// Lifecycle custody must not independently exclude that owned self-signed publisher.
		return OwnedRuntimePublisherSignature.currentLeaf(principal, role: role)
	}
	private init(parentURL: URL, protected: Bool, exclusive: Bool, create: Bool,
		admissionTree: OwnedRuntimeInstallTree?, publisher: OwnedRuntimePublisherIdentity? = nil,
		installedPublisher: OwnedRuntimeInstalledPublisher? = nil, admission: @escaping () throws -> Void) throws {
		self.protected = protected; self.exclusive = exclusive; self.admission = admission; self.admissionTree = admissionTree
		self.publisher = publisher; self.installedPublisher = installedPublisher
		#if ERGOPTI_GUARDIAN_TEST_SUPPORT
		initializerRetirementObservation = Thread.current.threadDictionary[Self.initializerObservationKey] as? InitializerRetirementObservation
		#endif
		parent = try OwnedRuntimeInstallTree(root: parentURL, protected: protected, includeChildren: false)
		let acquiredParentDescriptor = try parent.duplicateRootDescriptor()
		parentDescriptor = acquiredParentDescriptor
		var opened: Int32 = -1, completed = false
		defer { if !completed { if opened >= 0 { Darwin.close(opened) }; Darwin.close(acquiredParentDescriptor) } }
		try admission(); try parent.verifyAnchor()
		if create {
			opened = openat(parentDescriptor, Self.name, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
			if opened >= 0 {
				guard fchmod(opened, 0o644) == 0, fsync(opened) == 0, fsync(parentDescriptor) == 0 else {
					throw OwnedRuntimeInstallFailure.traced(.cleanupPending)
				}
			} else { guard errno == EEXIST else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) } }
		}
		if opened < 0 { opened = openat(parentDescriptor, Self.name, (exclusive ? O_RDWR : O_RDONLY) | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK) }
		guard opened >= 0, flock(opened, (exclusive ? LOCK_EX : LOCK_SH) | LOCK_NB) == 0 else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
		var held = stat(); guard fstat(opened, &held) == 0 else { throw OwnedRuntimeInstallFailure.traced(.source) }
		descriptor = opened; identity = held
		completed = true // All stored properties are initialized; deinit now owns both descriptors.
		try verify()
	}
	deinit {
		let acknowledged = retire()
		#if ERGOPTI_GUARDIAN_TEST_SUPPORT
		initializerRetirementObservation?.result = acknowledged
		#endif
	}
	private static func emptyACL(_ descriptor: Int32) throws {
		errno = 0
		if let acl = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED) {
			defer { acl_free(UnsafeMutableRawPointer(acl)) }
			var entry: acl_entry_t?; errno = 0
			guard acl_valid(acl) == 0, acl_get_entry(acl, Int32(ACL_FIRST_ENTRY.rawValue), &entry) == -1, errno == EINVAL else {
				throw OwnedRuntimeInstallFailure.traced(.protection)
			}
		} else if errno != ENOENT { throw OwnedRuntimeInstallFailure.traced(.protection) } // Libc answers NULL/ENOENT for a file without an extended ACL (filesec_get_property): that is the empty ACL, not a refusal.
	}
	private func verify(checkAdmission: Bool = true) throws {
		guard !revoked, !closeRefused else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
		if checkAdmission { try admission() }; try parent.verifyAnchor()
		var held = stat(), named = stat()
		guard fstat(descriptor, &held) == 0, fstatat(parentDescriptor, Self.name, &named, AT_SYMLINK_NOFOLLOW) == 0,
			held.st_dev == identity.st_dev, held.st_ino == identity.st_ino, named.st_dev == held.st_dev, named.st_ino == held.st_ino,
			held.st_uid == identity.st_uid, named.st_uid == held.st_uid, !protected || held.st_uid == 0,
			held.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), held.st_mode & 0o7777 == 0o644,
			held.st_nlink == 1, held.st_size == 0 else { throw OwnedRuntimeInstallFailure.traced(.protection) }
		try Self.emptyACL(descriptor)
	}
	func current() -> Bool { lock.lock(); defer { lock.unlock() }; do { try verify(); return true } catch { return false } }
	/// An abandoned durable installation ledger still fences image admission after its helper exits.
	/// Native lock currentness alone is not transaction completion or runtime readiness.
	func permitsInstalledImages() -> Bool {
		lock.lock(); defer { lock.unlock() }
		do { try verify(); return journalAbsent(".runtime-install-journal") && journalAbsent(".runtime-service-journal") && journalAbsent(".runtime-vhid-service-journal") && journalAbsent(".runtime-bootstrap-journal") && journalAbsent(".runtime-maintenance-journal") } catch { return false }
	}
	/// A real root recovery owner can observe service debt; unfinished image installation still refuses it.
	func permitsServiceProvision() -> Bool {
		lock.lock(); defer { lock.unlock() }
		do { try verify(); return journalAbsent(".runtime-install-journal") } catch { return false }
	}
	private func journalAbsent(_ name: String) -> Bool {
		var ledger = stat(); errno = 0
		return fstatat(parentDescriptor, name, &ledger, AT_SYMLINK_NOFOLLOW) == -1 && errno == ENOENT
	}
	/// Only this current admitted root helper lends its held EX for removing its own stage.
	/// The closure is revoked on return, and continues to inspect actual namespace FD/ACL custody
	/// after the first intentional unlink makes this helper's resource paths unavailable.
	func withBootstrapStageRemoval<T>(_ body: (() -> Bool) throws -> T) throws -> T {
		lock.lock(); defer { lock.unlock() }
		guard protected, exclusive, getuid() == 0, geteuid() == 0 else { throw OwnedRuntimeInstallFailure.traced(.principal) }
		try verify(); let creator = getpid(); var active = true; defer { active = false }
		return try body {
			guard active, getpid() == creator, getuid() == 0, geteuid() == 0 else { return false }
			do { try self.verify(checkAdmission: false); return true } catch { return false }
		}
	}
	/// The fixed dup2 action preserves the same OFD under CLOEXEC_DEFAULT. No raw lock FD leaves this owner.
	/// Caller retains its image lease until the exact child/socket/pipe retirement; this action is not a child ACK.
	func installInheritance(actions: inout posix_spawn_file_actions_t?) throws {
		lock.lock(); defer { lock.unlock() }
		try verify()
		let destination = ownedRuntimeLifecycleChildDescriptor()
		guard destination > STDERR_FILENO, destination != descriptor,
			posix_spawn_file_actions_adddup2(&actions, descriptor, destination) == 0 else { throw OwnedRuntimeInstallFailure.traced(.source) }
	}
	/// Close this process's references only. Explicit LOCK_UN would also unlock a surviving inherited CLI reference.
	func retire() -> Bool {
		lock.lock(); defer { lock.unlock() }
		guard !revoked else { return !closeRefused }; revoked = true
		if Darwin.close(parentDescriptor) != 0 { closeRefused = true }
		if !parent.releaseOwnedDescriptors() { closeRefused = true }
		if let admissionTree, !admissionTree.releaseOwnedDescriptors() { closeRefused = true }
		if let publisher, !publisher.retire() { closeRefused = true }
		if let installedPublisher, !installedPublisher.retire() { closeRefused = true }
		// Explicit LOCK_UN is never used: inherited descendants hold this same open-file-description.
		// Drop this process's actual SH/EX reference only after all other resources acknowledged.
		if !closeRefused && Darwin.close(descriptor) != 0 { closeRefused = true }
		if !closeRefused { Self.rootLock.lock(); Self.active.removeValue(forKey: ObjectIdentifier(self)); Self.rootLock.unlock() }
		return !closeRefused
	}
	#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	/// Real temporary namespace only. Injected admission refusal cannot create a publisher or installed capability.
	static func fixtureRejectedInitializerRetirement(parent: URL, rejectAt: Int) throws -> Bool? {
		guard rejectAt == 1 || rejectAt == 2, Thread.current.threadDictionary[initializerObservationKey] == nil else {
			throw OwnedRuntimeInstallFailure.traced(.source)
		}
		let observation = InitializerRetirementObservation()
		Thread.current.threadDictionary[initializerObservationKey] = observation
		defer { Thread.current.threadDictionary.removeObject(forKey: initializerObservationKey) }
		var admissions = 0
		do {
			let unexpected = try OwnedRuntimeServiceLifecycleLock(parentURL: parent, protected: false,
				exclusive: true, create: true, admissionTree: nil, admission: {
					admissions += 1
					if admissions == rejectAt { throw OwnedRuntimeInstallFailure.traced(.principal) }
				})
			_ = unexpected.retire()
			throw OwnedRuntimeInstallFailure.traced(.source)
		} catch OwnedRuntimeInstallFailure.principal {
			guard admissions == rejectAt else { throw OwnedRuntimeInstallFailure.traced(.source) }
			return observation.result
		}
	}
	/// Native disposable actors inspect only their real executing closed-role signature.
	/// This does not acquire a lifecycle lock or any publisher/install/capture capability.
	static func fixtureCurrentPublisherSignature() -> Bool {
		var principal: SecCode?
		guard SecCodeCopySelf([], &principal) == errSecSuccess, let principal else { return false }
		return signingLeaf(principal, identifier: kErgoptiBundleId) != nil
			|| signingLeaf(principal, identifier: Identifiers.SigningIds.runtimeInstaller) != nil
	}
	/// This actual invalid-FD native observation creates only sticky cleanup debt, never native authority.
	func fixtureObserveEarlierNativeCloseRefusal() -> Bool {
		lock.lock(); defer { lock.unlock() }
		guard !revoked, Darwin.close(-1) == -1, errno == EBADF else { return false }
		closeRefused = true; return true
	}
	/// Actual disposable native flock controls contain no production SecCode/peer/CLI-image capability.
	static func fixtureAcquire(parent: URL, exclusive: Bool, create: Bool = false) throws -> OwnedRuntimeServiceLifecycleLock {
		retained(try OwnedRuntimeServiceLifecycleLock(parentURL: parent, protected: false, exclusive: exclusive, create: create,
			admissionTree: nil, admission: {}))
	}
	#endif
}
