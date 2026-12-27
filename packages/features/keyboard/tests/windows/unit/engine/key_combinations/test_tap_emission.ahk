; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_tap_emission.ahk

; ==============================================================================
; MODULE: Tap Emission
; DESCRIPTION:
; What a tap sends: the action of the catalogue, or a key under every modifier
; held at that moment, and what left Alt's Backspace deletes under Ctrl, Shift
; and AltGr. A pause that lands between two keys must send nothing more.
; ==============================================================================

#Requires AutoHotkey v2.0

_TEMI_Actions() {
	KTX_World(KTX_Scene(), _TEMI_ActionsBody)
}
_TEMI_ActionsBody() {
	global GESTURE_ACTIONS, TapHold
	GESTURE_ACTIONS := Map("run", { Fn: 1 }, "copy", { Key: "c", Mods: ["Ctrl"] }, "paste", { Key: "v", Mods: ["Ctrl"] }, "tab", { Key: "Tab", Mods: [] })
	Invoke(ActionId, Terminal := false) {
		Doors := Map("TerminalChordFor", (Id, Action) => { Key: Action.Key, Mods: Action.Mods, Terminal: Terminal },
			"TerminalChordEmit", "emitted", "_GestureWithPasteAdmission", (Press) => (Press.Call(), "pasted"), "TapCopySend", (KeyId, Press) => (Press.Call(), "copied"),
			"TapCopyCheckStop", 0, "GestureInvokeAction", "invoked", "LoggerDebug", 0, "LoggerWarn", 0)
		return KCX_Play(Doors, TapHoldInvokeAction.Bind("enter", ActionId))
	}
	AssertEqual("'' | LoggerDebug('TapHoldDispatch', 'No tap action configured for '{1}' (native pass-through).', 'enter')", Invoke(""), "with no action the key's own hotkey types")
	AssertEqual("'' | LoggerWarn('TapHoldDispatch', 'Missing tap action '{1}' for '{2}'.', 'gone', 'enter')", Invoke("gone"), "an action the catalogue lost is reported")
	AssertEqual("'' | LoggerDebug('TapHoldDispatch', 'Dispatching tap action '{1}' for '{2}'.', 'run', 'enter') GestureInvokeAction('run', 'tap_hold__enter')", Invoke("run"), "an action runs under the key's binding")
	AssertEqual("'' | LoggerDebug('TapHoldDispatch', 'Dispatching tap action '{1}' for '{2}'.', 'tab', 'enter') TerminalChordFor('tab', {Key: 'Tab', Mods: []}) TerminalChordEmit({Key: 'Tab', Mods: [], Terminal: 0}, <TapHoldEmitKeyTap>)", Invoke("tab"), "a keystroke is typed as its key")
	AssertEqual("'pasted' | LoggerDebug('TapHoldDispatch', 'Dispatching tap action '{1}' for '{2}'.', 'paste', 'enter') TerminalChordFor('paste', {Key: 'v', Mods: ['Ctrl']}) _GestureWithPasteAdmission(<function>) TerminalChordEmit({Key: 'v', Mods: ['Ctrl'], Terminal: 0}, <TapHoldEmitKeyTap>)", Invoke("paste"), "a paste asks for the clipboard first")
	AssertEqual("'copied' | LoggerDebug('TapHoldDispatch', 'Dispatching tap action '{1}' for '{2}'.', 'copy', 'enter') TerminalChordFor('copy', {Key: 'c', Mods: ['Ctrl']}) TapCopySend('enter', <function>) TerminalChordEmit({Key: 'c', Mods: ['Ctrl'], Terminal: 0}, <TapHoldEmitKeyTap>)", Invoke("copy"), "a copy is checked")
	AssertEqual("'' | LoggerDebug('TapHoldDispatch', 'Dispatching tap action '{1}' for '{2}'.', 'copy', 'enter') TerminalChordFor('copy', {Key: 'c', Mods: ['Ctrl']}) TapCopyCheckStop() TerminalChordEmit({Key: 'c', Mods: ['Ctrl'], Terminal: 1}, <TapHoldEmitKeyTap>)", Invoke("copy", true), "but not in a terminal, where a second one could interrupt a program")
	AssertEqual("'' | LoggerDebug('TapHoldDispatch', 'Dispatching tap action '{1}' for '{2}'.', 'tab', 'enter') TerminalChordFor('tab', {Key: 'Tab', Mods: []}) TapCopyCheckStop() TerminalChordEmit({Key: 'Tab', Mods: [], Terminal: 1}, <TapHoldEmitKeyTap>)", Invoke("tab", true), "any key of a terminal's ends an earlier check")
	TapHold := Map("keys", Map("enter", Map("tap_action", "run")), "layers", Map())
	AssertEqual("'' | TapHoldInvokeAction('enter', 'run')", KCX_Play(Map("TapHoldInvokeAction", ""), _TapHoldInvokeConfiguredAction.Bind("enter")), "the configured action by default")
	AssertEqual("'dispatched' | TapHoldDispatchTap('enter', <function>)", KCX_Play(Map("TapHoldDispatchTap", "dispatched"), _TapHoldFireAction.Bind("enter")),
		"through the one gate of every tap")
}
Test("tap emission: a tap runs the action set for its key", _TEMI_Actions)

