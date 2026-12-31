; tests/unit/hotstrings/engine/prefix/test_watcher_render.ahk

; ==============================================================================
; MODULE: When the Bubble Is Drawn, and What It Says
; DESCRIPTION:
; A burst of keys draws the bubble once per window of time, from the last text.
; It shows what a normal end key and the magic key would type now, each with the
; color, the glyph and the time its settings give it, or else the dictionary's
; completion, or nothing.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ One draw =======
; ===========================
; ===========================

_HRD_Waits() {
	for Row in [[1000, 0, 0], [1000, 980, 30], [1000, 951, 1], [1000, 950, 0], [1000, 900, 0], [10, 1, 41]]
		AssertExact(Row[3], _PrefixRenderWaitMs(Row[1], Row[2], 50), "row " . A_Index)
}
Test("watcher bubble: the first draw is at once, the next one a window later (watcher-bubble)", _HRD_Waits)

_HRD_Armed() {
	Calls := [], Later := [], Now := 1000, Refuses := false
	After(Seconds, Task, Priority) {
		Later.Push(Task), Calls.Push("after:" . Round(Seconds * 1000, 3) . "|" . Priority)
		if Refuses
			_HWX_Break()
		return Map("name", Now)
	}
	Cancel(Handle) => Calls.Push("cancel:" . (Handle is Map ? Handle["name"] : Handle))
	Say() {
		Answer := _PrefixScheduleRender()
		return Answer . " " . _HWX_Take(Calls) . " " . (_PrefixRenderTimer is Map ? _PrefixRenderTimer["name"] : _PrefixRenderTimer) . "|" . _PrefixRenderScheduledGeneration . "|" . _PrefixRenderQueuedWallMs
	}
	Body() {
		global _PrefixRenderTimer, _PrefixRenderScheduledGeneration, _PrefixDeferredGeneration, _PrefixLastDrawWallMs, _PrefixRenderQueuedWallMs
		AssertExact("1 cancel:0 after:30.000|-1 1000|4|1000", Say(), "the end of the window")
		Later[1].Call()
		AssertExact("draw:4", _HWX_Take(Calls)), Now := 1010
		AssertExact("1  1000|4|1010", Say(), "the next keys wait for the same draw")
		_PrefixDeferredGeneration := 5, _PrefixLastDrawWallMs := 0
		AssertExact("1 cancel:1000 after:1.000|-1 1010|5|1010", Say(), "a new life of the watcher draws for itself, at once")
		_PrefixRenderTimer := 0, _PrefixLastDrawWallMs := 960.5
		AssertExact("1 cancel:0 after:1.000|-1 1010|5|1010", Say())
		Refuses := true, _PrefixRenderTimer := 0
		AssertExact("0 cancel:0 after:1.000|-1 0|-1|1010", Say(), "a refused timer leaves the next key free to try")
		_PrefixRenderTimer := Map("name", "old"), _PrefixRenderScheduledGeneration := 5
		_PrefixCancelRender()
		AssertExact("cancel:old 0|-1", _HWX_Take(Calls) . " " . _PrefixRenderTimer . "|" . _PrefixRenderScheduledGeneration)
	}
	Window(Section, Key) => Section == "tooltip" && Key == "preview_render_throttle_ms" ? 50 : _HWX_Break()
	_HWX_Scene([[BootClockWallMs, () => Now], [TimingsGet, Window], [TimerAfter, After], [TimerCancel, Cancel], [_PrefixRenderFlush, _HUI_Note(Calls, "draw")]], Body,
		Map("_PrefixDeferredGeneration", 4, "_PrefixLastDrawWallMs", 980))
}
Test("watcher bubble: a burst of keys is one draw (watcher-bubble)", _HRD_Armed)

