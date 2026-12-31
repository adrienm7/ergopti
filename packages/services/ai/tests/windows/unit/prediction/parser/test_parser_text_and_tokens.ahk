; packages/services/ai/tests/windows/unit/prediction/parser/test_parser_text_and_tokens.ahk

; ==============================================================================
; MODULE: LLM Parser Text Cleanup, Tokens and Diff
; DESCRIPTION:
; The building blocks of ai/engine/api/parser.ahk, each against tables of
; literal results: what is removed from a model's raw text, how it is cut into
; blocks, words and tokens, what replacing one token by another costs and which
; operations turn the typed tail into the corrected one. The shared corpus
; (test_parser.ahk) only sees their combined effect.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Shown as text =======
; ================================
; ================================

; A list as "[a][b]", its spaces made visible: ~ no-break, ^ narrow no-break.
_LPTT_List(Items) {
	Line := ""
	for Item in Items
		Line .= "[" . Item . "]"
	return _LPTT_Visible(Line)
}

_LPTT_Visible(Text) {
	return StrReplace(StrReplace(Text, Chr(0x00A0), "~"), Chr(0x202F), "^")
}

; Display chunks as "=[as typed] +[corrected]".
_LPTT_Chunks(Chunks) {
	Line := ""
	for Chunk in Chunks
		Line .= (A_Index == 1 ? "" : " ") . (Chunk["type"] == "equal" ? "=" : Chunk["type"] == "insert" ? "+" : "?")
			. "[" . Chunk["text"] . "]"
	return Line
}





; ==============================================
; ==============================================
; ======= 2/ Thinking, blocks and labels =======
; ==============================================
; ==============================================

_LPTT_Thinking() {
	for Row in [
		["", ""], ["mot", "mot"], ["a<think>x</think>  b", "ab"], ["a<thinking>x</thinking>`n b", "ab"],
		["<think>1</think>a<think>2</think>b", "ab"], ["<thinking>1</thinking>a<THINKING>2</THINKING>b", "ab"],
		["<think>un`ndeux</think>été", "été"], ["<thinking>un`ndeux</thinking>été", "été"],
		["privé</think> `n suite", "privésuite"], ["privé</Thinking> `n suite", "privésuite"],
		["mot <think>un`ndeux", "mot "], ["mot <thin", "mot <thin"], ["mot <", "mot <"]
	]
		AssertEqual(Row[2], LLM_Parser_StripThinking(Row[1]), "complete text <" . Row[1] . ">")
	AssertEqual("", LLM_Parser_StripThinking(12), "a number is no model text")
	for Part in ["<", "<t", "<th", "<thi", "<thin", "<think", "<thinki", "<thinkin", "<thinking", "<THINKING"] {
		AssertEqual("été", LLM_Parser_StripThinking("été" . Part, true), "streaming hides " . Part)
		AssertEqual("", LLM_Parser_StripThinking(Part, true), "even when nothing else came: " . Part)
	}
	for Text in ["a < b", "a <b", "think", "é", "<thunk"]
		AssertEqual(Text, LLM_Parser_StripThinking(Text, true), "streaming keeps " . Text)
	AssertEqual("a", LLM_Parser_StripThinking("a<<", true), "the shown text never ends on a possible tag")
}
Test("LLM parser text: thinking is removed, a possible opening tag is held back", _LPTT_Thinking)

_LPTT_Blocks() {
	for Row in [
		["", 0, ""], ["un", 0, "[un]"], ["un===deux===trois", 0, "[un][deux][trois]"],
		[" `t`r`nun `t`r`n=== deux ", 0, "[un][deux]"], ["un======deux===", 0, "[un][deux]"],
		["un`nsuite===deux", 0, "[un`nsuite][deux]"], ["un==deux", 0, "[un==deux]"],
		["un===deux===trois", 1, "[un]"], ["un===deux===trois", 2, "[un][deux]"],
		["un===deux===trois", 3, "[un][deux][trois]"], ["un===deux", 5, "[un][deux]"],
		["===un===deux", 1, "[un]"]
	]
		AssertEqual(Row[3], _LPTT_List(LLM_Parser_SplitBlocks(Row[1], Row[2])), "<" . Row[1] . "> at most " . Row[2])
	AssertEqual("[un][deux]", _LPTT_List(LLM_Parser_SplitBlocks("un===deux")), "no limit unless one is given")
	AssertEqual("[===]", _LPTT_List(LLM_Parser_SplitBlocks(" === ")), "a lone separator is handed on trimmed")
	AssertEqual("un`t deux", _LLM_Parser_Trim(" `t`r`nun`t deux`n`r`t "), "only the edges are trimmed")
}
Test("LLM parser text: batch output is cut at its separators", _LPTT_Blocks)

