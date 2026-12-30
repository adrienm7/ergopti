// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallTreeSystemTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Tree System Tests
// DESCRIPTION:
// The source and the stage of an install when the system answers otherwise, one
// call at a time: every failure stops the step, every difference between two looks
// at a file is seen, and nothing stays open.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallTreeSystemTests: XCTestCase {
	private typealias Tree = OwnedRuntimeInstallTree
	private typealias Scratch = OwnedRuntimeInstallScratch
	private typealias Scene = OwnedRuntimeInstallSystemScene
	private struct NotRemoved: Error {}
	private var parent: URL!
	private var root: URL { parent.appendingPathComponent("Tree") }

	override func setUpWithError() throws {
		parent = try OwnedRuntimeFixtureDirectory.create()
		try FileManager.default.createDirectory(at: root.appendingPathComponent("lib"), withIntermediateDirectories: true)
		try Data("text".utf8).write(to: root.appendingPathComponent("lib/text"))
		try Data("main".utf8).write(to: root.appendingPathComponent("main"))
	}
	override func tearDownWithError() throws { if let parent { try FileManager.default.removeItem(at: parent) } }

	private func tree() throws -> Tree { try Tree(root: root, protected: false) }
	/// A place nothing was copied to yet.
	private func place() -> URL { parent.appendingPathComponent("stage-" + UUID().uuidString) }
	private func stage() throws -> Scratch {
		// A runtime published before would refuse the next one.
		try? FileManager.default.removeItem(at: parent.appendingPathComponent("Runtime"))
		let scratch = try Scratch(destination: place(), protected: false)
		try scratch.directory("lib")
		try scratch.file("lib/text", data: Data("text".utf8), executable: 0)
		return scratch
	}
	/// Every step of the two owners, each on files of its own.
	private func steps() -> [(String, () throws -> Scene.Step)] {
		let checks: [(String, () throws -> Scene.Step)] = [
			("take", { { _ = try self.tree() } }),
			("verify", { let held = try self.tree(); return { try held.verify() } }),
			("anchor", { let held = try self.tree(); return { try held.verifyAnchor() } }),
			("synchronize", { let held = try self.tree(); return { try held.synchronize() } }),
			("lend", { let held = try self.tree(); return { Darwin.close(try held.duplicateRootDescriptor()) } })
		]
		let changes: [(String, () throws -> Scene.Step)] = [
			("copy", { let held = try self.tree(), place = self.place(); return { try held.copy(into: place) } }),
			("begin", { let place = self.place(); return { _ = try Scratch(destination: place, protected: false) } }),
			("folder", { let stage = try self.stage(); return { try stage.directory("other") } }),
			("publish", { let stage = try self.stage(); return { try stage.publishRuntime() } }),
			("retire", { let stage = try self.stage(); return { guard stage.retire() else { throw NotRemoved() } } })
		]
		return checks + changes
	}

	func testEveryFailureOfTheSystemStopsTheStep() throws {
		for (name, prepare) in steps() {
			try AdministratorRoom.run(as: .sameUser) { room in try Scene(room).refusesEveryFailure(name, leaves: ["folder", "retire"].contains(name), prepare) }
		}
	}

	/// A refused tree names the call that failed, and the file it was about.
	func testAFailureNamesItsCall() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let told = try Scene(room).refusesEveryFailure("take") { { _ = try self.tree() } }
			let first = self.root.pathComponents[1]
			let roots = ["root-open-errno-5", "ancestor-stat-errno-5-" + first, "ancestor-open-errno-5-" + first, "root-dup-errno-5", "root-fstat-errno-5"]
			let entries = ["entry-stat-errno-5-lib", "entry-open-errno-5-lib/text", "file-read--1-errno-5-at-0-of-4"]
			for cause in roots + entries { room.check(told.contains("source-" + cause), "\(cause) in \(told)") }
		}
	}

	/// A file that was made stays with its stage, which removes it: only what failed is told.
	func testAFileThatCannotBeMadeWholeIsRefused() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room)
			var met = 0
			for index in 0..<100 {
				let stage = try self.stage(), step: Scene.Step = { try stage.file("other", data: Data("other".utf8), executable: 0o111) }
				let end = scene.run(Scene.fallible, at: index, step) { _, _ in .fails(EIO) }
				guard end.met else { room.equal(end.cause, "accepted", "usual"); break }
				room.check(end.cause != "accepted", "call \(index)")
				met += 1
			}
			room.equal(met, 6, "opened, looked at twice, written, given its rights and kept by the disk")
		}
	}

	func testNumberZeroIsANumberForEveryStep() throws {
		for (name, prepare) in steps() where !["verify", "anchor", "synchronize", "lend", "publish", "retire"].contains(name) {
			try AdministratorRoom.run(as: .sameUser) { room in try Scene(room).takesNumberZero(name, prepare) }
		}
	}

	/// The disk may take or give a part of what is asked, and then nothing any more.
	func testAPartOfAFileIsNotTheFile() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room)
			for (call, part) in [(SystemCall.write, 1), (.write, 0), (.pread, 1), (.pread, 0)] {
				let held = try self.tree(), place = self.place()
				let end = scene.run([call], at: 0, { try held.copy(into: place) }, turn: { _, arguments in
					guard part > 0, let bytes = UnsafeMutableRawPointer(bitPattern: arguments[1]) else { return .gives(0) }
					return .gives(call == .write ? Darwin.write(Int32(arguments[0]), bytes, part) : pread(Int32(arguments[0]), bytes, part, off_t(arguments[3])))
				})
				room.check(end.met, "asked")
				if part == 0 { room.check(end.cause != "accepted", "\(call) nothing"); continue }
				room.equal(end.cause, "accepted", "\(call) a part")
				for name in ["main", "lib/text"] {
					room.equal(try Data(contentsOf: place.appendingPathComponent(name)), try Data(contentsOf: self.root.appendingPathComponent(name)), name)
				}
			}
		}
	}

	/// A number the system refuses to take back is told, then and later.
	func testANumberThatIsNotGivenBackIsTold() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room), held = heldNumbers("entries", of: try self.tree()).count + heldNumbers("ancestors", of: try self.tree()).count
			for index in 0...held {
				let tree = try self.tree()
				var answers: [Bool] = []
				let end = scene.run([.close], at: index, { answers.append(tree.releaseOwnedDescriptors()) }, turn: { _, _ in .fails(EIO) })
				room.equal(end.met, index < held, "each number is given back once")
				answers.append(tree.releaseOwnedDescriptors())
				room.equal(answers, end.met ? [false, false] : [true, true], "number \(index)")
			}
		}
	}

	// =====================================
	// ===== 1.2) What a look may miss =====
	// =====================================

	/// A tree is what was looked at when it was taken. Of the folders above it, only who and what they are counts.
	func testAPinnedTreeSeesEachDifference() throws {
		let above = root.pathComponents.count
		// By name, all but the first; then each one by its number, for its access list alone.
		let named = Array(0..<(above - 1)), numbered = Array((above - 1)..<(2 * above - 1))
		let later = Array(2..<(2 + above)), all = Array(0..<(2 * above + 1))
		for change in OwnedRuntimeLookChange.allCases {
			let owned = [.volume, .number, .kind, .rights, .account, .group].contains(change)
			try AdministratorRoom.run(as: .sameUser) { room in
				let scene = Scene(room), held = try self.tree()
				room.equal(try scene.overlooked(change, "verify") { { try held.verify() } }, owned ? numbered : named + numbered, "\(change)")
				room.equal(try scene.overlooked(change, "anchor") { { try held.verifyAnchor() } }, owned ? later : all, "\(change)")
			}
		}
	}

	/// Between the look by name and the look at the open file, nothing may differ.
	func testATakenTreeIsWhatItsNamesShowed() throws {
		let above = root.pathComponents.count
		for change in [OwnedRuntimeLookChange.volume, .number, .rights, .account, .group] {
			try AdministratorRoom.run(as: .sameUser) { room in
				let scene = Scene(room)
				let list: Scene.Step = {
					for folder in [self.root, self.root.appendingPathComponent("lib")] { _ = try FileManager.default.contentsOfDirectory(atPath: folder.path) }
				}
				// What is made once in a process is made by the first one.
				let listings = [scene.number(of: [.fstat, .stat], in: list), scene.number(of: [.fstat, .stat], in: list)][1]
				let missed = try scene.overlooked(change, "take") { { _ = try self.tree() } }
				room.equal(missed.count, above + listings, "\(change): the folders above at the last check, and the listings")
			}
		}
	}

	/// What a stage created is the very file that has the name, of the kind that was asked for.
	func testAStageHoldsTheVeryFilesItMade() throws {
		let cases: [(OwnedRuntimeLookChange, folder: [Int], file: [Int])] = [
			(.volume, [], []), (.number, [], []), (.kind, [1], [1]), (.links, [0, 1], [1]), (.account, [0, 1], [0, 1])
		]
		for (change, folder, file) in cases {
			try AdministratorRoom.run(as: .sameUser) { room in
				let scene = Scene(room)
				room.equal(try scene.overlooked(change, "folder") { let stage = try self.stage(); return { try stage.directory("other") } }, folder, "\(change)")
				var missed: [Int] = []
				for index in 0..<2 {
					let stage = try self.stage()
					let cause = scene.changing(change, at: index) { try stage.file("other", data: Data("other".utf8), executable: 0) }
					if cause == "accepted" { missed.append(index) }
				}
				room.equal(missed, file, "a file \(change)")
			}
		}
	}

	func testAStageIsPublishedAndRemovedByItsIdentity() throws {
		let above = parent.pathComponents.count, anchor = 2 * above + 1
		// The folder above is checked first; there the looks by number at what lies above it do not count.
		let passing = Array(2..<(2 + above))
		let cases: [(OwnedRuntimeLookChange, publish: [Int], retire: [Int])] = [
			(.volume, [], []), (.number, [], []), (.kind, [0, 1], [0, 2, 4]), (.account, [0, 1], [0, 2, 4]), (.links, [0, 1], [0, 2, 3, 4, 5])
		]
		for (change, publish, retire) in cases {
			try AdministratorRoom.run(as: .sameUser) { room in
				let scene = Scene(room), before = change == .links ? Array(0..<anchor) : passing
				room.equal(try scene.overlooked(change, "publish") { let stage = try self.stage(); return { try stage.publishRuntime() } },
					before + publish.map { $0 + anchor }, "publish \(change)")
				room.equal(try scene.overlooked(change, "retire") {
					let stage = try self.stage()
					return { guard stage.retire() else { throw NotRemoved() } }
				}, before + retire.map { $0 + anchor }, "retire \(change)")
			}
		}
	}
}
#endif
