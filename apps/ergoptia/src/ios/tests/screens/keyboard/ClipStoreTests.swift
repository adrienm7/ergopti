// apps/ergoptia/src/ios/tests/screens/keyboard/ClipStoreTests.swift

import KeyboardCore
import UIKit
import XCTest

/// What the keyboard takes from the copies of iOS and gives back to them, and how it closes the private ones.
@MainActor
final class ClipStoreTests: XCTestCase {
	private static let png = "public.png"
	private static let patience = 10.0

	private let board = UIPasteboard.general

	/// What iOS gave, with what is told of each copy.
	@MainActor
	private final class Taken {
		var copies: [(copy: ClipStore.Copy, isSensitive: Bool)] = []
		var texts: [String] { copies.compactMap { if case .text(let text) = $0.copy { return text } else { return nil } } }
		var pictures: [Clips.Picture] { copies.compactMap { if case .picture(let picture) = $0.copy { return picture } else { return nil } } }
	}

	private func photo() -> Data {
		UIGraphicsImageRenderer(size: CGSize(width: 400, height: 100)).pngData { context in
			UIColor.blue.setFill()
			context.fill(CGRect(x: 0, y: 0, width: 400, height: 100))
		}
	}

	func testReadsATextOnce() {
		board.string = "bonjour"
		XCTAssertTrue(ClipStore.isNew)
		let taken = Taken()
		ClipStore.take(keepsPictures: true) { taken.copies.append(($0, $1)) }
		XCTAssertEqual(taken.texts, ["bonjour"])
		XCTAssertEqual(taken.copies.map(\.isSensitive), [false])
		XCTAssertFalse(ClipStore.isNew, "iOS tells the user of each reading: a copy is read once")
	}

	func testATextOfAManagerOfPasswordsIsPrivate() {
		for mark in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] {
			board.setItems([["public.utf8-plain-text": "secret", mark: Data()]])
			let taken = Taken()
			ClipStore.take(keepsPictures: true) { taken.copies.append(($0, $1)) }
			XCTAssertEqual(taken.copies.map(\.isSensitive), [true], mark)
		}
	}

	func testKeepsAPictureInAFile() throws {
		let photo = photo()
		board.setData(photo, forPasteboardType: Self.png)
		let came = expectation(description: "the picture came")
		let taken = Taken()
		ClipStore.take(keepsPictures: true) {
			taken.copies.append(($0, $1))
			came.fulfill()
		}
		wait(for: [came], timeout: Self.patience)
		let picture = try XCTUnwrap(taken.pictures.first)
		let file = ClipStore.files.file(picture)
		addTeardownBlock { try? FileManager.default.removeItem(at: file) }
		XCTAssertEqual(picture.type, Self.png)
		XCTAssertEqual(try Data(contentsOf: file), photo)
		XCTAssertEqual(picture.bytes, photo.count)
		// Given back, it is not read again as a new copy.
		board.string = "autre"
		try ClipStore.copy(picture)
		XCTAssertEqual(board.data(forPasteboardType: Self.png), photo)
		XCTAssertFalse(ClipStore.isNew)
		let small = try XCTUnwrap(ClipStore.small(picture, side: 40))
		XCTAssertEqual(small.size, CGSize(width: 40, height: 10))
	}

	func testLeavesAPictureTheUserDoesNotKeep() {
		board.setData(photo(), forPasteboardType: Self.png)
		let came = expectation(description: "nothing comes")
		came.isInverted = true
		ClipStore.take(keepsPictures: false) { _, _ in came.fulfill() }
		wait(for: [came], timeout: 1)
		XCTAssertFalse(ClipStore.isNew)
	}

	func testAPictureThatIsGoneShowsNothing() {
		let lost = Clips.Picture(file: "lost.png", type: Self.png, bytes: 1)
		XCTAssertNil(ClipStore.small(lost, side: 40))
		XCTAssertThrowsError(try ClipStore.copy(lost))
	}

	func testClosesThePrivateCopiesWithTheKeyOfTheDevice() throws {
		let told = Data("mot de passe".utf8)
		let closed = try Vault.closed(told)
		XCTAssertNil(closed.range(of: told))
		XCTAssertEqual(Vault.opened(closed), told)
		var broken = closed
		broken[broken.count - 1] ^= 1
		XCTAssertNil(Vault.opened(broken), "what another key closed, or what was changed, opens no more")
		XCTAssertNil(Vault.opened(Data([1, 2, 3])))
	}
}
