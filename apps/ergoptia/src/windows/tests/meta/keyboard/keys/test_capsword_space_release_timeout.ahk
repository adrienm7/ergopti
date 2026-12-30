; tests/meta/keyboard/keys/test_capsword_space_release_timeout.ahk

; ==============================================================================
; MODULE: CapsWord Native Delimiter Wiring Meta Test
; DESCRIPTION:
; Keeps the two native delimiter hotkeys of CapsWord on their single owner.
;
; The bounded release wait and the cleanup of CapsWordAutoOffNativeKey are run
; by unit/shortcuts/engine/capsword/. The two hotkey labels are bound at load
; time and only a real key press reaches them, so their wiring is read here.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Hotkey assertion =======
; ===================================
; ===================================

_CSRT_NativeDelimitersEnterTheOwner() {
	Src := _StripFullLineComments(_DriverDirConcat("shortcuts/engine"))
	Assert(Src != "", "the actual native hotkey source must exist")
	Assert(InStr(Src, 'SC039:: CapsWordAutoOffNativeKey("Space")')
		&& InStr(Src, 'SC01C:: CapsWordAutoOffNativeKey("Enter")'),
		"both actual native delimiter hotkeys must enter the same owner")
}
Test("capsword: Space and Enter enter the bounded delimiter owner (capsword-space-release-timeout)",
	_CSRT_NativeDelimitersEnterTheOwner)
