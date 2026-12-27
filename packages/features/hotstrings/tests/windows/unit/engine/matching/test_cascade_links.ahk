; tests/unit/hotstrings/engine/matching/test_cascade_links.ahk

; ==============================================================================
; MODULE: Links Of A Cascade
; DESCRIPTION:
; Which hotstring may follow another, and the net edit of a chain: the text, what
; it takes back of the typed text, how many links and whether it is final.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The chain =======
; ============================
; ============================

_CSC_Link() {
	for Row in [[{}, true], [{ OnlyText: true, IsPrivate: false, IsRepeat: false, TransientKind: "repeat" }, true], [{ OnlyText: false }, false],
		[{ IsPrivate: true }, false], [{ IsRepeat: true }, false], [{ TransientKind: "typography" }, false], [{ EntryAction: 0 }, false], [{ EntryTemplate: 0 }, false]]
		AssertTrue(_HSE_IsCascadeLink(Row[1]) == Row[2], "row " . A_Index)
}
Test("cascade links: only a plain, public text is a link (cascade-links)", _CSC_Link)

; The chain that Trigger, giving Text, starts in Typed: text, units and characters
; taken back, links, final; "" for none. Rows are the hotstrings to follow. The
; letters c and d were typed at the tick 1000.
_CSC_Chain(Depth, Typed, Trigger, Text, EndChar, Rows, Extra := {}, Tick := 1000) {
	Out := []
	Body() {
		global HSE_Buffer, HSE_LastEndChar, HSE_TypoNbspStripped, LastSentCharacterKeyTime
		LastSentCharacterKeyTime := Map("c", 1000, "d", 1000)
		for Row in Rows
			_HCA_Register(Row*)
		HSE_Buffer := Typed, HSE_LastEndChar := "§", HSE_TypoNbspStripped := false
		Spec := { Trigger: Trigger, Length: StrLen(Trigger), Replacement: Text }
		for Name, Value in Extra.OwnProps()
			Spec.%Name% := Value
		Plan := _HSE_PlanCascade(Spec, { Replacement: Text }, EndChar, Tick)
		AssertExact(Typed . "/§/0", HSE_Buffer . "/" . HSE_LastEndChar . "/" . HSE_TypoNbspStripped, "nothing is typed yet")
		Out.Push(IsObject(Plan) ? _HUI_Join([Plan.Replacement, Plan.ExtraUnits, Plan.ExtraCodepoints, Plan.Steps, Plan.FinalResult]) : Plan)
	}
	_HCA_Run(Depth, Body)
	return Out[1]
}

_CSC_Chains() {
	Two := [["*?", "cd", "ef"], ["*?", "ef", "gh"]]
	AssertExact("", _CSC_Chain(1, "xab", "ab", "cd", "", Two), "one arrow, no chain")
	AssertExact("ef|0|0|2|0", _CSC_Chain(2, "xab", "ab", "cd", "", Two))
	AssertExact("gh|0|0|3|0", _CSC_Chain(3, "xab", "ab", "cd", "", Two))
	AssertExact("gh|0|0|3|0", _CSC_Chain(5, "xab", "ab", "cd", "", Two), "the chain ends by itself")
	AssertExact("", _CSC_Chain(5, "xab", "ab", "zz", "", Two), "nothing follows")
	AssertExact("", _CSC_Chain(5, "xab", "ab", "cd", "", Two, { IsPrivate: true }))
	AssertExact("", _CSC_Chain(5, "xab", "ab", "cd", "", Two, { FinalResult: true }), "a final text starts none")
	AssertExact("ef|0|0|2|1", _CSC_Chain(5, "xab", "ab", "cd", "", [["*?", "cd", "ef", Map("FinalResult", true)], Two[2]]), "nor goes further")
	AssertExact("", _CSC_Chain(5, "xab", "ab", "cd", "", [["*?", "cd", "ef", Map("IsPrivate", true)]]))
	AssertExact("ef|0|0|2|0", _CSC_Chain(2, "ab", "ab", "cd", "", [["*", "cd", "ef"]]), "at the start of the text, a word starts")
	AssertExact("", _CSC_Chain(2, "xab", "ab", "cd", "", [["*", "cd", "ef"]]), "inside a word, none does")
	AssertExact("ef|0|0|2|0", _CSC_Chain(2, "b", "ab", "cd", "", [["*", "cd", "ef"]]), "a trigger whose start is no longer kept")
}
Test("cascade links: each text may complete the next (cascade-links)", _CSC_Chains)

