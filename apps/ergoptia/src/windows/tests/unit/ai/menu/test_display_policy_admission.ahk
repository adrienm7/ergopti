; apps/ergoptia/src/windows/tests/unit/ai/menu/test_display_policy_admission.ahk

; ==============================================================================
; MODULE: Prediction Display Admission
; DESCRIPTION:
; Calls _shared/ai/data/display_policy.ahk directly: which snapshot admits each
; display checkbox, which drift between render and click refuses it, and the
; value an admitted click publishes.
;
; ROOT CAUSE ENCODED:
; A held menu row writes a setting: an admission one gate short writes it for
; an owner that was replaced, blocked or never able to show the choice.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; A copy of Base with one member replaced, or removed when Value is unset.
_LDPA_With(Base, Name, Value := unset) {
	Copy := Base.Clone()
	if IsSet(Value)
		Copy[Name] := Value
	else
		Copy.Delete(Name)
	return Copy
}

_LDPA_Streaming(Owner) {
	return Map("owner", Owner, "generation", 3, "platform", "ahk", "backend", "ollama", "streaming", false,
		"enabled", true, "paused", false, "blocked", false, "progressive", true)
}

_LDPA_Indent(Owner) {
	return Map("owner", Owner, "generation", 3, "backend", "ollama", "indentation", 0, "progressive", false,
		"count", 2, "enabled", true, "paused", false, "blocked", false)
}

_LDPA_InfoBar(Owner) {
	return Map("owner", Owner, "generation", 3, "backend", "ollama", "info_bar", false, "enabled", true,
		"paused", false, "blocked", false)
}

_LDPA_Ready(Ready, Snapshot) {
	return Ready.Call(Snapshot) ? 1 : 0
}

; The admission gates every snapshot kind shares.
_LDPA_CommonGates(Ready, Base, Booleans, Label) {
	AssertEqual(1, _LDPA_Ready(Ready, Base), Label . ": the whole snapshot is admitted")
	AssertEqual(0, _LDPA_Ready(Ready, ""), Label . ": no snapshot")
	AssertEqual(0, _LDPA_Ready(Ready, []), Label . ": no map")
	for Field in Base {
		; The indentation gate itself does not read the backend: its intent does
		if !(Label == "indentation" && Field == "backend")
			AssertEqual(0, _LDPA_Ready(Ready, _LDPA_With(Base, Field)), Label . ": missing " . Field)
	}
	for Field in Booleans {
		for Bad in [2, -1, "1", "", 1.0, 0.0]
			AssertEqual(0, _LDPA_Ready(Ready, _LDPA_With(Base, Field, Bad)),
				Label . ": " . Field . " = <" . Bad . "> is no boolean")
	}
	for Bad in [-1, 1.5, "1"]
		AssertEqual(0, _LDPA_Ready(Ready, _LDPA_With(Base, "generation", Bad)), Label . ": generation " . Bad)
	AssertEqual(1, _LDPA_Ready(Ready, _LDPA_With(Base, "generation", 0)), Label . ": generation zero")
	AssertEqual(0, _LDPA_Ready(Ready, _LDPA_With(Base, "enabled", false)), Label . ": disabled")
	AssertEqual(0, _LDPA_Ready(Ready, _LDPA_With(Base, "blocked", true)), Label . ": blocked")
	AssertEqual(1, _LDPA_Ready(Ready, _LDPA_With(Base, "paused", true)), Label . ": a pause does not refuse")
}





; =====================================
; =====================================
; ======= 2/ Polarity and count =======
; =====================================
; =====================================

_LDPA_Polarity() {
	for Convert in [LLM_DisplayShowAll, LLM_DisplayProgressive] {
		AssertEqual(0, Convert.Call(true))
		AssertEqual(1, Convert.Call(false))
		for Bad in [2, -1, "1", "0", "", 1.0] {
			Reason := "(accepted)"
			try Convert.Call(Bad)
			catch TypeError as Refusal
				Reason := Refusal.Message
			AssertEqual("Progressive display must be boolean.", Reason, "<" . Bad . ">")
		}
	}
}
Test("LLM display policy: the stored preference is the opposite of the checkbox", _LDPA_Polarity)

