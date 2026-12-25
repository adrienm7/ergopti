; tests/unit/core/logger/test_append_receipts.ahk

; ==============================================================================
; MODULE: Log Append Receipt Tests
; DESCRIPTION:
; _LoggerAppendComplete stage by stage: which step a refused append names, the
; bytes it leaves, the rollback debt it keeps and how the next append pays it;
; then the byte cap and the single archive of the auxiliary logs.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_logger.ahk

_LgAp_Path(State) {
	State.Folder := _LgQs_Folder()
	return State.Folder . "Sink.log"
}

; Runs Body(Path, Probe) on an isolated logger and a file of its own.
_LgAp_Run(Body) {
	_LogIso_Run(_LgAp_WithFile.Bind(Body))
}
_LgAp_WithFile(Body, Probe) {
	global _LOGGER_APPEND_DEBTS
	State := { Folder: "" }
	Path := _LgAp_Path(State)
	try
		Body.Call(Path, Probe)
	finally {
		for Key, Debt in _LOGGER_APPEND_DEBTS
			if IsObject(Debt)
				try Debt.File.Close()
		DirDelete(State.Folder, true)
	}
}

; The bytes of a file as text, its mark shown; "absent" without a file.
_LgAp_Content(Path) {
	if !FileExist(Path)
		return "absent"
	; Read raw: a text read skips the mark this must show.
	Bytes := FileRead(Path, "RAW")
	return Bytes.Size ? StrReplace(StrGet(Bytes, Bytes.Size, "UTF-8"), Chr(0xFEFF), "<BOM>") : ""
}





; =================================
; =================================
; ======= 1/ Refused stages =======
; =================================
; =================================

_LgAp_Success(Path, Probe) {
	global _LOGGER_APPEND_OWNERS, _LOGGER_LAST_APPEND_FAILURE
	Flushes := { Count: 0 }
	Flush := (File) => (Flushes.Count += 1, true)
	AssertEqual(true, _LoggerAppendComplete(Path, "a`r`n", false, 0, Flush))
	AssertEqual(0, Flushes.Count, "a batched append asks for no durable flush")
	AssertEqual(true, _LoggerAppendComplete(Path, "é`r`n", true, 0, Flush))
	AssertEqual(1, Flushes.Count)
	AssertEqual("<BOM>a`r`né`r`n", _LgAp_Content(Path), "a new file starts with one mark")
	AssertEqual(0, _LOGGER_APPEND_OWNERS.Count, "a finished append releases its path")
	AssertEqual("none", _LOGGER_LAST_APPEND_FAILURE)
	for Bad in [["", "x"], [5, "x"], [Path, 5]]
		AssertEqual(false, _LoggerAppendComplete(Bad[1], Bad[2]), "case " . A_Index)
	_LOGGER_APPEND_OWNERS[StrLower(Path)] := true
	AssertEqual(false, _LoggerAppendComplete(Path, "x"), "a path has one writer at a time")
	AssertEqual(1, _LOGGER_APPEND_OWNERS.Count, "the refused one leaves the other's ownership")
	AssertEqual("<BOM>a`r`né`r`n", _LgAp_Content(Path))
}
Test("logger append: a complete append is written once, its new file marked", () => _LgAp_Run(_LgAp_Success))

