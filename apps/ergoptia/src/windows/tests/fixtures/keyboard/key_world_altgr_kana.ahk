; tests/fixtures/keyboard/key_world_altgr_kana.ahk

; ==============================================================================
; MODULE: What Surrounds The AltGr Key File On A Kana Layout
; DESCRIPTION:
; key_world_altgr.ahk on a Kana-style layout. The layout is one of the child's
; globals, so each layout has its own child.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\key_world_altgr.ahk

global _ALTGR_KANA_FIXUP := true
