; tests/unit/metrics/engine/journal/test_set_aside_rows.ahk

; ==============================================================================
; MODULE: Rows Set Aside Tests
; DESCRIPTION:
; What a closed vault keeps next to today.log: each row once, in order, and given
; back once the vault opens, with nothing lost when a file or the journal refuses.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/open_vault.ahk

_KSA_Kept(Path) {
	return FileExist(Path . ".sealed") ? FileRead(Path . ".sealed", "UTF-8") : "none"
}

; A line sealed under the key of another vault, which no attach opens.
_KSA_Foreign() {
	Key := Buffer(KL_VAULT_KEY_BYTES, 0x3C)
	_KL_Vault_Unlock(Key, _KL_Vault_NewFile(KL_Vault_KeyId(Key)))
	try return _KSA_Sealed("elsewhere")
	finally OpenVault_Detach()
}

; A sealed journal line, as the durable handoff writes it.
_KSA_Sealed(Text, Id := 41) {
	return _KL_JournalEncodeDefault(Map("type", "typing", "_event_id", Id, "text", Text, "app", "fixture.exe"))
}

_KSA_KeepsEachRowOnce(Home) {
	Path := Keystats.today_log_path
	KL_SetAside_Keep(Path, ["row-1", "row-2", "row-1"])
	AssertEqual("row-1`nrow-2`n", _KSA_Kept(Path), "a row given twice is kept once")
	AssertEqual(1, JournalHome_Logged(Home, " 2 sealed row(s) set aside"))
	KL_SetAside_Keep(Path, ["row-2", "Row-2", "row-3", "row-4"])
	AssertEqual("row-1`nrow-2`nRow-2`nrow-3`nrow-4`n", _KSA_Kept(Path), "rows that differ by case are two rows")
	AssertEqual(1, JournalHome_Logged(Home, " 3 sealed row(s) set aside"))
	FileSetAttrib("+R", Path . ".sealed")
	try KL_SetAside_Keep(Path, ["row-3", "row-1"])
	finally FileSetAttrib("-R", Path . ".sealed")
	AssertEqual(2, JournalHome_Logged(Home, "set aside until"), "rows already kept write nothing")
}
Test("Rows set aside: each row is kept once, in its order (set-aside-rows)",
	JournalHome_Run.Bind(_KSA_KeepsEachRowOnce))

_KSA_SkipsBlankLines(Home) {
	Path := Keystats.today_log_path
	FileAppend("`r`nrow-1`r`n`n`nrow-2", Path . ".sealed", "UTF-8-RAW")
	KL_SetAside_Keep(Path, ["row-3"])
	AssertEqual("row-1`nrow-2`nrow-3`n", _KSA_Kept(Path))
}
Test("Rows set aside: a blank line of the file is no row (set-aside-rows)",
	JournalHome_Run.Bind(_KSA_SkipsBlankLines))

_KSA_RefusesUnreadableFile(Home) {
	Path := Keystats.today_log_path
	DirCreate(Path . ".sealed")
	Refusal := ""
	try KL_SetAside_Keep(Path, ["row-1"])
	catch Error as Err
		Refusal := Err.Message
	AssertTrue(RegExMatch(Refusal, "cannot be read \(unreadable: .+\)\.$"), "a file that cannot be read is no empty file")
	DirDelete(Path . ".sealed")
	Refusal := ""
	try KL_SetAside_Keep(Home.Root . "\missing\today.log", ["row-1"])
	catch Error as Err
		Refusal := Err.Message
	AssertTrue(RegExMatch(Refusal, "cannot be written \(.+\)\.$"), "a row that is kept nowhere is reported")
}
Test("Rows set aside: a file that refuses is an error, never a loss (set-aside-rows)",
	JournalHome_Run.Bind(_KSA_RefusesUnreadableFile))

_KSA_GivesBackWhatOpens(Home) {
	Path := Keystats.today_log_path
	try {
		Foreign := _KSA_Foreign()
		OpenVault_Attach()
		First := _KSA_Sealed("first")
		; A row of a former version may carry no identity.
		Second := _KL_JournalEncodeDefault(Map("type", "typing", "text", "second", "app", "fixture.exe"))
		KL_SetAside_Keep(Path, [First, Foreign, "[1]", "not json", Second])
		Waiting := JournalHome_Entry(7)
		Keystats._pending_entries := [Waiting]
		Asked := []
		KL_SetAside_TakeBack(Path, () => (Asked.Push(Keystats._pending_entries.Clone()), Map("ok", true)))
		AssertEqual(1, Asked.Length)
		AssertEqual(3, Asked[1].Length, "what waited stays in the queue")
		AssertTrue(Asked[1][1] == Waiting)
		AssertEqual("first", Asked[1][2]["text"])
		AssertEqual("second", Asked[1][3]["text"])
		AssertEqual(100, Asked[1][2]["_event_id"], "a row comes back under an identity of its own")
		AssertEqual(101, Asked[1][3]["_event_id"])
		AssertEqual(Foreign . "`n[1]`nnot json`n", _KSA_Kept(Path), "what cannot be opened stays")
		AssertEqual(1, JournalHome_Logged(Home, "2 row(s) set aside went back to the journal, 3 kept"))
	} finally OpenVault_Detach()
}
Test("Rows set aside: the rows that open go back, the others stay (set-aside-rows)",
	JournalHome_Run.Bind(_KSA_GivesBackWhatOpens))