_LgAp_Stages(Path, Probe) {
	global _LOGGER_LAST_APPEND_FAILURE, _LOGGER_APPEND_DEBTS, _LOGGER_APPEND_DEBT_REPAIRS, _LOGGER_APPEND_OWNERS, _SharedDir
	FileAppend("prior", Path, "UTF-8-RAW")
	Refuse := (*) => false
	Partial := (Handle, Bytes, Count, &Written) => _FSNativeWrite(Handle, Bytes, Count - 1, &Written)
	Stage(Expected, Accepted) {
		AssertEqual(false, Accepted, Expected . " refuses the append")
		AssertEqual(Expected, _LOGGER_LAST_APPEND_FAILURE)
		AssertEqual("prior", _LgAp_Content(Path), Expected . " leaves the file as it was")
		AssertEqual(0, _LOGGER_APPEND_OWNERS.Count, Expected . " releases the path")
		AssertEqual(0, _LOGGER_APPEND_DEBTS.Count, Expected . " leaves no debt")
	}
	SavedShared := _SharedDir
	try {
		_SharedDir := SavedShared . "\elsewhere"
		Stage("privacy_config", _LoggerAppendComplete(Path, "new"))
	} finally
		_SharedDir := SavedShared
	Stage("redaction", _LoggerAppendComplete(Path, "new`r`n", false, 0, 0, 0, 0, ["other"]))
	Stage("open", _LoggerAppendComplete(Path, "new", false, Refuse))
	Stage("open", _LoggerAppendComplete(Path, "new", false, _LgAp_Throw))
	Stage("write", _LoggerAppendComplete(Path, "new", false, 0, 0, 0, Partial))
	Stage("write", _LoggerAppendComplete(Path, "new", false, 0, 0, 0, _LgAp_Throw))
	; The first flush is the durability receipt, the second one the rollback's.
	Calls := { Count: 0 }
	Stage("flush", _LoggerAppendComplete(Path, "new", true, 0, (File) => ++Calls.Count > 1))
	AssertEqual(2, Calls.Count)
	_LOGGER_APPEND_DEBTS[StrLower(Path)] := 0, _LOGGER_APPEND_DEBT_REPAIRS[StrLower(Path)] := true
	AssertEqual(false, _LoggerAppendComplete(Path, "new"))
	AssertEqual("debt_repair", _LOGGER_LAST_APPEND_FAILURE, "a repair under way comes first")
	AssertEqual("prior", _LgAp_Content(Path))
	_LOGGER_APPEND_DEBTS := Map(), _LOGGER_APPEND_DEBT_REPAIRS := Map()
	AssertEqual(true, _LoggerAppendComplete(Path, "new"), "and nothing of it outlives the refusals")
	AssertEqual("priornew", _LgAp_Content(Path))
}
_LgAp_Throw(*) {
	throw Error("refused")
}
Test("logger append: each refused stage is named and restores the file", () => _LgAp_Run(_LgAp_Stages))





; =================================
; =================================
; ======= 2/ Rollback debts =======
; =================================
; =================================

_LgAp_Debt(Path, Probe) {
	global _LOGGER_APPEND_DEBTS, _LOGGER_APPEND_DEBT_REPAIRS
	FileAppend("prior", Path, "UTF-8-RAW")
	Refuse := (*) => false
	Partial := (Handle, Bytes, Count, &Written) => _FSNativeWrite(Handle, Bytes, 2, &Written)
	AssertEqual(false, _LoggerAppendComplete(Path, "new", false, 0, 0, Refuse, Partial))
	AssertEqual(1, _LOGGER_APPEND_DEBTS.Count, "a rollback that failed is owed")
	AssertEqual(5, _LOGGER_APPEND_DEBTS[StrLower(Path)].Boundary, "back to the bytes before the append")
	AssertEqual(false, _LoggerAppendComplete(Path, "next", false, 0, 0, Refuse), "nothing is appended before it is paid")
	AssertEqual(1, _LOGGER_APPEND_DEBTS.Count)
	AssertEqual(0, _LOGGER_APPEND_DEBT_REPAIRS.Count, "a failed repair can be tried again")
	AssertEqual(true, _LoggerAppendComplete(Path, "next"))
	AssertEqual("priornext", _LgAp_Content(Path))
	AssertEqual(0, _LOGGER_APPEND_DEBTS.Count)
	; The same debt is also paid by the shutdown, which has no line to append.
	AssertEqual(false, _LoggerAppendComplete(Path, "new", false, 0, 0, Refuse, Partial))
	AssertEqual(true, _LoggerRepairShutdownDebts())
	AssertEqual("priornext", _LgAp_Content(Path))
	AssertEqual(0, _LOGGER_APPEND_DEBTS.Count)
	AssertEqual(true, _LoggerRepairShutdownDebts(), "nothing owed, nothing refused")
	_LOGGER_APPEND_DEBTS[StrLower(Path)] := { File: 0, Boundary: 0 }
	AssertEqual(false, _LoggerRepairShutdownDebts(), "a debt that cannot be paid refuses the shutdown")
	AssertEqual(1, _LOGGER_APPEND_DEBTS.Count)
	_LOGGER_APPEND_DEBTS := Map()
}
Test("logger append: a failed rollback is paid before the next byte", () => _LgAp_Run(_LgAp_Debt))

