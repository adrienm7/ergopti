// tools/mutation/swift/shims/DarwinShim/DarwinShim.swift
//
// MODULE: DarwinShim
// DESCRIPTION:
// Glibc plus what macOS spells differently. The compiler option -module-alias gives it
// the name the sources import: a module really called Darwin would make SwiftPM's
// generated test runner choose its macOS code.
// Each addition either maps to a Linux call of the same contract or stops the
// process through needsMac().

import CDarwinShim
import Dispatch
@_exported import Glibc
import NeedsMac

// ===== File system =====
//
// Glibc's own `open` stays the only one Swift sees, since a second would make each call ambiguous.
// CDarwinShim interposes the C symbol beneath it and honours O_NOFOLLOW_ANY there.

public let O_NOFOLLOW_ANY: Int32 = ERGOPTI_O_NOFOLLOW_ANY
/// Event-only opens are the read-only opens of Linux: no write access, same refusals for a missing file or a link.
public let O_EVTONLY: Int32 = O_RDONLY
public let RENAME_EXCL: UInt32 = 0x4
public let OPEN_MAX: Int32 = 10_240

public func renamex_np(_ from: UnsafePointer<CChar>, _ to: UnsafePointer<CChar>, _ flags: UInt32) -> Int32 {
	ergopti_shim_renameatx(AT_FDCWD, from, AT_FDCWD, to, flags)
}
public func renameatx_np(_ fromDescriptor: Int32, _ from: UnsafePointer<CChar>, _ toDescriptor: Int32,
	_ to: UnsafePointer<CChar>, _ flags: UInt32) -> Int32 {
	ergopti_shim_renameatx(fromDescriptor, from, toDescriptor, to, flags)
}

/// Linux refuses attribute names outside its own namespaces, so macOS names cannot be stored.
public func setxattr(_ path: String, _ name: String, _ value: String, _ size: Int, _ position: UInt32, _ options: Int32) -> Int32 { needsMac() }
public func getxattr(_ path: String, _ name: String, _ value: UnsafeMutableRawPointer?, _ size: Int, _ position: UInt32, _ options: Int32) -> Int { needsMac() }

// ===== Extended ACLs =====
//
// No Linux file carries a macOS extended ACL, and macOS answers NULL with ENOENT for a file that has none.

public typealias acl_t = OpaquePointer
public typealias acl_entry_t = OpaquePointer
public struct acl_type_t: RawRepresentable, Equatable, Sendable { public var rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue } }
public struct acl_entry_id_t: RawRepresentable, Equatable, Sendable { public var rawValue: Int32; public init(rawValue: Int32) { self.rawValue = rawValue } }
public struct acl_tag_t: RawRepresentable, Equatable, Sendable { public var rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue } }
public let ACL_TYPE_EXTENDED = acl_type_t(rawValue: 0x100)
public let ACL_FIRST_ENTRY = acl_entry_id_t(rawValue: 0)
public let ACL_NEXT_ENTRY = acl_entry_id_t(rawValue: -1)
public let ACL_UNDEFINED_TAG = acl_tag_t(rawValue: 0)
public let ACL_EXTENDED_ALLOW = acl_tag_t(rawValue: 1)
public let ACL_EXTENDED_DENY = acl_tag_t(rawValue: 2)

public func acl_get_fd_np(_ descriptor: Int32, _ type: acl_type_t) -> acl_t? {
	if fcntl(descriptor, F_GETFD) < 0 { return nil }
	errno = ENOENT
	return nil
}
public func acl_valid(_ acl: acl_t) -> Int32 { needsMac() }
public func acl_get_entry(_ acl: acl_t, _ index: Int32, _ entry: UnsafeMutablePointer<acl_entry_t?>) -> Int32 { needsMac() }
public func acl_get_tag_type(_ entry: acl_entry_t?, _ tag: UnsafeMutablePointer<acl_tag_t>) -> Int32 { needsMac() }
@discardableResult public func acl_free(_ object: UnsafeMutableRawPointer?) -> Int32 { needsMac() }

// ===== Processes and sockets =====
//
// The interposed setsockopt and fcntl of CDarwinShim read the first two; the spawn below reads its own bits.