_LPTT_Cleanup() {
	for Row in [
		["un **mot** gras", "un mot gras"], ['un ``mot``', "un mot"], ['un "mot"', "un mot"],
		["<b>mot</b>", "mot"], ["un<br/>deux<br />", "undeux"], ['<a class=x href=y>mot</A>', "mot"],
		["1 < 2 > 0", "1 < 2 > 0"], ["<<i>/body> <<i>/html>mot", "mot"],
		["Voici la suite : demain", "demain"], ["voici la suite demain", "demain"], ["Je propose: demain", "demain"],
		["Suite finale :- demain", "demain"], ["SUITE FINALE. demain", "demain"], ["suite : demain", "demain"],
		["et voici la suite : demain", "et voici la suite : demain"],
		["[tail_corrected] un`n[next_words] deux", "TAIL_CORRECTED: un`nNEXT_WORDS: deux"],
		["tail_corrected  : un`nNext_Words : deux", "TAIL_CORRECTED: un`nNEXT_WORDS: deux"],
		["NEXT : un", "NEXT_WORDS: un"], ["un`nnext: deux", "un`nNEXT_WORDS: deux"],
		["un next : deux", "un next : deux"], ["[Rewrite] un", "REWRITE: un"], ["rewrite  : un", "REWRITE: un"],
		[Chr(1) . "a" . Chr(8) . "b" . Chr(0x0B) . "c" . Chr(0x0C) . "d" . Chr(0x0E) . "e" . Chr(0x1F) . "f", "abcdef"],
		["a`tb`nc`rd", "a`tb`nc`rd"], ["", ""]
	]
		AssertEqual(Row[2], _LLM_Parser_CleanModelOutput(Row[1]), "<" . Row[1] . ">")
	AssertEqual("", _LLM_Parser_CleanModelOutput(["mot"]), "a list is no model text")
}
Test("LLM parser text: fillers, markup and control characters are removed, labels normalized", _LPTT_Cleanup)

_LPTT_WordLimits() {
	for Row in [
		["un deux trois", 1, "un"], ["un deux trois", 2, "un deux"], ["un deux trois", 3, "un deux trois"],
		["un deux trois", 4, "un deux trois"], ["un  deux`ttrois", 2, "un  deux"], ["un deux  ", 0, "un deux"],
		["un deux ", -1, "un deux"], ["un deux ", "2", "un deux"], ["un deux trois ", "2", "un deux trois"],
		["un deux  ", 3, "un deux"], ["", 2, ""], ["", 0, ""], ["l’été, là", 1, "l’été,"]
	]
		AssertEqual(Row[3], _LLM_Parser_EnforceWordLimits(Row[1], Row[2]), "<" . Row[1] . "> to " . Row[2])
	for Row in [["l'été", "l’été"], ["quoi ? non ! si `; et : là", "quoi^? non^! si^; et~: là"], ["a? b: c", "a? b: c"],
			["", ""]]
		AssertEqual(Row[2], _LPTT_Visible(_LLM_Parser_ApplyFrenchTypography(Row[1])), "typography of <" . Row[1] . ">")
	for Row in [["le chat", "chat"], ["le chat  ", "chat"], ["le chat" . Chr(0x00A0), "chat"],
			["le chat" . Chr(0x202F), "chat"], ["c’est l’ami", "l’ami"], ["c'est l'ami", "l'ami"], ["le chat.", ""], ["", ""]]
		AssertEqual(Row[2], _LLM_Parser_LastWord(Row[1]), "last word of <" . Row[1] . ">")
}
Test("LLM parser text: word limits, French typography and the last word", _LPTT_WordLimits)





; ==================================================
; ==================================================
; ======= 3/ Characters, tokens, differences =======
; ==================================================
; ==================================================

_LPTT_Distances() {
	for Row in [["", "", 0], ["a", "", 1], ["", "ab", 2], ["abc", "xabc", 1], ["xabc", "abc", 1], ["abcd", "ab", 2],
			["ab", "abcd", 2], ["a", "bbb", 3], ["bbb", "a", 3], ["chat", "chiens", 4], ["été", "ete", 2]]
		AssertEqual(Row[3], _LLM_Parser_CharLev(Row[1], Row[2]), Row[1] . " to " . Row[2])
	; A token may differ by 40% of its length, and always by one character.
	for Row in [
		["chat", "chat", 0], ["a", "b", 1], ["Je", "je", 1], [".", "!", 1], [" ", "  ", 1], ["chat", "chut", 1],
		["chat", "shut", 1000], ["chats", "shuts", 2], ["chats", "shuti", 1000], ["abcdefghij", "abcdefxxxx", 4],
		["abcdefghij", "abcdexxxxx", 1000], ["abcdefghij", "abcdef", 4], ["abcdef", "abcdefghij", 4],
		["cd", "abcd", 1000], ["cdefg", "abcdefg", 2], ["abcdefg", "cdefg", 2], ["a", " ", 1000], [" ", "a", 1000],
		["a", ".", 1000], [".", "a", 1000], [" ", ".", 1000], [".", " ", 1000], ["’", "'", 1], ["été", "ete", 1000]
	]
		AssertEqual(Row[3], _LLM_Parser_TokenSubCost(Row[1], Row[2]), "<" . Row[1] . "> replaced by <" . Row[2] . ">")
}
Test("LLM parser tokens: a replacement costs its edits, or is refused as unrelated", _LPTT_Distances)

