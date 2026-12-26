; tests/unit/hotstrings/engine/prefix/test_watcher_suggestion_metric.ahk

; ==============================================================================
; MODULE: The Suggestion the Statistics Remember
; DESCRIPTION:
; One suggestion shown is one « suggested » row, then one « dismissed » row, or
; the expansion itself. A private mapping writes neither, and a bubble that was
; replaced before its row was written writes no « dismissed » either.
; ==============================================================================

#Requires AutoHotkey v2.0

; A suggestion in the shape the watcher keeps it.
_HSM_Record(Overrides := {}) {
	Record := { Trigger: "ct", Output: "c'est", Category: "rolls", IsPrivate: false, SuggestedPublished: true }
	for Name, Value in Overrides.OwnProps()
		Record.DefineProp(Name, { Value: Value })
	return Record
}

_HSM_Without(Record, Name) {
	Record.DeleteProp(Name)
	return Record
}

_HSM_DismissedRow() {
	Calls := []
	Body() {
		for Row in [[_HSM_Record(), "row:ct|c'est|rolls"], [_HSM_Record({ IsPrivate: true }), ""], [_HSM_Without(_HSM_Record(), "IsPrivate"), "row:ct|c'est|rolls"],
				[_HSM_Record({ SuggestedPublished: false }), ""], [_HSM_Without(_HSM_Record(), "SuggestedPublished"), "row:ct|c'est|rolls"]] {
			_KLEmitSuggestionDismissed(Row[1])
			AssertExact(Row[2], _HWX_Take(Calls), "record " . A_Index)
		}
	}
	_HWX_Scene([[KL_LogHotstringDismissed, _HUI_Note(Calls, "row")]], Body)
	Refuse(*) {
		throw Error("no journal")
	}
	_HWX_Scene([[KL_LogHotstringDismissed, Refuse]], () => _KLEmitSuggestionDismissed(_HSM_Record()))
}
Test("watcher suggestion: only a suggestion that was written is written as left (watcher-suggestion-metric)", _HSM_DismissedRow)

_HSM_Detached() {
	Calls := [], Later := [], Record := _HSM_Record()
	Body() {
		AssertExact("0|", _PrefixEmitDetachedSuggestionDismissal("") . "|" . _HWX_Take(Calls), "nothing to say")
		AssertExact(1, _PrefixEmitDetachedSuggestionDismissal(Record))
		AssertExact("emit:ct", _HWX_Take(Calls), "said at once")
		Critical("On")
		Answer := _PrefixEmitDetachedSuggestionDismissal(Record)
		Critical("Off")
		AssertExact("1||-1", Answer . "|" . _HWX_Take(Calls) . "|" . Later[1][2], "said right after a key that cannot wait")
		Later[1][1].Call()
		AssertExact("emit:ct", _HWX_Take(Calls))
		AssertExact(1, HotstringPrefixWatcherEmitDismissedRecord(Record), "the bubble's own way in")
		AssertExact(0, HotstringPrefixWatcherEmitDismissedRecord(0))
		AssertExact("emit:ct", _HWX_Take(Calls))
		AssertExact(1, Later.Length)
	}
	_HWX_Scene([[_KLEmitSuggestionDismissed, (Rec) => Calls.Push("emit:" . Rec.Trigger)], [SetTimer, (Args*) => Later.Push(Args)]], Body)
}
Test("watcher suggestion: its end is written after the key, never during it (watcher-suggestion-metric)", _HSM_Detached)

_HSM_Ends() {
	Calls := [], Current := false
	Body() {
		global _KLLastShownSuggestion
		AssertExact(0, _NotifySuggestionDismissed(), "nothing was shown")
		_KLLastShownSuggestion := _HSM_Record()
		AssertExact(1, _NotifySuggestionDismissed())
		AssertExact("emit:ct ", _HWX_Take(Calls) . " " . _KLLastShownSuggestion)
		_KLLastShownSuggestion := _HSM_Record({ Trigger: "ab" })
		AssertExact(0, _NotifySuggestionDismissedForSurfaceReplacement("window"), "an old bubble ends nothing")
		AssertTrue(IsObject(_KLLastShownSuggestion))
		AssertExact("current:window", _HWX_Take(Calls))
		Current := true
		AssertExact(1, _NotifySuggestionDismissedForSurfaceReplacement("window"))
		AssertExact("current:window emit:ab ", _HWX_Take(Calls) . " " . _KLLastShownSuggestion, "the bubble that replaces it does")
		_KLLastShownSuggestion := _HSM_Record()
		_NotifySuggestionConsumed()
		AssertExact(" ", _HWX_Take(Calls) . " " . _KLLastShownSuggestion, "an expansion ends it silently")
	}
	_HWX_Scene([[_PrefixEmitDetachedSuggestionDismissal, (Rec) => Calls.Push("emit:" . Rec.Trigger)],
		[TooltipSurfaceTokenIsCurrent, (Token) => (Calls.Push("current:" . Token), Current)]], Body)
}
Test("watcher suggestion: it ends once, by the next bubble or by its expansion (watcher-suggestion-metric)", _HSM_Ends)