public let F_SETNOSIGPIPE: Int32 = 73
public let SO_NOSIGPIPE: Int32 = 0x1022
public let POSIX_SPAWN_START_SUSPENDED: Int32 = ERGOPTI_SPAWN_START_SUSPENDED
public let POSIX_SPAWN_CLOEXEC_DEFAULT: Int32 = ERGOPTI_SPAWN_CLOEXEC_DEFAULT
public let CTL_KERN: Int32 = 1
public let KERN_PROC: Int32 = 14
public let KERN_PROC_PID: Int32 = 1
public typealias u_int = UInt32
public struct kinfo_proc {
	public struct extern_proc { public var p_pid: pid_t = 0 }
	public struct eproc { public var e_ppid: pid_t = 0 }
	public var kp_proc = extern_proc()
	public var kp_eproc = eproc()
	public init() {}
}
/// One process by its number, from /proc/<pid>/stat. A process that is gone answers nothing, without an error.
public func sysctl(_ name: UnsafeMutablePointer<Int32>?, _ count: u_int, _ old: UnsafeMutableRawPointer?,
	_ oldSize: UnsafeMutablePointer<Int>?, _ new: UnsafeMutableRawPointer?, _ newSize: Int) -> Int32 {
	guard let name, count == 4, name[0] == CTL_KERN, name[1] == KERN_PROC, name[2] == KERN_PROC_PID, new == nil,
		let old, let oldSize, oldSize.pointee == MemoryLayout<kinfo_proc>.size else { needsMac() }
	oldSize.pointee = 0
	// The name stands between parentheses and may hold any character; the state and the parent follow it.
	guard let text = try? String(contentsOfFile: "/proc/\(name[3])/stat", encoding: .utf8), let end = text.lastIndex(of: ")"),
		case let fields = text[text.index(after: end)...].split(separator: " "), fields.count > 1, let parent = pid_t(fields[1]) else { return 0 }
	var process = kinfo_proc()
	process.kp_proc.p_pid = name[3]
	process.kp_eproc.e_ppid = parent
	old.storeBytes(of: process, as: kinfo_proc.self)
	oldSize.pointee = MemoryLayout<kinfo_proc>.size
	return 0
}

// ===== C integer types =====
//
// macOS imports these constants as Int32, Glibc as Int or as an enum. The overloads take the Glibc type and
// make the same call; dev_t is 32 bits wide on macOS, so its bit pattern is read as such.

public extension UInt32 { init(bitPattern value: UInt) { self.init(truncatingIfNeeded: value) } }
public func socket(_ domain: Int32, _ type: __socket_type, _ proto: Int32) -> Int32 {
	Glibc.socket(domain, Int32(type.rawValue), proto)
}
public func socket(_ domain: Int32, _ type: __socket_type, _ proto: Int) -> Int32 {
	Glibc.socket(domain, Int32(type.rawValue), Int32(proto))
}
public func socketpair(_ domain: Int32, _ type: __socket_type, _ proto: Int32, _ pair: UnsafeMutablePointer<Int32>) -> Int32 {
	Glibc.socketpair(domain, Int32(type.rawValue), proto, pair)
}
public func shutdown(_ descriptor: Int32, _ how: Int) -> Int32 { Glibc.shutdown(descriptor, Int32(how)) }
public func sysconf(_ name: Int) -> Int { Glibc.sysconf(Int32(name)) }
public func recv(_ descriptor: Int32, _ buffer: UnsafeMutableRawPointer?, _ count: Int, _ flags: Int) -> Int {
	Glibc.recv(descriptor, buffer, count, Int32(flags))
}
public func sendto(_ descriptor: Int32, _ buffer: UnsafeRawPointer?, _ count: Int, _ flags: Int,
	_ address: UnsafePointer<sockaddr>?, _ length: socklen_t) -> Int {
	Glibc.sendto(descriptor, buffer!, count, Int32(flags), address, length)
}
public func getpwuid_r(_ user: uid_t, _ account: UnsafeMutablePointer<passwd>, _ buffer: UnsafeMutablePointer<CChar>?,
	_ count: Int, _ result: UnsafeMutablePointer<UnsafeMutablePointer<passwd>?>) -> Int32 {
	Glibc.getpwuid_r(user, account, buffer!, count, result)
}
public func getrlimit(_ resource: __rlimit_resource, _ limit: UnsafeMutablePointer<rlimit>) -> Int32 {
	Glibc.getrlimit(__rlimit_resource_t(resource.rawValue), limit)
}
public func setrlimit(_ resource: __rlimit_resource, _ limit: UnsafePointer<rlimit>) -> Int32 {
	Glibc.setrlimit(__rlimit_resource_t(resource.rawValue), limit)
}

