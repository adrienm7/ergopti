; apps/ergoptia/src/windows/tests/unit/ai/prediction/parser/test_parser_correction_records.ahk

; ==============================================================================
; MODULE: LLM Parser Records of Corrections and Rewrites
; DESCRIPTION:
; The whole record LLM_Parser_ProcessPrediction answers for a tagged block, on
; French sentences: what is erased, what is typed, which words are shown as the
; continuation and which characters as the correction. The shared corpus
; (test_parser.ahk) leaves out the display chunks, the context window and the
; exact limits of the two safety rules; they are stated here as literals.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_LPCR_Tagged(Corrected, NextWords) {
	return "TAIL_CORRECTED: " . Corrected . "`nNEXT_WORDS: " . NextWords
}

_LPCR_Repeat(Text, Count) {
	Out := ""
	Loop Count
		Out .= Text
	return Out
}

; A record as "deletes <typed> <next words> flags chunks": c has corrections,
; b no bold, = as typed, + corrected, ~ no-break space, ^ narrow no-break space.
_LPCR_Line(Record) {
	if !(Record is Map)
		return Record == "" ? "none" : "not a record"
	Line := Record["deletes"] . " <" . Record["to_type"] . "> <" . Record["nw"] . "> "
		. (Record["has_corrections"] ? "c" : "-") . (Record["disable_bold"] ? "b" : "-")
	for Chunk in Record["chunks"]
		Line .= " " . (Chunk["type"] == "equal" ? "=" : Chunk["type"] == "insert" ? "+" : "?") . "[" . Chunk["text"] . "]"
	return StrReplace(StrReplace(Line, Chr(0x00A0), "~"), Chr(0x202F), "^")
}

; Checks rows of [typed text, corrected tail, next words, expected line].
_LPCR_CheckTagged(Rows) {
	for Row in Rows
		AssertEqual(Row[4], _LPCR_Line(LLM_Parser_ProcessPrediction(Row[1], Row[1], _LPCR_Tagged(Row[2], Row[3]))),
			"<" . Row[1] . "> to <" . Row[2] . "> then <" . Row[3] . ">")
}

; Checks rows of [context, span, rewritten span, expected line].
_LPCR_CheckRewrites(Rows) {
	for Row in Rows
		AssertEqual(Row[4], _LPCR_Line(LLM_Parser_ProcessPrediction(Row[1], Row[2], "REWRITE: " . Row[3])),
			"<" . Row[2] . "> rewritten as <" . Row[3] . ">")
}





; ==============================================
; ==============================================
; ======= 2/ Corrections and their words =======
; ==============================================
; ==============================================

_LPCR_Corrections() {
	_LPCR_CheckTagged([
		["je envoit", "je envoie", "ce mail", "1 <e ce mail> < ce mail> cb =[envoi] +[e]"],
		["je envoit ", "je envoie", "ce mail", "2 <e ce mail> <ce mail> c- =[envoi] +[e] =[ ]"],
		["je envoit" . Chr(0x00A0), "je envoie", "ce mail", "2 <e~ce mail> <ce mail> c- =[envoi] +[e] =[~]"],
		["je envoit" . Chr(0x202F), "je envoie", "ce mail", "2 <e^ce mail> <ce mail> c- =[envoi] +[e] =[^]"],
		["je envoit  ", "je envoie", "ce mail", "3 <e  ce mail> <ce mail> c- =[envoi] +[e] =[  ]"],
		["je prefere", "je préfère", "partir", "5 <éfère partir> < partir> c- =[pr] +[éfè] =[re]"],
		["bonjour messieu", "bonjour messieurs", "ravi", "0 <rs ravi> < ravi> cb =[messieu] +[rs]"],
		["Bonjour, le chat", "le shat", "dort", "4 <shat dort> < dort> c- =[le ] +[s] =[hat]"],
		["je vais", "je ne vais", "pas", "5 < ne vais pas> < pas> c- +[ ne] =[ vais]"],
		["il a a dit", "il a dit", "oui", "8 < a dit oui> < oui> c-"],
		["on parle de ca !", "on parle de ça !", "Oui", "4 <ça^! Oui> < Oui> c- =[de ] +[ç] =[a] +[^] =[!]"]
	])
}
Test("LLM parser record: a correction erases from its first change and shows it", _LPCR_Corrections)

