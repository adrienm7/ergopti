; tests/unit/metrics/engine/view_edges/test_window_lookup.ahk

; ==============================================================================
; MODULE: Open Window Lookup Tests
; DESCRIPTION:
; Whether a dashboard is still the one a callback was made for, asked while its window
; closes between two steps of the question.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

_VWL_Closing(Home) {
	Dashboard_Window(Home, "apps", 4)
	Plain := KLWV.windows
	for Epoch in [0, 4] {
		; The window closes right after the first look at the table that can be interrupted
		Watched := Dashboard_Watch(Plain)
		Watched.Told := (*) => A_IsCritical ? 0 : (KLWV.windows := Map(), Watched.Clear())
		KLWV.windows := Watched
		try Failure := "", KLWV_IsCurrent("apps", Epoch)
		catch Error as Err
			Failure := Type(Err) . ": " . Err.Message
		AssertEqual("", Failure, "epoch " . Epoch)
		KLWV.windows := Map()
		AssertFalse(KLWV_IsCurrent("apps", Epoch), "it is closed")
	}
}
Test("Open window: one that closes while it is looked for (window-lookup)", Dashboard_Run.Bind(_VWL_Closing))

; Runs Step once for each protected look it has at the table, with the window closed right
; after that look, as the first thread that may interrupt it does.
; @returns {Integer} How many such looks there were.
_VWL_ClosedAfterEachLook(Home, Name, Step, Extra*) {
	Looks := 0, At := 0, Refused := (*) => _VWL_Refuse()
	Look(Verb, *) {
		if !A_IsCritical || Verb == "has" || ++Looks != At
			return
		Entry := KLWV.windows.Delete("apps")
		; What a closed page answers to anything asked of it
		for Method in ["PostWebMessageAsString", "ExecuteScriptAsync"]
			Entry["webview"].DefineProp(Method, {Call: Refused})
		Entry["webview"].DefineProp("Source", {Get: Refused})
	}
	loop {
		At := A_Index, Looks := 0
		Dashboard_Window(Home, "apps", 4, Extra*)
		KLWV.windows := Dashboard_Watch(KLWV.windows), KLWV.windows.Told := Look
		try Failure := "", Step()
		catch Error as Err
			Failure := Type(Err) . ": " . Err.Message . " at line " . Err.Line
		KLWV.windows := Map()
		AssertEqual("", Failure, Name . ", closed after its look " . At)
		AssertTrue(At < 100, "the looks come to an end")
	} until Looks < At
	return At - 1
}

_VWL_Refuse() {
	throw OSError(0x8007139F, -1, "the page is closed")
}

