// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SystemAnswerFunctions.swift

// ==============================================================================
// MODULE: System Answer Functions
// DESCRIPTION:
// The functions that stand between the launcher and the C library in a Linux test
// program. Each passes its call on unless the test asked for an answer
// (SystemAnswerFixture.swift).
// ==============================================================================

#if os(Linux)
import Darwin
import Foundation

/// The definition of the C library that this program's own one stands before.
private func library<Function>(_ name: String, _ type: Function.Type) -> Function {
	unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -1), name), to: type)
}
/// An answer for a function that says -1 and leaves its error aside.
private func answered(_ call: AnsweredCall, _ subject: @autoclosure () -> SystemSubject, _ system: () -> Int) -> Int {
	switch SystemAnswer.answer(to: call, subject) {
	case .error(let error): errno = error; return -1
	case .value(let value): return value
	case .doneButRefused(let error): _ = system(); errno = error; return -1
	case .after(let action):
		let asked = subject(), result = system()
		SystemAnswer.tell(action, asked, result)
		return result
	default: return system()
	}
}
private func answered(_ call: AnsweredCall, _ subject: @autoclosure () -> SystemSubject, _ system: () -> Int32) -> Int32 {
	Int32(truncatingIfNeeded: answered(call, subject()) { Int(system()) })
}
/// An answer for a function that returns its error.
private func returned(_ call: AnsweredCall, _ subject: @autoclosure () -> SystemSubject = SystemSubject(), _ system: () -> Int32) -> Int32 {
	switch SystemAnswer.answer(to: call, subject) {
	case .error(let error): return error
	case .doneButRefused(let error): _ = system(); return error
	default: return system()
	}
}
private func looked(_ call: AnsweredCall, _ subject: @autoclosure () -> SystemSubject, _ status: UnsafeMutableRawPointer, _ system: () -> Int32) -> Int32 {
	switch SystemAnswer.answer(to: call, subject) {
	case .error(let error): errno = error; return -1
	case .status(let change):
		let result = system()
		if result == 0 { change(&status.assumingMemoryBound(to: stat.self).pointee) }
		return result
	default: return system()
	}
}
/// An answer for a function that gives an address, or none.
private func addressed(_ call: AnsweredCall, _ subject: @autoclosure () -> SystemSubject, _ system: () -> UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
	if case .error(let error) = SystemAnswer.answer(to: call, subject) { errno = error; return nil }
	return system()
}

private typealias Address = UnsafeRawPointer
private typealias Place = UnsafeMutableRawPointer

