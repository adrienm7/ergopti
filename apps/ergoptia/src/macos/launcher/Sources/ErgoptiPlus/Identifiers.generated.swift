// AUTO-GENERATED from common/core/text/data/identifiers.json.
// DO NOT EDIT BY HAND — run `npm run codegen:identifiers` to refresh.

/// Application names, bundle ids, service labels and external hosts. Hosts are
/// bare names: build a URL as "https://\(Identifiers.Hosts.github)/...".
enum Identifiers {
	enum App {
		static let name = "Ergoptia"
		static let ahk = "Ergoptia.ahk"
		static let exe = "Ergoptia.exe"
		static let bundle = "Ergoptia.app"
		static let engineBundle = "ErgoptiaEngine.app"
		static let engineExecutable = "ErgoptiaEngine"
		static let displayName = "Ergoptia"
	}
	enum BundleIds {
		static let launcher = "fr.ergopti.ergoptia"
		static let hammerspoon = "fr.ergopti.ergoptia.hammerspoon"
	}
	enum SigningIds {
		static let runtimeInstaller = "fr.ergopti.ergoptia.runtime-installer"
		static let installedPhysicalSource = "fr.ergopti.ergoptia.installed-physical-source"
		static let remapCore = "fr.ergopti.ergoptia.remap.core"
		static let remapConsole = "fr.ergopti.ergoptia.remap.console"
		static let remapCli = "fr.ergopti.ergoptia.remap.cli"
	}
	enum ServiceLabels {
		static let macosCore = "fr.ergopti.ergoptia.runtime.core"
		static let macosRemapGuardian = "fr.ergopti.ergoptia.remap-guardian"
		static let macosVirtualHid = "fr.ergopti.ergoptia.runtime.vhid"
	}
	enum Hosts {
		static let github = "github.com"
		static let githubApi = "api.github.com"
		static let huggingface = "huggingface.co"
		static let ollama = "ollama.com"
		static let ollamaRegistry = "registry.ollama.ai"
	}
	enum DevSource {
		static let plistKey = "ErgoptiDevSourceRoot"
		static let environment = "ERGOPTI_DEV_SOURCE_ROOT"
	}
	enum FieldReport {
		static let branchPrefix = "field/"
		static let folder = "docs/field-reports"
		static let baseConfigKey = "ergoptiFieldBase"
		static let environment = "ERGOPTI_FIELD_RUN_ROOT"
	}
	enum MacosNotifications {
		static let launcherQuitRequest = "fr.ergopti.ergoptia.quit-request"
		static let formerIdentityNoticeSetting = "former_identity_notice"
		static let formerBundleRenameFailureSetting = "former_bundle_rename_failure"
		static let engineRenameNoticeSetting = "engine_rename_notice"
	}
	enum MacosFormer {
		static let bundle = "ErgoptiPlus.app"
		static let launcherBundleId = "com.ergoptiplus.app"
		static let hammerspoonBundleId = "com.ergoptiplus.app.hammerspoon"
		static let coreLabel = "com.ergoptiplus.runtime.core"
		static let virtualHidLabel = "com.ergoptiplus.runtime.vhid"
		static let remapGuardianLabel = "com.ergoptiplus.remap-guardian"
		static let interimCoreLabel = "fr.ergopti.runtime.core"
		static let interimVirtualHidLabel = "fr.ergopti.runtime.vhid"
		static let interimRemapGuardianLabel = "fr.ergopti.remap-guardian"
	}
	enum MacosHost {
		static let dockBundleId = "com.apple.dock"
		static let systemSettingsBundleId = "com.apple.systempreferences"
		static let quarantineAttribute = "com.apple.quarantine"
		static let pasteboardText = "public.utf8-plain-text"
		static let pasteboardRemoteCopy = "com.apple.is-remote-clipboard"
		static let leftoverCopyEnv = "ERGOPTI_LAUNCHER_LEFTOVER_COPY"
		static let updateConsentTokenEnv = "ERGOPTI_UPDATE_CONSENT_TOKEN"
		static let reloadPauseSetting = "reload_while_paused"
		static let reloadPauseChordsSetting = "reload_paused_chords"
	}
	/// The product names of the user texts, by {@name} placeholder.
	enum ProductNames {
		static let byName: [String: String] = [
			"app": "Ergoptia",
			"app_file": "Ergoptia",
			"layout": "Ergopti",
			"layout_plus": "Ergopti+",
			"lab": "Ergopti Lab",
			"trainer": "Ergotype",
		]
	}
}
