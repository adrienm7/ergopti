// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainDesk.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Desk
// DESCRIPTION:
// The launcher right after its administrator prompt was answered, its meeting
// place open and nobody polling it: a test takes each step itself, and changes
// something at an exact question the launcher asks.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMainDesk {
	typealias Operation = OwnedVirtualHIDDaemonReportMainOperation
	typealias Channel = OwnedVirtualHIDDaemonReportRequestChannel.Main
	let fixture: VHIDReportLauncherFixture
	private(set) var operation: Operation!, channel: Channel!, expectation: Operation.HelperExpectation!, issuer: Operation.Issuer!
	/// Called just before the launcher is told who runs it (once for each look at itself), and just before it is
	/// told who is at the other end; `guests` counts the questions about the code of a process, `codes` those about the
	/// file of the helper's code.
	var look: (() -> Void)?, peered: (() -> Void)?
	/// Called at the end of a look, when the launcher was found to be itself and signed as it should.
	var looked: (() -> Void)?
	private(set) var guests = 0, codes = 0

	init() throws {
		fixture = try VHIDReportLauncherFixture(root: VHIDReportFixture.folder())
		let users = fixture.system.report.surroundings.users, guest = fixture.system.report.guest
		fixture.system.report.surroundings.users = { [unowned self] in look?(); return users() }
		fixture.system.report.guest = { [unowned self] in guests += 1; return guest($0) }
		let code = fixture.system.report.surroundings.system.staticCode, helper = fixture.helperCode
		fixture.system.report.surroundings.system.staticCode = { [unowned self] in
			if $0 === helper { codes += 1 } else { looked?() }
			return code($0)
		}
		let peer = fixture.system.report.peer
		fixture.system.report.peer = { [unowned self] in
			let found = peer($0)
			known = found ?? known
			return found ?? (keepsPeer ? known : nil)
		}
		fixture.peer = { [unowned self] in peered?(); return change($0) }
	}
	/// What the kernel is made to say of the process at the other end.
	var change: (ergopti_vhd_report_peer_identity) -> ergopti_vhd_report_peer_identity? = { $0 }
	/// A kernel that still names the process at the other end after it has left.
	var keepsPeer = false
	private var known: ergopti_vhd_report_peer_identity?
	func remove() throws { look = nil; looked = nil; peered = nil; try fixture.remove() }

	func acquire() throws {
		try XCTSkipUnless(OwnedVirtualHIDDaemonReportMainOperation.System().isolate(), "the test program must lead its own session")
		let system = fixture.system
		operation = try offMainThread { Operation.acquire(in: system) }
	}
	/// Starts the request and waits until its own thread has nothing more to do.
	func begin() throws {
		if operation == nil { try acquire() }
		XCTAssertTrue(try offMainThread { [operation] in operation?.start() ?? false })
		LeaseGuardianFixture.until("the prompt has ended") { Self.part(operation!, "scriptFinished") == true }
		channel = Self.part(operation!, "channel")
	}
	/// The same, with its meeting place open.
	func meet() throws {
		try begin()
		expectation = try XCTUnwrap(Self.part(operation!, "expectation"))
		issuer = try XCTUnwrap(Self.part(expectation!, "issuer"))
		_ = try XCTUnwrap(channel)
		XCTAssertTrue(channel.current())
	}
	/// A helper is at the door and let in.
	func enter() throws -> VHIDReportEnd {
		let end = try VHIDReportEnd.connect(channel.path)
		XCTAssertTrue(channel.accept(expected: expectation))
		return end
	}
	func poll() throws -> String { try offMainThread { [operation] in String(describing: operation!.poll()) } }
	func retire() -> Bool { operation.retire() }
	/// The helper that is asked what it is for, once it was made and until it was collected.
	var asked: pid_t? {
		let owner: OpaquePointer? = Self.part(operation!, "queryOwner")
		let known = owner.map { ergopti_owned_program_prepared_identity($0) }
		return known?.error_code == 0 ? known?.process_id : nil
	}
	/// Another meeting place of the same request.
	func another() throws -> Channel { try offMainThread { [issuer] in Channel.acquire(from: issuer!) } }

	/// A private part of an owner, whose file is to be lost or replaced under it.
	/// It copies all the parts declared before that one: while the owner's own thread works, only its flags are asked for.
	static func part<T>(_ owner: Any, _ name: String) -> T? {
		Mirror(reflecting: owner).children.first { $0.label == name }?.value as? T
	}
	static func number(_ channel: Channel, _ name: String) throws -> Int32 {
		let held: OwnedVHDReportDescriptor = try XCTUnwrap(part(channel, name), name)
		return held.number
	}
	func number(_ name: String) throws -> Int32 { try Self.number(channel, name) }

	var place: String { URL(fileURLWithPath: channel.path).deletingLastPathComponent().path }
	/// The meeting folders that are there now.
	func places() throws -> [String] {
		try FileManager.default.contentsOfDirectory(atPath: fixture.root.path).filter { $0.hasPrefix(".ergopti") }.sorted()
	}
	func exists(_ path: String) -> Bool { var value = stat(); return Darwin.lstat(path, &value) == 0 }

	/// Runs this at the question of that number, and only then.
	static func at(_ number: Int, _ body: @escaping () -> Void) -> () -> Void {
		var asked = 0
		return { asked += 1; if asked == number { body() } }
	}
	/// How many times the launcher looks at itself during this.
	func looks(during body: () -> Void) -> Int {
		var count = 0
		look = { count += 1 }
		body()
		look = nil
		return count
	}
	/// Puts another open file under this number, as a stray close and open would do.
	static func replace(_ number: Int32, by other: Int32) { XCTAssertEqual(Darwin.dup2(other, number), number) }
	func replace(_ name: String, by other: Int32) {
		do { Self.replace(try number(name), by: other) } catch { XCTFail("\(name): \(error)") }
	}
	/// A pipe, whose end that waits for nothing may take the place of another file.
	static func pipe() -> (reader: Int32, writer: Int32) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(Darwin.pipe(&ends), 0)
		return (ends[0], ends[1])
	}
	/// Two connected ends of a local socket.
	static func pair() -> (VHIDReportEnd, VHIDReportEnd) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
		return (VHIDReportEnd(ends[0]), VHIDReportEnd(ends[1]))
	}
	/// The limit on open files that leaves only so many free numbers for new ones.
	static func limit(sparing spare: Int) -> rlim_t {
		var free = 0, limit: Int32 = 0
		while true {
			if fcntl(limit, F_GETFD) == -1 { if free == spare { return rlim_t(limit) }; free += 1 }
			limit += 1
		}
	}
	/// Runs this with so few numbers left.
	static func sparing<T>(_ spare: Int, _ body: () throws -> T) rethrows -> T {
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		var tight = former
		tight.rlim_cur = limit(sparing: spare)
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &tight), 0)
		defer { XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0) }
		return try body()
	}
	/// Runs this while the number of the standard input may be taken by another file.
	static func withInputFree<T>(_ body: () throws -> T) rethrows -> T {
		openSystemQueues()
		let saved = Darwin.dup(STDIN_FILENO)
		XCTAssertGreaterThan(saved, STDERR_FILENO)
		defer { Darwin.dup2(saved, STDIN_FILENO); Darwin.close(saved) }
		return try body()
	}
	/// Interrupts this thread's waits until the work is done: a handler that does nothing and restarts no call.
	static func interrupting<T>(_ body: @escaping () -> T) throws -> T {
		var action = sigaction(), previous = sigaction()
		XCTAssertEqual(sigaction(SIGUSR2, nil, &previous), 0)
		defer { sigaction(SIGUSR2, &previous, nil) }
		signal(SIGUSR2, { _ in })
		XCTAssertEqual(sigaction(SIGUSR2, nil, &action), 0)
		action.sa_flags = 0
		XCTAssertEqual(sigaction(SIGUSR2, &action, nil), 0)
		let lock = NSLock()
		var worker: pthread_t?, result: T?
		Thread.detachNewThread {
			lock.withLock { worker = pthread_self() }
			let found = body()
			// The thread is signaled only while it is known here.
			lock.withLock { worker = nil; result = found }
		}
		LeaseGuardianFixture.until("the call was interrupted") {
			lock.withLock {
				if let worker { pthread_kill(worker, SIGUSR2) }
				return result != nil
			}
		}
		return try XCTUnwrap(lock.withLock { result })
	}
	private final class Weak<Owner: AnyObject> { weak var owner: Owner?; init(_ owner: Owner) { self.owner = owner } }
	/// Four threads make owners together, then end them together, many times, so that they reach the list of
	/// owners at the same moment; one owner each would leave them too little time to meet there. In between nobody but that list keeps them: one the list lost is gone.
	/// - Returns: How many the list lost, how many could not be ended, and how many are still kept by somebody.
	static func crowd<Owner: AnyObject>(make: @escaping () -> Owner, end: @escaping (Owner) -> Bool) -> (lost: Int, refused: Int, kept: Int) {
		let turn = NSLock(), over = DispatchSemaphore(value: 0), size = 4, each = 25
		var arrived = 0, lost = 0, refused = 0, seen: [Weak<Owner>] = []
		/// Waits, without sleeping, until every thread is here; the computer may be busy.
		func meet() {
			let goal: Int = turn.withLock { arrived += 1; return (arrived + size - 1) / size * size }
			while turn.withLock({ arrived < goal }) { sched_yield() }
		}
		for _ in 0..<size {
			// Threads of their own: a pool may run fewer at once than must meet.
			Thread.detachNewThread {
				for _ in 0..<150 {
					meet()
					let made = (0..<each).map { _ in Weak(make()) }
					turn.withLock { seen += made }
					meet()
					let owners = made.compactMap(\.owner), left = owners.filter { !end($0) }
					turn.withLock { lost += each - owners.count; refused += left.count }
				}
				over.signal()
			}
		}
		for _ in 0..<size { over.wait() }
		return (lost, refused, seen.filter { $0.owner != nil }.count)
	}
}
#endif