// Some are also called between a fork and the program that follows, where nothing may be looked up:
// the C library gives those a second name.
@_silgen_name("_Exit") private func exitInLibrary(_ a: Int32)
@_silgen_name("__close") private func closeInLibrary(_ a: Int32) -> Int32
@_silgen_name("__read") private func readInLibrary(_ a: Int32, _ b: Place, _ c: Int) -> Int
@_silgen_name("__write") private func writeInLibrary(_ a: Int32, _ b: Address, _ c: Int) -> Int
@_silgen_name("__waitpid") private func waitpidInLibrary(_ a: Int32, _ b: Place?, _ c: Int32) -> Int32
@_silgen_name("__poll") private func pollInLibrary(_ a: Place, _ b: UInt, _ c: Int32) -> Int32
private let actionsInitInLibrary = library("posix_spawn_file_actions_init", (@convention(c) (Place) -> Int32).self)
private let actionsDestroyInLibrary = library("posix_spawn_file_actions_destroy", (@convention(c) (Place) -> Int32).self)
private let attributesInitInLibrary = library("posix_spawnattr_init", (@convention(c) (Place) -> Int32).self)
private let attributesDestroyInLibrary = library("posix_spawnattr_destroy", (@convention(c) (Place) -> Int32).self)
private let attributesSetMaskInLibrary = library("posix_spawnattr_setsigmask", (@convention(c) (Place, Address) -> Int32).self)
private let attributesSetDefaultsInLibrary = library("posix_spawnattr_setsigdefault", (@convention(c) (Place, Address) -> Int32).self)
private let attributesSetFlagsInLibrary = library("posix_spawnattr_setflags", (@convention(c) (Place, Int16) -> Int32).self)
private let actionsAddDuplicateInLibrary = library("posix_spawn_file_actions_adddup2", (@convention(c) (Place, Int32, Int32) -> Int32).self)
private let actionsAddOpenInLibrary = library("posix_spawn_file_actions_addopen", (@convention(c) (Place, Int32, Address, Int32, UInt32) -> Int32).self)
private let fsyncInLibrary = library("fsync", (@convention(c) (Int32) -> Int32).self)
private let flockInLibrary = library("flock", (@convention(c) (Int32, Int32) -> Int32).self)
private let setsidInLibrary = library("setsid", (@convention(c) () -> Int32).self)
private let getsidInLibrary = library("getsid", (@convention(c) (Int32) -> Int32).self)
private let parentInLibrary = library("getppid", (@convention(c) () -> Int32).self)
private let userInLibrary = library("geteuid", (@convention(c) () -> Int32).self)
private let shutdownInLibrary = library("shutdown", (@convention(c) (Int32, Int32) -> Int32).self)
private let socketInLibrary = library("socket", (@convention(c) (Int32, Int32, Int32) -> Int32).self)
private let socketpairInLibrary = library("socketpair", (@convention(c) (Int32, Int32, Int32, Place) -> Int32).self)
private let bindInLibrary = library("bind", (@convention(c) (Int32, Address, UInt32) -> Int32).self)
private let connectInLibrary = library("connect", (@convention(c) (Int32, Address, UInt32) -> Int32).self)
private let receiveInLibrary = library("recvfrom", (@convention(c) (Int32, Place, Int, Int32, Place?, Place?) -> Int).self)
private let sendInLibrary = library("sendto", (@convention(c) (Int32, Address, Int, Int32, Address?, UInt32) -> Int).self)
private let getsocknameInLibrary = library("getsockname", (@convention(c) (Int32, Place, Place) -> Int32).self)
private let openptyInLibrary = library("openpty", (@convention(c) (Place, Place, Place?, Address?, Address?) -> Int32).self)
private let mkdirInLibrary = library("mkdir", (@convention(c) (Address, UInt32) -> Int32).self)
private let rmdirInLibrary = library("rmdir", (@convention(c) (Address) -> Int32).self)
private let unlinkInLibrary = library("unlink", (@convention(c) (Address) -> Int32).self)
private let unlinkatInLibrary = library("unlinkat", (@convention(c) (Int32, Address, Int32) -> Int32).self)
private let openatInLibrary = library("openat", (@convention(c) (Int32, Address, Int32, UInt32) -> Int32).self)
private let killInLibrary = library("kill", (@convention(c) (Int32, Int32) -> Int32).self)
private let killpgInLibrary = library("killpg", (@convention(c) (Int32, Int32) -> Int32).self)
private let pipeInLibrary = library("pipe", (@convention(c) (Place) -> Int32).self)
private let sysconfInLibrary = library("sysconf", (@convention(c) (Int32) -> Int).self)
private let preadInLibrary = library("pread", (@convention(c) (Int32, Place, Int, Int) -> Int).self)
private let lseekInLibrary = library("lseek", (@convention(c) (Int32, Int, Int32) -> Int).self)
private let ftruncateInLibrary = library("ftruncate", (@convention(c) (Int32, Int) -> Int32).self)
private let fstatInLibrary = library("fstat", (@convention(c) (Int32, Place) -> Int32).self)
private let lstatInLibrary = library("lstat", (@convention(c) (Address, Place) -> Int32).self)
private let statInLibrary = library("stat", (@convention(c) (Address, Place) -> Int32).self)
private let fstatatInLibrary = library("fstatat", (@convention(c) (Int32, Address, Place, Int32) -> Int32).self)
private let mkdtempInLibrary = library("mkdtemp", (@convention(c) (Place) -> Place?).self)
private let fdopendirInLibrary = library("fdopendir", (@convention(c) (Int32) -> Place?).self)
private let duplicateTextInLibrary = library("strdup", (@convention(c) (Address) -> Place?).self)
private let clockInLibrary = library("clock_gettime", (@convention(c) (Int32, UnsafeMutablePointer<timespec>) -> Int32).self)
private let kernelInLibrary = library("syscall", (@convention(c) (Int, Int, Int, Int, Int, Int, Int) -> Int).self)
#if arch(arm64)
private let controlNumber = 25, openNumber = 56, optionNumber = 208
#else
private let controlNumber = 72, openNumber = 257, optionNumber = 54
#endif