; A change of the first letter shows the word before it, wherever that word is:
; in the corrected tail, or in the context the model left out.
_LPCR_Anchors() {
	_LPCR_CheckTagged([
		["le chat", "le shat", "dort", "4 <shat dort> < dort> c- =[le ] +[s] =[hat]"],
		["un, chat", "un, shat", "dort", "4 <shat dort> < dort> c- =[un, ] +[s] =[hat]"],
		["dans un, chat", "dans un, shat", "dort", "4 <shat dort> < dort> c- =[un, ] +[s] =[hat]"],
		["dans là chat", "dans là shat", "dort", "4 <shat dort> < dort> c- =[là ] +[s] =[hat]"],
		["dans à chat", "dans à shat", "dort", "4 <shat dort> < dort> c- =[à ] +[s] =[hat]"],
		["dans le chat", "shat", "dort", "4 <shat dort> < dort> c- =[le ] +[s] =[hat]"],
		["dans un, chat", "shat", "dort", "4 <shat dort> < dort> c- =[un, ] +[s] =[hat]"],
		["dans à chat", "shat", "dort", "4 <shat dort> < dort> c- =[à ] +[s] =[hat]"],
		["(vais", "(je vais", "là", "4 <je vais là> < là> c- =[(] +[je ] =[vais]"],
		["dans (vais", "dans (je vais", "là", "4 <je vais là> < là> c- =[dans (] +[je ] =[vais]"],
		["dans le chat", "dans le chut", "dort", "2 <ut dort> < dort> c- =[ch] +[u] =[t]"]
	])
}
Test("LLM parser record: a changed first letter shows the word before it", _LPCR_Anchors)

_LPCR_NextWords() {
	Apostrophe := "l’"
	_LPCR_CheckTagged([
		["mot", "mot", "suite", "0 < suite> < suite> --"],
		["mot ", "mot", "suite", "0 <suite> <suite> --"],
		[Apostrophe, Apostrophe, "arbre", "0 <arbre> <arbre> --"], ["peut-", "peut-", "être", "0 <être> <être> --"],
		["mot", "mot", ", oui", "0 <, oui> <, oui> --"], ["mot", "mot", ";oui", "0 <;oui> <;oui> --"],
		["mot", "mot", ")oui", "0 <)oui> <)oui> --"], ["mot", "mot", "}oui", "0 <}oui> <}oui> --"],
		["mot", "mot", "%oui", "0 <%oui> <%oui> --"], ["mot", "mot", "]oui", "0 <]oui> <]oui> --"],
		["mot", "mot", "(oui", "0 < (oui> < (oui> --"], ["mot", "mot", "ça va ?", "0 < ça va^?> < ça va^?> --"],
		["mot", "mot", "... puis … ", "0 < puis> < puis> --"], ["mot", "mot", "l'été ]", "0 < l’été> < l’été> --"],
		["mot", "mot", "", "none"], ["mot", "mot", "...", "none"],
		["je vais", "je vais", "vais", "0 <> <> --"], ["je vais", "je vais", "Vais là", "0 < là> < là> --"],
		["je vais bien", "je vais bien", "vais bien, merci", "0 <, merci> <, merci> --"],
		["je vais bien", "je vais bien", "bien vais", "0 < vais> < vais> --"],
		["je vais bien", "je vais bien", "vais mal", "0 < vais mal> < vais mal> --"],
		["je vais bien", "je vais bien", "je vais bien là", "0 < là> < là> --"],
		["je vais", "je vais", "vais : oui", "0 < : oui> < : oui> --"],
		["je vais", "je vais", "(vais) là", "0 <) là> <) là> --"], ["je vais", "je vais", "vais. Oui", "0 <. Oui> <. Oui> --"]
	])
}
Test("LLM parser record: next words are joined once, without repeating the tail", _LPCR_NextWords)

