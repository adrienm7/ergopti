; tests/unit/hotstrings/engine/prefix/test_watcher_visible_decisions.ahk

; ==============================================================================
; MODULE: What the Bubble Announces Is What the Key Does
; DESCRIPTION:
; A bubble shows an answer of the engine. It is only published, then used by the
; key that follows, while the text, the place and the hotstrings it was computed
; from are still the same; once on screen it reaches the statistics and the
; predictions.
; ==============================================================================

#Requires AutoHotkey v2.0

; The engine's answer for « ct » + space, valid in the scene below.
_HVD_Decision(Overrides := {}) {
	Decision := { RegistryGeneration: 11, RuntimeDecisionGeneration: 12, PrefixContentGeneration: 13, PrefixInputContextGeneration: 14,
		BufferBefore: "ct", BufferAfterCompletion: "ct ", EndChar: " " }
	for Name, Value in Overrides.OwnProps()
		Decision.DefineProp(Name, { Value: Value })
	return Decision
}

_HVD_Scene(Fakes, Body) => _HWX_Scene(Fakes, Body, Map("HSE_RegistryGeneration", 11, "HSE_RuntimeDecisionGeneration", 12,
	"_PrefixContentGeneration", 13, "_PrefixInputContextGeneration", 14, "HSE_Buffer", "ct", "HSE_RebuildInProgress", false, "HSE_RegistryTransitionDepth", 0))

_HVD_Current() {
	Calls := [], UserCode := true
	Body() {
		global HSE_RebuildInProgress, HSE_RegistryTransitionDepth, HSE_Buffer
		AssertExact(1, _PrefixFireDecisionStillCurrent(_HVD_Decision()), "nothing changed")
		AssertExact(0, _PrefixFireDecisionStillCurrent("ct"))
		for Name in ["RegistryGeneration", "BufferBefore", "BufferAfterCompletion", "EndChar", "RuntimeDecisionGeneration", "PrefixContentGeneration", "PrefixInputContextGeneration"] {
			Decision := _HVD_Decision()
			Decision.DeleteProp(Name)
			AssertExact(0, _PrefixFireDecisionStillCurrent(Decision), "without " . Name)
		}
		for Name in ["RegistryGeneration", "RuntimeDecisionGeneration", "PrefixContentGeneration", "PrefixInputContextGeneration"]
			AssertExact(0, _PrefixFireDecisionStillCurrent(_HVD_Decision({ %Name%: 1 })), "another " . Name)
		AssertExact(0, _PrefixFireDecisionStillCurrent(_HVD_Decision({ BufferBefore: "Ct" })), "another text")
		HSE_RebuildInProgress := true
		AssertExact(0, _PrefixFireDecisionStillCurrent(_HVD_Decision()), "the hotstrings are being replaced")
		HSE_RebuildInProgress := false, HSE_RegistryTransitionDepth := 1
		AssertExact(0, _PrefixFireDecisionStillCurrent(_HVD_Decision()), "or are about to be")
		HSE_RegistryTransitionDepth := 0
		AssertExact("", _HWX_Take(Calls), "the user's code is not asked about the others")
		AssertExact(1, _PrefixFireDecisionStillCurrent(_HVD_Decision({ UserCodeGeneration: 3 })))
		UserCode := false
		AssertExact(0, _PrefixFireDecisionStillCurrent(_HVD_Decision({ UserCodeGeneration: 3 })), "the user's code answers for its own")
		AssertExact("code:3 code:3", _HWX_Take(Calls))
	}
	_HVD_Scene([[UserHotstringsPreviewStillCurrent, (Decision) => (Calls.Push("code:" . Decision.UserCodeGeneration), UserCode)]], Body)
}
Test("watcher decision: any change since the answer makes it void (watcher-visible-decision)", _HVD_Current)

