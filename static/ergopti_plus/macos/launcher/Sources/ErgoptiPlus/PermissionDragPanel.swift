// Sources/ErgoptiPlus/PermissionDragPanel.swift

// ==============================================================================
// MODULE: Permission Drag Panel
// DESCRIPTION:
// A small floating panel shown beside System Settings while the permissions
// assistant guides one privacy grant. It holds the app's icon, which the user
// drags straight into the permission list, a one-line instruction and an
// animated arrow pointing at the list.
//
// FEATURES & RATIONALE:
// 1. Drag instead of +: the privacy lists of System Settings accept an app
//    dropped from Finder. The icon is a dragging source whose pasteboard item
//    is the file URL of the app bundle, so the drop adds exactly the bundle
//    the user would otherwise pick with + and Cmd+Shift+G.
// 2. Beside the list: the panel follows the System Settings window, read by
//    its owner's bundle identifier from the window list (bounds only, which
//    needs no Screen Recording grant), and sits at its side; with no Settings
//    window it waits at the right of the main screen.
// 3. Never steals focus: a non-activating floating panel of an accessory
//    process. The click that starts the drag is accepted without first
//    activating the panel.
// 4. Owned by its parent: the Hammerspoon runtime starts the role and keeps
//    its standard input open. End of input, a parent that is gone, SIGTERM or
//    the panel's close button end the process, so no panel outlives its owner.
// ==============================================================================

import AppKit
import QuartzCore

/// The arguments of one panel.
struct PermissionDragPanelRequest: Equatable {
	let appPath: String
	let hint: String
	let name: String

	/// Parses `--permission-drag-panel --app <path> --hint <text> --name <text>`.
	static func parse(_ arguments: [String]) -> PermissionDragPanelRequest? {
		guard arguments.count == 8, arguments[1] == PermissionDragPanel.flag else { return nil }
		var values: [String: String] = [:]
		var index = 2
		while index + 1 < arguments.count {
			let key = arguments[index]
			guard ["--app", "--hint", "--name"].contains(key), values[key] == nil else { return nil }
			values[key] = arguments[index + 1]
			index += 2
		}
		guard let app = values["--app"], app.hasPrefix("/"), app.hasSuffix(".app"),
			let hint = values["--hint"], !hint.isEmpty, let name = values["--name"], !name.isEmpty
		else { return nil }
		return PermissionDragPanelRequest(appPath: app, hint: hint, name: name)
	}
}

/// Where the panel goes, in Cocoa screen coordinates (origin bottom left).
enum PermissionDragPanelPlacement {
	static let gap: CGFloat = 12

	/// Beside the Settings window: on its right when there is room, else on its
	/// left, else over its lower right corner; vertically centred on it and kept
	/// inside the screen. Without a Settings window, at the right of the screen.
	static func frame(panel size: CGSize, settings: CGRect?, screen: CGRect) -> CGRect {
		guard let settings = settings else {
			return CGRect(x: screen.maxX - size.width - gap * 3, y: screen.midY - size.height / 2,
				width: size.width, height: size.height)
		}
		var x: CGFloat
		if settings.maxX + gap + size.width <= screen.maxX {
			x = settings.maxX + gap
		} else if settings.minX - gap - size.width >= screen.minX {
			x = settings.minX - gap - size.width
		} else {
			x = settings.maxX - size.width - gap
		}
		var y = settings.midY - size.height / 2
		x = min(max(x, screen.minX), screen.maxX - size.width)
		y = min(max(y, screen.minY), screen.maxY - size.height)
		return CGRect(x: x, y: y, width: size.width, height: size.height)
	}

	/// Converts a window-list rectangle (origin top left of the primary screen)
	/// into Cocoa coordinates.
	static func cocoa(fromWindowList rect: CGRect, primaryHeight: CGFloat) -> CGRect {
		CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
	}

	/// Whether the panel sits to the right of the Settings window, so the arrow
	/// points left at the list; otherwise it points right.
	static func pointsLeft(panel: CGRect, settings: CGRect?) -> Bool {
		guard let settings = settings else { return true }
		return panel.minX >= settings.midX
	}
}

/// The app icon the user drags: its pasteboard item is the bundle's file URL.
final class PermissionDragSourceView: NSView, NSDraggingSource {
	private let appURL: URL
	private let icon: NSImage

