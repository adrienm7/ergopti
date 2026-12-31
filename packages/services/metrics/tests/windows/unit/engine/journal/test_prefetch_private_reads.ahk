; tests/unit/metrics/engine/journal/test_prefetch_private_reads.ahk

; ==============================================================================
; MODULE: Private Read Tests
; DESCRIPTION:
; The reads only one window asks for: a chosen range, the layout studio's counts,
; the hotstrings used and what the desktop widgets show. Each is handed over once and
; its file removed; the worker behind it may still be saving its image.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk

global _PFP_QUERY := Map("start_date", "2026-03-01", "end_date", "2026-03-04", "apps", ["a.exe", "é"])

; The four requests, by the key of their job.
_PFP_Ask(Kind, Home, Listener := unset) {
	Listen := IsSet(Listener) ? Listener : Home.Listen
	switch Kind {
		case "range": return KLPF_RequestRange("typing", Home.Root, _PFP_QUERY, 3, Listen)
		case "studio": return KLPF_RequestStudio(Home.Root, Listen)
		case "widgets": return KLPF_RequestWidgets(Home.Root, "days:730 hours:30", "2026-03-04", Listen)
		default: return KLPF_RequestHotstringUsage(Home.Root, _PFP_QUERY, Listen)
	}
}
global _PFP_LABELS := Map("studio", "Studio", "usage", "hotstring usage", "widgets", "desktop widgets")

; The reader's logged lines, the product's name left out.
_PFP_Logged(Home) => RegExReplace(PrefetchHome_Logged(Home), "\w+ Studio", "Studio")





; ===========================
; ===========================
; ======= 1/ Requests =======
; ===========================
; ===========================

