; platform/input/created_hotkeys.ahk

; ==============================================================================
; MODULE: Created Hotkeys
; DESCRIPTION:
; Creates the hotkeys the driver always has, one group per criterion.
;
; FEATURES & RATIONALE:
; 1. AutoHotkey takes the keyboard for a hotkey written with `::` before it can
;    judge its #HotIf: a key struck in between ends the driver. A hotkey created
;    here exists only once the script runs, so none is written with `::`.
; 2. The first eligible variant of a hotkey answers, in the order of creation. The
;    entry script calls the functions that create them before any other hotkey.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ A Group Of Hotkeys =======
; =====================================
; =====================================

class CreatedHotkeys {
	; The input level of the driver's own hotkeys.
	static LEVEL := 2 ; system-api: an #InputLevel of AutoHotkey

	; @param Criterion {Func} What is asked at each press, given the hotkey's name; "" for none.
	; @param Level {Integer} The input level of the group.
	__New(Criterion := "", Level := CreatedHotkeys.LEVEL) {
		this.Criterion := Criterion
		this.Options := "I" . Level
	}

	; Creates one hotkey of the group.
	; @param Name {String} The hotkey, as Hotkey() names it.
	; @param Handler {Func} What it runs, given its name.
	Create(Name, Handler) {
		if (this.Criterion is Func)
			HotIf(this.Criterion)
		else
			HotIf()
		try
			Hotkey(Name, Handler, this.Options)
		finally
			HotIf()
	}
}