@_cdecl("posix_spawn_file_actions_init") func betweenActionsInit(_ a: UnsafeMutableRawPointer) -> Int32 { returned(.actionsInit, SystemSubject()) { actionsInitInLibrary(a) } }
@_cdecl("posix_spawn_file_actions_destroy") func betweenActionsDestroy(_ a: UnsafeMutableRawPointer) -> Int32 { returned(.actionsDestroy, SystemSubject()) { actionsDestroyInLibrary(a) } }
@_cdecl("posix_spawnattr_init") func betweenAttributesInit(_ a: UnsafeMutableRawPointer) -> Int32 { returned(.attributesInit, SystemSubject()) { attributesInitInLibrary(a) } }
@_cdecl("posix_spawnattr_destroy") func betweenAttributesDestroy(_ a: UnsafeMutableRawPointer) -> Int32 { returned(.attributesDestroy, SystemSubject()) { attributesDestroyInLibrary(a) } }
@_cdecl("posix_spawnattr_setsigmask") func betweenAttributesSetMask(_ a: UnsafeMutableRawPointer, _ b: UnsafeRawPointer) -> Int32 { returned(.attributesSetMask, SystemSubject()) { attributesSetMaskInLibrary(a, b) } }
@_cdecl("posix_spawnattr_setsigdefault") func betweenAttributesSetDefaults(_ a: UnsafeMutableRawPointer, _ b: UnsafeRawPointer) -> Int32 { returned(.attributesSetDefaults, SystemSubject()) { attributesSetDefaultsInLibrary(a, b) } }
@_cdecl("posix_spawnattr_setflags") func betweenAttributesSetFlags(_ a: UnsafeMutableRawPointer, _ b: Int16) -> Int32 { returned(.attributesSetFlags, SystemSubject()) { attributesSetFlagsInLibrary(a, b) } }
@_cdecl("posix_spawn_file_actions_adddup2") func betweenActionsAddDuplicate(_ a: UnsafeMutableRawPointer, _ b: Int32, _ c: Int32) -> Int32 { returned(.actionsAddDuplicate, SystemSubject(b, size: Int(c))) { actionsAddDuplicateInLibrary(a, b, c) } }
@_cdecl("posix_spawn_file_actions_addopen") func betweenActionsAddOpen(_ a: UnsafeMutableRawPointer, _ b: Int32, _ c: UnsafeRawPointer, _ d: Int32, _ e: UInt32) -> Int32 { returned(.actionsAddOpen, SystemSubject(b, text: c)) { actionsAddOpenInLibrary(a, b, c, d, e) } }
@_cdecl("fsync") func betweenFsync(_ a: Int32) -> Int32 { answered(.fsync, SystemSubject(a)) { fsyncInLibrary(a) } }
@_cdecl("flock") func betweenFlock(_ a: Int32, _ b: Int32) -> Int32 { answered(.flock, SystemSubject(a, size: Int(b))) { flockInLibrary(a, b) } }
@_cdecl("setsid") func betweenSetsid() -> Int32 { answered(.setsid, SystemSubject()) { setsidInLibrary() } }
@_cdecl("getsid") func betweenGetsid(_ a: Int32) -> Int32 { answered(.getsid, SystemSubject(a)) { getsidInLibrary(a) } }
@_cdecl("getppid") func betweenParent() -> Int32 { answered(.parent, SystemSubject()) { parentInLibrary() } }
/// An end that a test answers holds its thread for good instead: the caller of this function expects no return.
@_cdecl("_exit") func betweenExit(_ status: Int32) {
	if case .value = SystemAnswer.answer(to: .exit, { SystemSubject(status) }) { while true { _ = pause() } }
	exitInLibrary(status)
}
@_cdecl("geteuid") func betweenUser() -> Int32 { answered(.user, SystemSubject()) { userInLibrary() } }
@_cdecl("shutdown") func betweenShutdown(_ a: Int32, _ b: Int32) -> Int32 { answered(.shutdown, SystemSubject(a, size: Int(b))) { shutdownInLibrary(a, b) } }
@_cdecl("socket") func betweenSocket(_ a: Int32, _ b: Int32, _ c: Int32) -> Int32 { answered(.socket, SystemSubject(a)) { socketInLibrary(a, b, c) } }
@_cdecl("socketpair") func betweenSocketpair(_ a: Int32, _ b: Int32, _ c: Int32, _ d: UnsafeMutableRawPointer) -> Int32 { answered(.socketpair, SystemSubject(a)) { socketpairInLibrary(a, b, c, d) } }
@_cdecl("bind") func betweenBind(_ a: Int32, _ b: UnsafeRawPointer, _ c: UInt32) -> Int32 { answered(.bind, SystemSubject(a)) { bindInLibrary(a, b, c) } }
@_cdecl("connect") func betweenConnect(_ a: Int32, _ b: UnsafeRawPointer, _ c: UInt32) -> Int32 { answered(.connect, SystemSubject(a, text: b)) { connectInLibrary(a, b, c) } }
@_cdecl("getsockname") func betweenGetsockname(_ a: Int32, _ b: UnsafeMutableRawPointer, _ c: UnsafeMutableRawPointer) -> Int32 { answered(.getsockname, SystemSubject(a)) { getsocknameInLibrary(a, b, c) } }
@_cdecl("recvfrom") func betweenReceive(_ a: Int32, _ b: UnsafeMutableRawPointer, _ c: Int, _ d: Int32, _ e: UnsafeMutableRawPointer?, _ f: UnsafeMutableRawPointer?) -> Int { answered(.receive, SystemSubject(a, size: c)) { receiveInLibrary(a, b, c, d, e, f) } }
@_cdecl("sendto") func betweenSend(_ a: Int32, _ b: UnsafeRawPointer, _ c: Int, _ d: Int32, _ e: UnsafeRawPointer?, _ f: UInt32) -> Int { answered(.send, SystemSubject(a, size: c)) { sendInLibrary(a, b, c, d, e, f) } }
@_cdecl("openpty") func betweenOpenpty(_ a: UnsafeMutableRawPointer, _ b: UnsafeMutableRawPointer, _ c: UnsafeMutableRawPointer?, _ d: UnsafeRawPointer?, _ e: UnsafeRawPointer?) -> Int32 { answered(.openpty, SystemSubject()) { openptyInLibrary(a, b, c, d, e) } }
@_cdecl("mkdir") func betweenMkdir(_ a: UnsafeRawPointer, _ b: UInt32) -> Int32 { answered(.mkdir, SystemSubject(text: a)) { mkdirInLibrary(a, b) } }
@_cdecl("rmdir") func betweenRmdir(_ a: UnsafeRawPointer) -> Int32 { answered(.rmdir, SystemSubject(text: a)) { rmdirInLibrary(a) } }
@_cdecl("unlink") func betweenUnlink(_ a: UnsafeRawPointer) -> Int32 { answered(.unlink, SystemSubject(text: a)) { unlinkInLibrary(a) } }
@_cdecl("unlinkat") func betweenUnlinkat(_ a: Int32, _ b: UnsafeRawPointer, _ c: Int32) -> Int32 { answered(.unlinkat, SystemSubject(a, text: b)) { unlinkatInLibrary(a, b, c) } }
@_cdecl("openat") func betweenOpenat(_ a: Int32, _ b: UnsafeRawPointer, _ c: Int32, _ d: UInt32) -> Int32 { answered(.openat, SystemSubject(a, text: b)) { openatInLibrary(a, b, c, d) } }
@_cdecl("kill") func betweenKill(_ a: Int32, _ b: Int32) -> Int32 { answered(.kill, SystemSubject(a, size: Int(b))) { killInLibrary(a, b) } }
@_cdecl("killpg") func betweenKillpg(_ a: Int32, _ b: Int32) -> Int32 { answered(.killpg, SystemSubject(a, size: Int(b))) { killpgInLibrary(a, b) } }
@_cdecl("pipe") func betweenPipe(_ a: UnsafeMutableRawPointer) -> Int32 { answered(.pipe, SystemSubject()) { pipeInLibrary(a) } }
@_cdecl("sysconf") func betweenSysconf(_ a: Int32) -> Int { answered(.sysconf, SystemSubject(a)) { sysconfInLibrary(a) } }
@_cdecl("pread") func betweenPread(_ a: Int32, _ b: UnsafeMutableRawPointer, _ c: Int, _ d: Int) -> Int { answered(.pread, SystemSubject(a, size: c)) { preadInLibrary(a, b, c, d) } }
@_cdecl("lseek") func betweenLseek(_ a: Int32, _ b: Int, _ c: Int32) -> Int { answered(.lseek, SystemSubject(a)) { lseekInLibrary(a, b, c) } }
@_cdecl("ftruncate") func betweenFtruncate(_ a: Int32, _ b: Int) -> Int32 { answered(.ftruncate, SystemSubject(a)) { ftruncateInLibrary(a, b) } }
@_cdecl("close") func betweenClose(_ a: Int32) -> Int32 { answered(.close, SystemSubject(a)) { closeInLibrary(a) } }
@_cdecl("read") func betweenRead(_ a: Int32, _ b: UnsafeMutableRawPointer, _ c: Int) -> Int { answered(.read, SystemSubject(a, size: c)) { readInLibrary(a, b, c) } }
@_cdecl("write") func betweenWrite(_ a: Int32, _ b: UnsafeRawPointer, _ c: Int) -> Int { answered(.write, SystemSubject(a, size: c)) { writeInLibrary(a, b, c) } }
@_cdecl("waitpid") func betweenWaitpid(_ child: Int32, _ status: UnsafeMutableRawPointer?, _ options: Int32) -> Int32 {
	answered(.waitpid, SystemSubject(child, size: Int(options), status: status?.assumingMemoryBound(to: Int32.self))) { waitpidInLibrary(child, status, options) }
}
@_cdecl("poll") func betweenPoll(_ a: UnsafeMutableRawPointer, _ b: UInt, _ c: Int32) -> Int32 { answered(.poll, SystemSubject(size: Int(c), waits: UnsafeRawBufferPointer(start: a, count: Int(b) * MemoryLayout<pollfd>.stride))) { pollInLibrary(a, b, c) } }
@_cdecl("fstat") func betweenFstat(_ a: Int32, _ b: UnsafeMutableRawPointer) -> Int32 { looked(.fstat, SystemSubject(a), b) { fstatInLibrary(a, b) } }
@_cdecl("lstat") func betweenLstat(_ a: UnsafeRawPointer, _ b: UnsafeMutableRawPointer) -> Int32 { looked(.lstat, SystemSubject(text: a), b) { lstatInLibrary(a, b) } }
@_cdecl("stat") func betweenStat(_ a: UnsafeRawPointer, _ b: UnsafeMutableRawPointer) -> Int32 { looked(.stat, SystemSubject(text: a), b) { statInLibrary(a, b) } }
@_cdecl("fstatat") func betweenFstatat(_ a: Int32, _ b: UnsafeRawPointer, _ c: UnsafeMutableRawPointer, _ d: Int32) -> Int32 { looked(.fstatat, SystemSubject(a, text: b), c) { fstatatInLibrary(a, b, c, d) } }
@_cdecl("mkdtemp") func betweenMkdtemp(_ a: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? { addressed(.mkdtemp, SystemSubject(text: a)) { mkdtempInLibrary(a) } }
@_cdecl("fdopendir") func betweenFdopendir(_ a: Int32) -> UnsafeMutableRawPointer? { addressed(.fdopendir, SystemSubject(a)) { fdopendirInLibrary(a) } }
@_cdecl("strdup") func betweenDuplicateText(_ a: UnsafeRawPointer) -> UnsafeMutableRawPointer? { addressed(.duplicateText, SystemSubject(text: a)) { duplicateTextInLibrary(a) } }
@_cdecl("clock_gettime") func betweenClock(_ clock: Int32, _ time: UnsafeMutablePointer<timespec>) -> Int32 { clockAnswered(clock, time, isFoundations: false) }
private func clockAnswered(_ clock: Int32, _ time: UnsafeMutablePointer<timespec>, isFoundations: Bool) -> Int32 {
	let answer = SystemAnswer.answer(to: .clock) { SystemSubject(clock, size: isFoundations ? 1 : 0) }
	if case .error(let error) = answer { errno = error; return -1 }
	let result = clockInLibrary(clock, time)
	if case .instant(let change) = answer { change(&time.pointee) }
	if case .seconds(let change) = answer {
		let seconds = change(TimeInterval(time.pointee.tv_sec) + TimeInterval(time.pointee.tv_nsec) / 1_000_000_000)
		time.pointee.tv_sec = Int(seconds.rounded(.down))
		time.pointee.tv_nsec = Int((seconds - seconds.rounded(.down)) * 1_000_000_000)
	}
	return result
}
private let forkInLibrary = library("fork", (@convention(c) () -> Int32).self)
private let traceInLibrary = library("ptrace", (@convention(c) (Int, Int32, Int, Int) -> Int).self)
private let sleepInLibrary = library("usleep", (@convention(c) (UInt32) -> Int32).self)
@_cdecl("fork") func betweenFork() -> Int32 { answered(.fork, SystemSubject()) { forkInLibrary() } }
@_cdecl("ptrace") func betweenTrace(_ request: Int, _ child: Int32, _ address: Int, _ data: Int) -> Int { answered(.trace, SystemSubject(child, size: request)) { traceInLibrary(request, child, address, data) } }
@_cdecl("usleep") func betweenSleep(_ time: UInt32) -> Int32 { answered(.sleep, SystemSubject(size: Int(time))) { sleepInLibrary(time) } }
private let lockInLibrary = library("pthread_mutex_lock", (@convention(c) (UnsafeMutableRawPointer) -> Int32).self)
/// Reached through Foundation alone.
private func betweenLock(_ lock: UnsafeMutableRawPointer) -> Int32 { returned(.lock, SystemSubject(size: Int(bitPattern: lock))) { lockInLibrary(lock) } }
@_cdecl("syscall") func betweenSyscall(_ number: Int, _ a: Int, _ b: Int, _ c: Int, _ d: Int, _ e: Int, _ f: Int) -> Int {
	func system() -> Int { kernelInLibrary(number, a, b, c, d, e, f) }
	let file = Int32(truncatingIfNeeded: a)
	switch number {
	case controlNumber: return answered(.control, SystemSubject(file, size: b), system)
	case optionNumber: return answered(.setsockopt, SystemSubject(file, size: c), system)
	case openNumber: return answered(.open, SystemSubject(file, size: c, text: UnsafeRawPointer(bitPattern: b)), system)
	default: return system()
	}
}

/// A program shows its own functions to the libraries it loads only when it is linked for that. The time since
/// the start of the machine is asked in Foundation, its locks are taken there, and Swift's own library opens a
/// file inside a folder: their entries for these are changed here, once.
enum FoundationCalls {
	private typealias Look = @convention(c) (UnsafeRawPointer, Int, UnsafeMutableRawPointer?) -> Int32
	/// What the system says of each library it loaded (link.h), and the parts of its file (elf.h).
	private struct Library { let base: UInt, name: UnsafePointer<CChar>, parts: UnsafePointer<Part>, count: UInt16 }
	private struct Part { let kind: UInt32, flags: UInt32, offset: UInt, place: UInt, physical: UInt, size: UInt, memory: UInt, alignment: UInt }
	@_silgen_name("dl_iterate_phdr") private static func eachLibrary(_ look: Look, _ context: UnsafeMutableRawPointer?) -> Int32

	private static let own: [String: UInt] = {
		let clock: @convention(c) (Int32, UnsafeMutablePointer<timespec>) -> Int32 = { clockAnswered($0, $1, isFoundations: true) }
		let lock: @convention(c) (UnsafeMutableRawPointer) -> Int32 = { betweenLock($0) }
		let open: @convention(c) (Int32, UnsafeRawPointer, Int32, UInt32) -> Int32 = { betweenOpenat($0, $1, $2, $3) }
		let read: @convention(c) (Int32, UnsafeMutableRawPointer, Int) -> Int = { a, b, c in answered(.foundationRead, SystemSubject(a, size: c)) { readInLibrary(a, b, c) } }
		return ["clock_gettime": unsafeBitCast(clock, to: UInt.self), "pthread_mutex_lock": unsafeBitCast(lock, to: UInt.self), "openat": unsafeBitCast(open, to: UInt.self), "read": unsafeBitCast(read, to: UInt.self)]
	}()
	private static let isShared: Bool = {
		_ = own
		return eachLibrary({ library, _, _ in
			let library = library.assumingMemoryBound(to: Library.self).pointee, base = library.base
			let name = String(cString: library.name)
			guard name.contains("libFoundation") || name.contains("libswiftGlibc") else { return 0 }
			var parts: [Int: UInt] = [:]
			for index in 0..<Int(library.count) where library.parts[index].kind == 2 {
				var entry = UnsafePointer<(Int, UInt)>(bitPattern: base + library.parts[index].place)!
				while entry.pointee.0 != 0 { parts[entry.pointee.0] = entry.pointee.1; entry += 1 }
			}
			guard let names = parts[5], let symbols = parts[6] else { return 0 }
			for (table, size) in [(parts[23], parts[2]), (parts[7], parts[8])] {
				guard let table, let size, let rows = UnsafePointer<(UInt, UInt, Int)>(bitPattern: table) else { continue }
				for row in 0..<Int(size) / 24 {
					let symbol = UInt(rows[row].1 >> 32)
					guard symbol != 0, let name = UnsafePointer<UInt32>(bitPattern: symbols + symbol * 24),
						let target = FoundationCalls.own[String(cString: UnsafePointer<CChar>(bitPattern: names + UInt(name.pointee))!)] else { continue }
					let slot = base + rows[row].0, page = UInt(getpagesize())
					guard mprotect(UnsafeMutableRawPointer(bitPattern: slot & ~(page - 1)), Int(page), PROT_READ | PROT_WRITE) == 0 else { continue }
					UnsafeMutablePointer<UInt>(bitPattern: slot)!.pointee = target
				}
			}
			return 0
		}, nil) == 0
	}()
	static func share() { precondition(isShared) }
}
#endif
