// tools/mutation/swift/shims/Sparkle/Sparkle.swift
//
// MODULE: Sparkle
// DESCRIPTION:
// Types and numeric values of Sparkle 2.9.5's public headers (SUErrors.h, SPUUserUpdateState.h,
// SUConstants.m). The updater itself never runs here.

@_exported import Foundation
import NeedsMac

public let SUSparkleErrorDomain = "SUSparkleErrorDomain"
public let SPUNoUpdateFoundReasonKey = "SUNoUpdateFoundReason"
public enum SUError: Int32, Sendable {
	case appcastParseError = 1000, noUpdateError = 1001, appcastError = 1002, runningFromDiskImageError = 1003
	case resumeAppcastError = 1004, runningTranslocated = 1005
	case downloadError = 2001, unarchivingError = 3000, signatureError = 3001, validationError = 3002
}
public enum SPUUserUpdateChoice: Int, Sendable { case skip, install, dismiss }
public enum SPUUserUpdateStage: Int, Sendable { case notDownloaded, downloaded, installing }

public final class SPUUserUpdateState: NSObject {
	private override init() {}
	public var stage: SPUUserUpdateStage { needsMac() }
	public var userInitiated: Bool { needsMac() }
}
public final class SUAppcastItem: NSObject {
	private override init() {}
	public var displayVersionString: String { needsMac() }
	public var isInformationOnlyUpdate: Bool { needsMac() }
}
public final class SPUDownloadData: NSObject { private override init() {} }
public final class SPUUpdatePermissionRequest: NSObject { public init(systemProfile: [[String: String]]) {} }
public final class SUUpdatePermissionResponse: NSObject {
	public let automaticUpdateChecks: Bool
	/// Nil: the initializer used here records no choice.
	public let automaticUpdateDownloading: NSNumber? = nil
	public let sendSystemProfile: Bool
	public init(automaticUpdateChecks: Bool, sendSystemProfile: Bool) {
		self.automaticUpdateChecks = automaticUpdateChecks
		self.sendSystemProfile = sendSystemProfile
	}
}

@MainActor public protocol SPUUserDriver: AnyObject {}
public protocol SPUUpdaterDelegate: AnyObject {}
@MainActor public final class SPUUpdater: NSObject {
	public init(hostBundle: Bundle, applicationBundle: Bundle, userDriver: SPUUserDriver, delegate: SPUUpdaterDelegate?) { needsMac("SPUUpdater.init") }
	public var automaticallyChecksForUpdates: Bool { get { needsMac() } set { needsMac() } }
	public var automaticallyDownloadsUpdates: Bool { get { needsMac() } set { needsMac() } }
	public var allowsAutomaticUpdates: Bool { needsMac() }
	public func start() throws { needsMac() }
	public func checkForUpdates() { needsMac() }
}