_LPCR_Extraction() {
	Kept := "0 < là> < là> --"
	for Row in [
		["je vais", "NEXT_WORDS: là", Kept], ["je vais", "NEXT_WORDS: là`nTAIL_CORRECTED:", Kept],
		["je vais", "TAIL_CORRECTED: je vais`r`nNEXT_WORDS: là`r`nVoilà.", Kept],
		["je vais", "TAIL_CORRECTED: je vais ]`nNEXT_WORDS: là]", Kept],
		["je vais", "NEXT_WORDS: là`nTAIL_CORRECTED: je vais", Kept], ["je vais", "[NEXT_WORDS] là", Kept],
		["je vais", "tail_corrected : je vais`nnext : là", Kept], ["l’ami", "TAIL_CORRECTED: l'ami`nNEXT_WORDS: là", Kept],
		["je vais", "TAIL_CORRECTED: je vais", "none"], ["je vais", " `t ", "none"], ["je vais", "", "none"]
	]
		AssertEqual(Row[3], _LPCR_Line(LLM_Parser_ProcessPrediction(Row[1], Row[1], Row[2])), "block <" . Row[2] . ">")
	AssertEqual("none", _LPCR_Line(LLM_Parser_ProcessPrediction("a", "a", 12)), "a number is no model text")
	AssertEqual("0 < là> < là> --", _LPCR_Line(LLM_Parser_ProcessPrediction('dit "je vais', ' "je vais', "NEXT_WORDS: là")),
		"a missing correction is the typed tail, its opening quote apart")
	AssertEqual("là", Trim(LLM_Parser_ProcessPrediction(0, 0, "NEXT_WORDS: là")["to_type"]),
		"a context that is no text counts as empty")
	AssertEqual("0 < un deux> < un deux> --",
		_LPCR_Line(LLM_Parser_ProcessPrediction("mot", "mot", _LPCR_Tagged("mot", "un deux trois"), 1, 2)),
		"the continuation is cut at the word limit")
	Sixteen := " a b c d e f g h i j k l m n o"
	AssertEqual("0 <" . Sixteen . "> <" . Sixteen . "> --",
		_LPCR_Line(LLM_Parser_ProcessPrediction("mot", "mot", _LPCR_Tagged("mot", "a b c d e f g h i j k l m n o p"))),
		"fifteen words unless another limit is given")
}
Test("LLM parser record: tags are read in any order, case and line ending", _LPCR_Extraction)





; =================================================
; =================================================
; ======= 3/ Safety rules, window, rewrites =======
; =================================================
; =================================================

; What is erased and typed; the display of a replaced word is not at stake here.
_LPCR_Physical(Text, Corrected, NextWords) {
	Record := LLM_Parser_ProcessPrediction(Text, Text, _LPCR_Tagged(Corrected, NextWords))
	return (Record is Map) ? Record["deletes"] . ":" . Record["to_type"] : "none"
}

_LPCR_SafetyRules() {
	Kept := "abcdefghijklmnopqrs"
	for Row in [
		["voici un monde", "voici un xxxxx", "none", "a last word sharing nothing is another text's"],
		["voici un monde", "voici un xxxxe", "5:xxxxe là", "one shared letter is enough"],
		["voici LE CHAT", "voici le chat", "7:le chat là", "its case does not matter"],
		["voici un mot.", "voici un sac.", "4:sac. là", "a text ending in punctuation has no last word"],
		["un mot" . Chr(0x00A0), "un mot", "0:là", "a no-break space already separates the words"],
		["un mot" . Chr(0x202F), "un mot", "0:là", "a narrow one too"],
		["il a a parlé", "il a parlé", "10: a parlé là", "ten characters may go without a visible correction"],
		["il a a montré", "il a montré", "none", "eleven may not"],
		["xxxxxxxxxxx" . Kept, "z" . Kept, "30:z" . Kept . " là", "ten more than the corrected tail may be erased"],
		["xxxxxxxxxxxx" . Kept, "z" . Kept, "none", "eleven more may not"]
	]
		AssertEqual(Row[3], _LPCR_Physical(Row[1], Row[2], "là"), Row[4])
}
Test("LLM parser record: another text's answer and a large erasure are refused", _LPCR_SafetyRules)

