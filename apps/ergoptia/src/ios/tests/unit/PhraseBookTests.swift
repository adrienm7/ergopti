// apps/ergoptia/src/ios/tests/unit/PhraseBookTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the keyboard keeps of the phrases typed often, and what it never does.
final class PhraseBookTests: XCTestCase {
	private static let thanks = "Merci pour votre message."
	private struct NoKey: Error {}
	private var folder = URL(fileURLWithPath: "")
	private var file: URL { folder.appendingPathComponent("phrases.json") }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	/// Stands for the key of the device, which Linux has not: each byte is turned, and the print holds no letter.
	private static func turned(_ data: Data) -> Data { Data(data.map { $0 ^ 0xA5 }) }

	private func book(_ lock: PhraseBook.Lock? = nil) throws -> PhraseBook {
		let usual = PhraseBook.Lock(print: Self.turned, close: Self.turned) { Self.turned($0) }
		return try PhraseBook(Phrases(json: Data(Fixtures.text("phrases.json").utf8)), lock: lock ?? usual, file: file)
	}

	/// Types it by hand; whether it is then proposed.
	private func type(_ text: String, in book: inout PhraseBook, day: Int = 1, written: [String] = []) throws -> Bool {
		for letter in text { book.strike(String(letter)) }
		return try book.end(text, written: written, day: day)
	}

	private func isWritten(_ text: String) throws -> Bool {
		try String(decoding: Data(contentsOf: file), as: UTF8.self).lowercased().contains(text)
	}

	func testTheFifthTypingProposesAndAnotherKeyboardStillKnows() throws {
		var first = try book()
		for _ in 1...4 { XCTAssertFalse(try type(Self.thanks, in: &first)) }
		XCTAssertFalse(try isWritten("merci"), "no text before the fifth")
		var second = try book()
		XCTAssertTrue(try type(Self.thanks, in: &second), "the count outlives the keyboard")
		XCTAssertFalse(try isWritten("merci"), "nor in clear after")
		XCTAssertEqual(try book().proposed, Self.thanks)
	}

	func testAnAnswerIsForGood() throws {
		var book = try book()
		for _ in 1...5 { _ = try type(Self.thanks, in: &book) }
		try book.answer(day: 1)
		XCTAssertNil(book.proposed)
		XCTAssertNil(try self.book().proposed)
		for _ in 1...9 { XCTAssertFalse(try type(Self.thanks, in: &book)) }
	}

	func testAnotherPhraseWaitsForTheAnswer() throws {
		var book = try book()
		for _ in 1...5 { _ = try type(Self.thanks, in: &book) }
		for _ in 1...9 { XCTAssertFalse(try type("À demain au bureau.", in: &book)) }
		XCTAssertEqual(book.proposed, Self.thanks)
		try book.answer(day: 1)
		XCTAssertTrue(try type("À demain au bureau.", in: &book))
	}

	func testWhatAHotstringWritesOrNoKeyWroteDoesNotCount() throws {
		var book = try book()
		for _ in 1...9 { XCTAssertFalse(try type(Self.thanks, in: &book, written: ["merci pour votre message"])) }
		for _ in 1...9 { XCTAssertFalse(try book.end(Self.thanks, written: [], day: 1)) }
		XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "nothing is even written")
	}

	func testNothingIsKeptOnceForgotten() throws {
		var book = try book()
		for _ in 1...5 { _ = try type(Self.thanks, in: &book) }
		try book.forget()
		XCTAssertNil(book.proposed)
		XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
		for _ in 1...4 { XCTAssertFalse(try type(Self.thanks, in: &book)) }
		XCTAssertTrue(try type(Self.thanks, in: &book), "counted anew")
	}

	func testWithoutAKeyNothingIsWritten() throws {
		var book = try book(PhraseBook.Lock(print: { _ in throw NoKey() }, close: { _ in throw NoKey() }) { _ in nil })
		XCTAssertThrowsError(try type(Self.thanks, in: &book))
		XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
	}

	func testATextThatCannotBeOpenedIsNoLongerProposed() throws {
		var first = try book()
		for _ in 1...5 { _ = try type(Self.thanks, in: &first) }
		let other = try book(PhraseBook.Lock(print: Self.turned, close: Self.turned) { _ in nil })
		XCTAssertNil(other.proposed)
	}

	func testADamagedFileIsSaid() throws {
		try Data("{".utf8).write(to: file)
		XCTAssertThrowsError(try book())
		try PhraseBook.erase(file)
		XCTAssertNil(try book().proposed)
	}
}
