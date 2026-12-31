// Sources/ErgoptiPlus/OwnedRuntimeCoreServiceOwner.swift
// Exact Core process/job retirement; static installation, GUI exit and job absence never grant runtime READY.
import CPOSIXCompatibility
import CoreFoundation
import CryptoKit
import Darwin
import Foundation
import Security

/// The staged helper's place, with the two questions only a service owner asks of the system.
struct OwnedRuntimeCoreSite {
	var helper = OwnedRuntimeHelperSite()
	/// The one closed door to launchd: it refuses any command outside the owned services.
	var run: ([String]) throws -> OwnedRuntimeCoreLaunchctl.Observation = { try OwnedRuntimeCoreLaunchctl.run(arguments: $0) }
	/// The running code of a process.
	var guest: (pid_t) -> SecCode? = { process in
		var code: SecCode?
		let attributes = [kSecGuestAttributePid as String: process] as CFDictionary
		return SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess ? code : nil
	}
	/// Whether pqrs' keyboard daemon is on this Mac.
	var daemonInstalled: () -> Bool = { OwnedRuntimeVirtualHIDProvisionOwner.daemonInstalled() }
}

/// This owner must execute on a dedicated privileged worker, independently of the resident Lua heartbeat.
final class OwnedRuntimeCoreServiceOwner {
	final class RetirementProof {
		private let owner: OwnedRuntimeCoreServiceOwner
		fileprivate init(owner: OwnedRuntimeCoreServiceOwner) { self.owner = owner }
		/// Holding this original owner keeps its native EX namespace custody. It is never whole-runtime STOPPED.
		func current() -> Bool { owner.coreRetiredObservation() }
	}
	private static let unknownServiceStatus: Int32 = 113
	private static let label = Identifiers.ServiceLabels.macosCore
	private static let target = "system/" + label
	private static let runtime = "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)/Runtime"
	private static let core = runtime + "/Ergoptia-Remap-Core.app"
	private static let executable = core + "/Contents/MacOS/Ergoptia-Remap-Core"
	private static let plist = "/Library/LaunchDaemons/" + label + ".plist"
	private let lock = NSRecursiveLock()
	private let publisher: OwnedRuntimePublisherIdentity
	private let principal: SecCode, code: SecCode, leaf: Data, pid: pid_t, seconds: UInt64, microseconds: UInt64
	private let helperTree: OwnedRuntimeInstallTree, runtimeTree: OwnedRuntimeInstallTree
	private let plistFile: OwnedRuntimeCoreServicePlist
	private var monitor: OwnedRuntimeCoreExitObservation?
	private var exited = false, requested = false, refused = false, observationClosed = false, observationCloseRefused = false
	private let lifecycle: OwnedRuntimeServiceLifecycleLock
	private let provisionParent: OwnedRuntimeCoreProvisionOwner?
	private let site: OwnedRuntimeCoreSite
	private init(publisher: OwnedRuntimePublisherIdentity, principal: SecCode, code: SecCode, leaf: Data, pid: pid_t, seconds: UInt64, microseconds: UInt64,
		helper: OwnedRuntimeInstallTree, runtime: OwnedRuntimeInstallTree, plist: OwnedRuntimeCoreServicePlist, lifecycle: OwnedRuntimeServiceLifecycleLock, provisionParent: OwnedRuntimeCoreProvisionOwner?, site: OwnedRuntimeCoreSite) {
		self.site = site; self.publisher = publisher; self.principal = principal; self.code = code; self.leaf = leaf; self.pid = pid; self.seconds = seconds; self.microseconds = microseconds
		helperTree = helper; runtimeTree = runtime; plistFile = plist; self.lifecycle = lifecycle; self.provisionParent = provisionParent
	}
	deinit { _ = closeOwnedObservations() }

