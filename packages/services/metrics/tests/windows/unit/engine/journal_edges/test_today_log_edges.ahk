; tests/unit/metrics/engine/journal_edges/test_today_log_edges.ahk

; ==============================================================================
; MODULE: Today's Journal Edge Tests
; DESCRIPTION:
; The writer of today.log across days, the lines its reader frames, the texts its
; rows seal and the answers of the handoff that writes the pending events.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/open_vault.ahk
#Include %A_ScriptDir%/support/metrics/refusal.ahk

_KTE_Writer(Home) {
	First := KL_OpenTodayFh()
	AssertTrue(KL_OpenTodayFh() == First, "one writer stays open the whole day")
	Keystats._today_fh_date := "2000-01-01"
	Second := KL_OpenTodayFh()
	AssertFalse(Second == First, "another day opens the file again")
	AssertEqual(KL_Today(), Keystats._today_fh_date)
	AssertTrue(KL_OpenTodayFh() == Second)
	AssertTrue(KL_CloseTodayFh())
	AssertTrue(KL_CloseTodayFh(), "closing twice is no refusal")
	FileOpen(Keystats.today_log_path, "a-rwd").Close()
	FileAppend("torn", Keystats.today_log_path, "UTF-8-RAW")
	AssertRefused("ValueError", "incomplete final record", KL_OpenTodayFh)
	FileOpen(Keystats.today_log_path, "a-rwd").Close()
	FileAppend("`n", Keystats.today_log_path, "UTF-8-RAW")
	AssertEqual(FileGetSize(Keystats.today_log_path), KL_OpenTodayFh().Pos)
	KL_CloseTodayFh()
	FileDelete(Keystats.today_log_path)
	FileAppend("", Keystats.today_log_path, "UTF-8")
	AssertTrue(IsObject(KL_OpenTodayFh()), "a file that holds its mark only is empty")
	KL_CloseTodayFh()
	FileDelete(Keystats.today_log_path)
	FileAppend("x`n", Keystats.today_log_path, "UTF-16")
	AssertRefused("ValueError", "UTF-8", KL_OpenTodayFh)
	JournalHome_ForgetLines(Home)
	AssertFalse(KL_FlushTodayFh(0))
	AssertEqual(1, JournalHome_Logged(Home, "stable-storage flush failed"))
}
Test("Today's journal: one writer a day, on whole records (today-log-edges)", JournalHome_Run.Bind(_KTE_Writer))

_KTE_Decode(Seen, Line) {
	Seen.Push(Line)
	return KL_JsonDecode(Line)
}

