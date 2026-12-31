; tests/unit/metrics/engine/reader_edges/test_warm_build.ahk

; ==============================================================================
; MODULE: Reader Warm Build Tests
; DESCRIPTION:
; What an open store answers when its ledgers grow, when a step of the refresh
; refuses, and when it must be built again: the store given, those closed, what
; is asked of the saved image, and what is told.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; ==================================
; ==================================
; ======= 1/ An open store =========
; ==================================
; ==================================

; Answers a build over the open store 5 with every step answered: Steps, function
; and answer pairs, replace the steps that go through.
; @param Setup {Func} Called once the store is open, to change the reader's state.
; @returns {String} The answer, then what was asked, in order, and reported.
_RQW_Build(Home, Setup := () => 0, Steps*) {
	Story := ""
	Note(Name, Answer) => (Args*) => (Story .= " " . Name . _WKB_Text(Args), Answer)
	Tail := Map("end_offset", 9, "snapshot", Map("of", "one"))
	Answers := [SQLite_EnsureModule, () => "9.9", KLR_CacheAttach, (*) => (Story .= " attach", false), KLR_UpgradeMediaCache, () => true,
		KLR_PrepareIncremental, (*) => Map("ok", true, "changed", true, "tails", Map("one", Tail)),
		KLR_BuildColdCandidateAuto, (*) => (Story .= " cold", Map()), KLR_CloneCandidate, (*) => 9,
		KLR_ReplayScopeBegin, (*) => true, KLR_ReplayScopeEndCapture, (*) => true, KLR_ReplayScopeBuild, (*) => true, KLR_ReplayScopeDrop, (*) => true,
		KLR_ApplyIncrementalWithCountUnits, (*) => Map("ok", true), KLR_CacheAffectedDates, (*) => ["d"],
		KLR_PrepareTypingProjection, Note("typing", true), KLR_ClearAggregates, (*) => true, KLR_RebuildAggregates, (*) => true,
		KLR_RebuildWalkerAggregates, Note("replay", 1), KLR_InjectKlwBatch, Note("drain", true), KLR_ReleaseCandidate, Note("release", "released"),
		KLR_CacheSaveIfOwned, (Args*) => (Story .= " save<" . KLRCache.saved_at . "," . (Args.Length > 2 ? Args[3] : "") . ">", true),
		HotPath_LogIfSlow, (Name, Start, Text) => Story .= " slow<" . Name . "," . Text . ">",
		SQLite_Close, (Db) => Story .= " close" . Db, Steps*]
	ReaderStore_ForgetLines(Home.Lines), KLR_ResetCache()
	KLRCache.db := 5, KLRCache.saved_at := "then"
	try {
		Setup()
		Result := StandIns_Run(Answers, KLR_BuildDatabase.Bind(Home.Root))
	} catch Error as Failure {
		Result := "throws " . Failure.Message
	} finally KLRCache.db := 0
	for Line in ReaderLedger_Said(Home.Lines)
		Story .= " // " . RegExReplace(Line, "^.*\[KLReader\] ")
	return "<" . Result . ">" . Story
}

_RQW_Broken(Text, *) {
	throw Error(Text)
}

_RQW_Update(Fields*) => [KLR_PrepareIncremental, (*) => Map(Fields*)]

_RQW_GoesOn(Home) {
	Worker() => KLRCache.disposable := true
	Shared() => (KLRCache.disposable := true, KLRCache.readonly := true)
	Copied := " slow<KLR.CandidateClone,1 ledger tail(s)>"
	AssertEqual("<9>" . Copied . " typing[9 0 0 0] drain[9] close5 save<then,>", _RQW_Build(Home), "a copy takes the new rows")
	AssertEqual("<5> typing[5 [d] 1 1] replay[5 1 [d] 1] save<then,>", _RQW_Build(Home, Worker), "a worker counts the changed day again in its own store")
	AssertEqual("<released> release[0] slow<KLR.CandidateOverlay,1 ledger tail(s)> // Metrics image overlay failed: full Refresh was not published.",
		_RQW_Build(Home, Shared, KLR_OpenOverlayCandidate, _RQW_Broken.Bind("full")), "nothing beside the shared image")
	AssertEqual("<released>" . Copied . " release[0] // Metrics DB candidate clone failed; refresh was not published.",
		_RQW_Build(Home, , KLR_CloneCandidate, (*) => 0), "no copy")
	AssertEqual("<{one:{end_offset:9 snapshot:{of:one}}}>" . Copied, _RQW_Build(Home, , KLR_ApplyIncrementalWithCountUnits, (*) => Map(),
		KLR_ReleaseCandidate, (Db) => _WKB_Text(KLRCache.pending_snapshots)), "refused rows are waited for")
	AssertEqual("<throws no drain>" . Copied . " typing[9 0 0 0] release[9]", _RQW_Build(Home, , KLR_InjectKlwBatch, _RQW_Broken.Bind("no drain")),
		"a copy the live counts cannot reach")
	AssertEqual("<released> typing[5 [d] 1 1] replay[5 1 [d] 1] release[5]", _RQW_Build(Home, Worker, KLR_ReplayScopeDrop, (*) => false),
		"a scope that stays")
}
Test("Reader refresh: what an open store answers when a ledger grew (reader-refresh-answers)", ReaderLedger_Build.Bind(_RQW_GoesOn))

