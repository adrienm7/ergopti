; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_tap_dispatch.ahk

; ==============================================================================
; MODULE: Tap Dispatch
; DESCRIPTION:
; What a tap does once its release was judged one: it may end Caps Word or the
; hotstring word, complete a hotstring, then run its action under the keys held.
; A pause that lands at any of these steps must stop the rest: a tap that runs
; after it would type in an application the user has moved on to.
; ==============================================================================

#Requires AutoHotkey v2.0

; Dispatches a tap of Tab, whose steps tell themselves. A step set in Setup.At
; runs during that step.
_TDIS_Play(Setup := 0, KeyId := "tab", Proven := false) {
	Usual := { Seconds: 0.3, Cancel: "", Rolling: false, Command: false, End: "", Completes: false, Caps: false, At: Map(), TapFn: 0 }
	if IsObject(Setup)
		for Name, Value in Setup.OwnProps()
			Usual.%Name% := Value
	Scene := KTX_Scene()
	Step := (Name, Answer) => (Args*) => (Scene.Say(Name . "(" . _KCX_Items(Args) . ")"), Usual.At.Has(Name) ? Usual.At[Name].Call() : 0, Answer)
	Scene.Doors := Map("TapHoldDuration", Usual.Seconds, "TapHoldShouldCancelTap", Step("alone?", Usual.Cancel), "TapHoldRollTapIsRunning", Usual.Rolling,
		"TapHoldRollTapDownTick", 77, "_TapHoldTapEndsCapsWord", Usual.Caps, "DisableCapsWord", Step("caps word off", 0), "TapHoldTapIsCommand", Usual.Command,
		"HS_ApplyEventWordReset", Step("word", 0), "HotstringEndCharOfTap", Step("end key", Usual.End), "HotstringCompleteEndKey", Step("hotstring", Usual.Completes),
		"TapHoldForgetTrackedKey", Step("forgotten", 0))
	Tap := IsObject(Usual.TapFn) ? Usual.TapFn : () => Scene.Say("tap of " . TapHoldTapInDispatch() . " " . KCX_Told(TapHoldTapProvenance()))
	return KTX_World(Scene, () => KTX_Tell(Scene, TapHoldDispatchTap.Bind(KeyId, Tap, Proven)) . "in dispatch '" . TapHoldTapInDispatch() . "'")
}
_TDIS_Runs() {
	AssertEqual("1 | alone?('tab', 330.0) end key('tab') tap of tab {key_id: 'tab', kind: 'tap_hold_tap'} forgotten('tab') | in dispatch ''", _TDIS_Play(), "a tap runs under its key's name, then the press is forgotten")
	AssertEqual("1 | end key('tab') tap of tab {key_id: 'tab', kind: 'tap_hold_tap'} forgotten('tab') | in dispatch ''", _TDIS_Play(, , true), "a tap already proven is not judged again")
	AssertEqual("0 | alone?('tab', 330.0) D<Dispatch blocked for 'tab' (a click, guard=330.0ms).> forgotten('tab') | in dispatch ''", _TDIS_Play({ Cancel: "a click" }), "a reason keeps it back, and is logged")
	AssertEqual("1 | alone?('tab', 330.0) end key('tab') tap of tab {key_id: 'tab', kind: 'tap_hold_tap'} forgotten('tab') | in dispatch ''", _TDIS_Play({ Cancel: "another key during hold", Rolling: true }), "the keys struck around a typing key are text")
	AssertEqual("0 | alone?('tab', 330.0) D<Dispatch blocked for 'tab' (a click, guard=330.0ms).> forgotten('tab') | in dispatch ''", _TDIS_Play({ Cancel: "a click", Rolling: true }), "a click is not")
	AssertEqual("0 | alone?('tab', 330.0) D<Dispatch blocked for 'tab' (another key during hold, guard=330.0ms).> forgotten('tab') | in dispatch ''", _TDIS_Play({ Cancel: "another key during hold" }), "nor is another key under a key that does not type")
	AssertEqual("1 | alone?('tab', 330.0) caps word off() end key('tab') tap of tab {key_id: 'tab', kind: 'tap_hold_tap'} forgotten('tab') | in dispatch ''", _TDIS_Play({ Caps: true }), "Caps Word may end")
	AssertEqual("1 | alone?('tab', 330.0) word('tap_hold_resets_word', 'tap of tab') end key('tab') tap of tab {key_id: 'tab', kind: 'tap_hold_tap'} forgotten('tab') | in dispatch ''", _TDIS_Play({ Command: true }), "a command may end the word being typed")
	for Row in [[0.2, 250], [0.23, 253], [0.2278, 250.58], [2, 2200]]
		AssertEqual(1, InStr(_TDIS_Play({ Seconds: Row[1] }), "1 | alone?('tab', " . String(Row[1] * 1100 < 250 ? 250 : Row[1] * 1100) . ")"),
			"activity is looked for a little beyond " . Row[1] . " s, a quarter of a second at least")
}
Test("tap dispatch: a judged tap runs its action once", _TDIS_Runs)

