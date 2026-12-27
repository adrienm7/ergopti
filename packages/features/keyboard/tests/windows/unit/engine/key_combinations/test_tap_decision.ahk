; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_tap_decision.ahk

; ==============================================================================
; MODULE: Tap Decision
; DESCRIPTION:
; Whether a release types the key's tap. Everything that says no is here: a key
; combination that used the press, a key, a click or the wheel under it, and
; AutoHotkey's own key history, which sees the keys the tracker cannot. The
; reason is what the log shows a user whose tap did not come.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/core/report_child.ahk

_TDEC_TakenByACombination() {
	KTX_World(KTX_Scene(), _TDEC_TakenBody)
}
_TDEC_TakenBody() {
	global _TH_PressesTakenByCombination
	AssertEqual(0, _TH_TakePressTakenByCombination("tab", 250), "no combination used this press")
	TapHoldMarkPressTakenByCombination("tab", 1000)
	AssertEqual("1 0", _TH_TakePressTakenByCombination("tab", 250, 1250) . " " . _TH_PressesTakenByCombination.Count, "one did, and is asked once")
	TapHoldMarkPressTakenByCombination("tab", 1000)
	AssertEqual("0 0", _TH_TakePressTakenByCombination("tab", 250, 1251) . " " . _TH_PressesTakenByCombination.Count,
		"a mark older than any tap belongs to a press nobody asked about")
	TapHoldMarkPressTakenByCombination("tab")
	AssertEqual(1, _TH_TakePressTakenByCombination("tab", 60000), "the time is the system's by default")
}
Test("tap decision: a press a combination used types nothing", _TDEC_TakenByACombination)

; Decides a tap with the wheel answering Wheel, and tells the reason kept.
_TDEC_Decide(State, Wheel := false, Mark := false, Debug := true, Guard := unset) {
	Scene := KTX_Scene({ Doors: Map("LoggerIsDebugEnabled", Debug) })
	return KTX_World(Scene, _TDEC_DecideBody.Bind(Scene, State, Wheel, Mark, Guard?))
}
_TDEC_DecideBody(Scene, State, Wheel, Mark, Guard?) {
	global _TH_TapHoldTrackState, _TH_LastTapHoldCancelReason := "the reason of before"
	if IsObject(State)
		_TH_TapHoldTrackState["tab"] := State
	if Mark
		TapHoldMarkPressTakenByCombination("tab")
	Usual := HookDispatcher.GetOwnPropDesc("WasWheelSince")
	HookDispatcher.DefineProp("WasWheelSince", { Call: (Self, Since, Ms) => (Scene.Say("wheel since " . Since . " within " . Ms . "?"), Wheel) })
	try Told := KTX_Tell(Scene, TapHoldShouldCancelTap.Bind("tab", Guard?))
	finally HookDispatcher.DefineProp("WasWheelSince", Usual)
	return Told . "kept '" . _TH_LastTapHoldCancelReason . "'"
}
_TDEC_Reasons() {
	Down := Map("down_at", 77, "canceled_by_activity", false, "cancel_reason", "")
	AssertEqual("'' | D<No tap cancel needed for 'tab' (guard=250ms).> | kept ''", _TDEC_Decide(0), "a press the tracker never saw is a tap")
	AssertEqual("'' | wheel since 77 within 250? D<No tap cancel needed for 'tab' (guard=250ms).> | kept ''", _TDEC_Decide(Down), "so is one nothing happened under")
	AssertEqual("'wheel activity within 300ms' | wheel since 77 within 300? D<Tap canceled for 'tab' due to recent wheel activity (guard=300ms).> | kept 'wheel activity within 300ms'", _TDEC_Decide(Down, true, , , 300), "the wheel since its key-down cancels it")
	AssertEqual("'a click' | D<Tap canceled for 'tab' because key was already marked canceled while held.> | kept 'a click'", _TDEC_Decide(Map("canceled_by_activity", true, "cancel_reason", "a click", "down_at", 77)), "a click under it does, and is named")
	AssertEqual("'other input during key hold' | D<Tap canceled for 'tab' because key was already marked canceled while held.> | kept 'other input during key hold'", _TDEC_Decide(Map("canceled_by_activity", true, "cancel_reason", "", "down_at", 77)), "an unnamed use does too")
	AssertEqual("'other input during key hold' | D<Tap canceled for 'tab' because key was already marked canceled while held.> | kept 'other input during key hold'", _TDEC_Decide(Map("canceled_by_activity", true)), "however little is known of it")
	AssertEqual("'' | D<No tap cancel needed for 'tab' (guard=250ms).> | kept ''", _TDEC_Decide(Map("last_vk", 9), true), "with no key-down the wheel is not asked")
	AssertEqual("'first key of a key combination' | D<Tap canceled for 'tab' because a key combination used its press.> | kept 'first key of a key combination'", _TDEC_Decide(Down, true, true), "a combination is the first reason")
	for Arguments in [[0], [Down, true], [Map("canceled_by_activity", true)], [0, false, true]]
		AssertEqual(0, InStr(_TDEC_Decide(Arguments[1], Arguments.Has(2) && Arguments[2], Arguments.Has(3), false), "D<"), "nothing is logged without detailed logs")
}
Test("tap decision: each reason that keeps a tap back is named", _TDEC_Reasons)

