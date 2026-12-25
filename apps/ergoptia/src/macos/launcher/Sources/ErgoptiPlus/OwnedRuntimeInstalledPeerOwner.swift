// Sources/ErgoptiPlus/OwnedRuntimeInstalledPeerOwner.swift
// Same-process native installed-image custody; no serialized token, READY flag or transferable Swift object.
import CPOSIXCompatibility
import Darwin
import Foundation
import Security

final class OwnedRuntimeInstalledPeerOwner {
	// Native custody survives caller reference loss until fully acknowledged explicit retirement.
	private static let rootLock = NSLock()
	private static var active: [ObjectIdentifier: OwnedRuntimeInstalledPeerOwner] = [:]
	private static let runtime = URL(fileURLWithPath: "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)/Runtime", isDirectory: true)
	/// A program of the installed runtime, and how a running copy of it is recognized.
	enum Image {
		case console, cli
		/// The folders below the runtime, then the program's own name.
		var folders: [String] { self == .console ? ["Ergoptia-Remap-Console.app", "Contents", "MacOS"] : ["bin"] }
		var name: String { self == .console ? "Ergoptia-Remap-Console" : "ergoptia_remap_cli" }
		var role: OwnedRuntimePublisherSignature.Role { self == .console ? .console : .cli }
		func program(in runtime: URL) -> URL { (folders + [name]).reduce(runtime) { $0.appendingPathComponent($1) } }
		/// Where Security may say that a running copy is: a bundle's program is also named by its bundle.
		func places(in runtime: URL) -> [URL] {
			let program = program(in: runtime).standardizedFileURL
			return self == .console ? [program, runtime.appendingPathComponent(folders[0]).standardizedFileURL] : [program]
		}
	}
	/// Where the runtime is installed and what the system answers about it and about the running launcher.
	struct Installation {
		var surroundings = OwnedRuntimePublisherIdentity.Surroundings()
		var runtime = OwnedRuntimeInstalledPeerOwner.runtime, protected = true, owner: uid_t = 0
		var lifecycle: () -> OwnedRuntimeServiceLifecycleLock? = { OwnedRuntimeServiceLifecycleLock.acquireShared() }
		var validate: (URL, Data) throws -> Void = { try OwnedRuntimeInstallOwner.validateInstalledProductsForPeer(at: $0, leaf: $1) }
		/// The running code of a process.
		var guest: (pid_t) -> SecCode? = { process in
			var guest: SecCode?
			let attributes = [kSecGuestAttributePid as String: NSNumber(value: process)] as CFDictionary
			return SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess ? guest : nil
		}
	}
	private let lock = NSRecursiveLock()
	private let publisher: OwnedRuntimePublisherIdentity
	private let principal: SecCode, leaf: Data, launcher: OwnedRuntimeInstallTree, runtimeTree: OwnedRuntimeInstallTree
	private let lifecycle: OwnedRuntimeServiceLifecycleLock, installation: Installation
	private var revoked = false, closeAttempted = false, closeRefused = false, outstanding = 0
	private init(publisher: OwnedRuntimePublisherIdentity, principal: SecCode, leaf: Data, launcher: OwnedRuntimeInstallTree,
		runtime: OwnedRuntimeInstallTree, lifecycle: OwnedRuntimeServiceLifecycleLock, installation: Installation) {
		self.publisher = publisher; self.principal = principal; self.leaf = leaf; self.launcher = launcher
		self.runtimeTree = runtime; self.lifecycle = lifecycle; self.installation = installation
	}
	/// Only the actual normal signed launcher may bind its actual protected installed inventory.
	/// No caller principal, path, fixture receipt, token or readiness boolean is admitted.
	static func acquire(_ installation: Installation = Installation()) -> OwnedRuntimeInstalledPeerOwner? {
		let surroundings = installation.surroundings
		guard launcherUser(surroundings), surroundings.bundle().pathExtension == "app",
			case .success(let publisher) = OwnedRuntimePublisherIdentity.acquireLauncher(in: surroundings) else { return nil }
		let (copied, running) = surroundings.principal()
		guard copied == errSecSuccess, let principal = running,
			let leaf = signingLeaf(principal, surroundings), leaf == publisher.leaf, let lifecycle = installation.lifecycle() else { return nil }
		var completed = false
		defer { if !completed { _ = lifecycle.retire() } }
		do {
			let launcher = try OwnedRuntimeInstallTree(root: surroundings.bundle(), protected: false, includeChildren: false)
			let runtime = try OwnedRuntimeInstallTree(root: installation.runtime, protected: installation.protected)
			try runtime.verify()
			try installation.validate(installation.runtime, leaf)
			try runtime.verify(); try launcher.verifyAnchor()
			guard publisher.current(), lifecycle.current(), lifecycle.permitsInstalledImages(), signingLeaf(principal, surroundings) == leaf else { throw OwnedRuntimeInstallFailure.traced(.principal) }
			let owner = OwnedRuntimeInstalledPeerOwner(publisher: publisher, principal: principal, leaf: leaf, launcher: launcher,
				runtime: runtime, lifecycle: lifecycle, installation: installation)
			Self.rootLock.lock(); Self.active[ObjectIdentifier(owner)] = owner; Self.rootLock.unlock()
			completed = true; return owner
		} catch { return nil }
	}
	private static func launcherUser(_ surroundings: OwnedRuntimePublisherIdentity.Surroundings) -> Bool {
		let users = surroundings.users()
		return users.real != 0 && users.real == users.effective && surroundings.identifier() == kErgoptiBundleId
	}
	private static func signingLeaf(_ principal: SecCode, _ surroundings: OwnedRuntimePublisherIdentity.Surroundings) -> Data? {
		OwnedRuntimePublisherSignature.currentLeaf(principal, role: .launcher, system: surroundings.system)
	}
	private func verify() throws {
		guard !revoked, !closeRefused, publisher.current(), Self.launcherUser(installation.surroundings),
			Self.signingLeaf(principal, installation.surroundings) == leaf, lifecycle.current(), lifecycle.permitsInstalledImages() else {
			throw OwnedRuntimeInstallFailure.traced(.principal)
		}
		try launcher.verifyAnchor(); try runtimeTree.verify()
	}
	/// Native currentness observation only; this creates no peer, image lease, process or readiness authority.
	func current() -> Bool { lock.lock(); defer { lock.unlock() }; do { try verify(); return true } catch { return false } }
	func acquireCLIImage() -> CLIImageLease? {
		pin(.cli).map { CLIImageLease(owner: self, image: .cli, descriptor: $0, identity: $1) }
	}
	/// The Console image is a distinct protected leaf, not a CLI or process capability.
	func acquireConsoleImage() -> ConsoleImageLease? {
		pin(.console).map { ConsoleImageLease(owner: self, image: .console, descriptor: $0, identity: $1) }
	}
	/// Opens one installed program through its own folders and counts it as outstanding.
	private func pin(_ image: Image) -> (Int32, stat)? {
		lock.lock(); defer { lock.unlock() }
		var ancestors: [Int32] = [], descriptor: Int32 = -1, published = false
		func closeAncestors() -> Bool {
			var acknowledged = true
			for retained in ancestors.reversed() { if Darwin.close(retained) != 0 { acknowledged = false; closeRefused = true } }
			ancestors.removeAll(); return acknowledged
		}
		defer {
			_ = closeAncestors()
			if !published && descriptor >= 0 && Darwin.close(descriptor) != 0 { closeRefused = true }
		}
		do {
			try verify()
			var parent = try runtimeTree.duplicateRootDescriptor(); ancestors.append(parent)
			for component in image.folders {
				let next = openat(parent, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
				guard next >= 0 else { throw OwnedRuntimeInstallFailure.traced(.source) }
				ancestors.append(next); parent = next
			}
			descriptor = openat(parent, image.name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
			guard descriptor >= 0 else { throw OwnedRuntimeInstallFailure.traced(.source) }
			var identity = stat()
			guard fstat(descriptor, &identity) == 0, identity.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
				leaseCurrent(image, descriptor, identity: identity), closeAncestors() else { throw OwnedRuntimeInstallFailure.traced(.protection) }
			try verify()
			outstanding += 1; published = true
			return (descriptor, identity)
		} catch { return nil }
	}
	private func leaseCurrent(_ image: Image, _ descriptor: Int32, identity: stat) -> Bool {
		lock.lock(); defer { lock.unlock() }
		do {
			try verify()
			var held = stat(), named = stat()
			return fstat(descriptor, &held) == 0 && lstat(image.program(in: installation.runtime).path, &named) == 0
				&& held.st_dev == identity.st_dev && held.st_ino == identity.st_ino
				&& named.st_dev == held.st_dev && named.st_ino == held.st_ino
				&& held.st_uid == installation.owner && held.st_mode == identity.st_mode && held.st_size == identity.st_size
				&& held.st_nlink == 1
		} catch { return false }
	}
	private func inheritance(_ image: Image, _ descriptor: Int32, identity: stat, actions: inout posix_spawn_file_actions_t?) throws {
		lock.lock(); defer { lock.unlock() }
		guard leaseCurrent(image, descriptor, identity: identity) else { throw OwnedRuntimeInstallFailure.traced(.mutated) }
		try lifecycle.installInheritance(actions: &actions)
	}
	/// The supplied observation is compared to original native kernel observations; it is never itself authority.
	private func guestCurrent(_ observation: ergopti_owned_program_observation, _ image: Image, descriptor: Int32, identity: stat) -> Bool {
		lock.lock(); defer { lock.unlock() }
		return leaseCurrent(image, descriptor, identity: identity)
			&& Self.guestLeaf(observation, image, in: installation) == leaf
			&& leaseCurrent(image, descriptor, identity: identity)
	}
	/// Whether the kernel still shows that very process, started then, leading its own group.
	static func sameBirth(_ original: ergopti_owned_program_observation, _ current: ergopti_owned_program_observation) -> Bool {
		current.error_code == 0 && !current.nonlive && original.process_id == current.process_id
			&& original.process_group_id == current.process_group_id && original.start_seconds == current.start_seconds
			&& original.start_microseconds == current.start_microseconds
	}
	private static func currentNativeParent(_ identifier: pid_t) -> Bool {
		guard identifier > 0 else { return false }
		var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, identifier]
		var native = kinfo_proc(), size = MemoryLayout<kinfo_proc>.size
		let status = query.withUnsafeMutableBufferPointer { values in
			sysctl(values.baseAddress, u_int(values.count), &native, &size, nil, 0)
		}
		return status == 0 && size == MemoryLayout<kinfo_proc>.size
			&& native.kp_proc.p_pid == identifier && native.kp_eproc.e_ppid == getpid()
	}
	private static func running(_ observation: ergopti_owned_program_observation, _ image: Image) -> Bool {
		sameBirth(observation, ergopti_owned_program_observe(observation.process_id))
			&& (image == .console || currentNativeParent(observation.process_id))
	}
	/// The signer of a running copy of this installed program, or nil when the process is anything else.
	static func guestLeaf(_ observation: ergopti_owned_program_observation, _ image: Image, in installation: Installation) -> Data? {
		let surroundings = installation.surroundings
		guard observation.error_code == 0, !observation.nonlive, observation.process_id > 0,
			observation.process_group_id == observation.process_id, running(observation, image),
			let guest = installation.guest(observation.process_id),
			let leaf = OwnedRuntimePublisherSignature.currentLeaf(guest, role: image.role, system: surroundings.system) else { return nil }
		let (copied, observed) = surroundings.system.staticCode(guest)
		guard copied == errSecSuccess, let code = observed, let path = surroundings.path(code) else { return nil }
		let (read, fields) = surroundings.system.information(code)
		guard read == errSecSuccess, let main = fields?[kSecCodeInfoMainExecutable as String] as? URL,
			main.standardizedFileURL == image.program(in: installation.runtime).standardizedFileURL,
			image.places(in: installation.runtime).contains(path.standardizedFileURL), running(observation, image) else { return nil }
		return leaf
	}
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	/// Observation-only negatives; these do not acquire a peer/image lease or accept caller path/leaf authority.
	static func fixtureCLIExecutableGuest(_ observation: ergopti_owned_program_observation) -> Bool { guestLeaf(observation, .cli, in: Installation()) != nil }
	static func fixtureCurrentNativeParent(_ identifier: pid_t) -> Bool { currentNativeParent(identifier) }
#endif
	private func releaseLease(closeAcknowledged: Bool) {
		lock.lock(); defer { lock.unlock() }
		if !closeAcknowledged { closeRefused = true }
		guard outstanding > 0 else { closeRefused = true; return }
		outstanding -= 1; finishIfUnreferenced()
	}
	func requestRetirement() { lock.lock(); defer { lock.unlock() }; revoked = true; finishIfUnreferenced() }
	private func finishIfUnreferenced() {
		guard revoked, outstanding == 0, !closeAttempted else { return }; closeAttempted = true
		if !runtimeTree.releaseOwnedDescriptors() { closeRefused = true }
		if !launcher.releaseOwnedDescriptors() { closeRefused = true }
		if !publisher.retire() { closeRefused = true }
		// The actual namespace fence remains held if any earlier native custody is unresolved.
		if !closeRefused && !lifecycle.retire() { closeRefused = true }
		if !closeRefused { Self.rootLock.lock(); Self.active.removeValue(forKey: ObjectIdentifier(self)); Self.rootLock.unlock() }
	}
	func retired() -> Bool { lock.lock(); defer { lock.unlock() }; return revoked && closeAttempted && outstanding == 0 && !closeRefused }
	deinit { requestRetirement() }

	/// One installed program held open. Native inheritance keeps replacement fenced through abrupt launcher death,
	/// independently of Swift object lifetime. The caller settles its real child, sockets and pipes first.
	class ImageLease {
		private let owner: OwnedRuntimeInstalledPeerOwner, image: Image, descriptor: Int32, identity: stat
		private let lock = NSLock()
		private var revoked = false, closeRefused = false
		fileprivate init(owner: OwnedRuntimeInstalledPeerOwner, image: Image, descriptor: Int32, identity: stat) {
			self.owner = owner; self.image = image; self.descriptor = descriptor; self.identity = identity
		}
		var executablePath: String { image.program(in: owner.installation.runtime).path }
		func current() -> Bool { lock.lock(); defer { lock.unlock() }; return !revoked && owner.leaseCurrent(image, descriptor, identity: identity) }
		func guestCurrent(_ observation: ergopti_owned_program_observation) -> Bool {
			lock.lock(); defer { lock.unlock() }
			return !revoked && owner.guestCurrent(observation, image, descriptor: descriptor, identity: identity)
		}
		func installLifecycleInheritance(actions: inout posix_spawn_file_actions_t?) throws {
			lock.lock(); defer { lock.unlock() }; guard !revoked else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
			try owner.inheritance(image, descriptor, identity: identity, actions: &actions)
		}
		func requestRetirement() {
			lock.lock(); defer { lock.unlock() }; guard !revoked else { return }; revoked = true
			closeRefused = Darwin.close(descriptor) != 0; owner.releaseLease(closeAcknowledged: !closeRefused)
		}
		func retired() -> Bool { lock.lock(); defer { lock.unlock() }; return revoked && !closeRefused }
		deinit { requestRetirement() }
	}
	/// Two types, so that neither program's lease can stand for the other's.
	final class ConsoleImageLease: ImageLease {}
	final class CLIImageLease: ImageLease {}
}
