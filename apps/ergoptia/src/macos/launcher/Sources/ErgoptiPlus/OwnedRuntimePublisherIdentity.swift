// Sources/ErgoptiPlus/OwnedRuntimePublisherIdentity.swift
// Owned-publisher trust binds native current images and explicit protected staging, never caller certificates.
import CryptoKit
#if SWIFT_PACKAGE
import CPOSIXCompatibility
#endif
import Darwin
import Foundation
import Security

/// Signature observations alone are not publisher, installation, consent or runtime readiness capabilities.
enum OwnedRuntimePublisherSignature {
	/// The helper's code directory hashes: one per hash type, distinct, SHA-1 (20 bytes) or SHA-256 (32 bytes, as
	/// signing information reports it). codesign writes only the SHA-256 directory for a macOS 11+ target, so the
	/// published runtime carries one hash per slice; demanding two refused every install (field report 2026-11-05).
	/// It lives here, in a file every helper profile compiles: the helper's report path reads it too, and its
	/// home in OwnedRuntimeInstallMainOperation broke the installer build (remap runtime build 42524447885).
	/// - Parameter fields: Signing information of the helper.
	/// - Returns: The hashes, or nil when absent, duplicated, over two or of another length.
	static func codeDirectoryHashes(_ fields: [String: Any]) -> [Data]? {
		guard let hashes = fields[kSecCodeInfoCdHashes as String] as? [Data], (1...2).contains(hashes.count),
			Set(hashes).count == hashes.count, hashes.allSatisfy({ $0.count == 20 || $0.count == 32 }) else { return nil }
		return hashes
	}

