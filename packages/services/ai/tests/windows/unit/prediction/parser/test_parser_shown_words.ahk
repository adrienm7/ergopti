; packages/services/ai/tests/windows/unit/prediction/parser/test_parser_shown_words.ahk

; ==============================================================================
; MODULE: Parser Shown Words
; DESCRIPTION:
; Which words of an answer are shown as the correction and which as the
; continuation, on the endings a person really leaves: a word begun, several
; spaces, a no-break space, one letter. Then the answers that must offer
; nothing, and what the log says of a refusal.
; The helpers come from test_parser_correction_records.ahk: a line reads
; "deletes <typed> <next words> flags chunks".
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================================
; ================================================
; ======= 1/ Where the continuation starts =======
; ================================================
; ================================================

; A last word erased for good: the word written in its place is the correction,
; whatever blank ends the text, and only what follows it is the continuation.
_LPSW_ErasedLastWord() {
	NoBreak := Chr(0x00A0), Narrow := Chr(0x202F)
	_LPCR_CheckTagged([
		["il a dit di", "il a dit", "que oui", "3 < que oui> < oui> cb =[dit] +[ que]"],
		["il a dit di ", "il a dit", "que oui", "4 < que oui> < oui> cb =[dit ] +[que]"],
		["il a dit di" . NoBreak, "il a dit", "que oui", "4 <~que oui> < oui> cb =[dit~] +[que]"],
		["il a dit di" . Narrow, "il a dit", "que oui", "4 <^que oui> < oui> cb =[dit^] +[que]"],
		["il a dit di", "il a dit", "oui,", "3 < oui,> <,> cb =[dit] +[ oui]"],
		["il a dit di", "il a dit", "oui", "3 < oui> <> c- =[dit] +[ oui]"],
		["il a dit di" . Narrow, "il a dit", "oui", "4 <^oui> <> c- =[dit^] +[oui]"],
		["il a dit di", "il a dit", "! que oui", "3 < ! que oui> < oui> cb =[dit] +[ ! que]"],
		["peut- xx", "peut-", "être là", "3 <être là> < là> cb =[peut-] +[être]"],
		["il a dit di", "il a dit", "’ oui non", "3 < ’ oui non> < oui non> cb =[dit] +[ ’]"],
		["ca", "cela", "va", "2 <cela va> < va> cb +[cela]"],
		["»’", "«", "!", "2 <« !> < !> cb +[«]"],
		; Another word takes the place of the typed one, never its end
		["le.", "un.", "là", "3 <un. là> < là> c- +[un] =[.]"],
		["a.", "un.", "là", "2 <un. là> < là> c- +[un] =[.]"],
		["(chat", "(’tit chat", "dort", "4 <’tit chat dort> < dort> c- =[(] +[’tit ] =[chat]"]
	])
}
Test("LLM parser shown: a word erased for good starts the continuation after its replacement", _LPSW_ErasedLastWord)

_LPSW_Endings() {
	NoBreak := Chr(0x00A0), Narrow := Chr(0x202F), Past := Chr(0x0080)
	_LPCR_CheckTagged([
		["un mot" . Narrow, "un mot" . Narrow, "là", "0 <là> <^là> --"],
		["un mot" . NoBreak, "un mot" . NoBreak, "là", "0 <là> <~là> --"],
		["il y mange", "il a mange", "hier", "7 <a mange hier> < hier> c- =[il ] +[a] =[ mange]"],
		["je vai ", "je vais", "vais", "1 <s > <> c- =[vai] +[s] =[ ]"],
		["ok. y mange", "a mange", "hier", "7 <a mange hier> < hier> c- =[ok. ] +[a] =[ mange]"],
		["le mutated", "", "mutated", "0 <> <> --"],
		["la fin", "la fin", "fin !", "0 < !> < !> --"],
		["bonjour messieu", "bonjour messieurs", ", oui", "0 <rs, oui> <, oui> cb =[messieu] +[rs]"],
		["a la", "à la", "fin", "4 <à la fin> < fin> c- +[à] =[ la]"],
		["les chats", "les chat", "dort", "1 < dort> < dort> c-"],
		["le a a", "le a", "a", "4 < a> <> c-"],
		["c’est vrai  !", "c’est vrai  !", "Oui", "2 <^! Oui> < Oui> c- +[ ^] =[!]"],
		["il dit «  oui", "il dit «  oui", "monsieur", "5 <~ oui monsieur> < monsieur> c- =[«] +[~ ] =[oui]"],
		["un chut    ", "un chat" . NoBreak, "dort", "6 <at~dort> <~dort> c- =[ch] +[a] =[t]"],
		; The first character past ASCII, alone or at the start of a word, is a word
		["ok " . Past . " chat", "ok " . Past . " shat", "là", "4 <shat là> < là> c- =[" . Past . " ] +[s] =[hat]"],
		["un " . Past . "é mot", "un " . Past . "è mot", "là", "5 <è mot là> < là> c- =[" . Past . "] +[è] =[ mot]"],
		; Beside a short correction, twenty characters may go; one more may not
		["un aaaa bbbb cccc chat", "un chats", "là", "20 < chats là> < là> cb =[un chat] +[s]"],
		["un aaaa bbbb ccccc chat", "un chats", "là", "none"]
	])
}
Test("LLM parser shown: spaces, one letter and repeated words at the end of the text", _LPSW_Endings)