/** What a due draw does; Given names what differs from an ordinary one. */
_HRD_Flush(State := Map(), Args := [4], Visible := true, Withheld := false, Draw := 0) {
	Calls := [], Lease := ""
	Defaults := Map("_PrefixDeferredGeneration", 4, "_PrefixRenderScheduledGeneration", 4, "_PrefixRenderTimer", "timer", "_PrefixRenderQueuedWallMs", 990)
	for Name, Value in State
		Defaults[Name] := Value
	Body() {
		_PrefixRenderFlush(Args*)
		Lease := _PrefixRenderTimer . "|" . _PrefixRenderScheduledGeneration
	}
	Window(Section, Key) => Section == "tooltip" && Key == "preview_render_throttle_ms" ? 50 : _HWX_Break()
	_HWX_Scene([[TimerCancel, _HUI_Note(Calls, "cancel")], [BootClockWallMs, () => 1000], [TimingsGet, Window], [HotPath_RecordLatency, _HUI_Note(Calls, "late")],
		[TooltipIsVisible, () => Visible], [TooltipHide, _HUI_Note(Calls, "hide")], [_NotifySuggestionDismissed, _HUI_Note(Calls, "dismissed")], [HotPath_Now, () => 41],
		[HotPath_LogIfSlow, _HUI_Note(Calls, "slow")], [HSE_ExpansionWithheld, () => Withheld], [_LookupAndRender, () => (Calls.Push("draw:"), Draw ? Draw.Call() : 0)],
		[LoggerError, _HWX_Log(Calls, "error")]], Body, Defaults)
	return _HUI_Join(Calls, " ") . " " . Lease
}

_HRD_Due() {
	Late := "cancel:timer late:Prefix.RenderQueue|10|50", Slow := " slow:Prefix.RenderFlush|41"
	for Args in [[4], []]
		AssertExact(Late . " draw:" . Slow . " 0|-1", _HRD_Flush(, Args), "the text is looked up and drawn")
	AssertExact("cancel:timer draw:" . Slow . " 0|-1", _HRD_Flush(Map("_PrefixRenderQueuedWallMs", 0)), "no key asked for it")
	AssertTrue(InStr(_HRD_Flush(Map("_PrefixRenderQueuedWallMs", 1)), "late:Prefix.RenderQueue|999|50") > 0)
	AssertExact("draw:" . Slow . " timer|3", _HRD_Flush(Map("_PrefixRenderScheduledGeneration", 3)), "another draw's timer is left alone")
	AssertExact("cancel:timer 0|-1", _HRD_Flush(Map("_PrefixDeferredGeneration", 5)), "a draw asked before a pause shows nothing")
	for Name in ["_PrefixWatcherSuppressed", "HSE_Suppressed"] {
		AssertExact(Late . " hide:RenderSuppressed|1 dismissed: 0|-1", _HRD_Flush(Map(Name, 1)), "during a send the old bubble goes")
		AssertExact(Late . " 0|-1", _HRD_Flush(Map(Name, 1), , false))
	}
	AssertExact(Late . " hide:SecureField|1 dismissed:" . Slow . " 0|-1", _HRD_Flush(, , , true), "a password field shows none")
	AssertExact(Late . Slow . " 0|-1", _HRD_Flush(, , false, true))
	AssertExact(Late . " draw: error:PrefixWatcher|broken" . Slow . " 0|-1", _HRD_Flush(, , , , _HWX_Break), "an error is logged, never shown")
}
Test("watcher bubble: a due draw looks up the text of now (watcher-bubble)", _HRD_Due)





; ===========================================
; ===========================================
; ======= 2/ The engine's two answers =======
; ===========================================
; ===========================================

