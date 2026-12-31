; tests/unit/metrics/engine/view/test_page_messages.ahk

; ==============================================================================
; MODULE: Dashboard Page Message Tests
; DESCRIPTION:
; What each request of a dashboard page starts, which are refused and what the
; page hears back, with the driver running or paused.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

; Sends a page's message to the driver.
_DPM_Send(Entry, Text, Source := "") {
	return KLWV_OnWebMessage(Entry["which"], Entry["epoch"], Entry["webview"], {Source: Source, TryGetWebMessageAsString: (*) => PrefetchHome_Answer(Text)})
}
; The jobs, posts and timers a message left, and forgets them.
_DPM_Left(Home) {
	Text := PrefetchHome_Jobs() . "/" . Dashboard_Posts(Home) . "/" . Dashboard_Timers(Home)
	KLPF_CancelAll(), Dashboard_Posts(Home), Dashboard_Timers(Home)
	return Text
}





; ============================
; ============================
; ======= 1/ Admission =======
; ============================
; ============================

_DPM_Admission(Home) {
	Entry := Dashboard_Window(Home, "apps", 3), Refresh := '{"action":"request_refresh"}'
	_DPM_Send(Entry, Refresh)
	AssertEqual("apps:prefetch:full:1//", _DPM_Left(Home))
	KLWV_OnWebMessage("apps", 2, Entry["webview"], {Source: "", TryGetWebMessageAsString: (*) => Refresh})
	AssertEqual("//", _DPM_Left(Home), "an earlier opening's page")
	KLWV_OnWebMessage("apps", 3, Dashboard_Page(Home), {Source: "", TryGetWebMessageAsString: (*) => Refresh})
	AssertEqual("//", _DPM_Left(Home), "another page")
	for Text in ["", Error("no text"), "words", '{"action":"unknown"}', '{"action":""}'] {
		_DPM_Send(Entry, Text)
		AssertEqual("//", _DPM_Left(Home), "message " . A_Index)
	}
	_DPM_Send(Entry, '{ "action" : "request_refresh" }')
	AssertEqual("apps:prefetch:full:2//", _DPM_Left(Home))
	Entry["navigation_url"] := "https://page/"
	for Source in ["", "https://other/", "https://Page/"] {
		_DPM_Send(Entry, Refresh, Source)
		AssertEqual("//", _DPM_Left(Home), "a page the window left " . A_Index)
	}
	_DPM_Send(Entry, Refresh, "https://page/")
	AssertEqual("apps:prefetch:full:3//", _DPM_Left(Home))
	KLWV_OnWebMessage("apps", 3, Entry["webview"], {Source: "https://page/", TryGetWebMessageAsString: (*) => (Entry["navigation_url"] := "https://next/", Refresh)})
	AssertEqual("//", _DPM_Left(Home), "it navigated meanwhile")
	Entry.Delete("webview")
	KLWV_OnWebMessage("apps", 3, 0, 0)
}
Test("Page messages: only the page on show is heard (message-admission)", Dashboard_Run.Bind(_DPM_Admission))

_DPM_Owner(Home) {
	Entry := Dashboard_Window(Home, "apps", 3), Page := Entry["webview"]
	Owns(Has := false, Url := "", View := Page, Epoch := 3) => _KLWV_OwnsMessage("apps", Entry, Epoch, View, Has, Url)
	AssertEqual("1 0 0 0", Owns() . " " . Owns(, , Dashboard_Page(Home)) . " " . Owns(, , , 2) . " " . Owns(true, "u"))
	Entry["navigation_url"] := "u"
	AssertEqual("0 1 0", Owns() . " " . Owns(true, "u") . " " . Owns(true, "U"))
	KLWV.windows["apps"] := Entry.Clone()
	AssertEqual(0, Owns(true, "u"), "a window opened anew")
	Said := []
	Note := (Tag, Message, Which, Length) => Said.Push(Tag . " " . Format(Message, Which, Length))
	AssertEqual("1 1 1", _KLWV_LogBridgeReceipt("typing", "abc", Note) . " " . _KLWV_LogBridgeReceipt("apps", "", Note) . " " . _KLWV_LogBridgeReceipt("secret", "ab", Note))
	AssertEqual("Keystats KLWV_OnWebMessage: dashboard=typing, payload_length=3.|Keystats KLWV_OnWebMessage: dashboard=apps, payload_length=0.|Keystats KLWV_OnWebMessage: dashboard=unknown, payload_length=2.", Said[1] . "|" . Said[2] . "|" . Said[3])
	AssertEqual("0 ERROR WebView diagnostic emission failed: full", _KLWV_TryDiagnostic("x", _DPM_Throw) . " " . Dashboard_Logged(Home))
}
_DPM_Throw(*) {
	throw Error("full")
}
Test("Page messages: what a window owns is checked again after each step (message-owner)", Dashboard_Run.Bind(_DPM_Owner))





