; keyboard/adapters/tap_dance_keys.ahk

; ==============================================================================
; MODULE: Tap-Holds — The Tap-Dance Hotkeys
; DESCRIPTION:
; One press and one release hotkey per key a tap dance can be set on
; (_TapDanceKeyNames in tap_dance.ahk, which holds the logic). Each is eligible
; only while its key has a tap-dance slot, and is created before every key
; file's own hotkeys and before the static block of roll_keys.ahk: the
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





; ======================================
; ======================================
; ======= 1/ The tap-dance keys =======
; ======================================
; ======================================

#HotIf TapDanceKeyEligible("escape")
$SC001::TapDanceKeyDown("escape")
*$SC001::TapDanceKeyDown("escape")
*$SC001 up::TapDanceKeyUp("escape")
#HotIf

#HotIf TapDanceKeyEligible("tab")
$SC00F::TapDanceKeyDown("tab")
*$SC00F::TapDanceKeyDown("tab")
*$SC00F up::TapDanceKeyUp("tab")
#HotIf

#HotIf TapDanceKeyEligible("caps_lock")
*$SC03A::TapDanceKeyDown("caps_lock")
*$SC03A up::TapDanceKeyUp("caps_lock")
#HotIf

#HotIf TapDanceKeyEligible("left_shift")
*$SC02A::TapDanceKeyDown("left_shift")
*$SC02A up::TapDanceKeyUp("left_shift")
#HotIf

#HotIf TapDanceKeyEligible("left_shift", true)
~*$SC02A::TapDanceKeyDown("left_shift")
~*$SC02A up::TapDanceKeyUp("left_shift")
#HotIf

#HotIf TapDanceKeyEligible("left_ctrl")
*$SC01D::TapDanceKeyDown("left_ctrl")
*$SC01D up::TapDanceKeyUp("left_ctrl")
#HotIf

#HotIf TapDanceKeyEligible("left_ctrl", true)
~*$SC01D::TapDanceKeyDown("left_ctrl")
~*$SC01D up::TapDanceKeyUp("left_ctrl")
#HotIf

#HotIf TapDanceKeyEligible("win")
*$SC15B::TapDanceKeyDown("win")
*$SC15B up::TapDanceKeyUp("win")
#HotIf

#HotIf TapDanceKeyEligible("left_alt")
*$SC038::TapDanceKeyDown("left_alt")
*$SC038 up::TapDanceKeyUp("left_alt")
#HotIf

#HotIf TapDanceKeyEligible("space")
$SC039::TapDanceKeyDown("space")
*$SC039::TapDanceKeyDown("space")
*$SC039 up::TapDanceKeyUp("space")
#HotIf

#HotIf TapDanceKeyEligible("right_ctrl")
*$SC11D::TapDanceKeyDown("right_ctrl")
*$SC11D up::TapDanceKeyUp("right_ctrl")
#HotIf

#HotIf TapDanceKeyEligible("right_ctrl", true)
~*$SC11D::TapDanceKeyDown("right_ctrl")
~*$SC11D up::TapDanceKeyUp("right_ctrl")
#HotIf

#HotIf TapDanceKeyEligible("context_menu")
*$SC15D::TapDanceKeyDown("context_menu")
*$SC15D up::TapDanceKeyUp("context_menu")
#HotIf

#HotIf TapDanceKeyEligible("right_shift")
*$SC036::TapDanceKeyDown("right_shift")
*$SC036 up::TapDanceKeyUp("right_shift")
#HotIf

#HotIf TapDanceKeyEligible("right_shift", true)
~*$SC036::TapDanceKeyDown("right_shift")
~*$SC036 up::TapDanceKeyUp("right_shift")
#HotIf

#HotIf TapDanceKeyEligible("enter")
$SC01C::TapDanceKeyDown("enter")
*$SC01C::TapDanceKeyDown("enter")
*$SC01C up::TapDanceKeyUp("enter")
#HotIf

#HotIf TapDanceKeyEligible("backspace")
$SC00E::TapDanceKeyDown("backspace")
*$SC00E::TapDanceKeyDown("backspace")
*$SC00E up::TapDanceKeyUp("backspace")
#HotIf

#HotIf TapDanceKeyEligible("delete")
$SC153::TapDanceKeyDown("delete")
*$SC153::TapDanceKeyDown("delete")
*$SC153 up::TapDanceKeyUp("delete")
#HotIf





; =========================================================
; =========================================================
; ======= 2/ The navigation keys struck in a dance =======
; =========================================================
; =========================================================

; A copy counted before Right must run before Right drops the selection. The
; keys are named by scan code, as the AI tooltip's arrows are
; (ai/ui/menu/tab_accept.ahk): one scan-code hotkey on a key makes every hotkey
; naming it dead (project-ahk-scan-code-hotkey-shadows-the-key-name). The
; character and typing keys are in tap_hold/engine/roll_keys.ahk.
#HotIf TapDanceHoldsKeysBack() and not LayerEnabled
*SC147::
*SC148::
*SC149::
*SC14B::
*SC14D::
*SC14F::
*SC150::
*SC151::
*SC152::
{
	TapHoldRollOtherKey(ThisHotkey)
}
#HotIf