	/// No caller path, PID, code identifier, certificate or mock launchd receipt can construct this authority.
	static func acquire(_ site: OwnedRuntimeCoreSite = OwnedRuntimeCoreSite()) -> OwnedRuntimeCoreServiceOwner? {
		guard !Thread.isMainThread else { return nil }
		guard let lifecycle = OwnedRuntimeServiceLifecycleLock.acquireExclusive(site.helper) else { return nil }
		return acquireOriginalNamespace(lifecycle: lifecycle, provisionParent: nil, site: site)
	}
	/// Only an original protected provision owner may transfer the same held EX namespace; no Boolean/PID receipt.
	static func acquire(afterProvision owner: OwnedRuntimeCoreProvisionOwner, _ site: OwnedRuntimeCoreSite = OwnedRuntimeCoreSite()) -> OwnedRuntimeCoreServiceOwner? {
		do { return try owner.withCoreNamespace { acquireOriginalNamespace(lifecycle: $0, provisionParent: owner, site: site) } } catch { return nil }
	}
	private static func acquireOriginalNamespace(lifecycle: OwnedRuntimeServiceLifecycleLock, provisionParent: OwnedRuntimeCoreProvisionOwner?,
		site: OwnedRuntimeCoreSite) -> OwnedRuntimeCoreServiceOwner? {
		var completed = false; defer { if !completed && provisionParent == nil { _ = lifecycle.retire() } }
		let helperSite = site.helper
		guard !Thread.isMainThread, helperSite.isAdministratorHelper(), let publisher = helperSite.publisher() else { return nil }
		let leaf = publisher.leaf
		guard let principal = helperSite.principal(signedBy: publisher), lifecycle.current() else { return nil }
		do {
			let helper = try helperSite.tree(helperSite.surroundings.bundle())
			let runtime = try helperSite.tree(helperSite.runtime)
			let plist = try OwnedRuntimeCoreServicePlist(file: helperSite.services.appendingPathComponent(label + ".plist"), protected: helperSite.protected)
			try validatePlist(plist.bytes)
			let observation = try site.run(["print", target])
			guard observation.status == 0, let text = String(data: observation.bytes, encoding: .utf8), let pid = parseJobPID(text) else { return nil }
			let before = ergopti_owned_program_observe(pid)
			guard before.error_code == 0, !before.nonlive, before.start_microseconds < 1_000_000,
				let code = coreCode(pid: pid, leaf: leaf, site) else { return nil }
			let after = ergopti_owned_program_observe(pid)
			guard after.error_code == 0, !after.nonlive, before.start_seconds == after.start_seconds,
				before.start_microseconds == after.start_microseconds else { return nil }
			let owner = OwnedRuntimeCoreServiceOwner(publisher: publisher, principal: principal, code: code, leaf: leaf, pid: pid,
				seconds: before.start_seconds, microseconds: before.start_microseconds, helper: helper, runtime: runtime, plist: plist, lifecycle: lifecycle, provisionParent: provisionParent, site: site)
			owner.lock.lock(); defer { owner.lock.unlock() }
			owner.monitor = OwnedRuntimeCoreExitObservation.attach(process: pid)
			guard owner.monitor != nil, try owner.current() else { return nil }
			completed = true; return owner
		} catch { return nil }
	}
	/// The running code of a process, when it is the installed Core signed by the same certificate.
	private static func coreCode(pid: pid_t, leaf: Data, _ site: OwnedRuntimeCoreSite) -> SecCode? {
		let surroundings = site.helper.surroundings
		guard let code = site.guest(pid), OwnedRuntimePublisherSignature.currentLeaf(code, role: .core, system: surroundings.system) == leaf else { return nil }
		let (copied, file) = surroundings.system.staticCode(code)
		guard copied == errSecSuccess, let file, let path = surroundings.path(file)?.path, path == executable || path == core else { return nil }
		return code
	}
	private func current() throws -> Bool {
		guard !observationClosed, let monitor else { refused = true; return false }
		switch monitor.observe() {
		case .waiting: break
		case .exited: exited = true
		case .refused, .retired: refused = true
		}
		guard publisher.current(), !requested, !refused, !exited, site.helper.runsAsRoot(),
			site.helper.leaf(of: principal) == leaf, lifecycle.current() else { return false }
		try helperTree.verify(); try runtimeTree.verify(); try plistFile.verify()
		let before = ergopti_owned_program_observe(pid)
		guard before.error_code == 0, !before.nonlive, before.start_seconds == seconds, before.start_microseconds == microseconds,
			Self.coreCode(pid: pid, leaf: leaf, site) != nil, site.helper.surroundings.system.running(code, nil) == errSecSuccess else { return false }
		let job = try site.run(["print", Self.target])
		guard job.status == 0, let text = String(data: job.bytes, encoding: .utf8), Self.parseJobPID(text) == pid else { return false }
		let after = ergopti_owned_program_observe(pid)
		return !exited && after.error_code == 0 && !after.nonlive && after.start_seconds == seconds && after.start_microseconds == microseconds
	}
	/// Core process/job currentness only. It is never capture/configuration/VirtualHID READY.
	func startedCoreObservation(forProvision owner: OwnedRuntimeCoreProvisionOwner) -> Bool {
		lock.lock(); defer { lock.unlock() }
		guard provisionParent === owner else { return false }
		do { return try current() } catch { return false }
	}
	/// Releases this helper's live Core observation only; the installed idle control service remains running.
	func retireStartedObservation(forProvision owner: OwnedRuntimeCoreProvisionOwner) -> Bool {
		lock.lock(); defer { lock.unlock() }
		if observationClosed { return provisionParent === owner && !observationCloseRefused }
		guard provisionParent === owner else { return false }
		do { guard try current() else { return false }; return closeOwnedObservations() } catch { return false }
	}
	private func closeOwnedObservations() -> Bool {
		if observationClosed { return !observationCloseRefused }; observationClosed = true
		if monitor?.retire() != true { observationCloseRefused = true }
		if !helperTree.releaseOwnedDescriptors() { observationCloseRefused = true }
		if !runtimeTree.releaseOwnedDescriptors() { observationCloseRefused = true }
		if !plistFile.retire() { observationCloseRefused = true }
		if !publisher.retire() { observationCloseRefused = true }
		if provisionParent == nil && !lifecycle.retire() { observationCloseRefused = true }
		return !observationCloseRefused
	}
	/// Requests retirement of this exact validated job, never signals a daemon or an unrelated stock backend.
	/// True means the owned launchctl child succeeded; it is not a process, capture or VHD retirement ACK.
	func requestRetirement() -> Bool {
		guard !Thread.isMainThread else { return false }
		lock.lock(); defer { lock.unlock() }
		do {
			guard try current() else { refused = true; return false }
			requested = true
			let result = try site.run(["bootout", Self.target])
			guard result.status == 0 else { refused = true; return false }
			return true
		} catch { refused = true; return false }
	}
	/// Produces only an exact Core process-and-job proof. Console/capture/broker cleanup must join separately.
	func retiredCore() -> RetirementProof? {
		guard coreRetiredObservation() else { return nil }
		return RetirementProof(owner: self)
	}
	private func coreRetiredObservation() -> Bool {
		guard !Thread.isMainThread else { return false }
		lock.lock(); defer { lock.unlock() }
		guard !observationClosed, let monitor else { refused = true; return false }
		switch monitor.observe() {
		case .exited: exited = true
		case .waiting: return false
		case .refused, .retired: refused = true; return false
		}
		guard publisher.current(), requested, !refused, exited, lifecycle.current(),
			site.helper.leaf(of: principal) == leaf else { return false }
		do {
			try helperTree.verify(); try runtimeTree.verify(); try plistFile.verify()
			let result = try site.run(["print", Self.target])
			guard result.status == Self.unknownServiceStatus, monitor.retire() else { refused = true; return false }
			return true
		} catch { refused = true; return false }
	}
	/// RunAtLoad is true from the runtime .12 on; the Core of an earlier one, still installed, was only started by
	/// its installer (issue 122). Both are the owned job.
	private static func validatePlist(_ bytes: Data) throws {
		guard let fields = try PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any],
			Set(fields.keys) == Set(["Label", "ProgramArguments", "RunAtLoad", "KeepAlive", "UserName"]),
			fields["Label"] as? String == label, fields["ProgramArguments"] as? [String] == [executable],
			fields["UserName"] as? String == "root", let run = fields["RunAtLoad"] as? NSNumber,
			CFGetTypeID(run) == CFBooleanGetTypeID(), let keep = fields["KeepAlive"] as? NSNumber,
			CFGetTypeID(keep) == CFBooleanGetTypeID(), !keep.boolValue else { throw OwnedRuntimeInstallFailure.traced(.source) }
	}
	private static func parseJobPID(_ text: String) -> pid_t? {
		guard text.utf8.count <= 131_072, !text.contains("\0") else { return nil }
		let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
		guard lines.first == target + " = {" else { return nil }
		var depth = 1, fields: [String: String] = [:], arguments: [String] = [], inArguments = false
		for line in lines.dropFirst() {
			if depth == 0 { guard line.isEmpty else { return nil }; continue }
			let trimmed = line.trimmingCharacters(in: .whitespaces)
			if trimmed == "}" { depth -= 1; if inArguments && depth == 1 { inArguments = false }; continue }
			if trimmed.hasSuffix(" = {") {
				if depth == 1 && trimmed == "arguments = {" {
					guard !fields.keys.contains("arguments") else { return nil }; fields["arguments"] = "present"; inArguments = true
				}
				depth += 1; guard depth <= 8 else { return nil }; continue
			}
			if inArguments && depth == 2 { arguments.append(trimmed); continue }
			if depth == 1, let split = trimmed.range(of: " = ") {
				let key = String(trimmed[..<split.lowerBound]), value = String(trimmed[split.upperBound...])
				if ["path", "state", "program", "pid"].contains(key) {
					guard fields[key] == nil else { return nil }; fields[key] = value
				}
			}
		}
		guard depth == 0, !inArguments, fields["path"] == plist, fields["state"] == "running", fields["program"] == executable,
			arguments == [executable], let value = fields["pid"], !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }),
			let pid = Int32(value), pid > 0 else { return nil }
		return pid
	}
	#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	static func fixtureJobPID(_ text: String) -> pid_t? { parseJobPID(text) }
	static func fixtureValidatePlist(_ bytes: Data) throws { try validatePlist(bytes) }
	/// Temporary file construction reports actual initialized-self cleanup; no service or protected-file owner escapes.
	static func fixtureRejectedServicePlistInitialization(file: URL) throws -> Bool? {
		try OwnedRuntimeCoreServicePlist.fixtureRejectedInitialization(file: file)
	}
	#endif
}

