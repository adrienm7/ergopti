; tests/unit/hotstrings/engine/catalogue/families/test_register_everything.ahk

; ==============================================================================
; MODULE: Every Hotstring, In Order
; DESCRIPTION:
; The start and each change of a switch register all the hotstrings again. The
; order decides who wins when two share a trigger, so it is fixed.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Everything =======
; =============================
; =============================

; Registers everything with each family replaced by a note. Answers « result: steps ».
_REV_Register(Given, Args*) {
	global Features, SpaceAroundSymbols, _HotstringExtensionPacks
	Calls := [], Saved := [Features, IsSet(SpaceAroundSymbols) ? SpaceAroundSymbols : unset]
	World := { Refusal: "", Later: false, Features: Map(), Gated: false }
	for Name, Value in Given.OwnProps()
		World.%Name% := Value
	Note(Name) => (Args*) => (Calls.Push(Name . (Args.Length ? "(" . _HUI_Join(Args) . ")" : "")), 0)
	Fakes := [[HotstringsCommonAdmissionRefusal, (Given) => Given == World.Features ? World.Refusal : "other settings"],
		[LoggerError, (Tag, Text, *) => Calls.Push("log:" . Tag . ":" . Text)], [HSE_DeferredRegistrationCancel, Note("cancel")],
		[_HS_RegisterDistancesAndRolls, () => Calls.Push("distances[" . SpaceAroundSymbols . "]")], [_HS_RegisterAutocorrection, Note("autocorrection")],
		[_HS_RegisterTextExpansionAndDynamic, Note("expansion")], [_HS_RegisterPersonal, Note("personal")],
		[HotstringExtensions_Register, (Given, Packs, Allowed) => Calls.Push("packs(" . (Given == World.Features) . "|" . (Packs == _HotstringExtensionPacks) . "|" . Allowed . ")")],
		[IsCategoryGated, (Name) => Name == "Hotstrings" ? "gate" : "wrong"], [UserHotstringsInit, Note("code")], [HSE_DeferredRegistrationPending, () => World.Later],
		[TimerArmOneShotMs, (Fn, Ms) => Calls.Push("later(" . (Fn == HSE_LogCollisions ? 1 : Fn.Name) . "|" . Ms . ")")]]
	Run() {
		Features := World.Features
		return RegisterAllHotstrings(Args*)
	}
	try Answer := _HUI_With(Fakes, Run)
	finally {
		Features := Saved[1], SpaceAroundSymbols := Saved.Has(2) ? Saved[2] : unset
	}
	if Answer is Map {
		Text := Answer.Count
		for Key, Value in Answer
			Text .= " " . Key . "=" . (Value is Array ? "[" . _JoinParts(Value) . "]" : Value)
		Answer := Text
	}
	return Answer . ": " . _JoinParts(Calls)
}

_REV_Order() {
	Says(Expected, Args*) => AssertExact(Expected, _REV_Register(Args*))
	Steps(Deferred, Space := "") => "distances[" . Space . "] autocorrection(" . Deferred . ") expansion(" . Deferred . ") personal packs(1|1|gate) code"
	Says("1: cancel " . Steps(0) . " later(1|1) later(HSE_LongerIndexPrepare|1)", {})
	Says("1: " . Steps(1) . " later(1|1) later(HSE_LongerIndexPrepare|1)", {}, true)
	Says("1: " . Steps(1), { Later: true }, true)
	Says("0: log:Hotstrings:no file", { Refusal: "no file" })
	Says("0: log:Hotstrings:no file", { Refusal: "no file" }, true)
	; At the start the rest of the hotstrings still works without that one file.
	Says("3 committed=1 complete=0 unavailable=[autocorrection]: " . Steps(1) . " later(1|1) later(HSE_LongerIndexPrepare|1)", { Refusal: "no file" }, true, true)
	Says("3 committed=1 complete=1 unavailable=[]: cancel " . Steps(0) . " later(1|1) later(HSE_LongerIndexPrepare|1)", {}, false, true)
	Node(Value) => Map("hotstrings", Map(ConfigLeaf.DISTANCES_REDUCTION, Map("space_around_symbols", Value)))
	Says("1: cancel " . Steps(0, " ") . " later(1|1) later(HSE_LongerIndexPrepare|1)", { Features: Node(Map("enabled", true)) })
	for Settings in [Node(Map("enabled", false)), Node(Map()), Map("hotstrings", Map()), Map("hotstrings", Map(ConfigLeaf.DISTANCES_REDUCTION, Map()))]
		Says("1: cancel " . Steps(0) . " later(1|1) later(HSE_LongerIndexPrepare|1)", { Features: Settings })
}
Test("all hotstrings: each family in its order, and what a missing file stops (register-everything)", _REV_Order)
