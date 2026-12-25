; tests/unit/hotstrings/engine/template/run/test_entry_admission.ahk

; ==============================================================================
; MODULE: Template Entries Admitted And Dispatched
; DESCRIPTION:
; Which entries of a hotstring file may be templates, with the whole reason of a
; refusal, and how a trigger that was typed is handed to its template.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Admission =======
; ============================
; ============================

_TED_Refusal(Output, Template, HasAction, Entry := 0) {
	Refusal := "left over"
	Compiled := HsTplAdmitEntry(Output, Template, HasAction, &Refusal, Entry)
	if IsObject(Compiled)
		return "admitted " . (Compiled.Has("results") ? Compiled["pick"] . " " . Compiled["results"].Length : Compiled["nodes"].Length) . (Refusal == 0 ? "" : " with a refusal")
	return Compiled == 0 ? _TRL_Fields(Refusal) : "neither"
}

_TED_Admission() {
	Plain(Reason) => "name= pos=0 reason=" . Reason . " result=0"
	_TXP_AssertAll("the entry", _TED_Refusal, [["a", 1, false, "admitted 1"], ["a", true, false, "admitted 1"], ["{enter}b", 0, false, "admitted 2"], ["a", 2, false, Plain("template_not_boolean")], ["a", -1, false, Plain("template_not_boolean")], ["a", "true", false, Plain("template_not_boolean")], ["a", 1.0, false, Plain("template_not_boolean")],
		["a", 1, true, Plain("template_with_action")], ["a", 0, true, Plain("template_with_action")], [3, 1, false, Plain("template_not_boolean")], ["a", 0, false, Map("pick", "random"), Plain("alternatives_without_template")], ["a", 0, false, Map("alternatives", ["b"]), Plain("alternatives_without_template")],
		["a", 1, false, Map("other", 1), "admitted 1"], ["a", 1, false, Map("alternatives", ["b"]), "admitted choose 2"], ["a", 1, false, Map("alternatives", ["b", "c"], "pick", "random"), "admitted random 3"], ["a", 1, false, Map("pick", "random"), Plain("bad_alternatives")], ["a", 1, false, Map("alternatives", ["b"], "pick", "last"), Plain("bad_pick")],
		["b{nope}", 1, false, "name=nope pos=2 reason=unknown_variable result=0"], ["}", 1, false, "name= pos=1 reason=unbalanced_brace result=0"], ["a", 1, false, Map("alternatives", ["b", "cc{nope}"]), "name=nope pos=3 reason=unknown_variable result=3"], ["{ask:x}", 1, false, "name=ask pos=1 reason=unavailable_on_os result=0"], ["a", 1, false, Map("alternatives", ["{ask:x}"]), "name=ask pos=1 reason=unavailable_on_os result=2"]])
	AssertTrue(IsObject(HsTplAdmitEntry("a", 1, false)), "the reason may be left unasked")
}
Test("template entries: which are admitted, and the whole reason of a refusal (template-entry-admission)", _TED_Admission)





; ===========================
; ===========================
; ======= 2/ Dispatch =======
; ===========================
; ===========================

; Dispatches a trigger over noted ports; returns the options its run was given.
_TED_Dispatched(Spec, EndChar, Consume, OnScreen, Extra := 0, Nbsp := false) {
	global _HsTplPortsOverride, HSE_TypoNbspStripped
	Saved := [_HsTplPortsOverride, HSE_TypoNbspStripped]
	Armed := []
	Ports := _TEF_Ports(_TEF_Log())
	Ports["arm"] := (Fn, Ms) => Armed.Push(Ms)
	_HsTplPortsOverride := Ports, HSE_TypoNbspStripped := Nbsp
	try Given := HsTplDispatch(Spec, EndChar, Consume, OnScreen, Extra)
	finally _HsTplPortsOverride := Saved[1], HSE_TypoNbspStripped := Saved[2]
	AssertExact("1", _HUI_Join(Armed), "on the next turn of the timers")
	AssertTrue(Given["Pending"] == true, "the matcher is told to wait")
	Options := Given["Run"].Options
	return Type(Given["Run"]) . " " . Options["erase"] . "<" . Options["held"] . "><" . Options["tail"] . ">" . (Options["private"] ? " private" : "")
}

_TED_Dispatch() {
	Plain := HsTplAdmitEntry("x", 1, false)
	Spec := (Fields*) => _TED_Spec(Plain, Fields)
	_TXP_AssertAll("the dispatch", (Which) => _TED_Cases(Spec)[Which], [[1, "HsTplExpansion 2<><>"], [2, "HsTplExpansion 3<>< >"], [3, "HsTplExpansion 2<`n><`n>"], [4, "HsTplExpansion 3<><>"], [5, "HsTplExpansion 5<>< >"], [6, "HsTplExpansion 2<><> private"], [7, "HsTplExpansion 2<><>"], [8, "HsTplExpansion 3<><yz >"], [9, "HsTplExpansion 1<><>"], [10, "HsTplChoiceRun 2<><>"], [11, "HsTplChoiceRun 2<><>"], [12, "HsTplExpansion 2<`n><>"]])
}

_TED_Spec(Compiled, Fields) {
	Spec := { Trigger: "ab", EntryTemplate: Compiled }
	loop Fields.Length // 2
		Spec.%Fields[A_Index * 2 - 1]% := Fields[A_Index * 2]
	return Spec
}

_TED_Cases(Spec) {
	return [_TED_Dispatched(Spec(), "", false, true), _TED_Dispatched(Spec(), " ", false, true), _TED_Dispatched(Spec(), "`n", false, false), _TED_Dispatched(Spec(), " ", true, true), _TED_Dispatched(Spec(), " ", false, true, 2),
		_TED_Dispatched(Spec("IsPrivate", true), "", false, true), _TED_Dispatched(Spec("IsPrivate", false), "", false, true), _TED_Dispatched(Spec("TypedBack", "yz"), " ", false, true), _TED_Dispatched(Spec("Trigger", "😀"), "", false, true),
		_TED_Dispatched(Spec("EntryTemplate", HsTplAdmitEntry("{random:#x}", 1, false)), "", false, true), _TED_Dispatched(Spec("EntryTemplate", HsTplAdmitEntry("a", 1, false, , Map("alternatives", ["b"]))), "", false, true), _TED_Dispatched(Spec(), "`n", true, false)]
}
Test("template entries: what is erased and what is typed back after the trigger (template-entry-admission)", _TED_Dispatch)

_TED_Paused() {
	global _HsTplPortsOverride
	Saved := _HsTplPortsOverride
	AssertExact(0, Saved, "nothing replaces the driver's ports outside a test")
	Spec := { Trigger: "ab", EntryTemplate: HsTplAdmitEntry("x", 1, false) }
	try {
		_HsTplPortsOverride := "ports"
		AssertExact("TypeError: the template ports override must be a Map or 0", _TRF_Raised(() => HsTplDispatch(Spec, "", false, true)))
		Suspend(true)
		try AssertTrue(HsTplDispatch(Spec, "", false, true) == false, "nothing starts while the driver is paused")
		finally Suspend(false)
		_HsTplPortsOverride := 0
		Ports := _TEF_Ports(_TEF_Log())
		Armed := []
		Ports["arm"] := (Fn, Ms) => Armed.Push(Ms)
		_HUI_With([[HsTplDefaultPorts, () => Ports]], () => HsTplDispatch(Spec, "", false, true))
		AssertExact(1, Armed.Length, "the driver's own ports when no test gave any")
	} finally _HsTplPortsOverride := Saved
}
Test("template entries: a paused driver starts no template (template-entry-admission)", _TED_Paused)