; [context, tail sent to the model, block, expected line]
_LPSW_CheckBlocks(Rows) {
	for Row in Rows
		AssertEqual(Row[4], _LPCR_Line(LLM_Parser_ProcessPrediction(Row[1], Row[2], Row[3])),
			"<" . Row[1] . "> tail <" . Row[2] . "> block <" . Row[3] . ">")
}

; What only looks like a blank stays a character of the text: the marks that open a
; Spanish sentence, a per mille sign, and two no-break spaces before a bracket.
_LPSW_NoBlank() {
	After := "Hola a todos mis tres amigos, hoy por la tarde voy al parqe"
	for Mark in ["¡", "‰"] {
		Record := LLM_Parser_ProcessPrediction("Dice: " . Mark . After, "voy al parqe", _LPCR_Tagged("voy al parque", "mañana"))
		AssertEqual(SubStr(After, 5), Record["span"], Mark . " starts the window: its cut word is left out")
		Record := LLM_Parser_ProcessPrediction(Mark . "Hola amgo", Mark . "Hola amgo", _LPCR_Tagged(Mark . "Hola amigo", "mio"))
		AssertEqual("2 <igo mio> < mio> c- =[am] +[i] =[go]", _LPCR_Line(Record), Mark . " starts the correction and stays")
	}
	After := "xxxxxola a todos" . Chr(0x00A0) . Chr(0x202F) . "] mis amigos, hoy por la tarde voy al parqe"
	Record := LLM_Parser_ProcessPrediction("Dice: " . After, "voy al parqe", _LPCR_Tagged("voy al parque", "luego"))
	AssertEqual(SubStr(After, InStr(After, " ")), Record["span"], "a window is cut at its first blank, whatever it holds")
}
Test("LLM parser shown: a sign is no blank at the start of a text", _LPSW_NoBlank)

_LPSW_Tails() {
	Before := "Bonjour Madame, je vous écris au sujet de la réunion que nous avons eue. "
	_LPSW_CheckBlocks([
		["bonjour ", "", "NEXT_WORDS: Marc", "0 <Marc> <Marc> --"],
		["je vais", "je vais", "NEXT_WORDS: vais là", "0 < là> < là> --"],
		["je vais", '"je vais', "NEXT_WORDS: là", "0 < là> < là> --"],
		["ok. y mange", "y mange", _LPCR_Tagged("a mange", "hier"), "7 <a mange hier> < hier> c- =[ok. ] +[a] =[ mange]"],
		["« chat", "chat", _LPCR_Tagged("shat", "dort"), "4 <shat dort> < dort> c- =[« ] +[s] =[hat]"],
		["(chat", "chat", _LPCR_Tagged("shat", "dort"), "4 <shat dort> < dort> c- =[(] +[s] =[hat]"],
		["je vais ", "je vais ", "REWRITE: ", "none"],
		[Before . "je sui la", "je sui la", "REWRITE: je suis là", "3 <s là> <> c- =[sui] +[s] =[ l] +[à]"]
	])
	Plain := LLM_Parser_ProcessPrediction("mot", "mot", "suite")
	Tagged := LLM_Parser_ProcessPrediction("mot", "mot", "NEXT_WORDS: suite")
	AssertEqual(false, Tagged["rewrite"], "a continuation is no rewrite")
	AssertEqual(" suite", Plain["to_type"])
}
Test("LLM parser shown: a tail shorter than the context, missing or quoted", _LPSW_Tails)





; ===============================
; ===============================
; ======= 2/ Nothing told =======
; ===============================
; ===============================

; An answer that offers nothing is the empty text, never another one: the caller
; would type it.
_LPSW_NothingOffered() {
	_LPCR_CheckRewrites([
		["je sui la", "je sui la", "je suis la" . Chr(0x00A0), "3 <s la> <> c- =[sui] +[s] =[ la]"],
		["x »)", "x »)", "»", "4 <»> <> c- +[»]"],
		["ok " . Chr(0x202F), "ok " . Chr(0x202F), "", "none"]
	])
	_LPSW_CheckBlocks([
		["mot", "mot", "http://x.fr", "none"], ["mot", "mot", "...", "none"], ["mot", "mot", _LPCR_Repeat("a", 4097), "none"],
		["(oui non", "(oui non", _LPCR_Tagged("bref non", "dort"), "none"],
		["plan a", "plan a", _LPCR_Tagged("plan b", "dort"), "none"],
		["il a a montré", "il a a montré", _LPCR_Tagged("il a montré", "là"), "none"],
		["les chats", "les chats", "REWRITE: les chat", "none"],
		["chat", "chat", "chat .]", "none"],
		["  ", "", _LPCR_Tagged("x", "là"), "none"]
	])
	; A word like any other
	for Block in ["mutated", "NEXT_WORDS: mutated"]
		AssertEqual(" mutated", LLM_Parser_ProcessPrediction("le", "le", Block)["to_type"], Block)
	AssertEqual("mutated", LLM_Parser_ProcessPrediction("le ", "le ", "NEXT_WORDS: mutated")["to_type"], "after a typed space too")
	AssertEqual("", LLM_Parser_ProcessPrediction("mot", "mot", "un deux", 3), "fewer words than asked for")
	AssertEqual(" rewrite: Salut", LLM_Parser_ProcessPrediction("Bonjour", "Bonjour", "rewrite" . Chr(1) . ": Salut")["to_type"],
		"a word cut from its colon is no label")
}
Test("LLM parser shown: an answer that offers nothing is empty", _LPSW_NothingOffered)

