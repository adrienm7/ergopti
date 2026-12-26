; tests/unit/metrics/engine/walker/test_typing_chain.ahk

; ==============================================================================
; MODULE: Typing Walker Sequence Tests
; DESCRIPTION:
; The n-grams, the words and the shortcuts one stream of keystrokes makes: what
; continues a sequence, what breaks it, and what a correction flags as an error.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk





; ============================
; ============================
; ======= 1/ Sequences =======
; ============================
; ============================

_WTS_Families() {
	Events := []
	for Character in StrSplit("abcdefgh")
		Events.Push([Character, A_Index])
	_WKB_Type(Events)
	AssertEqual("a 1/1/1/0, b 1/2/1/0, c 1/3/1/0, d 1/4/1/0, e 1/5/1/0, f 1/6/1/0, g 1/7/1/0, h 1/8/1/0", _WKB_Grams("chars"))
	AssertEqual("ab 1/2/1/0, bc 1/3/1/0, cd 1/4/1/0, de 1/5/1/0, ef 1/6/1/0, fg 1/7/1/0, gh 1/8/1/0", _WKB_Grams("bigrams"))
	AssertEqual("abc 1/3/1/0, bcd 1/4/1/0, cde 1/5/1/0, def 1/6/1/0, efg 1/7/1/0, fgh 1/8/1/0", _WKB_Grams("trigrams"))
	AssertEqual("abcd 1/4/1/0, bcde 1/5/1/0, cdef 1/6/1/0, defg 1/7/1/0, efgh 1/8/1/0", _WKB_Grams("quadgrams"))
	AssertEqual("abcde 1/5/1/0, bcdef 1/6/1/0, cdefg 1/7/1/0, defgh 1/8/1/0", _WKB_Grams("pentagrams"))
	AssertEqual("abcdef 1/6/1/0, bcdefg 1/7/1/0, cdefgh 1/8/1/0", _WKB_Grams("hexagrams"))
	AssertEqual("abcdefg 1/7/1/0, bcdefgh 1/8/1/0", _WKB_Grams("heptagrams"))
	AssertEqual("", _WKB_Grams("words"), "an open word is not counted yet")
	Context := KLW_GetAppCtx(_WKB_APP)
	AssertEqual("h g f e d c", Context["p1"] . " " . Context["p2"] . " " . Context["p3"] . " " . Context["p4"] . " "
		. Context["p5"] . " " . Context["p6"])
	AssertEqual("8 a", Context["hist"].Length . " " . Context["hist"][1]["c"])
}
Test("Keystats walker: every sequence of one to seven keys counts once (walker-ngram-families)", _WKB_Run.Bind(_WTS_Families))

_WTS_ErasedFamilies() {
	_WKB_Type(_WKB_Keys("abcdefgh"))
	KLW_ResetBatch()
	_WKB_Type([["[BS]", 70]])
	AssertEqual("[BS] 1/70/1/0, h 0/0/0/1", _WKB_Grams("chars"))
	AssertEqual("gh 0/0/0/1, h[BS] 1/70/1/0", _WKB_Grams("bigrams"))
	AssertEqual("fgh 0/0/0/1, gh[BS] 1/70/1/0", _WKB_Grams("trigrams"))
	AssertEqual("efgh 0/0/0/1|defgh 0/0/0/1|cdefgh 0/0/0/1|bcdefgh 0/0/0/1", _WKB_Grams("quadgrams") . "|"
		. _WKB_Grams("pentagrams") . "|" . _WKB_Grams("hexagrams") . "|" . _WKB_Grams("heptagrams"))
	Context := KLW_GetAppCtx(_WKB_APP)
	AssertEqual("[BS] h g f e d", Context["p1"] . " " . Context["p2"] . " " . Context["p3"] . " " . Context["p4"] . " "
		. Context["p5"] . " " . Context["p6"], "the correction takes its place in the sequence")
	AssertEqual("{bg:h[BS] c:[BS] tg:gh[BS]}", _WKB_Text(Context["hist"][8]))
	KLW_ResetBatch()
	_WKB_Type([["[BS]", 70]])
	AssertEqual("[BS] 1/70/1/0|[BS][BS] 1/70/1/0|h[BS][BS] 1/70/1/0", _WKB_Grams("chars") . "|" . _WKB_Grams("bigrams")
		. "|" . _WKB_Grams("trigrams"), "erasing a correction flags nothing")
}
Test("Keystats walker: a Backspace flags every sequence its key ended (walker-erased-families)", _WKB_Run.Bind(_WTS_ErasedFamilies))