; The window the model's tail is compared with: 60 characters, or 30 more than
; the corrected tail, from a word start. The record's span is that window.
_LPCR_Window() {
	Body := "aaaaaaaa aaaaaaaaa aaaaaaaaa aaaaaaaaa aaaaaaaaa bbbbb chat"
	Long := "un deux trois quatre cinq six sept "
	Before := " aaaaaaaaa aaaaaaaaa aaaaaaaa "
	NoBreak := Chr(0x00A0), Narrow := Chr(0x202F)
	Unbroken := _LPCR_Repeat("a", 55) . ",chat"
	for Row in [
		["a" . Body, "shat", "a" . Body, "sixty characters are the whole context"],
		["x " . Body, "shat", " " . Body, "a window starting on a space is kept"],
		["x  " . Body, "shat", " " . Body, "sixty characters, not one more"],
		["x" . NoBreak . Body, "shat", NoBreak . Body, "a no-break space starts a word too"],
		["x " . Narrow . Body, "shat", Narrow . Body, "so does a narrow one"],
		["xa" . Body, "shat", " aaaaaaaaa aaaaaaaaa aaaaaaaaa aaaaaaaaa bbbbb chat", "a cut word is left out"],
		["xaaaaaaaaa" . NoBreak . SubStr(Body, 10), "shat", NoBreak . SubStr(Body, 10), "up to a no-break space"],
		["xaaaaaaaaa" . Narrow . SubStr(Body, 10), "shat", Narrow . SubStr(Body, 10), "or a narrow one"],
		["xx" . Unbroken, "shat", Unbroken, "an unbroken window is kept whole"],
		["x " . Before . Long . "chat", Long . "shat", Before . Long . "chat", "a long tail widens the window"]
	] {
		Record := LLM_Parser_ProcessPrediction(Row[1], Row[1], _LPCR_Tagged(Row[2], "là"))
		AssertTrue(Record is Map, Row[4] . ": a record")
		AssertEqual(Row[3], Record["span"], Row[4])
		AssertEqual("chat", Record["deleted_text"], Row[4] . ": erased text")
		AssertEqual("shat là", Record["to_type"], Row[4] . ": typed text")
		AssertEqual(false, Record["rewrite"], Row[4] . ": no rewrite")
	}
}
Test("LLM parser record: the compared window starts at a word near the caret", _LPCR_Window)

_LPCR_Rewrites() {
	_LPCR_CheckRewrites([
		["jd", "jd", "jeudi", "2 <jeudi> <> c- +[jeudi]"], ["Vu. jd", "jd", "jeudi", "2 <jeudi> <> c- +[jeudi]"],
		["je sui la", "je sui la", "je suis la", "3 <s la> <> c- =[sui] +[s] =[ la]"],
		["euh je vais", "euh je vais", "je vais", "11 <je vais> <> c- =[je vais]"],
		["il a a dit", "il a a dit", "il a dit", "8 < a dit> <> c- =[il a dit]"],
		["tout va bien", "tout va bien", "tout va bien !", "0 <^!> <> c- +[^!]"],
		["tout va bien", "tout va bien", "tout va bien.", "none"], ["tout va bien", "tout va bien", "tout va bien…", "none"],
		["tout va bien", "tout va bien", "tout va bien", "none"], ["tout va bien", "tout va bien", "", "none"],
		["je vais", "", "je pars", "none"], ["je vais", "oh je vais", "je pars", "none"], ["Je vais", "je vais", "je pars", "none"],
		["je vais", "je v", "je pars", "none"]
	])
	Record := LLM_Parser_ProcessPrediction("Vu. ok pr jd ", "ok pr jd ", "REWRITE: Ok pour jeudi`nNEXT_WORDS: soir", 1, 1)
	AssertEqual("ok pr jd ", Record["span"], "the span is the sentence the caller sent")
	AssertEqual("ok pr jd ", Record["deleted_text"], "erased whole")
	AssertEqual("Ok pour jeudi ", Record["to_type"], "beyond the word limit, its trailing space kept")
	AssertEqual("", Record["nw"], "without next words")
	AssertEqual(true, Record["rewrite"], "and named a rewrite")
}
Test("LLM parser record: a rewrite replaces exactly the span it was asked for", _LPCR_Rewrites)