/// Holds only the fixed protected plist; arbitrary extra files never join its ownership.
final class OwnedRuntimeCoreServicePlist {
	private let parent: OwnedRuntimeInstallTree, parentDescriptor: Int32, descriptor: Int32, name: String
	private let identity: stat, protected: Bool
	private var closeAttempted = false, closeRefused = false
	let bytes: Data
	#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private final class InitializerRetirementObservation { var result: Bool? }
	private static let initializerObservationKey = "fr.ergopti.tests.core-service-plist-initializer-retirement"
	private var initializerRetirementObservation: InitializerRetirementObservation?
	#endif
	/// - Parameter protected: Whether the file and its folder must belong to root. Only a test says no.
	convenience init(file: URL, protected: Bool = true) throws {
		try self.init(parent: OwnedRuntimeInstallTree(root: file.deletingLastPathComponent(), protected: protected, includeChildren: false),
			name: file.lastPathComponent, protected: protected)
	}
	private init(parent: OwnedRuntimeInstallTree, name: String, protected: Bool = true) throws {
		self.parent = parent; self.name = name; self.protected = protected
		#if ERGOPTI_GUARDIAN_TEST_SUPPORT
		initializerRetirementObservation = Thread.current.threadDictionary[Self.initializerObservationKey] as? InitializerRetirementObservation
		#endif
		let acquiredParentDescriptor = try parent.duplicateRootDescriptor()
		parentDescriptor = acquiredParentDescriptor
		var opened: Int32 = -1, completed = false
		defer { if !completed { if opened >= 0 { Darwin.close(opened) }; Darwin.close(acquiredParentDescriptor) } }
		opened = openat(parentDescriptor, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
		guard opened >= 0 else { throw OwnedRuntimeInstallFailure.traced(.source) }
		var value = stat(); guard fstat(opened, &value) == 0, value.st_size > 0, value.st_size <= 65_536 else { throw OwnedRuntimeInstallFailure.traced(.source) }
		identity = value; descriptor = opened
		var data = Data(count: Int(value.st_size))
		guard data.withUnsafeMutableBytes({ pread(opened, $0.baseAddress, $0.count, 0) }) == data.count else { throw OwnedRuntimeInstallFailure.traced(.source) }
		bytes = data
		completed = true // Initialized self owns both descriptors before any final verification can throw.
		try verify()
	}
	deinit {
		let acknowledged = retire()
		#if ERGOPTI_GUARDIAN_TEST_SUPPORT
		initializerRetirementObservation?.result = acknowledged
		#endif
	}
	#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	static func fixture(file: URL) throws -> OwnedRuntimeCoreServicePlist {
		try OwnedRuntimeCoreServicePlist(file: file, protected: false)
	}
	static func fixtureRejectedInitialization(file: URL) throws -> Bool? {
		guard Thread.current.threadDictionary[initializerObservationKey] == nil else { throw OwnedRuntimeInstallFailure.traced(.source) }
		let observation = InitializerRetirementObservation()
		Thread.current.threadDictionary[initializerObservationKey] = observation
		defer { Thread.current.threadDictionary.removeObject(forKey: initializerObservationKey) }
		do {
			let unexpected = try OwnedRuntimeCoreServicePlist(parent: OwnedRuntimeInstallTree(root: file.deletingLastPathComponent(), protected: false, includeChildren: false), name: file.lastPathComponent)
			_ = unexpected.retire(); throw OwnedRuntimeInstallFailure.traced(.destination)
		} catch OwnedRuntimeInstallFailure.source { return observation.result }
		catch OwnedRuntimeInstallFailure.protection { return observation.result }
	}
	#endif
	func retire() -> Bool {
		if closeAttempted { return !closeRefused }; closeAttempted = true
		if Darwin.close(descriptor) != 0 { closeRefused = true }
		if Darwin.close(parentDescriptor) != 0 { closeRefused = true }
		if !parent.releaseOwnedDescriptors() { closeRefused = true }
		return !closeRefused
	}
	func verify() throws {
		guard !closeAttempted else { throw OwnedRuntimeInstallFailure.traced(.cleanupPending) }
		try parent.verifyAnchor()
		var held = stat(), named = stat()
		guard fstat(descriptor, &held) == 0, fstatat(parentDescriptor, name, &named, AT_SYMLINK_NOFOLLOW) == 0,
			held.st_dev == identity.st_dev, held.st_ino == identity.st_ino, held.st_size == identity.st_size,
			held.st_mtimespec.tv_sec == identity.st_mtimespec.tv_sec, held.st_mtimespec.tv_nsec == identity.st_mtimespec.tv_nsec,
			held.st_ctimespec.tv_sec == identity.st_ctimespec.tv_sec, held.st_ctimespec.tv_nsec == identity.st_ctimespec.tv_nsec,
			named.st_dev == held.st_dev, named.st_ino == held.st_ino, !protected || held.st_uid == 0,
			held.st_nlink == 1, held.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), held.st_mode & 0o6022 == 0 else {
			throw OwnedRuntimeInstallFailure.traced(.protection)
		}
		errno = 0
		if let acl = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED) {
			defer { acl_free(UnsafeMutableRawPointer(acl)) }
			var entry: acl_entry_t?; errno = 0
			guard acl_valid(acl) == 0, acl_get_entry(acl, Int32(ACL_FIRST_ENTRY.rawValue), &entry) == -1, errno == EINVAL else {
				throw OwnedRuntimeInstallFailure.traced(.protection)
			}
		} else if errno != ENOENT { throw OwnedRuntimeInstallFailure.traced(.protection) } // Libc answers NULL/ENOENT for a file without an extended ACL (filesec_get_property): that is the empty ACL, not a refusal.
		var current = Data(count: bytes.count)
		guard current.withUnsafeMutableBytes({ pread(descriptor, $0.baseAddress, $0.count, 0) }) == current.count, current == bytes else {
			throw OwnedRuntimeInstallFailure.traced(.mutated)
		}
	}
}
