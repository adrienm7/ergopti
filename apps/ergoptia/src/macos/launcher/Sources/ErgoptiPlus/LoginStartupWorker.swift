// Sources/ErgoptiPlus/LoginStartupWorker.swift

// ==============================================================================
// MODULE: Explicit Login Startup Settings
// DESCRIPTION:
// Registers the outer application, never its embedded keyboard driver. Merely
// starting or updating Ergopti does not register a login item or override consent.
// ==============================================================================

import Foundation
import ServiceManagement

/// Startup state is reported by macOS, including pending user approval.
enum LoginStartupState: String {
	case enabled, disabled, approval, unavailable
}

enum LoginStartupFailure: Error {
	case unconfirmed
}

/// Maps the macOS registration status to the state the driver reads.
/// `.notFound` means macOS holds no registration for this exact app, which an
/// in-place update or an ad hoc signature produces; registering is its cure, so
/// it reads as disabled and a toggle calls `register()` (field report
/// 2026-12-18: mapped to unavailable, the toggle returned before registering and
/// the driver logged « native settings query refused » at every start).
@available(macOS 13.0, *)
func loginStartupState(_ status: SMAppService.Status) -> LoginStartupState {
	switch status {
	case .enabled: return .enabled
	case .notRegistered, .notFound: return .disabled
	case .requiresApproval: return .approval
	@unknown default: return .unavailable
	}
}

/// Applies an explicit toggle through injectable operating-system boundaries.
func toggleLoginStartup(
	read: () -> LoginStartupState,
	enable: () throws -> Void,
	disable: () throws -> Void,
	requestApproval: () -> Void
) throws -> LoginStartupState {
	let before = read()
	if before == .approval { requestApproval(); return before }
	if before == .unavailable { return before }
	do {
		if before == .enabled { try disable() } else { try enable() }
	} catch {
		if read() == .approval { requestApproval(); return .approval }
		throw error
	}
	let after = read()
	if after == .approval { requestApproval() }
	if after != .approval && after != (before == .enabled ? .disabled : .enabled) {
		throw LoginStartupFailure.unconfirmed
	}
	return after
}

/// The login item macOS keeps for the running app.
struct LoginStartupService {
	var state: () -> LoginStartupState
	var enable: () throws -> Void
	var disable: () throws -> Void
	var requestApproval: () -> Void

	/// The service of this macOS, or nil before macOS 13.
	static func system() -> LoginStartupService? {
		guard #available(macOS 13.0, *) else { return nil }
		let service = SMAppService.mainApp
		return LoginStartupService(
			state: { loginStartupState(service.status) },
			enable: { try service.register() },
			disable: { try service.unregister() },
			requestApproval: { SMAppService.openSystemSettingsLoginItems() }
		)
	}
}

/// Headless settings role, dispatched before the interactive application boots.
enum LoginStartupWorker {
	static func handles(arguments: [String]) -> Bool {
		arguments.count > 1 && arguments[1] == "--login-startup"
	}

	static func run(
		arguments: [String],
		identifier: String? = Bundle.main.bundleIdentifier,
		bundle: URL = Bundle.main.bundleURL,
		service: () -> LoginStartupService? = LoginStartupService.system,
		write: (String) -> Void = { print($0) }
	) -> Int32 {
		guard arguments.count == 3, ["status", "toggle"].contains(arguments[2]),
			identifier == kErgoptiBundleId, bundle.pathExtension == "app" else { return 64 }
		guard let service = service() else {
			write(LoginStartupState.unavailable.rawValue)
			return 69
		}
		do {
			let state = arguments[2] == "status" ? service.state() : try toggleLoginStartup(
				read: service.state, enable: service.enable, disable: service.disable, requestApproval: service.requestApproval)
			write(state.rawValue)
			return 0
		} catch {
			LauncherLog.write("login startup setting failed: \(error)")
			return 70
		}
	}
}
