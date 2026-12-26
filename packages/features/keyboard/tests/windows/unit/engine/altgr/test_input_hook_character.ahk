; tests/unit/keyboard/engine/altgr/test_input_hook_character.ahk

; ==============================================================================
; MODULE: The One Character A Capture Reads
; DESCRIPTION:
; A capture waits for one character or one named key. A character may be two
; UTF-16 units (an emoji), so the capture ends on every unit but the first
; half of such a pair, and only a whole character is accepted. The table of
; those units is built once per process: a process of its own reads it here.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ What ends a capture =======
; ======================================
; ======================================

; What a capture that ended so gives: "kind|text|name|reason".
_IHCH_Read(Input, EndKey, EndReason := "EndKey", Named := "{Escape}{Enter}{F1}{BackSpace}") {
	Result := _SIHO_ReadScalar({ Input: Input, EndKey: EndKey, EndReason: EndReason }, Named)
	return Result.Kind . "|" . Result.Text . "|" . Result.Name . "|" . Result.Reason
}

_IHCH_Ends() {
	for Row in [
		["timeout|||", "", "", "Timeout"], ["timeout|||incomplete-timeout", Chr(0xD83D), "", "Timeout"],
		["invalid|||unexpected-end-reason", "", "", "Max"], ["invalid|||unexpected-end-reason", "a", "a", "Stopped"],
		["control||Escape|", "", "Escape"], ["control||Enter|", "", "Enter"], ["control||backspace|", "", "backspace"],
		["control||F1|", "", "F1"], ["invalid|||unknown-end-key", "", "F2"],
		["control||Enter|incomplete-control-prefix", Chr(0xD83D), "Enter"],
		["invalid|||unknown-end-key", "", "Tab"], ["invalid|||incomplete-scalar", "", ""]]
		AssertEqual(Row[1], _IHCH_Read(Row[2], Row[3], Row.Length > 3 ? Row[4] : "EndKey"), "case " . A_Index)
}
Test("capture character: a time out, a named key and any other end are told apart", _IHCH_Ends)

_IHCH_WholeCharacters() {
	for Code in [0x01, 0x61, 0xE9, 0xD7FF, 0xE000, 0xFFFF]
		AssertEqual("text|" . Chr(Code) . "||", _IHCH_Read("", Chr(Code)), Format("U+{:04X}", Code))
	for Pair in [[0xD800, 0xDC00], [0xDBFF, 0xDFFF], [0xD83D, 0xDE00]]
		AssertEqual("text|" . Chr(Pair[1]) . Chr(Pair[2]) . "||", _IHCH_Read(Chr(Pair[1]), Chr(Pair[2])), "pair " . A_Index)
	Half := "invalid|||incomplete-scalar", High := Chr(0xD83D), Low := Chr(0xDE00)
	for Row in [["", Chr(0xD800)], ["", High], ["", Low], ["", Chr(0xDFFF)], ["a", "b"], ["a", Low], [Chr(0xD7FF), Low],
		[Low, Low], [Chr(0xDC00), Low], [High, "a"], [High, Chr(0xDBFF)], [High, Chr(0xE000)], [High . High, Low]]
		AssertEqual(Half, _IHCH_Read(Row*), "half a character, case " . A_Index)
}
Test("capture character: one whole character is accepted, never half of one", _IHCH_WholeCharacters)





; ==================================
; ==================================
; ======= 2/ Filling a table =======
; ==================================
; ==================================

; The units First..Last written after two others, with how many writes it took.
_IHCH_Run(First, Last) {
	Bytes := Buffer(64, 0xAA), Offset := 4, Stores := 0
	Count(Args*) => (Stores += 1, (Func.Prototype.GetOwnPropDesc("Call").Call)(NumPut, Args*))
	_HUI_With([[NumPut, Count]], () => _SIHO_FillUnitRun(Bytes, &Offset, First, Last))
	Units := Max(0, Last - First + 1)
	AssertEqual(4 + Units * 2, Offset, "the next run starts right after")
	loop 32 {
		Index := A_Index - 3, Expected := Index >= 0 && Index < Units ? First + Index : 0xAAAA
		AssertEqual(Expected, NumGet(Bytes, (A_Index - 1) * 2, "UShort"), Format("{:X}-{:X}, unit {}", First, Last, A_Index))
	}
	return Stores
}

