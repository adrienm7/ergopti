; tests/unit/metrics/engine/journal/test_identity_scan.ahk

; ==============================================================================
; MODULE: Row Identity Scan Tests
; DESCRIPTION:
; The highest row identity read back from a ledger or a journal cut anywhere, from
; any byte, with what is no identity left out: a new row never takes a used number.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk

global _KLIS_DEVICE := "'dev'"

; What one piece of a ledger answers, with what it keeps for the next piece.
_KLIS_Piece(Text, Before := "", Final := false) {
	Carry := Before
	return _KL_ScanEventIdChunk(Text, _KLIS_DEVICE, &Carry, Final) . "|" . Carry
}

_KLIS_Pieces() {
	for Row in [["VALUES ('dev',12)", "12|"], ["VALUES ('dev',12", "0|VALUES ('dev',12"], ["VALUES ('dev', 0012", "0|VALUES ('dev',12"],
		["VALUES ('dev',", "0|VALUES ('dev',"], ["VALUES ('dev', `n", "0|VALUES ('dev',"], ["x VALUES ('dev'", "0|VALUES ('dev'"], ["x V", "0|V"],
		["x values ('DEV'", "0|values ('DEV'"], ["text", "0|"], ["", "0|"], ["values ('DEV',7);", "7|"], ["'dev',9;", "0|"],
		["VALUES ('dev',NULL); VALUES ('dev',7);", "7|"], ["VALUES ('dev',7); VALUES ('dev',5); VALUES ('dev',", "7|VALUES ('dev',"],
		["VALUES ('other',7);", "0|"]]
		AssertEqual(Row[2], _KLIS_Piece(Row[1]), "piece " . A_Index)
	AssertEqual("12|", _KLIS_Piece("2)", "VALUES ('dev',1"), "the kept start comes first")
	AssertEqual("0|", _KLIS_Piece("text", "VALUES ('dev'"), "and is dropped when nothing follows it")
	Carry := ""
	AssertEqual("0|VALUES ('dev',12", _KL_ScanEventIdChunk("VALUES ('dev',12", _KLIS_DEVICE, &Carry) . "|" . Carry, "more may follow, unless it is said to be the last")
	for Row in [["VALUES ('dev',12", "12|"], ["VALUES ('dev',", "0|"], ["x VALUES", "0|"]]
		AssertEqual(Row[2], _KLIS_Piece(Row[1], , true), "the last piece " . A_Index)
	AssertEqual(0, KL_ScanMaxEventId("INSERT 'dev',9;", _KLIS_DEVICE))
	AssertEqual(9, KL_ScanMaxEventId("values ('DEV',9);", _KLIS_DEVICE))
	AssertEqual(9223372036854775807, _KL_RecoveryDecimalId("0009223372036854775807"))
	for Zero in ["", "0", "000"]
		AssertTrue(_KL_RecoveryDecimalId(Zero) == 0, "no digit is zero")
	_KLIS_Refuses("SQL identity exceeds the integer range", () => _KL_RecoveryDecimalId("10000000000000000000"))
	_KLIS_Refuses("SQL identity exceeds the integer range", () => _KL_RecoveryDecimalId("9223372036854775808"))
}
_KLIS_Refuses(Message, Callback) {
	Said := ""
	try Callback.Call()
	catch ValueError as Err
		Said := Err.Message
	AssertEqual(Message, Said)
}
Test("Row identity: a ledger cut anywhere gives the same number (identity-scan)", _KLIS_Pieces)

