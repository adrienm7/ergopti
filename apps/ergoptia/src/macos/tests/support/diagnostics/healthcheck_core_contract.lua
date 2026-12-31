--- tests/support/diagnostics/healthcheck_core_contract.lua

--- ==============================================================================
--- MODULE: Healthcheck Core Contract (test support)
--- DESCRIPTION:
--- The adapter contract diagnostics.ui.healthcheck.core reports, and the names
--- of every module its test fixture replaces.
--- ==============================================================================

local M = {}

M.CORE = "diagnostics.ui.healthcheck.core"
local CORE = M.CORE





-- ============================
-- ============================
-- ======= 1/ Contracts =======
-- ============================
-- ============================

-- The module contract the diagnostics report, in the order they are checked
M.ADAPTERS = {
	{ "core.ui.adapters.first_paint", "hold" },
	{ "shortcuts.adapters.auto_click_native", "frontmost session_properties mouse_position set_mouse_position absolute_time_ns preferred_languages" },
	{ "shortcuts.adapters.screen_text_native", "select_region pointer_screen_scale pasteboard_write pasteboard_read" },
	{ "shortcuts.adapters.apple_shortcuts", "valid_identifier validate_reply new" },
	{ "shortcuts.adapters.apple_shortcuts_native", "available create is_chosen_program revalidate_program cli_identity" },
	{ "shortcuts.adapters.apple_shortcuts_cli", "parse_list reply observed_rows bounded_list_command list_blocking ports" },
	{ "diagnostics.adapters.field_check_ports", "new" },
	{ "diagnostics.adapters.field_probe_ports", "new" },
	{ "diagnostics.adapters.field_run_ports", "new" },
	{ "diagnostics.adapters.runtime_owner_ports", "new unpinned_count" },
	{ "diagnostics.adapters.runtime_capture_port", "new" },
	{ "layouts.adapters.installed_physical_source", "new module_path" },
	{ "keyboard.adapters.karabiner.coexistence", "new" },
	{ "keyboard.adapters.system_switcher_sampler", "new" },
	{ "keyboard.adapters.system_switcher_input", "new" },
	{ "keyboard.adapters.system_switcher_runtime", "descriptor" },
	{ "shortcuts.adapters.physical_history_context", "new" },
	{ "shortcuts.adapters.physical_lifecycle_event", "classify" },
	{ "shortcuts.adapters.physical_context_probe", "snapshot" },
	{ "shortcuts.adapters.physical_observation_clock", "now" },
	{ "platform.system.power_source", "on_battery" },
	{ "ai.adapters.managed_ollama_hint", "get cancel" },
	{ "ai.adapters.managed_ollama_bootstrap", "prepare" },
	{ "ai.adapters.managed_ollama_daemon", "new prepare" },
	{ "ai.adapters.native_python_probe", "get cancel onSettled" },
	{ "ai.adapters.native_bootstrap_pty", "prepare" },
	{ "shortcuts.adapters.physical_shortcut_hook", "new" },
	{ "ai.adapters.prediction_tooltip_port", "wrap" },
	{ "core.process.adapters.program_providers", "create" },
	{ "core.process.adapters.owned_program_runner", "available spawn" },
	{ "layouts.adapters.keyboard_source_probe", "current_source_id request" },
	{ "layouts.adapters.input_source_selector", "command command_named upgrade" },
	{ "core.ui.adapters.webview_result", "is_error" },
	{ "onboarding.adapters.accessibility_permission", "is_trusted request_prompt" },
	{ "onboarding.adapters.accessibility_copies", "parse find" },
	{ "platform.system.screen_capture", "permission_state request_permission open_permission_settings clipboard_change_count clipboard_has_image copy_image_file_to_clipboard" },
	{ "onboarding.adapters.privacy_settings", "url url_for os_major" },
	{ "onboarding.adapters.tcc_grant", "bundle_id reset" },
	{ "apps.adapters.launcher", "launch launchWithArgs isRunning" },
	{ "platform.focus.running_application", "by_name by_bundle_id current" },
	{ "core.ui.adapters.own_window", "webview_window_number for_webview console is_webview_focused" },
	{ "diagnostics.adapters.boot_fatal", "report" },
	{ "clipboard.adapters.clipboard", "read write" },
	{ "core.logger.adapters.boot_journal", "append write_now set_user_log_ready describe_path" },
	{ "diagnostics.adapters.reload_breadcrumb", "record record_boot path" },
	{ "layouts.adapters.keyboard_layout_files", "write_new remove" },
	{ "core.crypto.crypto", "sha256" },
	{ "diagnostics.adapters.event_provenance", "classify classify_with_fence is_owned" },
	{ "core.events.clock", "lateness_ms duration_ms" },
	{ "platform.input.keyboard_geometry", "initialize event_type form native_code physical_code" },
	{ "core.fs.adapters.file_system", "read write exists prepare_parent_for_create" },
	{ "diagnostics.adapters.foreign_ledger_snapshot", "open advance start poll close" },
	{ "core.fs.adapters.ledger_append", "cleanup recover flush" },
	{ "core.fs.adapters.write_lock_path", "for_canonical" },
	{ "core.fs.adapters.legacy_folder_migration", "native_ports plan rewrites run" },
	{ "diagnostics.adapters.metadata_command_stats", "clock record snapshot" },
	{ "core.ui.adapters.graphics_renderer", "createWindow destroyWindow drawBitmap show hide" },
	{ "platform.system.info", "os_version runtime_version arch monitor_count main_screen_scale keyboard_layout elevated home" },
	{ "platform.input.hotkey_registrar", "bind unbind setEnabled" },
	{ "ai.adapters.python_interpreter", "resolve inspect native_arch parse_header" },
	{ "core.network.adapters.http_client", "get post" },
	{ "core.fs.adapters.json_codec", "encode decode" },
	{ "platform.input.key_state", "isDown isUp" },
	{ "platform.input.keyboard_hook", "start stop" },
	{ "core.logger.adapters.log_transport", "start enqueue drain stop status" },
	{ "platform.input.modifier_injector", "arm disarm is_armed" },
	{ "shortcuts.adapters.mouse_control", "setPos getPos" },
	{ "core.network.adapters.info", "getSsidHash getSignalStrength isInternetReachable isVpnActive" },
	{ "platform.focus.application_notifier", "send new" },
	{ "platform.system.notifier", "send" },
	{ "platform.system.game_chat_ports", "ports" },
	{ "layouts.adapters.input_source_broker", "subscribe unsubscribe is_subscribed" },
	{ "core.process.adapters.lifecycle", "start stop" },
	{ "platform.focus.secure_field_detector", "isSecureField isSecureApp refresh" },
	{ "keyboard.adapters.one_shot_shift", "new" },
	{ "core.process.adapters.shell_runner", "exec spawn" },
	{ "core.fs.adapters.storage", "get set" },
	{ "platform.input.synthetic_input", "begin emit_key_stroke claim_tag claim_physical_fence current_action_epoch register_action_listener enter_callback leave_callback keyboard_characters" },
	{ "platform.input.synthetic_input_loopback_owner", "new" },
	{ "ai.adapters.managed_ollama_pull", "handles prepare prepare_owned mark_start_attempted rollback retire prepare_cleanup finish_cleanup" },
	{ "core.network.adapters.system_curl", "check message_for parse_version verdict_for" },
	{ "core.process.adapters.task_environment", "sanitize" },
	{ "core.process.adapters.task_lifecycle", "guard_callback create native start" },
	{ "core.process.adapters.task_output_turn", "request" },
	{ "platform.input.text_sender", "send" },
	{ "core.events.timer_scheduler", "after every" },
	{ "core.fs.adapters.toml_cache", "init load store stats" },
	{ "core.ui.adapters.tooltip_renderer", "show hide" },
	{ "tray.adapters.menu", "setIcon setMenu setTooltip destroy" },
	{ "platform.input.unicode_carrier", "note_physical_key keycode" },
	{ "updater.adapters.update_launcher", "request_check" },
	{ "updater.adapters.host_system", "version" },
	{ "core.events.wake_watcher", "new" },
	{ "platform.focus.window_info", "getFocused getAll" },
	{ "platform.focus.window_manager", "activate exists kill getList" },
}

