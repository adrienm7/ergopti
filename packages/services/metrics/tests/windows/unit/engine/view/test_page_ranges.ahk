; tests/unit/metrics/engine/view/test_page_ranges.ahk

; ==============================================================================
; MODULE: Dashboard Page Range Tests
; DESCRIPTION:
; How a chosen range is read from the page's request, handed over as a private
; file and let go, and what the page hears when it cannot have one.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

; A finished range of the page, as the worker leaves it.
_DWR_Stage(Home) {
	static Serial := 0
	Path := Home.Root . "range" . ++Serial
	FileAppend("{}", Path, "UTF-8-RAW")
	return Path
}
_DWR_Terminal(Status, Id := 7) => '{"request_id":' . Id . ',"status":"' . Status . '","type":"range_terminal"}'





; ==============================
; ==============================
; ======= 1/ The request =======
; ==============================
; ==============================

_DWR_Request(Home) {
	Ask(Fields) {
		Answer := KLWV_NormalizeRangeRequest("{" . Fields . "}")
		return Answer["request_id"] . " " . _WKB_Text(Answer["query"])
	}
	AssertEqual('7 {apps:[b.exe a.exe B.exe] end_date:2026-03-04 start_date:2026-03-01}', Ask('"request_id":7,"start_date":"2026-03-01","end_date":"2026-03-04","apps":["b.exe","","a.exe",5,"b.exe","B.exe"]'))
	Open := "7 " . _WKB_Text(Map("start_date", "", "end_date", "", "apps", []))
	AssertEqual(Open . Open . Open, Ask('"request_id":7') . Ask('"request_id":7,"start_date":"","end_date":"","apps":[]') . Ask('"request_id":7,"apps":"a.exe"'), "no bound is an open one")
	AssertEqual("7 " . _WKB_Text(Map("start_date", "2026-03-04", "end_date", "2026-03-04", "apps", [])), Ask('"request_id":7,"start_date":"2026-03-04","end_date":"2026-03-04"'), "one day")
	AssertEqual("7 0", RegExReplace(Ask('"request_id":7,"start_date":"2026-03-04"'), " \{.*", " 0"))
	Dashboard_Logged(Home)
	for Text in ["[1]", "5"]
		AssertEqual("0 0", (Answer := KLWV_NormalizeRangeRequest(Text))["request_id"] . " " . Answer["query"])
	AssertEqual("", Dashboard_Logged(Home))
	AssertEqual("0 0", (Answer := KLWV_NormalizeRangeRequest("nope"))["request_id"] . " " . Answer["query"])
	AssertEqual("WARNING Range request rejected — missing or invalid request id.", Dashboard_Logged(Home))
	for Id in ['"x":1', '"request_id":"7"', '"request_id":0', '"request_id":-1', '"request_id":1.5', '"request_id":null'] {
		AssertEqual("0 0", Ask(Id))
		AssertEqual("WARNING Range request rejected — missing or invalid request id.", Dashboard_Logged(Home), Id)
	}
	for Dates in ['"start_date":[]', '"end_date":{}', '"start_date":5'] {
		AssertEqual("7 0", Ask('"request_id":7,' . Dates))
		AssertEqual("WARNING Range request rejected — date bounds must be strings.", Dashboard_Logged(Home), Dates)
	}
	for Dates in [["2026-3-04", ""], ["", "2026-02-30"], ["2026-03-04x", "2026-03-05"]] {
		AssertEqual("7 0", Ask('"request_id":7,"start_date":"' . Dates[1] . '","end_date":"' . Dates[2] . '"'))
		AssertEqual("WARNING Range request rejected — non-ISO date(s) '" . Dates[1] . "'…'" . Dates[2] . "'.", Dashboard_Logged(Home))
	}
	AssertEqual("7 0", Ask('"request_id":7,"start_date":"2026-03-05","end_date":"2026-03-04"'))
	AssertEqual("WARNING Range request rejected — start '2026-03-05' is after end '2026-03-04'.", Dashboard_Logged(Home))
	AssertEqual("1 1 0 0", KLWV_IsIsoDate("") . " " . KLWV_IsIsoDate("2024-02-29") . " " . KLWV_IsIsoDate("2026-04-31") . " " . KLWV_IsIsoDate("today"))
}
Test("Page ranges: a request is read strictly, and a refusal says why (range-request)", Dashboard_Run.Bind(_DWR_Request))





; ===============================
; ===============================
; ======= 2/ Handing over =======
; ===============================
; ===============================