_HRD_Texts() {
	Masked := { PreviewFields: ["iban"], PreviewValues: ["FR76"] }
	Texts := []
	for Decision in ["", {}, { Spec: "ct", OnlyText: true, Replacement: "x" }, { Spec: {}, OnlyText: true, Replacement: "c'est", PreviewOutput: "keys" }, { Spec: {}, OnlyText: false, Replacement: "{Left}", PreviewOutput: "x" },
			{ Spec: {}, Replacement: "{Left}" }, { Spec: {}, OnlyText: true, Replacement: 5 }, { Spec: {}, OnlyText: true }, { Spec: { PreviewFields: ["iban"] }, OnlyText: true, Replacement: "c'est" }]
		Texts.Push(_PrefixDecisionDisplayText(Decision))
	AssertExact("|||c'est|x||||c'est", _HUI_Join(Texts), "the text it types, or nothing for keys alone")
	AssertExact("iban FR76", _HWX_Scene([[_PIPreviewMaskedText, (Fields, Values) => Fields[1] . " " . Values[1]]], () => _PrefixDecisionDisplayText({ Spec: Masked, OnlyText: true, Replacement: "FR76" })))
	AssertExact("", _HWX_Scene([[_PIPreviewMaskedText, (Args*) => _HWX_Break()]], () => _PrefixDecisionDisplayText({ Spec: Masked, OnlyText: true, Replacement: "FR76" })), "a private value that cannot be masked is not shown")
	AssertExact("rolls|personal|personal|", _HUI_Join([_PrefixDecisionCategory({ Category: "rolls" }), _PrefixDecisionCategory({ Category: "", PreviewFields: 1 }), _PrefixDecisionCategory({ PreviewFields: 1 }), _PrefixDecisionCategory({})]))
	AssertExact("1|0|0|0|0|0", _HUI_Join([_PrefixDecisionIsDoubling({ Spec: { IsRepeat: true } }), _PrefixDecisionIsDoubling({ Spec: { IsRepeat: false } }), _PrefixDecisionIsDoubling({ Spec: {} }),
		_PrefixDecisionIsDoubling({ Spec: "ct" }), _PrefixDecisionIsDoubling({}), _PrefixDecisionIsDoubling("")]))
}
Test("watcher bubble: an answer says what would be typed (watcher-bubble)", _HRD_Texts)

_HRD_Say(Candidate) => IsObject(Candidate) ? _HUI_Join([Candidate.Trigger, Candidate.Output, Candidate.Category, Candidate.Section, Candidate.Length, Candidate.Priority, Candidate.GroupOrder, Candidate.Seq,
	Candidate.Delay, Candidate.IsPrivate, Candidate.Completion]) : Candidate

_HRD_Rows() {
	Spec := { Trigger: "ct", Category: "rolls", Section: "near", Length: 2, Priority: 3, GroupOrder: 4, Seq: 5, IsPrivate: 1 }
	Decision := { Spec: Spec, OnlyText: true, Replacement: "c'est", GateDurationMs: 750, Completion: "★" }
	Candidate := _PrefixCandidateFromDecision(Decision, 11, 12)
	AssertExact("ct|c'est|rolls|near|2|3|4|5|0.75|1|★", _HRD_Say(Candidate))
	AssertExact("11|12|0", _HUI_Join([Candidate.FireDecision.PrefixContentGeneration, Candidate.FireDecision.PrefixInputContextGeneration, Decision.HasOwnProp("PrefixContentGeneration")]), "the engine's own answer is untouched")
	AssertTrue(Candidate.FireDecision.Spec == Spec)
	AssertExact("|x|||0||0|0|0|0|", _HRD_Say(_PrefixCandidateFromDecision({ Spec: {}, OnlyText: true, Replacement: "x" }, 1, 2)), "a bare one")
	AssertExact("|x|||0||0|0|0|0|", _HRD_Say(_PrefixCandidateFromDecision({ Spec: { IsPrivate: 0 }, OnlyText: true, Replacement: "x" }, 1, 2)))
	for Nothing in ["", {}, { Spec: "ct" }, { Spec: {}, OnlyText: true, Replacement: "" }, { Spec: {}, PreviewOutput: 5 }]
		AssertExact("", _PrefixCandidateFromDecision(Nothing, 1, 2), "no row " . A_Index)
}
Test("watcher bubble: a row carries all its answer needs (watcher-bubble)", _HRD_Rows)