_LDPA_ShowAllNeedsTwoSlots() {
	AssertEqual(1, LLM_DisplayShowAllReady(2))
	AssertEqual(1, LLM_DisplayShowAllReady(3, false))
	AssertEqual(0, LLM_DisplayShowAllReady(1))
	AssertEqual(0, LLM_DisplayShowAllReady(0))
	AssertEqual(0, LLM_DisplayShowAllReady("2"))
	AssertEqual(0, LLM_DisplayShowAllReady(2.5))
	AssertEqual(0, LLM_DisplayShowAllReady(2, true))
	AssertEqual(0, LLM_DisplayShowAllReady(2, "0"))
	AssertEqual(0, LLM_DisplayShowAllReady(2, 0.0))
}
Test("LLM display policy: showing all at once needs two prediction slots", _LDPA_ShowAllNeedsTwoSlots)





; ==================================
; ==================================
; ======= 3/ Token streaming =======
; ==================================
; ==================================

_LDPA_Transports() {
	for Row in [["hs", "ollama", 1], ["hs", "mlx", 1], ["hs", "openai", 0], ["ahk", "ollama", 1],
		["ahk", "mlx", 0], ["ahk", "openai", 0], ["linux", "ollama", 1], ["linux", "mlx", 0],
		["web", "ollama", 0], ["web", "mlx", 0], ["HS", "ollama", 0], ["ahk", "Ollama", 0]]
		AssertEqual(Row[3], LLM_DisplayStreamingCapable(Row[1], Row[2]) ? 1 : 0, Row[1] . " " . Row[2])
}
Test("LLM display policy: each driver streams only its own transports", _LDPA_Transports)

_LDPA_StreamingAdmission() {
	Base := _LDPA_Streaming({})
	_LDPA_CommonGates(LLM_DisplayStreamingReady, Base, ["streaming", "enabled", "paused", "blocked", "progressive"],
		"streaming")
	AssertEqual(1, _LDPA_Ready(LLM_DisplayStreamingReady, _LDPA_With(Base, "owner", "menu")))
	AssertEqual(0, _LDPA_Ready(LLM_DisplayStreamingReady, _LDPA_With(Base, "owner", "")))
	AssertEqual(0, _LDPA_Ready(LLM_DisplayStreamingReady, _LDPA_With(Base, "owner", 4)))
	AssertEqual(1, _LDPA_Ready(LLM_DisplayStreamingReady, _LDPA_With(Base, "streaming", true)))
	AssertEqual(0, _LDPA_Ready(LLM_DisplayStreamingReady, _LDPA_With(Base, "progressive", false)))
	AssertEqual(0, _LDPA_Ready(LLM_DisplayStreamingReady, _LDPA_With(Base, "backend", "openai")))
}
Test("LLM display policy: token streaming is admitted only from a whole live snapshot", _LDPA_StreamingAdmission)

_LDPA_Refused(Decision, Label) {
	AssertEqual(0, Decision["admitted"], Label)
	AssertFalse(Decision.Has("value"), Label . ": a refusal publishes nothing")
}

