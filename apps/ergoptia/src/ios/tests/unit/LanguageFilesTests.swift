// apps/ergoptia/src/ios/tests/unit/LanguageFilesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The cases both phone keyboards answer: what a catalog is worth, and what follows from it. Their reference is
/// language-file-keeper.cjs, and Android replays them in FileCatalogTest.
final class LanguageFilesTests: XCTestCase {
	private struct Cases: Decodable {
		struct Catalog: Decodable {
			let id: String
			let text: String
			let known: Int
			let verdict: String
			let sequence: Int?
			let padTo: Int?
		}

		/// The languages of a case: the same for every kind, or some for each.
		enum Languages: Decodable {
			case every([String])
			case each([String: [String]])

			init(from decoder: Decoder) throws {
				let box = try decoder.singleValueContainer()
				self = try (try? box.decode([String].self)).map(Languages.every) ?? .each(box.decode([String: [String]].self))
			}

			func wanted(_ policy: FilePolicy) -> [String] {
				switch self {
				case .every(let all): FileKeeper.wanted(policy, Dictionary(uniqueKeysWithValues: policy.kinds.map { ($0.id, all) }))
				case .each(let some): FileKeeper.wanted(policy, some)
				}
			}
		}

		struct Plan: Decodable {
			let id: String
			let languages: Languages
			let held: [String]
			let take: [String]
			let fetch: [String]
			let remove: [String]
			let serve: [String: String]
			let lacks: [String: String]
		}

		struct Look: Decodable {
			let id: String
			let now: Int
			let looked: Int?
			let tried: Int?
			let failures: Int
			let automatic: Bool
			let held: Bool
			let wait: Int?
		}

		struct Network: Decodable {
			let id: String?
			let asked: Bool
			let saving: Bool
			let metered: Bool
			let serves: Bool?
			let may: Bool?

			var there: FileKeeper.Network { .init(isAsked: asked, isSaving: saving, isMetered: metered) }
		}

		struct Step: Decodable {
			let answer: String
			let begin: String?
			let network: Network?
			let end: String?
			let fails: String?
			let choose: Languages?
			let restart: Bool?
			let install: String?
			let inside: [String]?
			let held: [String]?
			let missing: [String]?
		}

		struct Story: Decodable {
			let id: String
			let languages: Languages
			let steps: [Step]
		}

		let publicKey: String
		let catalogs: [Catalog]
		let plans: [Plan]
		let looks: [Look]
		let networks: [Network]
		let stories: [Story]
	}

	private let checks = TestChecks()

	private func file() throws -> Data { try Data(contentsOf: Fixtures.out.appendingPathComponent("cases/language_files.cases.json")) }

	private func cases() throws -> Cases {
		let decoder = JSONDecoder()
		decoder.keyDecodingStrategy = .convertFromSnakeCase
		return try decoder.decode(Cases.self, from: file())
	}

