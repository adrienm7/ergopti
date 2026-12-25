// tools/mutation/swift/shims/CoreFoundationShim/CoreFoundationShim.swift
//
// MODULE: CoreFoundationShim
// DESCRIPTION:
// The toolchain ships the real CoreFoundation for Linux, but `as CFString` needs
// the Objective-C bridge. Naming the CF types by their Foundation counterparts
// keeps those casts; type identity still comes from the real CFGetTypeID. Only
// the import line of the copied sources is renamed, since the real module keeps
// its own name.

import CoreFoundation
@_exported import Foundation
import NeedsMac

public typealias CFTypeRef = AnyObject
public typealias CFTypeID = UInt
public typealias CFString = NSString
public typealias CFDictionary = NSDictionary
public typealias CFArray = NSArray
public typealias CFData = NSData
public typealias CFURL = NSURL
public typealias CFBoolean = NSNumber
public typealias CFError = NSError
public typealias CFAllocator = AnyObject
public typealias CFIndex = Int
public typealias OSStatus = Int32

public func CFGetTypeID(_ value: AnyObject) -> CFTypeID { CoreFoundation.CFGetTypeID(value) }
public func CFBooleanGetTypeID() -> CFTypeID { CoreFoundation.CFBooleanGetTypeID() }
public func CFDataGetLength(_ data: CFData) -> Int { data.length }
public func CFDataGetBytePtr(_ data: CFData) -> UnsafePointer<UInt8>? {
	data.length == 0 ? nil : data.bytes.assumingMemoryBound(to: UInt8.self)
}
public func CFErrorGetCode(_ error: CFError) -> Int { error.code }
public let kCFBooleanTrue: CFBoolean! = NSNumber(value: true)
public let kCFBooleanFalse: CFBoolean! = NSNumber(value: false)

public typealias CFMutableData = NSMutableData
public struct CFRange { public var location: Int, length: Int; public init(location: Int, length: Int) { self.location = location; self.length = length } }
public func CFStringGetTypeID() -> CFTypeID { CoreFoundation.CFStringGetTypeID() }
public func CFBooleanGetValue(_ value: CFBoolean) -> Bool { value.boolValue }
public func CFEqual(_ left: AnyObject?, _ right: AnyObject?) -> Bool { CoreFoundation.CFEqual(left, right) }
public func CFDataCreate(_ allocator: CFAllocator?, _ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CFData! {
	NSData(bytes: bytes, length: count)
}
public func CFDataCreateMutableCopy(_ allocator: CFAllocator?, _ capacity: Int, _ data: CFData) -> CFMutableData! {
	NSMutableData(data: data as Data)
}
public func CFDataReplaceBytes(_ data: CFMutableData, _ range: CFRange, _ bytes: UnsafePointer<UInt8>?, _ count: Int) {
	data.replaceBytes(in: NSRange(location: range.location, length: range.length), withBytes: bytes, length: count)
}

// ===== Preferences =====
//
// The toolchain's CoreFoundation keeps the domains in files under HOME, with the same calls and scopes. Each
// function only renames the string type, whose objects are the same.

private typealias NativeString = CoreFoundation.CFString
private func native(_ text: CFString) -> NativeString { unsafeBitCast(text, to: NativeString.self) }
public let kCFPreferencesCurrentUser = unsafeBitCast(CoreFoundation.kCFPreferencesCurrentUser, to: CFString.self)
public let kCFPreferencesAnyHost = unsafeBitCast(CoreFoundation.kCFPreferencesAnyHost, to: CFString.self)
public func CFPreferencesCopyAppValue(_ key: CFString, _ application: CFString) -> AnyObject? {
	CoreFoundation.CFPreferencesCopyAppValue(native(key), native(application))
}
public func CFPreferencesCopyValue(_ key: CFString, _ application: CFString, _ user: CFString, _ host: CFString) -> AnyObject? {
	CoreFoundation.CFPreferencesCopyValue(native(key), native(application), native(user), native(host))
}
public func CFPreferencesCopyKeyList(_ application: CFString, _ user: CFString, _ host: CFString) -> CFArray? {
	CoreFoundation.CFPreferencesCopyKeyList(native(application), native(user), native(host)).map { unsafeBitCast($0, to: CFArray.self) }
}
public func CFPreferencesSetValue(_ key: CFString, _ value: AnyObject?, _ application: CFString, _ user: CFString, _ host: CFString) {
	CoreFoundation.CFPreferencesSetValue(native(key), value, native(application), native(user), native(host))
}
@discardableResult public func CFPreferencesSynchronize(_ application: CFString, _ user: CFString, _ host: CFString) -> Bool {
	CoreFoundation.CFPreferencesSynchronize(native(application), native(user), native(host))
}
@discardableResult public func CFPreferencesAppSynchronize(_ application: CFString) -> Bool {
	CoreFoundation.CFPreferencesAppSynchronize(native(application))
}

// ===== Run loop: only native event sources feed it here =====

public final class CFRunLoop {}
public final class CFRunLoopSource {}
public struct CFRunLoopMode: Sendable { public static let defaultMode = CFRunLoopMode() }
public func CFRunLoopGetCurrent() -> CFRunLoop { needsMac() }
public func CFRunLoopAddSource(_ loop: CFRunLoop, _ source: CFRunLoopSource, _ mode: CFRunLoopMode) { needsMac() }
public func CFRunLoopRemoveSource(_ loop: CFRunLoop, _ source: CFRunLoopSource, _ mode: CFRunLoopMode) { needsMac() }
public func CFRunLoopSourceInvalidate(_ source: CFRunLoopSource) { needsMac() }
@discardableResult public func CFRunLoopRunInMode(_ mode: CFRunLoopMode, _ seconds: Double, _ once: Bool) -> Int32 { needsMac() }

// ===== AppleScript, part of Foundation on macOS =====

public final class NSAppleScript {
	public static let errorNumber = "NSAppleScriptErrorNumber"
	public static let errorMessage = "NSAppleScriptErrorMessage"
	public init?(source: String) { needsMac("NSAppleScript.init(source:)") }
	public func executeAndReturnError(_ error: UnsafeMutablePointer<NSDictionary?>?) -> NSAppleEventDescriptor { needsMac() }
}
public final class NSAppleEventDescriptor { public var stringValue: String? { needsMac() } }

// ===== Foundation members the open-source port leaves out =====

public extension ProcessInfo {
	struct ActivityOptions: OptionSet, Sendable {
		public let rawValue: UInt64
		public init(rawValue: UInt64) { self.rawValue = rawValue }
		/// NSProcessInfo.h: 0x00FFFFFF without NSActivityIdleSystemSleepDisabled (1 << 20).
		public static let userInitiatedAllowingIdleSystemSleep = ActivityOptions(rawValue: 0x00EF_FFFF)
	}
	/// Holds off App Nap and idle sleep, which Linux never applies to a process: the token is all there is.
	func beginActivity(options: ActivityOptions, reason: String) -> NSObjectProtocol { NSObject() }
	func endActivity(_ activity: NSObjectProtocol) {}
}
public extension FileManager {
	func trashItem(at url: URL, resultingItemURL: UnsafeMutablePointer<NSURL?>?) throws { needsMac() }
}