_WTS_ErasedSources() {
	_WKB_Type([["a", 10], ["b", 10], ["[BS]", 20, Map("s", 1, "st", "hotstring")]])
	AssertEqual("[BS] 1/0/0/0 {hotstring:1}, a 1/10/1/0, b 1/10/1/1 {hotstring:1}", _WKB_Grams("chars"),
		"an expansion erasing its trigger is named as the source")
	AssertEqual("ab 1/10/1/1 {hotstring:1}, b[BS] 1/0/0/0 {hotstring:1}", _WKB_Grams("bigrams"))
	AssertEqual("ab[BS] 1/0/0/0 {hotstring:1}", _WKB_Grams("trigrams"))
	KLW_ResetBatch(), KLW.ctx := Map()
	_WKB_Type([["[BS]", 20], ["x", 20]])
	AssertEqual("[BS] 1/20/1/0, x 1/20/1/0|[BS]x 1/20/1/0|", _WKB_Grams("chars") . "|" . _WKB_Grams("bigrams") . "|" . _WKB_Grams("trigrams"),
		"a Backspace with nothing before it flags nothing")
}
Test("Keystats walker: an erased key names who erased it (walker-erased-sources)", _WKB_Run.Bind(_WTS_ErasedSources))

; A context saved by an earlier version may hold more entries, or partial ones.
_WTS_RestoredHistory() {
	Context := KLW_GetAppCtx(_WKB_APP)
	loop 10
		Context["hist"].Push(Map("c", "k" . A_Index))
	_WKB_Type([["a", 10]])
	AssertEqual("10 k2", Context["hist"].Length . " " . Context["hist"][1]["c"], "a longer history stops growing")
	_WKB_Type([["[BS]", 10]])
	AssertEqual("9 k3", Context["hist"].Length . " " . Context["hist"][1]["c"])
	KLW_ResetBatch()
	Context["hist"] := [Map("c", "", "bg", "", "tg", "", "qg", "", "pg", "", "hx", "", "hp", "")]
	_WKB_Type([["[BS]", 10]])
	Context["hist"] := [Map()]
	_WKB_Type([["[BS]", 10]])
	Errors := ""
	for Family, Table in KLW.batch["ngram"]
		for , Row in Table
			Errors .= Row["e"] ? Family . " " : ""
	AssertEqual("", Errors, "a sequence that was never recorded is not flagged")
	Context["hist"] := [Map("bg", "xy")]
	KLW_ResetBatch()
	_WKB_Type([["[BS]", 10]])
	AssertContains(_WKB_Grams("bigrams"), "xy 0/0/0/1")
}
Test("Keystats walker: a restored history is bounded and read as it is (walker-restored-history)", _WKB_Run.Bind(_WTS_RestoredHistory))

_WTS_PauseBreaks() {
	_WKB_Type([["a", 100], ["b", 4999]])
	AssertEqual("ab 1/4999/1/0", _WKB_Grams("bigrams"), "a wait below the limit continues the sequence")
	_WKB_Type([["c", 5000], ["d", 10]])
	AssertEqual("a 1/100/1/0, b 1/4999/1/0, c 1/0/0/0, d 1/10/1/0", _WKB_Grams("chars"), "the wait itself is no typing time")
	AssertEqual("ab 1/4999/1/0, cd 1/10/1/0|", _WKB_Grams("bigrams") . "|" . _WKB_Grams("trigrams"))
	AssertEqual("ab 1/0/0/0", _WKB_Grams("words"), "the wait ends the word")
	Context := KLW_GetAppCtx(_WKB_APP)
	AssertEqual("cd 0  2", Context["cur_word"] . " " . Context["word_err"] . " " . Context["prev_word"] . " " . Context["hist"].Length)
	_WKB_Type([["[BS]", 6000]])
	AssertContains(_WKB_Grams("chars"), "d 1/10/1/0", "a Backspace after the wait erases nothing recorded")
	AssertContains(_WKB_Grams("chars"), "[BS] 1/6000/1/0")
	AssertEqual("ab 1/4999/1/0, cd 1/10/1/0", _WKB_Grams("bigrams"))
}
Test("Keystats walker: a long wait breaks the sequence (walker-pause-breaks)", _WKB_Run.Bind(_WTS_PauseBreaks))

_WTS_PauseDepth() {
	_WKB_Type(_WKB_Keys("abcdefg"))
	KLW_ResetBatch()
	Events := _WKB_Keys("tuvwxyz")
	Events[1][2] := 5000
	_WKB_Type(Events)
	AssertEqual("tu|tuv|tuvw|tuvwx|tuvwxy|tuvwxyz", SubStr(_WKB_Grams("bigrams"), 1, 2) . "|" . SubStr(_WKB_Grams("trigrams"), 1, 3)
		. "|" . SubStr(_WKB_Grams("quadgrams"), 1, 4) . "|" . SubStr(_WKB_Grams("pentagrams"), 1, 5)
		. "|" . SubStr(_WKB_Grams("hexagrams"), 1, 6) . "|" . SubStr(_WKB_Grams("heptagrams"), 1, 7))
	Counts := ""
	for Family in ["bigrams", "trigrams", "quadgrams", "pentagrams", "hexagrams", "heptagrams"]
		Counts .= KLW.batch["ngram"]["ngram_" . Family].Count . " "
	AssertEqual("6 5 4 3 2 1 ", Counts, "no sequence reaches across the wait")
}
Test("Keystats walker: no sequence of any length crosses a long wait (walker-pause-depth)", _WKB_Run.Bind(_WTS_PauseDepth))