_HVD_Completed() {
	Body() {
		for Row in [["ct ", " ", 1], ["Ct ", " ", 0], ["ct ", ";", 0], ["ct ", unset, 1], ["ct;", unset, 0]]
			AssertExact(Row[3], _PrefixFireDecisionStillCurrent(_HVD_Decision(), Row[1], Row.Has(2) ? Row[2] : unset), "row " . A_Index)
		AssertExact(1, _PrefixFireDecisionStillCurrent(_HVD_Decision({ BufferBefore: "elsewhere" }), "ct "), "the completed text is the one compared")
	}
	_HVD_Scene([], Body)
}
Test("watcher decision: it holds for the exact key it was computed for (watcher-visible-decision)", _HVD_Completed)

_HVD_Items() {
	Body() {
		global _PrefixVisibleFireDecisions
		Good := _HVD_Decision(), Old := _HVD_Decision({ RegistryGeneration: 1 })
		AssertExact("1|1|1|0|0", _HUI_Join([HotstringPrefixWatcherDecisionItemsStillCurrent(""), HotstringPrefixWatcherDecisionItemsStillCurrent(["text", { Text: "x" }]),
			HotstringPrefixWatcherDecisionItemsStillCurrent([{ FireDecision: Good }, {}]), HotstringPrefixWatcherDecisionItemsStillCurrent([{ FireDecision: Old }]),
			HotstringPrefixWatcherDecisionItemsStillCurrent([{ FireDecision: Good }, { FireDecision: Old }])]), "every row must still be true")
		AssertExact(1, HotstringPrefixWatcherPublishVisibleDecisions(["text", {}, { FireDecision: Good }]))
		AssertTrue(_PrefixVisibleFireDecisions.Length == 1 && _PrefixVisibleFireDecisions[1] == Good, "only the hotstring rows are kept")
		AssertExact(0, HotstringPrefixWatcherPublishVisibleDecisions([{ FireDecision: Good }, { FireDecision: Old }]))
		AssertExact(0, _PrefixVisibleFireDecisions.Length, "one outdated row voids them all")
		_PrefixVisibleFireDecisions := [Good]
		AssertExact(1, HotstringPrefixWatcherPublishVisibleDecisions(0))
		AssertExact(0, _PrefixVisibleFireDecisions.Length, "a bubble without rows announces no hotstring")
	}
	_HVD_Scene([], Body)
}
Test("watcher decision: a bubble is published whole or not at all (watcher-visible-decision)", _HVD_Items)

_HVD_Cleared() {
	Calls := [], Record := { Trigger: "ct" }
	Body() {
		global _PrefixVisibleFireDecisions, _KLLastShownSuggestion
		for Row in [[[], "emit:ct"], [[true], "emit:ct"], [[false], ""]] {
			_PrefixVisibleFireDecisions := [1], _KLLastShownSuggestion := Record
			AssertTrue(HotstringPrefixWatcherClearVisibleDecisions(Row[1]*) == Record, "the record is handed over")
			AssertExact(Row[2], _HWX_Take(Calls))
			AssertExact("0|", _PrefixVisibleFireDecisions.Length . "|" . _KLLastShownSuggestion)
		}
	}
	_HWX_Scene([[_PrefixEmitDetachedSuggestionDismissal, (Rec) => Calls.Push("emit:" . Rec.Trigger)]], Body)
}
Test("watcher decision: a hidden bubble announces nothing and hands its record over (watcher-visible-decision)", _HVD_Cleared)

