// apps/ergoptia/src/macos/launcher/Sources/ErgoptiPlus/UpdaterCommandRouter.swift
//
// Routes the embedded Hammerspoon menu commands to the one retained Sparkle
// updater and to the update-channel feed. Strict URL matching keeps the
// external scheme from becoming a general command surface: the only accepted
// paths are /check, /check/<channel>, /install/<channel>/<tag>/<token> and
// /channel/<channel>, for a channel of the shared registry
// (kUpdateChannelFeeds, generated from channels.json). A check lets Sparkle
// offer what it finds; an install is the same check for a release the user
// already chose in the menu, which the user driver then installs with no
// second prompt (field report 2026-12-20). Any process may open the scheme,
// so an install consents only with this launch's consent token, which only
// the embedded runtime received (its child environment); without it Sparkle
// asks as for a plain check.

import Foundation
import Security
import Sparkle

@MainActor
protocol UpdateChecking: AnyObject {
	func checkForUpdates()
}

/// Receives the channel the menu subscribed to, before any check it precedes.
protocol UpdateChannelSelecting: AnyObject {
	func selectChannel(_ channel: String)
}

/// Receives the release the user chose before the check that installs it,
/// or nil before a plain check, so an earlier choice never outlives its check.
@MainActor
protocol UpdateInstallConsenting: AnyObject {
	func consentToInstall(version: String?)
}

extension SPUUpdater: UpdateChecking {}

/// URL scheme of the menu's updater commands, as the bundle declares it
/// (the macOS app build script) and update_launcher.lua sends it. The
/// router's one spelling, so its tests build their URLs from it.
let kUpdaterCommandScheme = "ergoptiplus"

/// Child environment variable that hands the embedded runtime this launch's
/// update consent token (launcherChildEnvironment, launcher_environment.lua).
let kUpdateConsentTokenEnvironment = Identifiers.MacosHost.updateConsentTokenEnv

/// The per-launch secret an install command must carry to skip Sparkle's
/// prompt: lowercase hexadecimal of [adapters] update_consent_token_characters
/// characters, drawn from the system random generator.
struct UpdateConsentToken: Sendable {
	private static let hexDigits: Set<Character> = Set("0123456789abcdef")

	/// The token text the child environment carries.
	let value: String

	/// Admits only a well-formed token, so a test or the launcher cannot hold a weak one.
	/// - Parameter value: Candidate token text.
	init?(value: String) {
		guard Self.isWellFormed(value) else { return nil }
		self.value = value
	}

	/// Draws a fresh token, or nil when the system random generator fails.
	/// - Parameter fill: Injectable random source; returns errSecSuccess once it filled the buffer.
	static func generate(
		fill: (inout [UInt8]) -> OSStatus = { SecRandomCopyBytes(kSecRandomDefault, $0.count, &$0) }
	) -> UpdateConsentToken? {
		var bytes = [UInt8](repeating: 0, count: LauncherLimits.updateConsentTokenCharacters / 2)
		guard fill(&bytes) == errSecSuccess else { return nil }
		return UpdateConsentToken(value: bytes.map { String(format: "%02x", $0) }.joined())
	}

	/// Whether a path component has the token's exact shape.
	/// - Parameter value: Candidate component.
	static func isWellFormed(_ value: String) -> Bool {
		value.count == LauncherLimits.updateConsentTokenCharacters && value.allSatisfy { hexDigits.contains($0) }
	}

	/// Compares in time independent of where the texts differ.
	/// - Parameter candidate: Token an install command carried.
	func admits(_ candidate: String) -> Bool {
		let expected = Array(value.utf8)
		let offered = Array(candidate.utf8)
		guard expected.count == offered.count else { return false }
		var difference: UInt8 = 0
		for index in expected.indices { difference |= expected[index] ^ offered[index] }
		return difference == 0
	}
}

private let releaseTagDigits: Set<Character> = Set("0123456789")
private let releaseTagCharacters: Set<Character> =
	Set("0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ.-")

@MainActor
final class UpdaterCommandRouter {
	private weak var updateChecker: UpdateChecking?
	private weak var channelSelector: UpdateChannelSelecting?
	private weak var installConsent: UpdateInstallConsenting?
	private var hasPendingCheck = false
	private var pendingChannel: String?
	/// The consent of the last coalesced check: a version, or nil for a plain check.
	private var pendingConsent: String?
	private let knownChannels: Set<String>
	private let consentToken: UpdateConsentToken?
	private let log: (String) -> Void

