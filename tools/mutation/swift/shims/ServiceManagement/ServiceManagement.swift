// tools/mutation/swift/shims/ServiceManagement/ServiceManagement.swift
//
// MODULE: ServiceManagement
// DESCRIPTION:
// Background Items: status values of SMAppService.h, error codes of SMErrors.h.

@_exported import Foundation
import NeedsMac

public let kSMErrorInvalidSignature = 3
public let kSMErrorAuthorizationFailure = 4
public let kSMErrorLaunchDeniedByUser = 11

public final class SMAppService {
	public enum Status: Int, Sendable { case notRegistered, enabled, requiresApproval, notFound }
	private init() {}
	public static var mainApp: SMAppService { needsMac() }
	public static func agent(plistName: String) -> SMAppService { needsMac() }
	public static func openSystemSettingsLoginItems() { needsMac() }
	public var status: Status { needsMac() }
	public func register() throws { needsMac() }
	public func unregister() throws { needsMac() }
}
