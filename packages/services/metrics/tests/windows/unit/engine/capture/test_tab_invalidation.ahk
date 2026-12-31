; tests/unit/metrics/engine/capture/test_tab_invalidation.ahk

; ==============================================================================
; MODULE: Tab Invalidation Tests
; DESCRIPTION:
; Tab may lead into a password field, so what was known of the field is dropped.
; When that fails, the failure is said and the keys that follow are still taken.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../test_arrival_fifo.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk

_KTI_Refused() {
	Refuse(*) {
		throw Error("it broke")
	}
	Tab := () => KL_Hook_OnKeyDown(0, 0x09, 0x0F, _KLF_Allow, 1000, _KLF_NoShortcut)
	Lines := CoreCapturedLog(() => StandIns_Run([KL_InvalidatePasswordFocus, Refuse], Tab))
	AssertEqual(1, CoreCapturedLogCount(Lines, "ERROR", "Physical Tab invalidation failed: it broke."))
	AssertFalse(KL_Hook_HasPendingInput(), "Tab itself is done with")
	KL_Hook_OnChar(0, "c", _KLF_Allow, 1200)
	AssertEqual("c", Keystats.buffer_events[Keystats.buffer_events.Length][1], "and the next key is taken")
}
Test("Tab: a field that cannot be forgotten holds no key back (tab-invalidation)", _KLF_WithState.Bind(_KTI_Refused))