	private func policy(_ key: String? = nil) throws -> FilePolicy {
		var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(Fixtures.text("language_files.json").utf8)) as? [String: Any])
		if let key { json["key"] = key }
		return try FilePolicy(json: JSONSerialization.data(withJSONObject: json))
	}

	func testWhatACatalogIsWorth() throws {
		let cases = try cases()
		let policy = try policy(cases.publicKey)
		XCTAssertGreaterThan(cases.catalogs.count, 35)
		for one in cases.catalogs {
			var text = Data(one.text.utf8)
			if let size = one.padTo { text += Data(repeating: UInt8(ascii: " "), count: max(0, size - text.count)) }
			let opened = FileCatalog.open(text, policy: policy, checks: checks, known: one.known)
			XCTAssertEqual(opened.verdict.rawValue, one.verdict, one.id)
			XCTAssertEqual(opened.catalog?.sequence, one.sequence, one.id)
		}
	}

	/// The application accepts the key of the updates alone.
	func testAnotherKeySignsNothing() throws {
		let first = try XCTUnwrap(cases().catalogs.first)
		XCTAssertEqual(FileCatalog.open(Data(first.text.utf8), policy: try policy(), checks: checks, known: 0).verdict, .unsigned)
	}

	/// The entries of a case, which come without a signature.
	private func entries(_ files: Any, _ sequence: Any, _ policy: FilePolicy) throws -> FileCatalog {
		let list: [String: Any] = ["sequence": sequence, "published": "2026-12-29T20:00:00Z", "files": files]
		return try FileCatalog(json: JSONSerialization.data(withJSONObject: list), policy: policy)
	}

	func testWhatToDoWithTheFiles() throws {
		let policy = try policy()
		let raw = try XCTUnwrap((JSONSerialization.jsonObject(with: file()) as? [String: Any])?["plans"] as? [[String: Any]])
		let plans = try cases().plans
		XCTAssertGreaterThan(plans.count, 14)
		for (one, json) in zip(plans, raw) {
			let catalog = try (json["catalog"] as? [String: Any]).map { try entries($0["files"] as Any, $0["sequence"] as Any, policy) }
			let plan = FileKeeper.plan(
				policy, catalog, held: one.held, wanted: one.languages.wanted(policy), inside: try entries(json["inside"] as Any, 1, policy).files)
			XCTAssertEqual(plan.take.map(\.file), one.take, one.id)
			XCTAssertEqual(plan.fetch.map(\.file), one.fetch, one.id)
			XCTAssertEqual(plan.remove, one.remove, one.id)
			XCTAssertEqual(plan.serve, one.serve, one.id)
			XCTAssertEqual(plan.lacks.mapValues(\.rawValue), one.lacks, one.id)
		}
	}

	func testWhenToLook() throws {
		let (policy, looks) = (try policy(), try cases().looks)
		XCTAssertGreaterThan(looks.count, 12)
		for one in looks {
			var state = FileKeeper.Looks()
			(state.looked, state.tried, state.failures) = (one.looked, one.tried, one.failures)
			XCTAssertEqual(state.wait(policy, now: one.now, isAutomatic: one.automatic, isHeld: one.held), one.wait, one.id)
		}
	}

	func testOnWhichNetwork() throws {
		let networks = try cases().networks
		XCTAssertGreaterThan(networks.count, 5)
		for one in networks { XCTAssertEqual(one.there.lets(serves: try XCTUnwrap(one.serves)), one.may, one.id ?? "") }
	}

	/// One phone, through a story.
	private struct Phone {
		let policy: FilePolicy
		let checks: TestChecks
		var wanted: [String]
		var keeper: FileKeeper
		var isCatalog = false
		/// What was installed last, which an application that starts again reads again.
		var installed: Data?
		var inside: [String]?

		init(_ policy: FilePolicy, _ checks: TestChecks, _ wanted: [String]) {
			(self.policy, self.checks, self.wanted) = (policy, checks, wanted)
			keeper = FileKeeper(policy: policy, checks: checks, wanted: wanted)
		}

		mutating func install() -> String {
			let verdict = keeper.install(installed, names: inside ?? [])
			return installed == nil ? "light" : verdict?.rawValue ?? "kept"
		}

		/// Does what a step says, and tells what became of it.
		mutating func does(_ step: Cases.Step) throws -> String {
			if let inside = step.inside {
				(installed, self.inside) = (step.install.map { Data($0.utf8) }, inside)
				return install()
			}
			if let choose = step.choose {
				wanted = choose.wanted(policy)
				keeper.choose(wanted)
				return "chosen"
			}
			if step.restart != nil {
				let (catalog, held) = (keeper.catalog, keeper.held)
				keeper = FileKeeper(policy: policy, checks: checks, wanted: wanted, held: held)
				keeper.catalog = catalog
				if inside != nil { _ = install() }
				return "restarted"
			}
			if let begin = step.begin {
				if keeper.isBusy {
					XCTAssertFalse(keeper.look(), "two at once")
					XCTAssertNil(keeper.copy(), "two at once")
					return "busy"
				}
				isCatalog = begin == "catalog"
				if isCatalog { return keeper.look() ? begin : "nothing" }
				let next = begin == "carried" ? keeper.copy() : keeper.fetch(try XCTUnwrap(step.network).there)
				return next?.file ?? "nothing"
			}
			if let fails = step.fails {
				keeper.lost()
				return fails
			}
			let came = try XCTUnwrap(Data(base64Encoded: XCTUnwrap(step.end)))
			if isCatalog { return keeper.looked(came).rawValue }
			return keeper.came(keeper.judge(try XCTUnwrap(keeper.running), came)).rawValue
		}
	}

	func testWhatHappensStepByStep() throws {
		let cases = try cases()
		let policy = try policy(cases.publicKey)
		XCTAssertGreaterThan(cases.stories.count, 22)
		for story in cases.stories {
			var phone = Phone(policy, checks, story.languages.wanted(policy))
			for (i, step) in story.steps.enumerated() {
				let at = "\(story.id), step \(i + 1)"
				XCTAssertEqual(try phone.does(step), step.answer, at)
				if let held = step.held { XCTAssertEqual(phone.keeper.held, held, at) }
				if let missing = step.missing { XCTAssertEqual(phone.keeper.plan.fetch.map(\.file), missing, at) }
			}
		}
	}

	/// Every file failed: the keeper says so, and tries them again only once asked.
	func testTheNextTryWaitsOnceAllFailed() throws {
		let cases = try cases()
		let policy = try policy(cases.publicKey)
		let free = FileKeeper.Network(isAsked: false, isSaving: false, isMetered: false)
		var keeper = FileKeeper(policy: policy, checks: checks, wanted: ["words.fr", "words.en"])
		XCTAssertFalse(keeper.isTired(free), "nothing is known yet")
		XCTAssertTrue(keeper.look())
		XCTAssertEqual(keeper.looked(Data(cases.catalogs[0].text.utf8)), .newer)
		var tried: [String] = []
		while !keeper.isTired(free), let next = keeper.fetch(free) {
			tried.append(next.slot)
			keeper.lost()
		}
		XCTAssertEqual(tried, ["words.fr", "words.en"])
		keeper.again(["words.fr"])
		XCTAssertFalse(keeper.isTired(free))
		XCTAssertFalse(keeper.isTired(.init(isAsked: false, isSaving: true, isMetered: true)), "no network lets anything")
	}
}
