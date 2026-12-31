; tests/unit/keyboard/engine/keys/test_key_simple.ahk

; ==============================================================================
; MODULE: Delete, Escape, Backspace, Enter And Menu As Tap-Hold Keys
; DESCRIPTION:
; The five keys that only differ by their name: one table of cases, built for
; each. A tap types the key itself or runs its action, a hold owns its modifier
; or its layer, and the key's own auto-repeat is swallowed while it is held.
; Setups and traces: fixtures/keyboard/key_file_world.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; @param Id {String} The key's name in the settings.
; @param Code {String} Its scan code.
; @param Key {String} Its AutoHotkey name.
; @returns {Array} The cases every one of the five keys must satisfy.
_KSI_Cases(Id, Code, Key) {
	Tap := "tap." . Id . "=launch;", Ctrl := "mod." . Id . "=ctrl;", Nav := "layer." . Id . "=nav;"
	Hold := "roll_hold(" . Id . "," . Key . ",LCtrl,200)", Layer := "roll_layer(" . Id . "," . Key . ",200)"
	Action := "tap(" . Id . ") action:launch", Itself := "tap(" . Id . ") tapkey(" . Key . ")"
	Cases := [
		["nothing configured", "", Code, "native"],
		["an action without a hold", Tap, Code, Action],
		["an action under a held Shift", Tap, "+" . Code, "native"],
		["an action with the layer on", Tap . "on=layer", Code, "native"],
		["an action under a Kana AltGr", Tap . "on=kana", Code, "native"],
		["tapped under Ctrl", Tap . Ctrl, Code, Hold . " " . Action],
		["tapped under Ctrl without an action", Ctrl, Code, Hold . " " . Itself],
		["held as Ctrl", Tap . Ctrl . "tap=0", Code, Hold],
		["another key struck under Ctrl", Tap . Ctrl . "prior=0", Code, Hold],
		["typed before Ctrl was decided", Ctrl . "early=1", Code, Hold . " early: " . Itself],
		["Ctrl with its own delay", Ctrl . "tap=0;ms." . Id . "=350", Code, StrReplace(Hold, "200", "350")],
		["Ctrl with the layer on", Ctrl . "on=layer", Code, "native"],
		["Ctrl under a Kana AltGr", Ctrl . "on=kana", Code, "native"],
		["tapped under the layer", Tap . Nav, Code, Layer . " " . Action],
		["tapped under the layer without an action", Nav, Code, Layer . " " . Itself],
		["held as the layer", Tap . Nav . "tap=0", Code, Layer],
		["another key struck under the layer", Tap . Nav . "prior=0", Code, Layer],
		["typed before the layer was decided", Nav . "early=1", Code, Layer . " early: " . Itself],
		["the layer with its own delay", Nav . "tap=0;ms." . Id . "=350", Code, StrReplace(Layer, "200", "350")],
		["the layer already on", Nav . "on=layer", Code, "native"],
		["the layer under a Kana AltGr", Nav . "on=kana", Code, "native"],
		["a repeat of another key's press", Nav . "on=layer;owned=tab", Code, "native"]]
	for Chord in ["", "^", "!", "^!", "+", "^+", "!+", "^!+", "#", "^#", "!#", "^!#", "+#", "^+#", "!+#", "^!+#"]
		Cases.Push(["its own repeat under « " . Chord . " »", Nav . "on=layer;owned=" . Id, Chord . Code, "nothing"])
	return Cases
}

_KSI_Expect(Symbol, Id, Code, Key, More := [], Extra := "") {
	Cases := _KSI_Cases(Id, Code, Key)
	Cases.Push(More*)
	KeyFileExpect(Symbol, Cases, Extra)
}

; An action that names the key itself is the key.
_KSI_Itself(Id, Code, Key) => [
	["the key itself as its own action", "tap." . Id . "=" . Id, Code, "native"],
	["the key itself under Ctrl", "tap." . Id . "=" . Id . ";mod." . Id . "=ctrl", Code,
		"roll_hold(" . Id . "," . Key . ",LCtrl,200) tap(" . Id . ") tapkey(" . Key . ")"]]

Test("delete key: taps, holds and its own repeat (keyboard-windows)",
	() => _KSI_Expect("_DeleteDispatch", "delete", "SC153", "Delete", _KSI_Itself("delete", "SC153", "Delete")))
Test("escape key: taps, holds and its own repeat (keyboard-windows)",
	() => _KSI_Expect("_EscapeDispatch", "escape", "SC001", "Escape", _KSI_Itself("escape", "SC001", "Escape")))
Test("backspace key: taps, holds and its own repeat (keyboard-windows)",
	() => _KSI_Expect("_BackspaceDispatch", "backspace", "SC00E", "BackSpace", _KSI_Itself("backspace", "SC00E", "BackSpace")))
Test("menu key: taps, holds and its own repeat (keyboard-windows)",
	() => _KSI_Expect("_ContextMenuDispatch", "context_menu", "SC15D", "AppsKey"))

_KSI_Enter() {
	More := _KSI_Itself("enter", "SC01C", "Enter")
	More.Push(
		["the end of a hotstring", "on=hotstring", "SC01C", "expand(Enter)"],
		["a hotstring that does not expand", "on=hotstring;deny=expand", "SC01C", "expand(Enter) passed(Enter) tapkey(Enter)"],
		["Enter as its own action ends a hotstring", "tap.enter=enter;on=hotstring", "SC01C", "expand(Enter)"],
		["an action wins over a hotstring", "tap.enter=launch;on=hotstring", "SC01C", "tap(enter) action:launch"],
		["a shortcut that sends, its word to correct", "on=correction", "^SC01C", "corrects(Ctrl)"],
		["a new line, its word to correct", "on=correction", "+SC01C", "corrects(Shift)"],
		["a shortcut that sends, nothing to correct", "", "^SC01C", "native"],
		["a shortcut that sends, with the layer on", "on=correction,layer", "^SC01C", "native"],
		["a shortcut that sends, under a Kana AltGr", "on=correction,kana", "^SC01C", "native"],
		["a hotstring with the layer on", "on=hotstring,layer", "SC01C", "native"],
		["a hotstring under a Kana AltGr", "on=hotstring,kana", "SC01C", "native"])
	_KSI_Expect("_EnterDispatch", "enter", "SC01C", "Enter", More, "key_world_end_key.ahk")
}
Test("enter key: taps, holds, its own repeat and the hotstring it ends (keyboard-windows)", _KSI_Enter)