_KTE_Framing(Home) {
	Path := Home.Root . "\lines.log"
	One := '{"type":"a"}', Two := '{"type":"b","n":"é"}'
	FileAppend(One . "`r`n`r`n`n" . Two . "`n" . '{"x":1}' . "`n", Path, "UTF-8-RAW")
	Whole := FileGetSize(Path)
	FileAppend('{"type":"torn"', Path, "UTF-8-RAW")
	Seen := []
	Read := _KL_JournalReadLines(Path, 0, 10, _KTE_Decode.Bind(Seen))
	AssertTrue(Read["ok"])
	AssertEqual(3, Seen.Length, "blank lines are not decoded")
	AssertEqual(One, Seen[1], "a line end of either form is no part of the line")
	AssertEqual(Two, Seen[2])
	AssertEqual(2, Read["entries"].Length, "a row without a type is no event")
	AssertEqual("é", Read["entries"][2]["n"])
	AssertEqual(Whole, Read["offset"], "a torn end waits for its line end")
	AssertFalse(Read["eof"])
	Read := _KL_JournalReadLines(Path, 0, 3, KL_JsonDecode)
	AssertEqual(StrLen(One) + 5, Read["offset"], "a blank line counts as work done")
	AssertEqual(1, Read["entries"].Length)
	Read := _KL_JournalReadLines(Path, Read["offset"], 1, KL_JsonDecode)
	AssertEqual("b", Read["entries"][1]["type"], "the next read starts where the last one stopped")
	for Offset in [1, -1, FileGetSize(Path) + 1, "0"]
		_KTE_Unread(_KL_JournalReadLines(Path, Offset, 10, KL_JsonDecode), Offset)
	AssertEqual(4, JournalHome_Logged(Home, "Cannot read today.log for ingest"))
	_KTE_Unread(_KL_JournalReadLines(Path . ".none", 4, 10, KL_JsonDecode), 4)
	Read := _KL_JournalReadLines(Path . ".none", 0, 10, KL_JsonDecode)
	AssertTrue(Read["ok"] && Read["eof"])
	AssertEqual(0, Read["offset"])
	AssertEqual(0, Read["entries"].Length)
	AssertRefused("TypeError", "decoder", () => _KL_JournalReadLines(Path, 0, 10, 0))
}
_KTE_Unread(Read, Offset) {
	AssertEqual("0 0", Read["ok"] . " " . Read["eof"], "offset " . Offset)
	AssertEqual(Offset, Read["offset"])
	AssertEqual(0, Read["entries"].Length)
}
Test("Today's journal: its reader frames whole lines (today-log-edges)", JournalHome_Run.Bind(_KTE_Framing))

_KTE_Truncate(Path, Line) {
	FileOpen(Path, "w").Close()
	return KL_JsonDecode(Line)
}

_KTE_LongAndShrinking(Home) {
	Path := Home.Root . "\long.log"
	; Longer than one read of the file, and not a multiple of it.
	Long := ""
	loop 3000
		Long .= "0123456789é0123456789012345678901234567890"
	Row := '{"type":"a"}' . "`n"
	FileAppend(Row . '{"type":"b","text":"' . Long . '"}' . "`n" . Row, Path, "UTF-8")
	Read := _KL_JournalReadLines(Path, 0, 10, KL_JsonDecode)
	AssertEqual(3, Read["entries"].Length)
	AssertTrue(Read["entries"][2]["text"] == Long, "a long row is read whole")
	AssertTrue(Read["eof"])
	AssertEqual(FileGetSize(Path), Read["offset"])
	Read := _KL_JournalReadLines(Path, 0, 10, _KTE_Truncate.Bind(Path))
	_KTE_Unread(Read, 0)
	AssertEqual(1, JournalHome_Logged(Home, "no forward progress"), "a file cut while it is read ends the reading")
}
Test("Today's journal: a long row is whole, a file cut meanwhile is refused (today-log-edges)",
	JournalHome_Run.Bind(_KTE_LongAndShrinking))

_KTE_SealedFields() {
	Plain := Map("type", "typing", "text", "clear")
	AssertTrue(KL_JournalSealEntry(Plain) == Plain, "a closed vault seals nothing")
	OpenVault_Attach()
	try {
		for Kind, Fields in KL_JOURNAL_SEALED_FIELDS {
			Entry := Map("type", Kind, "app", "fixture.exe")
			for Name in Fields
				Entry[Name] := KL_JOURNAL_JSON_FIELDS.Has(Name) ? [[Name, 1]] : "secret " . Name
			Sealed := KL_JournalSealEntry(Entry)
			AssertEqual(1, Sealed["_sealed"], Kind)
			AssertEqual("fixture.exe", Sealed["app"])
			AssertFalse(Entry.Has("_sealed"), "the event in memory is not touched")
			for Name in Fields {
				AssertTrue(KL_Enc_IsEncrypted(Sealed[Name]), Kind . " " . Name)
				AssertEqual(InStr(" events predictions all_predictions ", " " . Name . " ") ? '[["' . Name . '",1]]' : "secret " . Name, KL_Enc_Decrypt(Sealed[Name]))
			}
			Opened := KL_JournalUnsealEntry(Sealed)
			AssertFalse(Opened.Has("_sealed"))
			AssertEqual(KL_JsonEncode(Entry), KL_JsonEncode(Opened), Kind)
		}
		Open := Map("type", "shortcut", "key", "Ctrl+C")
		AssertTrue(KL_JournalSealEntry(Open) == Open, "a row without a text stays as it is")
		Empty := KL_JournalSealEntry(Map("type", "typing", "text", ""))
		AssertEqual("", Empty["text"])
		AssertEqual(1, Empty["_sealed"])
		Closed := KL_JournalSealEntry(Map("type", "typing", "text", "secret"))
	} finally OpenVault_Detach()
	AssertRefused("Error", "field text cannot be opened on this machine", () => KL_JournalUnsealEntry(Closed))
}
Test("Today's journal: every text of a row is sealed and opened (today-log-edges)", _KTE_SealedFields)

