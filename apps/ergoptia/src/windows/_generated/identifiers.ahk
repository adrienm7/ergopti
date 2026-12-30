; _generated/identifiers.ahk
; AUTO-GENERATED from _shared/core/text/data/identifiers.json.
; DO NOT EDIT BY HAND — run `npm run codegen:identifiers` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Application Identifiers and External Hosts
; DESCRIPTION:
; The application file names, bundle ids, service labels, external hosts and
; field report names, and the catalogue shown for a system language without
; one. A misspelled name fails at the first access. Hosts are bare names: build a
; URL as "https://" . Identifiers.Hosts.GITHUB . "/...".
; ==============================================================================

class Identifiers {
	class App {
		static NAME := "Ergoptia"
		static AHK := "Ergoptia.ahk"
		static EXE := "Ergoptia.exe"
		static BUNDLE := "Ergoptia.app"
		static ENGINE_BUNDLE := "ErgoptiaEngine.app"
		static ENGINE_EXECUTABLE := "ErgoptiaEngine"
		static DISPLAY_NAME := "Ergoptia"
	}
	class BundleIds {
		static LAUNCHER := "fr.ergopti.ergoptia"
		static HAMMERSPOON := "fr.ergopti.ergoptia.hammerspoon"
	}
	class SigningIds {
		static RUNTIME_INSTALLER := "fr.ergopti.ergoptia.runtime-installer"
		static INSTALLED_PHYSICAL_SOURCE := "fr.ergopti.ergoptia.installed-physical-source"
		static REMAP_CORE := "fr.ergopti.ergoptia.remap.core"
		static REMAP_CONSOLE := "fr.ergopti.ergoptia.remap.console"
		static REMAP_CLI := "fr.ergopti.ergoptia.remap.cli"
	}
	class ServiceLabels {
		static MACOS_CORE := "fr.ergopti.ergoptia.runtime.core"
		static MACOS_REMAP_GUARDIAN := "fr.ergopti.ergoptia.remap-guardian"
		static MACOS_VIRTUAL_HID := "fr.ergopti.ergoptia.runtime.vhid"
	}
	class Hosts {
		static GITHUB := "github.com"
		static GITHUB_API := "api.github.com"
		static HUGGINGFACE := "huggingface.co"
		static OLLAMA := "ollama.com"
		static OLLAMA_REGISTRY := "registry.ollama.ai"
	}
	class DevSource {
		static PLIST_KEY := "ErgoptiDevSourceRoot"
		static ENVIRONMENT := "ERGOPTI_DEV_SOURCE_ROOT"
	}
	class FieldReport {
		static BRANCH_PREFIX := "field/"
		static FOLDER := "docs/field-reports"
		static BASE_CONFIG_KEY := "ergoptiFieldBase"
		static ENVIRONMENT := "ERGOPTI_FIELD_RUN_ROOT"
	}
	class HotstringTemplate {
		static COUNTERS_FILE := "template_counters.json"
		static BORROWER := "hotstring_template"
	}
	class EmojiPicker {
		static STATE_FILE := "emoji_picker.json"
	}
	class HotstringImport {
		static REQUEST_KEY := "onboarding_import_request"
		static SOURCES_FILE := "hotstrings/data/import_sources.json"
	}
	class ClipboardHistory {
		static STORE := "clipboard-history"
		static PICTURE_FORMAT := "ergopti-clipboard-picture-1"
		static WINDOWS_KEY_PURPOSE := "ergopti-clipboard-history"
	}
	class Locales {
		static SYSTEM_FALLBACK := "en"
	}
	class WindowsVendor {
		static LUA_EXPORT_EXE := "ergopti_lua_export.exe"
		static LUA_EXPORT_IDENTITY := "ergopti_lua_export.json"
		static WORDS_HOST_EXE := "words_host.exe"
		static WORDS_HOST_IDENTITY := "words_host.json"
	}
	; The product names of the user texts, by {@name} placeholder.
	class ProductNames {
		static ByName := Map(
			"app", "Ergoptia",
			"app_file", "Ergoptia",
			"layout", "Ergopti",
			"layout_plus", "Ergopti+",
			"lab", "Ergopti Lab",
			"trainer", "Ergotype"
		)
	}
}
