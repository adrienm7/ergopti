// apps/ergoptia/src/ios/tests/unit/SharedGroupTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class SharedGroupTests: XCTestCase {
	private static let declared = "group.org.example.clavier"
	private static let renamed = "group.org.example.clavier.ABCDE12345"

	/// A profile as Apple gives it: a property list between the bytes of its signature.
	private func profile(_ entitlements: String) -> Data {
		let list = """
			<?xml version="1.0" encoding="UTF-8"?>
			<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
			<plist version="1.0"><dict><key>Name</key><string>Free</string>\(entitlements)</dict></plist>
			"""
		return Data([0x30, 0x82, 0xFF, 0x00]) + Data(list.utf8) + Data([0xA0, 0x82, 0x00, 0xFE])
	}

	private func entitlements(_ groups: [String]) -> String {
		let all = groups.map { "<string>\($0)</string>" }.joined()
		return "<key>Entitlements</key><dict><key>com.apple.security.application-groups</key><array>\(all)</array></dict>"
	}

	func testAnAppNobodyRenamedKeepsItsGroup() {
		XCTAssertEqual(SharedGroup.names(declared: Self.declared, others: []), [Self.declared])
		XCTAssertEqual(SharedGroup.names(declared: Self.declared, others: [Self.declared]), [Self.declared])
	}

	func testTheGroupWithTheTeamIsFound() {
		XCTAssertEqual(SharedGroup.names(declared: Self.declared, others: [Self.renamed]), [Self.declared, Self.renamed])
		for other in ["group.ABCDE12345.org.example.clavier", "group.org.example.Clavier.ABCDE12345"] {
			XCTAssertEqual(SharedGroup.names(declared: Self.declared, others: [other]), [Self.declared, other])
		}
	}

	func testTheGroupOfOtherApplicationsIsNeverUsed() {
		XCTAssertEqual(SharedGroup.names(declared: Self.declared, others: ["group.org.other.ABCDE12345", "group.shared"]), [Self.declared])
	}

	func testTheAppAndTheKeyboardAgreeWhateverTheOrder() {
		let longer = "group.org.example.clavier.ZZZZZ12345.more"
		let names = SharedGroup.names(declared: Self.declared, others: [longer, Self.renamed, longer])
		XCTAssertEqual(names, [Self.declared, Self.renamed, longer])
		XCTAssertEqual(names, SharedGroup.names(declared: Self.declared, others: [Self.renamed, longer]))
	}

	func testTheGroupsOfAProfileAreRead() throws {
		XCTAssertEqual(try SharedGroup.groups(profile: profile(entitlements([Self.renamed, "group.other"]))), [Self.renamed, "group.other"])
		// A slice of a larger file does not start at zero.
		let whole = Data([1, 2, 3]) + profile(entitlements([Self.renamed]))
		XCTAssertEqual(try SharedGroup.groups(profile: whole.dropFirst(3)), [Self.renamed])
	}

	func testAProfileWithoutGroupsHasNone() throws {
		XCTAssertEqual(try SharedGroup.groups(profile: profile("<key>Entitlements</key><dict/>")), [])
	}

	func testABrokenProfileIsRefused() {
		let whole = profile(entitlements([Self.renamed]))
		for broken in [Data(), Data("no list".utf8), whole.prefix(200), profile(""), profile("<key>Entitlements</key>")] {
			XCTAssertThrowsError(try SharedGroup.groups(profile: broken))
		}
	}
}