_LPTT_Tokens() {
	for Row in [["a", true], ["Z", true], ["5", true], ["_", true], ["'", true], ["’", true], ["é", true], ["漢", true],
			[Chr(0x80), true], [Chr(0x7F), false], ["", false], [" ", false], ["`t", false], ["`n", false],
			[Chr(0x00A0), false], [Chr(0x202F), false], [".", false], ["-", false]]
		AssertEqual(Row[2], _LLM_Parser_IsWordCharacter(Row[1]) ? true : false, "word character <" . Row[1] . ">")
	for Row in [
		["", "", ""], ["l'été, c’est 2 fois.", "[l'été][,][ ][c’est][ ][2][ ][fois][.]", "[l'été][c’est][2][fois]"],
		["a  b", "[a][  ][b]", "[a][b]"], [",,", "[,][,]", ""], [" , a ", "[ ][,][ ][a][ ]", "[a]"],
		["mot" . Chr(0x00A0) . " " . Chr(0x202F) . "!", "[mot][~ ^][!]", "[mot]"], ["(a)-b", "[(][a][)][-][b]", "[a][b]"],
		["un 😀", "[un][ ][😀]", "[un][😀]"]
	] {
		AssertEqual(Row[2], _LPTT_List(_LLM_Parser_Tokenize(Row[1])), "tokens of <" . Row[1] . ">")
		AssertEqual(Row[3], _LPTT_List(_LLM_Parser_WordTokens(Row[1])), "words of <" . Row[1] . ">")
	}
	AssertEqual("[l][’][é]", _LPTT_List(_LLM_Parser_GetChars("l’é")), "one entry for each character")
}
Test("LLM parser tokens: words keep their apostrophes, punctuation stands alone", _LPTT_Tokens)

_LPTT_Differences() {
	; What the user reads afterwards, whichever alignment finds it, and how much is erased at most
	for Row in [["je envoit", "TAIL_CORRECTED: je envoie`nNEXT_WORDS: une lettre", "je envoie une lettre", 1],
			["je vais", "TAIL_CORRECTED: je ne vais`nNEXT_WORDS: pas", "je ne vais pas", 5],
			["Salut, le chat", "TAIL_CORRECTED: le chat`nNEXT_WORDS: dort", "Salut, le chat dort", 0]] {
		Prediction := LLM_Parser_ProcessPrediction(Row[1], Row[1], Row[2], 1, 15)
		AssertTrue(Prediction is Map, Row[1] . ": a prediction")
		AssertEqual(Row[3], SubStr(Row[1], 1, StrLen(Row[1]) - Prediction["deletes"]) . Prediction["to_type"])
		AssertTrue(Prediction["deletes"] <= Row[4], Row[1] . ": nothing more is erased")
	}
	for Row in [
		["messieu", "messieurs", "=[messieu] +[rs]"], ["prefere", "préfère", "=[pr] +[éfè] =[re]"], ["aa", "aaa", "=[aa] +[a]"],
		["aaa", "aa", "=[aa]"], ["ab", "b", "=[b]"], ["b", "ab", "+[a] =[b]"], ["a", "b", "+[b]"], ["ca", "Ca", "+[C] =[a]"],
		["abc", "abc", "=[abc]"], ["abc", "", ""], ["", "abc", "+[abc]"], ["axb", "ayyb", "=[a] +[yy] =[b]"],
		["abxab", "ab", "=[ab]"], ["ababab", "ab", "=[ab]"]
	]
		AssertEqual(Row[3], _LPTT_Chunks(_LLM_Parser_IntraWordDiff(Row[1], Row[2])), Row[1] . " inside " . Row[2])
}
Test("LLM parser tokens: a correction is the least change, the context it leaves out stays", _LPTT_Differences)





; ==================================
; ==================================
; ======= 4/ Resource policy =======
; ==================================
; ==================================

