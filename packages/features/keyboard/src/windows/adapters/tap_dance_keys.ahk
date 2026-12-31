; keyboard/adapters/tap_dance_keys.ahk

; ==============================================================================
; MODULE: Tap-Holds — The Tap-Dance Hotkeys
; DESCRIPTION:
; One press and one release hotkey per key a tap dance can be set on
; (_TapDanceKeyNames in tap_dance.ahk, which holds the logic). Each is eligible
; only while its key has a tap-dance slot, and is created before every key
; file's own hotkeys and before the block of roll_keys.ahk: the
; earliest-created eligible variant fires, so a key without a slot keeps its
; own hotkeys exactly as before. Kept apart so the test suites include the
; logic without hooking the keyboard.
;
; A typing key is also declared bare: the roll block declares these keys by
; exact chord, an exact chord beats the wildcard, and the second press of a
; dance would be another key there. A Shift or a Ctrl whose every hold is itself
; has a second pair, which lets the physical press through (~).
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================================================
; ========================================================
; ======= 2/ The navigation keys struck in a dance =======
; ========================================================
; ========================================================

; A copy counted before Right must run before Right drops the selection. The
; keys are named by scan code, as the AI tooltip's arrows are
; (ai/ui/menu/tab_accept.ahk): one scan-code hotkey on a key makes every hotkey
; naming it dead (project-ahk-scan-code-hotkey-shadows-the-key-name). The
; character and typing keys are in tap_hold/engine/roll_keys.ahk.
_TapDanceKeysOnTheNavigationKeysStruckInADance(ThisHotkey) {
	TapHoldRollOtherKey(ThisHotkey)
}

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
TapDanceKeysHotkeys() {
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("escape"))
	Keys.Create("$SC001", (ThisHotkey) => TapDanceKeyDown("escape"))
	Keys.Create("*$SC001", (ThisHotkey) => TapDanceKeyDown("escape"))
	Keys.Create("*$SC001 up", (ThisHotkey) => TapDanceKeyUp("escape"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("tab"))
	Keys.Create("$SC00F", (ThisHotkey) => TapDanceKeyDown("tab"))
	Keys.Create("*$SC00F", (ThisHotkey) => TapDanceKeyDown("tab"))
	Keys.Create("*$SC00F up", (ThisHotkey) => TapDanceKeyUp("tab"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("caps_lock"))
	Keys.Create("*$SC03A", (ThisHotkey) => TapDanceKeyDown("caps_lock"))
	Keys.Create("*$SC03A up", (ThisHotkey) => TapDanceKeyUp("caps_lock"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("left_shift"))
	Keys.Create("*$SC02A", (ThisHotkey) => TapDanceKeyDown("left_shift"))
	Keys.Create("*$SC02A up", (ThisHotkey) => TapDanceKeyUp("left_shift"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("left_shift", true))
	Keys.Create("~*$SC02A", (ThisHotkey) => TapDanceKeyDown("left_shift"))
	Keys.Create("~*$SC02A up", (ThisHotkey) => TapDanceKeyUp("left_shift"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("left_ctrl"))
	Keys.Create("*$SC01D", (ThisHotkey) => TapDanceKeyDown("left_ctrl"))
	Keys.Create("*$SC01D up", (ThisHotkey) => TapDanceKeyUp("left_ctrl"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("left_ctrl", true))
	Keys.Create("~*$SC01D", (ThisHotkey) => TapDanceKeyDown("left_ctrl"))
	Keys.Create("~*$SC01D up", (ThisHotkey) => TapDanceKeyUp("left_ctrl"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("win"))
	Keys.Create("*$SC15B", (ThisHotkey) => TapDanceKeyDown("win"))
	Keys.Create("*$SC15B up", (ThisHotkey) => TapDanceKeyUp("win"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("left_alt"))
	Keys.Create("*$SC038", (ThisHotkey) => TapDanceKeyDown("left_alt"))
	Keys.Create("*$SC038 up", (ThisHotkey) => TapDanceKeyUp("left_alt"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("space"))
	Keys.Create("$SC039", (ThisHotkey) => TapDanceKeyDown("space"))
	Keys.Create("*$SC039", (ThisHotkey) => TapDanceKeyDown("space"))
	Keys.Create("*$SC039 up", (ThisHotkey) => TapDanceKeyUp("space"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("right_ctrl"))
	Keys.Create("*$SC11D", (ThisHotkey) => TapDanceKeyDown("right_ctrl"))
	Keys.Create("*$SC11D up", (ThisHotkey) => TapDanceKeyUp("right_ctrl"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("right_ctrl", true))
	Keys.Create("~*$SC11D", (ThisHotkey) => TapDanceKeyDown("right_ctrl"))
	Keys.Create("~*$SC11D up", (ThisHotkey) => TapDanceKeyUp("right_ctrl"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("context_menu"))
	Keys.Create("*$SC15D", (ThisHotkey) => TapDanceKeyDown("context_menu"))
	Keys.Create("*$SC15D up", (ThisHotkey) => TapDanceKeyUp("context_menu"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("right_shift"))
	Keys.Create("*$SC036", (ThisHotkey) => TapDanceKeyDown("right_shift"))
	Keys.Create("*$SC036 up", (ThisHotkey) => TapDanceKeyUp("right_shift"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("right_shift", true))
	Keys.Create("~*$SC036", (ThisHotkey) => TapDanceKeyDown("right_shift"))
	Keys.Create("~*$SC036 up", (ThisHotkey) => TapDanceKeyUp("right_shift"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("enter"))
	Keys.Create("$SC01C", (ThisHotkey) => TapDanceKeyDown("enter"))
	Keys.Create("*$SC01C", (ThisHotkey) => TapDanceKeyDown("enter"))
	Keys.Create("*$SC01C up", (ThisHotkey) => TapDanceKeyUp("enter"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("backspace"))
	Keys.Create("$SC00E", (ThisHotkey) => TapDanceKeyDown("backspace"))
	Keys.Create("*$SC00E", (ThisHotkey) => TapDanceKeyDown("backspace"))
	Keys.Create("*$SC00E up", (ThisHotkey) => TapDanceKeyUp("backspace"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceKeyEligible("delete"))
	Keys.Create("$SC153", (ThisHotkey) => TapDanceKeyDown("delete"))
	Keys.Create("*$SC153", (ThisHotkey) => TapDanceKeyDown("delete"))
	Keys.Create("*$SC153 up", (ThisHotkey) => TapDanceKeyUp("delete"))
	Keys := CreatedHotkeys((ThisHotkey) => TapDanceHoldsKeysBack() and not LayerEnabled)
	for Name in ["*SC147", "*SC148", "*SC149", "*SC14B", "*SC14D", "*SC14F", "*SC150", "*SC151", "*SC152"] ; system-api: AutoHotkey's own names of its hotkeys
		Keys.Create(Name, _TapDanceKeysOnTheNavigationKeysStruckInADance)
}