// ===== posix_spawn =====
//
// The two opaque handles are pointers on macOS, so callers hold them as optionals; init fills them here.
// Suspended and descriptor-closing spawns are implemented in CDarwinShim/Spawn.c.

public typealias CStringVector = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>
public func posix_spawn_file_actions_init(_ actions: UnsafeMutablePointer<posix_spawn_file_actions_t?>) -> Int32 {
	var value = posix_spawn_file_actions_t()
	let status = Glibc.posix_spawn_file_actions_init(&value)
	if status == 0 { actions.pointee = value }
	return status
}
@discardableResult
public func posix_spawn_file_actions_destroy(_ actions: UnsafeMutablePointer<posix_spawn_file_actions_t?>) -> Int32 {
	ergopti_shim_actions_destroy(&actions.pointee!)
}
public func posix_spawn_file_actions_adddup2(_ actions: UnsafeMutablePointer<posix_spawn_file_actions_t?>, _ from: Int32,
	_ to: Int32) -> Int32 { ergopti_shim_actions_adddup2(&actions.pointee!, from, to) }
public func posix_spawn_file_actions_addclose(_ actions: UnsafeMutablePointer<posix_spawn_file_actions_t?>,
	_ descriptor: Int32) -> Int32 { ergopti_shim_actions_addclose(&actions.pointee!, descriptor) }
public func posix_spawn_file_actions_addopen(_ actions: UnsafeMutablePointer<posix_spawn_file_actions_t?>, _ descriptor: Int32,
	_ path: UnsafePointer<CChar>, _ flags: Int32, _ mode: mode_t) -> Int32 {
	ergopti_shim_actions_addopen(&actions.pointee!, descriptor, path, flags, mode)
}
public func posix_spawnattr_init(_ attributes: UnsafeMutablePointer<posix_spawnattr_t?>) -> Int32 {
	var value = posix_spawnattr_t()
	let status = Glibc.posix_spawnattr_init(&value)
	if status == 0 { attributes.pointee = value }
	return status
}
@discardableResult public func posix_spawnattr_destroy(_ attributes: UnsafeMutablePointer<posix_spawnattr_t?>) -> Int32 {
	Glibc.posix_spawnattr_destroy(&attributes.pointee!)
}
public func posix_spawnattr_setflags(_ attributes: UnsafeMutablePointer<posix_spawnattr_t?>, _ flags: Int16) -> Int32 {
	ergopti_shim_spawnattr_setflags(&attributes.pointee!, flags)
}
public func posix_spawnattr_setpgroup(_ attributes: UnsafeMutablePointer<posix_spawnattr_t?>, _ group: pid_t) -> Int32 {
	Glibc.posix_spawnattr_setpgroup(&attributes.pointee!, group)
}
public func posix_spawnattr_setsigdefault(_ attributes: UnsafeMutablePointer<posix_spawnattr_t?>,
	_ signals: UnsafePointer<sigset_t>) -> Int32 { Glibc.posix_spawnattr_setsigdefault(&attributes.pointee!, signals) }
public func posix_spawnattr_setsigmask(_ attributes: UnsafeMutablePointer<posix_spawnattr_t?>,
	_ signals: UnsafePointer<sigset_t>) -> Int32 { Glibc.posix_spawnattr_setsigmask(&attributes.pointee!, signals) }
/// A null vector is passed on as an empty one, which posix_spawn treats alike.
public func posix_spawn(_ child: UnsafeMutablePointer<pid_t>?, _ path: UnsafePointer<CChar>,
	_ actions: UnsafePointer<posix_spawn_file_actions_t?>?, _ attributes: UnsafePointer<posix_spawnattr_t?>?,
	_ arguments: CStringVector?, _ environment: CStringVector?) -> Int32 {
	var empty: UnsafeMutablePointer<CChar>?
	return withUnsafeMutablePointer(to: &empty) { none in
		let argv = arguments ?? none, envp = environment ?? none
		switch (actions?.pointee, attributes?.pointee) {
		case (var files?, var settings?): return ergopti_shim_spawn(child, path, &files, &settings, argv, envp)
		case (var files?, nil): return ergopti_shim_spawn(child, path, &files, nil, argv, envp)
		case (nil, var settings?): return ergopti_shim_spawn(child, path, nil, &settings, argv, envp)
		case (nil, nil): return ergopti_shim_spawn(child, path, nil, nil, argv, envp)
		}
	}
}

