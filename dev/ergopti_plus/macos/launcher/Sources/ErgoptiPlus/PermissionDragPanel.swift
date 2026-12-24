// Sources/ErgoptiPlus/PermissionDragPanel.swift

// ==============================================================================
// MODULE: Permission Drag Panel
// DESCRIPTION:
// The app icon the permissions assistant offers in its guided row, which the
// user drags straight into a System Settings privacy list. It is a small
// borderless panel the assistant places exactly over the row's icon slot, so
// it reads as part of the assistant window rather than a second window.
//
// FEATURES & RATIONALE:
// 1. A real drag source: the privacy lists accept an app dropped from Finder,
//    as the file URL of its bundle. A web page drags a URL string, which the
//    lists refuse, so the icon is an NSDraggingSource whose pasteboard item is
//    the bundle's file URL, the very bundle the user would otherwise pick
//    with + and Cmd+Shift+G.
// 2. In the row: the assistant reads the slot's place in its page and sends
//    it on the standard input (« at x,y », global coordinates with the origin
//    at the top left of the primary screen, like the window list), and again
//    whenever the window moves, so the icon follows the row.
// 3. Shown from inside the run loop: the panel is ordered in once the
//    application finished launching. Ordered in before, an accessory
//    process's panel could stay off screen, which the field report of
//    2026-12-18 saw as « no icon appeared ».
// 4. Never steals focus: a non-activating panel of an accessory process. The
//    click that starts the drag is accepted without activating it.
// 5. Owned by its parent: end of input, a parent that is gone or SIGTERM end
//    the process, so no icon outlives the assistant.
// 6. Every end it chooses names its cause on the standard error, which the
//    assistant logs: an icon that exited by itself with 0 and said nothing
//    could not be told apart from a parent that let go (field report
//    2026-12-20). The assistant bounds the relaunches of an icon that keeps
//    exiting (privacy_settings_drag_panel.lua), so a cause the role cannot
//    help ends in the + path, never in a Dock tile flashing in a loop.
// 7. A quit meant for the app reaches the app: the role runs from the app's own
//    bundle, so « quit <bundle id> » (a script, an updater, a second launch) may
//    be delivered to this process instead of the launcher. The icon used to
//    end on it, logged as an error, while the app kept running. It now passes
//    the quit on to the launcher its assistant named, and leaves with it.
// ==============================================================================

import AppKit
import Carbon

/// The arguments of one panel.
struct PermissionDragPanelRequest: Equatable {
	let appPath: String
	let origin: CGPoint
	/// The launcher a quit is passed on to; nil in a source run, which has none.
	var launcherPid: pid_t?

	/// Parses `--permission-drag-panel --app <path> --at <x>,<y> [--launcher <pid>]`, in any order.
	static func parse(_ arguments: [String]) -> PermissionDragPanelRequest? {
		guard arguments.count == 6 || arguments.count == 8, arguments[1] == PermissionDragPanel.flag else { return nil }
		var values: [String: String] = [:]
		var index = 2
		while index + 1 < arguments.count {
			let key = arguments[index]
			guard ["--app", "--at", "--launcher"].contains(key), values[key] == nil else { return nil }
			values[key] = arguments[index + 1]
			index += 2
		}
		guard let app = values["--app"], app.hasPrefix("/"), app.hasSuffix(".app"),
			let at = values["--at"], let origin = PermissionDragPanelPlacement.point(at)
		else { return nil }
		var launcherPid: pid_t?
		if let text = values["--launcher"] {
			guard let pid = pid_t(text), pid > 1 else { return nil }
			launcherPid = pid
		}
		return PermissionDragPanelRequest(appPath: app, origin: origin, launcherPid: launcherPid)
	}
}

/// Where the icon goes.
enum PermissionDragPanelPlacement {
	/// Side of the square panel, in points; the page's slot has the same size.
	static let side: CGFloat = 40

	/// Parses « x,y » with finite numbers.
	static func point(_ text: String) -> CGPoint? {
		let parts = text.split(separator: ",", omittingEmptySubsequences: false)
		guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]), x.isFinite, y.isFinite else {
			return nil
		}
		return CGPoint(x: x, y: y)
	}

	/// Parses one standard input line: « at x,y ».
	static func move(_ line: Substring) -> CGPoint? {
		guard line.hasPrefix("at ") else { return nil }
		return point(String(line.dropFirst(3)))
	}

	/// The panel frame in Cocoa coordinates (origin bottom left) for a slot whose top left corner is given in
	/// window-list coordinates (origin top left of the primary screen).
	static func frame(topLeft: CGPoint, primaryHeight: CGFloat) -> CGRect {
		CGRect(x: topLeft.x, y: primaryHeight - topLeft.y - side, width: side, height: side)
	}
}

/// The app icon the user drags: its pasteboard item is the bundle's file URL.
final class PermissionDragSourceView: NSView, NSDraggingSource {
	private let appURL: URL
	private let icon: NSImage

	init(appURL: URL, icon: NSImage) {
		self.appURL = appURL
		self.icon = icon
		super.init(frame: NSRect(x: 0, y: 0, width: PermissionDragPanelPlacement.side,
			height: PermissionDragPanelPlacement.side))
		toolTip = appURL.lastPathComponent
	}

	required init?(coder: NSCoder) { nil }

	override var mouseDownCanMoveWindow: Bool { false }
	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	override func draw(_ dirtyRect: NSRect) {
		icon.draw(in: bounds)
	}

	override func resetCursorRects() {
		addCursorRect(bounds, cursor: .openHand)
	}

	override func mouseDown(with event: NSEvent) {
		let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
		item.setDraggingFrame(bounds, contents: icon)
		beginDraggingSession(with: [item], event: event, source: self)
	}