; The warnings of the parser during a call: only its own words, never the text.
_LPSW_Warnings(Text, Tail, Block) {
	Found := []
	for Line in _LACN_Logged(LLM_Parser_ProcessPrediction.Bind(Text, Tail, Block))
		if InStr(Line, "[WARNING]")
			Found.Push(Line)
	return Found
}

_LPSW_Refusals() {
	Long := _LPCR_Repeat("a", 4097), Wide := _LPCR_Repeat("a", 510)
	for Row in [["mot", "mot", Map(), "", "an object is no model text"], ["mot", "mot", 12, "", "nor is a number"],
			[_LPCR_Repeat("é", 3000), "é", "  ", "", "a blank answer to a long text"],
			["trois.", "trois.", "trois", "", "an answer that repeats the text"],
			["les chats", "les chats", "REWRITE: les chat", "", "a letter to erase and nothing to type"],
			["mot", "mot", Long, "Prediction refused: raw text exceeds the shared parser resource limits.", "a runaway answer"],
			["je vais ", "je vais", "REWRITE: ", "", "an empty rewrite"],
			[Wide . " ", Wide . " ", "REWRITE: b" . Wide, "Prediction refused: normalized correction exceeds the shared diff resource limits.",
				"a rewrite too wide once the typed space is added"],
			["  ", "", _LPCR_Tagged("x", "là"), "Prediction refused: nothing tells which typed words the correction replaces.",
				"a correction without a place"]] {
		Lines := _LPSW_Warnings(Row[1], Row[2], Row[3])
		if Row[4] != ""
			AssertEqual("none", _LPCR_Line(LLM_Parser_ProcessPrediction(Row[1], Row[2], Row[3])), Row[5] . " offers nothing")
		AssertEqual(Row[4] == "" ? 0 : 1, Lines.Length, Row[5] . (Lines.Length ? ": " . Lines[1] : ""))
		if Row[4] != ""
			AssertContains(Lines[1], Row[4], Row[5])
	}
	Lines := _LACN_Logged(() => AssertFalse(_LLM_Parser_IsPhysicallyInjectable(Map("deletes", 2))))
	AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "Dropping a correction that needs 2 character(s) erased"),
		"a correction that names no erased text is dropped, and the log says so")
}
Test("LLM parser shown: only a real refusal is logged", _LPSW_Refusals)

_LPSW_Slots() {
	Stats := "kept"
	AssertEqual(0, LLM_Parser_ParseResponse("<think>x</think>", "mot", "mot", 1, 15, false, 1, &Stats).Length)
	AssertEqual("kept", Stats, "without an answer, the caller's count stays")
	AssertEqual(0, LLM_Parser_ParseResponse("un===deux", "mot", "mot", 1, 15, true, 0, &Stats).Length, "no slot asked, no slot filled")
	AssertEqual(0, Stats["candidates"])
	Slots := LLM_Parser_ParseResponse(_LPCR_Tagged("je vais", "vais"), "je vais", "je vais", 1, 15, false, 1, &Stats, &Edits, &Displays)
	AssertEqual(1, Slots.Length)
	AssertEqual("", Slots[1], "next words the text already holds type nothing")
	AssertEqual(0, Displays.Count, "and have no line of their own")
	AssertEqual(1, LLM_Parser_ParseResponse("suite", "mot", "mot", 1, 15, false, 1, &Fresh).Length)
	AssertEqual(1, Fresh["kept"], "a count is given to a caller that holds none yet")
}
Test("LLM parser shown: slots, their lines and the count of an answer", _LPSW_Slots)





; ====================================
; ====================================
; ======= 3/ The repeated text =======
; ====================================
; ====================================

_LPSW_Repeated() {
	for Row in [
		["mot!", "mot ! noir", "noir", "a mark glued to the typed word, apart in the reply"],
		["chat !", "chat. noir", "chat. noir", "another mark starts another sentence"],
		["chat !", "chat! noir", "noir", "the same mark, glued in the reply"],
		["chat !", "chat", "chat", "a reply that stops before the mark"],
		["oui, «", "«noir»", "noir»", "a guillemet already opened, after another mark"],
		["", "«noir»", "«noir»", "nothing typed yet"]
	]
		AssertEqual(Row[3], Trim(LLM_Parser_StripRepeated(Row[1], Row[2], 21)), Row[4])
}
Test("LLM parser shown: the marks around a repeated word are not typed twice", _LPSW_Repeated)
