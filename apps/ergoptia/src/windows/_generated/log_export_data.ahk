; _generated/log_export_data.ahk
; AUTO-GENERATED from _shared/core/logger/data/log_export.toml.
; DO NOT EDIT BY HAND — run `npm run codegen:log-export` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Log Export Archive Data (Windows)
; DESCRIPTION:
; What « Export the logs (zip) » archives and the privacy rules each entry is
; copied through, read by diagnostics/engine/log_export.ahk.
;
; A function rather than a global initializer so include ORDER cannot matter.
; ==============================================================================

LogExportData() {
	return Map(
		"days", 3,
		"name_prefix", "Ergopti-logs_",
		"extension", ".zip",
		"crash_report_extension", ".json",
		"withheld", "<text withheld>",
		"rules", [
			Map("marker", "Auto-expand: ", "cut", ""),
			Map("marker", "Terminator-expand: ", "cut", ""),
			Map("marker", "Dictionary correction: ", "cut", ""),
			Map("marker", "Dictionary completion: ", "cut", ""),
			Map("marker", "Repeat feature: repeated '", "cut", ""),
			Map("marker", "KL_LogHotstring: trigger=", "cut", ""),
			Map("marker", "Fire-log drain failed for trigger ", "cut", ""),
			Map("marker", "PROMPT (", "cut", " -> "),
			Map("marker", "STREAM chunk (", "cut", "): "),
			Map("marker", "KEEP: keystroke ", "cut", ""),
			Map("marker", "DISMISS: keystroke ", "cut", ""),
			Map("marker", "OnChar error for char ", "cut", ""),
			Map("marker", "UIA wrap error for char ", "cut", ""),
			Map("marker", "DBG calling TooltipShow: ", "cut", "first="),
			Map("marker", "Raw (", "cut", "c): "),
			Map("marker", "Opening the selected ", "cut", " "),
			Map("marker", "Handed the selected ", "cut", " "),
			Map("marker", "Registry navigation to ", "cut", ""),
			Map("marker", "inject(): bc=", "cut", "text="),
			Map("marker", "Cannot deliver '", "cut", ""),
			Map("marker", "selection window opened — typing ", "cut", ""),
			Map("marker", "«", "cut", ""),
			Map("marker", "Synthetic payload '", "cut", ""),
			Map("marker", "[LLM] Synthetic ", "cut", ""),
			Map("marker", "HSE.Dispatch detail: ", "cut", ""),
			Map("marker", "ActivateHotstrings: committing '", "cut", ""),
			Map("marker", "could not open '", "cut", ""),
			Map("marker", "Could not open '", "cut", ""),
			Map("marker", "The notice for '", "cut", ""),
			Map("marker", "Hotstring '", "cut", ""),
			Map("marker", "Applying prediction #", "cut", ""),
			Map("marker", "RAW (", "cut", " -> "),
			Map("marker", "STREAM_DONE (", "cut", " -> "),
			Map("marker", "SSE line: ", "cut", ""),
			Map("marker", "prédiction ignorée", "cut", " → "),
			Map("marker", "Opened the selected path '", "cut", ""),
			Map("marker", "LLM bridge initialized (buffer: ", "cut", ""),
			Map("marker", "MLX server: ", "cut", ""),
			Map("marker", "MTPLX server [", "cut", ""),
			Map("marker", "server_msg=", "cut", ""),
			Map("marker", "' failed in ", "cut", " ("),
			Map("marker", "Backboard assistant creation failed: ", "cut", ""),
			Map("marker", "Hotstring collisions: ", "cut", "; "),
			Map("marker", "Window '", "cut", ""),
			Map("marker", "wmctrl -lp line ignored: ", "cut", ""),
			Map("marker", "[notification] ", "cut", ""),
			Map("marker", "# roll: last sent '", "cut", ""),
			Map("marker", "Script shortcut key after '", "cut", ""),
			Map("marker", "wrap key=", "cut", ""),
			Map("marker", "Invalid active wrap pair for key ", "cut", ""),
			Map("marker", "Typed value '", "cut", ""),
			Map("marker", "Typed delay '", "cut", ""),
			Map("marker", "Invalid idle delay '", "cut", ""),
			Map("marker", "Invalid Backspace undo window '", "cut", ""),
			Map("marker", "Invalid idle reset '", "cut", ""),
			Map("marker", "Invalid Backspace restore window '", "cut", ""),
			Map("marker", "set_mlx_port: invalid input '", "cut", ""),
			Map("marker", "Delay input dialog: ", "cut", ""),
			Map("marker", "Sticky delay input: ", "cut", ""),
			Map("marker", "Simultaneous threshold input: ", "cut", ""),
			Map("marker", "Opened the application '", "cut", ""),
			Map("marker", "The application '", "cut", ""),
			Map("marker", "Open application ", "cut", ""),
			Map("marker", "open_app refused an invalid application '", "cut", ""),
			Map("marker", "Terminal opened in '", "cut", ""),
			Map("marker", "terminal could not be opened in '", "cut", ""),
			Map("marker", "text file '", "cut", ""),
			Map("marker", "new text files are taken in '", "cut", ""),
		]
	)
}
