; tests/unit/metrics/engine/reader_edges/test_ngram_answers.ahk

; ==============================================================================
; MODULE: N-gram Projection Answers Tests
; DESCRIPTION:
; What the n-gram projections ask of the store and what they leave alone: the
; days, the applications met by one table only, and a store that is not open.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; =============================
; =============================
; ======= 1/ Which days =======
; =============================
; =============================

_RQN_Days() {
	Past(First, Last) => (Found := KLR__PastBounds(First, Last, "2026-03-04"), Found.End . " without <" . Found.Exclude . ">")
	AssertEqual("2026-03-03 without <>", Past("", "2026-03-04"), "a range that ends today")
	AssertEqual("2026-03-02 without <>", Past("", "2026-03-02"), "one that is over")
	AssertEqual("2026-03-05 without <2026-03-04>", Past("", "2026-03-05"), "one that goes past today")
	AssertEqual(" without <2026-03-04>", Past("2026-03-05", ""), "one that starts later")
	AssertEqual(KLR_NgramProjectionQueries("2026-03-01", "2026-03-02", , "")["c"], KLR_NgramProjectionQueries("2026-03-01", "2026-03-02")["c"],
		"no day is left out unless it is named")
	Asked := ""
	Queries(First, Last, Apps := "all", Excluded := "none") => (Asked .= First . "-" . Last . " " . Apps . " <" . Excluded . "> ", Map())
	StandIns_Run([KLR_NgramProjectionQueries, {call: (This, First, Last, Apps := "all", Excluded := "none") => Queries(First, Last, Apps, Excluded)},
		KLR_NewTodayBucket, (*) => Map()], () => (KLR_ReadNgrams(7, "a", "b"), KLR_BuildNgramsJson(7, "a", "b")))
	AssertEqual("a-b all <> a-b all <> ", Asked, "neither as objects nor as text")
}
Test("N-gram answers: today is left out of the past once (ngram-answers-days)", _RQN_Days)





; =============================================
; =============================================
; ======= 2/ What is asked of the store =======
; =============================================
; =============================================

_RQN_Closed() {
	Asked := 0
	StandIns_Run([KLR_ProjectionQuery, (*) => (++Asked, []), KLR_PartialStep, (*) => (++Asked, "{}")], () => (KLR_ReadNgrams(0), KLR_BuildNgramsJson(0),
		KLR_BuildTodayIdxJson(0), KLR_ReadRangeSplitTodayFast(0), KLR_ReadRangeSplitToday(0)))
	AssertEqual(0, Asked, "nothing is asked of a store that is not open")
}
Test("N-gram answers: a store that is not open is not read (ngram-answers-closed)", _RQN_Closed)

; Reads today with one table, Only, that knows the application "a.exe".
; @returns {String} The slots of the application, and every table asked.
_RQN_Alone(Only, Read) {
	Asked := ""
	Row := Map("app", "a.exe", "token", "x", "keycode", 65, "scancode", 30, "c", 2, "t", 0, "e", 0, "hs", 0, "llm", 0, "o", 0)
	Found := StandIns_Run([KLR_ProjectionQuery, (Db, Sql, Kind, Name) => (Asked .= Kind . ":" . Name . " ", Name = Only ? [Row] : [])], Read)["today"]
	Slots := ""
	for Code, Tokens in Found["a.exe"]
		if Tokens.Count
			for Token, Item in Tokens
				Slots .= Code . " " . Token . "=" . Item["c"]
	return Slots . " / " . Asked
}

_RQN_OneTable() {
	Aux := "range:today kc range:today sc_kb range:today sc range:today sc_bg "
	Live := "range:today bg range:today c range:today qg range:today tg range:today w range:today w_bg "
	for Name, Slot in Map("today c", "c x=2", "today kc", "kc 65=2", "today sc_kb", "sc_kb 30=2", "today sc", "sc x=2", "today sc_bg", "sc_bg x=2") {
		AssertEqual(Slot . " / " . Live . Aux, _RQN_Alone(Name, () => KLR_ReadRangeSplitTodayFast(7)), "a live update that only " . Name . " fills")
		Whole := StrSplit(_RQN_Alone(Name, () => KLR_ReadRangeSplitToday(7)), " / ")
		AssertEqual(Slot, Whole[1], "a whole read that only " . Name . " fills")
		AssertTrue(InStr(Whole[2], Aux), Whole[2])
	}
}
Test("N-gram answers: an application met by one table only is shown (ngram-answers-alone)", _RQN_OneTable)





; =================================
; =================================
; ======= 3/ The saved read =======
; =================================
; =================================

_RQN_Stamp(Home) {
	Folder := Home.Root . "store"
	DirCreate(Folder . "\a")
	FileAppend("one", Folder . "\b.sql"), FileAppend("three", Folder . "\a\c.sql")
	for Name in ["\b.sql", "\a\c.sql"]
		FileSetTime("20260304050607", Folder . Name)
	Text := StandIns_Run([CryptoSha256, (Text) => Text], () => KLR_StudioStoreStamp(Folder))
	Shown := StrReplace(RegExReplace(Text, "m)^[A-Z]:\\.*\\store\\", ""), "`n", ";")
	AssertEqual("a\c.sql|5|20260304050607;b.sql|3|20260304050607;", Shown, "every file, in one order whatever the disk lists first")
}
Test("N-gram answers: a store's version does not depend on the listing (ngram-answers-stamp)", ReaderHome_Run.Bind(_RQN_Stamp))

_RQN_Saved() {
	Contract := KLR_StudioContract(), Source := JsonStringLiteral(Contract["source"])
	AssertTrue(_KLR_StudioSnapshotFits('{"schema":' . Contract["schema"] . ',"source":' . Source . "}"), "one of the contract's")
	AssertFalse(_KLR_StudioSnapshotFits('{"schema":' . Contract["schema"] . ',"other":' . Source . "}"), "one that names its source elsewhere")
	Made := ""
	Write(Given) => StandIns_Run([KLR_StudioSnapshotEncode, (*) => "text", KLR_CacheEnsureDir, (Folder) => (Made := Folder, false)],
		() => KLR_StudioSnapshotWrite(Given, "stamp", "{}"))
	for Folder in ["store", "store\", "store/"] {
		AssertFalse(Write(Folder), "nothing is written without its folder")
		AssertEqual("store\", Made, "the cache folder of " . Folder)
	}
}
Test("N-gram answers: a saved read is one of the contract, in one folder (ngram-answers-saved)", _RQN_Saved)
