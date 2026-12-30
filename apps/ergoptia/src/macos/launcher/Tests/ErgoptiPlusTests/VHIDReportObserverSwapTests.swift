// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverSwapTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer Swap Tests
// DESCRIPTION:
// Something of the helper is exchanged between two of its own calls: a file or a
// socket under its number, a name, one mark of a file. The very next look sees it,
// and no call is made on what is not the helper's.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT && os(Linux)
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportObserverSwapTests: XCTestCase {
	private typealias Stand = VHIDReportObserverStand
	private typealias Scene = VHIDReportObserverScene
	private static let readlink = SystemCall(number: 89), socketCall = SystemCall(number: 41)
	private static let everythingOpen = 40

	/// Something else for a number: another file, or another socket.
	private func other(_ scene: Scene, socket: Bool) -> Int32 {
		socket ? Darwin.socket(AF_UNIX, SOCK_STREAM, 0) : Darwin.open(scene.fixture.program.path, O_RDONLY | O_CLOEXEC)
	}
	private func look(at asked: [Int]) -> Int { Int(Darwin.fstat(Int32(asked[0]), Stand.bytes(asked[1])!.assumingMemoryBound(to: stat.self))) }

	// ===============================
	// ===== Under its number =====
	// ===============================

	/// A look at everything ends with the name of the daemon's socket and its folder. What changes just after it is
	/// seen by one more look at the very thing that is used next.
	func testAFileIsLookedAtOnceMoreBeforeItIsUsed() throws {
		let cases: [(String, Int, (Stand) -> Int32?)] = [
			("the folder before the program's own is opened", 8, { $0.scene?.held(mode_t(S_IFDIR)).last }),
			("the program before it is read", 12, { $0.scene?.descriptor(of: "App/daemon") }), ("and after", 13, { $0.scene?.descriptor(of: "App/daemon") }),
		]
		try assertSeen(cases)
	}
	func testTheSocketIsLookedAtOnceMoreBeforeItIsPreparedAndConnected() throws { try assertSocketSeen(at: [28, 30, 31, 32, 33, 34, 35, 36]) }
	func testTheSocketIsLookedAtOnceMoreBeforeItIsReadAndWritten() throws { try assertSocketSeen(at: [37, 38, 39, 42, 43, 44, 49, 53]) }
	private func assertSocketSeen(at numbers: [Int]) throws {
		try assertSeen(numbers.map { number in ("the socket at \(number)", number, { $0.socket }) })
	}
	private func assertSeen(_ all: [(String, Int, (Stand) -> Int32?)]) throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.fstat, .stat, .openat, .pread, .fcntl, .connect, .getsockopt, .poll, .read, .write])
			for (name, number, find) in all {
				var target: Int32 = -1, armed = 0, used: [Int] = []
				let result = try stand.look(atLook: { _, now in if now == number { target = find(stand) ?? -1; armed = 1 } }) { [unowned self] call, asked in
					switch call {
					case .stat where armed == 1 && Stand.text(asked[1]) == "d.sock": armed = 2
					case .fstat where armed == 2:
						armed = 3
						let answer = look(at: asked)
						if let scene = stand.scene { Darwin.dup2(other(scene, socket: name.hasPrefix("the socket")), target) }
						return .gives(answer)
					case .fstat, .stat: break
					case .poll: if armed == 3 { used.append(call.number) }
					default: if armed == 3 && asked[0] == Int(target) && !stand.isLook(call, asked) { used.append(call.number) }
					}
					return .usual
				}
				room.check(target >= 0 && armed == 3, "\(name): exchanged")
				// The program, and the socket before it has its witness, are given up without a word of their own: only the number is owed.
				let word = number == 8 ? "endpoint" : [12, 13, 28].contains(number) ? "cleanup" : "identity"
				room.equal(result.answer, "pending \(word)", name)
				room.equal(result.looks, number, "looks: \(name)")
				room.equal(used, [], "\(name): calls on what is not its own")
				try stand.finish()
			}
		}
	}

	/// The same around the wait for a connection under way.
	func testTheSocketIsLookedAtAroundTheWaitForItsConnection() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.fstat, .stat, .connect, .getsockopt, .poll])
			for number in 35...40 {
				var armed = 0, used: [Int] = []
				let result = try stand.look(atLook: { _, now in if now == number { armed = 1 } }) { [unowned self] call, asked in
					switch call {
					case .stat where armed == 1 && Stand.text(asked[1]) == "d.sock": armed = 2
					case .fstat where armed == 2:
						armed = 3
						let answer = look(at: asked)
						if let scene = stand.scene { Darwin.dup2(other(scene, socket: true), stand.socket) }
						return .gives(answer)
					case .connect where asked[0] == Int(stand.socket):
						_ = Darwin.connect(stand.socket, Stand.bytes(asked[1])!.assumingMemoryBound(to: sockaddr.self), socklen_t(asked[2]))
						return .fails(EINPROGRESS)
					case .poll: if armed == 3 { used.append(call.number) }
					case .getsockopt: if armed == 3 && !stand.isLook(call, asked) { used.append(call.number) }
					default: break
					}
					return .usual
				}
				room.equal(result.answer, "pending identity", "\(number)")
				room.equal(result.looks, number, "looks: \(number)")
				room.equal(used, [], "\(number): calls on what is not its own")
				try stand.finish()
			}
			// Without its rights it does not even wait.
			var waits = 0
			let result = try stand.look(atLook: { scene, now in if now == 35 { scene.fixture.users = (501, 501) } }) { call, asked in
				if call == .poll { waits += 1 }
				guard call == .connect, asked[0] == Int(stand.socket) else { return .usual }
				_ = Darwin.connect(stand.socket, Stand.bytes(asked[1])!.assumingMemoryBound(to: sockaddr.self), socklen_t(asked[2]))
				return .fails(EINPROGRESS)
			}
			room.equal(result.answer, "unavailable authority", "without rights")
			room.equal(waits, 0, "waits without rights")
			try stand.finish()
		}
	}

	/// While the names are gone through: a folder is looked at before a name is asked in it, and again after.
	func testAFolderIsLookedAtAroundEachNameInIt() throws {
		// The number exchanged, and the moment: just before a name is asked in the vendor's folder, or just after.
		let cases: [(String, Bool, Bool)] = [
			("the vendor's folder", true, true), ("the socket's folder", false, true), ("the vendor's folder after", true, false), ("the socket's folder after", false, false),
		]
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.fstat, .stat])
			for (name, isRoot, isBefore) in cases {
				var target = -1, last = -1, armed = 0, asks = 0
				let result = try stand.look(atLook: { scene, now in
					guard now == 13 else { return }
					let folders = scene.held(mode_t(S_IFDIR))
					target = Int(isRoot ? folders[0] : folders[1]); last = Int(scene.descriptor(of: "App/daemon") ?? -1); armed = 1
				}) { [unowned self] call, asked in
					func swap() { if let scene = stand.scene { Darwin.dup2(other(scene, socket: false), Int32(target)) } }
					if call == .stat, armed == 2, Stand.text(asked[1]) == "rootonly" { asks += 1 }
					if isBefore, armed == 1, call == .fstat, asked[0] == last { armed = 2; let answer = look(at: asked); swap(); return .gives(answer) }
					if !isBefore, armed == 1, call == .stat, Stand.text(asked[1]) == "rootonly" {
						armed = 2
						let answer = Darwin.fstatat(Int32(asked[0]), "rootonly", Stand.bytes(asked[2])!.assumingMemoryBound(to: stat.self), Int32(asked[3]))
						swap()
						return .gives(Int(answer))
					}
					return .usual
				}
				room.equal(armed, 2, "\(name): exchanged")
				room.equal(result.answer, "pending identity", name)
				room.equal(result.looks, 13, "looks: \(name)")
				room.equal(asks, 0, "\(name): a name asked in what is not its own")
				try stand.finish()
			}
		}
	}

	func testTheSocketsFolderIsLookedAtAroundItsName() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.fstat, .stat])
			for isBefore in [true, false] {
				var target = -1, seen = 0, armed = false, asks = 0
				let result = try stand.look(atLook: { scene, now in
					if now == Self.everythingOpen { target = Int(scene.descriptor(of: "rootonly") ?? -1); armed = true }
				}) { [unowned self] call, asked in
					func swap() { armed = false; if let scene = stand.scene { Darwin.dup2(other(scene, socket: false), Int32(target)) } }
					if call == .stat, Stand.text(asked[1]) == "d.sock", target >= 0 {
						if !armed { asks += 1; return .usual }
						if isBefore { return .usual }
						let answer = Darwin.fstatat(Int32(asked[0]), "d.sock", Stand.bytes(asked[2])!.assumingMemoryBound(to: stat.self), Int32(asked[3]))
						swap()
						return .gives(Int(answer))
					}
					guard isBefore, armed, call == .fstat, asked[0] == target else { return .usual }
					seen += 1
					// Once with everything, and before and after its own name.
					guard seen == 3 else { return .usual }
					let answer = look(at: asked)
					swap()
					return .gives(answer)
				}
				room.check(target >= 0 && !armed, "exchanged")
				room.equal(result.answer, "pending endpoint", "before \(isBefore)")
				room.equal(result.looks, Self.everythingOpen, "looks before \(isBefore)")
				room.equal(asks, 0, "the name is asked in the right folder only")
				try stand.finish()
			}
		}
	}

	/// Another file for a moment only, back before the names are gone through.
	func testAFileThatWasAnotherForAMomentIsSeen() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.stat])
			var target: Int32 = -1, own: Int32 = -1
			let result = try stand.look(atLook: { [unowned self] scene, now in
				guard now == Self.everythingOpen, let found = scene.descriptor(of: "App/daemon") else { return }
				target = found; own = Darwin.dup(found)
				Darwin.dup2(other(scene, socket: false), found)
			}) { _, asked in
				if own >= 0, asked[1] != 0, Stand.text(asked[1]) == "rootonly" { Darwin.dup2(own, target); Darwin.close(own); own = -1 }
				return .usual
			}
			room.check(target >= 0, "exchanged")
			room.equal(result.answer.hasSuffix("identity"), true, result.answer)
			room.equal(result.looks, Self.everythingOpen, "looks")
			try stand.finish()
		}
	}

	/// The second number of the socket is that of another one from the start.
	func testAWitnessOfAnotherSocketIsNone() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.fcntl])
			let result = try stand.look { [unowned self] _, asked in
				guard asked[0] == Int(stand.socket), asked[1] == Int(F_DUPFD_CLOEXEC), let scene = stand.scene else { return .usual }
				let second = Darwin.fcntl(stand.socket, F_DUPFD_CLOEXEC, 0)
				Darwin.dup2(other(scene, socket: true), second)
				return .gives(Int(second))
			}
			room.equal(result.answer, "unavailable identity", "another socket")
			room.equal(result.looks, 28, "looks")
			try stand.finish()
		}
	}

	// ======================
	// ===== Its marks =====
	// ======================

	/// Each mark of a held file counts alone, and so does the number behind each name.
	func testEveryMarkOfAFileCounts() throws { try assertMarkSeen(at: [""]) }
	func testTheFileBehindEachNameCounts() throws { try assertMarkSeen(at: ["rootonly", "App", "daemon", "d.sock"]) }
	/// At the held program when the place is empty, else at what this name shows.
	private func assertMarkSeen(at places: [String]) throws {
		let marks: [(String, (inout stat) -> Void)] = [
			("volume", { $0.st_dev += 1 }), ("number", { $0.st_ino += 1 }), ("rights", { $0.st_mode ^= 0o100 }), ("owner", { $0.st_uid += 1 }), ("group", { $0.st_gid += 1 }),
			("links", { $0.st_nlink += 1 }), ("size", { $0.st_size += 1 }), ("second written", { $0.st_mtim.tv_sec += 1 }), ("moment written", { $0.st_mtim.tv_nsec ^= 1 }),
			("second changed", { $0.st_ctim.tv_sec += 1 }), ("moment changed", { $0.st_ctim.tv_nsec ^= 1 }),
		]
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.fstat, .stat])
			for place in places {
				for (mark, change) in marks where place == "" || mark == "number" {
					var target = -1, armed = false
					let result = try stand.look(atLook: { scene, now in
						if now == Self.everythingOpen { target = Int(scene.descriptor(of: "App/daemon") ?? -1); armed = true }
					}) { [unowned self] call, asked in
						guard armed, call == .stat ? !place.isEmpty && Stand.text(asked[1]) == place : place.isEmpty && asked[0] == target else { return .usual }
						let buffer = Stand.bytes(asked[call == .stat ? 2 : 1])!.assumingMemoryBound(to: stat.self)
						let answer = call == .stat ? Int(Darwin.fstatat(Int32(asked[0]), place, buffer, Int32(asked[3]))) : look(at: asked)
						change(&buffer.pointee)
						armed = false
						return .gives(answer)
					}
					room.check(!armed, "\(place) \(mark): changed")
					room.equal(result.answer, "unavailable \(place == "d.sock" ? "endpoint" : "identity")", "\(place) \(mark)")
					room.equal(result.looks, Self.everythingOpen, "looks: \(place) \(mark)")
					try stand.finish()
				}
			}
		}
	}

	/// A socket of somebody else in the administrator's folder is not the daemon's.
	func testTheSocketBelongsToTheAdministrator() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.stat])
			let result = try stand.look { _, asked in
				guard Stand.text(asked[1]) == "d.sock" else { return .usual }
				let buffer = Stand.bytes(asked[2])!.assumingMemoryBound(to: stat.self)
				let answer = Darwin.fstatat(Int32(asked[0]), "d.sock", buffer, Int32(asked[3]))
				buffer.pointee.st_uid += 1
				return .gives(Int(answer))
			}
			room.equal(result.answer, "unavailable endpoint", "another's")
			room.equal(result.looks, 5, "looks")
			try stand.finish()
		}
	}

	// ===========================
	// ===== What it closes =====
	// ===========================

	private func isSocketOfItsOwn(_ stand: Stand, _ asked: [Int]) -> Bool { Stand.text(asked[0]).hasSuffix("/fd/\(stand.socket)") }
	/// The kernel says that this number is another socket, though it looks the same as a file.
	private func anotherSocket(_ asked: [Int]) -> SystemCall.Answer {
		let name = Array("socket:[1]".utf8)
		Stand.bytes(asked[1])!.copyMemory(from: name, byteCount: name.count)
		return .gives(name.count)
	}

	func testTheKernelsOwnNameOfTheSocketCounts() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [Self.readlink])
			for atTheEnd in [false, true] {
				var armed = false
				let result = try stand.look(atLook: { scene, now in
					guard now == Self.everythingOpen else { return }
					if atTheEnd { scene.afterwards = { scene.fixture.users = (501, 501); armed = true } } else { armed = true }
				}) { [unowned self] _, asked in armed && isSocketOfItsOwn(stand, asked) ? anotherSocket(asked) : .usual }
				room.equal(result.answer, "pending \(atTheEnd ? "authority" : "identity")", "at the end \(atTheEnd)")
				room.equal(result.looks, Self.everythingOpen, "looks at the end \(atTheEnd)")
				room.check(Darwin.fcntl(stand.socket, F_GETFD) != -1, "it is not closed")
				room.equal(stand.scene?.observer?.retired(), false, "it is still owed")
				armed = false
				room.equal(stand.scene?.observer?.retire(), true, "once it is its own again")
				room.check(Darwin.fcntl(stand.socket, F_GETFD) == -1, "it is closed")
				try stand.finish()
			}
		}
	}

	/// The system closes a number and says that something was lost: the look stays owed, and the number is not closed twice.
	func testACloseThatFailsIsOwedAndNotTriedAgain() throws {
		let cases: [(String, (Stand) -> Int32?)] = [
			("the socket", { $0.socket }), ("its witness", { $0.witness }), ("the program", { $0.scene?.descriptor(of: "App/daemon") }),
			("the first folder", { $0.scene?.held(mode_t(S_IFDIR)).first }),
		]
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.close])
			for (name, find) in cases {
				var target = -1, closed = 0
				let result = try stand.look(atLook: { _, now in if now == Self.everythingOpen { target = Int(find(stand) ?? -1) } }) { _, asked in
					guard asked[0] == target else { return .usual }
					closed += 1
					Darwin.close(Int32(target))
					return .fails(EIO)
				}
				room.equal(result.answer, "pending cleanup", name)
				room.equal(stand.scene?.observer?.retired(), false, name)
				room.equal(stand.scene?.observer?.retire(), false, name)
				room.equal(closed, 1, "\(name): closed once")
				try stand.finish()
			}
		}
	}

	/// What could not even be looked at once is not used, and nobody knows what its number is by then.
	func testAFileThatCannotBeLookedAtIsNotUsed() throws {
		let cases: [(String, Int, SystemCall, (Scene, [Int]) -> Bool)] = [
			("the vendor's folder", 2, .openat, { scene, asked in Stand.text(asked[1]) == scene.fixture.vendor.path + "/" }),
			("the socket's folder", 3, .openat, { _, asked in Stand.text(asked[1]) == "rootonly" }),
			("the program", 10, .openat, { _, asked in Stand.text(asked[1]) == "daemon" }), ("the socket", 27, Self.socketCall, { _, _ in true }),
		]
		try AdministratorRoom.run(as: .sameUser) { room in
			let stand = Stand(room, [.openat, .fstat, Self.socketCall, Self.readlink])
			for (name, number, opening, isIt) in cases {
				for byItsKernelName in name == "the socket" ? [false, true] : [false] {
					var target = -1, failed = false
					let result = try stand.look { call, asked in
						guard let scene = stand.scene, scene.looks > 0 else { return .usual }
						if call == opening, target < 0, isIt(scene, asked) {
							let folder = Int32(truncatingIfNeeded: asked[0]), flags = Int32(truncatingIfNeeded: asked[2])
							target = Int(call == .openat ? Darwin.openat(folder, Stand.text(asked[1]), flags) : Darwin.socket(AF_UNIX, SOCK_STREAM, 0))
							return .gives(target)
						}
						let looked = byItsKernelName ? call == Self.readlink && Stand.text(asked[0]).hasSuffix("/fd/\(target)") : call == .fstat && asked[0] == target
						guard target >= 0, !failed, looked else { return .usual }
						failed = true
						return .fails(EACCES)
					}
					room.check(failed, name)
					room.equal(result.answer, "pending identity", name)
					room.equal(result.looks, number, "looks: \(name)")
					room.check(Darwin.fcntl(Int32(target), F_GETFD) != -1, "\(name): not closed")
					try stand.finish()
				}
			}
		}
	}
}
#endif
