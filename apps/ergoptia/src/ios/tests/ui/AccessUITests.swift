// apps/ergoptia/src/ios/tests/ui/AccessUITests.swift

import XCTest

/// Has iOS itself judge every page of the application and the keyboard: names, traits, contrast, size of what is touched,
/// text that grows and text that is cut.
@available(iOS 17.0, *)
@MainActor
final class AccessUITests: XCTestCase {
	private static let slower = ProcessInfo.processInfo.environment["SLOWER"].flatMap(Double.init) ?? 1
	private static let patience = 20.0 * slower
	/// How many screens of one page are judged, at most: beyond, a page that never ends would keep the job.
	private static let screens = 25
	private let app = XCUIApplication()

	/// What iOS reports and we keep, each with its reason. This list may only shrink.
	private static let excused: [(page: String, says: String, reason: String)] = []

	/// Not « async », as KeyboardUITests tells.
	override nonisolated func setUp() {
		nonisolated(unsafe) let test = self
		MainActor.assumeIsolated {
			test.continueAfterFailure = true
			test.app.launchArguments = ["-settings", "{\"values\": {}, \"families\": {}}"]
			test.app.launch()
		}
	}

	private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

	/// What iOS finds wrong on the screen as it stands, one line each.
	private func judged(_ page: String) throws -> Set<String> {
		var found: Set<String> = []
		try app.performAccessibilityAudit { issue in
			let line = "\(page): \(issue.compactDescription) (\(issue.element?.identifier ?? "") « \(issue.element?.label ?? "") »)"
			if !AccessUITests.excused.contains(where: { $0.page == page && line.contains($0.says) }) { found.insert(line) }
			// Kept here, so that one screen does not hide what is wrong on the next.
			return true
		}
		return found
	}

	/// Judges a page from its top to its end.
	private func whole(_ page: String) throws -> Set<String> {
		var found: Set<String> = []
		var last = ""
		for _ in 0..<AccessUITests.screens {
			found.formUnion(try judged(page))
			app.swipeUp()
			// The end is reached when a slide moves nothing.
			let now = app.staticTexts.allElementsBoundByIndex.suffix(3).map { "\($0.label) \($0.frame)" }.joined()
			if now == last { break }
			last = now
		}
		return found
	}

	private func report(_ found: Set<String>) {
		let list = XCTAttachment(string: found.sorted().joined(separator: "\n"))
		list.name = "accessibility-audit"
		list.lifetime = .keepAlways
		add(list)
		XCTAssertEqual(found.count, 0, "\n" + found.sorted().joined(separator: "\n"))
	}

	func testEveryPageOfTheApplication() throws {
		XCTAssertTrue(any("page-style").waitForExistence(timeout: AccessUITests.patience))
		var found = try whole("home")
		app.terminate()
		app.launch()
		let named = NSPredicate(format: "identifier BEGINSWITH 'page-'")
		var seen: Set<String> = []
		for _ in 0..<AccessUITests.screens {
			let next = app.descendants(matching: .any).matching(named).allElementsBoundByIndex.first { !seen.contains($0.identifier) && $0.isHittable }
			guard let next else {
				let before = seen.count
				app.swipeUp()
				let more = app.descendants(matching: .any).matching(named).allElementsBoundByIndex.contains { !seen.contains($0.identifier) && $0.isHittable }
				if !more, seen.count == before { break }
				continue
			}
			let page = next.identifier
			seen.insert(page)
			next.tap()
			let back = app.navigationBars.buttons.firstMatch
			XCTAssertTrue(back.waitForExistence(timeout: AccessUITests.patience), page)
			found.formUnion(try whole(page))
			back.tap()
		}
		XCTAssertGreaterThan(seen.count, 5, "the pages were not found")
		report(found)
	}

	func testTheKeyboard() throws {
		any("try").tap()
		XCTAssertTrue(any("back").waitForExistence(timeout: AccessUITests.patience), "our keyboard did not appear")
		var found = try judged("letters")
		any("page").tap()
		found.formUnion(try judged("signs"))
		report(found)
	}
}