local COLLABORATORS = {
	CORE, "diagnostics.ui.healthcheck", "diagnostics.ui.healthcheck.helpers", "diagnostics.ui.healthcheck.probes",
	"diagnostics.ui.healthcheck.report", "core.logger.engine.logger", "core.fs.engine.paths",
	"diagnostics.engine.healthcheck.snapshot", "diagnostics.engine.healthcheck.cleanup",
	"diagnostics.engine.healthcheck.actions", "diagnostics.engine.healthcheck.share",
	"diagnostics.engine.healthcheck.day_log", "diagnostics.engine.healthcheck.configuration",
	"core.timing.engine.deferred_work", "core.ui.ui.webview_close_owner", "core.i18n.engine.i18n",
	"core.i18n.engine.locale", "core.ui.ui.builder", "core.ui.ui.reading_views",
	"core.logger.engine.level_setting", "menu.engine.manifest_reader", "settings._generated.keys",
}

--- Every module the fixture replaces, once each.
--- @return table
function M.scope_names()
	local names, seen = {}, {}
	local function add(name)
		if not seen[name] then seen[name] = true; names[#names + 1] = name end
	end
	for _, name in ipairs(COLLABORATORS) do add(name) end
	for _, spec in ipairs(M.ADAPTERS) do add(spec[1]) end
	return names
end

--- A module exposing exactly the named methods.
--- @param methods string Space-separated names.
--- @param omit string|nil One name left out.
--- @return table
function M.adapter_double(methods, omit)
	local double = {}
	for method in methods:gmatch("%S+") do
		if method ~= omit then double[method] = function() end end
	end
	return double
end

return M
