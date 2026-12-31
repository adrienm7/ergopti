; tests/meta/settings/persistence/test_persist_result_not_discarded.ahk

; ==============================================================================
; MODULE: Regression — a failed config write must never be silent
;         (persist-result-not-discarded)
; DESCRIPTION:
; Toggle an LLM setting from the tray while config.toml cannot be replaced — a
; read-only profile, an antivirus lock, an interrupted cloud sync — and every
; visible signal reported success. The menu redrew with the new value, the
; engine was re-initialised with it, and nothing was logged. The setting then
; silently reverted on the next restart.
;
; ROOT CAUSE ENCODED: TOML_BatchWrite fails WITHOUT THROWING. It returns false
; when the staging file cannot be opened, when writing it throws, or when the
; atomic replace is refused. All three branches returned that false with no log
; line at all, and SaveFullConfig discarded the boolean, so the failure had no
; representation anywhere by the time it reached a caller.
;
; The LLM live toggles are where this hurts most, because they are the one
; family that never reaches a Reload: they mutate memory, re-init the engine and
; rebuild the menu in place. The bulk togglers and the gesture/metrics toggles
; end in an unconditional Reload, which re-reads the truth from disk and heals
; the desync by accident — which is precisely why the bug stayed invisible.
;
; SCOPE: source-level for the call-site policy (a real write failure needs a
; locked or read-only target the runner cannot create for every site). What the
; writer, the LLM toggles and their siblings report is checked by running them.
; ==============================================================================

#Requires AutoHotkey v2.0

; No production call site is exempt: every full save must consume its boolean.
; Keeping the explicit empty list makes a future exception a reviewed diff
; rather than an ad-hoc weakening inside the scanner.
global _PRND_DISCARD_ALLOWED := []




; ==================================================================
; ==================================================================
; ======= 1/ No caller drops the result ============================
; ==================================================================
; ==================================================================

; Every SaveFullConfig call site left after removing the exact bodies of the
; reviewed best-effort functions. Removing the bodies before scanning matters:
; the old implementation noticed that *some* allowlisted body contained a bare
; call, then accidentally exempted every bare call anywhere in the driver.
_PRND_SaveCallLines(Src := "") {
	if (Src = "")
		Src := _DriverSourceNoComments()
	Lines := []
	for Line in StrSplit(Src, "`n", "`r") {
		Trimmed := Trim(Line, " `t")
		if !RegExMatch(Trimmed, "\bSaveFullConfig\s*\(")
			continue
		; The definition, not a call.
		if RegExMatch(Line, "^SaveFullConfig\s*\(")
			continue
		Lines.Push(Trimmed)
	}
	return Lines
}

_PRND_EverySaveCallSiteConsumesTheResult() {
	global _PRND_DISCARD_ALLOWED
	Src := _DriverSourceNoComments()
	Assert(Src != "", "the persistence caller scan must read production source")
	for FuncName in _PRND_DISCARD_ALLOWED {
		Body := _DriverFuncBody(FuncName)
		Assert(Body != "", "reviewed discard function '" . FuncName . "' must still exist")
		Assert(RegExMatch(Body, "\bSaveFullConfig\s*\(") > 0,
			"reviewed discard function '" . FuncName . "' must still contain the call it exempts")
		Assert(!RegExMatch(Body, ":=\s*SaveFullConfig\s*\(")
			and !RegExMatch(Body, "i)\bif\b[^\r\n]*SaveFullConfig\s*\(")
			and !RegExMatch(Body, "i)\breturn\b[^\r\n]*SaveFullConfig\s*\("),
			"reviewed function '" . FuncName . "' no longer discards SaveFullConfig; remove its stale exemption")
		Src := StrReplace(Src, Body, "")
	}
	Calls := _PRND_SaveCallLines(Src)
	Assert(Calls.Length >= 1,
		"the scan must reach a real non-exempt SaveFullConfig call site — a scan that matches nothing cannot fail")
	Assert(RegExMatch(_DriverFuncBody("LLM_Menu_SaveConfig"),
		"\bSaveFullConfig\s*\(") > 0,
		"the positive-control LLM full-save caller must remain inside the scanned production source")

	for Line in Calls {
		Consumed := RegExMatch(Line, ":=\s*SaveFullConfig\s*\(")
			or RegExMatch(Line, "i)\bif\b[^\r\n]*SaveFullConfig\s*\(")
			or RegExMatch(Line, "i)\breturn\b[^\r\n]*SaveFullConfig\s*\(")
		if Consumed
			continue
		Assert(false,
			"this SaveFullConfig call discards its result: '" . Line . "'. It fails without throwing, so a dropped boolean is a setting the user saw applied, saw in the menu, and will lose at the next restart with nothing in the log. Consume it, or add the enclosing function to _PRND_DISCARD_ALLOWED with the reason")
	}
}

Test("meta persist-result-not-discarded: every SaveFullConfig call site consumes the result",
	_PRND_EverySaveCallSiteConsumesTheResult)