_TDIS_CompletesAHotstring() {
	AssertEqual("1 | alone?('tab', 330.0) end key('tab') hotstring('`t', 0) forgotten('tab') | in dispatch ''", _TDIS_Play({ End: "`t", Completes: true }), "a tap that types Tab may complete a hotstring instead")
	AssertEqual("1 | alone?('tab', 330.0) end key('tab') hotstring('`t', 0) tap of tab {key_id: 'tab', kind: 'tap_hold_tap'} forgotten('tab') | in dispatch ''", _TDIS_Play({ End: "`t" }), "with none to complete it types")
	AssertEqual("1 | alone?('tab', 330.0) end key('tab') hotstring('`t', 77) tap of tab {key_id: 'tab', kind: 'tap_hold_tap'} forgotten('tab') | in dispatch ''", _TDIS_Play({ End: "`t", Rolling: true }), "a typing key gives the time it went down")
}
Test("tap dispatch: a tap that types an ending key completes a hotstring", _TDIS_CompletesAHotstring)

_TDIS_PauseStopsTheRest() {
	global _TH_SyntheticEpoch
	Retire := () => _TH_SyntheticEpoch += 1
	AssertEqual("0 | alone?('tab', 330.0) | in dispatch ''", _TDIS_Play({ Caps: true, At: Map("alone?", Retire) }), "a pause while the press is judged")
	AssertEqual("0 | alone?('tab', 330.0) caps word off() | in dispatch ''", _TDIS_Play({ Caps: true, Command: true, At: Map("caps word off", Retire) }), "while Caps Word ends")
	AssertEqual("0 | alone?('tab', 330.0) word('tap_hold_resets_word', 'tap of tab') | in dispatch ''", _TDIS_Play({ Command: true, At: Map("word", Retire) }), "while the word ends")
	AssertEqual("0 | alone?('tab', 330.0) end key('tab') | in dispatch ''", _TDIS_Play({ At: Map("end key", Retire) }), "while a hotstring is looked for")
	AssertEqual("1 | alone?('tab', 330.0) end key('tab') | in dispatch ''", _TDIS_Play({ TapFn: Retire }), "one that lands during the tap keeps the next press's record")
	for Name in ["alone?", "caps word off", "word", "end key"] {
		try Told := _TDIS_Play({ Caps: true, Command: true, At: Map(Name, () => Suspend(true)) })
		finally Suspend(false)
		AssertEqual("0", SubStr(Told, 1, 1), "still paused at « " . Name . " »")
		AssertEqual("forgotten('tab')", Trim(StrSplit(SubStr(Told, InStr(Told, Name . "(")), ") ", , 2)[2], " |in dspatch'"), "nothing follows « " . Name . " »")
	}
	Suspend(true)
	try AssertEqual("0 | D<Dispatch blocked for 'tab' because script is suspended.> forgotten('tab') | in dispatch ''", _TDIS_Play(), "a paused driver judges nothing")
	finally Suspend(false)
}
Test("tap dispatch: a pause at any step stops the rest", _TDIS_PauseStopsTheRest)

_TDIS_NestedAndFailedTaps() {
	AssertEqual("1 | alone?('tab', 330.0) end key('tab') alone?('enter', 330.0) end key('enter') forgotten('enter') forgotten('tab') | in dispatch ''", _TDIS_Play({ TapFn: () => TapHoldDispatchTap("enter", () => 0) }), "a tap inside a tap gives the name back")
	AssertEqual("Error of _TDIS_Fails: no action", KCX_Raised(() => _TDIS_Play({ TapFn: _TDIS_Fails })), "an action that fails is told")
	AssertEqual("", TapHoldTapInDispatch(), "and leaves no tap running")
	AssertEqual("0", KCX_Told(TapHoldTapProvenance()), "outside a tap nothing is the user's own key")
}
_TDIS_Fails() {
	throw Error("no action")
}
Test("tap dispatch: the running tap is known by its key, and only while it runs", _TDIS_NestedAndFailedTaps)