_LDPA_StreamingIntentNeedsTheSameSource() {
	Owner := {}
	Base := _LDPA_Streaming(Owner)
	Decision := LLM_DisplayStreamingIntent(Base, Base.Clone())
	AssertEqual(1, Decision["admitted"])
	AssertEqual(1, Decision["value"], "the click turns streaming on")
	On := _LDPA_With(Base, "streaming", true)
	Decision := LLM_DisplayStreamingIntent(On, On.Clone())
	AssertEqual(1, Decision["admitted"])
	AssertEqual(0, Decision["value"], "and off again")
	Blocked := _LDPA_With(Base, "blocked", true)
	_LDPA_Refused(LLM_DisplayStreamingIntent(Blocked, Base), "rendered blocked")
	_LDPA_Refused(LLM_DisplayStreamingIntent(Base, Blocked), "blocked since")
	_LDPA_Refused(LLM_DisplayStreamingIntent(Base, _LDPA_With(Base, "owner", {})), "another owner")
	_LDPA_Refused(LLM_DisplayStreamingIntent(Base, _LDPA_With(Base, "generation", 4)), "another generation")
	_LDPA_Refused(LLM_DisplayStreamingIntent(Base, On), "toggled since")
	Mac := _LDPA_With(Base, "platform", "hs")
	_LDPA_Refused(LLM_DisplayStreamingIntent(Mac, Base), "another platform")
	_LDPA_Refused(LLM_DisplayStreamingIntent(Mac, _LDPA_With(Mac, "backend", "mlx")), "another backend")
	Named := _LDPA_With(Base, "owner", "menu")
	_LDPA_Refused(LLM_DisplayStreamingIntent(Named, _LDPA_With(Base, "owner", "Menu")), "owner names keep their case")
}
Test("LLM display policy: a held streaming checkbox acts only on the source it showed",
	_LDPA_StreamingIntentNeedsTheSameSource)





; ==============================
; ==============================
; ======= 4/ Indentation =======
; ==============================
; ==============================

_LDPA_Feature(Values) {
	return Map("type", "number", "choice_values", Values)
}

_LDPA_IndentCatalogue() {
	Source := [-1, 0, 1]
	Values := LLM_DisplayIndentValues(_LDPA_Feature(Source))
	AssertEqual(3, Values.Length)
	AssertEqual(-1, Values[1])
	AssertEqual(1, Values[3])
	AssertFalse(Values == Source, "a copy, not the manifest's own array")
	AssertEqual(2, LLM_DisplayIndentValues(_LDPA_Feature([4, 5])).Length)
	Catalogue := "Indentation requires its canonical numeric choice catalogue."
	Ordered := "Indentation choices must be ordered contiguous integers."
	Rows := [["", Catalogue], [Map(), Catalogue], [Map("choice_values", [1, 2]), Catalogue],
		[Map("type", "string", "choice_values", [1, 2]), Catalogue], [Map("type", "number"), Catalogue],
		[_LDPA_Feature(Map(1, 1, 2, 2)), Catalogue], [_LDPA_Feature([]), Catalogue], [_LDPA_Feature([1]), Catalogue],
		[_LDPA_Feature(["1", 2]), Ordered], [_LDPA_Feature([1.0, 2]), Ordered], [_LDPA_Feature([1, 2.0]), Ordered],
		[_LDPA_Feature([1, 3]), Ordered], [_LDPA_Feature([2, 1]), Ordered], [_LDPA_Feature([1, 1]), Ordered],
		[_LDPA_Feature([1, 2, 4]), Ordered]]
	for Row in Rows {
		Reason := "(accepted)"
		try LLM_DisplayIndentValues(Row[1])
		catch TypeError as Refusal
			Reason := Refusal.Message
		AssertEqual(Row[2], Reason, "row " . A_Index)
	}
}
Test("LLM display policy: indentation choices are a contiguous integer catalogue", _LDPA_IndentCatalogue)

_LDPA_IndentAdmission() {
	Base := _LDPA_Indent({})
	_LDPA_CommonGates(LLM_DisplayIndentReady, Base, ["progressive", "enabled", "paused", "blocked"], "indentation")
	for Bad in ["menu", "", 4]
		AssertEqual(0, _LDPA_Ready(LLM_DisplayIndentReady, _LDPA_With(Base, "owner", Bad)), "owner <" . Bad . ">")
	for Bad in ["0", 0.5]
		AssertEqual(0, _LDPA_Ready(LLM_DisplayIndentReady, _LDPA_With(Base, "indentation", Bad)))
	AssertEqual(1, _LDPA_Ready(LLM_DisplayIndentReady, _LDPA_With(Base, "indentation", -2)))
	AssertEqual(0, _LDPA_Ready(LLM_DisplayIndentReady, _LDPA_With(Base, "count", 1)), "one slot")
}
Test("LLM display policy: indentation is admitted only from a whole multi-prediction owner", _LDPA_IndentAdmission)

