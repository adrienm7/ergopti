// tools/mutation/swift/shims/AppKit/AppKit.swift
//
// MODULE: AppKit
// DESCRIPTION:
// The AppKit and ScriptingBridge types the launcher names. Plain values keep their
// fields; anything that talks to the window server or Launch Services stops the process.

@_exported import CoreFoundationShim
@_exported import DarwinShim
@_exported import Dispatch
import Carbon
import NeedsMac

// AppKit is annotated for preconcurrency clients: Swift 5 callers get no isolation errors.
@preconcurrency @MainActor public protocol NSApplicationDelegate: AnyObject {}

open class NSApplication: NSObject {
	public enum ActivationPolicy: Int, Sendable { case regular, accessory, prohibited }
	public enum TerminateReply: UInt, Sendable { case terminateCancel, terminateNow, terminateLater }
	public static let didFinishLaunchingNotification = Notification.Name("NSApplicationDidFinishLaunchingNotification")
	/// The object only identifies the application to its delegate; nothing is launched by naming it.
	public static let shared = NSApplication()
	public weak var delegate: NSApplicationDelegate?
	@discardableResult public func setActivationPolicy(_ policy: ActivationPolicy) -> Bool { needsMac() }
	public func activate(ignoringOtherApps: Bool) { needsMac() }
	public func terminate(_ sender: Any?) { needsMac() }
	public func reply(toApplicationShouldTerminate accepted: Bool) { needsMac() }
	public func run() { needsMac() }
}
public var NSApp: NSApplication! { NSApplication.shared }

open class NSRunningApplication: NSObject {
	public static var current: NSRunningApplication { needsMac() }
	public convenience init?(processIdentifier: pid_t) { needsMac("NSRunningApplication.init(processIdentifier:)") }
	public static func runningApplications(withBundleIdentifier identifier: String) -> [NSRunningApplication] { needsMac() }
	open var processIdentifier: pid_t { needsMac() }
	open var isTerminated: Bool { needsMac() }
	open var bundleURL: URL? { needsMac() }
	open var bundleIdentifier: String? { needsMac() }
	open var executableURL: URL? { needsMac() }
	@discardableResult open func terminate() -> Bool { needsMac() }
	@discardableResult open func forceTerminate() -> Bool { needsMac() }
}

public final class NSWorkspace {
	public final class OpenConfiguration: NSObject {
		// NSWorkspaceOpenConfiguration.h documents these initial values.
		public var activates = true
		public var addsToRecentItems = true
		public var promptsUserIfNeeded = true
		public var createsNewApplicationInstance = false
		public var environment: [String: String] = [:]
		public var arguments: [String] = []
	}
	public static let shared = NSWorkspace()
	public func urlForApplication(withBundleIdentifier identifier: String) -> URL? { needsMac() }
	public func openApplication(at url: URL, configuration: OpenConfiguration,
		completionHandler: ((NSRunningApplication?, Error?) -> Void)? = nil) { needsMac() }
	@discardableResult public func open(_ url: URL) -> Bool { needsMac() }
}

public final class NSAlert {
	public enum Style: UInt, Sendable { case warning, informational, critical }
	public init() { needsMac("NSAlert.init") }
	public var messageText = ""
	public var informativeText = ""
	public var alertStyle = Style.warning
	@discardableResult public func addButton(withTitle title: String) -> AnyObject { needsMac() }
	@discardableResult public func runModal() -> Int { needsMac() }
}

public final class DistributedNotificationCenter {
	public static func `default`() -> DistributedNotificationCenter { needsMac("DistributedNotificationCenter.default") }
	public func postNotificationName(_ name: NSNotification.Name, object: String?, userInfo: [AnyHashable: Any]?,
		deliverImmediately: Bool) { needsMac() }
}
