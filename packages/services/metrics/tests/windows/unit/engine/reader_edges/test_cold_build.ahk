; tests/unit/metrics/engine/reader_edges/test_cold_build.ahk

; ==============================================================================
; MODULE: Reader Cold Build Tests
; DESCRIPTION:
; A store built from nothing: what its diagnostic file tells and, at each step
; that can refuse, the answer given, the store closed and what is reported.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; =====================================
; =====================================
; ======= 1/ What is told of it =======
; =====================================
; =====================================

_RQC_Batch(Id, Day) => ReaderLedger_Batch(Day, ReaderLedger_Typing(Id, Day, "a.exe", "ab"))

; What the diagnostic file tells after its three first lines, which name the library.
_RQC_Said(Home) {
	Said := ReaderHome_Said(Home), Found := "KLR DLL exists=yes|pre-open libversion=" . SQLite_EnsureModule() . "|"
	AssertTrue(RegExMatch(Said, "^KLR PtrSize=" . A_PtrSize . " DLL=\S+\\sqlite3\.dll\|"), Said)
	AssertTrue(InStr(Said, Found), Said)
	return SubStr(Said, InStr(Said, Found) + StrLen(Found))
}

_RQC_Told(Home) {
	Path := ReaderHome_Ledger(Home, "pc", _RQC_Batch(1, "2026-03-04"))
	KLRRebuild.min_ledger_bytes := 1000000, KLRCache.disposable := true
	Db := KLR_BuildDatabase(Home.Root)
	AssertEqual("KLR opening its database (worker=1)|KLR open returned db=" . Db . "|KLR loading schema...|KLR schema OK|KLR ledgers loaded=1 in Nms|"
		. "KLR typing projection in Nms|KLR aggregates rebuilt in Nms|KLR walker replay=1 in Nms|KLR cache saved in Nms", _RQC_Said(Home), "a store built from nothing")
	FileAppend(Tail := _RQC_Batch(2, "2026-03-05"), Path, "UTF-8-RAW")
	Reused := KLRCache.db, KLR_BuildDatabase(Home.Root)
	AssertEqual("KLR opening its database (worker=1)|KLR reusing cached db=" . Reused . "|KLR incremental: " . StrLen(Tail) . " new byte(s) validated|"
		. "KLR refresh scope: 1 day(s)|KLR scoped aggregates in Nms|KLR scoped walker replay in Nms", _RQC_Said(Home), "a store that takes a new day")
}
Test("Reader build: each step of a build and of a refresh is told (reader-build-told)", ReaderLedger_Build.Bind(_RQC_Told))

; The times a diagnostic file tells, each a plausible one, by the step they follow.
_RQC_Times(Home) {
	Times := Map(), Position := 1, Text := FileRead(Home.Log, "UTF-8")
	while Position := RegExMatch(Text, "m)\] KLR (.+?)(?:=\d+)? in (\d+)ms", &Found, Position) {
		AssertTrue(Found[2] < 60000, "the time a step took: " . Found[0])
		Times[Found[1]] := Integer(Found[2]), Position += Found.Len[0]
	}
	AssertTrue(Times.Count > 0, "the file tells the time of at least one step")
	FileDelete(Home.Log)
	return Times
}

_RQC_Timed(Home) {
	Path := ReaderHome_Ledger(Home, "pc", _RQC_Batch(1, "2026-03-04"))
	KLRRebuild.min_ledger_bytes := 1000000, KLRCache.disposable := true
	Wait(Pause, Answer) => (Sleep(Pause), Answer)
	StandIns_Run([KLR_PrepareTypingProjection, (*) => Wait(300, true), KLR_RebuildAggregates, (*) => Wait(150, true),
		KLR_RebuildWalkerAggregates, (*) => 1], () => KLR_BuildDatabase(Home.Root))
	Times := _RQC_Times(Home)
	AssertTrue(Times.Has("ledgers loaded") && Times["typing projection"] > Times["aggregates rebuilt"]
		&& Times["aggregates rebuilt"] > Times["walker replay"], "each step is told its own time")
	FileAppend(_RQC_Batch(2, "2026-03-05"), Path, "UTF-8-RAW")
	StandIns_Run([KLR_RebuildAggregates, (*) => Wait(150, true), KLR_RebuildWalkerAggregates, (*) => 1], () => KLR_BuildDatabase(Home.Root))
	Times := _RQC_Times(Home)
	AssertTrue(Times["scoped aggregates"] > Times["scoped walker replay"], "a refresh too")
}
Test("Reader build: a step is told the time it took itself (reader-build-timed)", ReaderLedger_Build.Bind(_RQC_Timed))