_HSM_Consumed() {
	Calls := []
	Body() {
		AssertExact("window hidden", _PrefixRetireConsumedSuggestion("Fired"))
		AssertExact("consumed: hide:Fired|1", _HWX_Take(Calls), "the statistics first")
		AssertExact("mine", _PrefixRetireConsumedSuggestion("Fired", _HUI_Note(Calls, "own", "mine")))
		AssertExact("consumed: own:Fired|1", _HWX_Take(Calls))
	}
	_HWX_Scene([[_NotifySuggestionConsumed, _HUI_Note(Calls, "consumed")], [TooltipHide, _HUI_Note(Calls, "hide", "window hidden")]], Body)
}
Test("watcher suggestion: an expansion ends it before hiding its bubble (watcher-suggestion-metric)", _HSM_Consumed)

_HSM_Owners() {
	Token := {}, Other := {}
	AssertExact("1|1|0|0", _HUI_Join([_PrefixSuggestionRecordIsPublished(_HSM_Record()), _PrefixSuggestionRecordIsPublished({}),
		_PrefixSuggestionRecordIsPublished(_HSM_Record({ SuggestedPublished: false })), _PrefixSuggestionRecordIsPublished("")]), "written or not")
	AssertExact("1|0|0|0|0|0", _HUI_Join([_PrefixSuggestionRecordOwnsSurface({ SurfaceToken: Token }, Token), _PrefixSuggestionRecordOwnsSurface({ SurfaceToken: Other }, Token),
		_PrefixSuggestionRecordOwnsSurface({}, Token), _PrefixSuggestionRecordOwnsSurface("", Token), _PrefixSuggestionRecordOwnsSurface({ SurfaceToken: 0 }, Token),
		_PrefixSuggestionRecordOwnsSurface({ SurfaceToken: Token }, 0)]), "whose bubble it is")
	Record := {}
	_PrefixSuggestionMarkPublished(Record)
	AssertExact(1, Record.SuggestedPublished)
	Body() {
		global _KLLastShownSuggestion
		Mine := { SurfaceToken: Token }
		for Row in [["", Mine, Token], [Mine, "", Token], [Mine, { SurfaceToken: Token }, Token], [Mine, Mine, Other]] {
			_KLLastShownSuggestion := Row[1]
			AssertExact(0, _PrefixClearSuggestionIfOwned(Row[2], Row[3]), "row " . A_Index)
			AssertTrue(_KLLastShownSuggestion == Row[1], "kept")
		}
		_KLLastShownSuggestion := Mine
		AssertExact(1, _PrefixClearSuggestionIfOwned(Mine, Token))
		AssertExact("", _KLLastShownSuggestion)
	}
	_HWX_Scene([], Body)
}
Test("watcher suggestion: only the bubble that installed it takes it away (watcher-suggestion-metric)", _HSM_Owners)

; What the journal does with a row; it is asked with the guard and the mark.
_HSM_Journal(Calls, Behaviour, Trigger, Output, Category, Guard, Mark) {
	Calls.Push("row:" . _HUI_Join([Trigger, Output, Category]))
	switch Behaviour.Is {
		case "broken": throw Error("no journal")
		case "refused": return false
	}
	Calls.Push("guard:" . Guard.Call())
	Mark.Call()
	return true
}