_KTE_SealedNames() {
	Names := ""
	for Kind, Fields in KL_JOURNAL_SEALED_FIELDS
		for Name in Fields
			Names .= Kind . "." . Name . " "
	Rewrite := "trigger replacement", Prediction := "context prediction predictions all_predictions deleted_text"
	Expected := ""
	for Kind, Listed in Map("typing", "text rich_text events", "hotstring", Rewrite, "hotstring_suggested", Rewrite,
		"hotstring_dismissed", Rewrite, "hotstring_near_miss", Rewrite, "manual_typed_known_trigger", Rewrite,
		"new_trigger_candidate", "word", "trigger_halflife", "trigger", "llm_generation", Prediction,
		"llm_suggested", Prediction, "llm_dismissed", Prediction, "llm_accepted", Prediction)
		for Name in StrSplit(Listed, " ")
			Expected .= Kind . "." . Name . " "
	AssertEqual(Expected, Names)
}
Test("Today's journal: the texts to seal, by event (today-log-edges)", _KTE_SealedNames)

_KTE_Handoff(Home) {
	Entry := JournalHome_Entry(10)
	Fh := FileOpen(Home.Root . "\handoff.log", "a", "UTF-8-RAW")
	try _KTE_HandoffAnswers(Home, Entry, Fh)
	finally Fh.Close()
}
_KTE_HandoffAnswers(Home, Entry, Fh) {
	Port := Map("owner", KL_JournalOwner(), "open", (*) => Fh, "encode", (E) => "row " . E["_event_id"])
	Answer := (Name, Value) => _KTE_Refusal(Port, Entry, Name, Value)
	AssertEqual("open_failed", Answer("open", _KTE_Throws))
	AssertEqual("open_failed", Answer("position", (*) => -1))
	AssertEqual("open_failed", Answer("position", (*) => "0"))
	AssertEqual(3, JournalHome_Logged(Home, "Cannot open today.log for durable handoff"))
	AssertEqual("append_failed", Answer("append", (*) => false))
	AssertEqual("append_failed", Answer("encode", _KTE_Throws))
	AssertEqual(2, JournalHome_Logged(Home, "batch retained (rollback=1, error_type=Error, accepted_lines=0"))
	AssertEqual("flush_failed", Answer("flush", _KTE_RefusesFirst()))
	AssertEqual("flush_failed", Answer("flush", _KTE_ThrowsFirst()))
	AssertEqual(2, JournalHome_Logged(Home, "Journal flush failed; batch retained (rollback=1, queued_lines=1"))
	AssertEqual(0, Fh.Length, "a refused batch leaves no byte")
	Token := Port["owner"].Acquire()
	AssertEqual("journal_busy", _KTE_Refusal(Port, Entry))
	Port["owner"].Release(Token)
	Keystats._pending_entries := [Entry]
	Result := _KL_JournalPendingEntries(Port)
	AssertEqual("1 1", Result["ok"] . " " . Result["journaled"])
	AssertEqual("row 10`n", FileRead(Home.Root . "\handoff.log", "UTF-8"))
}
_KTE_Refusal(Port, Entry, Name := "", Value := 0) {
	; A line said twice in a row would be withheld as a repeat.
	global _LOGGER_DEDUP_KEY := ""
	Keystats._pending_entries := [Entry]
	Changed := Port.Clone()
	if Name != ""
		Changed[Name] := Value
	Result := _KL_JournalPendingEntries(Changed)
	AssertEqual("0 0", Result["ok"] . " " . Result["journaled"], Name)
	AssertEqual(1, Keystats._pending_entries.Length)
	AssertTrue(Keystats._pending_entries[1] == Entry, "the event waits in memory")
	return Result["reason"]
}
_KTE_Throws(*) {
	throw Error("refused")
}
_KTE_RefusesFirst() {
	Calls := 0
	return (*) => (Calls += 1) > 1
}
_KTE_ThrowsFirst() {
	Calls := 0
	return (*) => (Calls += 1) > 1 ? true : _KTE_Throws()
}
Test("Today's journal: a refused handoff names its step and keeps the event (today-log-edges)",
	JournalHome_Run.Bind(_KTE_Handoff))

