// Sources/ErgoptiPlus/OwnedRuntimeUserConsoleOwner.swift
// Explicit user Console process custody never substitutes for Core, capture or VirtualHID retirement.
import CPOSIXCompatibility
import Darwin
import Dispatch
import Foundation
import Security
import SystemConfiguration

final class OwnedRuntimeUserConsoleOwner {
	enum Phase: Equatable { case pinned, starting, running, stopping, retired, cleanupRefused }
	enum Failure { case admission, spawn, guest, stream, process, cleanup }
	/// The private configuration folder the Console reads, held by the launcher's own native token.
	struct Configuration {
		var acquire: () -> OpaquePointer? = { ergopti_owned_configuration_acquire() }
		/// Whose folder the token names, and where.
		var route: (OpaquePointer) -> (process: pid_t, user: uid_t, root: String?)? = { token in
			var route = ergopti_owned_configuration_route()
			guard ergopti_owned_configuration_observe_route(token, &route) == 1 else { return nil }
			return (route.pid, route.uid, route.root.flatMap { String(validatingUTF8: $0) })
		}
		var capture: (OpaquePointer) -> Bool = { token in
			ergopti_owned_configuration_namespace_current(token) == 1 && ergopti_owned_configuration_capture(token) == 1
				&& ergopti_owned_configuration_current(token) == 1
		}
		var current: (OpaquePointer) -> Bool = { ergopti_owned_configuration_current($0) == 1 }
		var release: (OpaquePointer) -> Bool = { token in
			ergopti_owned_configuration_release(token) == 1 && ergopti_owned_configuration_retired(token) == 1
				&& ergopti_owned_configuration_destroy(token) == 1
		}
	}
	/// What the system answers about the session and its user.
	struct Session {
		var leader: () -> Bool = { getsid(0) == getpid() }
		var users: () -> (real: uid_t, effective: uid_t) = { (getuid(), geteuid()) }
		/// Who sits at the screen.
		var console: () -> (name: String, user: uid_t)? = {
			var user: uid_t = 0, group: gid_t = 0
			return (SCDynamicStoreCopyConsoleUser(nil, &user, &group) as String?).map { ($0, user) }
		}
		var account: (uid_t) -> (user: uid_t, name: String, home: String)? = OwnedRuntimeUserConsoleOwner.account
	}
	/// The child process, prepared suspended and followed by the launcher's own native owner.
	struct Program {
		/// The executable, its environment, then its input, output and error pipes.
		var prepare: (OwnedRuntimeInstalledPeerOwner.ConsoleImageLease, [String], [Int32]) -> (Int32, OpaquePointer?) = OwnedRuntimeUserConsoleOwner.prepare
		var identity: (OpaquePointer) -> ergopti_owned_program_observation = { ergopti_owned_program_prepared_identity($0) }
		var activate: (OpaquePointer) -> ergopti_owned_program_receipt = { ergopti_owned_program_activate($0) }
		var cancel: (OpaquePointer) -> Void = { _ = ergopti_owned_program_cancel($0) }
		var poll: (OpaquePointer) -> ergopti_owned_program_receipt = { ergopti_owned_program_poll($0) }
		var destroy: (OpaquePointer) -> Bool = { program in
			var owner: OpaquePointer? = program
			return ergopti_owned_program_destroy(&owner) && owner == nil
		}
	}
	private static let activeLock = NSLock()
	private static var active: [ObjectIdentifier: OwnedRuntimeUserConsoleOwner] = [:]
	private let peer: OwnedRuntimeInstalledPeerOwner, image: OwnedRuntimeInstalledPeerOwner.ConsoleImageLease
	private let lock = NSRecursiveLock()
	private let worker = DispatchQueue(label: Identifiers.ServiceLabels.macosCore + ".console-owner")
	private var phase: Phase = .pinned, primary: Failure?, stopRequested = false
	private var birth: ergopti_owned_program_observation?
	private let configurationAccess: Configuration, session: Session, program: Program
	private var configuration: OpaquePointer?, configurationRoot: String?
	private var configurationCleanupAttempted = false, configurationSettled = false
	private init(peer: OwnedRuntimeInstalledPeerOwner, image: OwnedRuntimeInstalledPeerOwner.ConsoleImageLease,
		configuration: Configuration, session: Session, program: Program) {
		self.peer = peer; self.image = image; configurationAccess = configuration; self.session = session; self.program = program
	}
	/// Pins the original installed peer and image only; construction never spawns or enables capture.
	static func acquire(peer: OwnedRuntimeInstalledPeerOwner, configuration: Configuration = Configuration(),
		session: Session = Session(), program: Program = Program()) -> OwnedRuntimeUserConsoleOwner? {
		guard peer.current(), let image = peer.acquireConsoleImage() else { return nil }
		let owner = OwnedRuntimeUserConsoleOwner(peer: peer, image: image, configuration: configuration, session: session, program: program)
		// Root the original owner before any token acquisition; caller ARC never retires unresolved native custody.
		Self.activeLock.lock(); Self.active[ObjectIdentifier(owner)] = owner; Self.activeLock.unlock()
		guard peer.current(), image.current(), owner.acquireConfiguration() else {
			owner.refuse(.admission); owner.settleImage(); return nil
		}
		return owner
	}
	/// Explicit single admission request; accepted means queued, never capture-ready.
	func requestStart() -> Bool {
		lock.lock(); defer { lock.unlock() }
		// Recheck the actual file after foreign peer/image observations.
		guard phase == .pinned, !stopRequested, configurationCurrent(), peer.current(), image.current(), configurationCurrent() else { return false }
		phase = .starting
		worker.async { self.run() }
		return true
	}
	func requestRetirement() {
		lock.lock(); defer { lock.unlock() }; stopRequested = true
		if phase == .pinned { settleImage() }
		else if phase == .starting || phase == .running { phase = .stopping }
	}
	/// This is only the original Console process observation, never its Core control or native device cohort.
	func current() -> Bool {
		lock.lock(); defer { lock.unlock() }
		guard phase == .running, !stopRequested, let birth, atConsole(), holds() else { return false }
		return image.guestCurrent(birth)
	}
	func retired() -> Bool { lock.lock(); defer { lock.unlock() }; return phase == .retired }
	func failure() -> Failure? { lock.lock(); defer { lock.unlock() }; return primary }
	private func stopping() -> Bool { lock.lock(); defer { lock.unlock() }; return stopRequested }
	private func refuse(_ failure: Failure) { lock.lock(); defer { lock.unlock() }; if primary == nil { primary = failure } }
	/// The object stays among the active ones: its native custody is not acknowledged.
	private func retainDebt() {
		lock.lock(); defer { lock.unlock() }; phase = .cleanupRefused
		if primary == nil { primary = .cleanup }
	}
	/// Everything a Console may run on is still what was pinned.
	private func holds() -> Bool { peer.current() && image.current() && configurationCurrent() }
	/// A look at the child also fails once the runtime it runs on is lost, an install beginning
	/// during that very look included: the child is blamed only while everything else still holds.
	private func blameGuest() { if holds() { refuse(.guest) } }
	private func acquireConfiguration() -> Bool {
		lock.lock(); defer { lock.unlock() }
		guard let token = configurationAccess.acquire() else { return false }
		configuration = token
		guard let route = configurationAccess.route(token), route.process == getpid(), route.user == session.users().real,
			let root = route.root, root.hasPrefix("/"), !Self.breaksLine(root), configurationAccess.capture(token) else { return false }
		// Native route is the parent of the fixed karabiner file. Its constructor nonce is not a remap generation.
		configurationRoot = root
		return true
	}
	private func configurationCurrent() -> Bool {
		lock.lock(); defer { lock.unlock() }
		guard !configurationCleanupAttempted, let configuration, configurationRoot != nil else { return false }
		return configurationAccess.current(configuration)
	}
	private func settleConfiguration() -> Bool {
		lock.lock(); defer { lock.unlock() }
		if configurationCleanupAttempted { return configurationSettled }
		configurationCleanupAttempted = true
		guard let token = configuration else { configurationSettled = true; return true }
		guard configurationAccess.release(token) else { return false }
		configuration = nil; configurationRoot = nil; configurationSettled = true
		return true
	}
	private func settleImage() {
		lock.lock(); defer { lock.unlock() }
		guard phase != .cleanupRefused, phase != .retired else { return }
		// Call only after every actual original process/pipe/descriptor consumer has settled, or before any spawn.
		guard settleConfiguration() else { retainDebt(); return }
		image.requestRetirement()
		if image.retired() {
			phase = .retired
			Self.activeLock.lock(); Self.active.removeValue(forKey: ObjectIdentifier(self)); Self.activeLock.unlock()
		} else { retainDebt() }
	}
	/// Whether the person at the screen is the one this launcher runs for.
	private func atConsole() -> Bool {
		let users = session.users()
		guard users.real != 0, users.real == users.effective, let console = session.console(), console.name != "loginwindow" else { return false }
		return console.user == users.real
	}
	private static func breaksLine(_ text: String) -> Bool { text.contains("\n") || text.contains("\r") }
	private static func account(_ user: uid_t) -> (user: uid_t, name: String, home: String)? {
		let size = sysconf(_SC_GETPW_R_SIZE_MAX)
		guard size > 0, size <= 1_048_576 else { return nil }
		var storage = [CChar](repeating: 0, count: Int(size))
		return storage.withUnsafeMutableBufferPointer { bytes in
			var account = passwd(), result: UnsafeMutablePointer<passwd>?
			guard getpwuid_r(user, &account, bytes.baseAddress, bytes.count, &result) == 0, result != nil,
				let home = account.pw_dir, let name = account.pw_name else { return nil }
			return (account.pw_uid, String(cString: name), String(cString: home))
		}
	}
	/// Account data is native current-user context, not a caller environment or publisher capability.
	private func environment(configurationRoot: String) -> [String]? {
		let user = session.users().real
		guard let account = session.account(user), account.user == user, account.home.hasPrefix("/"), !Self.breaksLine(account.home),
			!account.name.isEmpty, !account.name.contains("="), !Self.breaksLine(account.name) else { return nil }
		return ["PATH=/usr/bin:/bin:/usr/sbin:/sbin", "HOME=" + account.home, "USER=" + account.name, "LOGNAME=" + account.name,
			"XDG_CONFIG_HOME=" + configurationRoot]
	}
	private static func closeDescriptor(_ descriptor: Int32, refused: inout Bool) {
		if Darwin.close(descriptor) != 0 { refused = true }
	}
	private static func pipePair(closeRefused: inout Bool) -> [Int32]? {
		var descriptors: [Int32] = [-1, -1]
		guard pipe(&descriptors) == 0 else { return nil }
		let readFlags = fcntl(descriptors[0], F_GETFL)
		guard descriptors.allSatisfy({ fcntl($0, F_SETFD, FD_CLOEXEC) == 0 }), readFlags >= 0,
			fcntl(descriptors[0], F_SETFL, readFlags | O_NONBLOCK) == 0 else {
			for descriptor in descriptors { closeDescriptor(descriptor, refused: &closeRefused) }
			return nil
		}
		return descriptors
	}
	private static func drain(_ descriptor: Int32, eof: inout Bool) -> Bool {
		if eof { return true }
		var block = [UInt8](repeating: 0, count: 4096)
		let count = Darwin.read(descriptor, &block, block.count)
		if count == 0 { eof = true; return true }
		if count < 0 { return errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK }
		// Discard a bounded block; no arbitrary Console/log string is retained or exported.
		return true
	}
	/// The pipe ends still open; each is closed once, and a refused close is never retried.
	private struct Streams {
		private var open = Set<Int32>()
		private(set) var closeRefused = false
		mutating func pair() -> [Int32]? {
			guard let pair = OwnedRuntimeUserConsoleOwner.pipePair(closeRefused: &closeRefused) else { return nil }
			open.formUnion(pair); return pair
		}
		mutating func close(_ descriptor: Int32) {
			if open.remove(descriptor) != nil { OwnedRuntimeUserConsoleOwner.closeDescriptor(descriptor, refused: &closeRefused) }
		}
		mutating func closeAll() { for descriptor in Array(open) { close(descriptor) } }
	}
	private func run() {
		var streams = Streams()
		func finish(_ failure: Failure? = nil) {
			if let failure { refuse(failure) }
			streams.closeAll()
			if streams.closeRefused { retainDebt() } else { settleImage() }
		}
		// A stop asked before the child exists ends the start; it is no failure of it.
		guard !stopping() else { finish(); return }
		guard session.leader(), atConsole(), holds(), let root = configurationRoot,
			let environment = environment(configurationRoot: root) else { finish(.admission); return }
		guard let input = streams.pair(), let output = streams.pair(), let errors = streams.pair() else { finish(.stream); return }
		guard !stopping() else { finish(); return }
		guard holds() else { finish(.admission); return }
		prepareLeaseChildReaping()
		let (prepared, owner) = program.prepare(image, environment, [input[0], output[1], errors[1]])
		for descriptor in [input[0], input[1], output[1], errors[1]] { streams.close(descriptor) }
		guard let child = owner else { finish(.spawn); return }
		if prepared != 0 { refuse(.spawn) }
		let original = program.identity(child)
		let started = prepared == 0 && !streams.closeRefused && activate(child, original)
		guard supervise(child, original, cancelled: !started, output: output[0], errors: errors[0]) else {
			streams.closeAll(); retainDebt(); return
		}
		finish()
	}
	/// A suspended child that holds only its three streams and the runtime's lifecycle lock.
	private static func prepare(_ image: OwnedRuntimeInstalledPeerOwner.ConsoleImageLease, _ environment: [String],
		_ streams: [Int32]) -> (Int32, OpaquePointer?) {
		guard var arguments = duplicateCStringVector([image.executablePath]) else { return (ENOMEM, nil) }
		defer { for case let pointer? in arguments { free(pointer) } }
		guard var variables = duplicateCStringVector(environment) else { return (ENOMEM, nil) }
		defer { for case let pointer? in variables { free(pointer) } }
		let inheritance: ergopti_owned_stream_inheritance = { context, actions in
			guard let context, let actions else { return EINVAL }
			let lease = Unmanaged<OwnedRuntimeInstalledPeerOwner.ConsoleImageLease>.fromOpaque(context).takeUnretainedValue()
			guard lease.current() else { return ESTALE }
			do { try lease.installLifecycleInheritance(actions: &actions.pointee); return lease.current() ? 0 : ESTALE }
			catch { return EACCES }
		}
		var owner: OpaquePointer?
		let status = ergopti_owned_stream_prepare(image.executablePath, &arguments, &variables, streams[0], streams[1], streams[2],
			inheritance, Unmanaged.passUnretained(image).toOpaque(), &owner)
		return (status, owner)
	}
	/// Lets the suspended child go once it is the installed Console, at the right person's screen.
	private func activate(_ child: OpaquePointer, _ original: ergopti_owned_program_observation) -> Bool {
		guard !stopping(), holds() else { return false }
		guard atConsole(), image.guestCurrent(original) else { blameGuest(); return false }
		guard !stopping(), configurationCurrent() else { return false }
		let activated = program.activate(child)
		guard activated.active, !activated.cancelled, activated.error_code == 0 else { refuse(.process); return false }
		lock.lock(); defer { lock.unlock() }
		birth = original; phase = stopRequested ? .stopping : .running
		return true
	}
	/// Follows the child until the kernel has nothing left of it and both of its outputs have ended.
	/// - Returns: False when the ended child could not be given back.
	private func supervise(_ child: OpaquePointer, _ original: ergopti_owned_program_observation, cancelled refused: Bool,
		output: Int32, errors: Int32) -> Bool {
		var cancelled = refused, cancellationSent = false, outputEOF = false, errorEOF = false
		while true {
			if stopping() || !atConsole() || !holds() { cancelled = true }
			if !cancelled && !image.guestCurrent(original) { cancelled = true; blameGuest() }
			if !Self.drain(output, eof: &outputEOF) { cancelled = true; refuse(.stream) }
			if !Self.drain(errors, eof: &errorEOF) { cancelled = true; refuse(.stream) }
			if cancelled && !cancellationSent { program.cancel(child); cancellationSent = true }
			let receipt = program.poll(child)
			if receipt.error_code != 0 { cancelled = true; refuse(.process) }
			if receipt.leader_exited && !cancelled && !stopping() { refuse(.process) }
			if receipt.retired && outputEOF && errorEOF { return program.destroy(child) }
			// Exact native refusal or debt remains owned; elapsed time never fabricates process/EOF retirement.
			usleep(LauncherTimings.ownedRuntimeConsolePoll.microseconds)
		}
	}
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	static func fixturePipe(closeRefused: inout Bool) -> [Int32]? { pipePair(closeRefused: &closeRefused) }
	static func fixtureDrain(_ descriptor: Int32, eof: inout Bool) -> Bool { drain(descriptor, eof: &eof) }
	static func fixtureClose(_ descriptor: Int32, refused: inout Bool) { closeDescriptor(descriptor, refused: &refused) }
	static func fixtureUnqualifiedConsoleGuest(_ pid: pid_t) -> Bool {
		guard pid > 0 else { return false }
		var guest: SecCode?
		let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
		guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess, let guest else { return false }
		return OwnedRuntimePublisherSignature.currentLeaf(guest, role: .console) != nil
	}
#endif
	// Original active/debt roots are released only by checked retirement, never by caller ARC.
}