_LgAp_Claims(Path, Probe) {
	global _LOGGER_APPEND_DEBTS, _LOGGER_APPEND_DEBT_REPAIRS
	Debt := 0
	AssertEqual(0, _LoggerClaimAppendDebt("C:\X.log", &Debt), "no debt")
	Owed := { File: 0, Boundary: 3 }, Newer := { File: 0, Boundary: 4 }
	First := Owed
	_LoggerRememberAppendDebt("C:\X.log", 3, &First)
	AssertEqual(0, First, "the open file now belongs to the debt")
	AssertEqual(Owed, _LOGGER_APPEND_DEBTS["c:\x.log"].File)
	Second := Newer
	_LoggerRememberAppendDebt("c:\X.LOG", 9, &Second)
	AssertEqual(Newer, Second, "the first debt of a path stays, the later file is the caller's")
	AssertEqual(3, _LOGGER_APPEND_DEBTS["c:\x.log"].Boundary)
	AssertEqual(1, _LoggerClaimAppendDebt("c:\X.LOG", &Debt), "a path has one key whatever its case")
	AssertEqual(_LOGGER_APPEND_DEBTS["c:\x.log"], Debt)
	AssertEqual(-1, _LoggerClaimAppendDebt("C:\X.log", &Debt), "one repair at a time")
	_LoggerFinishAppendDebt("C:\X.log", Debt, false)
	AssertEqual(0, _LOGGER_APPEND_DEBT_REPAIRS.Count)
	AssertEqual(1, _LOGGER_APPEND_DEBTS.Count, "an unpaid debt stays")
	_LoggerFinishAppendDebt("C:\X.log", Newer, true)
	AssertEqual(1, _LOGGER_APPEND_DEBTS.Count, "another debt is not this one")
	_LoggerFinishAppendDebt("C:\X.log", Debt, true)
	AssertEqual(0, _LOGGER_APPEND_DEBTS.Count)
}
Test("logger append: a debt has one owner and one repair", () => _LgAp_Run(_LgAp_Claims))

_LgAp_Truncate(Path, Probe) {
	FileAppend("abcdef", Path, "UTF-8-RAW")
	File := FileOpen(Path, "rw", "UTF-8-RAW")
	try {
		AssertEqual(false, _LoggerTruncateAppend(File, 5, (Object) => false), "an unflushed truncation is not acknowledged")
		AssertEqual(5, File.Length)
		AssertEqual(true, _LoggerTruncateAppend(File, 3, (Object) => true))
		AssertEqual(3, File.Length)
		AssertEqual(false, _LoggerTruncateAppend(File, 3, _LgAp_Throw))
		AssertEqual(false, _LoggerTruncateAppend(0, 0, (Object) => true), "no open file, no truncation")
	} finally
		File.Close()
	AssertEqual("abc", _LgAp_Content(Path))
	File := FileOpen(Path, "r", "UTF-8-RAW")
	try
		AssertEqual(false, _LoggerTruncateAppend(File, 1, (Object) => true), "the system refused the truncation")
	finally
		File.Close()
	AssertEqual("abc", _LgAp_Content(Path))
}
Test("logger append: a rollback is acknowledged once truncated and flushed", () => _LgAp_Run(_LgAp_Truncate))





; ========================================
; ========================================
; ======= 3/ Bounded auxiliary log =======
; ========================================
; ========================================

