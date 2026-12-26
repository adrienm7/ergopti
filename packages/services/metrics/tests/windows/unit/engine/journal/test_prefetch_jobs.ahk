; tests/unit/metrics/engine/journal/test_prefetch_jobs.ahk

; ==============================================================================
; MODULE: Dashboard Build Job Tests
; DESCRIPTION:
; What a dashboard asks its background worker, why it may be refused, and the one
; answer each job gives: published, handed over, canceled or failed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk





; =========================
; =========================
; ======= 1/ Asking =======
; =========================
; =========================

; The timing arguments every worker takes, as the store's thresholds spell them.
_PFJ_Timings() {
	Text := ""
	for Value in KLW_TimingValues()
		Text .= Value . " "
	return Text
}

; A worker's arguments, one line; the folder and the stage by their names.
_PFJ_Arguments(Home, Spawn, Stage) {
	Text := ""
	for Argument in Spawn.Args {
		AssertTrue(Argument is String, "a command line holds text only")
		Text .= (Argument == Home.Root ? "<home>" : Argument == Stage ? "<stage>" : Argument == Stage . ".request" ? "<request>" : Argument) . " "
	}
	return Text
}

_PFJ_Requests(Home) {
	Common := "/force /ErrorStdOut " . A_ScriptFullPath . " --keystats-prefetch-worker "
	for Sample in [["typing", "full", "prefetch"], ["typing", "live", "delta"], ["typing", "manifest", "delta"], ["apps", "full", "prefetch"], ["apps", "manifest", "prefetch"]] {
		AssertEqual("1 ", KLPF_RequestBuild(Sample[1], Home.Root, Sample[2], 7, Home.Listen) . " " . KLPF_LastBuildRefusal())
		Job := KLPFWorker.jobs[Sample[1]], Spawn := Home.Spawns[A_Index]
		AssertEqual(Sample[1] . ":" . Sample[3] . ":" . Sample[2] . ":" . Job["generation"], PrefetchHome_Jobs())
		Destination := KLPF_PrefetchPath(Sample[1], Home.Root)
		AssertEqual(Destination . ".stage." . KLPFWorker.process_id . "." . KLPFWorker.owner_id . "." . Job["generation"], Job["stage"])
		AssertEqual("7 1 " . Destination . "  0", Job["epoch"] . " " . IsObject(Job["handle"]) . " " . Job["destination"] . " " . Job["request"] . " " . Job["foreground"])
		AssertEqual(A_AhkPath . " " . Common . Sample[1] . " <home> " . Sample[2] . " <stage> <home> " . _PFJ_Timings(), Spawn.Exe . " " . _PFJ_Arguments(Home, Spawn, Job["stage"]))
		KLPF_CancelAll()
	}
	AssertEqual(5, KLPFWorker.generation, "each job has a number of its own")
	AssertEqual(1, KLPF_RequestBuild("apps", Home.Root), "every other choice has a default")
	AssertEqual("full 0 0", KLPFWorker.jobs["apps"]["mode"] . " " . KLPFWorker.jobs["apps"]["epoch"] . " " . KLPFWorker.jobs["apps"]["on_terminal"])
}
Test("Dashboard jobs: a worker is asked for one dashboard and one mode (prefetch-request)", PrefetchHome_Run.Bind(_PFJ_Requests))

_PFJ_SeededRequest(Home) {
	AssertEqual(1, KLPF_RequestBuild("typing", Home.Root, "live", 0, Home.Listen, , Map("day", "é")))
	Job := KLPFWorker.jobs["typing"]
	AssertEqual(Job["stage"] . '.request {"day":"é"}', Job["request"] . " " . FileRead(Job["request"], "UTF-8"))
	AssertTrue(InStr(_PFJ_Arguments(Home, Home.Spawns[1], Job["stage"]), _PFJ_Timings() . "<request> "), "the worker is told where the request is")
	KLPF_CancelBuild("typing")
	AssertEqual("canceled: 0", PrefetchHome_Heard(Home) . " " . FSExists(Job["request"]), "the request goes with its job")
	Long := ""
	loop 6554
		Long .= "0123456789"
	AssertEqual("0 the history request could not be prepared failed: ", KLPF_RequestBuild("typing", Home.Root, "live", 0, Home.Listen, , Map("day", Long)) . " " . KLPF_LastBuildRefusal() . " "
		. PrefetchHome_Heard(Home) . " " . PrefetchHome_Jobs())
	AssertEqual("ERROR Could not prepare metrics history request: Metrics history request exceeds the size limit.", PrefetchHome_Logged(Home))
	AssertEqual(1, Home.Spawns.Length)
}
Test("Dashboard jobs: a delta takes its history receipt along (prefetch-seeded-request)", PrefetchHome_Run.Bind(_PFJ_SeededRequest))

