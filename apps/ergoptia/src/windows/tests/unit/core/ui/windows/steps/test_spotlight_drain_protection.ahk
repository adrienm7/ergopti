; tests/unit/core/ui/windows/steps/test_spotlight_drain_protection.ahk

; ==============================================================================
; MODULE: Spotlight Drain Protection Tests
; DESCRIPTION:
; Giving back what an earlier highlight still holds shields the list of debts from
; the timers and hotkeys of the driver. Once done, it gives back the shield it
; found around that list: one raised by a native release is not taken off.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\fixtures\spotlight_recorded_natives.ahk

; Drains one owed window for an unshielded caller; returns the answer, then
; whether the caller is shielded from interruptions afterwards.
_SPDP_Drain(Destroy) {
	global _SpotlightSessionCleanupDebt
	Receipt := _SpotlightSessionNewReceipt()
	Receipt["windows"].Push(71)
	_SpotlightSessionCleanupDebt := [Receipt]
	PreviousCritical := Critical("Off")
	try return (_SpotlightSessionDrainDebt({ DestroyWindow: Destroy }) ? "settled" : "owed") . (A_IsCritical ? ", shielded" : ", open")
	finally Critical(PreviousCritical)
}

_SPDP_ShieldRaisedByARelease() {
	AssertEqual("settled, open", _SPDP_Drain((*) => true), "the caller is left as it was")
	AssertEqual("owed, open", _SPDP_Drain((*) => false), "also when a window stays")
	AssertEqual("settled, shielded", _SPDP_Drain((*) => (Critical("On"), true)), "the shield of the release stays")
	AssertEqual("owed, shielded", _SPDP_Drain((*) => (Critical("On"), false)), "also when the window stays")
}
Test("spotlight: a shield raised by a release stays (spotlight-drain-protection)",
	(*) => _SPSS_NoDebt(_SPDP_ShieldRaisedByARelease))