_CSC_Once() {
	AssertExact("AB|0|0|2|0", _CSC_Chain(9, "xab", "aB", "cd", "", [["*?", "cd", "AB"], ["*?", "ab", "zz"]]), "the first one does not come back")
	AssertExact("cd|0|0|3|0", _CSC_Chain(9, "xab", "ab", "cd", "", [["*?", "cd", "ef"], ["*?", "ef", "cd"]]), "nor does a link")
}
Test("cascade links: a hotstring counts once in a chain (cascade-links)", _CSC_Once)

_CSC_Reach() {
	AssertExact("z|3|2|2|0", _CSC_Chain(2, "x😀cab", "ab", "d", "", [["*?", "😀cd", "z"]]), "an emoji taken back is one character")
	AssertExact("dz|1|1|3|0", _CSC_Chain(3, "xcab", "ab", "d", "", [["*?", "cd", "de"], ["*?", "e", "z"]]), "what was taken back stays taken")
}
Test("cascade links: a link may take back typed text (cascade-links)", _CSC_Reach)

_CSC_EndCharacter() {
	AssertExact("ef|0|0|2|0", _CSC_Chain(2, "x ab ", "ab", "cd", " ", [["", "cd", "ef"]]), "the space completes both and is typed once")
	AssertExact("", _CSC_Chain(2, "x ab ", "ab", "cd", " ", [["*?", "cd ", "ef"]]), "a link may not swallow it")
	AssertExact("ef|0|0|2|0", _CSC_Chain(2, "x ab:", "ab", "cd" . Chr(0x202F), ":", [["", "cd", "ef"]]), "the no-break space before a colon goes with it")
}
Test("cascade links: the end character goes through (cascade-links)", _CSC_EndCharacter)





; =========================
; =========================
; ======= 2/ Delays =======
; =========================
; =========================

; A link allowed one second after its last letter but one, typed a minute ago.
_CSC_Delays() {
	Limited := Map("TimeActivationSeconds", 1), NoBreak := Chr(0x202F)
	for Row in [
		["xab", "ab", "cd", "", "*?", "cd", true, "the chain wrote its c"], ["xcab", "ab", "d", "", "*?", "cd", false, "the user typed the c"],
		["xcab", "ab", "😀", "", "*?", "c😀", false, "the user typed it before an emoji"],
		["x cab ", "ab", "d", " ", "", "cd", true, "the chain wrote its d"], ["x cdab ", "ab", "", " ", "", "cd", false, "the user typed the d"],
		["x cab:", "ab", "d" . NoBreak, ":", "", "cd", true, "the chain wrote its d, before a colon"],
		["x cdab:", "ab", NoBreak, ":", "", "cd", false, "the user typed the d, before a colon"]
	]
		for Tick, Text in Map(1500, "ok", 61000, Row[7] ? "ok" : "")
			AssertExact(Text, SubStr(_CSC_Chain(2, Row[1], Row[2], Row[3], Row[4], [[Row[5], Row[6], "ok", Limited]], , Tick), 1, 2), Tick . ": " . Row[8])
}
Test("cascade links: only a letter the user typed can be late (cascade-links)", _CSC_Delays)

_CSC_Computed() {
	global HSE_Buffer
	Calls := []
	Seen() {
		Calls.Push(HSE_Buffer)
		return "now"
	}
	Run() => _CSC_Chain(2, "xab", "ab", "cd", "", [["*?", "cd", Seen]])
	AssertExact("now|0|0|2|0", _HUI_With([[LoggerDebug, (Tag, Text, Values*) => Calls.Push(Tag . ":" . Format(Text, Values*))]], Run))
	AssertExact("xab, HSE:Cascade resolved 2 link(s).", _HUI_Join(Calls, ", "), "a computed text reads what is really typed; the text is not logged")
}
Test("cascade links: a computed text can be a link (cascade-links)", _CSC_Computed)
