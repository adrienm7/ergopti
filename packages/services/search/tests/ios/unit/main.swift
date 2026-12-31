// packages/services/search/tests/ios/unit/main.swift

import ErgoptiSearch
import Foundation

/// Reads { "entries", "near", "queries" } on its input and writes the answers of each query as JSON, in the form of the
/// shared cases: the test of the package compares them with the other ports.
struct Asked: Decodable {
	struct Entry: Decodable {
		let id, language, title: String
		let description, section: String?
		let synonyms, keywords: [String]?
	}
	let entries: [Entry]
	let near: [String: String]?
	let queries: [String]
}

let asked = try JSONDecoder().decode(Asked.self, from: FileHandle.standardInput.readDataToEndOfFile())
let start = DispatchTime.now().uptimeNanoseconds
let index = SearchIndex(
	asked.entries.map {
		SearchEntry(
			id: $0.id, language: $0.language, title: $0.title, description: $0.description ?? "", section: $0.section ?? "",
			synonyms: $0.synonyms ?? [], keywords: $0.keywords ?? [])
	}, near: Dictionary(uniqueKeysWithValues: (asked.near ?? [:]).map { (Character($0.key), $0.value) }))
let built = DispatchTime.now().uptimeNanoseconds
let answers = asked.queries.map { index.search($0) }
let done = DispatchTime.now().uptimeNanoseconds
let results = answers.map { answer in
	answer.map { hit -> [String: Any] in
		[
			"id": hit.id, "language": hit.language, "score": Int((hit.score * 10000).rounded()), "sure": hit.isSure,
			"reasons": hit.reasons.map { "\($0.word) \($0.kind.rawValue) \($0.field.rawValue)" },
			"title": hit.inTitle.map { [$0.lowerBound, $0.upperBound] },
			"description": hit.inDescription.map { [$0.lowerBound, $0.upperBound] }
		]
	}
}
let times = ["build": Double(built - start) / 1e6, "search": Double(done - built) / 1e6 / Double(max(asked.queries.count, 1))]
FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: ["results": results, "milliseconds": times]))