_TEMI_KeyUnderModifiers() {
	KTX_World(KTX_Scene(), _TEMI_KeyUnderModifiersBody)
}
_TEMI_KeyUnderModifiersBody() {
	global _TapHoldModifierIsHeld, _TapHoldTapInDispatch
	Held := ""
	_TapHoldModifierIsHeld := (Name) => Name == Held
	Emit := (Key, Mods?) => KCX_Play(Map("TextPressKey", 1, "LLM_Tooltip_FireTabOrAccept", "tab"), TapHoldEmitKeyTap.Bind(Key, Mods?))
	AssertEqual("1 | TextPressKey('BackSpace', [])", Emit("BackSpace"), "a key alone")
	AssertEqual("1 | TextPressKey('Left', ['Ctrl', 'Shift'])", Emit("Left", ["Ctrl", "Shift"]), "with its own modifiers")
	AssertEqual("'tab' | LLM_Tooltip_FireTabOrAccept([], 0)", Emit("Tab"), "a Tab may accept a shown prediction")
	AssertEqual("1 | TextPressKey('Tab', ['Shift'])", Emit("Tab", ["Shift"]), "a Shift+Tab may not")
	_TapHoldTapInDispatch := "alt_gr"
	AssertEqual("'tab' | LLM_Tooltip_FireTabOrAccept([], {key_id: 'alt_gr', kind: 'tap_hold_tap'})", Emit("Tab"), "the Tab of a tap is the user's own")
	for Name in ["LCtrl", "RCtrl", "LShift", "RShift", "LAlt", "RAlt", "LWin", "RWin"] {
		Held := Name
		AssertEqual("1 | TextPressKey('BackSpace', 'Blind')", Emit("BackSpace"), "under " . Name . " the key is sent as under a held key")
	}
	AssertEqual("1 | TextPressKey('Left', 'Blind Ctrl Shift')", Emit("Left", ["Ctrl", "Shift"]), "its own modifiers are kept")
	AssertEqual("'tab' | LLM_Tooltip_FireTabOrAccept('Blind', {key_id: 'alt_gr', kind: 'tap_hold_tap'})", Emit("Tab"), "so is a Tab's")
	Held := "SC138"
	AssertEqual(0, TapHoldAnyModifierHeld(), "a Kana AltGr is no modifier for AutoHotkey")
}
Test("tap emission: a key is sent under every modifier held", _TEMI_KeyUnderModifiers)