_LPCR_Resources() {
	Text := _LPCR_Repeat("a", 511)
	AssertEqual(511, LLM_Parser_ProcessPrediction(Text, Text, "REWRITE: b" . SubStr(Text, 2))["deletes"],
		"a span at the bound of the grid is rewritten")
	AssertEqual("none", _LPCR_Line(LLM_Parser_ProcessPrediction(Text . "a", Text . "a", "REWRITE: b" . SubStr(Text, 2))),
		"one more character is refused")
	AssertEqual("none", _LPCR_Line(LLM_Parser_ProcessPrediction("mot", "mot", _LPCR_Tagged(_LPCR_Repeat("a", 4097), "là"))),
		"so is a correction above the byte bound")
	AssertEqual("none", _LPCR_Line(LLM_Parser_ProcessPrediction("mot", "mot", _LPCR_Tagged("mot", _LPCR_Repeat("a", 4097)))),
		"and a continuation above it")
}
Test("LLM parser record: a correction stays within the diff limits", _LPCR_Resources)





; ===============================================
; ===============================================
; ======= 4/ The erasure a record carries =======
; ===============================================
; ===============================================

_LPCR_Erasures() {
	; An emoji, the first and the last trailing half of a pair, and a character
	; just above the pairs' range.
	Emoji := Chr(0x1F600), LowTrail := Chr(0x1F400), HighTrail := Chr(0x1F3FF), LastPair := Chr(0x10FC00)
	Private := Chr(0xE000)
	for Row in [
		["un mot", 0, "", 0, "x"], ["un mot", 3, "mot", 3, "x"], ["un mot", 6, "un mot", 6, "x"],
		["a" . Emoji . "b", 2, Emoji . "b", 2, SubStr(Emoji, 1, 1) . "x"], ["a" . Emoji . "b", 3, Emoji . "b", 2, "x"],
		["a" . Emoji . "b", 1, "b", 1, "x"], [LowTrail, 1, LowTrail, 1, SubStr(LowTrail, 1, 1) . "x"],
		[HighTrail, 1, HighTrail, 1, SubStr(HighTrail, 1, 1) . "x"], ["a" . Private, 1, Private, 1, "x"],
		["a" . LastPair, 2, LastPair, 1, "x"], [SubStr(Emoji, 2), 1, SubStr(Emoji, 2), 1, "x"]
	] {
		Record := _LLM_Parser_ErasingRecord(Row[1], Row[2], "x", " suite", 1, ["c"], 0, Mod(A_Index, 2))
		AssertEqual(Row[3], Record["deleted_text"], "row " . A_Index . ": erased text")
		AssertEqual(Row[4], Record["deletes"], "row " . A_Index . ": characters to erase")
		AssertEqual(Row[5], Record["to_type"], "row " . A_Index . ": typed text")
		AssertEqual(Row[1], Record["span"], "row " . A_Index . ": span")
		AssertEqual(" suite/1/c/0/" . Mod(A_Index, 2), Record["nw"] . "/" . Record["has_corrections"] . "/"
			. Record["chunks"][1] . "/" . Record["disable_bold"] . "/" . Record["rewrite"], "row " . A_Index . ": the rest")
	}
	for Units, Message in Map(-1, "A prediction cannot erase -1 of its 3 span units.",
			4, "A prediction cannot erase 4 of its 3 span units.") {
		Raised := ""
		try _LLM_Parser_ErasingRecord("mot", Units, "x", "", false, [], false, false)
		catch ValueError as Refusal
			Raised := Refusal.Message
		AssertEqual(Message, Raised, "an erasure of " . Units)
	}
	Record := LLM_Parser_ProcessPrediction(Emoji . " chat", Emoji . " chat", _LPCR_Tagged(Chr(0x1F601) . " chat", "dort"))
	AssertEqual(Emoji . " chat", Record["deleted_text"], "a corrected emoji is erased whole")
	AssertEqual(6, Record["deletes"], "as one character")
	AssertEqual(Chr(0x1F601) . " chat dort", Record["to_type"], "and typed whole")
}
Test("LLM parser record: an erasure names whole characters of its span", _LPCR_Erasures)