; The name of the limit a policy is refused for, the type of the refusal before it.
_LPTT_PolicyRefusal(Policy) {
	File := A_Temp . "\llm-parser-policy-" . A_ScriptHwnd . "-" . A_TickCount . ".json"
	FileAppend(Policy, File, "UTF-8-RAW")
	try {
		_LLM_Parser_ReadLimits(File)
		return "accepted"
	} catch Any as Refusal
		return Type(Refusal) . ": " . Refusal.Message
	finally
		FileDelete(File)
}

_LPTT_MalformedPolicy() {
	Bytes := "ValueError: Invalid shared parser limit: max_operand_bytes"
	Cells := "ValueError: Invalid shared parser limit: max_grid_cells"
	Words := "ValueError: Invalid shared parser limit: max_repeated_words"
	for Policy, Expected in Map('[]', Bytes, '{}', Bytes, '{"max_operand_bytes":8}', Cells,
			'{"max_operand_bytes":0,"max_grid_cells":8}', Bytes, '{"max_operand_bytes":"8","max_grid_cells":8}', Bytes,
			'{"max_operand_bytes":8.5,"max_grid_cells":8}', Bytes, '{"max_operand_bytes":1,"max_grid_cells":0}', Cells,
			'{"max_operand_bytes":8,"max_grid_cells":-1}', Cells, '{"max_operand_bytes":8,"max_grid_cells":8}', Words,
			'{"max_operand_bytes":8,"max_grid_cells":8,"max_repeated_words":0}', Words,
			'{"max_operand_bytes":1,"max_grid_cells":1,"max_repeated_words":1}', "accepted")
		AssertEqual(Expected, _LPTT_PolicyRefusal(Policy), "policy " . Policy)
}
Test("LLM parser limits: a malformed policy is refused by the name of its limit", _LPTT_MalformedPolicy)

_LPTT_Repeat(Text, Count) {
	Out := ""
	Loop Count
		Out .= Text
	return Out
}

; The end of a long text: as many whole letters as 4096 bytes hold.
_LPTT_RecentText() {
	for Row in [["", ""], ["je vais", "je vais"], [_LPTT_Repeat("a", 4096), _LPTT_Repeat("a", 4096)],
			["b" . _LPTT_Repeat("a", 4096), _LPTT_Repeat("a", 4096)], [_LPTT_Repeat("é", 3000), _LPTT_Repeat("é", 2048)],
			[_LPTT_Repeat("é", 3000) . "a", _LPTT_Repeat("é", 2047) . "a"], [_LPTT_Repeat("漢", 3000), _LPTT_Repeat("漢", 1365)],
			[_LPTT_Repeat("😀", 3000), _LPTT_Repeat("😀", 1024)], [_LPTT_Repeat("😀", 3000) . "a", _LPTT_Repeat("😀", 1023) . "a"]]
		AssertTrue(_LLM_Parser_RecentText(Row[1]) == Row[2], "the end of text " . A_Index)
}
Test("LLM parser text: the end of a long text keeps whole letters", _LPTT_RecentText)

; The compared words are bounded, not the context they come from.
_LPTT_LongContext() {
	for Count in [2047, 2048, 5000] {
		Typed := _LPTT_Repeat("b ", Count) . "je"
		Prediction := LLM_Parser_ProcessPrediction(Typed, "je", "TAIL_CORRECTED: je`nNEXT_WORDS: fin", 1, 15)
		AssertTrue(Prediction is Map, "a context of " . Count . " words is answered")
		AssertEqual(" fin", Prediction["to_type"])
	}
	Span := _LPTT_Repeat("b ", 2100) . "x"
	AssertFalse(LLM_Parser_ProcessPrediction(Span, Span, "REWRITE: b", 1, 15) is Map,
		"a rewritten span too long to compare is refused whole")
}
Test("LLM parser text: a long context is answered as a short one", _LPTT_LongContext)

; The shipped policy: 4096 bytes for each text, 512 by 512 cells for the grid.
_LPTT_ShippedPolicy() {
	for Row in [["a", 4096, "", 0, true], ["a", 4097, "", 0, false], ["é", 2048, "", 0, true], ["é", 2049, "", 0, false],
			["a", 511, "b", 511, true], ["a", 512, "b", 511, false], ["a", 511, "b", 512, false], ["a", 63, "b", 4095, true],
			["a", 64, "b", 4095, false], ["a", 4095, "b", 63, true], ["a", 4095, "b", 64, false]]
		AssertEqual(Row[5], _LLM_Parser_DiffWithinLimits(_LPTT_Repeat(Row[1], Row[2]), _LPTT_Repeat(Row[3], Row[4])),
			Row[2] . " x " . Row[1] . " against " . Row[4])
}
Test("LLM parser limits: both texts and their grid are bounded, the bound included", _LPTT_ShippedPolicy)