_WTS_GeneratedDelay() {
	_WKB_Type([["a", 100], ["b", 9000, Map("s", 1, "st", "llm")], ["c", 100]])
	AssertEqual("ab 1/0/0/0 {llm:1}, bc 1/100/1/0|abc 1/100/1/0", _WKB_Grams("bigrams") . "|" . _WKB_Grams("trigrams"),
		"a slow prediction does not cut the text it completes")
	AssertEqual("abc", KLW_GetAppCtx(_WKB_APP)["cur_word"])
}
Test("Keystats walker: a slow generated text continues the sequence (walker-generated-delay)", _WKB_Run.Bind(_WTS_GeneratedDelay))





; ========================
; ========================
; ======= 2/ Words =======
; ========================
; ========================

_WTS_Words() {
	_WKB_Type(_WKB_Keys("one two  two"))
	AssertEqual("one 1/0/0/0, two 1/0/0/0", _WKB_Grams("words"), "a second space ends no second word")
	AssertEqual("one two 1/0/0/0", _WKB_Grams("word_bigrams"))
	_WKB_Type(_WKB_Keys("."))
	AssertEqual("one 1/0/0/0, two 2/0/0/0", _WKB_Grams("words"), "a word may cross two entries")
	AssertEqual("one two 1/0/0/0, two two 1/0/0/0", _WKB_Grams("word_bigrams"))
	Context := KLW_GetAppCtx(_WKB_APP)
	AssertEqual("two  0", Context["prev_word"] . " " . Context["cur_word"] . " " . Context["word_err"])
	_WKB_Type([["n", 5000], [" ", 10]])
	AssertEqual("one two 1/0/0/0, two two 1/0/0/0", _WKB_Grams("word_bigrams"), "a long wait separates two words for good")
	_WKB_Type([["m", 10], ["x", 5000]])
	AssertEqual("n m 1/0/0/0, one two 1/0/0/0, two two 1/0/0/0", _WKB_Grams("word_bigrams"), "the word a wait ends follows its neighbor")
	AssertEqual("m 1/0/0/0, n 1/0/0/0, one 1/0/0/0, two 2/0/0/0", _WKB_Grams("words"))
}
Test("Keystats walker: words and word pairs count once (walker-words)", _WKB_Run.Bind(_WTS_Words))

_WTS_CorrectedWords() {
	_WKB_Type([["a", 10], ["b", 10], ["[BS]", 10], ["c", 10], [" ", 10], ["d", 10], [" ", 10]])
	AssertEqual("ac 0/0/0/1, d 1/0/0/0", _WKB_Grams("words"), "a corrected word is an error, the next one is not")
	AssertEqual("ac d 1/0/0/0", _WKB_Grams("word_bigrams"))
	_WKB_Type([["e", 10], ["f", 10], ["[BS]", 10], [" ", 10]])
	AssertEqual("ac d 1/0/0/0, d e 0/0/0/1", _WKB_Grams("word_bigrams"))
	_WKB_Type([["g", 10], ["h", 10], ["[BS]", 10], ["x", 5000], [" ", 10]])
	AssertEqual("ac 0/0/0/1, d 1/0/0/0, e 0/0/0/1, g 0/0/0/1, x 1/0/0/0", _WKB_Grams("words"), "a wait forgets the correction")
	AssertEqual("ac d 1/0/0/0, d e 0/0/0/1, e g 0/0/0/1", _WKB_Grams("word_bigrams"))
}
Test("Keystats walker: a corrected word counts as an error (walker-corrected-words)", _WKB_Run.Bind(_WTS_CorrectedWords))

