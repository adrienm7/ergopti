; tests/fixtures/keyboard/key_world_right_ctrl.ahk

; ==============================================================================
; MODULE: What Surrounds The Right Ctrl Key File
; DESCRIPTION:
; Adds one press to key_file_world.ahk: « ASK », a question to rctrl.ahk itself.
; ==============================================================================

#Requires AutoHotkey v2.0

; Asks the file which taps have mechanics of their own: « special » or « generic ».
KeyFileVariant("ASK", KeyFileAlways, (*) => KeyNote(_RCtrlIsSpecialTap() ? "special" : "generic"))
