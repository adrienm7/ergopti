// apps/ergoptia/src/ios/tests/unit/AppPagesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The rules between the application and a page of the computers: the cases of AppPageTest.java.
final class AppPagesTests: XCTestCase {
	private struct Cases: Decodable {
		struct File: Decodable {
			let page: String
			let asks: String
			let file: String?
			let mime: String?
		}

		struct Language: Decodable {
			let phone: String
			let page: String
		}

		struct Message: Decodable {
			let text: String
			let `do`: String?
		}

		let files: [File]
		let languages: [Language]
		let messages: [Message]
	}

	private func pages() throws -> AppPages { try AppPages(json: Data(Fixtures.text("app_pages.json").utf8)) }

	private func cases() throws -> Cases { try JSONDecoder().decode(Cases.self, from: Fixtures.cases("app_pages_vectors.json")) }

	func testAPageGetsItsFilesAlone() throws {
		let pages = try pages()
		for each in try cases().files {
			let file = pages.file(each.page, AppPages.origin + each.asks)
			XCTAssertEqual(file, each.file, each.asks)
			XCTAssertEqual(file.flatMap(pages.mime), each.mime, each.asks)
		}
		XCTAssertNil(pages.file("lab", "https://example.org/lab/index.html"))
		XCTAssertNil(pages.file("lab", "file:///lab/index.html"))
	}

	func testAPageSpeaksTheLanguageOfThePhone() throws {
		let pages = try pages()
		for each in try cases().languages { XCTAssertEqual(pages.language(each.phone), each.page) }
		XCTAssertEqual(pages.language(nil), "en")
		XCTAssertEqual(pages.address("lab", language: "fr").absoluteString, AppPages.origin + "lab/index.html?lang=fr")
	}

	func testOnlyAMessageOfThisVersionIsHeard() throws {
		let pages = try pages()
		for each in try cases().messages { XCTAssertEqual(pages.message(each.text)?.name, each.do, each.text) }
		XCTAssertNil(pages.message(#"{"v":1,"do":"ready"}"# + String(repeating: " ", count: 12_000_000)))
	}

	func testTheApplicationSpeaksAsThePageHears() throws {
		let pages = try pages()
		let message = try XCTUnwrap(pages.message(pages.say("open", ["name": "é"])))
		XCTAssertEqual(message.name, "open")
		XCTAssertEqual(try message.values()["name"] as? String, "é")
		XCTAssertEqual(try message.read([String: Whatever].self).count, 3)
		XCTAssertGreaterThan(pages.wait, 1)
		XCTAssertGreaterThan(pages.trial, 1)
	}

	/// Every page the application carries opens with what its policy lets in.
	func testThePagesAreCarried() throws {
		let page = try Fixtures.text("pages/layout/index.html")
		XCTAssertTrue(page.contains("page.js"))
		XCTAssertFalse(try Fixtures.text("pages/layout/texts/fr.json").isEmpty)
	}

	private struct Whatever: Decodable { init(from decoder: any Decoder) {} }
}
