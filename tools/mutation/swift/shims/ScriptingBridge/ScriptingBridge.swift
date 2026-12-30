// tools/mutation/swift/shims/ScriptingBridge/ScriptingBridge.swift
//
// MODULE: ScriptingBridge
// DESCRIPTION:
// Apple event proxies; no script target exists on Linux.

import Carbon
import CoreFoundationShim
import NeedsMac

public protocol SBApplicationDelegate: AnyObject {}
open class SBObject: NSObject { public func value(forKey key: String) -> Any? { needsMac() } }
public final class SBElementArray: SBObject {
	public var count: Int { needsMac() }
	public func object(at index: Int) -> Any { needsMac() }
	public func object(withID identifier: Any) -> Any { needsMac() }
}
public final class SBApplication: SBObject {
	public weak var delegate: SBApplicationDelegate?
	public var timeout = 0
	public init?(bundleIdentifier: String) { needsMac("SBApplication.init(bundleIdentifier:)") }
}