_PFJ_Refusals(Home) {
	global _ReloadTerminalHandoff
	Ask(Which, Folder, Mode) => KLPF_RequestBuild(Which, Folder, Mode, 0, Home.Listen) . " " . KLPF_LastBuildRefusal() . " " . PrefetchHome_Heard(Home)
	for Sample in [["other", Home.Root, "full"], ["typing", "", "full"], ["typing", Home.Root, "range"]]
		AssertEqual("0 an unknown dashboard, an empty store or an unknown mode failed:", Ask(Sample*))
	Suspend(true)
	try AssertEqual("0 the driver is paused canceled: the driver was paused", Ask("typing", Home.Root, "full") . " " . KLPF_LastCancelReason())
	finally Suspend(false)
	Saved := _ReloadTerminalHandoff
	try {
		_ReloadTerminalHandoff := Map("state", "waiting")
		AssertEqual("0 reload handoff keeps workers out canceled: a reload keeps workers out", Ask("typing", Home.Root, "full") . " " . KLPF_LastCancelReason())
	} finally _ReloadTerminalHandoff := Saved
	AssertEqual("0 ", Home.Spawns.Length . " " . PrefetchHome_Jobs())
}
Test("Dashboard jobs: a refused request says why and starts nothing (prefetch-refusals)", PrefetchHome_Run.Bind(_PFJ_Refusals))

_PFJ_Starts(Home) {
	Ask() => KLPF_RequestBuild("apps", Home.Root, "full", 0, Home.Listen) . " " . KLPF_LastBuildRefusal() . " " . PrefetchHome_Heard(Home) . " " . PrefetchHome_Jobs()
	Home.Start := false
	AssertEqual("0 the worker refused to start failed: ", Ask())
	Home.Start := Error("no")
	AssertEqual("0 the worker could not be started failed: ", Ask())
	AssertEqual("ERROR Could not start background metrics projection for 'apps': no", PrefetchHome_Logged(Home))
	Spawn := KLPFWorker.spawn_fn
	Refuse(*) {
		throw Error("never")
	}
	KLPFWorker.spawn_fn := Refuse
	AssertEqual("0 the worker could not be spawned failed: ", Ask())
	AssertEqual("ERROR Could not spawn background metrics projection for 'apps': never", PrefetchHome_Logged(Home))
	KLPFWorker.spawn_fn := Spawn
	Home.Start := () => Home.Spawns[Home.Spawns.Length].Done.Call(1, "", "") || false
	AssertEqual("1  failed: ", Ask(), "a worker that ends while it starts has answered already")
	KLPFWorker.spawn_fn := CancelFirst
	CancelFirst(Args*) {
		KLPF_CancelBuild("apps")
		return Spawn(Args*)
	}
	Kills := Home.Kills
	AssertEqual("0 cancellation won before the worker handle was published canceled:  1", Ask() . " " . Home.Kills - Kills, "a worker nobody waits for is stopped")
}
Test("Dashboard jobs: a worker that does not start has failed (prefetch-starts)", PrefetchHome_Run.Bind(_PFJ_Starts))

_PFJ_Replaced(Home) {
	Ask(Replace) => KLPF_RequestBuild("apps", Home.Root, "full", 0, Home.Listen, Replace) . " " . KLPF_LastBuildRefusal() . " " . PrefetchHome_Heard(Home) . " " . PrefetchHome_Jobs()
	AssertEqual("1   apps:prefetch:full:1", Ask(false))
	AssertEqual("0 an active projection owns the dashboard (no replacement)  apps:prefetch:full:1", Ask(false), "a live refresh waits for the build under way")
	AssertEqual("1  canceled: apps:prefetch:full:2 1", Ask(true) . " " . Home.Kills)
	Home.Kill := false
	AssertEqual("0 a re-entrant owner replaced the canceled projection canceled: apps:prefetch:full:2", Ask(true), "one that will not stop keeps its place")
	AssertEqual("a re-entrant owner replaced the projection", KLPF_LastCancelReason())
}
Test("Dashboard jobs: a new request replaces the one under way when asked to (prefetch-replaced)", PrefetchHome_Run.Bind(_PFJ_Replaced))