; The rows offered for « ct » when Answers maps a completion key to its answer.
_HRD_Offered(Answers, State := Map(), Args*) {
	Calls := []
	Defaults := Map("HSE_Buffer", "ct", "HSE_WORD_TERMINATORS", " ,", "ScriptInformation", Map("MagicKey", "★"), "_PrefixContentGeneration", 11, "_PrefixInputContextGeneration", 12)
	for Name, Value in State
		Defaults[Name] := Value
	Decide(Buffer, Key) => (Calls.Push(Buffer . "+" . Key), Answers.Get(Key, ""))
	Rows := _HWX_Scene([[HSE_PreviewNextDecision, Decide]], () => _PrefixCollectCandidates(Args*), Defaults)
	Text := _HUI_Join(Calls, " ") . " >"
	for Row in Rows
		Text .= " " . Row.Output . "|" . Row.FireDecision.PrefixContentGeneration . "|" . Row.FireDecision.PrefixInputContextGeneration
	return Text
}

_HRD_Asked() {
	Row(Text, Repeats := false) => { Spec: { IsRepeat: Repeats }, OnlyText: true, Replacement: Text }
	Both := Map(" ", Row("end"), "★", Row("star")), Emoji := Chr(0xD83D) . Chr(0xDE00)
	AssertExact("ct+  ct+★ > end|11|12 star|11|12", _HRD_Offered(Both), "a normal end key, then the magic key")
	AssertExact("ct+  ct+★ > end|21|22 star|21|22", _HRD_Offered(Both, , 21, 22))
	AssertExact("ct+  ct+★ > star|11|12", _HRD_Offered(Map(" ", Row("ee", true), "★", Row("star"))), "a doubled letter is never announced")
	AssertExact("ct+  ct+★ > end|11|12", _HRD_Offered(Map(" ", Row("end"), "★", Row("ee", true))))
	AssertExact("ct+  ct+★ >", _HRD_Offered(Map()), "nothing would be typed")
	AssertExact(" >", _HRD_Offered(Both, Map("HSE_Buffer", "")), "no text")
	AssertExact("ct+★ > star|11|12", _HRD_Offered(Both, Map("HSE_WORD_TERMINATORS", "")), "no end key")
	AssertExact("ct+" . Emoji . " ct+★ > star|11|12", _HRD_Offered(Both, Map("HSE_WORD_TERMINATORS", Emoji . " ")), "a whole character")
	AssertExact("ct+★ > star|11|12", _HRD_Offered(Both, Map("HSE_WORD_TERMINATORS", "★")), "one key, one row")
	for Script in [Map(), Map("MagicKey", "")]
		AssertExact("ct+  > end|11|12", _HRD_Offered(Both, Map("ScriptInformation", Script)), "no magic key")
}
Test("watcher bubble: it asks what the end key and the magic key would do (watcher-bubble)", _HRD_Asked)





; ===========================
; ===========================
; ======= 3/ The rows =======
; ===========================
; ===========================

; A candidate of the engine, one decision ending with a normal key.
_HRD_Entry(Decision := {}, Private := false) {
	Answer := { EndChar: " ", Completion: "★" }
	for Name, Value in Decision.OwnProps()
		Answer.DefineProp(Name, { Value: Value })
	return { Trigger: "ct", Output: "c'est", Category: "rolls", Section: "near", IsPrivate: Private, FireDecision: Answer }
}

/**
 * Looks up « ct » with these candidates and says what is shown.
 * @param {Array} Candidates
 * @param {Object} Given What the settings and the moment answer.
 * @returns {String}
 */
