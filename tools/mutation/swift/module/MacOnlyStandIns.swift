// tools/mutation/swift/module/MacOnlyStandIns.swift
//
// Compiled into the launcher's scratch module so the remaining files resolve the
// names of the declarations split.json leaves out. Every one stops the process:
// none of them can satisfy a test.

import AppKit
import Darwin
import NeedsMac

/// The window of UpdatePromptPanel.swift, built on NSPanel.
@MainActor final class UpdatePromptPanel: UpdatePromptPresenting {
	nonisolated init() { needsMac("UpdatePromptPanel.init") }
	func present(_ prompt: UpdatePrompt, activate: Bool, onChoice: @escaping (Int?) -> Void) { needsMac() }
	func showProgress(_ text: UpdateProgressText, fraction: Double?, onCancel: (() -> Void)?, onClose: (() -> Void)?) { needsMac() }
	func bringToFront() { needsMac() }
	func closeAll() { needsMac() }
}

/// The run loop of PermissionDragPanel.swift.
extension PermissionDragPanel {
	static func run(arguments: [String]) -> Int32 { needsMac("PermissionDragPanel.run") }
}

/// ScreenVisionWorker.swift: ImageIO, Core Graphics and Vision. main.swift asks each role in turn, so this one
/// recognizes its flag and lets the roles after it answer.
enum ScreenVisionWorker {
	static func handles(arguments: [String]) -> Bool { arguments.count == 2 && arguments[1] == "--screen-vision" }
	static func run(arguments: [String]) -> Int32 { needsMac("ScreenVisionWorker.run") }
}

/// The C inheritance callback hands over the platform's own handle, a pointer on
/// macOS and a structure here. Only a suspended macOS spawn ever invokes it.
extension OwnedRuntimeInstalledPeerOwner.CLIImageLease {
	func installLifecycleInheritance(actions: inout posix_spawn_file_actions_t) throws { needsMac() }
}
extension OwnedRuntimeInstalledPeerOwner.ConsoleImageLease {
	func installLifecycleInheritance(actions: inout posix_spawn_file_actions_t) throws { needsMac() }
}
