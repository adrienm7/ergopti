; tests/unit/metrics/engine/journal_edges/test_recovery_refusals.ahk

; ==============================================================================
; MODULE: Journal Recovery Refusal Tests
; DESCRIPTION:
; A recovery that stops halfway is never taken for a whole one: numbers read from
; a part of a file, a record that could not be ended, a day that could not be
; changed, and a privacy rule that can no longer be read.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk

; Runs Read over a file of ten bytes of which Windows gives what Answers says.
_KRR_HalfRead(Home, Read, Answers) {
	Path := Home.Root . "\half.sql", Closed := 0, Refusal := "none"
	FSDelete(Path), FileAppend("0123456789", Path, "UTF-8-RAW")
	File := {Length: 10, Pos: 0, Seek: (*) => true, Close: (*) => Closed += 1}
	for Name, Answer in Answers
		File.DefineProp(Name, Answer)
	try StandIns_Run([FileOpen, (*) => File], () => Read(Path))
	catch Error as Err
		Refusal := Err.Message
	return Refusal . ", closed " . Closed
}

_KRR_Numbers(Home) {
	Sql := (Path) => KL_RecoverSqlEventId(Path, "'d'")
	Text := (Path) => _KL_ReadRecoveryText(Path)
	AssertEqual("SQL identity recovery source was not completely read, closed 1",
		_KRR_HalfRead(Home, Sql, Map("Read", {Value: (*) => ""})), "a read that goes no further")
	Halfway := "Event identity recovery source was not completely read, closed 1"
	AssertEqual(Halfway, _KRR_HalfRead(Home, Text, Map("RawRead", {Value: (*) => 4})), "a part of the file")
	Lengths := [10, 12]
	AssertEqual(Halfway, _KRR_HalfRead(Home, Text, Map("RawRead", {Value: (*) => 10}, "Length", {Get: (*) => Lengths.RemoveAt(1)})),
		"a file that grew meanwhile")
}
Test("Recovery refusals: a number is never drawn from half a file (recovery-numbers)", JournalHome_Run.Bind(_KRR_Numbers))

_KRR_TornRecord(Home) {
	Path := Keystats.today_log_path, Torn := '{"cut'
	FileAppend(Torn, Path, "UTF-8-RAW")
	StandIns_Run([_FSWriteUtf8Bytes, (*) => false], () => KL_EndTornRecord(Path))
	AssertEqual(Torn, FileRead(Path, "UTF-8"))
	AssertEqual("1 0", JournalHome_Logged(Home, "could not be ended: the line end was not written.") . " "
		. JournalHome_Logged(Home, "it was ended"), "the failure is said, not a success")
	KL_EndTornRecord(Path)
	AssertEqual(Torn . "`n", FileRead(Path, "UTF-8"), "and the next start can end it")
}
Test("Recovery refusals: a record that cannot be ended is said (recovery-torn)", JournalHome_Run.Bind(_KRR_TornRecord))

_KRR_DayChange(Home) {
	Refuse(*) {
		throw Error("the day stays")
	}
	Keystats.rollover_pending := {}, Refusal := ""
	try StandIns_Run([_KL_RolloverResume, Refuse], () => _KL_JournalEnter())
	catch Error as Err
		Refusal := Err.Message
	AssertEqual("the day stays", Refusal, "the caller is told")
	Keystats.rollover_pending := 0
	Scope := _KL_JournalEnter()
	AssertTrue(IsObject(Scope), "and the journal is free for the next row")
	_KL_JournalLeave(Scope)
}
Test("Recovery refusals: a change of day that raises frees the journal (recovery-day)", JournalHome_Run.Bind(_KRR_DayChange))

_KRR_PrivacyRule() {
	Before := _KL_CaptureLlmJournalPrivacy(), Rule := MetricsFilters.private_browsing
	AssertTrue(_KL_LlmJournalPrivacyStillCurrent(Before), "control: nothing changed")
	MetricsFilters.DeleteProp("private_browsing")
	try AssertFalse(_KL_LlmJournalPrivacyStillCurrent(Before), "a text of the AI is not kept on a rule nobody can read")
	finally MetricsFilters.private_browsing := Rule
}
Test("Recovery refusals: an unreadable privacy rule keeps nothing (recovery-privacy)", _KRR_PrivacyRule)
