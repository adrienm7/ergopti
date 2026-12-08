// static/ergopti_plus/macos/launcher/Tests/ErgoptiPlusTests/UpdatePromptAccessibilityTests.swift
//
// The update panel is the one native window the macOS driver draws itself
// (the others are AppKit's and Hammerspoon's system dialogs). These tests do
// what a VoiceOver user and a Full Keyboard Access user would check by hand:
// the accessibility tree VoiceOver reads (the window's title, each button's
// role and name, the progress bar's name), and the keyboard walk with Full
// Keyboard Access on (Tab reaches every button once, in order, and comes
// back to the first; Shift+Tab retraces it; no button keeps the focus).
//
// Two AppKit facts shape the harness. A control that draws through a cell
// (NSButton, NSTextField) can hand its accessibility element to that cell,
// so the tests read whichever of the two AppKit exposes, as VoiceOver does.
// And AppKit caches Full Keyboard Access per process: the setting is written
// where System Settings writes it (the global domain) and announced with the
// notification System Settings posts, then the test waits for AppKit to see it.

import AppKit
import XCTest
@testable import ErgoptiPlus

@MainActor
final class UpdatePromptAccessibilityTests: XCTestCase {
	/// The system setting Full Keyboard Access writes (« Keyboard navigation »
	/// in System Settings): bit 1 lets Tab reach every control.
	private static let keyboardUIModeKey = "AppleKeyboardUIMode" as CFString
	private static let fullKeyboardAccess = 2
	/// The distributed notification System Settings posts after changing the
	/// setting; AppKit refreshes its cached Full Keyboard Access on it.
	private static let keyboardUIModeDidChange = Notification.Name("com.apple.KeyboardUIModeDidChange")
	/// How long AppKit gets to see the changed setting.
	private static let keyboardUIModeSettleTimeout: TimeInterval = 5
	/// The virtual key code of Tab (kVK_Tab, Carbon HIToolbox Events.h).
	private static let tabKeyCode: UInt16 = 0x30

	private var savedKeyboardUIMode: CFPropertyList?

	override func setUp() async throws {
		try await super.setUp()
		_ = NSApplication.shared
		savedKeyboardUIMode = CFPreferencesCopyValue(Self.keyboardUIModeKey, kCFPreferencesAnyApplication,
			kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
	}

	override func tearDown() async throws {
		Self.writeKeyboardUIMode(savedKeyboardUIMode)
		try await super.tearDown()
	}

	/// Writes the setting in the global domain, where System Settings keeps
	/// it, and announces the change as System Settings does (nil removes it).
	private static func writeKeyboardUIMode(_ value: CFPropertyList?) {
		CFPreferencesSetValue(keyboardUIModeKey, value, kCFPreferencesAnyApplication,
			kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
		CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
		DistributedNotificationCenter.default().postNotificationName(keyboardUIModeDidChange, object: nil,
			userInfo: nil, deliverImmediately: true)
	}

	/// Turns Full Keyboard Access on and spins the run loop until AppKit,
	/// which caches the setting, reports it on.
	private func enableFullKeyboardAccess() {
		Self.writeKeyboardUIMode(NSNumber(value: Self.fullKeyboardAccess))
		let deadline = Date(timeIntervalSinceNow: Self.keyboardUIModeSettleTimeout)
		while !NSApplication.shared.isFullKeyboardAccessEnabled && Date() < deadline {
			_ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
		}
	}

	/// The element VoiceOver reads for a control: the control itself, or the
	/// cell it draws through when AppKit exposes the cell instead.
	private func accessibleElement(of control: NSControl) -> NSAccessibilityProtocol? {
		if control.isAccessibilityElement() { return control }
		if let cell = control.cell, cell.isAccessibilityElement() { return cell }
		return nil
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
	/// Shift is the one modifier charactersIgnoringModifiers keeps, so a real
	/// Shift+Tab carries the backtab character there too, and AppKit reads it.
	private func tab(_ panel: NSPanel, backward: Bool = false) throws -> NSResponder? {
		let typed = backward ? "\u{19}" : "\t"
		let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
			modifierFlags: backward ? [.shift] : [], timestamp: 0, windowNumber: panel.windowNumber,
			context: nil, characters: typed, charactersIgnoringModifiers: typed,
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
		XCTAssertTrue(texts.contains {
			accessibleElement(of: $0)?.accessibilityRole() == .staticText && $0.stringValue == "Ergopti+ 9.9.9 est prête."
		}, "the message is static text VoiceOver reads in the window")
		let found = try buttons(of: panel)
		XCTAssertEqual(found.map(\.title), titles, "one button per answer, in order")
		for button in found {
			let element = try XCTUnwrap(accessibleElement(of: button), "\(button.title) is exposed to VoiceOver")
			XCTAssertEqual(element.accessibilityRole(), .button, "\(button.title) is read as a button")
			let name = element.accessibilityTitle() ?? element.accessibilityLabel() ?? ""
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
		enableFullKeyboardAccess()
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