_TEMI_AltGrKinds() {
	Kana := (Setup, Prepare := 0) => KTX_World(KTX_Scene(Setup), _TEMI_KanaBody.Bind(Prepare))
	AssertEqual("1", Kana({ Kana: true, Fake: false }), "a Kana AltGr held")
	AssertEqual("0", Kana({}), "a standard one is a modifier like another")
	for Missing in ["family", "state"]
		AssertEqual("0", Kana({ Kana: true, Fake: false }, Missing), "before the " . Missing . " is known")
	Held := (Down, Real, Setup := 0) => KTX_World(KTX_Scene(Setup), TapHoldUserLCtrlHeld.Bind((Name) => InStr(Down, Name) > 0, (Name) => Name == "SC01D" ? Real : 5))
	AssertEqual("0 1 0 1 0", Held("", 1) . " " . Held("SC01D", 0) . " " . Held("SC01D RAlt", 0) . " " . Held("SC01D RAlt", 1) . " " . Held("SC01D RAlt", -1),
		"the LCtrl under an AltGr is the user's only when the native ledger saw it")
	AssertEqual(1, Held("SC01D RAlt", 0, { Fake: false }), "where AltGr adds none it is always theirs")
	AssertEqual("0 | KS_IsDown('SC01D') KS_IsDown('RAlt') KS_RealPressState('SC01D')",
		KTX_World(KTX_Scene(), () => KCX_Play(Map("KS_IsDown", 1, "KS_RealPressState", 0), TapHoldUserLCtrlHeld)), "the native ledger is asked by default")
}
_TEMI_KanaBody(Missing) {
	global _ALTGR_KANA_FIXUP, _TapHoldModifierIsHeld := (Name) => Name == "SC138"
	Family := _ALTGR_KANA_FIXUP
	if (Missing == "family")
		_ALTGR_KANA_FIXUP := unset
	if (Missing == "state")
		_TapHoldModifierIsHeld := unset
	try return TapHoldKanaAltGrHeld()
	finally _ALTGR_KANA_FIXUP := Family
}
Test("tap emission: an AltGr and its LCtrl are told from the user's own keys", _TEMI_AltGrKinds)

; What left Alt's Backspace tap sends under these keys. At runs a function at
; the nth question or key, counted together; what is still sent after it is late.
_TEMI_Backspace(Down, UserCtrl := false, OneShot := false, At := 0, During := 0, Epoch := unset) {
	Scene := KTX_Scene(), Count := 0
	Step(Text, Answer) {
		Count += 1, Scene.Say((At && Count > At && !InStr(Text, "?") ? "late " : "") . Text)
		if (Count == At)
			During.Call()
		return Answer
	}
	Scene.Doors := Map("OneShotShiftFix", (*) => Step("one-shot dropped", 0))
	return KTX_World(Scene, () => (_TEMI_RightCtrl(OneShot), RegExReplace(KTX_Tell(Scene, BackSpaceLogic.Bind(Epoch?,
		(Name) => Step(Name . "?", InStr(" " . Down . " ", " " . Name . " ") > 0), () => Step("Ctrl?", UserCtrl),
		(Key, Mods) => Step("[" . Mods . " " . Key . "]", 1))), " (Ctrl|SC11D|Shift)\?")))
}
_TEMI_RightCtrl(OneShot) {
	global TapHold := Map("keys", Map("right_ctrl", Map("tap_action", OneShot ? "one_shot_shift" : "copy")), "layers", Map())
}
_TEMI_DeletesByModifier() {
	for Row in [["", false, false, "0 |", "nothing held: the plain Backspace is left to the caller"],
			["Shift", true, false, "1 | [Ctrl Delete]", "Ctrl and Shift"], ["Shift SC11D", false, false, "1 | [Ctrl Delete]", "right Ctrl and Shift"],
			["SC11D", true, true, "1 | one-shot dropped [Ctrl Right] [Ctrl BackSpace]", "Ctrl and a right Ctrl that is a Shift"],
			["SC11D", false, true, "1 | one-shot dropped [ Right] [ BackSpace]", "a right Ctrl that is a Shift"],
			["Shift", false, false, "1 | [ Delete]", "Shift"], ["", true, false, "1 | [Ctrl BackSpace]", "Ctrl"], ["SC11D", false, false, "1 | [Ctrl BackSpace]", "right Ctrl"],
			["Shift SC11D", false, true, "1 | one-shot dropped [ Right] [ BackSpace]", "Shift and a right Ctrl that is a Shift"],
			["SC11D", true, false, "1 | [Ctrl BackSpace]", "both Ctrl"]]
		AssertEqual(Row[4] . " | ", _TEMI_Backspace(Row[1], Row[2], Row[3]), Row[5])
}
Test("tap emission: left Alt's Backspace deletes as the held keys say", _TEMI_DeletesByModifier)