	init(appURL: URL, icon: NSImage) {
		self.appURL = appURL
		self.icon = icon
		super.init(frame: NSRect(x: 0, y: 0, width: 72, height: 72))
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

/// The role: one panel, then the process ends.
enum PermissionDragPanel {
	static let flag = "--permission-drag-panel"
	static let systemSettingsBundle = "com.apple.systempreferences"
	static let panelSize = CGSize(width: 300, height: 128)

	static func handles(arguments: [String]) -> Bool {
		arguments.count > 1 && arguments[1] == flag
	}

	/// The Settings window's frame in Cocoa coordinates, or nil when none is on screen.
	@MainActor
	static func settingsFrame() -> CGRect? {
		let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: systemSettingsBundle)
			.map { $0.processIdentifier })
		guard !pids.isEmpty,
			let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
				kCGNullWindowID) as? [[String: Any]],
			let primary = NSScreen.screens.first
		else { return nil }
		for window in windows {
			guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
				(window[kCGWindowLayer as String] as? Int) == 0,
				let bounds = window[kCGWindowBounds as String] as? [String: CGFloat],
				let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
				rect.width > 200, rect.height > 200
			else { continue }
			return PermissionDragPanelPlacement.cocoa(fromWindowList: rect, primaryHeight: primary.frame.height)
		}
		return nil
	}

	/// Shows the panel and runs until the parent lets go; never returns.
	@MainActor
	static func run(arguments: [String]) -> Int32 {
		guard let request = PermissionDragPanelRequest.parse(arguments) else { return 64 }
		guard FileManager.default.fileExists(atPath: request.appPath) else { return 66 }
		let app = NSApplication.shared
		app.setActivationPolicy(.accessory)
		signal(SIGTERM, SIG_DFL)
		let controller = PermissionDragPanelController(request: request, parent: getppid())
		controller.show()
		FileHandle.standardInput.readabilityHandler = { handle in
			if handle.availableData.isEmpty { exit(0) }
		}
		app.run()
		withExtendedLifetime(controller) {}
		return 0
	}
}

/// The one panel of the role and its follow loop.
@MainActor
final class PermissionDragPanelController {
	private let request: PermissionDragPanelRequest
	private let parent: pid_t
	private let panel: NSPanel
	private let arrow = NSImageView(frame: NSRect(x: 104, y: 12, width: 28, height: 22))
	private var pointingLeft: Bool?

	init(request: PermissionDragPanelRequest, parent: pid_t) {
		self.request = request
		self.parent = parent
		let size = PermissionDragPanel.panelSize
		panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
			styleMask: [.nonactivatingPanel, .titled, .closable, .fullSizeContentView, .utilityWindow],
			backing: .buffered, defer: false)
		panel.titlebarAppearsTransparent = true
		panel.titleVisibility = .hidden
		panel.level = .floating
		panel.hidesOnDeactivate = false
		panel.isMovableByWindowBackground = true
		panel.becomesKeyOnlyIfNeeded = true
		panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

		let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
		background.material = .popover
		background.state = .active
		background.autoresizingMask = [.width, .height]
		panel.contentView = background

		let icon = NSWorkspace.shared.icon(forFile: request.appPath)
		icon.size = NSSize(width: 72, height: 72)
		let source = PermissionDragSourceView(appURL: URL(fileURLWithPath: request.appPath), icon: icon)
		source.frame = NSRect(x: 18, y: 34, width: 72, height: 72)
		background.addSubview(source)

		let name = NSTextField(labelWithString: request.name)
		name.alignment = .center
		name.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
		name.frame = NSRect(x: 6, y: 12, width: 96, height: 18)
		background.addSubview(name)

		let hint = NSTextField(wrappingLabelWithString: request.hint)
		hint.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
		hint.frame = NSRect(x: 104, y: 40, width: size.width - 116, height: 64)
		background.addSubview(hint)

		arrow.wantsLayer = true
		arrow.contentTintColor = .controlAccentColor
		background.addSubview(arrow)
	}

	func show() {
		place()
		panel.orderFrontRegardless()
		follow()
	}

	/// Moves the panel beside Settings and turns the arrow toward the list.
	private func place() {
		let size = PermissionDragPanel.panelSize
		let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
		let settings = PermissionDragPanel.settingsFrame()
		let frame = PermissionDragPanelPlacement.frame(panel: size, settings: settings, screen: screen)
		if panel.frame != frame { panel.setFrame(frame, display: true) }
		let left = PermissionDragPanelPlacement.pointsLeft(panel: frame, settings: settings)
		guard left != pointingLeft else { return }
		pointingLeft = left
		arrow.image = NSImage(systemSymbolName: left ? "arrow.left" : "arrow.right", accessibilityDescription: nil)
		let nudge = CABasicAnimation(keyPath: "transform.translation.x")
		nudge.duration = 0.6
		nudge.autoreverses = true
		nudge.repeatCount = .infinity
		nudge.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
		nudge.fromValue = 0
		nudge.toValue = left ? -8 : 8
		arrow.layer?.removeAllAnimations()
		arrow.layer?.add(nudge, forKey: "nudge")
	}

	/// Follows Settings twice a second; ends the process with its parent or its panel.
	private func follow() {
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
			if getppid() != parent || !panel.isVisible { exit(0) }
			place()
			follow()
		}
	}
}