_VWL_Callers(Home) {
	Path := KLPF_PrefetchPath("apps", Home.Root)
	FileAppend("{}", Path, "UTF-8-RAW")
	Message := {Source: "https://page", TryGetWebMessageAsString: (*) => '{"action":"nothing"}'}
	Steps := Map(
		"message", () => KLWV_OnWebMessage("apps", 4, 0, Message),
		"range queued", () => KLWV_QueueRangeTerminal("apps", 4, 3, "canceled"),
		"range ended", () => KLWV_SendRangeTerminal("apps", 4, 3, "failed"),
		"range built", () => KLWV_OnRangeBuildTerminal("apps", 4, 3, "failed"),
		"hotstrings", () => KLWV_OnHotstringUsageTerminal("apps", 4, 3, "failed"),
		"reset", () => KLWV_SendCacheReset("apps", 4, 3, true),
		"texts", () => KLWV_InjectI18n("apps"),
		"script", () => KLWV_RunScript("apps", "x()", "en", 4),
		"navigation", () => KLWV_OnNavigationCompleted("apps", 4),
		"first push", () => KLWV_DelayedFirstPush("apps", 4),
		"first retry", () => KLWV_ScheduleFirstPaintRetry("apps", 4, 0, "failed"),
		"last retry", () => KLWV_ScheduleFirstPaintRetry("apps", 4, KLWV.FIRST_PAINT_MAX_RETRIES, "failed"),
		"first retry queued", () => KLWV_QueueFirstPaintRetry("apps", 4, 0, false),
		"full build", () => KLWV_DelayedFullBuild("apps", 4),
		"full incomplete", () => KLWV_OnFullBuildTerminal("apps", 4, 0, "incomplete", Path),
		"full ended", () => KLWV_OnFullBuildTerminal("apps", 4, 0, "ok"),
		"full retry", () => KLWV_ScheduleFullBuildRetry("apps", 4, 0, "failed"),
		"full retry queued", () => KLWV_QueueFullBuildRetry("apps", 4, 0),
		"build ended", () => KLWV_OnBuildTerminal("apps", 4, "ok"),
		"full asked", () => KLWV_OnBuildTerminal("apps", 4, "full_required"),
		"ingest noted", () => KLWV_MarkIngestDirty("apps", 4),
		"ingest planned", () => KLWV_ScheduleIngestDrain("apps", 4),
		"ingest read", () => KLWV_DrainPendingIngest("apps", 4),
		"rebuild watched", () => KLWV_ArmRebuildWatch("apps", 4),
		"rebuild shown", () => KLWV_RebuildWatchTick("apps", 4),
		"rebuild ended", () => KLWV_SettleRebuildProgress("apps", 4, "failed"))
	for Name, Step in Steps
		for Url in [[], ["navigation_url", "https://page"]]
			AssertTrue(_VWL_ClosedAfterEachLook(Home, Name, Step, "pending_ingest_mode", "live", "rebuild_shown", true, Url*) > 0,
				Name . " looks at the table")
	Home.Arm := Error("no timer")
	_VWL_ClosedAfterEachLook(Home, "timer refused", () => KLWV_ArmOwnedFullBuildRetry("apps", 4, Map("attempt", 1), 1))
}
Test("Open window: one that closes right after it was found (window-lookup)", Dashboard_Run.Bind(_VWL_Callers))

; What is asked for a page that is gone answers no, and nobody calls that an error.
_VWL_Gone(Home) {
	for Step in [() => KLWV_RunMaintenance("apps", 4, "nothing", 1, Home.Root), () => KLWV_OnHotstringUsageTerminal("apps", 4, 3, "failed"),
			() => KLWV_SendRangeTerminal("apps", 4, 3, "failed"), () => KLWV_DeliverIncompleteFull("apps", 4, 0, Home.Root . "absent")] {
		AssertExact(0, Step(), "step " . A_Index)
		AssertEqual("", Dashboard_Logged(Home), "step " . A_Index)
	}
}
Test("Open window: a page that is gone is no error (window-lookup)", Dashboard_Run.Bind(_VWL_Gone))

; The page of an open window that refuses to say its address is a fault of its own.
_VWL_OpenPageRefuses(Home) {
	for Step in [() => KLWV_OnNavigationCompleted("apps", 4), () => KLWV_DelayedFirstPush("apps", 4)] {
		Entry := Dashboard_Window(Home, "apps", 4, "navigation_url", "https://page")
		Entry["webview"].DefineProp("Source", {Get: (*) => _VWL_Refuse()})
		AssertThrows(Step, "nobody hides it")
	}
}
Test("Open window: an open page that refuses its address is a fault (window-lookup)", Dashboard_Run.Bind(_VWL_OpenPageRefuses))

; An apps command waits for its page: once the window is closed it is no more owned.
_VWL_AppsCommand(Home) {
	Request := 0, Owned := ""
	Step() {
		Entry := KLWV.windows.Get("apps", 0)
		Request := Map("active", true, "webview", Entry["webview"], "url", "https://page", "root", Home.Root)
		Entry["apps_editor_request"] := Request
		Owned .= _KLWAE_Owns(Entry, 4, Request) ? 1 : 0
	}
	AssertEqual(1, _VWL_ClosedAfterEachLook(Home, "apps command", Step, "navigation_url", "https://page"))
	AssertEqual(1, SubStr(Owned, -1), "the window that stays keeps its command")
}
Test("Open window: a command of the apps page after its window closed (window-lookup)", Dashboard_Run.Bind(_VWL_AppsCommand))