_TDIS_Commands() {
	KTX_World(KTX_Scene(), _TDIS_CommandsBody)
}
_TDIS_CommandsBody() {
	global GESTURE_ACTIONS, TapHold
	GESTURE_ACTIONS := Map("run", { Fn: 1 }, "tab", { Key: "Tab", Mods: [] }, "shifted", { Key: "Tab", Mods: ["Shift"] }, "caps_word", { Fn: 1 },
		"caps_lock", { Fn: 1 }, "one_shot_shift", { Fn: 1 }, "ctrl", { Key: "c", Mods: ["Ctrl"] }, "alt", { Key: "c", Mods: ["Shift", "Alt"] },
		"win", { Key: "c", Mods: ["Win"] }, "enter", { Fn: 1 })
	for ActionId, IsCommand in Map("run", 1, "ctrl", 1, "alt", 1, "win", 1, "tab", 0, "shifted", 0, "caps_word", 0, "caps_lock", 0, "one_shot_shift", 0,
			"enter", 0, "", 0, "gone", 0) {
		TapHold := Map("keys", Map("enter", ActionId == "" ? Map() : Map("tap_action", ActionId)), "layers", Map())
		AssertEqual(IsCommand, TapHoldTapIsCommand("enter"), "« " . ActionId . " » on Enter")
	}
	for ActionId, Typing in TAP_HOLD_TYPING_TAP_ACTIONS
		AssertEqual(1, Typing, ActionId . " types")
	Judge := (ActionId) => KCX_Play(Map("TapHoldTapAction", ActionId), TapHoldTapIsCommand.Bind("enter"))
	AssertEqual("1", SubStr(Judge("run"), 1, 1), "prerequisite: the action is known")
	AssertEqual("0", SubStr(Judge("gone"), 1, 1), "an action the catalogue lost is no command")
	GESTURE_ACTIONS := unset
	AssertEqual("0", SubStr(Judge("run"), 1, 1), "with no catalogue read nothing is")
}
Test("tap dispatch: a command is an action, or a key under Ctrl, Alt or Win", _TDIS_Commands)

_TDIS_OwnShortcuts() {
	KTX_World(KTX_Scene(), _TDIS_OwnShortcutsBody)
}
_TDIS_OwnShortcutsBody() {
	global LayerEnabled, _TH_OwnedModifiers, _TapHoldTapInDispatch
	AssertEqual(0, TapHoldOwnsShortcut(), "nothing is under way")
	for ModKey, Makes in Map("LShift", 0, "RShift", 0, "Shift", 0, "RAlt", 0, "LCtrl", 1, "LAlt", 1, "LShiftX", 1) {
		_TH_OwnedModifiers := Map("tab", ModKey)
		AssertEqual(Makes, TapHoldOwnsShortcut(), "Tab held as " . ModKey)
	}
	_TH_OwnedModifiers := Map("a", "LShift", "tab", ["LShift", "LWin"])
	AssertEqual(1, TapHoldOwnsShortcut(), "one member is enough")
	AssertEqual(1, KTX_World(KTX_Scene({ Fake: false }), () => _TH_HoldMakesShortcuts("RAlt")), "right Alt is a plain Alt on QWERTY")
	_TH_OwnedModifiers := Map(), LayerEnabled := true
	AssertEqual(1, TapHoldOwnsShortcut(), "the navigation layer is held")
	LayerEnabled := false, _TapHoldTapInDispatch := "tab"
	AssertEqual(1, TapHoldOwnsShortcut(), "a tap is running")
	_TapHoldTapInDispatch := unset
	AssertEqual("", TapHoldTapInDispatch(), "before the driver has started none is")
}
Test("tap dispatch: a shortcut the driver makes itself is known as its own", _TDIS_OwnShortcuts)

_TDIS_EndsCapsWord() {
	KTX_World(KTX_Scene(), _TDIS_EndsCapsWordBody)
}
_TDIS_EndsCapsWordBody() {
	global CapsWordEnabled := true, TapHold
	TapHold := Map("keys", Map("tab", Map("tap_action", "copy")), "layers", Map())
	Ends := () => KCX_Play(Map("CapsWordAutoOffEndsOnTap", "judged"), _TapHoldTapEndsCapsWord.Bind("tab"))
	AssertEqual("'judged' | CapsWordAutoOffEndsOnTap('tab', 'copy')", Ends(), "judged by what the tap does")
	CapsWordEnabled := false
	AssertEqual("0 |", Ends(), "with Caps Word off there is nothing to end")
	CapsWordEnabled := unset
	AssertEqual("0 |", Ends(), "nor before it is loaded")
}
Test("tap dispatch: Caps Word ends by what a tap does", _TDIS_EndsCapsWord)