_HSM_Shown() {
	global _KLLastShownSuggestion
	Calls := [], Journal := { Is: "ready" }, Window := { Id: 1 }, Current := true
	Show(Token := Window, Private := 0) => _NotifySuggestionShownForSurface("ct", "c'est", "rolls", Private, Token)
	Body() {
		global _KLLastShownSuggestion
		Current := false
		AssertExact("0 current:1 ", Show() . " " . _HWX_Take(Calls) . " " . _KLLastShownSuggestion, "a bubble already replaced")
		Current := true
		AssertExact("1 current:1 row:ct|c'est|rolls current:1 guard:1", Show() . " " . _HWX_Take(Calls), "a bubble on screen")
		Shown := _KLLastShownSuggestion
		AssertExact("ct|c'est|rolls|0|1", _HUI_Join([Shown.Trigger, Shown.Output, Shown.Category, Shown.IsPrivate, Shown.SuggestedPublished]))
		AssertTrue(Shown.SurfaceToken == Window)
		Next := { Id: 2 }
		AssertExact("1 current:2", Show(Next) . " " . _HWX_Take(Calls), "the same suggestion again is the same row")
		AssertTrue(_KLLastShownSuggestion == Shown && Shown.SurfaceToken == Next, "now held by the new bubble")
		for Other in [_HSM_Record({ Trigger: "Ct" }), _HSM_Record({ Output: "C'est" }), _HSM_Record({ SuggestedPublished: false })] {
			_KLLastShownSuggestion := Other
			AssertExact("1 current:1 emit:" . Other.Trigger . " row:ct|c'est|rolls current:1 guard:1", Show() . " " . _HWX_Take(Calls), "another one ends the first")
			AssertTrue(_KLLastShownSuggestion != Other)
		}
		_KLLastShownSuggestion := ""
		AssertExact("1 current:1", Show(, "yes") . " " . _HWX_Take(Calls), "a private one is never written")
		AssertExact("1|0", _HUI_Join([_KLLastShownSuggestion.IsPrivate, _KLLastShownSuggestion.SuggestedPublished]))
	}
	_HWX_Scene([[TooltipSurfaceTokenIsCurrent, (Token) => (Calls.Push("current:" . Token.Id), Current)], [_KLEmitSuggestionDismissed, (Rec) => Calls.Push("emit:" . Rec.Trigger)],
		[KL_LogHotstringSuggestedGuarded, (Args*) => _HSM_Journal(Calls, Journal, Args*)]], Body)
}
Test("watcher suggestion: a bubble on screen is one row, whatever is redrawn (watcher-suggestion-metric)", _HSM_Shown)

_HSM_NotWritten() {
	Calls := [], Journal := { Is: "" }
	Body() {
		global _KLLastShownSuggestion
		for Row in [["refused", "row:ct|c'est|rolls"], ["broken", "row:ct|c'est|rolls error:PrefixWatcher|no journal"]] {
			Journal.Is := Row[1]
			AssertExact(0, _NotifySuggestionShownForSurface("ct", "c'est", "rolls", false, {}), Row[1])
			AssertExact(Row[2] . " ", _HWX_Take(Calls) . " " . _KLLastShownSuggestion, "it is not remembered either")
		}
	}
	_HWX_Scene([[TooltipSurfaceTokenIsCurrent, (Token) => true], [LoggerError, _HWX_Log(Calls, "error")],
		[KL_LogHotstringSuggestedGuarded, (Args*) => _HSM_Journal(Calls, Journal, Args*)]], Body)
}
Test("watcher suggestion: a row the journal refuses leaves nothing behind (watcher-suggestion-metric)", _HSM_NotWritten)

_HSM_FiredTypes() {
	Answers := []
	Body() {
		global _KLLastShownSuggestion
		_KLLastShownSuggestion := _HSM_Record()
		for Spec in [{ Trigger: "ct", Star: true }, { Trigger: "Ct", Star: true }, { Trigger: "ab", Star: false }, { Trigger: "ab" }]
			Answers.Push(_ResolveFireHType(Spec))
		_KLLastShownSuggestion := ""
		Answers.Push(_ResolveFireHType({ Trigger: "ct", Star: true }))
	}
	_HWX_Scene([], Body)
	AssertExact("rolls|star|endchar|endchar|star", _HUI_Join(Answers), "the suggestion names the family, else the key that fired")
	AssertExact("repeat_key|rolls|rolls|", _HUI_Join([_ResolveFireCategory({ Category: "rolls", IsRepeat: true }), _ResolveFireCategory({ Category: "rolls", IsRepeat: false }),
		_ResolveFireCategory({ Category: "rolls" }), _ResolveFireCategory({})]), "a doubled letter is no correction")
}
Test("watcher suggestion: an expansion is filed under what the bubble announced (watcher-suggestion-metric)", _HSM_FiredTypes)

_HSM_Suppression() {
	Depths := []
	Body() {
		global _PrefixWatcherSuppressed
		for YesNo in [true, true, false, false, false, true] {
			PrefixWatcherSuppress(YesNo)
			Depths.Push(_PrefixWatcherSuppressed)
		}
	}
	_HWX_Scene([], Body)
	AssertExact("1|2|1|0|0|1", _HUI_Join(Depths), "each hold has its own release")
}
Test("watcher suggestion: two sends at once hold the bubble until both are done (watcher-suggestion-metric)", _HSM_Suppression)
