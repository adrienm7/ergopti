// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ShortcutCatalogueTests.swift

// ==============================================================================
// MODULE: Shortcut Catalogue Tests
// DESCRIPTION:
// The list of the user's shortcuts is given whole or not at all: each property
// of each one is broken alone, the catalogue changes while it is read, and the
// answer says why nothing is listed.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class ShortcutCatalogueTests: XCTestCase {
	private typealias Shortcut = [String: Any]
	private var shortcuts: [Shortcut] = [], failure: String?
	/// Runs before each question, with what is asked.
	private var asked: [String] = [], before: (String) -> Void = { _ in }

	private static func identifier(_ index: Int) -> String { String(format: "%08X-1111-2222-3333-444444444444", index) }
	private static func shortcut(_ index: Int) -> Shortcut { ["id": identifier(index), "name": "Name \(index)", "acceptsInput": index % 2 == 1] }
	private func fill(_ count: Int) { shortcuts = (0..<count).map(Self.shortcut); failure = nil; asked = []; before = { _ in } }
	private func ask(_ question: String) { before(question); asked.append(question) }
	private var catalogue: ShortcutCatalogue {
		ShortcutCatalogue(count: { self.ask("count"); return self.shortcuts.count }, element: { self.ask("\($0)"); return self.shortcuts[$0] },
			elementWithID: { id in self.ask(id); return self.shortcuts.first { $0["id"] as? String == id } },
			property: { ($0 as? Shortcut)?[$1] }, failure: { self.failure })
	}
	private func discover() -> [String: Any] { catalogue.answer(operation: "discover", nonce: 19, identifier: nil) }
	private func revalidate(_ identifier: String?) -> [String: Any] { catalogue.answer(operation: "revalidate", nonce: 20, identifier: identifier) }
	private func assertRefused(_ packet: [String: Any], _ reason: String, _ operation: String = "discover", _ name: String = "", line: UInt = #line) {
		let expected: [String: Any] = ["version": 1, "operation": operation, "nonce": operation == "discover" ? 19 : 20, "status": "refused", "reason": reason]
		XCTAssertEqual(packet as NSDictionary, expected as NSDictionary, name, line: line)
	}

	func testTheWholeCatalogueIsListedInItsOrder() {
		for count in [0, 1, 64] {
			fill(count)
			let rows = (0..<count).map { ["id": Self.identifier($0), "name": "Name \($0)", "accepts_input": $0 % 2 == 1] as [String: Any] }
			let expected: [String: Any] = ["version": 1, "operation": "discover", "nonce": 19, "status": "observed", "rows": rows, "truncated": false]
			XCTAssertEqual(discover() as NSDictionary, expected as NSDictionary, "\(count)")
		}
	}
	func testALongCatalogueIsCutAndSaysSo() {
		for count in [65, 256] {
			fill(count)
			let packet = discover()
			XCTAssertEqual((packet["rows"] as? [Any])?.count, 64, "\(count)")
			XCTAssertEqual(packet["truncated"] as? Bool, true, "\(count)")
			XCTAssertEqual(asked.count, 66, "nothing beyond the list is read")
		}
		fill(257)
		assertRefused(discover(), "catalogue_limit")
		XCTAssertEqual(asked, ["count"])
	}

	private let breaks: [(String, String, Any?)] = [
		("no identifier", "id", nil), ("an identifier that is not one", "id", "x"), ("a longer identifier", "id", identifier(0) + "0"), ("a number as identifier", "id", 1),
		("no name", "name", nil), ("a name cut by a zero", "name", "a\0b"), ("a name too long", "name", String(repeating: "n", count: 4097)), ("a number as name", "name", 1),
		("no word on its input", "acceptsInput", nil), ("a number on its input", "acceptsInput", 1), ("text on its input", "acceptsInput", "true"),
	]
	func testOneShortcutThatIsNotWholeRefusesTheList() {
		for (name, key, value) in breaks {
			fill(3)
			shortcuts[1][key] = value
			assertRefused(discover(), "native_refused", "discover", name)
			XCTAssertEqual(asked, ["count", "0", "1"], name)
		}
		fill(3)
		shortcuts[2] = shortcuts[0]
		assertRefused(discover(), "native_refused", "discover", "the same shortcut twice")
		fill(1)
		shortcuts[0]["name"] = String(repeating: "n", count: 4096)
		XCTAssertEqual(discover()["status"] as? String, "observed")
	}

	func testARefusalOfTheTargetIsTheReasonGiven() {
		for question in ["count", "0", "1"] {
			fill(2)
			before = { if $0 == question { self.failure = "automation_permission_refused" } }
			assertRefused(discover(), "automation_permission_refused", "discover", question)
		}
		fill(2)
		before = { if $0 == "count", self.asked.count == 3 { self.failure = "automation_permission_refused" } }
		assertRefused(discover(), "automation_permission_refused", "discover", "at the last count")
		fill(2)
		failure = "automation_permission_refused"
		assertRefused(revalidate(Self.identifier(1)), "automation_permission_refused", "revalidate")
	}
	func testACatalogueThatChangesWhileItIsReadIsNotListed() {
		fill(2)
		before = { if $0 == "1" { self.shortcuts.append(Self.shortcut(2)) } }
		assertRefused(discover(), "native_refused")
	}

	func testOneShortcutIsReadTwiceAndMustNotChange() {
		fill(3)
		let expected: [String: Any] = ["version": 1, "operation": "revalidate", "nonce": 20, "status": "observed", "truncated": false,
			"rows": [["id": Self.identifier(1), "name": "Name 1", "accepts_input": true]]]
		XCTAssertEqual(revalidate(Self.identifier(1)) as NSDictionary, expected as NSDictionary)
		XCTAssertEqual(asked, [Self.identifier(1), Self.identifier(1)])
		assertRefused(revalidate(Self.identifier(7)), "missing", "revalidate")
		assertRefused(revalidate(nil), "missing", "revalidate")
		for (name, key, value) in breaks where key != "id" {
			fill(3)
			shortcuts[1][key] = value
			assertRefused(revalidate(Self.identifier(1)), "missing", "revalidate", name)
		}
		for (name, change) in [("renamed", { self.shortcuts[1]["name"] = "other" }), ("removed", { self.shortcuts.removeAll() })] {
			fill(3)
			before = { _ in if self.asked.count == 1 { change() } }
			assertRefused(revalidate(Self.identifier(1)), "missing", "revalidate", name)
		}
		// A target that answers with another shortcut than the one asked for.
		fill(3)
		var other = catalogue
		other.elementWithID = { _ in self.shortcuts[2] }
		assertRefused(other.answer(operation: "revalidate", nonce: 20, identifier: Self.identifier(1)), "missing", "revalidate")
	}

	func testAnAnswerTooLongIsReplacedByARefusal() throws {
		let packet: [String: Any] = ["name": "é"]
		let bytes = try JSONSerialization.data(withJSONObject: packet)
		func bounded(_ packet: [String: Any], _ maximum: Int) throws -> [String: Any]? {
			try JSONSerialization.jsonObject(with: ShortcutCatalogue.bounded(packet, maximum: maximum, operation: "discover", nonce: 19)) as? [String: Any]
		}
		XCTAssertEqual(try bounded(packet, bytes.count) as NSDictionary?, packet as NSDictionary)
		assertRefused(try XCTUnwrap(bounded(packet, bytes.count - 1)), "native_refused")
	}
	func testOnlyARefusedPermissionIsSaidToBeOne() {
		for status: OSStatus in [-1743, -1744] { XCTAssertEqual(ShortcutCatalogue.refusalReason(permission: status), "automation_permission_refused") }
		for status: OSStatus in [-1742, -1745, -600, 1743, 1] { XCTAssertEqual(ShortcutCatalogue.refusalReason(permission: status), "native_refused") }
	}
}
