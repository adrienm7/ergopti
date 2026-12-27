; tests/fixtures/keyboard/key_world_space_watcher.ahk

; ==============================================================================
; MODULE: What A Typed Space Tells The Prefix Watcher
; DESCRIPTION:
; Added to key_world_space.ahk for a driver whose prefix watcher is loaded, as
; it is in production: the preview it keeps and the expansion it records.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\key_world_space.ahk

global _PrefixPrivateResidue := false

_PrefixCommitPostFireEffect(Effect) {
	global _PrefixPrivateResidue
	KeyNote("commit(" . Effect . (_PrefixPrivateResidue ? ",private" : "") . ")")
	_PrefixPrivateResidue := false
}
_HSE_QueueFireLog(Trigger, Replacement, HType, Category, Section, IsPrivate := false) => KeyNote(
	"record(" . Trigger . "," . Replacement . "," . HType . "," . Category . "," . Section . (IsPrivate ? ",private" : "") . ")")
_ResetPrefixBuffer() => KeyNote("reset_preview")
