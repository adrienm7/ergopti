; tests/unit/metrics/engine/reader/test_studio_ngrams.ahk

; ==============================================================================
; MODULE: Layout Studio Typing Tests
; DESCRIPTION:
; The « My typing » answer of the layout studio: its counts, when its store has
; changed, and which saved answer is shown again.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk

; What a call is refused with, "" when it answered; the product's name before
; « Studio » is left out.
_KSN_Refusal(Callback) {
	try Callback()
	catch Error as Err
		return Type(Err) . ": " . RegExReplace(Err.Message, "\w+ Studio ", "Studio ")
	return ""
}





; ===========================
; ===========================
; ======= 1/ Contract =======
; ===========================
; ===========================

_KSN_Contract(Home) {
	global _SharedDir
	Saved := _SharedDir
	Good := KLR_StudioContract()
	AssertEqual("2 keystats 3 final", Good["schema"] . " " . Good["source"] . " " . Good["families"].Length . " " . Good["final_field"])
	try {
		_SharedDir := RTrim(Home.Root, "\")
		File := Home.Root . "metrics\data\studio_ngrams.json"
		AssertEqual("Error: The Studio n-gram contract is missing: " . File, _KSN_Refusal(KLR_StudioContract))
		DirCreate(Home.Root . "metrics\data")
		Write(Contract) {
			if FileExist(File)
				FileDelete(File)
			FileAppend(KL_JsonEncode(Contract), File, "UTF-8-RAW")
		}
		Write(Good)
		AssertEqual("", _KSN_Refusal(KLR_StudioContract))
		Bad := [[1, 2]]
		for Field in ["schema", "families", "codes", "snapshot", "final_field"] {
			Without := Good.Clone(), Without.Delete(Field)
			Bad.Push(Without)
		}
		for Value in ["", 5] {
			Other := Good.Clone(), Other["final_field"] := Value
			Bad.Push(Other)
		}
		for Contract in Bad {
			Write(Contract)
			AssertEqual("Error: The Studio n-gram contract is malformed.", _KSN_Refusal(KLR_StudioContract))
		}
	} finally _SharedDir := Saved
}
Test("Studio typing: an incomplete contract is refused (studio-contract)", ReaderHome_Run.Bind(_KSN_Contract))





; =========================
; =========================
; ======= 2/ Counts =======
; =========================
; =========================

; A query that always answers these rows.
_KSN_Rows(Rows, *) => Rows

_KSN_Counts(Db, Lines) {
	Contract := KLR_StudioContract()
	AssertEqual("Error: Studio needs an open keystats database.", _KSN_Refusal(() => KLR_BuildStudioNgramsJson(0, Contract)))
	AssertEqual('{"schema":2,"source":"keystats","chars":{},"bigrams":{},"trigrams":{},"total":0,"final":{"chars":{},"bigrams":{},"trigrams":{},"total":0}}',
		KLR_BuildStudioNgramsJson(Db, Contract))
	Put(Table, Device, Token, Count, Sources := "{}") {
		ReaderStore_Put(Db, Table, "device_id", Device, "date", "2026-03-04", "app", "a.exe", "token", Token, "c", Count, "esrc_json", Sources)
	}
	Put("ngram_chars", "pc", "a", 10, '{"hotstring":1,"llm":2,"macro":3}'), Put("ngram_chars", "mac", "a", 5)
	Put("ngram_chars", "pc", "b", 4, '{"hotstring":4}'), Put("ngram_chars", "pc", "", 7), Put("ngram_chars", "pc", "c", 0)
	Put("ngram_bigrams", "pc", 'a"', 3, '{"none":3}'), Put("ngram_trigrams", "pc", "abc", 2, '{"llm":5}')
	Queries := 0
	Count(Database, Sql) {
		Queries += 1
		return SQLite_Query(Database, Sql)
	}
	Expected := '{"schema":2,"source":"keystats","chars":{"a":9},"bigrams":{"a\"":3},"trigrams":{},"total":9,'
		. '"final":{"chars":{"a":15,"b":4},"bigrams":{"a\"":3},"trigrams":{"abc":2},"total":19}}'
	AssertEqual(Expected, KLR_BuildStudioNgramsJson(Db, Contract, Count), "generated keys are in the final text only")
	AssertEqual(3, Queries, "each table is read once")
	for Rows in [[], [Map("final", 1)], [Map("typed", 1)], [Map("typed", 1, "final", 1), Map("typed", 1, "final", 1)]]
		AssertEqual("Error: The Studio projection returned no aggregate for ngram_chars",
			_KSN_Refusal(KLR__StudioFamily.Bind(Db, "ngram_chars", _KSN_Rows.Bind(Rows))))
}
Test("Studio typing: the keys typed and the final text are counted apart (studio-counts)", ReaderStore_Run.Bind(_KSN_Counts))





; ========================
; ========================
; ======= 3/ Stamp =======
; ========================
; ========================

_KSN_Stamp(Home) {
	Bare := RTrim(Home.Root, "\")
	AssertEqual("", KLR_StudioStoreStamp(Bare), "an empty folder has no version")
	DirCreate(Home.Root . "cache"), FileAppend("x", Home.Root . "cache\reader.sqlite")
	AssertEqual("", KLR_StudioStoreStamp(Bare), "a projection is no typing")
	Ledger := ReaderHome_Ledger(Home, "pc")
	First := KLR_StudioStoreStamp(Bare)
	AssertTrue(RegExMatch(First, "^[0-9a-fA-F]{64}$"), "a version is one fixed-size word: " . First)
	AssertEqual(First, KLR_StudioStoreStamp(Home.Root), "with or without its last separator")
	FileAppend("more", Home.Root . "cache\reader.sqlite")
	AssertEqual(First, KLR_StudioStoreStamp(Bare), "saving a projection is not typing")
	Seen := Map(First, true)
	New(Reason) {
		Stamp := KLR_StudioStoreStamp(Bare)
		AssertFalse(Seen.Has(Stamp), "a new version after " . Reason)
		Seen[Stamp] := true
	}
	Time := FileGetTime(Ledger, "M")
	FileAppend("more", Ledger), FileSetTime(Time, Ledger, "M")
	New("a longer ledger")
	FileSetTime("20200101000000", Ledger, "M")
	New("a rewritten ledger")
	FileMove(Ledger, Ledger . "2")
	New("a renamed ledger")
	FileAppend("x", Home.Root . "cache2")
	New("a file beside the cache folder")
}
Test("Studio typing: every written key gives the store a new version (studio-stamp)", ReaderHome_Run.Bind(_KSN_Stamp))





; =================================
; =================================
; ======= 4/ The saved read =======
; =================================
; =================================

global _KSN_JSON := '{"schema":2,"source":"keystats","chars":{"a":1}}'

_KSN_SavedRead(Home) {
	Bare := RTrim(Home.Root, "\"), Path := Home.Root . "cache\studio_ngrams.json"
	AssertEqual(Path . " " . Path, KLR_StudioSnapshotPath(Bare) . " " . KLR_StudioSnapshotPath(Home.Root))
	AssertEqual("0 1", KLR_StudioSnapshotRead(Bare) . " " . KLR_StudioSnapshotRetire(Bare), "nothing is saved yet")
	AssertEqual(1, KLR_StudioSnapshotWrite(Bare, "rev 7", _KSN_JSON))
	AssertEqual(KLR_StudioContract()["snapshot"]["format"] . " rev 7`n" . _KSN_JSON, FileRead(Path, "UTF-8"))
	AssertTrue(FileExist(Home.Root . "cache\.gitignore"), "a saved read is never synced")
	AssertEqual("{json:" . _KSN_JSON . " stamp:rev 7}", _WKB_Text(KLR_StudioSnapshotRead(Bare)))
	Guard := FSOpenExclusiveGuard(Path)
	try {
		AssertEqual("Error: The saved Studio read cannot be read: " . Path, _KSN_Refusal(() => KLR_StudioSnapshotRead(Bare)))
		AssertEqual(0, KLR_StudioSnapshotRetire(Bare), "a read in use is still there")
	} finally FSCloseExclusiveGuard(Guard)
	FileDelete(Path), FileAppend("other", Path)
	AssertEqual("Error: The saved Studio read is not in its format. " . Path, _KSN_Refusal(() => KLR_StudioSnapshotRead(Bare)))
	AssertEqual("1 0", KLR_StudioSnapshotRetire(Bare) . " " . FSExists(Path))
	DirCreate(Home.Root . "other"), FileAppend("a file", Home.Root . "other\cache")
	AssertEqual(0, KLR_StudioSnapshotWrite(Home.Root . "other", "rev", _KSN_JSON), "a folder that cannot be made is told")
}
Test("Studio typing: the last answer is saved, read back and retired (studio-saved-read)", ReaderHome_Run.Bind(_KSN_SavedRead))

_KSN_Encoding() {
	AssertEqual(KLR_StudioContract()["snapshot"]["format"] . " r`n" . _KSN_JSON, KLR_StudioSnapshotEncode("r", _KSN_JSON))
	for Stamp in ["", 5, "a`nb", "a`rb"]
		AssertEqual("ValueError: A saved Studio read needs its store stamp.", _KSN_Refusal(KLR_StudioSnapshotEncode.Bind(Stamp, _KSN_JSON)))
	for Json in ["", 5, SubStr(_KSN_JSON, 2), SubStr(_KSN_JSON, 1, -2)]
		AssertEqual("ValueError: A saved Studio read is one JSON object.", _KSN_Refusal(KLR_StudioSnapshotEncode.Bind("r", Json)))
	Other := ['{"schema":3,"source":"keystats"}', '{"schema":20,"source":"keystats"}', '{"schema":2 ,"source":"keystats"}', '{"source":"keystats"}',
		'{"schema":2,"source":"Keystats"}', '{"schema":2,"source":"keystats" }', '{"schema":2}']
	for Json in Other
		AssertEqual("ValueError: A saved Studio read is one payload of the contract.", _KSN_Refusal(KLR_StudioSnapshotEncode.Bind("r", Json)), Json)
	AssertEqual("", _KSN_Refusal(() => KLR_StudioSnapshotEncode("r", '{"source":"keystats","schema":2}')))
}
Test("Studio typing: only a whole answer with its version is saved (studio-encoding)", _KSN_Encoding)

_KSN_Decoding() {
	Header := KLR_StudioContract()["snapshot"]["format"] . " "
	AssertEqual("{json:" . _KSN_JSON . " stamp:a b}", _WKB_Text(KLR_StudioSnapshotDecode(Header . "a b`n" . _KSN_JSON)))
	for Text in ["", _KSN_JSON, Header . "r", Header . "`n" . _KSN_JSON, "x" . Header . "r`n" . _KSN_JSON, StrUpper(Header) . "r`n" . _KSN_JSON,
		Header . "r`r`n" . _KSN_JSON, Header . "r`n", Header . "r`n" . SubStr(_KSN_JSON, 2), Header . "r`n" . _KSN_JSON . "`n"]
		AssertEqual("Error: The saved Studio read is not in its format.", _KSN_Refusal(KLR_StudioSnapshotDecode.Bind(Text)), Text)
	AssertEqual("Error: The saved Studio read is not of this schema or source.",
		_KSN_Refusal(() => KLR_StudioSnapshotDecode(Header . 'r`n{"schema":3,"source":"keystats"}')))
}
Test("Studio typing: a damaged or older saved answer is never shown (studio-decoding)", _KSN_Decoding)
