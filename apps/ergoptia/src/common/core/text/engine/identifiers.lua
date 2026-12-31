--- common/core/text/engine/identifiers.lua
--- AUTO-GENERATED from common/core/text/data/identifiers.json.
--- DO NOT EDIT BY HAND — run `npm run codegen:identifiers` to refresh.

--- ==============================================================================
--- DATA: Application Identifiers and External Hosts
--- DESCRIPTION:
--- The application file and bundle names, the bundle ids, the service labels and
--- the external hosts shared by the Lua drivers. Hosts are bare names: build a
--- URL as "https://" .. hosts.github .. "/...".
--- ==============================================================================

return {
	app = {
		name = "Ergoptia",
		ahk = "Ergoptia.ahk",
		exe = "Ergoptia.exe",
		bundle = "Ergoptia.app",
		engine_bundle = "ErgoptiaEngine.app",
		engine_executable = "ErgoptiaEngine",
		display_name = "Ergoptia",
	},
	bundle_ids = {
		launcher = "fr.ergopti.ergoptia",
		hammerspoon = "fr.ergopti.ergoptia.hammerspoon",
	},
	signing_ids = {
		runtime_installer = "fr.ergopti.ergoptia.runtime-installer",
		installed_physical_source = "fr.ergopti.ergoptia.installed-physical-source",
		remap_core = "fr.ergopti.ergoptia.remap.core",
		remap_console = "fr.ergopti.ergoptia.remap.console",
		remap_cli = "fr.ergopti.ergoptia.remap.cli",
	},
	service_labels = {
		macos_core = "fr.ergopti.ergoptia.runtime.core",
		macos_remap_guardian = "fr.ergopti.ergoptia.remap-guardian",
		macos_virtual_hid = "fr.ergopti.ergoptia.runtime.vhid",
	},
	hosts = {
		github = "github.com",
		github_api = "api.github.com",
		huggingface = "huggingface.co",
		ollama = "ollama.com",
		ollama_registry = "registry.ollama.ai",
	},
	dev_source = {
		plist_key = "ErgoptiDevSourceRoot",
		environment = "ERGOPTI_DEV_SOURCE_ROOT",
	},
	field_report = {
		branch_prefix = "field/",
		folder = "docs/field-reports",
		base_config_key = "ergoptiFieldBase",
		environment = "ERGOPTI_FIELD_RUN_ROOT",
	},
	bytecode_package = {
		manifest = "manifest",
		bundle = "bundle",
		format = "ergopti-bytecode-1",
		end_marker = "end",
		compiler = "linux/install/compile_bytecode.lua",
	},
	macos_notifications = {
		launcher_quit_request = "fr.ergopti.ergoptia.quit-request",
		former_identity_notice_setting = "former_identity_notice",
		former_bundle_rename_failure_setting = "former_bundle_rename_failure",
		engine_rename_notice_setting = "engine_rename_notice",
	},
	macos_former = {
		bundle = "ErgoptiPlus.app",
		launcher_bundle_id = "com.ergoptiplus.app",
		hammerspoon_bundle_id = "com.ergoptiplus.app.hammerspoon",
		core_label = "com.ergoptiplus.runtime.core",
		virtual_hid_label = "com.ergoptiplus.runtime.vhid",
		remap_guardian_label = "com.ergoptiplus.remap-guardian",
		interim_core_label = "fr.ergopti.runtime.core",
		interim_virtual_hid_label = "fr.ergopti.runtime.vhid",
		interim_remap_guardian_label = "fr.ergopti.remap-guardian",
	},
	macos_host = {
		dock_bundle_id = "com.apple.dock",
		system_settings_bundle_id = "com.apple.systempreferences",
		quarantine_attribute = "com.apple.quarantine",
		pasteboard_text = "public.utf8-plain-text",
		pasteboard_remote_copy = "com.apple.is-remote-clipboard",
		leftover_copy_env = "ERGOPTI_LAUNCHER_LEFTOVER_COPY",
		update_consent_token_env = "ERGOPTI_UPDATE_CONSENT_TOKEN",
		reload_pause_setting = "reload_while_paused",
		reload_pause_chords_setting = "reload_paused_chords",
	},
	linux_stage = {
		infix = "ergopti",
		appimage_update_suffix = "ergopti-update.part",
	},
	linux_archive = {
		folder_prefix = "ergopti-transfer-",
		abandoned_mark = "ergopti-abandoned",
	},
	hotstring_template = {
		counters_file = "template_counters.json",
		borrower = "hotstring_template",
	},
	emoji_picker = {
		state_file = "emoji_picker.json",
	},
	hotstring_import = {
		request_key = "onboarding_import_request",
		sources_file = "hotstrings/data/import_sources.json",
	},
	desktop_widgets = {
		request_key = "onboarding_widgets_request",
	},
	clipboard_history = {
		store = "clipboard-history",
		picture_format = "ergopti-clipboard-picture-1",
		windows_key_purpose = "ergopti-clipboard-history",
	},
	linux_launchers = {
		package = "/usr/bin/ergoptia",
		flatpak = "/app/bin/ergoptia",
	},
	linux_desktop = {
		former_command = "ergopti-hotstrings",
		gnome_extension_uuid = "focus@ergopti.fr",
		secret_service_application = "ErgoptiPlus",
		gnome_switch_path = "/fr/ergopti/InputSource",
		gnome_switch_interface = "fr.ergopti.InputSource1",
		gnome_extension_missing = "gnome_extension_missing",
		compose_state_file = ".ergopti_plus_compose_input_method",
		xkb_user_root_env = "ERGOPTI_XKB_USER_ROOT",
		wayland_toplevel_list = "ext_foreign_toplevel_list_v1",
		wayland_toplevel_handle = "ext_foreign_toplevel_handle_v1",
		dialog_host_guard_env = "ERGOPTI_DIALOG_HOST_GUARD",
		dialog_host_guard_case_env = "ERGOPTI_DIALOG_HOST_GUARD_CASE",
		dbusmenu_interface = "com.canonical.dbusmenu",
		notification_persistence = "persistence",
		uinput_udev_rule_file = "99-ergopti-uinput.rules",
		xkb_system_version = "v2_2_2",
	},
	linux_host_environment = {
		names_env = "ERGOPTI_HOST_ENV_NAMES",
		value_prefix = "ERGOPTI_HOST_ENV_SET_",
		driver_root_env = "ERGOPTI_HOST_ENV_DRIVER_ROOT",
	},
	linux_input = {
		virtual_keyboard = "Ergopti Virtual Keyboard",
		virtual_pointer = "Ergopti Virtual Pointer",
	},
	locales = {
		system_fallback = "en",
	},
	product_names = {
		app = "Ergoptia",
		app_file = "Ergoptia",
		layout = "Ergopti",
		layout_plus = "Ergopti+",
		lab = "Ergopti Lab",
		trainer = "Ergotype",
	},
}
