; tests/unit/shortcuts/engine/test_text_target_rules.ahk

; ==============================================================================
; MODULE: Text Targets — Folding and Choice Rules
; DESCRIPTION:
; What shortcuts/engine/text_target.ahk answers at the edges the shared corpus
; does not reach: every separator, the ASCII bounds, surrogate pairs, the run
; lengths tried, the choice between equal hits and the refused targets.
; ==============================================================================

#Requires AutoHotkey v2.0

; One recognized word; the box is derived from its column so boxes differ.
_TXTR_Word(Text, X, Line := 1, Y := 20, Height := 10) {
	return Map("text", Text, "x", X, "y", Y, "width", 7, "height", Height, "line", Line)
}

_TXTR_Target(Variants, MaxDistance := 0, Id := "allow") {
	return Map("id", Id, "variants", Variants, "max_distance", MaxDistance)
}

_TXTR_Separators() {
	for Code in [0xA0, 0x202F, 0x2009, 0x2026, 0xAB, 0xBB, 0x2018, 0x2019, 0x201C, 0x201D,
		0x2013, 0x2014, 0x200B, 0x200C, 0x200D, 0xFEFF]
		AssertEqual("x y", TextTargetNormalize("x" . Chr(Code) . "y"), Format("U+{:04X} reads as a space", Code))
}
Test("text target rules: every typographic separator reads as one space", _TXTR_Separators)

_TXTR_Ascii() {
	AssertEqual("az az 09", TextTargetNormalize("az AZ 09"), "the bounds of each range are kept or lowered")
	AssertEqual("q r", TextTargetNormalize("q/r"), "the character before 0")
	AssertEqual("q r", TextTargetNormalize("q:r"), "the character after 9")
	AssertEqual("q r", TextTargetNormalize("q@r"), "the character before A")
	AssertEqual("q r", TextTargetNormalize("q[r"), "the character after Z")
	AssertEqual("q r", TextTargetNormalize("q``r"), "the character before a")
	AssertEqual("q r", TextTargetNormalize("q{r"), "the character after z")
	; U+0080 is the first code outside ASCII: it is folded or kept, never a space.
	AssertEqual("q" . Chr(0x80) . "r", TextTargetNormalize("q" . Chr(0x80) . "r"))
	AssertEqual("", TextTargetNormalize(""), "an empty caption stays empty")
	AssertEqual("", TextTargetNormalize(" ?! "))
}
Test("text target rules: ASCII letters and digits are kept, the rest separates", _TXTR_Ascii)

_TXTR_Refused() {
	Caught := 0
	try TextTargetNormalize(5)
	catch TypeError as Err
		Caught := Err
	AssertTrue(IsObject(Caught), "a number is not a caption")
	AssertContains(Caught.Message, "string")
}
Test("text target rules: a caption that is no string is refused", _TXTR_Refused)

_TXTR_Characters() {
	Pairs := TextTargetCharacters(Chr(0x1F600) . "ab")
	AssertEqual(3, Pairs.Length, "a surrogate pair is one character")
	AssertEqual(Chr(0x1F600), Pairs[1])
	AssertEqual("a", Pairs[2])
	AssertEqual("b", Pairs[3])
	AssertEqual(2, TextTargetCharacters(Chr(0xFFFF) . "a").Length, "the last single-unit code stands alone")
	First := TextTargetCharacters(Chr(0x10000) . "a")
	AssertEqual(2, First.Length, "the first code needing a pair")
	AssertEqual(Chr(0x10000), First[1])
	AssertEqual(3, TextTargetDistance("", "abc"), "from nothing, every character is inserted")
	AssertEqual(3, TextTargetDistance("abc", ""))
	AssertEqual(1, TextTargetDistance("abc", "abd"))
}
Test("text target rules: characters are code points, the distance counts them", _TXTR_Characters)

; The table is read from the shared data once: a second lookup needs no file.
_TXTR_FoldReadOnce() {
	global _SharedDir
	First := TextTargetFold()
	AssertEqual("e", First[Chr(0xE9)], "the shared table folds é")
	Saved := _SharedDir
	try {
		_SharedDir := A_Temp . "\txtr_no_shared_tree"
		Again := TextTargetFold()
	} finally _SharedDir := Saved
	AssertTrue(First == Again, "the same table answers without reading again")
}
Test("text target rules: the folding table is read once", _TXTR_FoldReadOnce)

_TXTR_NoHit() {
	Words := [_TXTR_Word("Annuler", 0)]
	AssertEqual("", TextTargetFind(Words, _TXTR_Target(["Autoriser"])), "no hit answers an empty string")
	AssertEqual("", TextTargetFind(Words, _TXTR_Target(["?", ""], 99)), "a variant without words matches nothing")
	AssertEqual("", TextTargetFind([], _TXTR_Target(["Annuler"])))
}
Test("text target rules: no hit and a wordless variant answer an empty string", _TXTR_NoHit)