_HRD_Shown(Candidates, Given := {}, Args*) {
	World := { ShowTooltip: true, Color: "ff0000", Glyph: "G", GlyphNameKey: "name", Off: "", Same: true, Fresh: true, Debug: false, Text: "ct" }
	for Name, Value in Given.OwnProps()
		World.DefineProp(Name, { Value: Value })
	Calls := [], Clock := 0
	Settings() {
		Config := { ShowTooltip: World.ShowTooltip, Color: World.Color, GlyphNameKey: World.GlyphNameKey }
		if (World.Glyph != "none")
			Config.Glyph := World.Glyph
		return Config
	}
	Show(Items, Args*) {
		Calls.Push("show:" . _HUI_Join(Args))
		for Item in Items
			Calls.Push(_HUI_Join([Item.Text, Item.TriggerLabel, Item.Glyph, Item.GlyphNameKey, Item.ColorHex, Item.DurationSec, Item.Trigger, Item.Category, Item.IsDimmed, Item.IsPrivate,
				Item.PreviewStartedWallMs, Item.HasOwnProp("ExpireOriginTick") ? Item.ExpireOriginTick . "+" . Item.ExpireDurationMs : ""]))
	}
	Retire(Owner, Tag, Text, Content, Context) => Calls.Push("none:" . _HUI_Join([Tag, Text, Content, Context, Owner.Generation, Owner.ContentGeneration, Owner.DeferredGeneration, Owner.TooltipOwner.Generation]))
	Answer := ""
	Body() => Answer := _LookupAndRender(Args*)
	_HWX_Scene([[_PrefixCollectCandidates, (Generations*) => (Calls.Push("ask:" . _HUI_Join(Generations)), Candidates)], [HotstringsResolve, (Names*) => (Calls.Push("settings:" . _HUI_Join(Names)), Settings())],
		[HSE_PreviewFamilySwitch, (Decision) => "family"], [HSE_PreviewSwitchCurrent, (Key) => !InStr(World.Off, Key)], [HotPath_Now, () => ++Clock],
		[HotPath_LogIfSlow, _HUI_Note(Calls, "slow")], [LoggerIsDebugEnabled, () => World.Debug], [LoggerDebug, _HWX_Log(Calls, "debug")], [_PrefixRenderDictionaryOrRetire, Retire],
		[_PrefixRenderStillCurrent, (Text, Content) => World.Same && Text == "ct" && Content == 11], [HotstringPrefixWatcherDecisionItemsStillCurrent, (Items) => World.Fresh], [TooltipShow, Show]], Body,
		Map("_PrefixBuffer", World.Text, "_PrefixContentGeneration", 11, "_PrefixInputContextGeneration", 12, "_PrefixDeferredGeneration", 13, "_PrefixRenderQueuedWallMs", 14, "_TooltipGeneration", 15))
	return _HWX_Take(Calls) . (Answer == "" ? "" : " answers " . Answer)
}

_HRD_Row() {
	Before := "ask:11|12 slow:Prefix.PreviewDecisions|1 settings:rolls|near slow:Prefix.PreviewMetadata|2 "
	Row(Rest, Label := "↵") => Before . "show:0|1|0|-1 c'est|" . Label . "|" . Rest
	AssertExact(Row("G|name|ff0000|0.0|ct|rolls|0|0|14|"), _HRD_Shown([_HRD_Entry()]), "the text, its key and its look")
	AssertExact(Row("G|name|ff0000|0.0|ct|rolls|0|0|14|", "★"), _HRD_Shown([_HRD_Entry({ EndChar: "" })]), "the magic key is named")
	AssertExact(Row("G|name||0.0|ct|rolls|0|1|14|"), _HRD_Shown([_HRD_Entry(, true)], { Off: "preview_colored_tooltips" }), "without colours")
	for Given in [{ Off: "preview_category_glyphs" }, { Glyph: "" }, { Glyph: "none" }]
		AssertExact(Row("||ff0000|0.0|ct|rolls|0|0|14|"), _HRD_Shown([_HRD_Entry()], Given), "without glyph, row " . A_Index)
	AssertExact(Row("G|name||0.0|ct|rolls|0|0|14|"), _HRD_Shown([_HRD_Entry()], { Color: "" }))
	Timed := { GateDurationMs: 750, RemainingMs: 1, GateOriginTick: 99 }
	AssertExact(Row("G|name|ff0000|0.75|ct|rolls|0|0|14|99+750"), _HRD_Shown([_HRD_Entry(Timed)]), "it leaves when its time is over")
	AssertExact(Row("G|name|ff0000|0.001|ct|rolls|0|0|14|99+1"), _HRD_Shown([_HRD_Entry({ GateDurationMs: 1, RemainingMs: 1, GateOriginTick: 99 })]))
	AssertExact(Row("G|name|ff0000|0.0|ct|rolls|0|0|14|"), _HRD_Shown([_HRD_Entry({ RemainingMs: 0 })]), "without a limit no time is left to wait")
}
Test("watcher bubble: each row has the look and the time of its settings (watcher-bubble)", _HRD_Row)

