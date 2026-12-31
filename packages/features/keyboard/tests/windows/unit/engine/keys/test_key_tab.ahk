; tests/unit/keyboard/engine/keys/test_key_tab.ahk

; ==============================================================================
; MODULE: Tab As A Tap-Hold Key
; DESCRIPTION:
; A press first accepts what is shown for it, a prediction, then a completion or a result;
; otherwise it taps, holds, or holds Alt for the window switcher. Setups and
; traces: fixtures/keyboard/key_file_world.ahk and key_world_tab.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

global _KTB_ACCEPTED := "accept(physical,0) cancel_timer claim(tab) wait(SC00F,9000) unclaim(tab)"
global _KTB_COMPLETED := "complete claim(tab) wait(SC00F,9000) unclaim(tab)"
global _KTB_SWITCH := "tap.tab=alt_tab_monitor;"

_KTB_Expect(Cases) => KeyFileExpect("_TabDispatch", Cases, "key_world_tab.ahk")

_KTB_Holds() => _KTB_Expect([
	["nothing configured", "", "SC00F", "native"],
	["an action without a hold", "tap.tab=launch", "SC00F", "tap(tab) action:launch"],
	["an action with the layer on", "tap.tab=launch;on=layer", "SC00F", "native"],
	["an action under a Kana AltGr", "tap.tab=launch;on=kana", "SC00F", "native"],
	["held as Ctrl", "tap.tab=launch;mod.tab=ctrl;ms.tab=350;tap=0", "SC00F", "roll_hold(tab,SC00F,LCtrl,350)"],
	["tapped under Ctrl", "tap.tab=launch;mod.tab=ctrl", "SC00F", "roll_hold(tab,SC00F,LCtrl,200) tap(tab) action:launch"],
	["tapped under Ctrl without an action", "mod.tab=ctrl", "SC00F", "roll_hold(tab,SC00F,LCtrl,200) tap(tab) tapkey(Tab)"],
	["Ctrl with the layer on", "mod.tab=ctrl;on=layer", "SC00F", "native"],
	["held as the layer", "tap.tab=launch;layer.tab=nav;ms.tab=350;tap=0", "SC00F", "roll_layer(tab,SC00F,350)"],
	["tapped under the layer", "layer.tab=nav", "SC00F", "roll_layer(tab,SC00F,200) tap(tab) tapkey(Tab)"],
	["another key struck under the layer", "layer.tab=nav;prior=0", "SC00F", "roll_layer(tab,SC00F,200)"],
	["the layer already on", "layer.tab=nav;on=layer", "SC00F", "native"],
	["the end of a hotstring", "on=hotstring", "SC00F", "expand(Tab)"],
	["a hotstring that does not expand", "on=hotstring;deny=expand", "SC00F", "expand(Tab) passed(Tab) tapkey(Tab)"],
	["an action wins over a hotstring", "tap.tab=launch;on=hotstring", "SC00F", "tap(tab) action:launch"]
])
Test("tab key: taps, holds and the hotstring it ends (keyboard-windows)", _KTB_Holds)

_KTB_Accepts() {
	Cases := [
		["a refused prediction leaves a Tab", "prediction=hello;deny=accept", "SC00F", "accept(physical,0) tapkey(Tab)"],
		["a refused completion leaves a Tab", "on=completion;deny=complete", "SC00F", "complete tapkey(Tab)"],
		["the result of a sum is taken", "tap.tab=launch;on=sum", "SC00F", StrReplace(_KTB_COMPLETED, "complete", "take_sum")],
		["a refused result leaves a Tab", "on=sum;deny=take_sum", "SC00F", "take_sum tapkey(Tab)"],
		["a prediction hides the result", "prediction=hello;on=sum", "SC00F", _KTB_ACCEPTED],
		["a prediction with the layer on", "prediction=hello;on=layer", "SC00F", "native"],
		["an empty prediction is reported", "tap.tab=launch;on=empty", "SC00F", "refusal tap(tab) action:launch"],
		["a prediction hides the completion", "prediction=hello;on=completion", "SC00F", _KTB_ACCEPTED]]
	for Owner in ["", "tap.tab=launch;", "mod.tab=ctrl;", "layer.tab=nav;", "on=hotstring;", _KTB_SWITCH] {
		Cases.Push(["a prediction under « " . Owner . " »", Owner . "prediction=hello", "SC00F", _KTB_ACCEPTED])
		if (Owner != "on=hotstring;")
			Cases.Push(["a completion under « " . Owner . " »", Owner . "on=completion", "SC00F", _KTB_COMPLETED])
	}
	_KTB_Expect(Cases)
}
Test("tab key: whatever it is set to, a press first accepts what is shown (keyboard-windows)", _KTB_Accepts)