_KLIS_Ledger() {
	Path := _FSWL_Path()
	try {
		for Size in [0, -1, "5", 1.5]
			_KLIS_Refuses("SQL identity recovery requires a positive chunk size", KL_RecoverSqlEventId.Bind(Path, _KLIS_DEVICE, Size))
		AssertTrue(KL_RecoverSqlEventId(Path, _KLIS_DEVICE) == 0, "no ledger yet")
		; A hole between two digits parts them
		FileAppend("VALUES ('dev',1", Path, "UTF-8-RAW")
		_KLIS_Hole(Path)
		FileAppend("2); VALUES ('dev',8);", Path, "UTF-8-RAW")
		AssertEqual(8, KL_RecoverSqlEventId(Path, _KLIS_DEVICE))
		AssertEqual(8, KL_RecoverSqlEventId(Path, _KLIS_DEVICE, 1), "one character at a time")
		FileDelete(Path)
		FileAppend("VALUES ('dev',3);", Path, "UTF-8-RAW")
		AssertEqual(3, KL_RecoverSqlEventId(Path, _KLIS_DEVICE))
		FileOpen(Path, "r-rwd").Close()
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}
_KLIS_Hole(Path, Count := 1) {
	File := FileOpen(Path, "a", "UTF-8-RAW")
	File.RawWrite(Buffer(Count, 0))
	File.Close()
}
Test("Row identity: a whole ledger is read by pieces of any size (identity-scan)", _KLIS_Ledger)

_KLIS_Text() {
	Path := _FSWL_Path()
	try {
		AssertEqual("", _KL_ReadRecoveryText(Path))
		FileAppend("", Path, "UTF-8-RAW")
		AssertEqual("", _KL_ReadRecoveryText(Path), "an empty file")
		FileDelete(Path)
		FileAppend("abé", Path, "UTF-8-RAW")
		_KLIS_Hole(Path, 2)
		FileAppend("cd", Path, "UTF-8-RAW")
		_KLIS_Hole(Path)
		AssertEqual("abé  cd ", _KL_ReadRecoveryText(Path), "each hole is one space")
		AssertEqual("bé  cd ", _KL_ReadRecoveryText(Path, 1))
		AssertEqual("", _KL_ReadRecoveryText(Path, 99), "from past the end")
		AssertEqual("cd ", _KL_ReadRecoveryText(Path, 0, 3), "the last three bytes")
		AssertEqual("abé  cd ", _KL_ReadRecoveryText(Path, 5, 99), "a longer end is the whole file")
		FileDelete(Path)
		FileAppend("abc", Path, "UTF-8")
		for Offset in [0, 1, 3]
			AssertEqual("abc", _KL_ReadRecoveryText(Path, Offset), "the byte order mark is no text")
		AssertEqual("abc", _KL_ReadRecoveryText(Path, 0, 99))
		AssertEqual("bc", _KL_ReadRecoveryText(Path, 4))
		FileOpen(Path, "r-rwd").Close()
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("Row identity: a text is read from any byte, its holes as spaces (identity-scan)", _KLIS_Text)

_KLIS_Journal() {
	Path := _FSWL_Path()
	Line := (Members) => '{"type":"shortcut"' . Members . "}`n"
	try {
		FileAppend(Line("") . Line(',"_event_id":-4'), Path, "UTF-8-RAW")
		AssertEqual(0, _KL_RecoverJournalEventId(Path, 0), "no row holds a number")
		First := FileGetSize(Path)
		FileAppend(Line(',"_event_id":1.5') . Line(',"_event_id":7') . Line(""), Path, "UTF-8-RAW")
		AssertEqual(7, _KL_RecoverJournalEventId(Path, 0))
		AssertEqual(7, _KL_RecoverJournalEventId(Path, First))
		AssertEqual(0, _KL_RecoverJournalEventId(Path, FileGetSize(Path)))
		FileAppend('{"type":"shortcut","_event_id":9', Path, "UTF-8-RAW")
		AssertEqual(7, _KL_RecoverJournalEventId(Path, 0), "a line still being written is not one")
		Said := ""
		try _KL_RecoverJournalEventId(Path, 999)
		catch Error as Err
			Said := Err.Message
		AssertEqual("Cannot read journal event identities", Said, "a start past the end is no empty journal")
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("Row identity: a journal gives its highest number (identity-scan)", _KLIS_Journal)

_KLIS_Start() {
	for Row in [[1, 0, 1], [5, 0, 5], [5, 4, 5], [5, 5, 6], [5, 9, 10], [1, 9223372036854775806, 9223372036854775807]]
		AssertEqual(Row[3], KL_ResolveStartId(Row[1], Row[2]), "start " . A_Index)
	for Bad in [-1, "4", 1.5]
		_KLIS_Refuses("A recovered event identity must be a nonnegative signed integer.", KL_ResolveStartId.Bind(1, Bad))
	_KLIS_Refuses("The recovered event identity capacity is exhausted.", KL_ResolveStartId.Bind(1, 9223372036854775807))
}
Test("Row identity: a new row takes the next free number (identity-scan)", _KLIS_Start)