	/// Creates inert state before AppKit enters its main-actor delegate callbacks.
	/// - Parameters:
	///   - knownChannels: Channel ids a command may name.
	///   - consentToken: This launch's token, or nil when none could be drawn: every install then asks.
	///   - log: Receives why an install command was not consented.
	nonisolated init(knownChannels: Set<String> = Set(kUpdateChannelFeeds.keys), consentToken: UpdateConsentToken?,
					 log: @escaping (String) -> Void) {
		self.knownChannels = knownChannels
		self.consentToken = consentToken
		self.log = log
	}

	/// The token the embedded runtime receives, nil when the launcher holds none.
	nonisolated var childConsentToken: String? { consentToken?.value }

	/// A command's path for the launcher log, with an install's token replaced.
	/// - Parameter url: An accepted command.
	nonisolated static func loggedPath(_ url: URL) -> String {
		let components = url.path.split(separator: "/", omittingEmptySubsequences: false)
		guard components.count == 5, components[1] == "install" else { return url.path }
		return components.dropLast().joined(separator: "/") + "/<token>"
	}

	/// Binds the launcher-owned controller, feed and user driver, then drains
	/// one coalesced request: the channel first, so a check it preceded reads
	/// that channel, and the consent before the check it belongs to.
	func bind(_ updateChecker: UpdateChecking, channelSelector: UpdateChannelSelecting,
			  installConsent: UpdateInstallConsenting) {
		self.updateChecker = updateChecker
		self.channelSelector = channelSelector
		self.installConsent = installConsent
		if let channel = pendingChannel {
			pendingChannel = nil
			channelSelector.selectChannel(channel)
		}
		guard hasPendingCheck else { return }
		hasPendingCheck = false
		let consent = pendingConsent
		pendingConsent = nil
		installConsent.consentToInstall(version: consent)
		updateChecker.checkForUpdates()
	}

	/// Whether a path component is a release tag: "v", a digit, then only
	/// letters, digits, dots and hyphens, at most [adapters] release_tag_characters
	/// characters (LauncherLimits). Mirrors
	/// RELEASE_TAG_PATTERN in updater/adapters/update_launcher.lua.
	nonisolated static func isReleaseTag(_ value: String) -> Bool {
		let characters = Array(value)
		guard characters.count >= 2, characters.count <= LauncherLimits.releaseTagCharacters, characters[0] == "v",
			  releaseTagDigits.contains(characters[1]) else { return false }
		return characters.dropFirst().allSatisfy { releaseTagCharacters.contains($0) }
	}

	/// Accepts only the updater host's /check, /check/<channel>,
	/// /install/<channel>/<tag>/<token> and /channel/<channel> under
	/// kUpdaterCommandScheme, with no authority modifiers.
	@discardableResult
	func route(_ url: URL) -> Bool {
		guard url.scheme == kUpdaterCommandScheme,
			url.host == "updater",
			url.user == nil,
			url.password == nil,
			url.port == nil,
			url.query == nil,
			url.fragment == nil else {
			return false
		}
		// URL.path can remove a directory-style trailing slash. Commands require
		// the exact encoded path, including empty components and escaped bytes.
		guard let commandPath = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath else {
			return false
		}
		let components = commandPath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
		// The path of a URL that names a host is empty or starts with a slash.
		let command = Array(components.dropFirst())
		if command == ["check"] {
			requestCheck(consentedVersion: nil)
			return true
		}
		if command.count == 4, command[0] == "install" {
			guard knownChannels.contains(command[1]), Self.isReleaseTag(command[2]),
				  UpdateConsentToken.isWellFormed(command[3]) else { return false }
			select(command[1])
			// Sparkle compares the appcast's short version, which has no "v".
			let version = String(command[2].dropFirst())
			if consentToken?.admits(command[3]) == true {
				requestCheck(consentedVersion: version)
			} else {
				// Another process may open the scheme: the user decides in Sparkle's prompt.
				log("WARNING: install command for \(version) carried no valid consent token; Sparkle asks.")
				requestCheck(consentedVersion: nil)
			}
			return true
		}
		guard command.count == 2, knownChannels.contains(command[1]) else { return false }
		switch command[0] {
		case "check":
			select(command[1])
			requestCheck(consentedVersion: nil)
			return true
		case "channel":
			select(command[1])
			return true
		default:
			return false
		}
	}

	private func select(_ channel: String) {
		if let channelSelector {
			channelSelector.selectChannel(channel)
		} else {
			pendingChannel = channel
		}
	}

	private func requestCheck(consentedVersion: String?) {
		if let updateChecker, let installConsent {
			installConsent.consentToInstall(version: consentedVersion)
			updateChecker.checkForUpdates()
		} else {
			hasPendingCheck = true
			pendingConsent = consentedVersion
		}
	}
}
