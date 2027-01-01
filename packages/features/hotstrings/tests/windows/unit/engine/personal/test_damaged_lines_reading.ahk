; tests/unit/hotstrings/engine/personal/test_damaged_lines_reading.ahk

; ==============================================================================
; MODULE: How a Damaged Hotstring File Is Read
; DESCRIPTION:
; Which lines of a file are left out when the damage is at its edges or only shows once
; the whole is read, how much is read for it, and what is kept of the last readings: a
; file damaged throughout must not make the start of the driver slow.
; ==============================================================================

#Requires AutoHotkey v2.0

; The parser stops at this line: what follows is unknown until it is read apart.
global _DLR_CUT := '"zzcut" = { outp'

_DLR_Lines(Text) => _HUI_Join(HotstringReadableSource.Read(Text).lines, ",")

; How many lines each parse of a reading of Text is given.
_DLR_Parses(Text) {
	Sizes := [], Real := HotstringReadableSource.GetOwnPropDesc("Parse")
	Count(Self, Given) {
		Sizes.Push(StrSplit(Given, "`n").Length)
		return Real.Call.Call(Self, Given)
	}
	HotstringReadableSource.DefineProp("Parse", { Call: Count })
	try HotstringReadableSource.Read(Text)
	finally HotstringReadableSource.DefineProp("Parse", Real)
	return _HUI_Join(Sizes, " ")
}





; ==============================
; ==============================
; ======= 1/ Which lines =======
; ==============================
; ==============================

_DLR_Edges() {
	global _DLR_CUT
	AssertExact("1", _DLR_Lines("broken`n[[edge]]`n" . _DLT_Row("zz1")), "the first line")
	AssertExact("3", _DLR_Lines("[[edge]]`n" . _DLT_Row("zz1") . "`nbroken"), "the last line")
	AssertExact("2", _DLR_Lines('[[edge]]`n"zz1" = by the way`n' . _DLT_Row("zz2") . "`n" . _DLT_Row("zz3")),
		"the first of several hotstrings, not the last")
	; The repeat shows only once what is around the damaged line is read as one.
	Repeated := HotstringReadableSource.Read("[[edge]]`n" . _DLT_Row("zz1") . "`n" . _DLR_CUT . "`n" . _DLT_Row("zz1") . "`n" . _DLT_Row("zz2"))
	AssertExact("3,4", _HUI_Join(Repeated.lines, ","), "a hotstring repeated after the damaged line")
	AssertExact("[[edge]]`n" . _DLT_Row("zz1") . "`n`n`n" . _DLT_Row("zz2"), Repeated.text)
	AssertTrue(IsObject(Repeated.document), "what is left reads as one")
}
Test("damaged lines: at the edges, and repeated after another (damaged-lines-reading)", _DLR_Edges)

; A bare name between double brackets may come again, as its section goes on; between
; single brackets it is one table, and a second one is refused.
_DLR_BareNamesAgain() {
	Twice(Header) => Header . "`n" . _DLT_Row("zz1") . "`n" . Header . "`n" . _DLT_Row("zz2")
	AssertExact("", _DLR_Lines(Twice("[[Été d'ici]]")), "a section that goes on")
	AssertExact("3", _DLR_Lines(Twice("[Été d'ici]")), "one table written twice")
	AssertExact("", _DLR_Lines("`t [[Été là-bas]] `n" . _DLT_Row("zz1")), "spaces around the header")
}
Test("damaged lines: a bare section name keeps its kind (damaged-lines-reading)", _DLR_BareNamesAgain)





; =============================
; =============================
; ======= 2/ How little =======
; =============================
; =============================