; ===========================
; ===========================
; ======= 2/ Requests =======
; ===========================
; ===========================

_DPM_Goal(Home) {
	Entry := Dashboard_Window(Home, "apps", 3), Stored := [], Before := KLPresence.goal_minutes
	Store(Path, Minutes) => (Stored.Push(Path . "=" . Minutes), IsInteger(Minutes) ? KLPresence.goal_minutes := Minutes : 0)
	KLPresence.goal_minutes := 120
	try {
		_DPM_Send(Entry, '{"action":"goal"}')
		Dashboard_LetTimersRun()
		AssertEqual('/{"type":"goal","minutes":120}/', _DPM_Left(Home), "an opened page hears the goal in use")
		KLWV_AnswerGoal("apps", 3, '{"action":"goal","minutes":45}', Store)
		KLWV_AnswerGoal("apps", 3, '{"action":"goal","minutes":"many"}', Store)
		KLWV_AnswerGoal("apps", 3, "words", Store)
		KLWV_AnswerGoal("apps", 2, '{"action":"goal","minutes":60}', Store)
		AssertEqual("metrics.goal_minutes=45 metrics.goal_minutes=many", Stored[1] . " " . Stored[2] . (Stored.Length = 2 ? "" : " more"))
		Heard := '{"type":"goal","minutes":45}'
		AssertEqual("/" . Heard . Heard . Heard . "/", StrReplace(_DPM_Left(Home), "|"), "after a change it kept or refused")
	} finally KLPresence.goal_minutes := Before
}
Test("Page messages: the daily goal is stored, then said (message-goal)", Dashboard_Run.Bind(_DPM_Goal))

_DPM_Ready(Home) {
	Entry := Dashboard_Window(Home), Path := KLPF_PrefetchPath("apps", Home.Root)
	_DPM_Send(Entry, '{"action":"ready"}')
	AssertEqual("// 0", _DPM_Left(Home) . " " . Entry.Has("first_paint_done"), "nothing to show yet")
	FileAppend('{"a":1}', Path, "UTF-8-RAW")
	_DPM_Send(Entry, '{"action":"ready"}')
	AssertEqual('/{"type":"prefetch","blob":{"a":1}}/full_build -2000 1', _DPM_Left(Home) . " " . Entry["first_paint_done"])
	_DPM_Send(Entry, '{"action":"ready"}')
	AssertEqual('/{"type":"prefetch","blob":{"a":1}}/', _DPM_Left(Home), "painted already")
	Entry["first_paint_done"] := false
	KLPF_RequestBuild("apps", Home.Root, "full")
	_DPM_Send(Entry, '{"action":"ready"}')
	AssertEqual('apps:prefetch:full:1/{"type":"prefetch","blob":{"a":1}}/ 0', _DPM_Left(Home) . " " . Entry["first_paint_done"], "the build under way will paint")
	Dashboard_LetTimersRun()
	AssertTrue(Home.Scripts.Length > 0 && InStr(Home.Scripts[1].Text, "window._i18n_strings={") = 1, "the page gets its strings first")
}
Test("Page messages: a loaded page is painted from the last read (message-ready)", Dashboard_Run.Bind(_DPM_Ready))

_DPM_Editor(Home) {
	Asked := []
	Ports := Map("defer", (Callback, Period) => Asked.Push(Period))
	for Which in ["apps", "typing"] {
		Entry := Dashboard_Window(Home, Which, 1, "navigation_url", "u", "apps_editor_ports", Ports)
		Entry["webview"].Source := "u"
		_DPM_Send(Entry, '{"action":"pick"}', "u"), _DPM_Send(Entry, '{"action":"edit","app":"a.exe"}', "u")
		AssertEqual(Which = "apps" ? "1 edit" : "0 ", Entry.Has("apps_editor_request") . " " . (Which = "apps" ? Entry["apps_editor_request"]["action"] : ""), Which)
	}
	AssertTrue(Asked.Length > 0)
	KLWV_RetireAppsEditor(KLWV.windows["apps"])
}
Test("Page messages: only the apps page edits categories (message-editor)", Dashboard_Run.Bind(_DPM_Editor))

