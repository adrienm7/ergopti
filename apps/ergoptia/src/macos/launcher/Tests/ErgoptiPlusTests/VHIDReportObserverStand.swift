// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportObserverStand.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Observer Stand
// DESCRIPTION:
// Plays looks at the daemon one after the other in a room where the test answers
// the system's calls, and tells the helper's own calls from those of the scene.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// Looks at the daemon whose system calls the test answers, one after the other in one room.
final class VHIDReportObserverStand {
	typealias Scene = VHIDReportObserverScene
	typealias Answer = (SystemCall, [Int]) -> SystemCall.Answer
	private let room: AdministratorRoom
	private(set) var scene: Scene?
	private var answer: Answer?
	/// The helper's socket and its witness, once there are.
	private(set) var socket: Int32 = -1, witness: Int32 = -1

	init(_ room: AdministratorRoom, _ calls: [SystemCall]) {
		self.room = room
		room.answers(calls) { [weak self] call, arguments in
			guard let self, let answer, let scene, !scene.isAsking else { return .usual }
			return answer(call, arguments)
		}
	}
	/// One look; `prepare` may change the scene, whose `atLook` it must not take.
	func look(atLook: ((Scene, Int) -> Void)? = nil, prepare: ((Scene) throws -> Void)? = nil, _ given: @escaping Answer) throws -> (answer: String, looks: Int) {
		let scene = try Scene()
		self.scene = scene
		socket = -1; witness = -1
		scene.isNoting = false
		scene.atLook = { [unowned self, unowned scene] now in
			if now == 28 || now == 29 { socket = scene.sockets.first ?? -1 }
			if now == 29 { witness = scene.sockets.last ?? -1 }
			atLook?(scene, now)
		}
		try prepare?(scene)
		answer = given
		let word = try scene.look()
		answer = nil
		return (word, scene.looks)
	}
	/// Whether this call only looks at the socket: its kind and its closing are asked by the look itself.
	func isLook(_ call: SystemCall, _ asked: [Int]) -> Bool {
		#if os(Linux)
		return call == .getsockopt && (asked[2] == Int(SO_DOMAIN) || asked[2] == Int(SO_TYPE))
		#else
		return false
		#endif
	}
	func finish() throws { answer = nil; try scene?.remove(); scene = nil }
	static func text(_ argument: Int) -> String { UnsafePointer<CChar>(bitPattern: argument).map { String(cString: $0) } ?? "" }
	static func bytes(_ argument: Int) -> UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: argument) }
}
#endif
