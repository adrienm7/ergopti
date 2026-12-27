; tests/fixtures/keyboard/key_world_left_alt.ahk

; ==============================================================================
; MODULE: What Surrounds The Left Alt Key File
; DESCRIPTION:
; Adds one press to key_file_world.ahk: « ASK », a question to lalt.ahk itself.
; ==============================================================================

#Requires AutoHotkey v2.0

; Asks the file which taps have mechanics of their own: « special » or « generic ».
KeyFileVariant("ASK", KeyFileAlways, (*) => KeyNote(_LAltIsSpecialTap() ? "special" : "generic"))