	enum Role: String {
		case launcher = "fr.ergopti.ergoptia"
		case hammerspoon = "fr.ergopti.ergoptia.hammerspoon"
		case installer = "fr.ergopti.ergoptia.runtime-installer"
		case core = "fr.ergopti.ergoptia.remap.core"
		case console = "fr.ergopti.ergoptia.remap.console"
		case cli = "fr.ergopti.ergoptia.remap.cli"
		case installedSource = "fr.ergopti.ergoptia.installed-physical-source"
	}
	static let strict = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
	/// What Security answers about code and its signature. A requirement travels as its text; a nil answer means
	/// Security could not compile it.
	struct SystemAnswers {
		var file: (SecStaticCode, String) -> OSStatus? = { code, text in
			requirement(text).map { SecStaticCodeCheckValidity(code, strict, $0) }
		}
		var running: (SecCode, String?) -> OSStatus? = { code, text in
			let flags = SecCSFlags(rawValue: kSecCSStrictValidate)
			guard let text else { return SecCodeCheckValidity(code, flags, nil) }
			return requirement(text).map { SecCodeCheckValidity(code, flags, $0) }
		}
		var staticCode: (SecCode) -> (OSStatus, SecStaticCode?) = { principal in
			var code: SecStaticCode?
			return (SecCodeCopyStaticCode(principal, [], &code), code)
		}
		var information: (SecStaticCode) -> (OSStatus, [String: Any]?) = { code in
			var fields: CFDictionary?
			let copied = SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &fields)
			return (copied, fields as? [String: Any])
		}
		/// The signer's own certificate among the signing information.
		var certificate: ([String: Any]) -> Data? = { fields in
			(fields[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first.map { SecCertificateCopyData($0) as Data }
		}
		private static func requirement(_ text: String) -> SecRequirement? {
			var result: SecRequirement?
			return SecRequirementCreateWithString(text as CFString, [], &result) == errSecSuccess ? result : nil
		}
	}
	/// The requirement code of this role must meet, signed by this certificate when one is given.
	static func requirement(_ role: Role, leaf: Data? = nil) -> String {
		var expression = "identifier \"" + role.rawValue + "\""
		if let leaf {
			let digest = Insecure.SHA1.hash(data: leaf).map { String(format: "%02x", $0) }.joined()
			expression += " and certificate leaf = H\"" + digest + "\""
		}
		return expression
	}
	/// Why a signature check refused, from Security's own status: an unsigned image, a requirement it does not meet
	/// (another identifier or leaf) or any other invalid signature keep their own refusal.
	private static func refusal(_ status: OSStatus) -> OwnedRuntimePublisherRefusal {
		switch status {
		case errSecCSUnsigned: return .unsigned
		case errSecCSReqFailed: return .requirementMismatch
		default: return .signatureInvalid(status)
		}
	}
	/// All slices must cryptographically match the same observed CMS leaf and exact closed role.
	/// The native code object is inspected; no decoded certificate, Team ID or JSON field grants trust.
	/// - Parameters:
	///   - code: The static code to inspect.
	///   - role: The closed role its identifier must be.
	///   - system: The system's answers.
	/// - Returns: The signing information, or the exact check that refused it.
	static func inspect(_ code: SecStaticCode, role: Role, system: SystemAnswers = SystemAnswers())
		-> Result<[String: Any], OwnedRuntimePublisherRefusal> {
		guard let valid = system.file(code, requirement(role)) else { return .failure(.requirementUnavailable) }
		guard valid == errSecSuccess else { return .failure(refusal(valid)) }
		let (copied, information) = system.information(code)
		guard copied == errSecSuccess, let fields = information else { return .failure(.signatureInvalid(copied)) }
		guard fields[kSecCodeInfoIdentifier as String] as? String == role.rawValue else { return .failure(.requirementMismatch) }
		// An ad hoc signature carries no CMS and no certificate: it is the one genuinely unsigned launcher.
		guard let cms = fields[kSecCodeInfoCMS as String] as? Data, !cms.isEmpty,
			let flags = fields[kSecCodeInfoFlags as String] as? NSNumber, flags.uint32Value & ergopti_owned_runtime_signature_adhoc_flag() == 0,
			let leaf = system.certificate(fields) else {
			return .failure(.unsigned)
		}
		guard !leaf.isEmpty, let sameLeafValid = system.file(code, requirement(role, leaf: leaf)) else { return .failure(.requirementUnavailable) }
		guard sameLeafValid == errSecSuccess else { return .failure(refusal(sameLeafValid)) }
		return .success(fields)
	}
	static func information(_ code: SecStaticCode, role: Role) -> [String: Any]? { try? inspect(code, role: role).get() }
	static func leaf(_ code: SecStaticCode, role: Role, system: SystemAnswers = SystemAnswers()) -> Data? {
		(try? inspect(code, role: role, system: system).get()).flatMap(system.certificate)
	}
	/// The running code's leaf, after the dynamic and static checks of every slice.
	/// - Parameters:
	///   - principal: The running code (SecCodeCopySelf).
	///   - role: The closed role its identifier must be.
	///   - system: The system's answers.
	/// - Returns: The certificate leaf, or the exact check that refused it.
	static func inspectCurrent(_ principal: SecCode, role: Role, system: SystemAnswers = SystemAnswers())
		-> Result<Data, OwnedRuntimePublisherRefusal> {
		guard let running = system.running(principal, nil) else { return .failure(.requirementUnavailable) }
		guard running == errSecSuccess else { return .failure(refusal(running)) }
		let (copied, observed) = system.staticCode(principal)
		guard copied == errSecSuccess, let code = observed else { return .failure(.codeUnavailable(copied)) }
		let fields: [String: Any]
		switch inspect(code, role: role, system: system) {
		case .success(let inspected): fields = inspected
		case .failure(let refused): return .failure(refused)
		}
		guard let leaf = system.certificate(fields) else { return .failure(.unsigned) }
		guard let sameLeafRunning = system.running(principal, requirement(role, leaf: leaf)) else { return .failure(.requirementUnavailable) }
		guard sameLeafRunning == errSecSuccess else { return .failure(refusal(sameLeafRunning)) }
		return .success(leaf)
	}
	static func currentLeaf(_ principal: SecCode, role: Role, system: SystemAnswers = SystemAnswers()) -> Data? {
		try? inspectCurrent(principal, role: role, system: system).get()
	}
}

/// The exact guard that refused the running launcher (or staged helper) as Ergopti's publisher. Field report
/// 2026-12-20: a dozen independent guards all answered `launcher_unsigned`, which was false for a CI-signed app,
/// so the install, the log and the progress window could not say what to fix.
enum OwnedRuntimePublisherRefusal: Error, Equatable {
	/// The process runs as root, or with a real and effective user that differ.
	case processIdentity
	/// The running bundle's identifier is not this role's.
	case identifierMismatch
	/// The running code is not an `.app` bundle with an executable.
	case notApplicationBundle
	/// Gatekeeper runs a read-only randomized copy (App Translocation): its path changes on every launch.
	case translocated
	/// The staged helper does not run from its one administrator stage.
	case stageLocation
	/// Security could not give the running code's static code.
	case codeUnavailable(OSStatus)
	/// Ad hoc or unsigned: no CMS, no certificate leaf.
	case unsigned
	/// Security refused the signature with this status (a file changed after signing, a broken seal…).
	case signatureInvalid(OSStatus)
	/// The signature is valid but names another identifier or certificate leaf.
	case requirementMismatch
	/// A code requirement could not be compiled.
	case requirementUnavailable
	/// The signature's leaf changed since the identity was acquired.
	case leafChanged
	/// The path Security reports is not the running bundle or its main executable.
	case pathMismatch
	/// The bundle or a folder above it failed its custody check (OwnedRuntimeInstallTree), with that check.
	case treeRefused(String)
	/// The main executable is not one plain regular file of a bounded size, with that check.
	case executableRefused(String)
	/// The executable or its name changed since the identity was acquired.
	case imageChanged

