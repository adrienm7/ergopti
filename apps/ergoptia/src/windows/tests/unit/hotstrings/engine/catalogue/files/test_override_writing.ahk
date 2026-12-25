; tests/unit/hotstrings/engine/catalogue/files/test_override_writing.ahk

; ==============================================================================
; MODULE: The Text of the Override File
; DESCRIPTION:
; The exact text a save writes: its heading, its categories and sections in
; alphabetical order, each setting on its line, and nothing for what the user
; did not choose.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Lines =======
; ========================
; ========================

_OWT_Delays() {
	for Row in [[0, "0.000"], [1, "1.000"], [0.0001, "0.001"], [0.0014, "0.001"], [0.0016, "0.002"], [4294967, "4294967.000"]]
		AssertExact(Row[2], HotstringsSerialiseDelay(Row[1]))
	for Wrong in [-1, "1", 4294968]
		AssertExact("ValueError: Hotstring delay must fit the elapsed-tick domain.", _EXP_Answer(HotstringsSerialiseDelay.Bind(Wrong)))
	for Row in [[0, "0.000"], [-1.5, "-1.500"], [0.25, "0.250"], [0.0001, "0.000"], [-4294967, "-4294967.000"]]
		AssertExact(Row[2], HotstringsSerialiseDelayOffset(Row[1]))
	for Wrong in [-4294968, 4294968]
		AssertExact("ValueError: Hotstring delay offset must fit the elapsed-tick domain.", _EXP_Answer(HotstringsSerialiseDelayOffset.Bind(Wrong)))
	Of(Delay, Kept := "", Pending := "", Older := "") => { Delay: Delay, StoredOffset: Kept, PendingOffset: Pending, LegacyDelay: Older }
	for Row in [[Of(""), ""], [Of(0, 1, 2, 3), "delay_unlimited = true`n"], [Of(2, 0.5, 1, 3), "delay_offset = 0.500`n"], [Of(2, 0), "delay_offset = 0.000`n"], [Of(2), "delay_offset = 1.250`n"],
		[{ Delay: 0.5 }, "delay_offset = -0.250`n"], [Of("", 9, 0.25, 3), "delay_offset = 0.250`n"], [Of("", "", 0), "delay_offset = 0.000`n"], [Of("", "", "", 3), "delay = 3.000`n"],
		[Of("", "", "", 0), "delay = 0.000`n"], [{ Delay: "" }, ""]]
		AssertExact(Row[2], _HotstringsDelayLine(Row[1], 0.75), "record " . A_Index)
}
Test("override text: a delay is a distance, a flag or an older whole delay (override-writing)", _OWT_Delays)

_OWT_Order() {
	for Row in [["", ""], ["a", "a"], ["b a", "a b"], ["c b a", "a b c"], ["a c b d", "a b c d"], ["b b a", "a b b"], ["d a b c", "a b c d"]] {
		Names := Row[1] == "" ? [] : StrSplit(Row[1], " ")
		_SortStringsInPlace(Names)
		AssertExact(Row[2], _HUI_Join(Names, " "))
	}
	Same := ["B", "b", "a"]
	_SortStringsInPlace(Same)
	AssertExact("a B b", _HUI_Join(Same, " "), "equal names keep their order")
}
Test("override text: names are put in alphabetical order (override-writing)", _OWT_Order)





; =============================
; =============================
; ======= 2/ Whole file =======
; =============================
; =============================

; The settings of a file read from Text, given to a save as they are.
_OWT_File() {
	Q := Chr(34)
	Heading := "# Hotstrings — overrides utilisateur`n# Édité depuis la fenêtre « Délais & couleurs hotstrings ».`n"
		. "# Ne pas mélanger les sections : chaque [category] et [category.section]`n# ne doit apparaître qu'une seule fois.`n`n"
	Sections := "[rolls.b]`npriority = 0`n[rolls.a]`ncolor = 'b" . Q . "c'`nshow_tooltip = true`n[rolls.c]`n[rolls.d]`ndelay_offset = 1`n"
	Source := Sections . "[ext.demo.one]`nshow_tooltip = false`n[magickey]`ncolor = '#123'`n[rolls]`npriority = 0`ndelay_unlimited = true`nshow_tooltip = false`n[ext.demo]`nshow_tooltip = true`n"
		. "[autocorrection]`n"
	Expected := "[ext.demo]`nshow_tooltip = true`n`n[ext.demo.one]`nshow_tooltip = false`n`n[magickey]`ncolor = " . Q . "#123" . Q . "`n`n"
		. "[rolls]`ndelay_unlimited = true`nshow_tooltip = false`npriority = 0`n`n[rolls.a]`ncolor = " . Q . "b\" . Q . "c" . Q . "`nshow_tooltip = true`n`n"
		. "[rolls.b]`npriority = 0`n`n[rolls.d]`ndelay_offset = 1.000`n`n"
	Body(Path, Logged) {
		AssertTrue(_SaveOverrides() == true)
		AssertExact(Heading . Expected, FSReadUtf8Exact(Path))
		AssertExact("DEBUG HotstringsConfig: Override file written: 'FILE'.", _PRS_Take(Logged))
		AssertTrue(_SaveOverrides() == true, "and once more")
		AssertExact(Heading . Expected, FSReadUtf8Exact(Path))
		_HotstringsOverrides["__global__"] := 5
		AssertTrue(_SaveOverrides() == false, "a kept name is no category")
	}
	_ORL_With(Source, Body)
	; Each single setting is enough for its table to be written, an empty table is not.
	for Line in ["delay_offset = 1.000", "color = " . Q . "#123" . Q, "show_tooltip = false", "priority = 0"]
		for Table in ["[rolls]", "[rolls.a]"]
			_ORL_With(Table . "`n" . Line . "`n", Alone.Bind(Heading . Table . "`n" . Line . "`n`n"))
	Alone(Wanted, Path, Logged) {
		AssertTrue(_SaveOverrides() == true)
		AssertExact(Wanted, FSReadUtf8Exact(Path))
	}
}
Test("override text: the whole file is written in one order (override-writing)", _OWT_File)
