// tools/mutation/swift/shims/Carbon/Carbon.swift
//
// MODULE: Carbon
// DESCRIPTION:
// Constants and types of the keyboard and Apple event headers; each call stops the process.

@_exported import CoreFoundationShim
import NeedsMac

public let noErr: OSStatus = 0
public let procNotFound: Int = -600
public let ioErr: Int = -36
/// A four-character code, as the C headers spell these constants.
private func fourCharacters(_ text: StaticString) -> UInt32 {
	text.withUTF8Buffer { $0.reduce(0) { $0 << 8 | UInt32($1) } }
}

// Keyboards.h, UnicodeUtilities.h
public var kKeyboardJIS: Int { Int(fourCharacters("JIS ")) }
public var kKeyboardANSI: Int { Int(fourCharacters("ANSI")) }
public var kKeyboardISO: Int { Int(fourCharacters("ISO ")) }
public let kUCKeyActionDown = 0
public typealias UniChar = UInt16
// Events.h
public let shiftKey = 1 << 9
public let alphaLock = 1 << 10
public let optionKey = 1 << 11
public struct UCKeyboardTypeHeader {
	public var keyboardTypeFirst: UInt32 = 0, keyboardTypeLast: UInt32 = 0, keyModifiersToTableNumOffset: UInt32 = 0
	public var keyToCharTableIndexOffset: UInt32 = 0, keyStateRecordsIndexOffset: UInt32 = 0
	public var keyStateTerminatorsOffset: UInt32 = 0, keySequenceDataIndexOffset: UInt32 = 0
	public init() {}
}
public struct UCKeyboardLayout {
	public var keyLayoutHeaderFormat: UInt16 = 0, keyLayoutDataVersion: UInt16 = 0
	public var keyLayoutFeatureInfoOffset: UInt32 = 0, keyboardTypeCount: UInt32 = 0
	public var keyboardTypeList = UCKeyboardTypeHeader()
	public init() {}
}
public func UCKeyTranslate(_ layout: UnsafePointer<UCKeyboardLayout>, _ code: UInt16, _ action: UInt16, _ modifiers: UInt32,
	_ keyboardType: UInt32, _ options: UInt32, _ deadKeyState: UnsafeMutablePointer<UInt32>, _ capacity: Int,
	_ length: UnsafeMutablePointer<Int>, _ output: UnsafeMutablePointer<UInt16>) -> OSStatus { needsMac() }
public func KBGetLayoutType(_ keyboardType: Int16) -> UInt32 { needsMac() }
public func LMGetKbdType() -> UInt8 { needsMac() }

// TextInputSources.h
public final class TISInputSource {}
public let kTISPropertyInputSourceID: CFString = "TISPropertyInputSourceID"
public let kTISPropertyLocalizedName: CFString = "TISPropertyLocalizedName"
public let kTISPropertyUnicodeKeyLayoutData: CFString = "TISPropertyUnicodeKeyLayoutData"
public let kTISPropertyInputSourceIsEnabled: CFString = "TISPropertyInputSourceIsEnabled"
public let kTISPropertyInputSourceIsSelectCapable: CFString = "TISPropertyInputSourceIsSelectCapable"
public let kTISPropertyInputSourceIsSelected: CFString = "TISPropertyInputSourceIsSelected"
public func TISCopyCurrentKeyboardInputSource() -> Unmanaged<TISInputSource>! { needsMac() }
public func TISCreateInputSourceList(_ properties: CFDictionary?, _ includeAll: Bool) -> Unmanaged<CFArray>! { needsMac() }
public func TISGetInputSourceProperty(_ source: TISInputSource, _ key: CFString) -> UnsafeMutableRawPointer? { needsMac() }
public func TISSelectInputSource(_ source: TISInputSource) -> OSStatus { needsMac() }
public func TISEnableInputSource(_ source: TISInputSource) -> OSStatus { needsMac() }
public func TISDisableInputSource(_ source: TISInputSource) -> OSStatus { needsMac() }

// AppleEvents.h
public struct AppleEvent {}
public struct AEAddressDesc { public init() {} }
public var typeApplicationBundleID: UInt32 { fourCharacters("bund") }
public var typeWildCard: UInt32 { fourCharacters("****") }
public var kAECoreSuite: UInt32 { fourCharacters("core") }
public var kAEGetData: UInt32 { fourCharacters("getd") }
public func AECreateDesc(_ type: UInt32, _ bytes: UnsafeRawPointer?, _ count: Int, _ result: UnsafeMutablePointer<AEAddressDesc>) -> Int16 { needsMac() }
@discardableResult public func AEDisposeDesc(_ descriptor: UnsafeMutablePointer<AEAddressDesc>) -> Int16 { needsMac() }
public func AEDeterminePermissionToAutomateTarget(_ target: UnsafePointer<AEAddressDesc>, _ eventClass: UInt32,
	_ eventID: UInt32, _ askUser: Bool) -> OSStatus { needsMac() }