// ===== Vnode events =====

/// The part of kqueue's vnode source the launcher uses, over inotify.
public final class DispatchSourceFileSystemObject {
	/// The events of the notification being handled.
	public private(set) var data: DispatchSource.FileSystemEvent = []
	/// Inotify reports a removed directory only once its last descriptor closes, unlike NOTE_DELETE: the link count tells.
	private static let removalPoll = DispatchTimeInterval.milliseconds(20)
	private let watched: Int32, wanted: DispatchSource.FileSystemEvent, inotify: Int32
	private let events: DispatchSourceRead, removal: DispatchSourceTimer
	private var handler: (() -> Void)?, removed = false

	fileprivate init(descriptor: Int32, wanted: DispatchSource.FileSystemEvent, queue: DispatchQueue?) {
		watched = descriptor
		self.wanted = wanted
		inotify = inotify_init1(Int32(IN_NONBLOCK) | Int32(IN_CLOEXEC))
		var status = stat()
		precondition(inotify >= 0 && fstat(descriptor, &status) == 0, "the watched descriptor must be open")
		// NOTE_WRITE on a directory means its entries changed, not the contents of a file in it.
		var mask = IN_MOVE_SELF
		mask |= status.st_mode & S_IFMT == S_IFDIR ? IN_CREATE | IN_DELETE | IN_MOVED_FROM | IN_MOVED_TO : IN_MODIFY
		precondition(inotify_add_watch(inotify, "/proc/self/fd/\(descriptor)", UInt32(mask)) >= 0, "inotify refused the watch")
		events = DispatchSource.makeReadSource(fileDescriptor: inotify, queue: queue)
		removal = DispatchSource.makeTimerSource(queue: queue)
		removal.schedule(deadline: .now(), repeating: Self.removalPoll)
		events.setEventHandler { [weak self] in self?.receive() }
		removal.setEventHandler { [weak self] in self?.checkRemoval() }
	}

	public func setEventHandler(handler: (() -> Void)?) { self.handler = handler }
	public func setCancelHandler(handler: (() -> Void)?) {
		let descriptor = inotify
		events.setCancelHandler { _ = Glibc.close(descriptor); handler?() }
	}
	public func resume() { events.resume(); removal.resume() }
	public func cancel() { removal.cancel(); events.cancel() }

	private func deliver(_ observed: DispatchSource.FileSystemEvent) {
		data = observed.intersection(wanted)
		if !data.isEmpty { handler?() }
	}
	private func receive() {
		var buffer = [UInt8](repeating: 0, count: 65_536), observed: DispatchSource.FileSystemEvent = []
		while true {
			let count = buffer.withUnsafeMutableBytes { read(inotify, $0.baseAddress, $0.count) }
			guard count > 0 else { break }
			buffer.withUnsafeBytes { bytes in
				var offset = 0
				while offset < count {
					let event = bytes.loadUnaligned(fromByteOffset: offset, as: inotify_event.self)
					observed.insert(event.mask & UInt32(IN_MOVE_SELF) != 0 ? .rename : .write)
					offset += MemoryLayout<inotify_event>.size + Int(event.len)
				}
			}
		}
		deliver(observed)
	}
	private func checkRemoval() {
		var status = stat()
		guard !removed, fstat(watched, &status) == 0, status.st_nlink == 0 else { return }
		removed = true
		deliver(.delete)
	}
}
public extension DispatchSource {
	static func makeFileSystemObjectSource(fileDescriptor: Int32, eventMask: FileSystemEvent,
		queue: DispatchQueue? = nil) -> DispatchSourceFileSystemObject {
		DispatchSourceFileSystemObject(descriptor: fileDescriptor, wanted: eventMask, queue: queue)
	}
}
