; packages/services/ai/tests/windows/unit/prediction/parser/test_parser_plain_completions.ahk

; ==============================================================================
; MODULE: LLM Parser Plain Completions and Response Slots
; DESCRIPTION:
; What a model answer without tags becomes (labels, bullets, repeated context,
; spacing, word limits), then what LLM_Parser_ParseResponse hands to the tooltip:
; the slots, their erasures and what their line reads. A parser failure on one
; block must drop that block with a warning, never the whole request.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Plain completions =======
; ====================================
; ====================================

; The typed text of a plain completion, "none" without one; the next words of
; the record must read the same and nothing is erased or corrected.
_LPPC_Typed(Context, Tail, Block, MinWords := 1, MaxWords := 15) {
	Record := LLM_Parser_ProcessPrediction(Context, Tail, Block, MinWords, MaxWords)
	if !(Record is Map)
		return Record == "" ? "none" : "not a record"
	AssertEqual(Record["to_type"], Record["nw"], "the shown words are the typed ones")
	AssertEqual("0/0/0/0", Record["deletes"] . "/" . Record["has_corrections"] . "/" . Record["disable_bold"] . "/"
		. Record["chunks"].Length, "nothing is erased or corrected")
	return StrReplace(StrReplace(Record["to_type"], Chr(0x00A0), "~"), Chr(0x202F), "^")
}

_LPPC_Cleaning() {
	for Row in [
		["demain", "demain"], ["  demain  ", "demain"], ["demain`nautre ligne", "demain"], ["`r`ndemain`r`nautre", "demain"],
		["[NEXT] demain", "demain"], ["[next]: demain", "demain"], ["`nSUITE : demain", "demain"],
		["`nSuite finale :- demain", "demain"], ["- demain", "demain"], ["• demain", "demain"], ["* demain", "demain"],
		["-- demain", "demain"], ["... demain …", "demain"], [". demain . ", "demain"], ["demain ]", "demain"],
		["l'été", "l’été"], ["ça va ? oui : là", "ça va^? oui~: là"], ["demain  matin", "demain  matin"],
		["voir www.site.fr", "none"], ["voir http://site.fr", "none"], ["a </ b", "none"], ["...", "none"], ["]", "none"],
		["", "none"], ["- ", "none"]
	]
		AssertEqual(Row[2], _LPPC_Typed("", "", Row[1]), "answer <" . Row[1] . ">")
}
Test("LLM parser plain: labels, bullets and padding leave only the words", _LPPC_Cleaning)

_LPPC_Spacing() {
	for Row in [
		["mot", "oui", " oui"], ["mot ", "oui", "oui"], ["mot`t", "oui", "oui"], ["mot" . Chr(0x00A0), "oui", "oui"],
		["mot" . Chr(0x202F), "oui", "oui"], ["l'", "été", "été"], ["l’", "été", "été"], ["mot", ", oui", ", oui"],
		["mot", "`; oui", "`; oui"], ["mot", "? oui", "? oui"], ["mot", "! oui", "! oui"], ["mot", ": oui", " : oui"],
		["mot", "(oui)", " (oui)"], ["", "oui", "oui"]
	]
		AssertEqual(Row[3], _LPPC_Typed(Row[1], Row[1], Row[2]), "<" . Row[1] . "> then <" . Row[2] . ">")
}
Test("LLM parser plain: one space joins the answer to a finished word", _LPPC_Spacing)