_TXTR_Box() {
	Words := [_TXTR_Word("Autoriser", 3, 1, 25, 10), _TXTR_Word("une", 40, 1, 22, 9),
		_TXTR_Word("fois", 60, 1, 27, 11)]
	Hit := TextTargetFind(Words, _TXTR_Target(["Autoriser une fois"], 0, "once"))
	AssertEqual("once", Hit["id"])
	AssertEqual("autoriser une fois", Hit["text"], "the hit carries the words as compared")
	AssertEqual("Autoriser une fois", Hit["variant"])
	AssertEqual(3, Hit["x"])
	AssertEqual(22, Hit["y"])
	AssertEqual(64, Hit["width"], "from the first left edge to the last right edge")
	AssertEqual(16, Hit["height"], "from the highest top to the lowest bottom")
	AssertEqual(0, Hit["distance"])
	One := TextTargetFind([_TXTR_Word("Refuser", 5, 1, 30, 12), _TXTR_Word("Autoriser", 50, 1, 31, 13)],
		_TXTR_Target(["Autoriser"]))
	AssertEqual("autoriser", One["text"], "one word of a longer line, not only its first")
	AssertEqual(50, One["x"])
	AssertEqual(31, One["y"])
	AssertEqual(7, One["width"])
	AssertEqual(13, One["height"])
}
Test("text target rules: the hit's box covers exactly the matched words", _TXTR_Box)

_TXTR_Punctuation() {
	Words := [_TXTR_Word("Autoriser", 0), _TXTR_Word("…", 20), _TXTR_Word("tout", 40)]
	Hit := TextTargetFind(Words, _TXTR_Target(["Autoriser tout"]))
	AssertTrue(IsObject(Hit), "a word made of punctuation only does not split a caption")
	AssertEqual("autoriser tout", Hit["text"])
	AssertEqual(47, Hit["width"])
}
Test("text target rules: a punctuation word does not split a caption", _TXTR_Punctuation)

; Runs of k - 1 to k + 1 words are tried, never wider nor narrower.
_TXTR_RunLengths() {
	Three := [_TXTR_Word("x", 0), _TXTR_Word("x", 10), _TXTR_Word("x", 20)]
	Hit := TextTargetFind(Three, _TXTR_Target(["xxxxxxxxxx"], 20))
	AssertEqual("x x", Hit["text"], "a one-word caption is sought in runs of one or two words")
	Two := [_TXTR_Word("a", 0), _TXTR_Word("b", 10)]
	AssertEqual("", TextTargetFind(Two, _TXTR_Target(["a b c d"], 20)),
		"a four-word caption is not sought in two words")
	AssertEqual("a b", TextTargetFind(Two, _TXTR_Target(["a b c"], 2))["text"], "one word missing is allowed")
}
Test("text target rules: a caption is sought in runs one word shorter to one longer", _TXTR_RunLengths)

_TXTR_Choice() {
	; Same distance: the run with the caption's own word count wins, read later.
	Words := [_TXTR_Word("abxcd", 0, 1), _TXTR_Word("ab", 100, 2), _TXTR_Word("cx", 120, 2)]
	Hit := TextTargetFind(Words, _TXTR_Target(["ab cd"], 1))
	AssertEqual("ab cx", Hit["text"], "the closer word count wins between equal distances")
	AssertEqual(100, Hit["x"])
	; The same run length and distance: reading order, first kept.
	Twice := [_TXTR_Word("ok", 11, 1), _TXTR_Word("ok", 99, 2)]
	AssertEqual(11, TextTargetFind(Twice, _TXTR_Target(["ok"]))["x"], "the first in reading order")
	; Two variants naming the same word: the first variant keeps it.
	AssertEqual("OK", TextTargetFind([_TXTR_Word("ok", 0)], _TXTR_Target(["OK", "ok"]))["variant"])
	; A later variant matching an earlier word wins over an earlier variant's later word.
	Pair := [_TXTR_Word("yes", 5, 1), _TXTR_Word("oui", 80, 2)]
	Hit := TextTargetFind(Pair, _TXTR_Target(["oui", "yes"]))
	AssertEqual(5, Hit["x"], "reading order decides, not the order of the variants")
	AssertEqual("yes", Hit["variant"])
	; A smaller distance beats a better word count and an earlier position.
	Near := [_TXTR_Word("allox", 0, 1), _TXTR_Word("allow", 50, 2)]
	AssertEqual(50, TextTargetFind(Near, _TXTR_Target(["allow"], 1))["x"], "the closest text wins")
}
Test("text target rules: equal hits are ranked by word count, then reading order", _TXTR_Choice)

_TXTR_MaxDistance() {
	for Bad in [-1, 1.5] {
		Caught := 0
		try TextTargetFind([], _TXTR_Target(["ok"], Bad))
		catch ValueError as Err
			Caught := Err
		AssertTrue(IsObject(Caught), "max_distance " . Bad . " is refused")
		AssertContains(Caught.Message, "max_distance")
	}
}
Test("text target rules: a max_distance that is no whole count is refused", _TXTR_MaxDistance)

_TXTR_FindAll() {
	Words := [_TXTR_Word("Refuser", 0, 1), _TXTR_Word("Autoriser", 50, 1)]
	Hits := TextTargetFindAll(Words, [_TXTR_Target(["Autoriser"], 0, "allow"),
		_TXTR_Target(["Fermer"], 0, "close"), _TXTR_Target(["Refuser"], 0, "deny")])
	AssertEqual(2, Hits.Length, "one hit per target found, none for the absent caption")
	AssertEqual("allow", Hits[1]["id"], "in the order of the targets, not of the words")
	AssertEqual(50, Hits[1]["x"])
	AssertEqual("deny", Hits[2]["id"])
	AssertEqual(0, TextTargetFindAll(Words, []).Length)
}
Test("text target rules: find-all returns every found target in target order", _TXTR_FindAll)