; Decides the tap of a modifier hold whose last key in the history is Prior.
_TDEC_History(Prior, Setup := 0, HoldKeys := "LCtrl", Real := 0, KeyId := "caps_lock") {
	Scene := KTX_Scene(Setup), Scene.Doors["TapHoldShouldCancelTap"] := Scene.HasOwnProp("Reason") ? Scene.Reason : ""
	Scene.Doors["KS_RealPressState"] := (Name) => Name == "LCtrl" ? Real : "?"
	return KTX_World(Scene, _TDEC_HistoryBody.Bind(Scene, Prior, HoldKeys, KeyId))
}
_TDEC_HistoryBody(Scene, Prior, HoldKeys, KeyId) {
	global _TapHoldPriorKeyRead := () => Prior, _TH_LastTapHoldCancelReason := "none"
	return KTX_Tell(Scene, TapHoldShouldCancelHeldTap.Bind(KeyId, 250, HoldKeys)) . "kept '" . _TH_LastTapHoldCancelReason . "'"
}
_TDEC_KeyHistory() {
	Self := GetKeyName("SC03A"), Fake := GetKeyName("SC01D"), AltGr := KTX_World(KTX_Scene(), KS_AltGrKeyName)
	AssertEqual("'' | | kept 'none'", _TDEC_History(Self), "the key itself is last: it was pressed alone")
	AssertEqual("'another key in the key history during hold' | D<Tap canceled for 'caps_lock': 'F13' was pressed after it.> | kept 'another key in the key history during hold'", _TDEC_History("F13"), "another key was pressed after it")
	AssertEqual("'a click' | | kept 'none'", _TDEC_History(Self, { Reason: "a click" }), "what the tracker says comes first")
	AssertEqual("'' | | kept 'none'", _TDEC_History(Fake, , ["LShift", AltGr]), "the LCtrl of the AltGr this hold presses is no key of the user's")
	AssertEqual("0", InStr(_TDEC_History(Fake, , AltGr, -1), "history"), "nor is one the native ledger knows nothing of")
	for Row in [[Fake, "LShift", 0, "a LCtrl under another hold"], [Fake, AltGr, 1, "a LCtrl the user holds"], ["F13", AltGr, 0, "any other key under an AltGr"]]
		AssertEqual(1, InStr(_TDEC_History(Row[1], , Row[2], Row[3]), "'another key in the key history during hold'"), Row[4])
	AssertEqual("'another key in the key history during hold' | | kept 'another key in the key history during hold'", _TDEC_History("F13", { Doors: Map("LoggerIsDebugEnabled", false) }), "nothing is logged without detailed logs")
}
Test("tap decision: a modifier key taps only when it is the last key of the history", _TDEC_KeyHistory)

_TDEC_EmptyHistory() {
	AssertEqual("'another key in the key history during hold'", StrSplit(_TDEC_History(""), " |")[1], "an empty history proves nothing")
	AssertEqual(1, _TapHoldPriorKeyRead.Call() == A_PriorKey, "the history is AutoHotkey's own")
	; A process of its own: the report is made once for the life of the driver.
	AssertChildReport(["first", "another key in the key history during hold | The key history is empty after a press of 'caps_lock': no lone tap can be proven.",
		"second", "another key in the key history during hold | "], TestReportOfChild("fixtures\keyboard\empty_key_history_body.ahk"))
}
Test("tap decision: with an empty history no tap is proven, and the log says so once", _TDEC_EmptyHistory)

_TDEC_PriorKey() {
	Asked := []
	Named := (Name) => (Asked.Push(Name), "Tab")
	AssertEqual("1 0 0", TapHoldPriorKeyIsSelf("tab", "Tab", Named) . " " . TapHoldPriorKeyIsSelf("tab", "a", Named) . " " . TapHoldPriorKeyIsSelf("tab", "tab", Named),
		"the last key is compared by its exact name")
	AssertEqual("['SC00F', 'SC00F', 'SC00F']", KCX_Told(Asked), "asked by the key's scan code")
	AssertEqual(1, TapHoldPriorKeyIsSelf("caps_lock", GetKeyName("SC03A")), "the names are the layout's by default")
	AssertEqual(A_PriorKey == "Tab" ? 1 : 0, TapHoldPriorKeyIsSelf("tab", , Named), "and the last key is AutoHotkey's")
	KTX_World(KTX_Scene(), _TDEC_NamelessBody)
}
Test("tap decision: the last key pressed is named by the layout", _TDEC_PriorKey)

; Keys the layout gives no name. Each is reported once for the life of the
; driver, so every run of this test has keys of its own.
_TDEC_NamelessBody() {
	global _TH_TapHoldScToKeyId
	static Runs := 0
	Runs += 1, Usual := _TH_TapHoldScToKeyId, _TH_TapHoldScToKeyId := Map(0x701, "first " . Runs, 0x702, "second " . Runs)
	Ask := (Which, Prior) => StrReplace(KTX_Tell(KTX_Scene(), TapHoldPriorKeyIsSelf.Bind(Which . " " . Runs, Prior, (*) => "")), Which . " " . Runs, Which)
	try {
		AssertEqual("1 | W<Tap-hold key 'first' has no key name on this layout; its tap is guarded by the activity tracker only.> | ", Ask("first", "Oem1"), "the decision is left to the tracker, and the log says so")
		AssertEqual("1 | | ", Ask("first", "Oem1"), "once")
		AssertEqual("0 | | ", Ask("first", ""), "an empty history still proves nothing")
		AssertEqual("1 | W<Tap-hold key 'second' has no key name on this layout; its tap is guarded by the activity tracker only.> | ", Ask("second", "Oem1"), "each such key is reported")
	} finally _TH_TapHoldScToKeyId := Usual
}
