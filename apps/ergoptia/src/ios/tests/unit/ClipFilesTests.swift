// apps/ergoptia/src/ios/tests/unit/ClipFilesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The files of the copies: the private ones never in clear, and nothing kept longer or lost sooner than the user asked.
final class ClipFilesTests: XCTestCase {
	private struct NoKey: Error {}
	/// What the vault writes before what it closed.
	private static let seal = Data("sealed:".utf8)

	private static let phone = SystemBackup.Phone(noted: { nil }, note: { _ in }, take: { _, _, _ in })

	private var folder: URL!
	private var files: KeyboardFiles!
	private var clips: ClipFiles!
	private let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
	private var at: Double { now.timeIntervalSinceReferenceDate }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		files = KeyboardFiles(carried: Carried(folder: Fixtures.resources), shared: folder, own: folder, isKeyboard: true, backups: ClipFilesTests.phone) { _, _ in }
		clips = try with { $0.starts(with: ClipFilesTests.seal) ? $0.dropFirst(ClipFilesTests.seal.count) : nil }
	}

	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func with(_ opened: @escaping @Sendable (Data) -> Data?) throws -> ClipFiles {
		try ClipFiles(files, .init(closed: { ClipFilesTests.seal + $0.reversed() }, opened: { opened($0).map { Data($0.reversed()) } }, protection: []))
	}

	private func settings(_ change: (inout Settings) -> Void = { _ in }) throws -> Settings {
		var settings = try Fixtures.settings()
		(settings["clipPictures"], settings["clipSensitive"]) = (.flag(true), .number(-1))
		change(&settings)
		return settings
	}

	private func place(_ name: String) -> URL { folder.appendingPathComponent(name) }
	private func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: place(name).path) }
	private func text(_ name: String) throws -> String { String(decoding: try Data(contentsOf: place(name)), as: UTF8.self) }

	/// A picture as iOS leaves it, among the copies.
	private func picture(_ name: String, isPrivate: Bool = false) throws -> Clips.Picture {
		let picture = Clips.Picture(file: name, type: "public.png", bytes: 100)
		let place = clips.folder(isPrivate: isPrivate).appendingPathComponent(name)
		try Data(count: 100).write(to: place)
		XCTAssertEqual(clips.file(picture), place)
		return picture
	}

	/// A plain text, a private one, and a picture that is private too, the last one first.
	private func write() throws {
		var all = try clips.read(settings(), now: now)
		all.add("recette", now: at - 3)
		all.add("motdepasse", isSensitive: true, now: at - 2)
		all.add(try picture("secret.png", isPrivate: true), isSensitive: true, now: at - 1)
		try clips.save(all)
	}

	func testWhatIsKeptIsReadAgain() throws {
		XCTAssertTrue(try clips.read(settings(), now: now).all.isEmpty)
		try write()
		XCTAssertEqual(try clips.read(settings(), now: now).all.map(\.id), ["secret.png", "motdepasse", "recette"])
		XCTAssertTrue(try text("clips.json").contains("recette"))
		XCTAssertFalse(try text("clips.json").contains("motdepasse"), "never in clear")
		XCTAssertFalse(try text("apart/private.bin").contains("motdepasse"))
	}

	func testTheirWeightIsThatOfTheListsAndOfThePictures() throws {
		try write()
		let lists = try Data(contentsOf: place("clips.json")).count + Data(contentsOf: place("apart/private.bin")).count
		XCTAssertEqual(clips.weight(try clips.read(settings(), now: now)), lists + 100)
	}

	func testWhatLeavesTheListLeavesTheFiles() throws {
		try write()
		var all = try clips.read(settings(), now: now)
		all.clearSensitive()
		try clips.save(all)
		XCTAssertFalse(exists("apart/private.bin"))
		XCTAssertFalse(exists("apart/pictures/secret.png"))
		XCTAssertEqual(try clips.read(settings(), now: now).all.map(\.id), ["recette"])
	}

	/// Without a key nothing private is written, not even in clear.
	func testWithoutAKeyThePrivateOnesAreNotWritten() throws {
		clips = try ClipFiles(files, .init(closed: { _ in throw NoKey() }, opened: { _ in nil }, protection: []))
		XCTAssertThrowsError(try write())
		XCTAssertFalse(exists("apart/private.bin"))
		XCTAssertEqual(try clips.read(settings(), now: now).all.map(\.id), ["recette"])
	}

	func testWhatWasClosedWithALostKeyIsNoDamage() throws {
		try write()
		clips = try with { _ in nil }
		XCTAssertEqual(try clips.read(settings(), now: now).all.map(\.id), ["recette"])
		XCTAssertFalse(exists("apart/private.bin.damaged"))
	}

	/// While the phone is locked iOS opens no private file: what cannot be read is neither gone nor to be removed.
	func testALockedPhoneLosesNoPrivateCopy() throws {
		try XCTSkipIf(getuid() == 0, "root reads anything")
		try write()
		try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: place("apart/private.bin").path)
		var all = try clips.read(settings(), now: now)
		XCTAssertEqual(all.all.map(\.id), ["recette"])
		all.add("liste", now: at)
		try clips.save(all)
		try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: place("apart/private.bin").path)
		XCTAssertEqual(try clips.read(settings(), now: now).all.map(\.id), ["liste", "secret.png", "motdepasse", "recette"])
		// Unlocked since, the list read before is written with those it could not hold.
		all.add("code", isSensitive: true, now: at)
		for _ in 1...2 { try clips.save(all) }
		XCTAssertEqual(try clips.read(settings(), now: now).all.map(\.id).sorted(), ["code", "liste", "motdepasse", "recette", "secret.png"])
		XCTAssertTrue(exists("apart/pictures/secret.png"))
	}

	func testADamagedListIsSetAsideWithItsPictures() throws {
		try write()
		try Data("{".utf8).write(to: place("clips.json"))
		_ = try picture("unknown.png")
		let all = try clips.read(settings(), now: now)
		XCTAssertEqual(all.all.map(\.id), ["secret.png", "motdepasse"])
		try clips.save(all)
		XCTAssertTrue(exists("clips.json.damaged"))
		XCTAssertTrue(exists("pictures/unknown.png"), "the list that is set aside may name it")
		clips.forgetDamaged(nil)
		XCTAssertTrue(exists("clips.json.damaged"), "copies that stay for ever")
		clips.forgetDamaged(Date() + 60)
		XCTAssertFalse(exists("clips.json.damaged"))
		try clips.save(all)
		XCTAssertFalse(exists("pictures/unknown.png"))
	}

	func testWhatTheUserAskedToForgetIsGone() throws {
		try write()
		let asked = try settings { $0.forgottenCopies = Date() + 60 }
		_ = try clips.read(asked, now: now)
		XCTAssertFalse(exists("apart/private.bin"))
	}

	/// A damaged list that cannot be removed: the keyboard goes on, and says it.
	func testADamagedListThatStaysIsTold() throws {
		try XCTSkipIf(getuid() == 0, "root removes anything")
		final class Log: @unchecked Sendable { var lines: [String] = [] }
		let log = Log()
		files = KeyboardFiles(carried: Carried(folder: Fixtures.resources), shared: folder, own: folder, isKeyboard: true, backups: ClipFilesTests.phone) { what, _ in log.lines.append(what) }
		clips = try with { $0 }
		try Data("{".utf8).write(to: place("clips.json.damaged"))
		try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
		defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
		clips.forgetDamaged(Date() + 60)
		XCTAssertEqual(log.lines, ["a damaged clips.json is not forgotten"])
	}
}