_HRD_Nothing() {
	Before := "ask:11|12 slow:Prefix.PreviewDecisions|1 ", Held := "|ct|11|12|12|11|13|15"
	AssertExact(Before . "none:LookupNoMatch" . Held, _HRD_Shown([]), "no answer")
	Settled := Before . "settings:rolls|near slow:Prefix.PreviewMetadata|2 "
	for Row in [[{}, { ShowTooltip: false }], [{}, { Off: "family" }], [{ GateDurationMs: 1, RemainingMs: 0 }, {}], [{ GateDurationMs: 750, RemainingMs: -1 }, {}], [{ GateDurationMs: 750 }, {}]]
		AssertExact(Settled . "none:LookupNoItems" . Held, _HRD_Shown([_HRD_Entry(Row[1])], Row[2]), "nothing to show, row " . A_Index)
	for Given in [{ Same: false }, { Fresh: false }]
		AssertExact(RTrim(Settled), _HRD_Shown([_HRD_Entry()], Given), "another key came meanwhile")
	AssertExact(" answers 0", _HRD_Shown([], { Text: "c" . Chr(0xD83D) }), "half a character is not looked up")
	AssertExact(" answers 0", _HRD_Shown([], { Text: Chr(0xD83D) }))
	AssertTrue(InStr(_HRD_Shown([], { Text: "" }), "none:LookupNoMatch||11") > 0, "no text at all retires the bubble")
	Kept := []
	_HRD_Shown([], {}, (Args*) => (Kept.Push(_HUI_Join(Args)), [_HRD_Entry()]), (Args*) => (Kept.Push(_HUI_Join(Args)), { ShowTooltip: false }))
	AssertExact("11|12 rolls|near", _HUI_Join(Kept, " "), "a caller may bring its own answers")
}
Test("watcher bubble: without an answer to show it goes away (watcher-bubble)", _HRD_Nothing)

_HRD_Details() {
	Lines := [], Second := _HRD_Entry()
	Second.Output := "other"
	for Row in [[[], {}], [[_HRD_Entry()], { ShowTooltip: false }], [[_HRD_Entry(), Second], {}], [[_HRD_Entry(, true), Second], {}]] {
		Text := ""
		Row[2].Debug := true
		for Step in StrSplit(_HRD_Shown(Row*), " ")
			Text .= InStr(Step, "debug:") == 1 ? SubStr(Step, InStr(Step . "|", "|")) . " " : ""
		Lines.Push(RTrim(Text))
	}
	AssertExact("|2|2 |2", Lines[1], "no answer"), AssertExact("|2|2 |2|1", RTrim(Lines[2])), AssertExact("|2|2 |2|2 |2|c'est", Lines[3]), AssertExact("|2|2 |2|2 |2", Lines[4], "a private text is counted, never named")
}
Test("watcher bubble: the details never hold a private text (watcher-bubble)", _HRD_Details)