_KTB_Switcher() => _KTB_Expect([
	["tapped", _KTB_SWITCH, "SC00F", "down(LAlt) wait(SC00F,200) release(LAlt) tap(tab) alt_tab release(LAlt)"],
	["held", _KTB_SWITCH . "ms.tab=350;timeout=SC00F", "SC00F", "down(LAlt) wait(SC00F,350) wait(SC00F,9000) release(LAlt)"],
	["tapped with a held Left Alt that taps Tab", _KTB_SWITCH . "tap.left_alt=tab;down=SC038", "SC00F",
		"down(LAlt) wait(SC00F,200) tap(tab) press(Tab,Alt) release(LAlt)"],
	["tapped with Left Alt up", _KTB_SWITCH . "tap.left_alt=tab", "SC00F",
		"down(LAlt) wait(SC00F,200) release(LAlt) tap(tab) alt_tab release(LAlt)"],
	["tapped with a held Left Alt that taps something else", _KTB_SWITCH . "tap.left_alt=enter;down=SC038", "SC00F",
		"down(LAlt) wait(SC00F,200) release(LAlt) tap(tab) alt_tab release(LAlt)"],
	["Alt does not go down", _KTB_SWITCH . "deny=down", "SC00F", "down(LAlt) release(LAlt)"],
	["Alt does not come up", _KTB_SWITCH . "deny=release", "SC00F", "down(LAlt) wait(SC00F,200) release(LAlt) release(LAlt)"],
	["a cleanup as the press starts", _KTB_SWITCH . "at=owner#1>retire", "SC00F", "nothing"],
	["a pause as the press starts", _KTB_SWITCH . "at=owner#1>suspend", "SC00F", "nothing"],
	["a cleanup before the switcher opens", _KTB_SWITCH . "at=tap(tab)#1>retire", "SC00F",
		"down(LAlt) wait(SC00F,200) release(LAlt) tap(tab) untapped release(LAlt)"],
	["a cleanup before Alt+Tab", _KTB_SWITCH . "tap.left_alt=tab;down=SC038;at=tap(tab)#1>retire", "SC00F",
		"down(LAlt) wait(SC00F,200) tap(tab) untapped release(LAlt)"],
	["its key-up during the wait gives Alt back", _KTB_SWITCH . "timeout=SC00F;at=wait(SC00F,9000)#1>press SC00F up", "SC00F",
		"down(LAlt) wait(SC00F,200) wait(SC00F,9000) release(LAlt) release(LAlt)"],
	["its key-up after the switch has nothing to give back", _KTB_SWITCH, "SC00F,SC00F up",
		"down(LAlt) wait(SC00F,200) release(LAlt) tap(tab) alt_tab release(LAlt) nothing_held"],
	["a thread already uninterruptible stays so", _KTB_SWITCH . "on=critical", "SC00F",
		"down(LAlt) wait(SC00F,200) release(LAlt) tap(tab) alt_tab release(LAlt)"],
	["Ctrl+Tab", _KTB_SWITCH, "^SC00F", "press(Tab,Ctrl)"],
	["Ctrl+Shift+Tab", _KTB_SWITCH, "^+SC00F", "press(Tab,Ctrl Shift)"],
	["Shift+Tab", _KTB_SWITCH, "+SC00F", "press(Tab,Shift)"],
	["Win+Tab", _KTB_SWITCH, "#SC00F", "press(Tab,Win)"],
	["under a held Alt it is Alt for the system", _KTB_SWITCH, "!SC00F", "remap(LAlt)"],
	["with the layer on", _KTB_SWITCH . "on=layer", "SC00F", "native"]
])
Test("tab key: the window switcher holds Alt for the press and gives it back once (keyboard-windows)", _KTB_Switcher)

_KTB_Repeat() {
	Cases := [["a repeat of another key's press", "layer.tab=nav;on=layer;owned=space", "SC00F", "native"]]
	for Chord in ["", "^", "!", "^!", "+", "^+", "!+", "^!+", "#", "^#", "!#", "^!#", "+#", "^+#", "!+#", "^!+#"]
		Cases.Push(["its own repeat under « " . Chord . " »", "layer.tab=nav;on=layer;owned=tab", Chord . "SC00F", "nothing"])
	_KTB_Expect(Cases)
}
Test("tab key: its own repeat is swallowed under every chord while its press is owned (keyboard-windows)", _KTB_Repeat)
