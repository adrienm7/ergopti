; tests/unit/metrics/engine/reader_edges/test_ngram_edges.ahk

; ==============================================================================
; MODULE: N-gram Projection Edge Tests
; DESCRIPTION:
; The exact limits of the n-gram projection: a read without bounds, the size of
; a live update, a later day than today, the version of two folders that differ
; by one name, and the saved read's own name.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk
#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("N-gram edges: a contract names its saved read, once (ngram-edge-saved-name)", ChildCases_Run.Bind("reader\studio_format_body.ahk", 1))

_RXN_Token(Db, Table, Day, Token) {
	ReaderStore_Put(Db, Table, "device_id", "pc", "date", Day, "app", "a.exe", "token", Token, "c", 1, "td", 0, "cd", 0, "e", 0, "esrc_json", "{}")
}

; The tokens of one slot, one space after each.
_RXN_Tokens(Slot) {
	Text := ""
	for Token in Slot
		Text .= Token . " "
	return Text
}

; Runs a check with today's date, again when midnight passes meanwhile.
_RXN_WithToday(Check) {
	loop {
		Today := FormatTime(, "yyyy-MM-dd")
		try {
			Check(Today)
			return
		} catch Error as Err {
			if Today == FormatTime(, "yyyy-MM-dd")
				throw Err
		}
	}
}





; ========================
; ========================
; ======= 1/ Range =======
; ========================
; ========================

_RXN_NoBounds(Db, Lines) {
	; An unreadable date sorts after every real one; without a bound it is kept.
	for Day in ["2026-03-04", "unknown"]
		_RXN_Token(Db, "ngram_words", Day, Day)
	AssertEqual("2026-03-04 unknown ", _RXN_Tokens(KLR_ReadNgrams(Db)["w"]))
	AssertEqual("2026-03-04 unknown ", _RXN_Tokens(JsonParse(KLR_BuildNgramsJson(Db))["w"]))
}
Test("N-gram edges: a read without bounds leaves no day out (ngram-edge-no-bounds)", ReaderStore_Run.Bind(_RXN_NoBounds))

_RXN_Later(Db, Lines) {
	Check(Today) {
		SQLite_Exec(Db, "DELETE FROM ngram_words;")
		for Day, Token in Map(KLR_PrevDay(Today), "before", Today, "now", "9999-12-31", "later")
			_RXN_Token(Db, "ngram_words", Day, Token)
		for Read in [KLR_ReadRangeSplitToday, (Args*) => JsonParse(KLR_BuildRangeSplitTodayJson(Args*))] {
			AssertEqual("before ", _RXN_Tokens(Read(Db)["historical"]["w"]), "a later day is in no range that did not ask for it")
			AssertEqual("later ", _RXN_Tokens(Read(Db, Today, "9999-12-31")["historical"]["w"]))
		}
	}
	_RXN_WithToday(Check)
}
Test("N-gram edges: a later day is read only when asked for (ngram-edge-later-day)", ReaderStore_Run.Bind(_RXN_Later))

_RXN_LongTokens(Db, Lines) {
	for Table in ["ngram_pentagrams", "ngram_hexagrams", "ngram_heptagrams"]
		_RXN_Token(Db, Table, "2026-03-04", "long")
	for Read in [KLR_ReadRangeSplitToday, (Args*) => JsonParse(KLR_BuildRangeSplitTodayJson(Args*))]
		for Apps in [["a.exe"], unset] {
			Bucket := Read(Db, "", "", Apps?, "2026-03-04")["today"]["a.exe"]
			AssertEqual("1 1 1", Bucket["pg"].Count . " " . Bucket["hx"].Count . " " . Bucket["hp"].Count, "a whole read holds today's longest sequences")
		}
}
Test("N-gram edges: a whole read holds the longest sequences of today (ngram-edge-long)", ReaderStore_Run.Bind(_RXN_LongTokens))

_RXN_LiveSize(Db, Lines) {
	Check(Today) {
		SQLite_Exec(Db, "DELETE FROM ngram_words;")
		AssertTrue(SQLite_Exec(Db, "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<501) INSERT INTO ngram_words "
			. "(device_id,date,app,token,c,td,cd,e,esrc_json) SELECT 'pc','" . Today . "','a.exe','w'||i,i,0,0,0,'{}' FROM n;"))
		Words := KLR_ReadRangeSplitTodayFast(Db)["today"]["a.exe"]["w"]
		AssertEqual("500 0", Words.Count . " " . Words.Has("w1"), "the rarest token is left out")
	}
	_RXN_WithToday(Check)
}
Test("N-gram edges: a live update holds five hundred tokens (ngram-edge-live-size)", ReaderStore_Run.Bind(_RXN_LiveSize))





; =========================
; =========================
; ======= 2/ Studio =======
; =========================
; =========================

_RXN_NoLetters(Db, Lines) {
	Contract := KLR_StudioContract().Clone(), Kept := []
	for Family in Contract["families"]
		if Family["code"] != "c"
			Kept.Push(Family)
	Contract["families"] := Kept
	_RXN_Token(Db, "ngram_bigrams", "2026-03-04", "ab")
	Read := JsonParse(KLR_BuildStudioNgramsJson(Db, Contract))
	AssertEqual("0 0 1", Read["total"] . " " . Read["final"]["total"] . " " . Read["bigrams"]["ab"], "the total counts letters alone")
}
Test("N-gram edges: without letters the total is nothing (ngram-edge-no-letters)", ReaderStore_Run.Bind(_RXN_NoLetters))

_RXN_Stamp(Home) {
	Stamp(Name, Size) {
		loop files Home.Root . "*", "F"
			FileDelete(A_LoopFilePath)
		FileAppend(Format("{:0" . Size . "}", 0), Home.Root . Name, "UTF-8-RAW")
		FileSetTime("20260304101112", Home.Root . Name, "M")
		return KLR_StudioStoreStamp(Home.Root)
	}
	AssertEqual(Stamp("x1", 2), Stamp("x1", 2))
	AssertFalse(Stamp("x", 12) == Stamp("x1", 2), "a name and a size never run together")
}
Test("N-gram edges: a renamed and shortened file is another version (ngram-edge-stamp)", ReaderHome_Run.Bind(_RXN_Stamp))
