; _generated/update_schedule.ahk
; AUTO-GENERATED from _shared/updater/data/defaults.json.
; DO NOT EDIT BY HAND — run `npm run codegen:update-schedule` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Update-Check Schedule Data (Windows)
; DESCRIPTION:
; The automatic update-check timing of the shared defaults, as the data
; updater/engine/schedule.ahk interprets. A compiled build has no JSON reader
; at include time, and a hand-maintained copy would drift.
; ==============================================================================

; A function rather than a global initializer so include ORDER cannot matter:
; the schedule port reads it on first use, after every #Include was processed.
UpdateScheduleData() {
	return Map(
		"default_check_interval_sec", 86400,
		"boot_check_delay_sec", 30,
		"check_interval_presets", [
			Map("code", "5m", "seconds", 300),
			Map("code", "30m", "seconds", 1800),
			Map("code", "1h", "seconds", 3600),
			Map("code", "6h", "seconds", 21600),
			Map("code", "12h", "seconds", 43200),
			Map("code", "1d", "seconds", 86400),
			Map("code", "3d", "seconds", 259200),
			Map("code", "1w", "seconds", 604800),
			Map("code", "1mo", "seconds", 2592000),
			Map("code", "never", "seconds", 0)
		],
		"jitter_percent", 10,
		"jitter_max_sec", 3600,
		"failure_backoff_sec", [300, 900, 3600],
		"reevaluate_sec", 300,
		"stale_success_sec", 604800,
		"state_storage_key", "updater.check_state")
}

; The release download bounds of archive_transfer, shared with macOS and Linux:
; the receive timeout between two reads and the absolute archive deadline.
UpdateArchiveTransferData() {
	return Map(
		"archive_idle_timeout_ms", 600000,
		"archive_phase_timeout_ms", 1200000)
}

; How often the swap worker tries to put the new executable in place while another
; program holds it (vendor/ergopti_updater_swap.ps1).
UpdateExecutableSwapData() {
	return Map(
		"replace_attempts", 10,
		"replace_retry_ms", 500)
}

; The move of an install a 1.1.x update left under the former executable name
; (core/lifecycle/engine/legacy_exe_rename.ahk), read before the logger starts.
UpdateFormerNameData() {
	return Map(
		"former_exe", "ErgoptiPlus.exe",
		"former_mutex", "Local\ErgoptiPlusDriver",
		"retire_env", "ERGOPTIA_RENAME_RETIRE",
		"parent_env", "ERGOPTIA_RENAME_PARENT_PID",
		"handoff_delay_ms", 5000,
		"parent_wait_ms", 30000,
		"delete_attempts", 10,
		"delete_retry_ms", 500)
}