_DWR_Handed(Home) {
	Entry := Dashboard_Window(Home, "typing"), Stage := _DWR_Stage(Home)
	AssertEqual(1, KLWV_OnRangeBuildTerminal("typing", 1, 7, "ok", Stage))
	Owner := Entry["range_stage"], Host := "range-" . StrLower(Owner["token"]) . ".ergopti.metrics"
	AssertEqual("0 {} " . Stage . ".mount " . Stage . ".mount\range.json", FSExists(Stage) . " " . FileRead(Owner["stage"]) . " " . Owner["directory"] . " " . Owner["stage"])
	AssertEqual("page.SetVirtualHostNameToFolderMapping " . Host . " " . Stage . ".mount 1", Dashboard_Calls(Home))
	Script := Home.Scripts[1]
	AssertEqual(KLWV_BuildRangeScript("https://" . Host . "/range.json", 7, Owner["token"]), Script.Text)
	Script.Ok.Call("null")
	AssertEqual("1 ", Entry.Has("range_stage") . " " . Dashboard_Posts(Home), "the page is still reading")
	Next := _DWR_Stage(Home)
	AssertEqual("1 0 0 page.ClearVirtualHostNameToFolderMapping " . Host, KLWV_OnRangeBuildTerminal("typing", 1, 8, "incomplete", Next) . " " . FSExists(Owner["stage"]) . " " . (DirExist(Owner["directory"]) ? 1 : 0) . " " . StrSplit(Dashboard_Calls(Home), "|")[1])
	Latest := Entry["range_stage"]
	AssertTrue(InStr(Latest["stage"], Next) = 1 && Latest["token"] != Owner["token"])
	Script.Fail.Call(Error("late"))
	AssertEqual("1 ", (Entry["range_stage"] == Latest) . " " . Dashboard_Posts(Home), "an earlier range's end changes nothing")
	Home.Scripts[2].Fail.Call(Error("page"))
	AssertEqual("0 0 " . _DWR_Terminal("failed", 8), Entry.Has("range_stage") . " " . FSExists(Latest["stage"]) . " " . Dashboard_Posts(Home))
}
Test("Page ranges: the page fetches its range from a folder of its own (range-handed)", Dashboard_Run.Bind(_DWR_Handed))

_DWR_Refused(Home) {
	Entry := Dashboard_Window(Home, "typing")
	End(Status, Stage := "", Epoch := 1) => KLWV_OnRangeBuildTerminal("typing", Epoch, 7, Status, Stage) . " " . (Stage != "" && FSExists(Stage) ? 1 : 0) . " " . Dashboard_Posts(Home)
	AssertEqual("0 0 ", End("ok", _DWR_Stage(Home), 2), "a page that is gone")
	AssertEqual("1 0 " . _DWR_Terminal("failed") . "|1 0 " . _DWR_Terminal("canceled"), End("failed", _DWR_Stage(Home)) . "|" . End("canceled"))
	AssertEqual("1 0 " . _DWR_Terminal("failed") . "|1 0 " . _DWR_Terminal("failed"), End("ok") . "|" . End("ok", Home.Root . "none"))
	AssertEqual("1 0 ", Dashboard_Paused(() => End("ok", _DWR_Stage(Home))))
	AssertEqual("7 canceled 1", Entry["pending_range_terminal"]["request_id"] . " " . Entry["pending_range_terminal"]["status"] . " " . Entry["pending_range_terminal"]["epoch"])
	Entry.Delete("pending_range_terminal"), Dashboard_Logged(Home)
	Stage := _DWR_Stage(Home)
	DirCreate(Stage . ".mount")
	AssertEqual("0 0 " . _DWR_Terminal("failed") . "|ERROR Range mount preparation failed.", End("ok", Stage) . "|" . Dashboard_Logged(Home))
	Entry["webview"].Fails := "SetVirtualHostNameToFolderMapping", Stage := _DWR_Stage(Home), Dashboard_Calls(Home)
	AssertEqual("0 0 " . _DWR_Terminal("failed") . " 0", End("ok", Stage) . " " . (DirExist(Stage . ".mount") ? 1 : 0))
	AssertTrue(InStr(Dashboard_Calls(Home), "|page.ClearVirtualHostNameToFolderMapping "), "what may have been mounted is released")
	Entry["webview"].Fails := "", Home.Script := Error("closed"), Stage := _DWR_Stage(Home)
	AssertEqual("0 0 " . _DWR_Terminal("failed") . " 0", End("ok", Stage) . " " . Entry.Has("range_stage"))
}
Test("Page ranges: a range that cannot be shown is answered and removed (range-refused)", Dashboard_Run.Bind(_DWR_Refused))