_WTS_Separators() {
	for Character in [" ", "`t", "`n", "`r", Chr(0xA0), Chr(0x202F), ".", ",", "!", "?", ";", ":", '"', "'", "(", ")", "%",
		"{", "}", "[", "]", "<", ">", "=", "+", "*", "/", "\", "|", "-", "[ENTER]"] {
		KLW_ResetBatch(), KLW.ctx := Map()
		_WKB_Type([["a", 10], [Character, 10], ["b", 10]])
		AssertEqual("a 1/0/0/0 b", _WKB_Grams("words") . " " . KLW_GetAppCtx(_WKB_APP)["cur_word"], "<" . Character . "> ends a word")
	}
	for Character in ["_", "@", "#", "&", "~", "^", "$", "é", "0", Chr(0x2019), Chr(0x1F600)] {
		KLW_ResetBatch(), KLW.ctx := Map()
		_WKB_Type([["a", 10], [Character, 10], ["b", 10]])
		AssertEqual(" a" . Character . "b", _WKB_Grams("words") . " " . KLW_GetAppCtx(_WKB_APP)["cur_word"], "<" . Character . "> stays in the word")
	}
}
Test("Keystats walker: only a space or a punctuation mark ends a word (walker-word-separators)", _WKB_Run.Bind(_WTS_Separators))





; ============================
; ============================
; ======= 3/ Shortcuts =======
; ============================
; ============================

_WTS_Shortcuts(Table) {
	Text := ""
	for , Row in KLW.batch["sc_ngram"][Table]
		Text .= (A_Index > 1 ? "|" : "") . Row["date"] . " " . Row["app"] . " " . Row["token"] . " " . Row["count"]
	return Text
}

_WTS_TypedShortcuts() {
	Press(Name) => ["", 10, Map("sc", Name)]
	_WKB_Type([["a", 10], Press("Ctrl+C"), Press("Ctrl+V"), Press("Ctrl+V"), ["b", 10]])
	_WKB_Type([Press("Ctrl+V")])
	AssertEqual("2026-03-04 editor.exe Ctrl+C 1|2026-03-04 editor.exe Ctrl+V 3", _WTS_Shortcuts("ngram_shortcuts"))
	AssertEqual("2026-03-04 editor.exe Ctrl+C→Ctrl+V 1|2026-03-04 editor.exe Ctrl+V→Ctrl+V 2", _WTS_Shortcuts("ngram_shortcut_bigrams"))
	AssertEqual("ab 1/10/1/0 2", _WKB_Grams("bigrams") . " " . _WKB_Pick("app_day", "chars"), "a shortcut is not typed text")
	_WKB_Type([["c", 5000], Press("Ctrl+Z")])
	AssertEqual(2, KLW.batch["sc_ngram"]["ngram_shortcut_bigrams"].Count, "a long wait separates two shortcuts")
	AssertEqual("Ctrl+Z", KLW_GetAppCtx(_WKB_APP)["prev_sc"])
}
Test("Keystats walker: a shortcut in the text counts apart from it (walker-typed-shortcuts)", _WKB_Run.Bind(_WTS_TypedShortcuts))

_WTS_ShortcutEvents() {
	Before := _WKB_Text(KLW.batch)
	for Refused in ["text", Map("app", _WKB_APP), Map("app", _WKB_APP, "key", ""), Map("app", _WKB_APP, "key", 5)]
		AssertEqual(0, KLW_WalkShortcut(Refused), "an event without a shortcut is refused")
	AssertEqual(Before . " 0", _WKB_Text(KLW.batch) . " " . KLW.ctx.Count)
	ShortcutEvent(App, Key, Stamp := "2026-03-04 23:59:59") => Map("app", App, "key", Key, "timestamp", Stamp)
	for Event in [ShortcutEvent(_WKB_APP, "Alt+Tab"), ShortcutEvent(_WKB_APP, "Ctrl+C"), ShortcutEvent(_WKB_APP, "Alt+Tab"), ShortcutEvent(_WKB_APP, "Ctrl+C"),
		ShortcutEvent("z.exe", "Ctrl+C"), ShortcutEvent(_WKB_APP, "Ctrl+C", "2026-03-05 00:00:01")]
		AssertEqual(1, KLW_WalkShortcut(Event))
	AssertEqual("2026-03-04 editor.exe Alt+Tab 2|2026-03-04 editor.exe Ctrl+C 2|2026-03-04 z.exe Ctrl+C 1|2026-03-05 editor.exe Ctrl+C 1",
		_WTS_Shortcuts("ngram_shortcuts"))
	AssertEqual("2026-03-04 editor.exe Alt+Tab→Ctrl+C 2|2026-03-04 editor.exe Ctrl+C→Alt+Tab 1|2026-03-05 editor.exe Ctrl+C→Ctrl+C 1",
		_WTS_Shortcuts("ngram_shortcut_bigrams"), "a pair belongs to one app")
	KLW_ResetBatch()
	Today := KL_Today()
	KLW_WalkShortcut(Map("key", "F5"))
	Row := _WTS_Shortcuts("ngram_shortcuts")
	AssertTrue(Row == Today . " Unknown F5 1" || Row == KL_Today() . " Unknown F5 1", "without app or time it is today's and Unknown's: " . Row)
}
Test("Keystats walker: a shortcut event counts once, with the pair it ends (walker-shortcut-events)", _WKB_Run.Bind(_WTS_ShortcutEvents))
