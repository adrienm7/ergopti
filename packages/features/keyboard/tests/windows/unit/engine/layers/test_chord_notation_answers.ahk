; packages/features/keyboard/tests/windows/unit/engine/layers/test_chord_notation_answers.ahk

; ==============================================================================
; MODULE: Chord Notation and Tray Hint Tests
; DESCRIPTION:
; Every spelling of a chord a user or a configuration file may write reads as one
; canonical label, and each one that is no chord says why. Then the slot whose
; chord the tray shows beside an action.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Chords =======
; =========================
; =========================

; An answer of the chord module as text.
_CNA_Text(Answer) {
	if !Answer["ok"]
		return "refused: " . Answer["err"]
	if Answer.Has("label")
		return Answer["label"]
	Out := ""
	for Name in Answer["mods"]
		Out .= Name . " "
	return Out . Answer["key"]
}

_CNA_EverySpellingIsOneChord() {
	Rows := [["s", "S"], ["ctrl+shift+s", "Ctrl+Shift+S"], ["Shift + CTRL + S", "Ctrl+Shift+S"], ["alt+up", "Alt+Up"],
		["ctrl+ctrl+F5", "Ctrl+F5"], ["cmd+SPACE", "Cmd+Space"], ["command+a", "Cmd+A"], ["meta+a", "Cmd+A"],
		["super+a", "Cmd+A"], ["win+a", "Cmd+A"], ["windows+a", "Cmd+A"], ["ctrl+a", "Ctrl+A"], ["control+a", "Ctrl+A"],
		["alt+a", "Alt+A"], ["opt+a", "Alt+A"], ["option+a", "Alt+A"], ["shift+a", "Shift+A"], ["fn+a", "Fn+A"], ["func+a", "Fn+A"],
		["fn+shift+alt+ctrl+cmd+a", "Cmd+Ctrl+Alt+Shift+Fn+A"]]
	for Row in Rows {
		AssertEqual(Row[2], ChordCanonicalize(Row[1]), Row[1])
		AssertTrue(ChordEquals(Row[1], Row[2]), Row[1] . " is the same chord")
	}
	AssertEqual("cmd ctrl alt shift fn A", _CNA_Text(ChordParse("fn+shift+opt+control+win+a")), "parsed in the canonical order")
	AssertEqual("space", ChordParse("Ctrl+Space")["key"], "a named key is kept in lower case")
	AssertEqual("S", ChordParse("ctrl+s")["key"], "a character in upper case")
	AssertEqual("Ctrl+Shift+Up", _CNA_Text(ChordFormat(["SHIFT", "control"], "UP")))
	AssertFalse(ChordEquals("ctrl+a", "ctrl+b"), "another key is another chord")
	AssertFalse(ChordEquals("ctrl+a", "alt+a"), "another modifier too")
	AssertTrue(ChordEquals("mutated", "Mutated"), "a key is compared by its name")
}
Test("chord notation: every accepted spelling is one canonical chord", _CNA_EverySpellingIsOneChord)

_CNA_EveryNonsenseIsNamed() {
	Empty := "refused: a chord must be a non-empty string", Token := "refused: a chord cannot contain an empty token"
	for Row in [["", Empty], [5, Empty], [[], Empty], ["ctrl+", Token], ["+", Token], ["ctrl+ +a", Token],
		["hyper+a", "refused: unknown modifier: hyper"], ["ctrl+Shift", "refused: a chord must end in a key, not the modifier Shift"]] {
		AssertEqual(Row[2], _CNA_Text(ChordParse(Row[1])), "row " . A_Index)
		AssertEqual("", ChordCanonicalize(Row[1]), "row " . A_Index . " has no label")
		AssertFalse(ChordEquals(Row[1], Row[1]), "row " . A_Index . " is not even equal to itself")
	}
	AssertFalse(ChordEquals("a", ""), "nor to a chord")
	AssertFalse(ChordEquals("", "a"))
	NoKey := "refused: a chord must name a key", NoList := "refused: modifiers must be an array"
	for Row in [[[], "", NoKey], [[], 5, NoKey], ["ctrl", "a", NoList], [["ctrl", 5], "a", "refused: modifier names must be strings"],
		[["Hyper"], "a", "refused: unknown modifier: Hyper"]]
		AssertEqual(Row[3], _CNA_Text(ChordFormat(Row[1], Row[2])), "format row " . A_Index)
}
Test("chord notation: each thing that is no chord says why", _CNA_EveryNonsenseIsNamed)





; ================================
; ================================
; ======= 2/ The tray hint =======
; ================================
; ================================

_CNA_HintSlot() {
	Slots := ["one", "two", "three"], Held := Map("two", "reload", "three", "reload", "one", "none")
	AssertEqual("two", ScriptChordHintSlot(Slots, Held, true, "reload"), "the first slot of the catalogue that holds the action")
	AssertEqual("", ScriptChordHintSlot(Slots, Held, false, "reload"), "no chord runs while they are off")
	AssertEqual("", ScriptChordHintSlot(Slots, Map(), true, "quit"), "nor when no slot holds the action")
	Missing := "TypeError at ScriptChordHintSlot: script chord hint: the slots and their assignments are required, "
	for Pair in [["one", Held], [Slots, "one"], ["one", "one"]]
		AssertEqual(Missing, _CNA_Refusal(Pair[1], Pair[2], "reload"), "pair " . A_Index)
	for Action in [5, "", "none"]
		AssertEqual("ValueError at ScriptChordHintSlot: script chord hint: the hint needs an action id, " . Action,
			_CNA_Refusal(Slots, Held, Action), "action " . A_Index)
}
_CNA_Refusal(Slots, Held, Action) {
	try
		return ScriptChordHintSlot(Slots, Held, true, Action)
	catch Error as Err
		return Type(Err) . " at " . Err.What . ": " . Err.Message . ", " . Err.Extra
}
Test("tray hint: the first slot that runs the action, and a wrong question is refused", _CNA_HintSlot)