_DWR_Interrupted(Home) {
	; Each step of the hand-over may let the window close, change or pause.
	Meanwhile(Change) {
		Entry := Dashboard_Window(Home, "typing"), Stage := _DWR_Stage(Home), Page := Entry["webview"]
		Page.DefineProp("SetVirtualHostNameToFolderMapping", {Call: (*) => Change(Entry)})
		Scripts := Home.Scripts.Length
		try Answer := KLWV_OnRangeBuildTerminal("typing", 1, 7, "ok", Stage)
		finally Suspend(false)
		return Answer . " " . (DirExist(Stage . ".mount") ? 1 : 0) . " " . Home.Scripts.Length - Scripts . " " . Dashboard_Posts(Home) . (Entry.Has("pending_range_terminal") ? Entry["pending_range_terminal"]["status"] : "")
	}
	AssertEqual("0 0 0 ", Meanwhile((Entry) => KLWV.windows.Delete("typing")))
	AssertEqual("0 0 0 ", Meanwhile((Entry) => Entry["epoch"] := 2))
	AssertEqual("0 0 0 ", Meanwhile((Entry) => Entry["range_stage"] := Map("token", "x", "stage", "")))
	AssertEqual("1 0 0 canceled", Meanwhile((Entry) => Suspend(true)))
	; The same while the range before it is let go.
	Before(Change) {
		Entry := Dashboard_Window(Home, "typing"), Stage := _DWR_Stage(Home)
		Entry["range_stage"] := Map("token", "x", "stage", _DWR_Stage(Home), "mounted", true, "host", "h")
		Entry["webview"].DefineProp("ClearVirtualHostNameToFolderMapping", {Call: (*) => Change(Entry)})
		Dashboard_Calls(Home)
		try Answer := KLWV_OnRangeBuildTerminal("typing", 1, 7, "ok", Stage)
		finally Suspend(false)
		return Answer . " " . FSExists(Stage) . " " . Dashboard_Calls(Home) . (Entry.Has("pending_range_terminal") ? Entry["pending_range_terminal"]["status"] : "")
	}
	AssertEqual("0 0 ", Before((Entry) => KLWV.windows.Delete("typing")))
	AssertEqual("0 0 ", Before((Entry) => Entry["range_stage"] := Map("token", "y", "stage", "")))
	AssertEqual("1 0 canceled", Before((Entry) => Suspend(true)))
}
Test("Page ranges: a window that changes during the hand-over keeps nothing (range-interrupted)", Dashboard_Run.Bind(_DWR_Interrupted))





; =============================
; =============================
; ======= 3/ Letting go =======
; =============================
; =============================

_DWR_Consumed(Home) {
	Entry := Dashboard_Window(Home, "typing"), Stage := _DWR_Stage(Home)
	Owner := Map("token", "Tok", "stage", Stage), Entry["range_stage"] := Owner
	Read(Text, Epoch := 1) => KLWV_ConsumeRangeStage("typing", Epoch, Entry, Text) . FSExists(Stage)
	for Text in ["{", "[]", "{}", '{"token":5}', '{"token":"tok"}', '{"token":""}']
		AssertEqual("01", Read(Text), Text)
	AssertEqual("01", Read('{"token":"Tok"}', 2))
	AssertEqual("10 0", Read('{"token":"Tok"}') . " " . Entry.Has("range_stage"))
	AssertEqual("00", Read('{"token":"Tok"}'), "once")
	AssertEqual("0 0 0", KLWV_RetireRangeStage(0) . " " . KLWV_RetireRangeStage(Entry) . " " . KLWV_RetireRangeStage(Entry, {}))
	Entry["range_stage"] := Owner, Old := Map("token", "o", "stage", _DWR_Stage(Home), "mounted", true, "host", "h")
	AssertEqual("1 1 0 page.ClearVirtualHostNameToFolderMapping h", KLWV_RetireRangeStage(Entry, Old) . " " . (Entry["range_stage"] == Owner) . " " . FSExists(Old["stage"]) . " " . Dashboard_Calls(Home), "an older one leaves the newer in place")
	AssertEqual("0 1 ", Old["mounted"] . " " . KLWV_RetireRangeStage(Entry, Old) . " " . Dashboard_Calls(Home), "a folder is released once")
	Entry["webview"].Fails := "ClearVirtualHostNameToFolderMapping", Old["mounted"] := true, Dashboard_Logged(Home)
	AssertEqual("1 ERROR Range mount release failed.", KLWV_RetireRangeStage(Entry, Old) . " " . Dashboard_Logged(Home))
	KLWV_RangeScriptSettled("typing", 1, Entry, 7, Owner, true)
	AssertEqual("1 ", Entry.Has("range_stage") . " " . Dashboard_Posts(Home))
	KLWV_RangeScriptSettled("typing", 2, Entry, 7, Owner, false)
	AssertEqual("0 ", Entry.Has("range_stage") . " " . Dashboard_Posts(Home), "the page that asked is gone")
}
Test("Page ranges: the page's own token lets a range go (range-consumed)", Dashboard_Run.Bind(_DWR_Consumed))

