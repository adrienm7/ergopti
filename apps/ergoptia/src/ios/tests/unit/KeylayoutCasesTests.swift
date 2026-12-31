// apps/ergoptia/src/ios/tests/unit/KeylayoutCasesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The .keylayout files that every phone reads alike, or refuses (keylayout_vectors.json, which says how a case reads).
final class KeylayoutCasesTests: XCTestCase {
	private struct Cases: Decodable {
		struct Case: Decodable {
			let name: String
			let parts: [String: String]
			let rows: [String: [String?]?]?
			let dead: [String: [String: String]?]?
			let title: String?
			let refused: Bool?
		}
		let template: String
		let parts: [String: String]
		let cases: [Case]
	}

	func testEveryFile() throws {
		let all = try JSONDecoder().decode(
			Cases.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/keylayout_vectors.json")))
		XCTAssertGreaterThan(all.cases.count, 30)
		for item in all.cases {
			let parts = all.parts.merging(item.parts) { $1 }
			var file = all.template
			while let part = parts.first(where: { file.contains("{\($0.key)}") }) {
				file = file.replacingOccurrences(of: "{\(part.key)}", with: part.value)
			}
			if item.refused == true {
				XCTAssertThrowsError(try LayoutFile.read(Data(file.utf8)), item.name)
				continue
			}
			do {
				let json = try LayoutFile.read(Data(file.utf8)).json
				let layout = try Layout(id: "x", json: json)
				if let title = item.title { XCTAssertEqual(layout.name, title, item.name) }
				for (key, values) in item.rows ?? [:] { XCTAssertEqual(layout.rows[key], values, "\(item.name): \(key)") }
				for (state, made) in item.dead ?? [:] {
					let dead = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])["dead"] as? [String: [String: String]]
					XCTAssertEqual(dead?[state], made, "\(item.name): \(state)")
				}
			} catch { XCTFail("\(item.name): \(error)") }
		}
	}
	// ======= The form every reader gives =======

	private struct Forms: Decodable {
		struct Vector: Decodable {
			let name, keylayout: String
			let error: Bool?
			let canonical: Form?
		}
		struct Form: Decodable, Equatable {
			struct Select: Decodable, Equatable { let index: Int, modifiers: [Held] }
			struct Held: Decodable, Equatable { let required, optional: [String] }
			struct Group: Decodable, Equatable { let id: String, key_maps: [Map] }
			struct Map: Decodable, Equatable { let index: Int, base: Base?, keys: [Key] }
			struct Base: Decodable, Equatable { let set: String, index: Int }
			struct Key: Decodable, Equatable { let code: Int, output, action: String? }
			struct Action: Decodable, Equatable { let id: String, whens: [When] }
			struct When: Decodable, Equatable { let state: String, output, next: String? }
			let name, map_set: String
			let default_index: Int
			let selects: [Select]
			let key_map_sets: [Group]
			let actions: [Action]
			let terminators: [When]

			/// Only the order of the maps and of the actions changes what is typed: the others are read by their name.
			var sorted: Form {
				let groups = key_map_sets.map { group in
					Group(id: group.id, key_maps: group.key_maps.sorted { $0.index < $1.index }.map {
						Map(index: $0.index, base: $0.base, keys: $0.keys.sorted { $0.code < $1.code })
					})
				}
				return Form(
					name: name, map_set: map_set, default_index: default_index, selects: selects, key_map_sets: groups.sorted { $0.id < $1.id },
					actions: actions.map { Action(id: $0.id, whens: $0.whens.sorted { $0.state < $1.state }) },
					terminators: terminators.sorted { $0.state < $1.state })
			}
		}
		let vectors: [Vector]
	}

	private static func form(_ file: MacLayout) -> Forms.Form {
		Forms.Form(
			name: file.name, map_set: file.mapSet, default_index: file.defaultIndex,
			selects: file.selects.map {
				.init(index: $0.index, modifiers: $0.modifiers.map { .init(required: $0.required.sorted(), optional: $0.optional.sorted()) })
			},
			key_map_sets: file.sets.map { id, maps in
				.init(id: id, key_maps: maps.map { index, map in
					.init(index: index, base: map.base.map { .init(set: $0.set, index: $0.index) },
						keys: map.keys.map { .init(code: $0.key, output: $0.value.output, action: $0.value.action) })
				})
			},
			actions: file.order.map { id in
				.init(id: id, whens: file.actions[id]!.whens.map { .init(state: $0.key, output: $0.value.output, next: $0.value.next) })
			},
			terminators: file.terminators.map { .init(state: $0.key, output: $0.value, next: nil) }).sorted
	}

	func testTheFormIsThatOfEveryReader() throws {
		let vectors = try JSONDecoder().decode(
			Forms.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/edge_cases.json"))).vectors
		XCTAssertGreaterThan(vectors.count, 10)
		for vector in vectors {
			if vector.error == true {
				XCTAssertThrowsError(try MacLayout(vector.keylayout), vector.name) { XCTAssertTrue($0 is KeyboardDataError, "\($0)") }
			} else {
				XCTAssertEqual(try KeylayoutCasesTests.form(MacLayout(vector.keylayout)), vector.canonical?.sorted, vector.name)
			}
		}
	}
}
