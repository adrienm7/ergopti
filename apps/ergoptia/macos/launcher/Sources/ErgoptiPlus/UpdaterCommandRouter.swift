// apps/ergoptia/macos/launcher/Sources/ErgoptiPlus/UpdaterCommandRouter.swift
//
// Routes the embedded Hammerspoon menu commands to the one retained Sparkle
// updater and to the update-channel feed. Strict URL matching keeps the
// external scheme from becoming a general command surface: the only accepted
// paths are /check, /check/<channel>, /install/<channel>/<tag> and
// /channel/<channel>, for a channel of the shared registry
// (kUpdateChannelFeeds, generated from channels.json). A check lets Sparkle
// offer what it finds; an install is the same check for a release the user
// already chose in the menu, which the user driver then installs with no
// second prompt (field report 2026-12-20).

import Foundation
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

	/// Creates inert state before AppKit enters its main-actor delegate callbacks.
	/// - Parameter knownChannels: Channel ids a command may name.
	nonisolated init(knownChannels: Set<String> = Set(kUpdateChannelFeeds.keys)) {
		self.knownChannels = knownChannels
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
	/// /install/<channel>/<tag> and /channel/<channel> under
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
		guard components.first == "" else { return false }
		let command = Array(components.dropFirst())
		if command == ["check"] {
			requestCheck(consentedVersion: nil)
			return true
		}
		if command.count == 3, command[0] == "install" {
			guard knownChannels.contains(command[1]), Self.isReleaseTag(command[2]) else { return false }
			select(command[1])
			// Sparkle compares the appcast's short version, which has no "v".
			requestCheck(consentedVersion: String(command[2].dropFirst()))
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
