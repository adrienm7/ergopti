; tests/fixtures/keyboard/key_world_one_shot_caps_word.ahk

; ==============================================================================
; MODULE: Caps Word Beside Caps Lock
; DESCRIPTION:
; Added to key_world_one_shot.ahk for a driver that has Caps Word loaded, as it
; is in production.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\key_world_one_shot.ahk

DisableCapsWord() => KeyNote("caps_word_off")
