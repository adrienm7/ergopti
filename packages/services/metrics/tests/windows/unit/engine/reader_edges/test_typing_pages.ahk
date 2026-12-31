; tests/unit/metrics/engine/reader_edges/test_typing_pages.ahk

; ==============================================================================
; MODULE: Reader Typing Pages Tests
; DESCRIPTION:
; The typing rows prepared page by page for a rebuild: where each page starts,
; what a row that lacks a value counts for, what is cleared before a rebuild,
; and what is answered when the store refuses a step.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; ==================================
; ==================================
; ======= 1/ Page after page =======
; ==================================
; ==================================

_RQP_Broken(Text, *) {
	throw Error(Text)
}

; What a call answers with Steps in place, then what is noted and reported.
_RQP_Ask(Home, Call, Steps*) {
	Home.Story := "", ReaderStore_ForgetLines(Home.Lines)
	try Result := StandIns_Run(Steps, Call)
	catch Error as Failure
		Result := "throws " . Failure.Message
	for Line in ReaderLedger_Said(Home.Lines)
		Home.Story .= " // " . RegExReplace(Line, "^.*\[KLReader\] ")
	return "<" . _WKB_Text(Result) . ">" . Home.Story
}

_RQP_Note(Home, Name, Answer := true) => (Args*) => (Home.Story .= " " . Name . _WKB_Text(Args), Answer)

_RQP_Pages(Home) {
	Row(Id) => Map("device_id", "a", "id", Id, "ts", "t", "events_json", "[]")
	Ask(Scoped, Pages*) {
		Rows(Db, Sql) {
			RegExMatch(Sql, "> \((.*?)\)", &After), RegExMatch(Sql, "LIMIT (\d+)", &Limit)
			Home.Story .= " after(" . (After ? After[1] : "") . ")x" . Limit[1]
			return Pages.RemoveAt(1)
		}
		return _RQP_Ask(Home, () => _KLR_PrepareTypingPages(7, 0, true, Scoped, KLWConst.THINK_PAUSE_MS), SQLite_Query, Rows, SQLite_Exec, (*) => true)
	}
	for Scoped in [false, true] {
		AssertEqual("<1> after()x128", Ask(Scoped, []), "no row")
		AssertEqual("<1> after()x128 after('a',8)x128 after('a',9)x128", Ask(Scoped, [Row(7), Row(8)], [Row(9)], []), "each page starts after the one before")
	}
}
Test("Reader typing: each page starts where the one before ended (reader-typing-pages)", ReaderLedger_Build.Bind(_RQP_Pages))

_RQP_Row(Home) {
	Bare := [Map()]
	Normalize(This, Raw, Device, Id, &Clear, &Events) {
		Home.Story .= " row<" . Raw . "|" . Device . "|" . Id . "|" . (IsSet(Clear) ? Clear : "unset") . ">"
		Events := []
		return Device != "" || Id = 0 && Home.Accepts
	}
	Pages() => _KLR_PrepareTypingPages(7, 0, true, false, 100)
	Home.Accepts := false
	AssertEqual("<0> row<||0|>", _RQP_Ask(Home, Pages, SQLite_Query, (*) => Bare, KLR_NormalizeTypingEventsJson, {call: Normalize}), "a row that lacks everything")
	Home.Accepts := true
	Said := _RQP_Ask(Home, Pages, SQLite_Query, (*) => Bare, KLR_NormalizeTypingEventsJson, {call: Normalize},
		_KLR_TypingPauseCounts, _RQP_Broken.Bind("too long"), KLR_CaptureReplayFailure, (Args*) => (Args.Pop(), Home.Story .= " kept" . _WKB_Text(Args)))
	AssertEqual("<0> row<||0|> kept[typing-projection  1 0 unknown too long] // Typing pause projection failed for device= id=0.", Said, "a row that cannot be counted")
}
Test("Reader typing: a row that lacks a value counts for nothing (reader-typing-row)", ReaderLedger_Build.Bind(_RQP_Row))