_DPM_Ranges(Home) {
	Entry := Dashboard_Window(Home, "typing"), Ask := '{"action":"range","request_id":7,"start_date":"2026-03-01","end_date":"2026-03-04","apps":["a.exe"]}'
	_DPM_Send(Entry, Ask)
	AssertEqual(1, KLPFWorker.jobs["range:typing"]["epoch"])
	AssertEqual("range:typing:range:-:1", StrSplit(_DPM_Left(Home), "/")[1])
	_DPM_Send(Entry, '{"action":"range"}')
	AssertEqual("//", _DPM_Left(Home), "nobody would hear the answer")
	_DPM_Send(Entry, '{"action":"range","request_id":7,"start_date":"x"}')
	AssertEqual('/{"request_id":7,"status":"failed","type":"range_terminal"}/', _DPM_Left(Home))
	Dashboard_Paused(() => _DPM_Send(Entry, Ask))
	AssertEqual("// 7 canceled", _DPM_Left(Home) . " " . Entry["pending_range_terminal"]["request_id"] . " " . Entry["pending_range_terminal"]["status"])
	Usage := StrReplace(Ask, '"range"', '"hotstring_usage"')
	_DPM_Send(Entry, Usage)
	AssertEqual("usage:typing:usage:usage:2", StrSplit(_DPM_Left(Home), "/")[1])
	Failed := '/{"type":"hotstring_usage","request_id":7,"usage":null}/'
	Dashboard_Paused(() => _DPM_Send(Entry, Usage))
	AssertEqual(Failed, _DPM_Left(Home))
	_DPM_Send(Entry, '{"action":"hotstring_usage","request_id":7,"start_date":"x"}')
	AssertEqual(Failed, _DPM_Left(Home))
	_DPM_Send(Entry, '{"action":"hotstring_usage"}')
	AssertEqual("//", _DPM_Left(Home))
	Stage := Home.Root . "stage"
	FileAppend("x", Stage), Entry["range_stage"] := Map("token", "t", "stage", Stage)
	Dashboard_Paused(() => _DPM_Send(Entry, '{"action":"range_consumed","token":"t"}'))
	AssertEqual("0 0", FSExists(Stage) . " " . Entry.Has("range_stage"), "a page that read its range says so, paused or not")
}
Test("Page messages: a range and the hotstrings used (message-ranges)", Dashboard_Run.Bind(_DPM_Ranges))

_DPM_Reset(Home) {
	global KLPF_LAST_JSON, KLPF_MANIFEST_CACHE
	Entry := Dashboard_Window(Home, "apps", 1, "full_build_done", true), Path := KLPF_PrefetchPath("apps", Home.Root), Ask := '{"action":"clear_cache","reset_id":12}'
	ReaderHome_Ledger(Home, "pc")
	Image := ReaderHome_Image(Home), Studio := KLR_StudioSnapshotPath(Home.Root)
	SplitPath(Studio, , &Folder), DirCreate(Folder)
	FileAppend("x", Studio), FileAppend("{}", Path), KLPF_LAST_JSON := Map(Path, "{}", "other", 1), KLPF_MANIFEST_CACHE := Map(1, 1)
	KLR_BuildDatabase(Home.Root)
	_DPM_Send(Entry, Ask)
	AssertEqual("0 0 0 0 0 1 0", KLRCache.db . " " . FSExists(Image) . " " . FSExists(Studio) . " " . FSExists(Path) . " " . (IsSet(KLPF_MANIFEST_CACHE) ? 1 : 0) . " " . KLPF_LAST_JSON.Count . " " . Entry["full_build_done"])
	AssertEqual('apps:prefetch:full:1/{"type":"cache_reset","reset_id":12,"ok":true}/', _DPM_Left(Home), "a whole read starts")
	Dashboard_Logged(Home)
	for Wrong in ['{"action":"clear_cache"}', '{"action":"clear_cache","reset_id":"12"}', '{"action":"clear_cache","reset_id":1234567890123456}'] {
		_DPM_Send(Entry, Wrong)
		AssertEqual("//", _DPM_Left(Home))
	}
	AssertContains(Dashboard_Logged(Home), "ERROR KLWV_OnWebMessage: a dashboard reset without a valid reset id was refused.")
	Dashboard_Paused(() => _DPM_Send(Entry, Ask))
	Refused := '/{"type":"cache_reset","reset_id":12,"ok":false}/'
	AssertEqual(Refused, _DPM_Left(Home))
	Dashboard_Paused(() => _DPM_Send(Entry, '{"action":"clear_cache"}'))
	Dashboard_Paused(() => _DPM_Send(Entry, '{"action":"request_refresh","reset_id":12}'))
	AssertEqual("//", _DPM_Left(Home), "a paused driver does nothing else")
	for Held in [Studio, Image] {
		FileAppend("x", Held), Dashboard_Logged(Home)
		Guard := FSOpenExclusiveGuard(Held)
		try _DPM_Send(Entry, Ask)
		finally FSCloseExclusiveGuard(Guard)
		AssertEqual(Refused, _DPM_Left(Home))
		AssertTrue(RegExMatch(Dashboard_Logged(Home), "ERROR KLWV_OnWebMessage: the " . (A_Index = 1 ? "saved .+ read" : "reader image")
			. " could not be retired; caches were not fully purged\.$"), "the log says which read is still there")
		FileDelete(Held)
	}
}
Test("Page messages: a reset forgets every saved read, or says it could not (message-reset)", Dashboard_Run.Bind(_DPM_Reset))