_HVD_Claimed() {
	Spec := { Trigger: "ct" }, Asked := []
	Claim(Decision, Candidate := Spec, EndChar := " ", Buffer := "ct ") {
		global _PrefixVisibleFireDecisions
		_PrefixVisibleFireDecisions := Decision is Array ? Decision : [Decision]
		Answer := HotstringPrefixWatcherClaimVisibleDecision(Candidate, EndChar, Buffer)
		return IsObject(Answer) ? "claimed" : Answer . ""
	}
	Transient(Overrides := {}) => _HVD_Decision(Overrides).DefineProp("TransientKind", { Value: "combo" }).DefineProp("Spec", { Value: { Trigger: "@nn" } })
	Body() {
		global _PrefixVisibleFireDecisions
		Mine := _HVD_Decision({ SpecIdentity: ObjPtr(Spec) }), Other := _HVD_Decision({ SpecIdentity: 1 })
		AssertExact("claimed|0|0|0|0|0", _HUI_Join([Claim(Mine), Claim(Other), Claim(Mine, "ct"), Claim(Mine, , ";"), Claim(Mine, , , "xct "), Claim([])]))
		AssertExact("0", Claim(_HVD_Decision({ SpecIdentity: ObjPtr(Spec), RegistryGeneration: 1 })), "an outdated answer")
		_PrefixVisibleFireDecisions := [Other, Mine]
		AssertTrue(HotstringPrefixWatcherClaimVisibleDecision(Spec, " ", "ct ") == Mine, "the row of this very hotstring")
		_PrefixVisibleFireDecisions := 0
		AssertExact(0, HotstringPrefixWatcherClaimVisibleDecision(Spec, " ", "ct "))
		Combo := { TransientKind: "combo", Trigger: "@nn" }
		AssertExact("claimed|claimed|0|0|0|0", _HUI_Join([Claim(Transient(), Combo), Claim(Transient({ SpecIdentity: 0 }), Combo), Claim(Transient(), { TransientKind: "Combo", Trigger: "@nn" }),
			Claim(Transient(), { TransientKind: "combo", Trigger: "@NN" }), Claim(Transient(), { Trigger: "@nn" }), Claim(Transient(), { TransientKind: "combo" })]), "a combination is known by its kind and its text")
		AssertExact("0|0|0|0", _HUI_Join([Claim(_HVD_Decision(), Combo), Claim(_HVD_Decision({ TransientKind: "combo" }), Combo),
			Claim(_HVD_Decision({ TransientKind: "combo", Spec: "@nn" }), Combo), Claim(_HVD_Decision({ TransientKind: "combo", Spec: {} }), Combo)]), "an incomplete row is never used")
	}
	_HVD_Scene([], Body)
}
Test("watcher decision: the key does what the bubble says, for that hotstring only (watcher-visible-decision)", _HVD_Claimed)

; A bubble just painted: what it writes, for the rows Items.
_HVD_Present(Calls, Items, Token) {
	global _PrefixLastDrawWallMs
	_PrefixLastDrawWallMs := 0
	Answer := HotstringPrefixWatcherOnSurfacePresented(Items, Token)
	return Answer . " " . _PrefixLastDrawWallMs . " " . _HWX_Take(Calls)
}

