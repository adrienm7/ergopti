; tests/unit/core/ui/windows/editor_settings/test_capture_protection.ahk

; ==============================================================================
; MODULE: Magic Key Capture Protection Tests
; DESCRIPTION:
; Closing the magic key capture shields its own bookkeeping from the timers and
; hotkeys of the driver. Once done, it gives back the shield it found around that
; bookkeeping: one raised while the capture stopped is not taken off. Then what the
; layout engine remembers of the letters typed before, during and after a capture.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\editor_settings_fixture.ahk
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Stops the capture Hook of an unshielded caller; returns the answer, then
; whether the caller is shielded from interruptions afterwards.
_MKCP_Stop(Hook) {
	global _MagicKeyEditorInputHook := Hook
	PreviousCritical := Critical("Off")
	try return (_MagicKeyEditorStopOwned(Hook, true) ? "settled" : "kept") . (A_IsCritical ? ", shielded" : ", open")
	finally Critical(PreviousCritical)
}

_MKCP_ShieldRaisedByTheStop() {
	Shielding := { Stop: (*) => Critical("On") }, Plain := { Stop: (*) => 0 }
	AssertEqual("settled, open", _MKCP_Stop(Plain), "the caller is left as it was")
	AssertEqual("settled, shielded", _MKCP_Stop(Shielding), "the shield of the stop stays")
}
Test("magic key editor: a shield raised by the stop stays (capture-protection)",
	(*) => _EDSC_Capture("", false, _MKCP_ShieldRaisedByTheStop))

_MKCP_ShieldRaisedByAFailedStop() {
	global _MagicKeyEditorInputHook
	Plain := { Stop: (*) => Map()["hook"] }, Shielding := { Stop: (*) => (Critical("On"), Map()["hook"]) }
	Said := []
	Lines := _EDSC_Lines(() => Said.Push(_MKCP_Stop(Plain), _MKCP_Stop(Shielding)))
	AssertEqual("kept, open|kept, shielded", ArrayJoin(Said, "|"), "a failed stop leaves the shield it raised")
	AssertContains(Lines, "Could not stop the Magic Key capture; cleanup ownership was retained")
	AssertTrue(_MagicKeyEditorInputHook == Shielding, "and the capture stays owned")
}
Test("magic key editor: a shield raised by a failed stop stays (capture-protection)",
	(*) => _EDSC_Capture("", false, _MKCP_ShieldRaisedByAFailedStop))

; Before any editor was opened nothing holds the keys: each typed letter reaches
; the screen, and the hotstrings may count on it.
Test("magic key editor: only an open capture hides the typed letters (capture-protection)",
	(*) => AssertChildReport(["no editor opened yet", "<a>", "the editor waits for a key", "<>", "the editor is closed", "<c>"],
		TestReportOfChild("fixtures\core\ui\typed_text_beside_capture_body.ahk")))