_RQP_Own(Home) {
	Pause := KLWConst.THINK_PAUSE_MS
	Db := ReaderStore_Open()
	try {
		AssertTrue(KLR_LoadSchema(Db))
		AssertTrue(SQLite_Exec(Db, "CREATE TABLE klr_reader_typing_counts (device_id TEXT NOT NULL, event_id INTEGER NOT NULL, chars INTEGER NOT NULL, "
			. "PRIMARY KEY (device_id, event_id)) WITHOUT ROWID;"))
		AssertTrue(KLR_EnsureTypingProjectionTable(Db))
		AssertEqual("chars INTEGER|device_id TEXT|event_id INTEGER|pauses INTEGER|think_pause_ms INTEGER|think_time_ms INTEGER",
			ReaderLedger_Read(Db, "SELECT name, type FROM pragma_table_info('klr_reader_typing_counts') ORDER BY name;"), "an older store gains its counts")
		for Id, Day in ["2026-03-04", "2026-03-05"]
			ReaderLedger_PutTyping(Db, "pc", Id, Day, "a.exe", ReaderLedger_Keys("ab"))
		AssertTrue(_KLR_PrepareTypingPages(Db, ["2026-03-05"], true), "one day, at the usual pause")
		AssertEqual("2 " . Pause, ReaderLedger_Read(Db, "SELECT event_id, think_pause_ms FROM klr_reader_typing_counts;"))
		AssertFalse(_KLR_PrepareTypingPages(Db, 0, true, false, Pause + 1), "counts at another pause are not the ones asked")
	} finally SQLite_Close(Db)
}
Test("Reader typing: a store of an older version is prepared for one day (reader-typing-older)", ReaderLedger_Build.Bind(_RQP_Own))





; ==============================
; ==============================
; ======= 2/ Refusals ==========
; ==============================
; ==============================

_RQP_Prepare(Home) {
	Prepare(Args*) => () => KLR_PrepareTypingProjection(7, Args*)
	Table := [KLR_EnsureTypingProjectionTable, (*) => true, _KLR_PrepareTypingPages, _RQP_Note(Home, "pages")]
	Pause := KLWConst.THINK_PAUSE_MS, Failed := " // Scoped typing projection failed; discard the private candidate."
	AssertEqual("<0>", _RQP_Ask(Home, Prepare(), KLR_EnsureTypingProjectionTable, (*) => false), "no table")
	AssertEqual("<1> pages[7 0 1 0 " . Pause . "]", _RQP_Ask(Home, Prepare(), Table*), "every day and its payloads")
	Runs(Refused, Answer) => (Db, Sql) => (Home.Story .= " " . (Verb := RegExReplace(Sql, "^(\w+).*$", "$1", , 1)), Verb = Refused ? Answer() : true)
	Broken() => _RQP_Broken("broken")
	Ask(Refused, Answer) => _RQP_Ask(Home, Prepare(["d"], false), SQLite_Exec, Runs(Refused, Answer), Table*)
	AssertEqual("<1> CREATE INSERT pages[7 [d] 0 1 " . Pause . "] DROP", Ask("", Broken), "one day")
	AssertEqual("<0> CREATE" . Failed, Ask("CREATE", Broken), "keys that cannot be listed")
	AssertEqual("<0> CREATE INSERT pages[7 [d] 0 1 " . Pause . "] DROP" . Failed, Ask("DROP", Broken), "keys that stay")
	AssertEqual("<0> CREATE INSERT DROP" . Failed, _RQP_Ask(Home, Prepare(["d"]), SQLite_Exec, Runs("", Broken),
		_KLR_PrepareTypingPages, _RQP_Broken.Bind("broken"), KLR_EnsureTypingProjectionTable, (*) => true), "a page that breaks")
}
Test("Reader typing: a preparation that stops leaves no key behind (reader-typing-prepare)", ReaderLedger_Build.Bind(_RQP_Prepare))

