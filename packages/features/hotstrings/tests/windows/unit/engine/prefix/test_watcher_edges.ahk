; tests/unit/hotstrings/engine/prefix/test_watcher_edges.ahk

; ==============================================================================
; MODULE: Edges of the Prefix Watcher
; DESCRIPTION:
; What a Backspace in an empty text tells the typography, what a pause keeps of
; an open quotation, a refused timer, and when the statistics do not even look
; for a trigger the user nearly typed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ The word =======
; ===========================
; ===========================

_HWG_Erased() {
	Calls := []
	Body() {
		global HSE_Buffer
		_PrefixCommitBackspace()
		AssertExact("erased:|1", _HWX_Take(Calls), "one character before what the driver knows")
		HSE_Buffer := "ab"
		_PrefixCommitBackspace()
		AssertExact("erased:b|0", _HWX_Take(Calls), "or the last one of the text")
	}
	_HWX_Scene([[_PrefixRestoreIdleForgottenWord, (*) => 0], [HSE_FeedBackspace, (*) => 0], [HotstringReminder_Backspaced, (*) => 0],
		[TypographyLayer_Backspaced, _HUI_Note(Calls, "erased")]], Body)
}
Test("watcher edges: a Backspace tells the typography which character it took (watcher-edges)", _HWG_Erased)

_HWG_Kept() {
	Calls := []
	Body() {
		global HSE_Buffer, _PrefixIdleForgotten, _PrefixLastKeyTick, HSE_PrivateAncestry
		HSE_Buffer := "un ab", _PrefixLastKeyTick := 1
		AssertTrue(_PrefixApplyIdleReset(2) == true)
		AssertEqual(5, _PrefixIdleForgotten.Held, "the quotation keeps the five characters")
		HSE_PrivateAncestry := "secret"
		_PrefixApplyIdleReset(3)
		AssertEqual(0, _PrefixIdleForgotten.Held, "none of a private text")
	}
	_HWX_Scene([[HSE_IdleResetSecondsCurrent, () => 9], [HSE_IdleResetsWord, (*) => true], [TypographyLayer_Hold, (*) => 0], [_PrefixInvalidateInputContext, (*) => 0]], Body)
}
Test("watcher edges: a pause remembers how much of a text was kept (watcher-edges)", _HWG_Kept)

_HWG_RefusedTimer() {
	Body() {
		global _PrefixRenderTimer, _PrefixRenderScheduledGeneration
		_PrefixRenderTimer := Map("old", 1)
		AssertTrue(_PrefixScheduleRender() == false)
		AssertTrue(_PrefixRenderTimer == 0, "the next key may ask for its own")
		AssertEqual(-1, _PrefixRenderScheduledGeneration)
		_PrefixRenderTimer := 0
	}
	_HWX_Scene([[TimerAfter, _HWX_Break], [TimerCancel, (*) => 0]], Body)
}
Test("watcher edges: a bubble whose timer is refused is asked again (watcher-edges)", _HWG_RefusedTimer)

_HWG_Hidden() {
	AssertContains(_HRD_Shown([_HRD_Entry()], { ShowTooltip: false, Debug: true }), "debug:PrefixWatcher none:LookupNoItems",
		"the details say that the settings hide the bubble")
	AssertFalse(InStr(_HRD_Shown([_HRD_Entry()], { ShowTooltip: false }), "debug:"))
}
Test("watcher edges: a bubble hidden by the settings is told in the details (watcher-edges)", _HWG_Hidden)





; ==============================
; ==============================
; ======= 2/ Near misses =======
; ==============================
; ==============================

; What the end of the word Word looks up and writes among Triggers.
_HWG_Looked(Word, Metrics := true, Publish := 0) {
	global _TriggerSet, _Stub_AppendLogRows, _PrefixDeferredGeneration
	Saved := [_TriggerSet, _Stub_AppendLogRows, Keystats.initialized, Keystats.session_app]
	_TriggerSet := Map("ct", { Trigger: "ct", Output: "c'est", Category: "rolls" }, "cd", { Trigger: "cd", Output: "x", Category: "rolls" })
	_Stub_AppendLogRows := [], Keystats.initialized := Metrics, Keystats.session_app := "app.exe"
	Calls := [], Answers := IsObject(Publish) ? Publish : [true, true]
	try {
		_HUI_With([[_NearMissFirst, (Set, Key) => (Calls.Push("looks for " . Key), "ct")], [_PrefixDeferredCanPublish, (*) => Answers.RemoveAt(1)]],
			() => _CheckNearMiss(Word, _PrefixDeferredGeneration, false))
		for Row in _Stub_AppendLogRows
			Calls.Push(Row["type"] . " " . Row["trigger"] . " in " . Row["app"])
	} finally _TriggerSet := Saved[1], _Stub_AppendLogRows := Saved[2], Keystats.initialized := Saved[3], Keystats.session_app := Saved[4]
	return _HUI_Join(Calls)
}

_HWG_NearMisses() {
	AssertExact("manual_typed_known_trigger ct in app.exe", _HWG_Looked("ct"), "two letters are enough")
	AssertExact("looks for cx|hotstring_near_miss ct in app.exe", _HWG_Looked("cx"))
	AssertExact("", _HWG_Looked("c"), "one letter is near everything")
	AssertExact("", _HWG_Looked("cx", false), "without statistics nothing is looked for")
	AssertExact("", _HWG_Looked("cx", , [false, true]), "nor during a pause")
	AssertExact("looks for cx", _HWG_Looked("cx", , [true, false]), "a pause during the search writes nothing")
	AssertExact("", _HWG_Looked("ct", , [true, false]))
	Saved := Keystats.initialized
	Rows := []
	Keystats.initialized := false
	try _HUI_With([[KL_AppendLog, (Row) => Rows.Push(Row)]], () => KL_LogHotstringNearMiss("hotstring_near_miss", "ct", "x", "rolls"))
	finally Keystats.initialized := Saved
	AssertEqual(0, Rows.Length, "statistics that stopped take no row")
}
Test("watcher edges: a near miss is looked for only when it can be written (watcher-edges)", _HWG_NearMisses)

; The sorted ends of the triggers are made once for a set: it has thousands.
_HWG_Ends() {
	Triggers := Map("ct", 1, "cd", 1)
	Ends := _NearMissEnds(Triggers)
	AssertTrue(_NearMissEnds(Triggers) == Ends, "kept for the next word")
	Triggers["ce"] := 1
	Later := _NearMissEnds(Triggers)
	AssertFalse(Later == Ends, "and made again when the set grew")
	AssertEqual(3, Later["2^c"].Length)
}
Test("watcher edges: the triggers are sorted once (watcher-edges)", _HWG_Ends)
