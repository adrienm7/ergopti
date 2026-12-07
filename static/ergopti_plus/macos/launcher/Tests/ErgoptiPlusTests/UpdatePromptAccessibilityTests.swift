// static/ergopti_plus/macos/launcher/Tests/ErgoptiPlusTests/UpdatePromptAccessibilityTests.swift
//
// The update panel is the one native window the macOS driver draws itself
// (the others are AppKit's and Hammerspoon's system dialogs). These tests do
// what a VoiceOver user and a Full Keyboard Access user would check by hand:
// the accessibility tree VoiceOver reads (the window's title, each button's
// role and name, the progress bar's name), and the keyboard walk with Full
// Keyboard Access on (Tab reaches every button once, in order, and comes
// back to the first; Shift+Tab retraces it; no button keeps the focus).

import AppKit
import XCTest
@testable import ErgoptiPlus

@MainActor
final class UpdatePromptAccessibilityTests: XCTestCase {
	/// The system setting Full Keyboard Access writes (« Keyboard navigation »
	/// in System Settings): bit 1 lets Tab reach every control.
	private static let keyboardUIModeKey = "AppleKeyboardUIMode"
	private static let fullKeyboardAccess = 2
	/// The virtual key code of Tab (kVK_Tab, Carbon HIToolbox Events.h).
	private static let tabKeyCode: UInt16 = 0x30

	private var savedKeyboardUIMode: Any?

	override func setUp() async throws {
		try await super.setUp()
		_ = NSApplication.shared
		savedKeyboardUIMode = UserDefaults.standard.object(forKey: Self.keyboardUIModeKey)
		UserDefaults.standard.set(Self.fullKeyboardAccess, forKey: Self.keyboardUIModeKey)
	}

	override func tearDown() async throws {
		if let savedKeyboardUIMode {
			UserDefaults.standard.set(savedKeyboardUIMode, forKey: Self.keyboardUIModeKey)
		} else {
			UserDefaults.standard.removeObject(forKey: Self.keyboardUIModeKey)
		}
		try await super.tearDown()
	}

	/// The new native panel the presenter opened.
	private func newPanel(since previous: Set<ObjectIdentifier>) throws -> NSPanel {
		return try XCTUnwrap(NSApplication.shared.windows.first {
			$0 is NSPanel && !previous.contains(ObjectIdentifier($0))
		} as? NSPanel, "the updater opens a real native panel")
	}

	/// Every view of a panel, depth first.
	private func views(in root: NSView) -> [NSView] {
		return [root] + root.subviews.flatMap { views(in: $0) }
	}

	/// The panel's buttons, in their row's order.
	private func buttons(of panel: NSPanel) throws -> [NSButton] {
		let content = try XCTUnwrap(panel.contentView)
		return views(in: content).compactMap { $0 as? NSButton }
	}

