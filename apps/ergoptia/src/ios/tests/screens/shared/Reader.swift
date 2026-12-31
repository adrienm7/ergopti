// apps/ergoptia/src/ios/tests/screens/shared/Reader.swift

import UIKit
import XCTest

/// Reads a screen as VoiceOver does, in its order, and touches what it finds. A view the user cannot see is not there: a
/// test that asks for it fails.
@MainActor
struct Reader {
	/// The width of an iPhone and a height that shows a few rows, in points.
	static let size = CGSize(width: 390, height: 500)

	/// What VoiceOver says of one thing on the screen.
	struct Said {
		let object: NSObject
		let frame: CGRect
		var name: String { object.accessibilityLabel ?? "" }
		var value: String { object.accessibilityValue ?? "" }
		var hint: String { object.accessibilityHint ?? "" }
		var id: String { (object as? UIAccessibilityIdentification)?.accessibilityIdentifier ?? "" }
		var isChosen: Bool { object.accessibilityTraits.contains(.selected) }
		var isTitle: Bool { object.accessibilityTraits.contains(.header) }
		var isOff: Bool { object.accessibilityTraits.contains(.notEnabled) }
	}

	private let window: UIWindow

	/// Shows a view over the whole application.
	init(_ view: UIView, size: CGSize = Reader.size) {
		let holder = UIViewController()
		view.frame = CGRect(origin: .zero, size: size)
		holder.view.addSubview(view)
		self.init(holder, size: size)
	}

	init(_ controller: UIViewController, size: CGSize = Reader.size) {
		Reader.listen()
		let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
		window = UIWindow(windowScene: scene!)
		window.frame = CGRect(origin: .zero, size: size)
		window.rootViewController = controller
		window.isHidden = false
		settle()
	}

	/// iOS only builds what it tells VoiceOver once a program asks for it, as XCTest does for the tests that type. No public
	/// call does so: the name is checked, for a later iOS to say so.
	private static func listen() {
		typealias Turn = @convention(c) (Int32) -> Void
		guard let found = dlsym(dlopen(nil, RTLD_NOW), "_AXSSetAutomationEnabled") else {
			return XCTFail("iOS no longer has _AXSSetAutomationEnabled")
		}
		unsafeBitCast(found, to: Turn.self)(1)
	}

	/// Takes the screen away, for the next test to find none.
	func close() { (window.isHidden, window.rootViewController) = (true, nil) }

	var isDark: Bool { window.traitCollection.userInterfaceStyle == .dark }

	/// Lets iOS lay out what changed.
	func settle(_ seconds: Double = 0.05) {
		window.layoutIfNeeded()
		RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
		window.layoutIfNeeded()
	}

	// ======= Reading =======

	/// Everything on the screen, from the top and from the left.
	var all: [Said] { Reader.parts(of: window, in: window.bounds).sorted { Reader.isBefore($0.frame, $1.frame) } }

	/// The names of all there is, without those that say nothing.
	var names: [String] { all.map(\.name).filter { !$0.isEmpty } }

	/// Two things whose middles are apart by less than this are on one line.
	private static let line: CGFloat = 8

	private static func isBefore(_ one: CGRect, _ other: CGRect) -> Bool {
		abs(one.midY - other.midY) < line ? one.minX < other.minX : one.midY < other.midY
	}

	private static func parts(of object: NSObject, in room: CGRect) -> [Said] {
		if let view = object as? UIView, view.isHidden || view.alpha == 0 { return [] }
		if object.accessibilityElementsHidden { return [] }
		if object.isAccessibilityElement {
			// A view says where it is by itself; what is scrolled away is not on the screen.
			let frame = object.accessibilityFrame
			return frame.isEmpty || !frame.intersects(room) ? [] : [Said(object: object, frame: frame)]
		}
		return inside(object).flatMap { parts(of: $0, in: room) }
	}