; ============================
; ============================
; ======= 2/ Answering =======
; ============================
; ============================

; Asks for a dashboard and writes what its worker would have staged.
_PFJ_Staged(Home, Which, Mode, Text := "new") {
	AssertEqual(1, KLPF_RequestBuild(Which, Home.Root, Mode, 0, Home.Listen))
	Job := KLPFWorker.jobs[Which]
	if Text != ""
		FileAppend(Text, Job["stage"], "UTF-8-RAW")
	return Job
}

_PFJ_Published(Home) {
	Job := _PFJ_Staged(Home, "apps", "full"), Path := Job["destination"]
	FileAppend("old", Path)
	KLPF_LAST_JSON[Path] := "old", KLPF_LAST_JSON["other"] := "kept"
	Home.Spawns[1].Done.Call(0, "", "")
	AssertEqual("ok: new 0 other=kept ", PrefetchHome_Heard(Home) . " " . FileRead(Path) . " " . FSExists(Job["stage"]) . " " . _PFJ_Pairs(KLPF_LAST_JSON) . " " . PrefetchHome_Jobs(),
		"the file replaces the last one, and what was read of it is forgotten")
	Home.Spawns[1].Done.Call(0, "", "")
	AssertEqual("", PrefetchHome_Heard(Home), "a job answers once")
	Job := _PFJ_Staged(Home, "typing", "live")
	Home.Spawns[2].Done.Call(0, "", "")
	AssertEqual("ok:new 0 0", PrefetchHome_Heard(Home) . " " . FSExists(Job["destination"]) . " " . FSExists(Job["stage"]), "a delta is handed over, never published")
	Job := _PFJ_Staged(Home, "apps", "full", "part")
	Home.Spawns[3].Done.Call(KLPFWorker.INCOMPLETE_EXIT_CODE, "why", "")
	AssertEqual("incomplete:part new 0", PrefetchHome_Heard(Home) . " " . FileRead(Path) . " " . FSExists(Job["stage"]), "a partial read never replaces the whole one")
	AssertEqual("WARNING Metrics history read 'apps:full' was incomplete; the dashboard shows the partial counts, not cached: why", PrefetchHome_Logged(Home))
}
_PFJ_Pairs(Values) {
	Text := ""
	for Key, Value in Values
		Text .= Key . "=" . Value
	return Text
}
Test("Dashboard jobs: a whole read is published, a part only shown (prefetch-published)", PrefetchHome_Run.Bind(_PFJ_Published))

_PFJ_Failed(Home) {
	End(Which, Mode, Text, Code, Output := "") {
		Job := _PFJ_Staged(Home, Which, Mode, Text)
		Home.Spawns[Home.Spawns.Length].Done.Call(Code, Output, "")
		return PrefetchHome_Heard(Home) . " " . FSExists(Job["stage"]) . PrefetchHome_Jobs()
	}
	AssertEqual("failed: 0", End("apps", "full", "x", 1, "boom"))
	AssertEqual("WARNING Background metrics projection failed for 'apps' (exit=1): boom", PrefetchHome_Logged(Home))
	AssertEqual("failed: 0", End("apps", "full", "", 0), "a worker without a stage has failed")
	AssertEqual("failed: 0", End("apps", "full", "", KLPFWorker.INCOMPLETE_EXIT_CODE))
	AssertEqual("failed: 0", End("typing", "live", "x", KLPFWorker.FULL_REQUIRED_EXIT_CODE), "without a receipt nothing asks for a full read")
	KLPF_RequestBuild("typing", Home.Root, "live", 0, Home.Listen, , Map("day", "d"))
	Home.Spawns[Home.Spawns.Length].Done.Call(KLPFWorker.FULL_REQUIRED_EXIT_CODE, "", "")
	AssertEqual("full_required:", PrefetchHome_Heard(Home))
	Suspend(true)
	try {
		KLPFWorker.jobs["apps"] := Map("generation", 90, "stage", Home.Root . "s", "kind", "prefetch", "on_terminal", Home.Listen)
		KLPF_OnWorkerDone("apps", 90, 0, "", "")
		AssertEqual("canceled: the driver was paused", PrefetchHome_Heard(Home) . " " . KLPF_LastCancelReason())
	} finally Suspend(false)
	PrefetchHome_Logged(Home)
	for Answer in [false, Error("locked")] {
		KLPFWorker.publish_fn := _PFJ_Publish.Bind(Answer)
		AssertEqual("failed: 0", End("apps", "full", "x", 0))
	}
	AssertEqual("ERROR Background metrics projection could not publish 'apps'.|ERROR Background metrics publish threw for 'apps': locked|ERROR Background metrics projection could not publish 'apps'.",
		PrefetchHome_Logged(Home))
	KLPFWorker.publish_fn := (*) => KLPF_CancelBuild("apps") || true
	AssertEqual("canceled: 0 a cancellation arrived during publication", End("apps", "full", "x", 0) . " " . KLPF_LastCancelReason())
}
Test("Dashboard jobs: a failed read is told once and leaves no file (prefetch-failed)", PrefetchHome_Run.Bind(_PFJ_Failed))