	/// The longest detail a token keeps: the install answer line carries it whole.
	static let detailLimit = 120
	/// Letters, digits, `_` and `-` only: the Lua install port reads `[%w_%-]+` (keyboard/adapters/runtime/install.lua).
	static func closedDetail(_ text: String) -> String {
		let mapped = String(text.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") ? $0 : "-" })
		return mapped.count > detailLimit ? String(mapped.prefix(detailLimit)) : mapped
	}
	/// The closed token of the install answer line, `launcher_<guard>[-<detail>]`.
	var token: String {
		switch self {
		case .processIdentity: return "launcher_process_identity"
		case .identifierMismatch: return "launcher_identifier_mismatch"
		case .notApplicationBundle: return "launcher_not_app_bundle"
		case .translocated: return "launcher_path_translocated"
		case .stageLocation: return "launcher_stage_location"
		case .codeUnavailable(let status): return "launcher_code_unavailable-status-" + String(status)
		case .unsigned: return "launcher_unsigned"
		case .signatureInvalid(let status): return "launcher_signature_invalid-status-" + String(status)
		case .requirementMismatch: return "launcher_requirement_mismatch"
		case .requirementUnavailable: return "launcher_requirement_unavailable"
		case .leafChanged: return "launcher_leaf_changed"
		case .pathMismatch: return "launcher_path_mismatch"
		case .treeRefused(let check): return "launcher_tree_refused-" + Self.closedDetail(check)
		case .executableRefused(let check): return "launcher_executable_refused-" + Self.closedDetail(check)
		case .imageChanged: return "launcher_image_changed"
		}
	}
	/// One English sentence for the launcher log.
	var explanation: String {
		switch self {
		case .processIdentity: return "the launcher runs as root or with differing real and effective users"
		case .identifierMismatch: return "the running bundle's identifier is not Ergopti's launcher identifier"
		case .notApplicationBundle: return "the running code is not an .app bundle with its executable"
		case .translocated: return "macOS runs a translocated read-only copy of the app, whose path changes on every launch"
		case .stageLocation: return "the installer helper does not run from its administrator stage"
		case .codeUnavailable(let status): return "Security gave no static code for the running launcher (OSStatus \(status))"
		case .unsigned: return "this launcher is ad hoc signed or unsigned: it carries no stable Ergopti certificate"
		case .signatureInvalid(let status): return "the launcher's strict signature check failed with OSStatus \(status): a file of the app changed after signing"
		case .requirementMismatch: return "the launcher's signature names another identifier or certificate leaf"
		case .requirementUnavailable: return "the launcher's code requirement could not be compiled"
		case .leafChanged: return "the launcher's certificate leaf changed since it was observed"
		case .pathMismatch: return "the path Security reports is not the running bundle"
		case .treeRefused(let check): return "the app bundle or a folder above it failed its custody check (\(check))"
		case .executableRefused(let check): return "the launcher executable is not one plain regular file (\(check))"
		case .imageChanged: return "the launcher executable changed since it was observed"
		}
	}
}

/// Only the actual executing fixed launcher or its explicitly administrator-staged helper can create this owner.
/// Self-signed CMS is supported for owned code; the official Apple/pqrs dependency has a separate trust policy.
final class OwnedRuntimePublisherIdentity {
	/// What the running code is told about itself.
	struct Surroundings {
		var users: () -> (real: uid_t, effective: uid_t) = { (getuid(), geteuid()) }
		var bundle: () -> URL = { Bundle.main.bundleURL.standardizedFileURL }
		var identifier: () -> String? = { Bundle.main.bundleIdentifier }
		var executable: () -> URL? = { Bundle.main.executableURL?.standardizedFileURL }
		var principal: () -> (OSStatus, SecCode?) = {
			var code: SecCode?
			return (SecCodeCopySelf([], &code), code)
		}
		/// Where Security says that code is.
		var path: (SecStaticCode) -> URL? = { code in
			var path: CFURL?
			return SecCodeCopyPath(code, [], &path) == errSecSuccess ? path as URL? : nil
		}
		var system = OwnedRuntimePublisherSignature.SystemAnswers()
	}
	private static let stageParent = URL(fileURLWithPath: "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)", isDirectory: true)
	private static let executableLimit: off_t = 268_435_456
	private let principal: SecCode, role: OwnedRuntimePublisherSignature.Role, tree: OwnedRuntimeInstallTree
	private let executable: URL, descriptor: Int32, identity: stat, bundle: URL
	private let creator = getpid(), originalUID: uid_t, surroundings: Surroundings
	let leaf: Data
	private let lock = NSRecursiveLock()
	private var revoked = false, closeAttempted = false, closeRefused = false
	private init(principal: SecCode, role: OwnedRuntimePublisherSignature.Role, tree: OwnedRuntimeInstallTree,
		executable: URL, descriptor: Int32, identity: stat, bundle: URL, leaf: Data, surroundings: Surroundings) {
		self.principal = principal; self.role = role; self.tree = tree; self.executable = executable
		self.descriptor = descriptor; self.identity = identity; self.bundle = bundle; self.leaf = leaf
		self.surroundings = surroundings; originalUID = surroundings.users().real
	}
	static func currentLauncher() -> OwnedRuntimePublisherIdentity? { try? acquireLauncher().get() }
	/// The running launcher's identity, or the exact guard that refused it (the install role reports it).
	static func acquireLauncher(in surroundings: Surroundings = Surroundings()) -> Result<OwnedRuntimePublisherIdentity, OwnedRuntimePublisherRefusal> {
		acquire(role: .launcher, protected: false, in: surroundings)
	}
	/// The staged helper writes its refusal on the install trail: the administrator shell relays it.
	static func currentStagedInstaller(in surroundings: Surroundings = Surroundings()) -> OwnedRuntimePublisherIdentity? {
		switch acquire(role: .installer, protected: true, in: surroundings) {
		case .success(let owner): return owner
		case .failure(let refusal):
			if surroundings.identifier() == Identifiers.SigningIds.runtimeInstaller {
				OwnedRuntimeInstallTrail.note("publisher-refused-" + refusal.token)
			}
			return nil
		}
	}
	/// Gatekeeper's App Translocation runs a quarantined app from a randomized read-only mount below
	/// /private/var/folders (the spelling FormerIdentityMigration also recognizes).
	/// - Parameter bundle: The running bundle's path.
	/// - Returns: True for a translocated copy.
	static func isTranslocated(_ bundle: String) -> Bool { bundle.contains("/AppTranslocation/") }
	/// The place this role may run from, before anything asks about its signature.
	private static func place(role: OwnedRuntimePublisherSignature.Role, protected: Bool, in surroundings: Surroundings)
		-> Result<(bundle: URL, executable: URL), OwnedRuntimePublisherRefusal> {
		let bundle = surroundings.bundle(), users = surroundings.users()
		guard users.real == users.effective, (protected ? users.real == 0 : users.real != 0) else { return .failure(.processIdentity) }
		guard surroundings.identifier() == role.rawValue else { return .failure(.identifierMismatch) }
		guard bundle.pathExtension == "app", let executable = surroundings.executable() else {
			return .failure(.notApplicationBundle)
		}
		if protected {
			let stage = bundle.deletingLastPathComponent(), prefix = ".runtime-installer-"
			guard bundle.lastPathComponent == "Helper.app", stage.deletingLastPathComponent() == stageParent,
				stage.lastPathComponent.hasPrefix(prefix),
				UUID(uuidString: String(stage.lastPathComponent.dropFirst(prefix.count))) != nil,
				executable == bundle.appendingPathComponent("Contents/MacOS/Ergoptia-Runtime-Installer") else { return .failure(.stageLocation) }
		} else if isTranslocated(bundle.path) {
			return .failure(.translocated)
		}
		return .success((bundle, executable))
	}
	/// Why this open file cannot be the main executable, or nil.
	static func executableRefusal(_ identity: stat, protected: Bool) -> OwnedRuntimePublisherRefusal? {
		if identity.st_mode & mode_t(S_IFMT) != mode_t(S_IFREG) { return .executableRefused("kind-" + String(identity.st_mode & mode_t(S_IFMT), radix: 8)) }
		if identity.st_nlink != 1 { return .executableRefused("links-" + String(identity.st_nlink)) }
		if identity.st_size <= 0 || identity.st_size > executableLimit { return .executableRefused("size-" + String(identity.st_size)) }
		if protected && (identity.st_uid != 0 || identity.st_mode & 0o6022 != 0) {
			return .executableRefused("owner-" + String(identity.st_uid) + "-mode-" + String(identity.st_mode & 0o7777, radix: 8))
		}
		return nil
	}
	static func acquire(role: OwnedRuntimePublisherSignature.Role, protected: Bool, in surroundings: Surroundings)
		-> Result<OwnedRuntimePublisherIdentity, OwnedRuntimePublisherRefusal> {
		let bundle: URL, executable: URL
		switch place(role: role, protected: protected, in: surroundings) {
		case .success(let found): (bundle, executable) = found
		case .failure(let refusal): return .failure(refusal)
		}
		let (copied, running) = surroundings.principal()
		guard copied == errSecSuccess, let principal = running else { return .failure(.codeUnavailable(copied)) }
		let leaf: Data
		switch OwnedRuntimePublisherSignature.inspectCurrent(principal, role: role, system: surroundings.system) {
		case .success(let observed): leaf = observed
		case .failure(let refusal): return .failure(refusal)
		}
		guard nativePath(principal, bundle: bundle, executable: executable, in: surroundings) else { return .failure(.pathMismatch) }
		let tree: OwnedRuntimeInstallTree
		OwnedRuntimeInstallTrail.clearLastRefusal()
		do { tree = try OwnedRuntimeInstallTree(root: bundle, protected: protected, includeChildren: false) }
		catch { return .failure(.treeRefused(OwnedRuntimeInstallTrail.lastRefusal(or: error))) }
		let descriptor = open(executable.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
		guard descriptor >= 0 else {
			let failure = OwnedRuntimePublisherRefusal.executableRefused("open-errno-" + String(errno))
			_ = tree.releaseOwnedDescriptors(); return .failure(failure)
		}
		var identity = stat()
		let refusal = fstat(descriptor, &identity) == 0 ? executableRefusal(identity, protected: protected)
			: .executableRefused("fstat-errno-" + String(errno))
		if let refusal { Darwin.close(descriptor); _ = tree.releaseOwnedDescriptors(); return .failure(refusal) }
		let owner = OwnedRuntimePublisherIdentity(principal: principal, role: role, tree: tree, executable: executable,
			descriptor: descriptor, identity: identity, bundle: bundle, leaf: leaf, surroundings: surroundings)
		if let changed = owner.currentRefusal() { _ = owner.retire(); return .failure(changed) }
		return .success(owner)
	}
	private static func nativePath(_ principal: SecCode, bundle: URL, executable: URL, in surroundings: Surroundings) -> Bool {
		let (copied, observed) = surroundings.system.staticCode(principal)
		guard copied == errSecSuccess, let code = observed, let path = surroundings.path(code) else { return false }
		let (read, fields) = surroundings.system.information(code)
		guard read == errSecSuccess, let main = fields?[kSecCodeInfoMainExecutable as String] as? URL,
			main.standardizedFileURL == executable else { return false }
		let actual = path.standardizedFileURL
		return actual == bundle || actual == executable
	}
	private static func sameImage(_ before: stat, _ after: stat) -> Bool {
		before.st_dev == after.st_dev && before.st_ino == after.st_ino && before.st_mode == after.st_mode
			&& before.st_uid == after.st_uid && before.st_gid == after.st_gid && before.st_nlink == after.st_nlink
			&& before.st_size == after.st_size && before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec
			&& before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec && before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec
			&& before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec
	}
	func current() -> Bool { currentRefusal() == nil }
	/// The guard that no longer holds, or nil while this identity is still the running image.
	func currentRefusal() -> OwnedRuntimePublisherRefusal? {
		lock.lock(); defer { lock.unlock() }
		guard !revoked else { return .imageChanged }
		let users = surroundings.users()
		guard getpid() == creator, users.real == originalUID, users.effective == originalUID else { return .processIdentity }
		guard surroundings.bundle() == bundle else { return .pathMismatch }
		switch OwnedRuntimePublisherSignature.inspectCurrent(principal, role: role, system: surroundings.system) {
		case .success(let observed): if observed != leaf { return .leafChanged }
		case .failure(let refusal): return refusal
		}
		guard Self.nativePath(principal, bundle: bundle, executable: executable, in: surroundings) else { return .pathMismatch }
		OwnedRuntimeInstallTrail.clearLastRefusal()
		do { try tree.verifyAnchor() } catch { return .treeRefused(OwnedRuntimeInstallTrail.lastRefusal(or: error)) }
		var held = stat(), named = stat()
		guard fstat(descriptor, &held) == 0, lstat(executable.path, &named) == 0,
			Self.sameImage(identity, held), Self.sameImage(held, named) else { return .imageChanged }
		return nil
	}
	func retire() -> Bool {
		lock.lock(); defer { lock.unlock() }; revoked = true
		if !closeAttempted {
			closeAttempted = true; closeRefused = Darwin.close(descriptor) != 0
			if !tree.releaseOwnedDescriptors() { closeRefused = true }
		}
		return !closeRefused
	}
	deinit { _ = retire() }
}

/// Installed publisher observation derives only from the fixed actual protected Core image and its original tree.
/// It is not a process, shared namespace lease, capture owner, dependency approval or READY acknowledgement.
final class OwnedRuntimeInstalledPublisher {
	private static let runtime = URL(fileURLWithPath: "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)/Runtime", isDirectory: true)
	private static let coreRelative = "Ergoptia-Remap-Core.app"
	/// Where the runtime is installed, and what the system answers about the programs there.
	struct Installation {
		var runtime = OwnedRuntimeInstalledPublisher.runtime, protected = true
		var code: (URL) -> SecStaticCode? = { path in
			var code: SecStaticCode?
			return SecStaticCodeCreateWithPath(path as CFURL, [], &code) == errSecSuccess ? code : nil
		}
		var leaf: (SecStaticCode) -> Data? = { OwnedRuntimePublisherSignature.leaf($0, role: .core) }
		var validate: (URL, Data) throws -> Void = { try OwnedRuntimeInstallOwner.validateInstalledProductsForPeer(at: $0, leaf: $1) }
	}
	private let tree: OwnedRuntimeInstallTree, code: SecStaticCode, observe: (SecStaticCode) -> Data?
	let leaf: Data
	private let lock = NSLock()
	private var retired = false, closeRefused = false
	private init(tree: OwnedRuntimeInstallTree, code: SecStaticCode, leaf: Data, observe: @escaping (SecStaticCode) -> Data?) {
		self.tree = tree; self.code = code; self.leaf = leaf; self.observe = observe
	}
	static func acquire(_ installation: Installation = Installation()) -> OwnedRuntimeInstalledPublisher? {
		do {
			let tree = try OwnedRuntimeInstallTree(root: installation.runtime, protected: installation.protected)
			var admitted = false; defer { if !admitted { _ = tree.releaseOwnedDescriptors() } }
			guard let code = installation.code(installation.runtime.appendingPathComponent(coreRelative)),
				let leaf = installation.leaf(code) else { return nil }
			try installation.validate(installation.runtime, leaf); try tree.verify()
			let owner = OwnedRuntimeInstalledPublisher(tree: tree, code: code, leaf: leaf, observe: installation.leaf)
			admitted = true
			guard owner.current() else { _ = owner.retire(); return nil }; return owner
		} catch { return nil }
	}
	func current() -> Bool {
		lock.lock(); defer { lock.unlock() }; guard !retired else { return false }
		do { return try Self.observeOriginalTree(tree, expected: leaf, observe: { observe(code) }) } catch { return false }
	}
	private static func observeOriginalTree(_ tree: OwnedRuntimeInstallTree, expected: Data,
		observe: () -> Data?, afterObservation: (() throws -> Void)? = nil) throws -> Bool {
		try tree.verify()
		let observed = observe()
		try afterObservation?()
		// Security is a foreign boundary: an original tree must still be current after its signature observation.
		try tree.verify()
		return observed == expected
	}
	func retire() -> Bool {
		lock.lock(); defer { lock.unlock() }
		if !retired { retired = true; closeRefused = !tree.releaseOwnedDescriptors() }; return !closeRefused
	}
	deinit { _ = retire() }
	#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	/// Actual filesystem/signature ordering control returns only an observation, never a protected publisher owner.
	static func fixtureObserveOriginalTree(root: URL, code: SecStaticCode, afterObservation: (() throws -> Void)? = nil) throws -> Bool {
		let tree = try OwnedRuntimeInstallTree(root: root, protected: false)
		defer { _ = tree.releaseOwnedDescriptors() }
		guard let leaf = OwnedRuntimePublisherSignature.leaf(code, role: .launcher) else { throw OwnedRuntimeInstallFailure.traced(.signature) }
		return try observeOriginalTree(tree, expected: leaf, observe: { OwnedRuntimePublisherSignature.leaf(code, role: .launcher) },
			afterObservation: afterObservation)
	}
	#endif
}