; Each damaged line has what follows it read, and not the whole file again. The whole is
; read before (once as it is, once to look for the lines) and twice after.
_DLR_ReadOnce() {
	Row := 0, Rows := (Count) => _DLR_Rows(Count, &Row)
	global _DLR_CUT
	Cut := _DLR_CUT
	AssertExact("8", _DLR_Parses("[[quick]]`n" . Rows(7)), "a healthy file is read once")
	AssertExact("10 11 10 7 6 2 10 10", _DLR_Parses(Cut . "`n[[quick]]`n" . Rows(1) . "`n" . Cut . "`n" . Cut . "`n" . Rows(3) . "`n" . Cut . "`n" . Cut),
		"the first line, two in a row, and the two last")
	; A table met before the damaged line is still known after it.
	AssertExact("9 10 7 5 2 9 9", _DLR_Parses("[quick]`n" . Rows(1) . "`n" . Cut . "`n" . Rows(1) . "`n[quick]`n" . Rows(2) . "`n[quick]`n" . Rows(1)),
		"a table written again")
}
_DLR_Rows(Count, &Row) {
	Text := ""
	loop Count
		Text .= (A_Index == 1 ? "" : "`n") . _DLT_Row("zzq" . ++Row)
	return Text
}
Test("damaged lines: the reading goes on after each one (damaged-lines-reading)", _DLR_ReadOnce)

; A load asks for the same text once for each of its sections: the last readings are kept,
; the oldest gives way, and the others stay.
_DLR_LastReadings() {
	Kept := PersonalFileReadableTextsKept()
	Text := (Number) => "[[kept" . Number . "]]`n" . _DLT_Row("zz" . Number)
	Readings := []
	loop Kept
		Readings.Push(HotstringReadableSource.Read(Text(A_Index)))
	for Number, Reading in Readings
		AssertTrue(HotstringReadableSource.Read(Text(Number)) == Reading, "reading " . Number . " is kept")
	HotstringReadableSource.Read(Text("new"))
	loop Kept - 1
		AssertTrue(HotstringReadableSource.Read(Text(A_Index + 1)) == Readings[A_Index + 1], "reading " . (A_Index + 1) . " stays")
	AssertFalse(HotstringReadableSource.Read(Text(1)) == Readings[1], "the oldest gave way")
}
Test("damaged lines: the last readings are kept (damaged-lines-reading)", _DLR_LastReadings)





; ===========================
; ===========================
; ======= 3/ The told =======
; ===========================
; ===========================

; A folder beside the program's own, whose name begins the same, is the user's.
_DLR_BesideShipped() {
	global _SharedDir, _ExtensionsDir
	Saved := [_SharedDir, _ExtensionsDir]
	try {
		_SharedDir := "C:\prog\shared\", _ExtensionsDir := "C:\prog\ext"
		for Path in ["C:\prog\shared\a.toml", "C:\PROG\Shared\deep\a.toml", "C:/prog/ext/a.toml"]
			AssertTrue(HotstringReadableSource.IsShipped(Path), Path)
		for Path in ["C:\prog\shared2\a.toml", "C:\prog\ext.mine\a.toml", "D:\C:\prog\ext\a.toml"]
			AssertFalse(HotstringReadableSource.IsShipped(Path), Path)
	} finally _SharedDir := Saved[1], _ExtensionsDir := Saved[2]
}
Test("damaged lines: a folder beside the program's is the user's (damaged-lines-reading)", _DLR_BesideShipped)

; A file emptied has no damaged line any more: the same damage later is new.
_DLR_Emptied() {
	Body(Told, Logged) {
		Path := "C:\mine\words.toml"
		for Text in [_DLT_Text(), "", _DLT_Text()]
			AssertExact(StrReplace(Text, _DLT_DAMAGED, ""), HotstringReadableSource.TextOf(Path, Text))
		AssertEqual(2, Told.Length, "told again after the file was emptied")
	}
	_DLT_Told(Body)
}
Test("damaged lines: a file damaged again after it was emptied is told again (damaged-lines-emptied)", _DLR_Emptied)

; A notice the system refuses told the user nothing: the next load tries again, and stops
; once it is shown.
_DLR_NoticeRefused() {
	Answers := [false, false, true], Sent := []
	Body(Told, Logged) {
		Send(Message, Options) => (Sent.Push(Message), Answers.RemoveAt(1))
		Loads() {
			for Expected in [1, 2, 3, 3] {
				HotstringReadableSource.TextOf("C:\mine\words.toml", _DLT_Text())
				AssertEqual(Expected, Sent.Length, "load " . A_Index)
			}
		}
		_HUI_With([[NotifierSend, Send]], Loads)
	}
	_DLT_Told(Body)
}
Test("damaged lines: a notice the system refuses is sent again at the next load (damaged-notice-refused)", _DLR_NoticeRefused)
