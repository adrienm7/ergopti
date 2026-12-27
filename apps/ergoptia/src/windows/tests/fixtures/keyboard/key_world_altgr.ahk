; tests/fixtures/keyboard/key_world_altgr.ahk

; ==============================================================================
; MODULE: What Surrounds The AltGr Key File
; DESCRIPTION:
; What only altgr.ahk calls, beside key_file_world.ahk, on a layout whose AltGr is
; RAlt (or whose right Alt is a plain Alt). The criteria are the real ones. Setup:
; « on=wizard » for the first-run wizard. key_world_altgr_kana.ahk is the same
; world on a Kana-style layout, whose AltGr is the scan code SC138 alone.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\keyboard\engine\keys\altgr_criteria.ahk

global _ALTGR_KANA_FIXUP := false

KS_AltGrKeyName() => _ALTGR_KANA_FIXUP ? "SC138" : "RAlt"
IsOnboardingActive() => KeyListed("on", "wizard")
TapHoldAltGrTakesItsLCtrl(AsAltGr) => KeyNote("take_lctrl(" . (AsAltGr ? "altgr" : "") . ")")
