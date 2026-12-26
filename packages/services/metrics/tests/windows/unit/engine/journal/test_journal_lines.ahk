; tests/unit/metrics/engine/journal/test_journal_lines.ahk

; ==============================================================================
; MODULE: Journal Line Tests
; DESCRIPTION:
; Which lines of today.log a read takes, where it stops, and what it refuses: a
; whole line is read once, an unfinished one waits, and a place that is not the
; start of a line is refused rather than guessed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/open_vault.ahk

_KJL_Write(Text, Encoding := "UTF-8-RAW") {
	if FileExist(Keystats.today_log_path)
		FileDelete(Keystats.today_log_path)
	FileAppend(Text, Keystats.today_log_path, Encoding)
}

_KJL_Read(Offset := 0, Limit := 100) {
	return _KL_JournalReadLines(Keystats.today_log_path, Offset, Limit, KL_JsonDecode)
}

_KJL_Line(Id, Tail := "`n") => '{"type":"shortcut","_event_id":' . Id . '}' . Tail

_KJL_Ids(Read) {
	Ids := ""
	for Entry in Read["entries"]
		Ids .= Entry["_event_id"] . " "
	return Trim(Ids)
}

_KJL_Places(Home) {
	for Encoding, Mark in Map("UTF-8", 3, "UTF-8-RAW", 0) {
		First := _KJL_Line(1), Second := _KJL_Line(2, "`r`n"), Open := _KJL_Line(3, "")
		_KJL_Write(First . Second . Open, Encoding)
		Read := _KJL_Read()
		AssertTrue(Read["ok"])
		AssertEqual("1 2", _KJL_Ids(Read))
		AssertEqual(Mark + StrLen(First . Second), Read["offset"], "an unfinished line waits")
		AssertFalse(Read["eof"])
		Read := _KJL_Read(0, 1)
		AssertEqual("1", _KJL_Ids(Read))
		AssertEqual(Mark + StrLen(First), Read["offset"])
		AssertFalse(Read["eof"], "a line is left")
		AssertEqual("2", _KJL_Ids(_KJL_Read(Mark + StrLen(First))))
		AssertEqual("1 2", _KJL_Ids(_KJL_Read(Mark)), "the first line starts after the mark of the file")
		FileAppend("`n", Keystats.today_log_path, "UTF-8-RAW")
		Read := _KJL_Read(Read["offset"], 2)
		AssertEqual("2 3", _KJL_Ids(Read), "the finished line is read")
		AssertTrue(Read["eof"], "a limit met on the last line is the end")
	}
}
Test("Journal lines: a read takes whole lines from the place reached (journal-lines)",
	JournalHome_Run.Bind(_KJL_Places))

_KJL_NotEvents(Home) {
	Zero := FileOpen(Keystats.today_log_path, "w", "UTF-8-RAW")
	Bytes := Buffer(3, 0)
	NumPut("UChar", 0x61, Bytes, 0), NumPut("UChar", 0x0A, Bytes, 2)
	Zero.RawWrite(Bytes), Zero.Close()
	Before := FileGetSize(Keystats.today_log_path)
	FileAppend("`n`r`nnot json`n[1]`n" . '{"_event_id":4}' . "`n" . _KJL_Line(5), Keystats.today_log_path, "UTF-8-RAW")
	Read := _KJL_Read()
	AssertEqual("5", _KJL_Ids(Read), "only an event is read")
	AssertTrue(Read["eof"])
	AssertEqual(FileGetSize(Keystats.today_log_path), Read["offset"], "the other lines are passed over")
	Read := _KJL_Read(0, 2)
	AssertEqual(Before + 1, Read["offset"], "each line counts, whatever it holds")
}
Test("Journal lines: a line that is no event is passed over (journal-lines)",
	JournalHome_Run.Bind(_KJL_NotEvents))

_KJL_RefusedPlaces(Home) {
	Read := _KJL_Read()
	AssertTrue(Read["ok"] && Read["eof"], "no journal yet: nothing to read")
	AssertEqual(0, Read["offset"])
	AssertEqual(0, Read["entries"].Length)
	_KJL_Refuses(Home, 1, "exceeds missing journal")
	_KJL_Write(_KJL_Line(1) . _KJL_Line(2))
	Size := FileGetSize(Keystats.today_log_path)
	_KJL_Refuses(Home, -1, "nonnegative byte offset")
	_KJL_Refuses(Home, "0", "nonnegative byte offset")
	_KJL_Refuses(Home, Size + 1, "exceeds journal length")
	_KJL_Refuses(Home, StrLen(_KJL_Line(1)) - 1, "not at a record boundary")
	_KJL_Refuses(Home, StrLen(_KJL_Line(1)) + 1, "not at a record boundary")
	Read := _KJL_Read(Size)
	AssertTrue(Read["ok"] && Read["eof"])
	AssertEqual(Size, Read["offset"])
	AssertThrows(() => _KL_JournalReadLines(Keystats.today_log_path, 0, 1, "KL_JsonDecode"))
	AssertThrows(() => _KL_JournalReadLines(Keystats.today_log_path, 0, 1, 0))
}
_KJL_Refuses(Home, Offset, Reason) {
	JournalHome_ForgetLines(Home)
	Read := _KJL_Read(Offset)
	AssertFalse(Read["ok"], Reason)
	AssertFalse(Read["eof"], Reason)
	AssertEqual(Offset, Read["offset"], "the place stays the caller's")
	AssertEqual(0, Read["entries"].Length)
	AssertEqual(1, JournalHome_Logged(Home, Reason))
	try FileOpen(Keystats.today_log_path, "r-rwd").Close()
	catch
		AssertFalse(FileExist(Keystats.today_log_path), "a refused read keeps no handle")
}
Test("Journal lines: a place that starts no line is refused (journal-lines)",
	JournalHome_Run.Bind(_KJL_RefusedPlaces))