; ==========================
; ==========================
; ======= 3/ Answers =======
; ==========================
; ==========================

_DPM_Maintenance(Home) {
	Entry := Dashboard_Window(Home), KLMaintenance.active := true
	_DPM_Send(Entry, '{"action":"metrics_export"}')
	Dashboard_LetTimersRun()
	AssertEqual("//", _DPM_Left(Home), "a request without a number")
	for Kind in ["metrics_export", "metrics_purge"] {
		; No timer runs meanwhile
		Previous := Critical("On")
		try {
			_DPM_Send(Entry, '{"action":"' . Kind . '","maintenance_id":5}')
			AssertEqual("//", _DPM_Left(Home), "not within the page's own call")
		} finally Critical(Previous)
		Dashboard_LetTimersRun()
		AssertEqual('/{"type":"metrics_maintenance","maintenance_id":5,"ok":false,"state":"","path":""}/', _DPM_Left(Home))
	}
	AssertEqual("00 0", KLWV_RunMaintenance("apps", 2, "export", 5, Home.Root) . KLWV_RunMaintenance("typing", 1, "export", 5, Home.Root) . " " . Home.Posts.Length)
	Home.Post := Error("gone"), Dashboard_Logged(Home)
	AssertEqual("0 ERROR KLWV_RunMaintenance: the outcome could not reach 'apps': gone", KLWV_RunMaintenance("apps", 1, "export", 5, Home.Root) . " " . Dashboard_Logged(Home))
}
Test("Page messages: an export or a purge answers its own request (message-maintenance)", Dashboard_Run.Bind(_DPM_Maintenance))

_DPM_Usage(Home) {
	Entry := Dashboard_Window(Home), Stage := Home.Root . "usage"
	Tell(Status, Path := "", Epoch := 1) => KLWV_OnHotstringUsageTerminal("apps", Epoch, 7, Status, Path) . " " . Dashboard_Posts(Home)
	Empty := '1 {"type":"hotstring_usage","request_id":7,"usage":null}'
	AssertEqual("0 |" . Empty . "|" . Empty, Tell("ok", , 2) . "|" . Tell("failed") . "|" . Tell("canceled"))
	Dashboard_Logged(Home)
	AssertEqual(Empty, Tell("ok", Stage))
	AssertTrue(RegExMatch(Dashboard_Logged(Home), "^ERROR The hotstring usage could not be opened \(\w+ at line \d+\)\.$"), "no name of a hotstring is logged")
	FileAppend('{"locked":0,"rows":[],"unreadable":0}', Stage)
	AssertEqual('1 {"type":"hotstring_usage","request_id":7,"usage":{"locked":0,"rows":[],"unreadable":0}}', Tell("ok", Stage))
	AssertEqual(Empty, Tell("failed", Stage))
	Home.Post := Error("gone")
	AssertEqual("0 ", SubStr(Tell("failed"), 1, 2))
	AssertEqual("ERROR The hotstring usage could not reach 'apps': gone", Dashboard_Logged(Home))
	AssertEqual("0 0", KLWV_SendCacheReset("apps", 2, 4, true) . " " . KLWV_SendCacheReset("apps", 1, 4, true))
	AssertEqual("ERROR KLWV_SendCacheReset: the outcome could not reach 'apps': gone", Dashboard_Logged(Home))
	Home.Post := 0
	Dashboard_Posts(Home), Entry["navigation_url"] := "u"
	AssertEqual('1 {"host_epoch":1,"type":"cache_reset","reset_id":4,"ok":true}', KLWV_SendCacheReset("apps", 1, 4, true) . " " . Dashboard_Posts(Home), "marked for the page it is meant for")
}
Test("Page messages: an answer that cannot be given is told (message-answers)", Dashboard_Run.Bind(_DPM_Usage))