_LPPC_Repeated() {
	Limit := "a b c d e f g h i j k l m n o p q r s t u"
	for Row in [
		["je vais bien", "bien merci", " merci"], ["je vais bien", "vais bien merci à toi", " merci à toi"],
		["je vais bien", "je vais bien merci", " merci"], ["je vais bien", "Vais BIEN, merci", " merci"],
		["je vais bien,", "bien merci", " merci"], ["je vais bien", "vais mal", " vais mal"], ["je vais bien", "je pars", " je pars"],
		["je vais bien", "bien", "none"], ["bien", "bien bien", " bien"], ["je suis là, là", "là là haut", " haut"],
		["mot !", "! oui", "! oui"], [Limit, Limit . " fin", " fin"], ["z " . Limit, Limit . " fin", " fin"],
		["z " . Limit, "z " . Limit . " fin", " z " . Limit . " fin"]
	]
		AssertEqual(Row[3], _LPPC_Typed(Row[1], Row[1], Row[2], 1, 0), "<" . Row[1] . "> then <" . Row[2] . ">")
}
Test("LLM parser plain: the last typed words, twenty-one at most, are not repeated", _LPPC_Repeated)

_LPPC_Limits() {
	for Row in [["un deux trois", 1, 2, "un deux"], ["un deux trois", 1, 3, "un deux trois"], ["un deux", 2, 0, "un deux"],
			["un deux", 3, 0, "none"], ["un", 2, 0, "none"], ["un", 0, 0, "un"], ["un deux trois", 3, 2, "none"]]
		AssertEqual(Row[4], _LPPC_Typed("", "", Row[1], Row[2], Row[3]), Row[1] . " from " . Row[2] . " to " . Row[3])
	AssertEqual("a b c d e f g h i j k l m n o",
		LLM_Parser_ProcessPrediction("", "", "a b c d e f g h i j k l m n o p")["to_type"], "one to fifteen words by default")
	AssertEqual("un", LLM_Parser_ProcessPrediction("", "", "un")["to_type"], "one word is enough by default")
	AssertEqual("un", _LPPC_Typed(0, 0, "un"), "a context that is no text counts as empty")
	Context := ""
	Loop 4096
		Context .= "a"
	AssertEqual(" un", _LPPC_Typed(Context, "a", "un"), "a context at the byte bound is read")
	AssertEqual(" un", _LPPC_Typed(Context . "a", "a", "un"), "and so is the end of a longer one")
}
Test("LLM parser plain: word and size limits", _LPPC_Limits)

; A limit that is no number makes the parser throw, as any unforeseen failure
; would inside a poll callback.
_LPPC_Firewall() {
	global _LOGGER_TEST_SINK
	Saved := _LOGGER_TEST_SINK
	Lines := []
	Block := ""
	Loop 60
		Block .= "ab "
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		AssertEqual("", LLM_Parser_ProcessPrediction("", "", Block, "beaucoup", 0), "the block is dropped")
	} finally _LOGGER_TEST_SINK := Saved
	AssertEqual(1, Lines.Length, "with one line in the log")
	AssertContains(Lines[1], "WARNING", "a warning")
	AssertContains(Lines[1], "«" . SubStr(Block, 1, 119) . " ».", "that quotes the first 120 characters of the block")
}
Test("LLM parser plain: a failure drops its block and quotes it in the log", _LPPC_Firewall)





; =================================
; =================================
; ======= 2/ Response slots =======
; =================================
; =================================

_LPPC_Join(Items) {
	Line := ""
	for Item in Items
		Line .= "[" . Item . "]"
	return Line
}

_LPPC_Slots() {
	for Row in [
		["un===deux===trois", true, 3, "[ un][ deux][ trois]", "3/0/3"], ["un===deux===trois", true, 2, "[ un][ deux]", "2/0/2"],
		["un===un===deux", true, 3, "[ un][ deux]", "3/1/2"], ["un===...===deux", true, 3, "[ un][ deux]", "2/0/2"],
		["<think>non</think>un", false, 1, "[ un]", "1/0/1"], ["...", false, 1, "", "0/0/0"], ["...", true, 2, "", "0/0/0"]
	] {
		Stats := ""
		Slots := LLM_Parser_ParseResponse(Row[1], "mot", "mot", 1, 15, Row[2], Row[3], &Stats, &Edits, &Displays)
		AssertEqual(Row[4], _LPPC_Join(Slots), "slots of <" . Row[1] . "> asked for " . Row[3])
		AssertEqual(Row[5], Stats["candidates"] . "/" . Stats["duplicates"] . "/" . Stats["kept"],
			"candidates, duplicates and kept of <" . Row[1] . ">")
		AssertEqual(0, Edits.Count, "a continuation erases nothing")
		AssertEqual(Slots.Length, Displays.Count, "each slot has its line")
	}
	Edits := "left over", Displays := "left over"
	AssertEqual(0, LLM_Parser_ParseResponse("<think>non", "mot", "mot", 1, 15, false, 1, , &Edits, &Displays).Length,
		"thinking alone offers nothing")
	AssertEqual("0/0", Edits.Count . "/" . Displays.Count, "and leaves nothing from another request")
}
Test("LLM parser slots: a batch keeps the distinct answers it was asked for", _LPPC_Slots)