	func draggingSession(_ session: NSDraggingSession,
		sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
		context == .outsideApplication ? [.copy, .link, .generic] : []
	}
}

/// The role: one icon, then the process ends.
enum PermissionDragPanel {
	static let flag = "--permission-drag-panel"

	static func handles(arguments: [String]) -> Bool {
		arguments.count > 1 && arguments[1] == flag
	}

	/// Writes why the role stops to its standard error, which the assistant logs.
	static func report(_ message: String) {
		FileHandle.standardError.write(Data((message + "\n").utf8))
	}

	/// Shows the icon and runs until the parent lets go; never returns.
	static func run(arguments: [String]) -> Int32 {
		guard let request = PermissionDragPanelRequest.parse(arguments) else { return 64 }
		guard FileManager.default.fileExists(atPath: request.appPath) else {
			report("no app at \(request.appPath)")
			return 66
		}
		let app = NSApplication.shared
		app.setActivationPolicy(.accessory)
		signal(SIGTERM, SIG_DFL)
		let controller = PermissionDragPanelController(request: request, parent: getppid())
		let quitOwner = PermissionDragPanelQuitOwner(passOn: { passQuitOn(to: request.launcherPid) })
		// Queued before run(): it runs inside the loop, once the application finished launching and AppKit
		// installed its own quit handler, which this one replaces.
		DispatchQueue.main.async {
			quitOwner.install()
			controller.show()
		}
		FileHandle.standardInput.readabilityHandler = { handle in
			let data = handle.availableData
			if data.isEmpty {
				report("the standard input closed")
				exit(0)
			}
			DispatchQueue.main.async { controller.feed(data) }
		}
		let delegate = PermissionDragPanelTerminationReporter()
		app.delegate = delegate
		app.run()
		report("the application run loop ended")
		withExtendedLifetime((controller, delegate, quitOwner)) {}
		return 0
	}

	/// Asks the launcher to quit, as the quit this process received meant.
	/// - Parameters:
	///   - launcherPid: The launcher the assistant named, if any.
	///   - application: Reads one running application.
	/// - Returns: Whether the launcher took the request.
	static func passQuitOn(to launcherPid: pid_t?,
		application: (pid_t) -> NSRunningApplication? = { NSRunningApplication(processIdentifier: $0) }) -> Bool {
		guard let launcherPid, let launcher = application(launcherPid) else { return false }
		// A pid can be reused once the launcher is gone: only the app's own launcher is asked.
		guard launcher.bundleIdentifier == kErgoptiBundleId else { return false }
		return launcher.terminate()
	}
}

/// Names a termination AppKit decided, which otherwise ends the role with 0 and no word.
final class PermissionDragPanelTerminationReporter: NSObject, NSApplicationDelegate {
	func applicationWillTerminate(_ notification: Notification) {
		PermissionDragPanel.report("macOS asked the application to terminate")
	}
}

/// Answers the quit requests of the role. It lives on the main thread, where Apple events are dispatched.
final class PermissionDragPanelQuitOwner: NSObject, @unchecked Sendable {
	private let passOn: () -> Bool

	/// - Parameter passOn: Asks the launcher to quit; false when no launcher took it.
	init(passOn: @escaping () -> Bool) {
		self.passOn = passOn
		super.init()
	}

	/// Replaces AppKit's quit handler.
	func install() {
		NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleQuit(_:withReplyEvent:)),
			forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEQuitApplication))
	}

	/// Answers one quit request. A quit the launcher took keeps the icon until its assistant lets go, so the
	/// assistant never sees an icon that exited by itself; any other ends the role.
	@objc func handleQuit(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
		if !passOn() { NSApplication.shared.terminate(nil) }
	}
}

/// The one panel of the role. Every member runs on the main queue: the input handler only hands its bytes over.
final class PermissionDragPanelController: @unchecked Sendable {
	private let parent: pid_t
	private let panel: NSPanel
	private var origin: CGPoint
	private var pending = ""

	init(request: PermissionDragPanelRequest, parent: pid_t) {
		self.parent = parent
		origin = request.origin
		let side = PermissionDragPanelPlacement.side
		panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: side, height: side),
			styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
		// Above the assistant window, which itself floats while Accessibility is missing.
		panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
		panel.hidesOnDeactivate = false
		panel.isOpaque = false
		panel.backgroundColor = .clear
		panel.hasShadow = false
		panel.becomesKeyOnlyIfNeeded = true
		panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
		let icon = NSWorkspace.shared.icon(forFile: request.appPath)
		icon.size = NSSize(width: side, height: side)
		panel.contentView = PermissionDragSourceView(appURL: URL(fileURLWithPath: request.appPath), icon: icon)
	}

	func show() {
		place(at: origin)
		panel.orderFrontRegardless()
		watchParent()
	}

	/// Reads the moves the assistant sent, one « at x,y » line each.
	/// - Parameter data: Bytes from the standard input.
	func feed(_ data: Data) {
		pending += String(decoding: data, as: UTF8.self)
		while let end = pending.firstIndex(of: "\n") {
			let line = pending[..<end]
			if let point = PermissionDragPanelPlacement.move(line) {
				place(at: point)
			} else {
				PermissionDragPanel.report("ignored input line: \(line)")
			}
			pending = String(pending[pending.index(after: end)...])
		}
	}

	/// Moves the icon over the row's slot.
	func place(at point: CGPoint) {
		origin = point
		let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
		let frame = PermissionDragPanelPlacement.frame(topLeft: point, primaryHeight: primaryHeight)
		if panel.frame != frame { panel.setFrame(frame, display: true) }
	}

	/// Ends the process with its parent.
	private func watchParent() {
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
			if getppid() != parent {
				PermissionDragPanel.report("the parent process is gone")
				exit(0)
			}
			watchParent()
		}
	}
}
