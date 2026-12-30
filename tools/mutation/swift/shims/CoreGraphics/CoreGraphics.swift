// tools/mutation/swift/shims/CoreGraphics/CoreGraphics.swift
//
// MODULE: CoreGraphics
// DESCRIPTION:
// Screen capture consent calls; the geometry types come from Foundation.

@_exported import Foundation
import NeedsMac

public func CGPreflightScreenCaptureAccess() -> Bool { needsMac() }
@discardableResult public func CGRequestScreenCaptureAccess() -> Bool { needsMac() }