_PFJ_Publish(Answer, *) => PrefetchHome_Answer(Answer)

_PFJ_Strangers(Home) {
	Job := _PFJ_Staged(Home, "apps", "full")
	AssertEqual("0 0 0", KLPF_CompleteJob("typing", 1, "ok") . " " . KLPF_CompleteJob("apps", 9, "ok") . " " . StrLen(PrefetchHome_Heard(Home)))
	KLPF_OnWorkerDone("apps", 9, 0, "", ""), KLPF_OnWorkerDone("typing", 1, 0, "", "")
	AssertEqual("apps:prefetch:full:1", PrefetchHome_Jobs(), "an older worker says nothing about this job")
	AssertEqual("1 failed:", KLPF_CompleteJob("apps", 1, "ok", Home.Root . "other") . " " . PrefetchHome_Heard(Home), "another file is not this job's stage")
	Job := _PFJ_Staged(Home, "apps", "full")
	AssertEqual("1 failed:", KLPF_CompleteJob("apps", 2, "ok") . " " . PrefetchHome_Heard(Home))
	Job := _PFJ_Staged(Home, "apps", "full"), Job["terminal_claimed"] := true
	AssertEqual("0 0 1", KLPF_CompleteJob("apps", 3, "ok", Job["stage"]) . " " . KLPF_CancelBuild("apps") . " " . Job["cancel_requested"], "an answer under way is left to its owner")
}
Test("Dashboard jobs: only a job's own worker ends it (prefetch-strangers)", PrefetchHome_Run.Bind(_PFJ_Strangers))

_PFJ_Canceled(Home) {
	AssertEqual("1 1", KLPF_CancelBuild("apps") . " " . KLPF_CancelAll(), "nothing under way, nothing to stop")
	Job := _PFJ_Staged(Home, "apps", "full")
	AssertEqual("1 1 canceled: 0 the build was canceled ", KLPF_CancelBuild("apps") . " " . Home.Kills . " " . PrefetchHome_Heard(Home) . " " . FSExists(Job["stage"]) . " " . KLPF_LastCancelReason() . " " . PrefetchHome_Jobs())
	Job := _PFJ_Staged(Home, "apps", "full"), Home.Kill := Error("busy")
	AssertEqual("0  1 1", KLPF_CancelAll() . " " . PrefetchHome_Heard(Home) . " " . FSExists(Job["stage"]) . " " . Home.Retries.Length, "a worker that will not stop is asked again later")
	KLPFWorker.settling[8] := {terminate: (*) => false}, KLPFWorker.settling[9] := {terminate: (*) => true}
	Home.Kill := true
	AssertEqual("0 1 canceled:", KLPF_CancelAll() . " " . KLPFWorker.settling.Count . " " . PrefetchHome_Heard(Home), "a worker saving its image is stopped too")
	KLPFWorker.settling[8] := {terminate: (*) => 1}
	AssertEqual("1 0", KLPF_CancelAll() . " " . KLPFWorker.settling.Count)
	KLPFWorker.jobs["apps"] := Map("generation", 5, "stage", "", "handle", 0, "on_terminal", Home.Listen)
	AssertEqual("1 canceled:", KLPF_CancelBuild("apps") . " " . PrefetchHome_Heard(Home), "a job without a worker yet just ends")
}
Test("Dashboard jobs: a canceled job stops its worker, then answers (prefetch-canceled)", PrefetchHome_Run.Bind(_PFJ_Canceled))