_DWR_Terminals(Home) {
	Entry := Dashboard_Window(Home, "typing")
	Waiting() => Entry.Has("pending_range_terminal") ? Entry["pending_range_terminal"]["request_id"] . Entry["pending_range_terminal"]["status"] : "none"
	AssertEqual("0 0", KLWV_QueueRangeTerminal("typing", 2, 5, "ok") . " " . KLWV_SendRangeTerminal("typing", 2, 5, "ok"))
	AssertEqual("1 0 1 1 6b", KLWV_QueueRangeTerminal("typing", 1, 5, "a") . " " . KLWV_QueueRangeTerminal("typing", 1, 4, "x") . " " . KLWV_QueueRangeTerminal("typing", 1, 5, "a") . " " . KLWV_QueueRangeTerminal("typing", 1, 6, "b") . " " . Waiting(), "the latest answer waits")
	AssertEqual("1 " . _DWR_Terminal("ok") . " 6b", KLWV_SendRangeTerminal("typing", 1, 7, "ok") . " " . Dashboard_Posts(Home) . " " . Waiting())
	Dashboard_Paused(() => KLWV_FlushPendingRangeTerminals())
	AssertEqual("", Dashboard_Posts(Home))
	Dashboard_Window(Home, "apps")
	KLWV_FlushPendingRangeTerminals()
	AssertEqual(_DWR_Terminal("b", 6) . " none", Dashboard_Posts(Home) . " " . Waiting())
	AssertEqual("1  9c", Dashboard_Paused(() => KLWV_SendRangeTerminal("typing", 1, 9, "c")) . " " . Dashboard_Posts(Home) . " " . Waiting())
	Home.Post := Error("gone"), Dashboard_Logged(Home)
	AssertEqual("1 10d ERROR KLWV_SendRangeTerminal: terminal delivery failed for 'typing': gone", KLWV_SendRangeTerminal("typing", 1, 10, "d") . " " . Waiting() . " " . Dashboard_Logged(Home))
	Home.Post := 0, Dashboard_Posts(Home), Entry["navigation_url"] := "u"
	KLWV_OnSuspendResume()
	AssertEqual('{"host_epoch":1,' . SubStr(_DWR_Terminal("d", 10), 2), Dashboard_Posts(Home))
}
Test("Page ranges: an answer the page could not take waits for it (range-terminals)", Dashboard_Run.Bind(_DWR_Terminals))

_DWR_Mount(Home) {
	Entry := Dashboard_Window(Home, "typing"), Stage := _DWR_Stage(Home), Owner := Map("token", "AbC", "stage", Stage)
	KLWV_ReleaseRangeMount(Entry, Owner)
	AssertEqual("https://range-abc.ergopti.metrics/range.json 1", KLWV_PrepareRangeMount(Entry, Owner, 2) . " " . Owner["mounted"])
	AssertEqual("page.SetVirtualHostNameToFolderMapping range-abc.ergopti.metrics " . Stage . ".mount 2", Dashboard_Calls(Home), "the page sees this one file")
	Again := Map("token", "x", "stage", Stage)
	AssertEqual("Error: Range mount destination already exists. 0", ReaderLedger_Refusal(() => KLWV_PrepareRangeMount(Entry, Again, 2)) . " " . Again.Has("mounted"))
	KLWV_ReleaseRangeMount(Entry, Owner), KLWV_ReleaseRangeMount(Entry, Owner)
	AssertEqual("page.ClearVirtualHostNameToFolderMapping range-abc.ergopti.metrics", Dashboard_Calls(Home))
	Script := KLWV_BuildRangeScript('u"rl', 7, 't"k')
	for Part in ['fetch("u\"rl")', "receive_range_data(p,7)", "complete_range_request(7,'failed')", "action:'range_consumed'", 'token:"t\"k"']
		AssertContains(Script, Part)
}
Test("Page ranges: the folder holds the one file and is released once (range-mount-parts)", Dashboard_Run.Bind(_DWR_Mount))