_LPPC_SlotDetails() {
	Raw := "TAIL_CORRECTED: je envoie`nNEXT_WORDS: ce mail===REWRITE: je l'envoie===NEXT_WORDS: là"
	Slots := LLM_Parser_ParseResponse(Raw, "je envoit", "je envoit", 1, 15, true, 3, , &Edits, &Displays)
	AssertEqual("[e ce mail][l’envoie][ là]", _LPPC_Join(Slots), "a correction, a rewrite and a continuation")
	AssertEqual(2, Edits.Count, "the two first ones erase")
	for Row in [["e ce mail", 1, "t", 0], ["l’envoie", 6, "envoit", 1]] {
		Edit := Edits[Row[1]]
		AssertEqual(Row[2], Edit["deletes"], Row[1] . ": characters")
		AssertEqual(Row[3], Edit["deleted_text"], Row[1] . ": text")
		AssertEqual("je envoit", Edit["span"], Row[1] . ": span")
		AssertEqual(Row[4], Edit["rewrite"], Row[1] . ": rewrite")
	}
	Line := Displays["e ce mail"]
	AssertEqual(" ce mail/1/1", Line["nw"] . "/" . Line["has_corrections"] . "/" . Line["disable_bold"], "the line's words")
	AssertEqual("equal:envoi insert:e", Line["chunks"][1].type . ":" . Line["chunks"][1].text . " "
		. Line["chunks"][2].type . ":" . Line["chunks"][2].text, "the line's correction")
	Line := Displays[" là"]
	AssertEqual(" là/0/0/0", Line["nw"] . "/" . Line["has_corrections"] . "/" . Line["disable_bold"] . "/"
		. Line["chunks"].Length, "a continuation shows no correction")
}
Test("LLM parser slots: each slot travels with its erasure and its line", _LPPC_SlotDetails)

_LPPC_Injectable() {
	for Row in [
		["text", true], [Map(), true], [Map("deletes", 0), true], [Map("deletes", -1), true], [Map("deletes", 1), false],
		[Map("deletes", 1, "deleted_text", "t"), false], [Map("deletes", 1, "span", "mot"), false],
		[Map("deletes", 1, "deleted_text", "", "span", "mot"), false], [Map("deletes", 1, "deleted_text", "t", "span", "mot"), true]
	]
		AssertEqual(Row[2], _LLM_Parser_IsPhysicallyInjectable(Row[1]), "row " . A_Index)
	Line := _LLM_Parser_DisplayOf(Map())
	AssertEqual("0//0/0", Line["chunks"].Length . "/" . Line["nw"] . "/" . Line["has_corrections"] . "/"
		. Line["disable_bold"], "a record that says nothing shows nothing")
	Line := _LLM_Parser_DisplayOf(Map("has_corrections", 1, "disable_bold", 1, "nw", "là"))
	AssertEqual("là/1/1", Line["nw"] . "/" . Line["has_corrections"] . "/" . Line["disable_bold"], "and one that does is shown")
}
Test("LLM parser slots: an erasure without its text or its span is refused", _LPPC_Injectable)