_HVD_Presented() {
	Calls := [], Token := {}, Decision := _HVD_Decision(), Current := true, Written := true
	Row(Overrides := {}) {
		Item := { FireDecision: Decision, Trigger: "ct", Text: "c'est", Category: "rolls", IsPrivate: false }
		for Name, Value in Overrides.OwnProps()
			Item.DefineProp(Name, { Value: Value })
		return Item
	}
	Say(Items, Surface := Token) => _HVD_Present(Calls, Items, Surface)
	Predict(Items, Surface) {
		Calls.Push("predict:" . Items.Length . "|" . (Surface == Token))
		throw Error("no prediction")
	}
	Body() {
		global _PrefixVisibleFireDecisions
		AssertExact("0 0 ", Say("ct")), AssertExact("0 0 ", Say([Row()], 0), "not a bubble")
		AssertExact("replaced 500 completion:1|1 ends:1", Say([{}]), "a bubble without a hotstring ends the last suggestion")
		AssertExact("replaced 0 completion:0|1 ends:1", Say([]), "a prediction is no preview drawn")
		_PrefixVisibleFireDecisions := [Decision, _HVD_Decision()]
		AssertExact("1 500 shown:ct|c'est|rolls|0|<Object> predict:1|1", Say([Row()]), "the hotstring row reaches the statistics and the predictions")
		AssertExact("1 500 shown:ct|c'est|rolls|0|<Object> predict:3|1", Say(["text", {}, Row({ PreviewStartedWallMs: 0 })]))
		AssertExact("1 500 late:Prefix.InputToVisible|499|50 shown:ct|c'est|rolls|0|<Object> predict:1|1", Say([Row({ PreviewStartedWallMs: 1 })]), "its delay since the key is noted")
		AssertExact("0 500 ", Say([{}]), "no row of its own"), AssertExact("0 500 ", Say([Row({ FireDecision: _HVD_Decision() }), Row()]), "another answer")
		Written := false
		AssertExact("0 500 shown:ct|c'est|rolls|0|<Object>", Say([Row()]), "replaced meanwhile: no prediction")
		Current := false
		AssertExact("0 500 ", Say([Row()]), "a bubble already replaced")
	}
	_HWX_Scene([[TooltipSurfaceTokenIsCurrent, (Surface) => Current && Surface == Token], [BootClockWallMs, () => 500],
		[_NotifySuggestionDismissedForSurfaceReplacement, (Surface) => (Calls.Push("ends:" . (Surface == Token)), "replaced")],
		[DictionaryLayer_CompletionPresented, (Items, Surface) => Calls.Push("completion:" . Items.Length . "|" . (Surface == Token))],
		[HotPath_RecordLatency, _HUI_Note(Calls, "late")], [_NotifySuggestionShownForSurface, (Args*) => (Calls.Push("shown:" . _HUI_Join(Args)), Written)],
		[LLM_Bridge_ScheduleAfterHotstring, Predict]], Body)
}
Test("watcher decision: a painted bubble reaches the statistics and the predictions (watcher-visible-decision)", _HVD_Presented)

_HVD_Projection() {
	Calls := []
	Body() {
		global _PrefixInputHook, _PrefixVisibleFireDecisions, _PrefixContentGeneration, _PrefixBuffer, HSE_Buffer
		AssertExact("0 ", HotstringPrefixWatcherInvalidateRegistryProjection() . " " . _HWX_Take(Calls), "nothing runs, nothing is shown")
		_PrefixVisibleFireDecisions := 0
		AssertExact(0, HotstringPrefixWatcherInvalidateRegistryProjection())
		for Row in [[{}, []], [0, [1]], [{}, [1]]] {
			_PrefixInputHook := Row[1], _PrefixVisibleFireDecisions := Row[2], _PrefixBuffer := "ct", Before := _PrefixContentGeneration
			AssertExact("1 cancel: hide:RegistryProjection|1 dismissed:", HotstringPrefixWatcherInvalidateRegistryProjection() . " " . _HWX_Take(Calls), "row " . A_Index)
			AssertExact("ct|" . (Before + 1), _PrefixBuffer . "|" . _PrefixContentGeneration, "the word stays, its answers are void")
		}
		AssertExact("0", HotstringPrefixWatcherRefreshRegistryProjection() . _HWX_Take(Calls), "no word, no new answer")
		HSE_Buffer := "ct"
		AssertExact("armedrender:", HotstringPrefixWatcherRefreshRegistryProjection() . _HWX_Take(Calls))
		_PrefixInputHook := 0
		AssertExact("0", HotstringPrefixWatcherRefreshRegistryProjection() . _HWX_Take(Calls), "the watcher is stopped")
		_PrefixInputHook := {}
		Suspend(true)
		AssertExact("0", HotstringPrefixWatcherRefreshRegistryProjection() . _HWX_Take(Calls), "or paused")
	}
	_HWX_Scene([[_PrefixCancelRender, _HUI_Note(Calls, "cancel")], [TooltipHide, _HUI_Note(Calls, "hide")], [_NotifySuggestionDismissed, _HUI_Note(Calls, "dismissed")],
		[_PrefixScheduleRender, _HUI_Note(Calls, "render", "armed")]], Body)
}
Test("watcher decision: changing the hotstrings voids the bubble, then asks again (watcher-visible-decision)", _HVD_Projection)