; =====================================
; =====================================
; ======= 2/ Where it can stop ========
; =====================================
; =====================================

; Builds a store out of two ledgers with every step answered: Steps, function
; and answer pairs, replace the steps that go through.
; @returns {String} The answer, then what was closed, asked and reported.
_RQC_Stop(Home, Steps*) {
	global KLRReplayDiagnosticFn, KLRLastReplayFailure
	Story := "", Diagnostic := KLRReplayDiagnosticFn
	Load(This, Db, Path, &Offset, &Snapshot) {
		Story .= " load " . Path . "@" . (IsSet(Offset) ? Offset : "unset")
		Offset := 5, Snapshot := Map("of", Path)
		return true
	}
	Answers := [KLR_ListLedgerPaths, (*) => ["one", "two"], KLR_OpenCandidate, () => 77, KLR_LoadSchema, (*) => true,
		KLR_ExecLargeFile, {call: Load}, KLR_PrepareTypingProjection, (*) => true, KLR_ClearAggregates, (*) => true,
		KLR_RebuildAggregates, (*) => true, KLR_RebuildWalkerAggregates, (Args*) => (Story .= " replay " . _WKB_Text(Args), 1),
		KLR_InjectKlwBatch, (*) => true, SQLite_Close, (Db) => Story .= " close " . Db, Steps*]
	ReaderStore_ForgetLines(Home.Lines)
	KLRReplayDiagnosticFn := (Failure) => Story .= " asked " . _WKB_Text(Failure)
	KLRLastReplayFailure := Map("old", 1)
	try Result := _WKB_Text(StandIns_Run(Answers, KLR_BuildColdCandidate.Bind(Home.Root, Home.Log)))
	catch Error as Failure
		Result := "throws " . Failure.Message
	finally KLRReplayDiagnosticFn := Diagnostic
	for Line in ReaderLedger_Said(Home.Lines)
		Story .= " // " . RegExReplace(Line, "^.*\[KLReader\] ")
	return Result . Story . " // " . ReaderHome_Said(Home)
}