_KTE_ExitAnswers(Home) {
	Reason := "before"
	AssertTrue(KL_FlushShutdownReady(0, (*) => true, &Reason))
	AssertEqual("", Reason)
	AssertFalse(KL_FlushShutdownReady(0, _KTE_Throws, &Reason))
	AssertEqual("buffer_flush_failed", Reason)
	Token := _KL_JournalOwnerFor().Acquire()
	AssertFalse(KL_FlushShutdownReady(0, (*) => true, &Reason))
	AssertEqual("journal_busy", Reason)
	_KL_JournalOwnerFor().Release(Token)
	Settling := ""
	for Name in ["flush_in_progress", "sql_append_in_progress", "journal_busy", "buffer_flush_failed", "sql_append_debt", ""]
		Settling .= KL_FlushRefusalSettles(Name) ? 1 : 0
	AssertEqual("111000", Settling, "only what is under way settles by itself")
	Said := ""
	Await := (Deadline, Settled) => KL_AwaitFlushHandoff((*) => (Said .= "settled "), (*) => (Said .= "expired "),
		Deadline, 100, (Fn, Ms) => (Said .= "armed" . Ms . " "), , Settled)
	Await(A_TickCount + 60000, (*) => true), Await(A_TickCount + 60000, (*) => false), Await(A_TickCount, (*) => false)
	AssertEqual("settled armed100 expired ", Said)
}
Test("Today's journal: the exit is told what still holds it (today-log-edges)", JournalHome_Run.Bind(_KTE_ExitAnswers))

; A row is recorded in clear rather than lost, and then nothing says it is sealed.
_KTE_VaultThatCannotSeal() {
	global KL_VAULT_FolderKey
	OpenVault_Attach()
	Key := KL_VAULT_FolderKey, Entry := Map("type", "typing", "text", "typed")
	try {
		KL_VAULT_FolderKey := Buffer(3, 0)
		AssertTrue(KL_JournalSealEntry(Entry) == Entry)
	} finally {
		KL_VAULT_FolderKey := Key
		OpenVault_Detach()
	}
}
Test("Today's journal: a vault that cannot seal leaves the row as it is (today-log-edges)", _KTE_VaultThatCannotSeal)

_KTE_GivenBackInOrder(Home) {
	Keystats._pending_entries := ["typed meanwhile"]
	_KL_JournalRestoreSnapshot(["first", "second", "third"])
	Order := ""
	for Entry in Keystats._pending_entries
		Order .= Entry . ", "
	AssertEqual("first, second, third, typed meanwhile, ", Order)
}
Test("Today's journal: rows that could not be written come back in their order (today-log-edges)",
	JournalHome_Run.Bind(_KTE_GivenBackInOrder))
