// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverScene.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer Scene
// DESCRIPTION:
// One look at the vendor's daemon, watched from inside: whenever the helper asks
// the time, which ends every check of its own rights, the scene notes what it has
// opened, reached, read and answered so far. The daemon speaks at the first check
// after it was reached, on the same thread, so that every run is the same.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverScene {
	typealias Observer = OwnedVirtualHIDDaemonReportObserver
	/// What can be seen of the helper from outside at one moment.
	struct Sight: Equatable {
		var files = 0, sockets = 0, unread = 0, answered = 0
		var patient = false, reached = false
		/// How often it asked who is there, for the daemon's code, and whether that code still runs.
		var peers = 0, codes = 0, runs = 0
		var steps: Int { files + sockets + answered.signum() + (patient ? 1 : 0) + (reached ? 1 : 0) + codes + runs }
	}
	let fixture: VHIDReportFixture, before: Set<Int32>
	/// What the daemon says once it is reached, and its end of the connection.
	var words = VHIDReportFixture.status([1, 1, 0, 1, 1])
	private(set) var waiting: VHIDReportEnd?, end: VHIDReportEnd?
	/// Done at the end of a check of the rights, by its number; then before anything else is asked.
	var atLook: ((Int) -> Void)?, afterwards: (() -> Void)?
	/// Done when the daemon's process is asked for, and when its signature is.
	var atPeer: ((Int) -> Void)?, atRun: ((Int) -> Void)?
	private(set) var sights: [Sight] = [], asked = Sight(), looks = 0
	/// While the scene itself asks the system something; and whether it notes what it sees at every look.
	private(set) var isAsking = false
	var isNoting = true
	private var looking = false
	private(set) var observer: Observer?

	init() throws {
		before = Self.numbers()
		fixture = try VHIDReportFixture()
		try listen()
	}
	/// The numbers open now.
	static func numbers() -> Set<Int32> { Set(possibleDescriptors().filter { Darwin.fcntl($0, F_GETFD) != -1 && !isRunningProgram($0) }) }
	func listen() throws { waiting = try fixture.startDaemon() }
	func remove() throws {
		observer = nil; end = nil; waiting = nil; atLook = nil; afterwards = nil; atPeer = nil; atRun = nil
		try fixture.remove()
		VHIDReportFixture.close(since: before)
	}
	/// What the helper holds, of these kinds.
	private var opened: Set<Int32> = []
	func held(_ kinds: mode_t...) -> [Int32] {
		possibleDescriptors().filter { descriptor in
			var value = stat()
			return fstat(descriptor, &value) == 0 && kinds.contains(value.st_mode & mode_t(S_IFMT)) && descriptor != end?.descriptor && !opened.contains(descriptor)
				&& !before.contains(descriptor) && !isRunningProgram(descriptor)
		}
	}
	var sockets: [Int32] { held(mode_t(S_IFSOCK)) }
	/// Its descriptor of the vendor's file or folder of this name.
	func descriptor(of name: String) -> Int32? {
		var named = stat()
		guard lstat(fixture.vendor.path + "/" + name, &named) == 0 else { return nil }
		return held(mode_t(S_IFREG), mode_t(S_IFDIR)).last { var value = stat(); return fstat($0, &value) == 0 && value.st_ino == named.st_ino }
	}
	static func pending(_ descriptor: Int32) -> Int {
		var bytes = [UInt8](repeating: 0, count: 4096)
		return max(0, Darwin.recv(descriptor, &bytes, bytes.count, Int32(MSG_PEEK) | Int32(MSG_DONTWAIT)))
	}
	private func sight() -> Sight {
		var now = asked
		let sockets = sockets
		now.sockets = sockets.count
		now.files = held(mode_t(S_IFREG), mode_t(S_IFDIR)).count
		if let first = sockets.first {
			now.patient = Darwin.fcntl(first, F_GETFL) & O_NONBLOCK != 0
			now.reached = VHIDReportFixture.name(first) == fixture.socketPath
			now.unread = Self.pending(first)
		}
		if let end { now.answered = Self.pending(end.descriptor) }
		return now
	}
	private func speakWhenReached() {
		guard end == nil, let waiting else { return }
		var item = pollfd(fd: waiting.descriptor, events: Int16(POLLIN), revents: 0)
		// Whoever waits there is the helper only once its own socket has reached the daemon.
		guard Darwin.poll(&item, 1, 0) == 1, let first = sockets.first, VHIDReportFixture.name(first) == fixture.socketPath else { return }
		guard let accepted = try? waiting.accept() else { return XCTFail("nobody came") }
		end = accepted
		if !words.isEmpty { accepted.send(words) }
	}
	/// Listens to every question of the helper from now on.
	private func attend() {
		let clock = fixture.system.clock, users = fixture.system.surroundings.users, peer = fixture.system.peer, guest = fixture.system.guest
		let running = fixture.system.surroundings.system.running
		fixture.system.surroundings.users = { [unowned self] in
			if let act = afterwards { afterwards = nil; act() }
			return users()
		}
		fixture.system.clock = { [unowned self] in
			guard looking else { return clock() }
			if let act = afterwards { afterwards = nil; act() }
			isAsking = true
			defer { isAsking = false }
			looks += 1
			speakWhenReached()
			if isNoting { sights.append(sight()) }
			atLook?(looks)
			return clock()
		}
		fixture.system.peer = { [unowned self] in asked.peers += 1; atPeer?(asked.peers); return peer($0) }
		fixture.system.guest = { [unowned self] in asked.codes += 1; return guest($0) }
		fixture.system.surroundings.system.running = { [unowned self] in asked.runs += 1; atRun?(asked.runs); return running($0, $1) }
	}
	/// The whole look: its answer in one word.
	func look() throws -> String {
		attend()
		let acquired = try offMainThread { [system = fixture.system] in Observer.acquire(in: system) }
		observer = acquired
		opened = Self.numbers()
		looking = true
		defer { looking = false }
		return try offMainThread { Self.word(acquired.observe()) }
	}
	/// What the scene shows now, outside of any question.
	func now() -> Sight { sight() }
	static func word(_ observation: Observer.Observation) -> String {
		switch observation {
		case .historical: return "report"
		case .unavailable(let failure): return "unavailable \(failure)"
		case .cleanupPending(let failure): return "pending \(failure)"
		}
	}
	/// One new scene, removed afterwards.
	static func play<T>(_ body: (VHIDReportObserverScene) throws -> T) throws -> T {
		let scene = try VHIDReportObserverScene()
		defer { XCTAssertNoThrow(try scene.remove()) }
		return try body(scene)
	}
}
#endif