_KSA_RefusedJournalKeepsOthers(Home) {
	Path := Keystats.today_log_path
	try {
		OpenVault_Attach()
		Line := _KSA_Sealed("first")
		KL_SetAside_Keep(Path, [Line])
		Waiting := JournalHome_Entry(7), Typed := JournalHome_Entry(8)
		Keystats._pending_entries := [Waiting]
		KL_SetAside_TakeBack(Path, () => (Keystats._pending_entries.Push(Typed), Map("ok", false)))
		AssertEqual(2, Keystats._pending_entries.Length, "only the rows given back leave the queue")
		AssertTrue(Keystats._pending_entries[1] == Waiting && Keystats._pending_entries[2] == Typed)
		AssertEqual(Line . "`n", _KSA_Kept(Path))
		AssertEqual(0, JournalHome_Logged(Home, "went back"))
		Calls := 0
		KL_SetAside_TakeBack(Path, () => (Calls += 1, Map("ok", true)))
		AssertEqual(1, Calls, "a refused pass is tried again")
	} finally OpenVault_Detach()
}
Test("Rows set aside: a refused journal gives back nothing and loses nothing (set-aside-rows)",
	JournalHome_Run.Bind(_KSA_RefusedJournalKeepsOthers))

_KSA_AskedOncePerJournal(Home) {
	Path := Keystats.today_log_path, Other := Home.Root . "\other.log"
	Calls := 0
	Journal := () => (Calls += 1, Map("ok", true))
	try {
		OpenVault_Attach()
		KL_SetAside_TakeBack(Path, Journal)
		AssertEqual(0, Calls, "no row, nothing to write")
		AssertEqual("none", _KSA_Kept(Path))
		; Written behind the owner's back: a finished pass does not read the file again.
		FileAppend(_KSA_Sealed("first") . "`n", Path . ".sealed", "UTF-8-RAW")
		KL_SetAside_TakeBack(Path, Journal)
		AssertEqual(0, Calls, "a finished pass is not repeated")
		KL_SetAside_Keep(Path, ["not json"])
		KL_SetAside_TakeBack(Path, Journal)
		AssertEqual(1, Calls, "other rows set aside start a new pass")
		FileAppend(_KSA_Sealed("second") . "`n", Other . ".sealed", "UTF-8-RAW")
		KL_SetAside_TakeBack(Other, Journal)
		AssertEqual(2, Calls, "another journal has its own rows")
	} finally OpenVault_Detach()
}
Test("Rows set aside: a journal is asked once until other rows are kept (set-aside-rows)",
	JournalHome_Run.Bind(_KSA_AskedOncePerJournal))

; The ordinary pass asks for them itself, or a row kept while the vault was closed
; would never reach the statistics.
_KSA_AnOrdinaryPassGivesBack(Home) {
	OpenVault_Attach()
	try {
		KL_SetAside_Keep(Keystats.today_log_path, [_KL_JournalEncodeDefault(JournalHome_Entry(41))])
		Critical("Off")
		Result := KL_IngestOnce()
		AssertEqual("1 1 none 0", Result["ok"] . " " . Result["eof"] . " " . Result.Get("reason", "none") . " " . A_IsCritical, "and the keyboard is not held after it")
		AssertEqual("", _KSA_Kept(Keystats.today_log_path), "the row left the file")
		AssertTrue(InStr(FileRead(Keystats.data_sql_path, "UTF-8"), "100") > 0, "for the statistics")
	} finally OpenVault_Detach()
	End := FileGetSize(Keystats.today_log_path), Idle := KL_IngestOnce()
	AssertEqual("already_current " . End, Idle["reason"] . " " . Idle["committed_offset"], "the next one says how far it read")
}
Test("Rows set aside: an ordinary pass gives them back (set-aside-rows)",
	JournalHome_Run.Bind(_KSA_AnOrdinaryPassGivesBack))
