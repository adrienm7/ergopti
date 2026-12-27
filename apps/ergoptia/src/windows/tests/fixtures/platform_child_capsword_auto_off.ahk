; tests/fixtures/platform_child_capsword_auto_off.ahk

; ==============================================================================
; MODULE: CapsWord Auto-Off Boot Fixture
; DESCRIPTION:
; Loads shortcuts/engine/capsword_auto_off.ahk alone, as a key pressed during the
; boot meets it, and writes what it holds before anything used it.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\shortcuts\engine\capsword_auto_off.ahk

Boot() {
	global CapsWordEnabled
	Held := CapsWordAutoOff
	Out("settings '" . Held.Configured . "' '" . Held.Values . "'")
	Out("armed '" . Held.Armed . "' generation " . Held.Generation . " judged " . Held.Judged)
	Out("end '" . Held.EndFn . "' at '" . Held.LastPointer . "'")
	Out("timers " . Held.IdleRunning . " " . Held.MotionRunning . ", listeners " . Held.Subscriptions.Length
		. ", callbacks " . Held.Callbacks.Count)
	; The two hotkey criteria are live before the flag exists.
	Out("native " . CapsWordAutoOffEndsOnNativeKey("space") . " tap " . CapsWordAutoOffEndsOnTap("tab", ""))
}

ChildMain(Map("boot", Boot))
