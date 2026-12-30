// tools/mutation/swift/shims/CoreText/CoreText.swift
//
// MODULE: CoreText
// DESCRIPTION:
// Font registration; there is no Core Text session on Linux.

@_exported import CoreFoundationShim
import NeedsMac

public enum CTFontManagerScope { case process, user, session, persistent }
public func CTFontManagerRegisterFontsForURL(_ url: CFURL, _ scope: CTFontManagerScope, _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Bool { needsMac() }
public func CTFontManagerUnregisterFontsForURL(_ url: CFURL, _ scope: CTFontManagerScope, _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Bool { needsMac() }