	/// What a thing that says nothing by itself holds: what it gives VoiceOver, or its views.
	private static func inside(_ object: NSObject) -> [NSObject] {
		let views = (object as? UIView)?.subviews ?? []
		// These give iOS stand-ins of their rows, which hold no view.
		if object is UITableView || object is UICollectionView || object is UITableViewCell { return views }
		if let own = object.accessibilityElements, !own.isEmpty { return own.compactMap { $0 as? NSObject } }
		let count = object.accessibilityElementCount()
		guard count != NSNotFound, count > 0 else { return views }
		return (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
	}

	/// What bears an identifier, or a name when none does.
	func find(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> Said {
		let all = all
		let found = all.first { $0.id == id } ?? all.first { $0.name == id }
		return try XCTUnwrap(found, "« \(id) » is not among \(all.map { "\($0.id): \($0.name)" })", file: file, line: line)
	}

	func has(_ id: String) -> Bool { all.contains { $0.id == id || $0.name == id } }

	/// The views of one kind that the user can see.
	func views<Kind: UIView>(_ kind: Kind.Type) -> [Kind] {
		func inside(_ view: UIView) -> [Kind] {
			if view.isHidden || view.alpha == 0 { return [] }
			return [view as? Kind].compactMap { $0 } + view.subviews.flatMap(inside)
		}
		return inside(window)
	}

	/// The list on the screen.
	var list: UICollectionView { views(UICollectionView.self)[0] }

	/// The cards of the list, in their order.
	var cards: [UICollectionViewCell] { list.visibleCells.sorted { Reader.isBefore($0.frame, $1.frame) } }

	// ======= Touching =======

	/// Touches a button.
	func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws {
		let said = try find(id, file: file, line: line)
		XCTAssertFalse(said.isOff, "« \(id) » takes no touch", file: file, line: line)
		if let control = said.object as? UIControl {
			tap(control, file: file, line: line)
		} else {
			XCTAssertTrue(said.object.accessibilityActivate(), "« \(id) » does nothing", file: file, line: line)
			settle()
		}
	}

	/// Touches a button that VoiceOver reads with what is around it.
	func tap(_ control: UIControl, file: StaticString = #filePath, line: UInt = #line) {
		XCTAssertTrue(control.isEnabled, "a button that takes no touch", file: file, line: line)
		// A button answers to one of the two, and iOS sends both under a finger.
		for event in [UIControl.Event.touchUpInside, .primaryActionTriggered] { control.sendActions(for: event) }
		settle()
	}

	/// Touches the card of a list.
	func tap(card name: String, file: StaticString = #filePath, line: UInt = #line) throws {
		let (list, place) = try card(name, file: file, line: line)
		list.delegate?.collectionView?(list, didSelectItemAt: place)
		settle()
	}

	/// The card of a list, by what VoiceOver says of it.
	func cell(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> UICollectionViewCell {
		let (list, place) = try card(name, file: file, line: line)
		return try XCTUnwrap(list.cellForItem(at: place), file: file, line: line)
	}

	private func card(_ name: String, file: StaticString, line: UInt) throws -> (UICollectionView, IndexPath) {
		for list in views(UICollectionView.self) {
			for cell in list.visibleCells where cell.accessibilityLabel == name {
				if let place = list.indexPath(for: cell) { return (list, place) }
			}
		}
		throw NotFound("no card « \(name) » among \(names)", file: file, line: line)
	}

	/// Scrolls a list from its top until it shows this, as a finger would: what is further down is not drawn before.
	func bring(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws {
		let list = list
		var place = -list.adjustedContentInset.top
		repeat {
			list.contentOffset.y = place
			settle()
			if has(id) { return }
			// By half a screen, so that nothing is left between two looks.
			place += list.bounds.height / 2
		} while place < list.contentSize.height
		_ = try find(id, file: file, line: line)
	}

	/// Does what VoiceOver offers for a thing beside a tap.
	func act(_ action: String, on name: String, file: StaticString = #filePath, line: UInt = #line) throws {
		let actions = try find(name, file: file, line: line).object.accessibilityCustomActions ?? []
		let found = try XCTUnwrap(
			actions.first { $0.name == action }, "« \(action) » is not among \(actions.map(\.name))", file: file, line: line)
		XCTAssertEqual(found.actionHandler?(found), true, "« \(action) » does nothing", file: file, line: line)
		settle()
	}
}

/// What a test looked for and did not find.
struct NotFound: Error, CustomStringConvertible {
	let description: String

	init(_ said: String, file: StaticString, line: UInt) {
		description = said
		XCTFail(said, file: file, line: line)
	}
}

/// Tests that show one screen at a time.
@MainActor
class ScreenTests: XCTestCase {
	private(set) var screen: Reader!

	func show(_ view: UIView) { show(by: { Reader(view) }) }

	func show(_ controller: UIViewController) { show(by: { Reader(controller) }) }

	/// Named apart: a view and what makes one are the same « show: » to Objective-C, which runs the tests.
	func show(by make: () -> Reader) {
		screen?.close()
		screen = make()
	}

	/// Not « async », as in KeyboardUITests: XCTest calls it on the main thread.
	override nonisolated func tearDown() {
		nonisolated(unsafe) let test = self
		MainActor.assumeIsolated {
			test.screen?.close()
			test.screen = nil
		}
		super.tearDown()
	}
}
