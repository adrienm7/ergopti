; tests/fixtures/keyboard/key_world_left_ctrl.ahk

; ==============================================================================
; MODULE: What Surrounds The Left Ctrl Key File
; DESCRIPTION:
; What only the Left Ctrl half of lshift_lctrl.ahk calls, beside
; key_file_world.ahk: the mark that tells a real LCtrl press from the fake one an
; AltGr press begins with, and the record of a real press.
; ==============================================================================

#Requires AutoHotkey v2.0

_TH_TakeAltGrPress(KeyId) => KeyNote("forget_altgr(" . KeyKnown(KeyId) . ")")
TapHoldRecordLCtrlPress() => KeyNote("record")
