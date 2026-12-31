// apps/ergoptia/src/ios/tests/unit/ExchangeTests.swift

import Foundation
import XCTest

@testable import ErgoptiHotstrings
@testable import KeyboardCore

/// The personal hotstrings of a computer, read and written as Android and the computers do.
final class ExchangeTests: XCTestCase {
	private struct Cases: Decodable {
		struct Merging: Decodable {
			let id: String
			let mine, theirs, result: [Exchange.Entry]
			let added, same: Int
			let asked, answers: [String]
		}
		struct Change: Decodable {
			let id, trigger, output: String
			let from: Exchange.Entry?
			let final: Bool
			let to: Exchange.Entry?
		}
		struct Left: Decodable { let name, why: String }
		struct Addition: Decodable {
			let id, text: String
			let entry: Exchange.Entry
			let file: String?
			let taken, damaged: Bool?
		}
		struct Vector: Decodable {
			let id, text: String
			let damaged: Bool?
			let entries: [Exchange.Entry]?
			let left: [Left]?
		}
		struct Written: Decodable {
			let entries: [Exchange.Entry]
			let file: String
		}
		let vectors: [Vector]
		let written: Written
		let merges: [Merging]
		let changes: [Change]
		let adds: [Addition]
	}

	private struct Reader: Decodable {
		struct Section: Decodable { let name, output: String }
		struct Expected: Decodable {
			let committed: Bool
			let sections: [Section]?
			let first_section: String?
			let source_entries: Int?
		}
		struct Vector: Decodable {
			let id, text: String
			let expect: Expected
		}
		let vectors: [Vector]
	}

	private let outputs = Exchange.outputs

	private func read<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
		try JSONDecoder().decode(type, from: Fixtures.sharedCases(name))
	}

	private func cases() throws -> Cases { try read(Cases.self, "phone_exchange.cases.json") }

	func testEverySharedCase() throws {
		let vectors = try cases().vectors
		XCTAssertGreaterThan(vectors.count, 19)
		for vector in vectors {
			let read = try? Exchange(vector.text, usual: 50, most: 100, outputs: outputs)
			XCTAssertEqual(read == nil, vector.damaged == true, vector.id)
			XCTAssertEqual(read?.entries ?? [], vector.entries ?? [], vector.id)
			XCTAssertEqual((read?.left ?? []).map { [$0.name, $0.why.rawValue] }, (vector.left ?? []).map { [$0.name, $0.why] }, vector.id)
		}
	}

	/// One line more, and every other sign of the file stays.
	func testOneMoreInTheFileOfAComputer() throws {
		let adds = try cases().adds
		XCTAssertGreaterThan(adds.count, 19)
		for add in adds {
			func file() throws -> String? {
				try Exchange.add(add.entry, to: add.text, header: Tuning.Exchange.header, most: Tuning.Exchange.mostPriority)
			}
			if add.damaged == true {
				XCTAssertThrowsError(try file(), add.id) { XCTAssertTrue($0 is PersonalFile.Damaged, add.id) }
				continue
			}
			let given = try file()
			XCTAssertEqual(given == nil, add.taken == true, add.id)
			// Compared by their code: Swift would take a pair of ends of line for another spelling.
			XCTAssertEqual(given.map { Array($0.utf8) }, add.file.map { Array($0.utf8) }, add.id)
			guard let given else { continue }
			let read = try Exchange(given, usual: 50, most: 100, outputs: outputs)
			XCTAssertTrue(read.entries.contains(add.entry), add.id)
		}
	}

	func testEachReasonIsSaid() throws {
		let file = """
			[[mine]]
			"m" = { action = "media_next" }
			"k" = { output = "(){Left}" }
			"t" = { output = "{date}", template = true }
			"o" = { output = "O", enabled = false }
			"e" = { output = "" }
			nothing here
			"a" = { output = "A" }
			[[more]]
			"a" = { output = "B" }
			"""
		let read = try Exchange(file: Array(file.utf8))
		XCTAssertEqual(Set(read.left.map(\.why)), Set(Exchange.Why.allCases))
		XCTAssertEqual(
			read.left.map(\.said),
			[
				"m : lance une action de l’ordinateur", "k : appuie sur une touche que le téléphone n’a pas",
				"t : son texte se calcule pendant la frappe", "o : désactivée sur l’ordinateur", "e : sans texte",
				"a : une autre du fichier a la même abréviation", "Ligne 7 : illisible",
			])
		XCTAssertTrue(Exchange.file(read.entries).contains("[[telephone]]\n\"a\" = "))
	}

	func testAFileOfThePhoneComesBackWhole() throws {
		let written = try cases().written
		let file = Exchange.file(written.entries)
		XCTAssertEqual(file, written.file)
		let read = try Exchange(file, usual: 50, most: 100, outputs: outputs)
		XCTAssertEqual(read.entries, written.entries)
		XCTAssertEqual(read.left, [])
	}

	func testWhatBothHaveIsAsked() throws {
		let merges = try cases().merges
		XCTAssertGreaterThan(merges.count, 7)
		for one in merges {
			let merge = Merge(one.mine, one.theirs)
			XCTAssertEqual(merge.added.count, one.added, one.id)
			XCTAssertEqual(merge.same, one.same, one.id)
			XCTAssertEqual(merge.asked.map(\.theirs.trigger), one.asked, one.id)
			XCTAssertEqual(merge.result(one.answers.compactMap(Merge.Choice.init)), one.result, one.id)
		}
	}

	func testWhatTheEditorKeeps() throws {
		let changes = try cases().changes
		XCTAssertGreaterThan(changes.count, 10)
		for one in changes {
			let before = one.from ?? .init(trigger: "", output: "")
			let after = before.changed(trigger: one.trigger, output: one.output, isFinal: one.final)
			XCTAssertEqual(after, one.to, one.id)
			if let after { XCTAssertEqual(after.isFinal, one.final, one.id) }
		}
	}

	/// The files the computers refuse are refused here, and the others hold the same.
	func testTheFilesOfTheReaderOfTheComputers() throws {
		let vectors = try read(Reader.self, "../toml/hotstring_reader_vectors.json").vectors
		XCTAssertGreaterThan(vectors.count, 59)
		for vector in vectors {
			let expected = vector.expect
			let file = try? PersonalFile(vector.text, usual: 50, most: 100)
			XCTAssertEqual(file != nil, expected.committed, vector.id)
			guard let file else { continue }
			if let count = expected.source_entries { XCTAssertEqual(file.rows.count, count, vector.id) }
			if let first = expected.first_section { XCTAssertEqual(file.sections.first, first, vector.id) }
			for section in expected.sections ?? [] {
				XCTAssertTrue(file.sections.contains(section.name), vector.id)
				XCTAssertTrue(file.rows.contains { $0.output == section.output }, vector.id)
			}
		}
	}
}