_KJL_Identities(Home) {
	for Bad in ['"7"', "true", "null"] {
		_KJL_Write(_KJL_Line(1) . '{"type":"typing","_event_id":' . Bad . '}' . "`n")
		JournalHome_ForgetLines(Home)
		Read := _KL_ReadJournalEvents(Keystats.today_log_path, 0, 100)
		AssertFalse(Read["ok"], Bad . " is no identity")
		AssertFalse(Read["eof"])
		AssertEqual(0, Read["offset"])
		AssertEqual(0, Read["entries"].Length)
		AssertEqual(1, JournalHome_Logged(Home, "identity is not a JSON number"))
	}
	_KJL_Write('{"_event_id":"7"}' . "`n" . '{"type":"typing","text":"a"}' . "`n")
	Read := _KL_ReadJournalEvents(Keystats.today_log_path, 0, 100)
	AssertTrue(Read["ok"], "only an event has an identity to refuse")
	AssertEqual(1, Read["entries"].Length, "an event without one is read")
}
Test("Journal lines: an identity that is no number stops the read (journal-lines)",
	JournalHome_Run.Bind(_KJL_Identities))

_KJL_SealedForms(Home) {
	Kinds := Map("hotstring", ["trigger", "replacement"], "hotstring_suggested", ["trigger", "replacement"],
		"hotstring_dismissed", ["trigger", "replacement"], "hotstring_near_miss", ["trigger", "replacement"],
		"manual_typed_known_trigger", ["trigger", "replacement"], "new_trigger_candidate", ["word"],
		"trigger_halflife", ["trigger"], "typing", ["text", "rich_text"],
		"llm_generation", ["context", "prediction", "deleted_text"],
		"llm_suggested", ["context", "prediction", "deleted_text"],
		"llm_dismissed", ["context", "prediction", "deleted_text"],
		"llm_accepted", ["context", "prediction", "deleted_text"])
	OpenVault_Attach()
	try {
		for Kind, Names in Kinds {
			Entry := Map("type", Kind, "_event_id", 5, "app", "fixture.exe")
			for Name in Names
				Entry[Name] := "zq-" . Name
			Lists := Kind = "typing" ? ["events"] : InStr(Kind, "llm_") ? ["predictions", "all_predictions"] : []
			for Name in Lists
				Entry[Name] := ["zq-" . Name]
			Line := _KL_JournalEncodeDefault(Entry)
			AssertFalse(InStr(Line, "zq-"), Kind . " leaves no text in clear")
			AssertContains(Line, "fixture.exe", "the application stays readable")
			Back := KL_JournalUnsealEntry(KL_JsonDecode(Line))
			for Name in Names
				AssertEqual("zq-" . Name, Back[Name], Kind)
			for Name in Lists
				AssertEqual("zq-" . Name, Back[Name][1], Kind)
			AssertFalse(Back.Has("_sealed"))
		}
		Other := JournalHome_Entry(6)
		AssertTrue(KL_JournalSealEntry(Other) == Other, "an event without a text is written as it is")
		Empty := KL_JournalSealEntry(Map("type", "typing", "text", ""))
		AssertEqual("", Empty["text"])
		AssertEqual("", KL_JournalUnsealEntry(Empty)["text"], "an empty text reads back empty")
	} finally OpenVault_Detach()
	AssertEqual("text", KL_JournalSealEntry("text"))
	AssertEqual("text", KL_JournalUnsealEntry("text"))
}
Test("Journal lines: under an open vault every text of an event is sealed (journal-lines)",
	JournalHome_Run.Bind(_KJL_SealedForms))

_KJL_LineBreaks(Home) {
	Keystats._pending_entries := [Map("type", "typing", "_event_id", 1, "text", "a`r`nb"),
		Map("type", "typing", "_event_id", 2, "text", "c")]
	Result := _KL_JournalPendingEntries()
	AssertTrue(Result["ok"])
	AssertEqual(2, Result["journaled"])
	Read := _KJL_Read()
	AssertEqual("1 2", _KJL_Ids(Read), "a text over two lines is one line of the journal")
	AssertEqual("a`r`nb", Read["entries"][1]["text"])
	Result := _KL_JournalPendingEntries()
	AssertTrue(Result["ok"], "nothing waits: nothing to do")
	AssertEqual(0, Result["journaled"])
}
Test("Journal lines: a text over several lines stays one event (journal-lines)",
	JournalHome_Run.Bind(_KJL_LineBreaks))