_HRD_Completion() {
	Calls := [], Offer := "", Sum := "", Again := 0, Same := true, World := [true, true]
	Body() {
		AssertExact("retired retire:owner|tag", _PrefixRenderDictionaryOrRetire("owner", "tag", "ct", 11, 12) . " " . _HWX_Take(Calls), "no completion")
		Offer := [1]
		AssertExact("shown show:<Array>|0|1|0|-1", _PrefixRenderDictionaryOrRetire("owner", "tag", "ct", 11, 12) . " " . _HWX_Take(Calls), "the dictionary's completion")
		Sum := [1, 2], Asked := Again
		AssertExact("shown show:<Array>|0|1|0|-1", _PrefixRenderDictionaryOrRetire("owner", "tag", "ct", 11, 12) . " " . _HWX_Take(Calls), "the result of a sum")
		AssertTrue(Again == Asked, "which leaves the dictionary unasked")
		Sum := "", Same := false
		AssertExact("0 ", _PrefixRenderDictionaryOrRetire("owner", "tag", "ct", 11, 12) . " " . _HWX_Take(Calls), "another key came meanwhile")
		Same := true, Offer := DICTIONARY_ANSWER_AWAITED
		AssertExact("1 ", _PrefixRenderDictionaryOrRetire("owner", "tag", "ct", 11, 12) . " " . _HWX_Take(Calls), "while the word engine is asked, the bubble stays as it is")
		Offer := [1]
		Again.Call()
		AssertExact("show:<Array>|0|1|0|-1", _HWX_Take(Calls), "its answer shows the completion")
		Offer := ""
		Again.Call()
		AssertExact("retire:owner|tag", _HWX_Take(Calls), "or retires the bubble when there is none")
	}
	Items(Text, Content, Input, OnAnswer) {
		Again := OnAnswer
		return Text == "ct" && Content == 11 && Input == 12 ? Offer : _HWX_Break()
	}
	_HWX_Scene([[TypedSumOffer_Items, (Content, Input) => Content == 11 && Input == 12 ? Sum : _HWX_Break()], [DictionaryLayer_CompletionItems, Items], [_PrefixRetireEmptyLookup, _HUI_Note(Calls, "retire", "retired")],
		[_PrefixRenderStillCurrent, (Text, Content) => Same && Text == "ct" && Content == 11], [TooltipShow, _HUI_Note(Calls, "show", "shown")]], Body)
	Retiring() {
		Owner := { DeferredGeneration: 13 }
		AssertExact("hidden hide:tag|1", _PrefixRetireEmptyLookup(Owner, "tag") . " " . _HWX_Take(Calls))
		for Row in [[false, true], [true, false]] {
			World := Row
			AssertExact("0 ", _PrefixRetireEmptyLookup(Owner, "tag") . " " . _HWX_Take(Calls), "a newer bubble is not hidden by an old answer")
		}
	}
	_HWX_Scene([[_PrefixDeferredCanPublish, (Life) => World[1] && Life == 13], [_PrefixInputCommitStillCurrent, (Owner) => World[2]], [TooltipHide, _HUI_Note(Calls, "hide", "hidden")]], Retiring)
}
Test("watcher bubble: the dictionary may complete the word, else the bubble goes (watcher-bubble)", _HRD_Completion)

; A hotstring typed on a later turn is published only once its sender says it is typed.
_HRD_Later() {
	global HSE_LastEndChar
	Calls := [], Verdict := false, Kept := HSE_LastEndChar
	Dispatch(Spec, Ending, *) => (Calls.Push("sent:" . Ending . "|" . HSE_LastEndChar), Verdict)
	Body() {
		AssertExact("0 cancel: sent:!|!", _PrefixFireLater("spec", "!") . " " . _HWX_Take(Calls), "refused by the sender, nothing is published")
		Verdict := Map("Pending", true)
		AssertExact("1 cancel: sent:!|!", _PrefixFireLater("spec", "!") . " " . _HWX_Take(Calls), "still being typed, its owner publishes it")
		Verdict := true
		AssertExact("1 cancel: sent:!|! journal:spec|0 commit:0", _PrefixFireLater("spec", "!") . " " . _HWX_Take(Calls), "typed, it is counted and the buffers follow")
	}
	try _HWX_Scene([[_PrefixCancelRender, _HUI_Note(Calls, "cancel", 0)], [HSE_DispatchMatch, Dispatch],
		[_PrefixJournalFire, _HUI_Note(Calls, "journal", 0)], [_PrefixCommitPostFireEffect, _HUI_Note(Calls, "commit", 0)]], Body)
	finally HSE_LastEndChar := Kept
}
Test("watcher: a hotstring typed on a later turn is published only once typed (windows-words)", _HRD_Later)
