; tests/unit/metrics/engine/view/test_rebuild_display.ahk

; ==============================================================================
; MODULE: Rebuild Display Tests
; DESCRIPTION:
; What an open dashboard shows of a history being read again: the progress bar,
; the days read so far, and how the bar ends.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

_DWB_Put(Path, Text) => (FSDelete(Path), FileAppend(Text, Path, "UTF-8-RAW"))
_DWB_Bar(Text) => '{"type":"rebuild_progress","progress":' . Text . '}'
_DWB_Days(Text) => '{"type":"prefetch","blob":' . Text . '}'

_DWB_Watch(Home) {
	AssertEqual("0 0 0", KLWV_ArmRebuildWatch("apps", 1) . " " . KLWV_DisarmRebuildWatch(0) . " " . KLWV_DisarmRebuildWatch(Map()))
	Entry := Dashboard_Window(Home)
	AssertEqual("0 1 rebuild_watch 1000", KLWV_ArmRebuildWatch("apps", 2) . " " . KLWV_ArmRebuildWatch("apps", 1) . " " . Dashboard_Timers(Home))
	AssertTrue(Entry["rebuild_watch"] == Home.Last)
	AssertEqual("1 0 rebuild_watch 0 1", KLWV_DisarmRebuildWatch(Entry) . " " . KLWV_DisarmRebuildWatch(Entry) . " " . Dashboard_Timers(Home) . " " . (Home.Last != 0))
	KLWV.rebuild_watch_timer_fn := 0
	AssertEqual("1 1 1 0", KLWV_ArmRebuildWatch("apps", 1) . " " . Entry.Has("rebuild_watch") . " " . KLWV_DisarmRebuildWatch(Entry) . " " . Entry.Has("rebuild_watch"))
}
Test("Rebuild display: a page looks once a second while it is open (display-watch)", Dashboard_Run.Bind(_DWB_Watch))

_DWB_Shown(Home) {
	Look(Epoch := 1) => KLWV_RebuildWatchTick("apps", Epoch) . " " . Dashboard_Posts(Home)
	AssertEqual("0 ", Look())
	Entry := Dashboard_Window(Home), Bar := KLPF_RebuildProgressPath(Home.Root), Days := KLPF_PartialSnapshotPath("apps", Home.Root)
	_DWB_Put(Bar, '{"percent":5}'), _DWB_Put(Days, '{"d":1}')
	AssertEqual("0 ", Look(), "no read under way")
	KLPFWorker.jobs["apps"] := Map("generation", 1)
	AssertEqual("0 ", Look())
	KLPFWorker.jobs["apps"]["started_at"] := A_Now
	AssertEqual("0 0 ", Look(2) . Dashboard_Paused(Look))
	Both := "1 " . _DWB_Bar('{"percent":5}') . "|" . _DWB_Days('{"d":1}')
	AssertEqual(Both . " 1", Look() . " " . Entry["rebuild_shown"])
	AssertEqual("0 ", Look(), "nothing new")
	_DWB_Put(Bar, '{"percent":50}')
	AssertEqual("1 " . _DWB_Bar('{"percent":50}'), Look())
	_DWB_Put(Days, '{"d":12}')
	AssertEqual("1 " . _DWB_Days('{"d":12}'), Look())
	Entry.Delete("progress_stamp"), Entry.Delete("partial_stamp"), KLPFWorker.jobs["apps"]["started_at"] := DateAdd(A_Now, 1, "Hours")
	AssertEqual("0 ", Look(), "what a dead worker left")
	KLPFWorker.jobs["apps"]["started_at"] := "2020"
	_DWB_Put(Bar, ""), FileDelete(Days)
	AssertEqual("0 0", Look() . Entry.Has("progress_stamp"))
	_DWB_Put(Bar, "{}"), Home.Post := Error("gone"), Dashboard_Logged(Home), Entry["rebuild_shown"] := false
	AssertEqual("0 0 ERROR Rebuild snapshot delivery failed for 'apps': gone", SubStr(Look(), 1, 1) . " " . Entry["rebuild_shown"] . " " . Dashboard_Logged(Home))
	Home.Post := 0, Entry["navigation_url"] := "u", _DWB_Put(Bar, "{ }")
	AssertEqual('1 {"host_epoch":1,' . SubStr(_DWB_Bar("{ }"), 2), Look())
}
Test("Rebuild display: each new step is shown once (display-steps)", Dashboard_Run.Bind(_DWB_Shown))

_DWB_File(Home) {
	Entry := Dashboard_Window(Home), Path := Home.Root . "file", Job := Map("started_at", "2020")
	Send(Of := Entry, Epoch := 1) => KLWV_DeliverRebuildFile("apps", Of, Epoch, Job, Path, "slot", "<", ">") . " " . Dashboard_Posts(Home)
	AssertEqual("0 ", Send())
	_DWB_Put(Path, "x")
	AssertEqual("0 |0 ", Send(Entry.Clone()) . "|" . Send(, 2), "the page changed")
	AssertEqual("1 <x> " . FileGetTime(Path) . ":1", Send() . " " . Entry["slot"])
	Entry.Delete("slot"), Job.Delete("started_at")
	AssertEqual("0 ", Send())
	Job["started_at"] := FileGetTime(Path)
	AssertEqual("1 <x>", Send(), "written in the second the worker started")
}
Test("Rebuild display: a file is sent as it stands (display-file)", Dashboard_Run.Bind(_DWB_File))

_DWB_Settle(Home) {
	Settle(Status, Epoch := 1) => KLWV_SettleRebuildProgress("apps", Epoch, Status) . " " . Dashboard_Posts(Home)
	AssertEqual("0 ", Settle("ok"))
	Entry := Dashboard_Window(Home)
	AssertEqual("0 ", Settle("ok"), "no bar was shown")
	Entry["rebuild_shown"] := true
	AssertEqual("0 0 0 1", Settle("ok", 2) . Settle("canceled") . Settle("full_required") . Entry["rebuild_shown"], "another read takes the bar over")
	for Status, State in Map("ok", "done", "incomplete", "done", "failed", "failed") {
		Entry["rebuild_shown"] := true, Entry["progress_stamp"] := 1, Entry["partial_stamp"] := 1, Dashboard_Logged(Home)
		AssertEqual("1 " . _DWB_Bar('{"state":"' . State . '"}') . " 0 0 0", Settle(Status) . " " . Entry["rebuild_shown"] . " " . Entry.Has("progress_stamp") . " " . Entry.Has("partial_stamp"))
		AssertEqual(State = "failed" ? "WARNING Metrics rebuild worker for 'apps' ended with 'failed'; the dashboard shows the failure." : "", Dashboard_Logged(Home))
	}
	Entry["rebuild_shown"] := true, Home.Post := Error("gone")
	AssertEqual("0", SubStr(Settle("ok"), 1, 1))
	AssertEqual("ERROR Rebuild state delivery failed for 'apps': gone", Dashboard_Logged(Home))
	Home.Post := 0
	for End in [KLWV_OnFirstBuildTerminal.Bind("apps", 1, 0), KLWV_OnFullBuildTerminal.Bind("apps", 1, 0), KLWV_OnBuildTerminal.Bind("apps", 1)] {
		Entry["rebuild_shown"] := true, Entry["first_paint_done"] := false
		End("failed")
		AssertEqual(_DWB_Bar('{"state":"failed"}'), Dashboard_Posts(Home), "every read ends the bar " . A_Index)
	}
}
Test("Rebuild display: the bar ends with its read (display-settled)", Dashboard_Run.Bind(_DWB_Settle))