_LgAp_Bounded(Path, Probe) {
	global _LOGGER_DEBUG_ENABLED
	Archive := Path . ".1"
	; A line of seven characters is 9 bytes, 12 with the mark of a new file.
	AssertEqual(true, LoggerAppendBoundedDebug(Path, "line--1", 21))
	AssertEqual(true, LoggerAppendBoundedDebug(Path, "line--2", 21), "21 bytes fit in 21")
	AssertEqual("<BOM>line--1`r`nline--2`r`n", _LgAp_Content(Path))
	AssertEqual("absent", _LgAp_Content(Archive))
	AssertEqual(true, LoggerAppendBoundedDebug(Path, "line--3", 21))
	AssertEqual("<BOM>line--3`r`n", _LgAp_Content(Path), "past the cap, a new file starts")
	AssertEqual("<BOM>line--1`r`nline--2`r`n", _LgAp_Content(Archive))
	AssertEqual(true, LoggerAppendBoundedDebug(Path, "line--4", 20))
	AssertEqual("<BOM>line--4`r`n", _LgAp_Content(Path))
	AssertEqual("<BOM>line--3`r`n", _LgAp_Content(Archive), "one archive only")
	; An archive above the cap goes even when nothing rotates.
	FileAppend("0123456789", Archive, "UTF-8-RAW")
	AssertEqual(true, LoggerAppendBoundedDebug(Path, "line--5", 21))
	AssertEqual("absent", _LgAp_Content(Archive))
	AssertEqual("<BOM>line--4`r`nline--5`r`n", _LgAp_Content(Path))
	; A current file above the cap cannot become the archive.
	AssertEqual(true, LoggerAppendBoundedDebug(Path, "line--6", 20))
	AssertEqual("<BOM>line--6`r`n", _LgAp_Content(Path))
	AssertEqual("absent", _LgAp_Content(Archive))
	AssertEqual(false, LoggerAppendBoundedDebug(Path, "line--7", 11), "a line that never fits is refused")
	AssertEqual("<BOM>line--6`r`n", _LgAp_Content(Path), "without touching the file")
	AssertEqual(true, LoggerAppendBoundedDebug(Path, "line--7", 12), "12 bytes fit in 12")
	AssertEqual("<BOM>line--7`r`n", _LgAp_Content(Path))
	AssertEqual("<BOM>line--6`r`n", _LgAp_Content(Archive))
	for Bad in [["", "x", 50], [5, "x", 50], [Path, 5, 50], [Path, "x", "50"], [Path, "x", 50.0], [Path, "", 3], [Path, "", 4], [Path, "x", -1]]
		AssertEqual(false, LoggerAppendBoundedDebug(Bad*), "case " . A_Index)
	_LOGGER_DEBUG_ENABLED := false
	AssertEqual(false, LoggerAppendBoundedDebug(Path, "x", 50), "a debug line follows the level")
	AssertEqual("<BOM>line--7`r`n", _LgAp_Content(Path))
}
Test("logger append: an auxiliary log keeps one bounded file and one archive", () => _LgAp_Run(_LgAp_Bounded))

_LgAp_DefaultCap(Path, Probe) {
	; 1 MiB: "abc" and its line end are the last 5 bytes that fit.
	File := FileOpen(Path, "w", "UTF-8-RAW")
	File.RawWrite(Buffer(1048571, 0x61))
	File.Close()
	AssertEqual(true, LoggerAppendBoundedDebug(Path, "abc"))
	AssertEqual(1048576, FileGetSize(Path))
	AssertEqual("absent", _LgAp_Content(Path . ".1"))
	AssertEqual(true, LoggerAppendBoundedDebug(Path, "abc"))
	AssertEqual(8, FileGetSize(Path))
	AssertEqual(1048576, FileGetSize(Path . ".1"))
}
Test("logger append: an auxiliary log holds one mebibyte by default", () => _LgAp_Run(_LgAp_DefaultCap))