_RQP_Table(Home) {
	Ensure() => KLR_EnsureTypingProjectionTable(7)
	; A store whose temporary rows go to Kept (2: memory), or to disk when Forced.
	Store(Kept, Forced) => (Db, Sql) => InStr(Sql, "temp_store;") ? [Map("temp_store", Kept)] : InStr(Sql, "COUNT") ? [Map("n", 0)]
		: InStr(Sql, "forced_file") ? [Map("forced_file", Forced)] : _RQP_Broken("no columns")
	AssertEqual("<0>", _RQP_Ask(Home, Ensure, SQLite_Query, Store(0, 0), SQLite_Exec, (*) => false), "a store that keeps them on disk")
	AssertEqual("<0> // Typing projection storage initialization failed: SQLite forces temporary payload storage to disk..",
		_RQP_Ask(Home, Ensure, SQLite_Query, Store(2, 1), SQLite_Exec, (*) => true), "a library that always does")
	AssertEqual("<0> // Typing numeric projection migration failed.", _RQP_Ask(Home, Ensure, SQLite_Query, Store(2, 0), SQLite_Exec, (*) => true), "an unknown table")
}
Test("Reader typing: clear text never goes to a disk (reader-typing-memory)", ReaderLedger_Build.Bind(_RQP_Table))

_RQP_Json(Home) {
	Read(Raw) {
		Clear := "-", Events := "-"
		Result := KLR_NormalizeTypingEventsJson(Raw, "pc", 3, &Clear, &Events)
		return Result . "|" . Clear . "|" . (Result ? _WKB_Text(Events) : "")
	}
	AssertEqual("<1|[]|[]>", _RQP_Ask(Home, Read.Bind("{"), KL_JsonDecode, _RQP_Broken.Bind("no JSON")), "a row that is not JSON is left out")
	AssertEqual("<0|sealed|> // Encrypted typing projection decrypt failed for device=pc id=3: bad key.", _RQP_Ask(Home, Read.Bind("sealed"),
		KL_Enc_IsEncrypted, (*) => true, KL_Enc_Decrypt, _RQP_Broken.Bind("bad key")), "a sealed row that does not open")
	Most := 1.7976931348623157e+308, Whole := 0x7FFFFFFFFFFFFFFF
	AssertTrue(_KLR_AddThinkingTime(0, Most) = Most && _KLR_AddThinkingTime(Most, 0) = Most, "the longest time there is")
	AssertEqual(Whole, _KLR_AddThinkingTime(Whole - 1, 1))
	AssertEqual("ValueError: Thinking-time integer sum exceeds its native domain.", ReaderLedger_Refusal(() => _KLR_AddThinkingTime(Whole, "1")))
}
Test("Reader typing: a row that cannot be read is told or left out (reader-typing-json)", ReaderLedger_Build.Bind(_RQP_Json))





; =============================
; =============================
; ======= 3/ Clearing =========
; =============================
; =============================

_RQP_Clear(Home) {
	Cleared(Args*) {
		Names := ""
		Note(Db, Step, Sql) => (Names .= Step . "`n", true)
		StandIns_Run([KLR_ExecAggregateStep, Note], () => KLR_ClearAggregates(7, Args*))
		return Sort(Names)
	}
	Whole := Cleared()
	AssertEqual(27, StrSplit(RTrim(Whole, "`n"), "`n").Length, "every counted table")
	for Name in StrSplit(RTrim(Whole, "`n"), "`n")
		AssertTrue(RegExMatch(Name, "^clear (agg|ngram)_\w+$"), "a step is named after its table: " . Name)
	AssertEqual(Whole, Cleared(["d"], true), "a day counted again clears the same tables")
	Titles(Db, Step, Sql) => (Home.Story .= " " . Step, true)
	AssertEqual("<1> window-titles", _RQP_Ask(Home, () => KLR_RebuildTitleCounts(7), KLR_ExecAggregateStep, Titles))
	AssertEqual("<1> window-title-cap", _RQP_Ask(Home, () => KLR_TrimTitles(7), KLR_ExecAggregateStep, Titles))
	; Without a day, every day is asked for.
	Asked := ""
	for Function in [KLR_ClearAggregates, KLR_RebuildTitleCounts, KLR_TrimTitles, KLR_RebuildAggregates]
		StandIns_Run([KLR_ExecAggregateStep, (*) => true, _KLR_DateScope, (Dates, Column) => (Asked .= _WKB_Text(Dates), ""),
			KLR_RebuildHotstringCounts, (*) => true, KLHotstringUnits.GetMethod("Read"), (*) => true], Function.Bind(7))
	AssertTrue(RegExMatch(Asked, "^0+$"), "no day given is every day: " . Asked)
}
Test("Reader typing: a day counted again starts from nothing (reader-typing-clear)", ReaderLedger_Build.Bind(_RQP_Clear))
