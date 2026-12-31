; _generated/registry_limits.ahk
; AUTO-GENERATED from common/core/timing/data/constants.toml.
; DO NOT EDIT BY HAND — run `npm run codegen:registry-constants` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Registry Byte Limits (Windows)
; DESCRIPTION:
; The [limits] section of the timing registry as a dependency-free function,
; for code that runs before TimingsLoadShared(): the detached keystats
; projection worker leaves the driver entry before the boot loads the registry,
; and class static initializers run before any auto-execute body. The few other
; keys such an initializer reads come through RegistryEarlyGet.
; ==============================================================================

/**
 * The value of one [limits] key, failing fast on a key the registry lacks.
 * @param {String} Section Always "limits": the call shape of TimingsGet.
 * @param {String} Key The [limits] key.
 * @returns {Integer}
 */
RegistryLimitsCount(Section, Key) {
	static Values := Map(
		"process_output_bytes", 65536,
		"caret_push_bytes", 512,
		"owned_program_protocol_bytes", 512,
		"sqlite_flush_protocol_bytes", 256,
		"ocr_output_bytes", 786432,
		"proc_cmdline_bytes", 65536,
		"kde_layout_monitor_line_bytes", 1024,
		"declaration_file_bytes", 65536,
		"changelog_source_bytes", 4194304,
		"journal_recovery_turn_bytes", 65536,
		"layer_file_bytes", 65536,
		"number_row_level_text_bytes", 1024,
		"menu_item_ref_bytes", 256,
		"system_install_output_bytes", 262144,
		"ledger_verify_step_bytes", 524288,
		"ledger_import_step_bytes", 262144,
		"ledger_read_tail_bytes", 6144,
		"ledger_rewrite_block_bytes", 65536,
		"ledger_rewrite_checkpoint_bytes", 4194304,
		"ledger_rewrite_tail_bytes", 256,
		"ledger_head_bytes", 512,
		"transfer_header_bytes", 65536,
		"opaque_admission_frame_bytes", 256,
		"focus_window_class_bytes", 256,
		"release_list_body_bytes", 8388608,
		"field_check_output_bytes", 4194304,
		"ollama_install_free_space_margin_bytes", 1073741824,
		"ollama_install_errors_file_bytes", 65536,
		"update_asset_download_bytes", 268435456,
		"clipboard_picture_bytes", 268435456,
		"appimage_header_bytes", 11,
		"ollama_runtime_seal_bytes", 131072,
		"file_digest_output_bytes", 1024,
		"crash_report_head_bytes", 65536,
		"input_source_id_bytes", 1024,
		"network_check_body_bytes", 1048577,
		"program_catalogue_bytes", 65536,
		"program_name_bytes", 4096,
		"program_arguments_bytes", 1048576,
		"program_path_bytes", 16384,
		"http_diagnostic_bytes", 65536,
		"proxy_packet_bytes", 65536,
		"shortcuts_reply_bytes", 65536,
		"user_action_output_bytes", 65536,
		"log_prepare_tick_bytes", 65536,
		"shell_captured_output_bytes", 4194304,
		"registry_cache_payload_bytes", 4194304,
		"sqlite_child_read_bytes", 65536,
		"toml_source_chunk_bytes", 65536,
		"metrics_overlay_slack_bytes", 268435456)
	if Section != "limits"
		throw ValueError("[registry_limits] only [limits] is generated, not [" . Section . "]")
	if !Values.Has(Key)
		throw ValueError("[registry_limits] missing key [limits]." . Key . " in constants.toml")
	return Values[Key]
}

/**
 * The value of one registry key read before TimingsLoadShared(), failing fast
 * on a key this projection does not carry (codegen-registry-constants.cjs
 * EARLY_AHK_KEYS lists them).
 * @param {String} Section The registry section, the call shape of TimingsGet.
 * @param {String} Key The key within that section.
 * @returns {Integer}
 */
RegistryEarlyGet(Section, Key) {
	static Values := Map(
		"adapters.uia_worker_start_backoff_max_ms", 600000,
		"adapters.uia_worker_spawn_max_memory_load_pct", 90,
		"adapters.uia_worker_spawn_idle_ms", 1500,
		"keystats.warm_max_memory_load_pct", 85,
		"keystats.wifi_collect_delay_ms", 1000,
		"keystats.wifi_answer_max_age_ms", 30000,
		"ui.user_quit_deadline_ms", 12000,
		"ui.quit_handshake_margin_ms", 2000,
		"ui.second_launch_poll_ms", 200,
		"ui.session_file_max_bytes", 4096,
		"tooltip.caret_layer_memory_ms", 30000,
		"tooltip.caret_layer_budget_ms", 35,
		"tooltip.caret_follow_min_interval_ms", 16,
		"tooltip.caret_follow_retry_ms", 250)
	if !Values.Has(Section . "." . Key)
		throw ValueError("[registry_limits] [" . Section . "]." . Key . " is not projected for early reads")
	return Values[Section . "." . Key]
}