_LDPA_IndentIntentNeedsTheSameSource() {
	Owner := {}
	Base := _LDPA_Indent(Owner)
	Values := [-1, 0, 1]
	for Wanted in Values {
		Decision := LLM_DisplayIndentIntent(Base, Base.Clone(), Wanted, Values)
		AssertEqual(1, Decision["admitted"])
		AssertEqual(Wanted, Decision["value"])
	}
	for Bad in [2, -2, "1", 1.0]
		_LDPA_Refused(LLM_DisplayIndentIntent(Base, Base, Bad, Values), "offset <" . Bad . ">")
	Blocked := _LDPA_With(Base, "blocked", true)
	_LDPA_Refused(LLM_DisplayIndentIntent(Blocked, Base, 1, Values), "rendered blocked")
	_LDPA_Refused(LLM_DisplayIndentIntent(Base, Blocked, 1, Values), "blocked since")
	for Field, Changed in Map("owner", {}, "generation", 4, "backend", "openai", "indentation", 1,
			"progressive", true, "count", 3)
		_LDPA_Refused(LLM_DisplayIndentIntent(Base, _LDPA_With(Base, Field, Changed), 1, Values), Field . " changed")
	NoBackend := _LDPA_With(Base, "backend")
	_LDPA_Refused(LLM_DisplayIndentIntent(NoBackend, Base, 1, Values), "rendered without a backend")
	_LDPA_Refused(LLM_DisplayIndentIntent(Base, NoBackend, 1, Values), "current without a backend")
}
Test("LLM display policy: a held indentation row acts only on the source it showed",
	_LDPA_IndentIntentNeedsTheSameSource)





; ===========================
; ===========================
; ======= 5/ Info bar =======
; ===========================
; ===========================

_LDPA_InfoBarAdmission() {
	Base := _LDPA_InfoBar({})
	_LDPA_CommonGates(LLM_DisplayInfoBarReady, Base, ["info_bar", "enabled", "paused", "blocked"], "info bar")
	for Bad in ["menu", "", 4]
		AssertEqual(0, _LDPA_Ready(LLM_DisplayInfoBarReady, _LDPA_With(Base, "owner", Bad)), "owner <" . Bad . ">")
	for Bad in ["", 4]
		AssertEqual(0, _LDPA_Ready(LLM_DisplayInfoBarReady, _LDPA_With(Base, "backend", Bad)), "backend <" . Bad . ">")
	AssertEqual(1, _LDPA_Ready(LLM_DisplayInfoBarReady, _LDPA_With(Base, "info_bar", true)))
}
Test("LLM display policy: the info bar needs no prediction count, only a whole live owner", _LDPA_InfoBarAdmission)

_LDPA_InfoBarIntentNeedsTheSameSource() {
	Base := _LDPA_InfoBar({})
	Decision := LLM_DisplayInfoBarIntent(Base, Base.Clone())
	AssertEqual(1, Decision["admitted"])
	AssertEqual(1, Decision["value"])
	On := _LDPA_With(Base, "info_bar", true)
	AssertEqual(0, LLM_DisplayInfoBarIntent(On, On.Clone())["value"])
	Blocked := _LDPA_With(Base, "blocked", true)
	_LDPA_Refused(LLM_DisplayInfoBarIntent(Blocked, Base), "rendered blocked")
	_LDPA_Refused(LLM_DisplayInfoBarIntent(Base, Blocked), "blocked since")
	for Field, Changed in Map("owner", {}, "generation", 4, "backend", "openai", "info_bar", true)
		_LDPA_Refused(LLM_DisplayInfoBarIntent(Base, _LDPA_With(Base, Field, Changed)), Field . " changed")
}
Test("LLM display policy: a held info bar checkbox acts only on the source it showed",
	_LDPA_InfoBarIntentNeedsTheSameSource)