	/// Sends one Tab (or Shift+Tab) to the panel's first responder, as the
	/// window server delivers a key press, and returns the new first responder.
	private func tab(_ panel: NSPanel, backward: Bool = false) throws -> NSResponder? {
		let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
			modifierFlags: backward ? [.shift] : [], timestamp: 0, windowNumber: panel.windowNumber,
			context: nil, characters: backward ? "\u{19}" : "\t", charactersIgnoringModifiers: "\t",
			isARepeat: false, keyCode: Self.tabKeyCode))
		panel.sendEvent(event)
		return panel.firstResponder
	}

	private func presentPrompt(_ titles: [String]) throws -> (UpdatePromptPanel, NSPanel) {
		let presenter = UpdatePromptPanel()
		let previous = Set(NSApplication.shared.windows.map { ObjectIdentifier($0) })
		presenter.present(UpdatePrompt(title: "Mise à jour disponible", message: "Ergopti+ 9.9.9 est prête.",
			buttons: titles), activate: false) { _ in }
		return (presenter, try newPanel(since: previous))
	}

	func testVoiceOverReadsTheWindowTitleTextAndEveryButtonByItsName() throws {
		let titles = ["Installer", "Plus tard", "Ignorer cette version"]
		let (presenter, panel) = try presentPrompt(titles)
		defer { presenter.closeAll() }
		XCTAssertEqual(panel.accessibilityRole(), .window, "VoiceOver reads the panel as a window")
		XCTAssertTrue(panel.accessibilityTitle()?.hasSuffix("Mise à jour disponible") ?? false,
			"the window is named by its caption, not « untitled »")
		let content = try XCTUnwrap(panel.contentView)
		let texts = views(in: content).compactMap { $0 as? NSTextField }
		XCTAssertTrue(texts.contains { $0.accessibilityRole() == .staticText && $0.stringValue == "Ergopti+ 9.9.9 est prête." },
			"the message is static text VoiceOver reads in the window")
		let found = try buttons(of: panel)
		XCTAssertEqual(found.map(\.title), titles, "one button per answer, in order")
		for button in found {
			XCTAssertTrue(button.isAccessibilityElement(), "\(button.title) is exposed to VoiceOver")
			XCTAssertEqual(button.accessibilityRole(), .button, "\(button.title) is read as a button")
			let name = button.accessibilityTitle() ?? button.accessibilityLabel() ?? ""
			XCTAssertEqual(name, button.title, "VoiceOver says the visible label (WCAG 2.5.3)")
			XCTAssertTrue(button.isEnabled, "\(button.title) can be pressed")
		}
	}

	func testTheProgressBarIsNamedByItsStep() throws {
		let presenter = UpdatePromptPanel()
		defer { presenter.closeAll() }
		let previous = Set(NSApplication.shared.windows.map { ObjectIdentifier($0) })
		presenter.showProgress(UpdateProgressText(title: "Mise à jour", message: "Téléchargement…", cancelTitle: "Annuler"),
			fraction: 0.4, onCancel: {}, onClose: nil)
		let panel = try newPanel(since: previous)
		let content = try XCTUnwrap(panel.contentView)
		let bar = try XCTUnwrap(views(in: content).compactMap { $0 as? NSProgressIndicator }.first)
		XCTAssertEqual(bar.accessibilityRole(), .progressIndicator)
		XCTAssertEqual(bar.accessibilityLabel(), "Téléchargement…", "VoiceOver says what progresses, not a bare bar")
		XCTAssertEqual(try buttons(of: panel).map(\.title), ["Annuler"], "the cancel button is reachable")
	}

	func testFullKeyboardAccessTabReachesEveryButtonOnceAndShiftTabRetracesIt() throws {
		XCTAssertTrue(NSApplication.shared.isFullKeyboardAccessEnabled,
			"the walk runs with Full Keyboard Access on, as its users have it")
		let titles = ["Installer", "Plus tard", "Ignorer cette version"]
		let (presenter, panel) = try presentPrompt(titles)
		defer { presenter.closeAll() }
		let found = try buttons(of: panel)
		XCTAssertTrue(found.allSatisfy(\.canBecomeKeyView), "every button takes the keyboard focus")
		XCTAssertTrue(panel.makeFirstResponder(found[0]), "the walk starts on the first button")
		var forward: [NSButton] = [found[0]]
		for _ in 0..<found.count {
			let next = try XCTUnwrap(try tab(panel) as? NSButton, "Tab keeps the focus on a button")
			forward.append(next)
		}
		XCTAssertEqual(forward.map(\.title), titles + [titles[0]],
			"Tab meets each button once, in reading order, then comes back to the first (no trap, WCAG 2.1.2)")
		var backward: [NSButton] = [found[0]]
		for _ in 0..<found.count {
			let previous = try XCTUnwrap(try tab(panel, backward: true) as? NSButton, "Shift+Tab keeps the focus on a button")
			backward.append(previous)
		}
		XCTAssertEqual(backward.map(\.title), [titles[0]] + titles.reversed(),
			"Shift+Tab retraces the Tab order (WCAG 2.4.3)")
		XCTAssertTrue(panel.isVisible, "walking the buttons answers nothing")
	}
}
