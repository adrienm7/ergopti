; tests/meta/settings/persistence/test_paths_file_single_writer.ahk

; ==============================================================================
; MODULE: paths.toml Single-Writer Meta Test
; DESCRIPTION:
; paths.toml decides where the ENTIRE driver reads and writes its config, so a
; write that fails silently is expensive: the user picks a new directory, the
; write is discarded, and the Reload() drops them straight back into the old one
; with nothing reported anywhere. The change simply appears not to have happened.
;
; There were two copies of that writer — the WebView2 editor's, which was
; hardened, and a verbatim pre-hardening twin in the action picker's
; ConfirmPath, still carrying the unprotected FileOpen and an `if f` with no
; else. The duplication is the ROOT CAUSE: hardening one copy could never fix
; the other, and nothing made them fail together.
;
; FEATURES & RATIONALE:
; 1. Asserts there is exactly ONE writer, rather than asserting both writers are
;    hardened — the latter is satisfiable by re-duplicating the hardened block,
;    which leaves the drift mechanism fully intact.
; 2. Pins that every caller skips the reload when the write failed; what the
;    writer then reports is checked by running it (unit/settings/ui/paths_editor).
;
; SCOPE: source introspection of ui/ via the move-resilient helper.
; ==============================================================================

#Requires AutoHotkey v2.0


; ==============================================
; ==============================================
; ======= 1/ Exactly one writer exists =========
; ==============================================
; ==============================================

_PFSW_OnlyOneWriter() {
	Src := _DriverDirsConcat("updater/ui", "tap_hold/ui", "shortcuts/ui", "metrics/ui/menu", "metrics/ui/wpm", "layouts/ui", "onboarding/ui", "hotstrings/ui", "gestures/ui", "diagnostics/ui", "apps/ui/menu", "ai/ui/menu", "ai/ui/model_browser", "ai/ui/prompt_editor", "menu/ui", "settings/ui", "core/ui/ui", "core/network")
	Assert(Src != "", "the ui/ source must be readable")

	; No UI site may publish locator bytes directly. The crash-recoverable
	; transition owns the only durable publication path and captures old bytes
	; before either config or locator authority can change.
	Needle := 'FileOpen(_PathsFile, "w"'
	Count := 0
	Pos := 1
	while (Pos := InStr(Src, Needle, , Pos)) {
		Count += 1
		Pos += StrLen(Needle)
	}
	Assert(Count == 0,
		"UI code must have zero raw paths.toml writers (found " . Count . "). Direct publication bypasses the multi-file WAL and can split config authority from its locator after a crash.")

	Assert(InStr(Src, "_PathsFile_Write(") > 0,
		"the shared writer _PathsFile_Write must exist and be the site both editors call")
}

; Both callers must honour that contract: reloading after a failed write is what
; puts the user back in the old directory with no explanation.
_PFSW_CallersSkipReloadOnFailure() {
	Src := _DriverDirsConcat("updater/ui", "tap_hold/ui", "shortcuts/ui", "metrics/ui/menu", "metrics/ui/wpm", "layouts/ui", "onboarding/ui", "hotstrings/ui", "gestures/ui", "diagnostics/ui", "apps/ui/menu", "ai/ui/menu", "ai/ui/model_browser", "ai/ui/prompt_editor", "menu/ui", "settings/ui", "core/ui/ui", "core/network")
	Pos := 1
	Checked := 0
	while (Pos := InStr(Src, "_PathsFile_Write(", , Pos)) {
		; Skip the definition itself.
		LineStart := InStr(Src, "`n", , Pos - 120) + 1
		Head := SubStr(Src, (Pos > 120) ? Pos - 120 : 1, 120)
		; The definition is the one occurrence followed by its parameter list and
		; an opening brace, whatever its parameters are named.
		if !RegExMatch(SubStr(Src, Pos, 120), "^_PathsFile_Write\([^)]*\)\s*\{") {
			Checked += 1
			Window := SubStr(Src, (Pos > 40) ? Pos - 40 : 1, 200)
			; A caller that ends on the writer's answer has nothing left to run after it.
			Assert(InStr(Window, "if !_PathsFile_Write") > 0 || InStr(Window, "return _PathsFile_Write") > 0,
				"every caller must branch on the writer's return value — reloading after a failed write drops the user back into the old config directory with nothing reported")
		}
		Pos += StrLen("_PathsFile_Write(")
	}
	; The native single-field dialog was removed (2026-11-21): the WebView2 editor is the one caller.
	Assert(Checked >= 1,
		"expected the WebView2 editor's call site to police (found " . Checked . ") — it must go through the shared writer")
}


Test("meta paths: paths.toml has exactly one writer",
	_PFSW_OnlyOneWriter)
Test("meta paths: every caller skips the reload when the write failed",
	_PFSW_CallersSkipReloadOnFailure)