_RQW_NothingToTake(Home) {
	Waiting() => KLRCache.pending_snapshots := Map("one", 1)
	Saved := SQLiteConst.DLL, ReaderHome_Said(Home)
	try {
		SQLiteConst.DLL := Home.Root . "none.dll"
		AssertEqual("<0> // Metrics DB build failed — SQLite module initialization failed (no library). Dashboard shows no data.",
			_RQW_Build(Home, , SQLite_EnsureModule, _RQW_Broken.Bind("no library")), "no library")
	} finally SQLiteConst.DLL := Saved
	Said := ReaderHome_Said(Home)
	AssertTrue(RegExMatch(Said, "none\.dll\|KLR DLL exists=NO!\|SQLite module initialization FAILED: no library$"), Said)
	AssertEqual("<0>", _RQW_Build(Home, , KLR_UpgradeMediaCache, () => false), "an image that cannot be brought up to date")
	AssertEqual("<6> save<,>", _RQW_Build(Home, , KLR_UpgradeMediaCache, () => (KLRCache.db := 6, true), KLR_RefreshResidentAggregates, (*) => true,
		KLR_InjectKlwBatch, (*) => true, _RQW_Update("ok", true, "tails", Map())*), "one brought up to date is saved whatever its age")
	AssertEqual("<5>", _RQW_Build(Home, , _RQW_Update()*), "ledgers that cannot be read")
	AssertEqual("<5>", _RQW_Build(Home, Waiting, _RQW_Update("ok", true)*), "a half written row still half written")
}
Test("Reader refresh: a store with nothing to take is given as it is (reader-refresh-nothing)", ReaderLedger_Build.Bind(_RQW_NothingToTake))

_RQW_Again(Home) {
	Fresh := Map("ok", true, "db", 8, "sizes", Map(), "snapshots", Map())
	Rebuilt() => _RQW_Build(Home, , KLR_BuildColdCandidateAuto, (*) => Fresh, _RQW_Update("rebuild", true)*)
	AssertEqual("<5> cold", _RQW_Build(Home, , _RQW_Update("rebuild", true)*), "the old one stays when the new one is refused")
	AssertEqual("<8> close5 save<,0>", Rebuilt(), "the new one is saved whatever its age")
	Fresh["checkpoint"] := 1
	AssertEqual("<8> close5 save<,1>", Rebuilt(), "and its checkpoint is no longer needed")
	Closed() => KLRCache.db := 0
	Peer(*) => Map("peer_published", true)
	Calls := 0
	Published(*) => ++Calls = 2 && (KLRCache.db := 5, true)
	AssertEqual("<0> attach cold", _RQW_Build(Home, Closed), "no store at all")
	AssertEqual("<0> attach attach", _RQW_Build(Home, Closed, KLR_BuildColdCandidateAuto, Peer), "another worker's image that is gone again")
	AssertEqual("<5>", _RQW_Build(Home, Closed, KLR_BuildColdCandidateAuto, Peer, KLR_CacheAttach, Published, _RQW_Update()*), "another worker's image")
}
Test("Reader refresh: a store built again replaces the open one (reader-refresh-again)", ReaderLedger_Build.Bind(_RQW_Again))





; ======================================
; ======================================
; ======= 2/ Giving it to others =======
; ======================================
; ======================================

; What a save asks, with the ledger folder's purge list and the store's as given.
_RQW_Save(Listed, Held, Due) {
	Story := ""
	StandIns_Run([KLPF_PurgesOf, (*) => Held, KLR_CacheSaveDue, (*) => Due, KLPF_ReadPurgeList, (Folder, List) => List = "read" ? Listed : "unlisted",
		KLR_CacheSave, (*) => (Story .= " saved", 1), KLPF_PurgeListPath, (Folder, List) => Folder . List,
		KLPF_WriteAtomic, (Path, Text) => (Story .= " " . Path . "=" . Text, Text != "refused"), KLR_RebuildDiscardCheckpoint, (*) => Story .= " discard",
		LoggerAppendBoundedDebug, (Path, Line, Bytes) => Story .= " " . Path . ":" . RegExReplace(Line, "^\[\d{14}\] ") . ":" . Bytes],
		() => (KLRCache.disposable := true, KLRCache.db := 5, KLR_CacheSaveIfOwned("md\", "log")))
	KLRCache.db := 0
	return Story
}

_RQW_Saves(Home) {
	AssertEqual("", _RQW_Save("a", "a", false), "not yet")
	AssertEqual(" saved", _RQW_Save("a", "a", true), "an image whose purges are written down")
	AssertEqual(" saved md\read=b", _RQW_Save("a", "b", false), "a purge does not wait, and is written down")
	AssertEqual(" saved md\read=refused log:KLR cache saved; its purges could not be written down:0", _RQW_Save("a", "refused", true), "one that cannot be")
}
Test("Reader refresh: a saved image writes its purges down (reader-refresh-saves)", ReaderLedger_Build.Bind(_RQW_Saves))

_RQW_Published(Home) {
	Alone := "", Before := A_IsCritical
	KLRCache.DefineProp("readonly", {set: (This, Value) => Alone := A_IsCritical})
	try KLR_PublishCandidate(0, Map(), Map())
	finally KLRCache.DefineProp("readonly", {value: false})
	AssertTrue(Alone, "nothing runs between a store and its offsets")
	AssertEqual(Before, A_IsCritical, "and others run again after")
}
Test("Reader refresh: a store and its offsets change together (reader-refresh-together)", ReaderLedger_Build.Bind(_RQW_Published))
