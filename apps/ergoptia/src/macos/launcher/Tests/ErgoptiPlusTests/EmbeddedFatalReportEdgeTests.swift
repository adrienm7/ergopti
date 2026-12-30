// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/EmbeddedFatalReportEdgeTests.swift

// ==============================================================================
// MODULE: Embedded Fatal Report Edge Tests
// DESCRIPTION:
// The parts of a report the usual one never shows: repeated and empty fields,
// the exact length of the cause, the English titles and the localized ones.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class EmbeddedFatalReportEdgeTests: XCTestCase {
	private func alert(_ report: EmbeddedFatalReport, _ localization: LauncherLocalization? = nil) -> String {
		embeddedFatalAlertText(report, logPath: "/L/launcher.log", localization: localization)
	}

	func testTheFirstValueOfAFieldWinsAndMissingOnesAreEmpty() {
		XCTAssertEqual(EmbeddedFatalReport.parse("stage=first\n\nno separator\nstage=second\n"),
			EmbeddedFatalReport(stage: "first", message: "", detail: ""))
	}

	func testEachLogIsNamedOnceAndAnEmptyOneNever() {
		let report = EmbeddedFatalReport.parse("log=/L/a\nlog=\nlog=/L/b\nlog=/L/a\nstage=x\n")
		XCTAssertEqual(report?.logPaths, ["/L/a", "/L/b"])
	}

	func testACauseIsCutOnlyPastSixHundredCharacters() {
		let whole = String(repeating: "x", count: 600)
		XCTAssertTrue(alert(EmbeddedFatalReport(stage: "s", message: "", detail: whole)).contains("Cause: \(whole)\n"))
		XCTAssertTrue(alert(EmbeddedFatalReport(stage: "s", message: "", detail: whole + "y"))
			.contains("Cause: \(whole)…\n"))
	}

	func testAnAlertWithoutAMessageStartsWithItsSummary() {
		XCTAssertTrue(alert(EmbeddedFatalReport(stage: "s", message: "", detail: "d")).hasPrefix("Step: s\n"))
	}

	func testTheEnglishTitlesNameTheApplicationAndWhatHappened() {
		let title = { (kind: EmbeddedFatalReportKind) in
			embeddedFatalAlertTitle(EmbeddedFatalReport(kind: kind, stage: "s", message: "", detail: ""), localization: nil)
		}
		XCTAssertEqual(title(.boot), Identifiers.App.displayName + " could not start")
		XCTAssertEqual(title(.runtime), Identifiers.App.displayName + " stopped unexpectedly")
	}

	func testEachKindReadsItsOwnCatalogTexts() throws {
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fatal-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: folder) }
		try JSONSerialization.data(withJSONObject: [
			"launcher.fatal.title": "boot title",
			"launcher.fatal.title_runtime": "runtime title",
			"launcher.fatal.stage_detail": "stage {1}, {2}, {3}",
			"launcher.fatal.component_detail": "component {1}, {2}, {3}",
		]).write(to: folder.appendingPathComponent("en.json"))
		let catalog = try XCTUnwrap(LauncherLocalization.load(
			localesDirectory: folder.path, storedLocale: nil, preferredLanguages: []))
		let boot = EmbeddedFatalReport(stage: "s", message: "", detail: "d")
		let runtime = EmbeddedFatalReport(kind: .runtime, stage: "s", message: "", detail: "d", logPaths: ["/L/a"])
		XCTAssertEqual(embeddedFatalAlertTitle(boot, localization: catalog), "boot title")
		XCTAssertEqual(embeddedFatalAlertTitle(runtime, localization: catalog), "runtime title")
		XCTAssertEqual(alert(boot, catalog), "stage s, d, /L/launcher.log")
		XCTAssertEqual(alert(runtime, catalog), "component s, d, /L/a\n/L/launcher.log")
	}
}
