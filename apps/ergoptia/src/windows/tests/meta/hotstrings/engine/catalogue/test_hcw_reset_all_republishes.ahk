; tests/meta/hotstrings/engine/catalogue/test_hcw_reset_all_republishes.ahk

; ==============================================================================
; MODULE: Hotstrings-Config "Reset all" Republish Coverage Meta Test
; DESCRIPTION:
; Regression guard for hcw-webview-reset-does-not-republish.
;
; The hotstrings config window once existed twice — a native Gui and a WebView2
; host — and a hardening applied to the native "reset all" was missing from its
; twin. The native window is gone (maintainer decision 2026-11-21), and with it
; the numeric debounce whose pending writes the native reset had to cancel; the
; remaining requirement still belongs to every reset handler:
;
;   REPUBLISH AFTER. The loop clears delay and priority through the storage
;      primitives DIRECTLY, bypassing the _HCW_SetOverride / _HCW_ClearOverride
;      choke point where the republish lives. Delay and priority are baked into
;      every Spec at registration, so clearing them only bumps the resolve
;      generation: the window and the TOOLTIP then advertise the default delay
;      while the engine keeps gating on the value the user had set. That is the
;      G5 preview-without-fire direction — the tooltip promises an expansion the
;      engine refuses — and it is invisible in a test that exercises one handler.
;
; ROOT CAUSE ENCODED: the guarantee belongs to the ACTION ("resetting the
; overrides leaves the engine, the window and the tooltip agreeing"), not to one
; implementation of it. The tests of the settings page run the one handler and
; check the republish; this one fails when another presentation tier appears that
; they do not run.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================================
; ================================================
; ======= 1/ Every reset handler is tested =======
; ================================================
; ================================================

; Reset handlers, one per presentation tier. Derived by NAME rather than hardcoded
; to one file, so moving a handler between files does not silently drop it.
_HRR_ResetHandlers() {
	return ["_HCWWeb_ResetAll"]
}

; A third presentation tier must not be able to appear without this guard noticing.
; Any function whose name matches a reset-all shape has to be in the list above.
_HRR_TheHandlerListIsComplete() {
	Src := _DriverSourceNoComments()
	Known := Map()
	for Name in _HRR_ResetHandlers()
		Known[Name] := true

	Found := 0
	Missing := ""
	Pos := 1
	while (FoundPos := RegExMatch(Src, "m)^\s*(_HCW[A-Za-z0-9_]*ResetAll)\s*\(", &M, Pos)) {
		Pos := FoundPos + M.Len
		Found += 1
		if !Known.Has(M[1])
			Missing .= (Missing == "" ? "" : ", ") . M[1]
	}
	Assert(Found >= 1,
		"the scan must reach the reset handler (found " . Found . ") — a scan that matches nothing cannot fail for "
		. "the tier it missed")
	Assert(Missing == "",
		"a reset-all handler exists that no test runs: " . Missing . ". Test it in test_config_window_page.ahk, then "
		. "add it to _HRR_ResetHandlers() — the republish rule belongs to the ACTION, and every presentation tier that offers it owes "
		. "the user the same guarantee (hcw-webview-reset-does-not-republish)")
}

Test("meta hcw-reset: no reset-all handler escapes the guard (hcw-webview-reset-does-not-republish)",
	_HRR_TheHandlerListIsComplete)