; How many questions and keys a deletion takes.
_TEMI_Steps(Row) {
	Count := 0
	loop
		_TEMI_Backspace(Row[1], Row[2], Row[3], A_Index, () => Count += 1)
	until Count < A_Index
	return Count
}
; Every step of every branch is stopped by a pause, or by a pause already over.
_TEMI_PauseStopsTheDeletion() {
	global _TH_SyntheticEpoch
	Retire := () => _TH_SyntheticEpoch += 1
	for Row in [["", false, false], ["Shift", true, false], ["Shift SC11D", false, false], ["SC11D", true, true], ["SC11D", false, true], ["Shift", false, false],
			["", true, false], ["SC11D", false, false]] {
		loop _TEMI_Steps(Row) {
			Told := _TEMI_Backspace(Row[1], Row[2], Row[3], A_Index, Retire)
			_TEMI_AssertStopped(Told, KCX_Told(Row) . ", retired at step " . A_Index)
			try Told := _TEMI_Backspace(Row[1], Row[2], Row[3], A_Index, () => Suspend(true))
			finally Suspend(false)
			_TEMI_AssertStopped(Told, KCX_Told(Row) . ", paused at step " . A_Index)
		}
	}
	Suspend(true)
	try AssertEqual("1 | | ", _TEMI_Backspace("Shift", true), "a paused driver deletes nothing")
	finally Suspend(false)
	AssertEqual("1 |", KCX_Play(Map("KS_IsDown", 0, "TapHoldUserLCtrlHeld", 0), BackSpaceLogic.Bind(-1)), "nor asks what is held for a tap of before a pause")
	AssertEqual("1 | | ", _TEMI_Backspace("Shift", true, , , , -1), "nor does a tap of before a pause")
}
; A stopped tap answers that it is done, and sends nothing more.
_TEMI_AssertStopped(Told, Context) {
	AssertEqual("1", SubStr(Told, 1, 1), Context . ": the plain Backspace is not typed instead")
	AssertEqual(0, InStr(Told, "late "), Context . ": " . Told)
}
Test("tap emission: a pause stops a deletion where it is", _TEMI_PauseStopsTheDeletion)

_TEMI_LeftAltTap() {
	KTX_World(KTX_Scene(), _TEMI_LeftAltTapBody)
}
_TEMI_LeftAltTapBody() {
	global _TH_SyntheticEpoch
	Tap := (Answer) => KCX_Play(Map("BackSpaceLogic", Answer, "TapHoldEmitKeyTap", 1), _LAltBackspaceTap)
	Epoch := _TH_SyntheticEpoch
	AssertEqual("'' | BackSpaceLogic(" . Epoch . ")", Tap(true), "a deletion already typed")
	AssertEqual("'' | BackSpaceLogic(" . Epoch . ") TapHoldEmitKeyTap('BackSpace')", Tap(false), "the plain Backspace otherwise")
	AssertEqual("'' | BackSpaceLogic(" . Epoch . ")", Tap((*) => (_TH_SyntheticEpoch += 1, false)), "but not after a pause")
	try AssertEqual("'' | BackSpaceLogic(" . (Epoch + 1) . ")", Tap((*) => (Suspend(true), false)), "nor during one")
	finally Suspend(false)
	; The keys and the sender are the driver's own by default.
	AssertEqual("1 | TapHoldUserLCtrlHeld() KS_IsDown('Shift') TextPressKey('Delete', 'Ctrl')",
		KCX_Play(Map("TapHoldUserLCtrlHeld", 1, "KS_IsDown", 1, "TextPressKey", 1), BackSpaceLogic))
}
Test("tap emission: left Alt's tap types one Backspace", _TEMI_LeftAltTap)