_PFJ_Listeners(Home) {
	AssertEqual("0 1 ok:", KLPF_InvokeTerminal(0, "ok") . " " . KLPF_InvokeTerminal(Home.Listen, "ok") . " " . PrefetchHome_Heard(Home))
	Throwing(Value) => (*) => _PFJ_Throw(Value)
	AssertEqual("0 ERROR Background metrics terminal callback failed (status=ok): why", KLPF_InvokeTerminal(Throwing(Error("why")), "ok") . " " . PrefetchHome_Logged(Home))
	AssertEqual("0 ERROR Background metrics terminal callback failed (status=failed): non-Error exception", KLPF_InvokeTerminal(Throwing("private"), "failed") . " " . PrefetchHome_Logged(Home))
	Note(Complete, Diagnostic := "") => KLPF_NoteReadCompleteness("k", Complete, Diagnostic) . " " . PrefetchHome_Logged(Home)
	AssertEqual("0 ", Note(true))
	AssertEqual("1 WARNING Metrics history read 'k' was incomplete; the dashboard shows the partial counts, not cached: why", Note(false, "why"))
	AssertEqual("0 ", Note(false, "why"), "the same trouble is told once")
	AssertEqual("1 INFO Metrics history read 'k' is complete again; the dashboard shows the whole history.", Note(true))
	AssertEqual("0 ", Note(true))
}
_PFJ_Throw(Value) {
	throw Value
}
Test("Dashboard jobs: a listener's failure is contained, a partial read told once (prefetch-listeners)", PrefetchHome_Run.Bind(_PFJ_Listeners))

_PFJ_Diagnostics() {
	for Sample in [["", "", "no output captured"], [" a`r`nb`n", "", "a b"], ["a", "b", "a b"], ["", "b", "b"], [" `n", " ", "no output captured"]]
		AssertEqual(Sample[3], KLPF_WorkerDiagnostic(Sample[1], Sample[2]))
	Long := StrReplace(Format("{:400}", ""), " ", "x")
	AssertEqual(Long, KLPF_WorkerDiagnostic(Long))
	AssertEqual(SubStr(Long, 2) . "z", KLPF_WorkerDiagnostic(Long . "z"), "a long output keeps its end")
	AssertEqual("0 1 x 3221225471 4294967296", KLPF_WorkerExitText(0) . " " . KLPF_WorkerExitText(1) . " " . KLPF_WorkerExitText("x") . " " . KLPF_WorkerExitText(0xBFFFFFFF) . " " . KLPF_WorkerExitText(0x100000000))
	for Code, Name in Map(0xC0000000, "unnamed NTSTATUS", 0xFFFFFFFF, "unnamed NTSTATUS", 0xC0000005, "access violation", 0xC0000017, "out of memory", 0xC00000FD, "stack overflow",
		0xC000012D, "commit limit reached: out of memory and page file", 0xC0000409, "fail-fast exception", 0xC000041D, "unhandled exception inside a Windows callback, such as a failed allocation")
		AssertEqual(Code . Format(" = 0x{:08X}, a crash: ", Code) . Name, KLPF_WorkerExitText(Code))
	Failure := Error("private")
	AssertEqual("keystats-prefetch-worker: p failed (Error at test_prefetch_jobs.ahk:" . Failure.Line . ").`n", KLPF_WorkerFailureDiagnostic("p", Failure))
	Failure.File := ""
	AssertEqual("keystats-prefetch-worker: p failed (Error).`n", KLPF_WorkerFailureDiagnostic("p", Failure))
	AssertEqual("keystats-prefetch-worker: p failed (Map).`nkeystats-prefetch-worker: p failed (failure).`n", KLPF_WorkerFailureDiagnostic("p", Map()) . KLPF_WorkerFailureDiagnostic("p", ""))
}
Test("Dashboard jobs: a dead worker is described without its data (prefetch-diagnostics)", _PFJ_Diagnostics)