_PFP_Arguments(Home) {
	Timings := ""
	for Value in KLW_TimingValues()
		Timings .= Value . " "
	Extra := '2026-03-01 2026-03-04 ["a.exe","é"] '
	for Kind, Rest in Map("range", Extra, "studio", "", "usage", Extra, "widgets", "days:730 hours:30 2026-03-04 ") {
		AssertEqual(1, _PFP_Ask(Kind, Home))
		Job := KLPFWorker.jobs[Kind . ":typing"], Spawn := Home.Spawns[A_Index]
		Text := ""
		for Argument in Spawn.Args {
			AssertTrue(Argument is String)
			Text .= (Argument == Home.Root ? "<home>" : Argument == Job["stage"] ? "<stage>" : Argument) . " "
		}
		AssertEqual(A_AhkPath . " /force /ErrorStdOut " . A_ScriptFullPath . " --keystats-prefetch-worker typing <home> " . Kind . " <stage> <home> " . Timings . Rest, Spawn.Exe . " " . Text)
		AssertTrue(InStr(Job["stage"], A_Temp . "\") = 1)
		AssertEqual(".stage." . KLPFWorker.process_id . "." . KLPFWorker.owner_id . "." . Job["generation"] . ".json", SubStr(Job["stage"], InStr(Job["stage"], ".stage.")))
		AssertEqual(Kind . ":typing:" . Kind . ":" . (Kind = "range" ? "-" : Kind) . ":" . A_Index . " " . (Kind = "range" ? 3 : 0), PrefetchHome_Jobs() . " " . Job["epoch"])
		KLPF_CancelAll()
	}
}
Test("Private reads: each asks its worker for one read (private-read-arguments)", PrefetchHome_Run.Bind(_PFP_Arguments))

_PFP_Refusals(Home) {
	global _ReloadTerminalHandoff
	Bad(Changes) {
		Query := _PFP_QUERY.Clone()
		for Field, Value in Changes
			if Value = "none"
				Query.Delete(Field)
			else
				Query[Field] := Value
		return KLPF_RequestRange("typing", Home.Root, Query, 0, Home.Listen) . " " . PrefetchHome_Heard(Home)
	}
	for Changes in [Map("apps", "none"), Map("apps", "a.exe"), Map("start_date", "none"), Map("end_date", "none"), Map("start_date", 5), Map("end_date", 5)]
		AssertEqual("0 failed:", Bad(Changes))
	AssertEqual("0 0 0 failed:|failed:|failed:", KLPF_RequestRange("apps", Home.Root, _PFP_QUERY, 0, Home.Listen) . " " . KLPF_RequestRange("typing", "", _PFP_QUERY, 0, Home.Listen) . " "
		. KLPF_RequestRange("typing", Home.Root, "text", 0, Home.Listen) . " " . PrefetchHome_Heard(Home))
	AssertEqual("0 0 failed:", KLPF_RequestStudio("", Home.Listen) . " " . KLPF_RequestStudio(Home.Root, "nobody") . " " . PrefetchHome_Heard(Home))
	for Kind in ["range", "studio", "usage", "widgets"] {
		Suspend(true)
		try AssertEqual("0 canceled: the driver was paused", _PFP_Ask(Kind, Home) . " " . PrefetchHome_Heard(Home) . " " . KLPF_LastCancelReason())
		finally Suspend(false)
		Saved := _ReloadTerminalHandoff
		try {
			_ReloadTerminalHandoff := Map("state", "waiting")
			AssertEqual("0 canceled: a reload keeps workers out", _PFP_Ask(Kind, Home) . " " . PrefetchHome_Heard(Home) . " " . KLPF_LastCancelReason())
		} finally _ReloadTerminalHandoff := Saved
	}
	AssertEqual(0, Home.Spawns.Length)
	AssertEqual("1 0", KLPF_RequestRange("typing", Home.Root, _PFP_QUERY) . " " . KLPFWorker.jobs["range:typing"]["epoch"], "nobody has to listen to a range")
}
Test("Private reads: an unusable request starts nothing (private-read-refusals)", PrefetchHome_Run.Bind(_PFP_Refusals))

_PFP_Starts(Home) {
	Spawn := KLPFWorker.spawn_fn
	Refuse(*) {
		throw Error("never")
	}
	for Kind in ["range", "studio", "usage", "widgets"] {
		Name := Kind = "range" ? "selected-range" : "the " . _PFP_LABELS[Kind]
		Home.Start := false
		AssertEqual("0 failed: ", _PFP_Ask(Kind, Home) . " " . PrefetchHome_Heard(Home) . " " . PrefetchHome_Jobs())
		Home.Start := Error("no")
		AssertEqual("0 failed: ERROR Could not start " . Name . " projection worker: no", _PFP_Ask(Kind, Home) . " " . PrefetchHome_Heard(Home) . " " . _PFP_Logged(Home))
		KLPFWorker.spawn_fn := Refuse
		AssertEqual("0 failed: ERROR Could not spawn " . Name . " projection worker: never", _PFP_Ask(Kind, Home) . " " . PrefetchHome_Heard(Home) . " " . _PFP_Logged(Home))
		KLPFWorker.spawn_fn := _PFP_CancelFirst.Bind(Spawn, Kind . ":typing")
		Kills := Home.Kills
		AssertEqual("0 canceled: 1", _PFP_Ask(Kind, Home) . " " . PrefetchHome_Heard(Home) . " " . Home.Kills - Kills, "a worker nobody waits for is stopped")
		KLPFWorker.spawn_fn := Spawn
		Home.Start := () => Home.Spawns[Home.Spawns.Length].Done.Call(1, "", "") || false
		AssertEqual("1 failed: 0", _PFP_Ask(Kind, Home) . " " . PrefetchHome_Heard(Home) . " " . Home.Watches.Length, "a worker that ends while it starts has answered already")
		_PFP_Logged(Home)
		Home.Start := true
		AssertEqual("1 1 canceled:", _PFP_Ask(Kind, Home) . " " . _PFP_Ask(Kind, Home) . " " . PrefetchHome_Heard(Home), "a new request replaces the last one")
		Home.Kill := false
		AssertEqual("0 canceled:", _PFP_Ask(Kind, Home) . " " . PrefetchHome_Heard(Home), "one that will not stop keeps its place")
		Home.Kill := true, KLPF_CancelAll(), PrefetchHome_Heard(Home), Home.Watches := []
	}
}
_PFP_CancelFirst(Spawn, Key, Args*) {
	KLPF_CancelBuild(Key)
	return Spawn(Args*)
}
Test("Private reads: a worker that does not start has failed (private-read-starts)", PrefetchHome_Run.Bind(_PFP_Starts))

_PFP_RangePorts(Home) {
	Ask() => _PFP_Ask("range", Home) . " " . PrefetchHome_Heard(Home) . " " . PrefetchHome_Jobs() . " " . _PFP_Logged(Home)
	Refuse(Value) => (*) => PrefetchHome_Answer(Value)
	for Answer in [false, "1"] {
		KLPFWorker.range_delete_fn := Refuse(Answer)
		AssertEqual("0 failed:  ERROR Could not clear selected-range stage before dispatch.", Ask())
	}
	KLPFWorker.range_delete_fn := Refuse(Error("held"))
	AssertEqual("0 failed:  ERROR Could not clear selected-range stage: held", Ask())
	KLPFWorker.range_delete_fn := (*) => KLPF_CancelBuild("range:typing")
	AssertEqual("0 canceled:  ", Ask(), "a request canceled meanwhile goes no further")
	KLPFWorker.range_delete_fn := 0, KLPFWorker.range_encode_fn := Refuse(Error("odd"))
	AssertEqual("0 failed:  ERROR Could not encode selected-range projection request: odd", Ask())
	KLPFWorker.range_encode_fn := (*) => KLPF_CancelBuild("range:typing") ? "[]" : ""
	AssertEqual("0 canceled:  ", Ask())
	AssertEqual(0, Home.Spawns.Length)
	AssertEqual('["a","é"]', _KLPF_EncodeRangeApps(["a", "é"]))
}
Test("Private reads: a range that cannot be prepared starts nothing (private-read-range-ports)", PrefetchHome_Run.Bind(_PFP_RangePorts))





; ===============================
; ===============================
; ======= 2/ Handing over =======
; ===============================
; ===============================

_PFP_Range(Home) {
	End(Listener, Code := 0, Text := "read") {
		AssertEqual(1, _PFP_Ask("range", Home, Listener))
		Stage := KLPFWorker.jobs["range:typing"]["stage"]
		if Text != ""
			FileAppend(Text, Stage, "UTF-8-RAW")
		Home.Spawns[Home.Spawns.Length].Done.Call(Code, "", "")
		Left := FSExists(Stage) ? 1 : 0
		if Left
			FileDelete(Stage)
		return PrefetchHome_Heard(Home) . " " . Left . PrefetchHome_Jobs()
	}
	Throwing(*) {
		throw Error("why")
	}
	AssertEqual("ok:read 1", End(Home.Listen), "the page still reads the file it was given")
	AssertEqual(" 0", End(Throwing), "a listener that failed took nothing")
	AssertEqual("incomplete:read 1", End(Home.Listen, KLPFWorker.INCOMPLETE_EXIT_CODE))
	AssertEqual("failed: 0", End(Home.Listen, 1))
	AssertContains(_PFP_Logged(Home), "Metrics history read 'range:typing:range' was incomplete")
}
Test("Private reads: a range hands its file over to the page (private-read-range)", PrefetchHome_Run.Bind(_PFP_Range))

_PFP_Watched(Home) {
	for Kind in ["studio", "usage", "widgets"] {
		Home.Watches := []
		AssertEqual("1 1", _PFP_Ask(Kind, Home) . " " . Home.Watches.Length)
		Key := Kind . ":typing", Job := KLPFWorker.jobs[Key], Tick := Home.Watches[1][1], Done := Home.Spawns[Home.Spawns.Length].Done
		AssertEqual(TimingsGet("keystats", "studio_stage_poll_ms"), Home.Watches[1][2])
		AssertEqual("0 1 ", Tick() . " " . Home.Watches.Length . " " . PrefetchHome_Heard(Home), "nothing to hand over yet")
		FileAppend("read", Job["stage"], "UTF-8-RAW")
		AssertEqual("1 ok:read 0  1", Tick() . " " . PrefetchHome_Heard(Home) . " " . FSExists(Job["stage"]) . " " . PrefetchHome_Jobs() . " " . KLPFWorker.settling.Count,
			"the read does not wait for the worker to end")
		AssertEqual("2 1 0", Home.Watches.Length . " " . (Home.Watches[2][1] == Tick) . " " . Home.Watches[2][2], "and is no longer watched for")
		AssertEqual("0 2 ", Tick() . " " . Home.Watches.Length . " " . PrefetchHome_Heard(Home))
		Done(0, "", "")
		AssertEqual("0  ", KLPFWorker.settling.Count . " " . PrefetchHome_Heard(Home) . " " . _PFP_Logged(Home), "its end is no second answer")
	}
	KLPFWorker.settling[4] := {}
	AssertEqual("0 0 WARNING A metrics worker failed after its read was delivered; the reader image was not saved (exit=1): why", KLPF_SettleStudioWorker(4, 1, "why") . " " . KLPFWorker.settling.Count . " " . _PFP_Logged(Home))
}
Test("Private reads: one is handed over while its worker saves (private-read-watched)", PrefetchHome_Run.Bind(_PFP_Watched))

_PFP_EndedFirst(Home) {
	_PFP_Ask("studio", Home)
	Tick := Home.Watches[1][1], Stage := KLPFWorker.jobs["studio:typing"]["stage"]
	FileAppend("read", Stage, "UTF-8-RAW")
	Home.Spawns[1].Done.Call(0, "", "")
	AssertEqual("ok:read 0", PrefetchHome_Heard(Home) . " " . FSExists(Stage))
	AssertEqual("0  2 0", Tick() . " " . PrefetchHome_Heard(Home) . " " . Home.Watches.Length . " " . KLPFWorker.settling.Count, "a late look finds nothing and stops")
	_PFP_Ask("studio", Home)
	Job := KLPFWorker.jobs["studio:typing"], Tick := Home.Watches[3][1]
	FileAppend("read", Job["stage"], "UTF-8-RAW")
	Job["terminal_claimed"] := true
	AssertEqual("0 4", Tick() . " " . Home.Watches.Length, "an answer under way is not given twice")
	Job["terminal_claimed"] := false, Job["generation"] := 99
	AssertEqual(0, KLPF_PollStudioStage(Map(), "studio:typing", 2))
	Job["generation"] := 2, Job["handle"] := 0
	AssertEqual("0 ", KLPF_PollStudioStage(Map(), "studio:typing", 2) . " " . PrefetchHome_Heard(Home), "a worker not known yet is waited for")
}
Test("Private reads: whichever comes first answers, once (private-read-ended-first)", PrefetchHome_Run.Bind(_PFP_EndedFirst))

_PFP_Unwatched(Home) {
	Previous := Critical("Off")
	try {
		for Answer in [false, Error("no timer")] {
			KLPFWorker.stage_watch_fn := _PFP_Watch.Bind(Answer)
			AssertEqual("1 studio:typing:studio:studio:" . A_Index, _PFP_Ask("studio", Home) . " " . PrefetchHome_Jobs())
			AssertEqual("ERROR Could not watch the stage of 'studio:typing'; the read is delivered when its worker exits: " . (A_Index = 1 ? "the stage watch scheduler refused the timer." : "no timer."), _PFP_Logged(Home))
			KLPF_CancelAll()
		}
		Token := Map("callback", 5), Seen := []
		KLPFWorker.stage_watch_fn := (Callback, Period) => Seen.Push(Callback . ":" . Period) || true
		AssertEqual("1 0 5:0 1", _KLPF_StopStudioStageWatch(Token) . " " . _KLPF_StopStudioStageWatch(Token) . " " . Seen[1] . " " . Seen.Length, "a watch stops once")
		Critical(50)
		KLPF_PollStudioStage(Map(), "studio:typing", 1)
		AssertEqual(50, A_IsCritical)
	} finally Critical(Previous)
}
_PFP_Watch(Answer, *) => PrefetchHome_Answer(Answer)
Test("Private reads: without a watch the worker's end answers (private-read-unwatched)", PrefetchHome_Run.Bind(_PFP_Unwatched))

_PFP_StageHeld(Home) {
	KLPFWorker.generation := 40
	Names := Map()
	for Kind in ["studio", "usage", "widgets"] {
		_PFP_Ask(Kind, Home), Names[Kind] := RegExReplace(KLPFWorker.jobs[Kind . ":typing"]["stage"], "\.\d+\.json$"), KLPF_CancelAll()
		PrefetchHome_Heard(Home), Next := Names[Kind] . "." . KLPFWorker.generation + 1 . ".json"
		FileAppend("held", Next)
		Guard := FSOpenExclusiveGuard(Next), Spawned := Home.Spawns.Length
		try AssertEqual("0 failed: 0", _PFP_Ask(Kind, Home) . " " . PrefetchHome_Heard(Home) . " " . Home.Spawns.Length - Spawned)
		finally FSCloseExclusiveGuard(Guard)
		AssertEqual("ERROR Could not clear the " . _PFP_LABELS[Kind] . " stage before dispatch.", _PFP_Logged(Home))
		FileDelete(Next)
	}
}
Test("Private reads: a file that cannot be cleared stops the request (private-read-stage-held)", PrefetchHome_Run.Bind(_PFP_StageHeld))