_RQC_Stops(Home) {
	Fail(*) {
		global KLRLastReplayFailure := Map("sweep", "typing")
		return false
	}
	Broken(*) {
		throw Error("drain broken")
	}
	Report := " // Metrics DB build failed ", Kept := " Dashboard retains its last-good data."
	Opened := " // KLR open returned db=77|KLR loading schema...", Loaded := Opened . "|KLR schema OK|KLR ledgers loaded=2 in Nms"
	Typed := Loaded . "|KLR typing projection in Nms", Counted := Typed . "|KLR aggregates rebuilt in Nms|KLR walker replay="
	Nothing := "{db:0 ok:0 sizes:{}}", Because := "{db:0 failure:{} ok:0 sizes:{}}", Known := "{db:0 failure:{sweep:typing} ok:0 sizes:{}}"
	Read := " load one@0 load two@0", Asked := " asked {sweep:typing}", Closed := " close 77"
	AssertEqual("{db:77 ok:1 sizes:{one:5 two:5} snapshots:{one:{of:one} two:{of:two}}}" . Read . " replay [77 1]" . Counted . "1 in Nms",
		_RQC_Stop(Home), "a build that goes through")
	for Stop in [
		[[KLR_OpenCandidate, () => 0], Nothing . Report . "— SQLite could not open the private candidate database. Dashboard shows no data. // KLR open returned db=0"],
		[[KLR_LoadSchema, (*) => false], Nothing . Closed . Report . "— schema.sql missing or invalid. Dashboard shows no data." . Opened . "|KLR schema load FAILED"],
		[[KLR_ExecLargeFile, {call: (This, Db, Path, &Offset, &Snapshot) => false}], Nothing . Closed . Report . "while loading a device ledger."
			. Kept . Opened . "|KLR schema OK|KLR ledger load FAILED: one"],
		[[KLR_PrepareTypingProjection, (*) => false], Because . Read . Closed . Report . "while preparing typing projections."
			. Kept . Loaded . "|KLR typing projection FAILED"],
		[[KLR_PrepareTypingProjection, Fail], Known . Read . Asked . Closed . Report . "while preparing typing projections."
			. Kept . Loaded . "|KLR typing projection FAILED"],
		[[KLR_ClearAggregates, (*) => false], Nothing . Read . Closed . Typed],
		[[KLR_RebuildAggregates, (*) => false], Nothing . Read . Closed . " // Metrics DB aggregate rebuild failed." . Kept . Typed . "|KLR aggregate rebuild FAILED"],
		[[KLR_RebuildWalkerAggregates, (*) => -1], Because . Read . Closed . Counted . "-1 in Nms"],
		[[KLR_RebuildWalkerAggregates, (*) => (Fail(), -1)], Known . Read . Asked . Closed . Counted . "-1 in Nms"],
		[[KLR_RebuildWalkerAggregates, (*) => 0, KLR_InjectKlwBatch, Broken], "throws drain broken" . Read . Closed . Counted . "0 in Nms"]]
		AssertEqual(Stop[2], _RQC_Stop(Home, Stop[1]*), "stop " . A_Index)
}
Test("Reader build: a build that stops says where and closes its store (reader-build-stops)", ReaderLedger_Build.Bind(_RQC_Stops))

; A file replaced while it was read is read once more, in a new store. Any other
; refused read is not: it would only be refused again.
_RQC_Replaced(Home) {
	; Answers 77 for the first store and 78 for the second; the read of the first Refusals ones is refused with Why.
	Build(Why, Refusals) {
		Opened := 76, Reads := 0
		Load(This, Db, Path, &Offset, &Snapshot) {
			Reads += 1
			if Reads <= Refusals {
				Snapshot := Why
				return false
			}
			Offset := 5, Snapshot := Map("of", Path)
			return true
		}
		return _RQC_Stop(Home, KLR_OpenCandidate, () => ++Opened, KLR_ExecLargeFile, {call: Load})
	}
	Replaced := Map("ok", false, "replaced", true), Nothing := "{db:0 ok:0 sizes:{}}"
	Again := " // A device ledger was replaced while it was read; it is read again."
	Failed := " // Metrics DB build failed while loading a device ledger. Dashboard retains its last-good data."
	Prepared(Db) => "KLR open returned db=" . Db . "|KLR loading schema...|KLR schema OK|"
	AssertEqual("{db:78 ok:1 sizes:{one:5 two:5} snapshots:{one:{of:one} two:{of:two}}} close 77 replay [78 1]" . Again . " // " . Prepared(77) . Prepared(78)
		. "KLR ledgers loaded=2 in Nms|KLR typing projection in Nms|KLR aggregates rebuilt in Nms|KLR walker replay=1 in Nms",
		Build(Replaced, 1), "replaced once: the store of the first read is closed")
	AssertEqual(Nothing . " close 77 close 78" . Again . Failed . " // " . Prepared(77) . Prepared(78) . "KLR ledger load FAILED: one",
		Build(Replaced, 2), "replaced each time: read twice, never more")
	AssertEqual(Nothing . " close 77" . Failed . " // " . Prepared(77) . "KLR ledger load FAILED: one",
		Build(Map("ok", false), 1), "refused for another reason: read once")
}
Test("Reader build: only a replaced history is read again, in a new store (reader-build-replaced)", ReaderLedger_Build.Bind(_RQC_Replaced))
