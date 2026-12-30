// tools/mutation/swift/shims/ApplicationServices/ApplicationServices.swift
//
// MODULE: ApplicationServices
// DESCRIPTION:
// Accessibility trust, a macOS privacy grant.

@_exported import CoreFoundationShim
import NeedsMac

public var kAXTrustedCheckOptionPrompt: Unmanaged<CFString> { needsMac() }
public func AXIsProcessTrustedWithOptions(_ options: CFDictionary?) -> Bool { needsMac() }