_IHCH_Runs() {
	for Row in [[1, 0, 0], [9, 2, 0], [0x7C, 0x7C, 1], [0x41, 0x43, 3], [0x41, 0x44, 1], [0x41, 0x45, 2],
		[0x01, 0x0B, 5], [0xD7F8, 0xD7FF, 2], [0xFFF8, 0xFFFF, 2]]
		AssertEqual(Row[3], _IHCH_Run(Row[1], Row[2]), "writes for run " . A_Index . ": four units at a time, for a quick start")
}
Test("capture character: a run of units is written in order and nothing around it", _IHCH_Runs)





; ==================================
; ==================================
; ======= 3/ The whole table =======
; ==================================
; ==================================

; A process that loads the module alone. Two builds go wrong first: one run that
; is not written, then runs that are counted but left empty.
_IHCH_TableSource(Output) => '#Requires AutoHotkey v2.0' . "`n" . '#NoTrayIcon' . "`n" . '#SingleInstance Off' . "`n"
	. '#Warn All, Off' . "`n" . '#ErrorStdOut' . "`n" . 'OnError((*) => ExitApp(3))' . "`n"
	. '#Include ' . _DriverProductionFileForSymbol("SIHO_StartOwned") . "`n"
	. 'Say(Text) => FileAppend(Text "``n", "' . Output . '", "UTF-8-RAW")' . "`n"
	. 'Build(Fill) {' . "`n" . '_SIHO_FillUnitRun.DefineProp("Call", {Call: Fill})' . "`n"
	. 'try return _SIHO_ScalarEndKeys()' . "`n" . 'catch as Err' . "`n" . 'return Err.Message' . "`n"
	. 'finally _SIHO_FillUnitRun.DeleteProp("Call")' . "`n" . '}' . "`n"
	. 'Say(Build((*) => 0))' . "`n"
	. 'Say(Build((This, Bytes, &Offset, First, Last) => Offset += (Last - First + 1) * 2))' . "`n"
	. 'Check(Table) {' . "`n" . 'Unit := 1, Place := 0, Wrong := 0' . "`n"
	. 'Next() => NumGet(StrPtr(Table), Place++ * 2, "UShort")' . "`n"
	. 'while Unit <= 0xFFFF && Place < StrLen(Table) {' . "`n"
	. 'if Unit == 0x7B || Unit == 0x7D' . "`n" . 'Wrong += Next() != 0x7B, Wrong += Next() != Unit, Wrong += Next() != 0x7D' . "`n"
	. 'else' . "`n" . 'Wrong += Next() != Unit' . "`n"
	. 'Unit := Unit == 0xD7FF ? 0xDC00 : Unit + 1' . "`n" . '}' . "`n"
	. 'return Wrong " " Unit " " (Place - StrLen(Table))' . "`n" . '}' . "`n"
	. 'Table := _SIHO_ScalarEndKeys()' . "`n" . 'Say(Check(Table))' . "`n"
	. 'Say(Build((*) => 0) == Table ? "kept" : "built again")' . "`n" . 'ExitApp(0)' . "`n"

_IHCH_Table() {
	Base := A_Temp . "\ergopti_capture_table_" . ProcessExist() . "_" . A_TickCount
	Script := Base . ".ahk", Output := Base . ".txt"
	try {
		FileAppend(_IHCH_TableSource(Output), Script, "UTF-8")
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '"', , "Hide")
		Lines := StrSplit(FileExist(Output) ? FileRead(Output, "UTF-8-RAW") : "", "`n")
	} finally {
		for Path in [Script, Output]
			if FileExist(Path)
				FileDelete(Path)
	}
	AssertEqual("0 5", Code . " " . Lines.Length, "the process ran to its end")
	AssertEqual("The scalar capture table did not fill its exact buffer.", Lines[1])
	AssertEqual("The scalar capture table lost a UTF-16 unit.", Lines[2])
	AssertEqual("0 65536 0", Lines[3], "every unit from 1 to 0xFFFF but the first halves, in order, the braces as key names")
	AssertEqual("kept", Lines[4], "the table is built once")
}
Test("capture character: the table that ends a capture holds every unit but the first halves", _IHCH_Table)
