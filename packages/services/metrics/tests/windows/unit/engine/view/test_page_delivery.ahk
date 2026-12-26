; tests/unit/metrics/engine/view/test_page_delivery.ahk

; ==============================================================================
; MODULE: Dashboard Page Delivery Tests
; DESCRIPTION:
; How a read reaches the page that asked for it, which history the page is then
; known to hold, and how its strings and its loading are followed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

_DWD_Blob(Text) => '{"type":"prefetch","blob":' . Text . '}'
_DWD_Throw(Message, *) {
	throw Error(Message)
}





; ==========================
; ==========================
; ======= 1/ Sending =======
; ==========================
; ==========================

_DWD_Sources(Home) {
	global KLPF_LAST_JSON
	Said := [], Note := (Tag, Message, Args*) => Said.Push(Tag . " " . Format(Message, Args*))
	AssertEqual("0 Keystats KLWV_PushPrefetch: no live dashboard.", KLWV_PushPrefetch("apps", Note) . " " . Said.Pop())
	Entry := Dashboard_Window(Home, "apps", 3), Path := KLPF_PrefetchPath("apps", Home.Root)
	AssertEqual("0 Keystats KLWV_PushPrefetch: prefetch is unavailable for dashboard=apps.", KLWV_PushPrefetch("apps", Note) . " " . Said.Pop())
	FileAppend("disk", Path, "UTF-8-RAW")
	AssertEqual("0 0", KLWV_PushPrefetch("apps", Note, 2) . " " . Said.Length)
	AssertEqual("1 " . _DWD_Blob("disk") . " Keystats KLWV_PushPrefetch: delivered dashboard=apps, payload_length=31.", KLWV_PushPrefetch("apps", Note, 3) . " " . Dashboard_Posts(Home) . " " . Said.Pop())
	KLPF_LAST_JSON := Map(Path, "memory")
	AssertEqual("1 " . _DWD_Blob("memory"), KLWV_PushPrefetch("apps", Note) . " " . Dashboard_Posts(Home), "the read in memory is newer")
	Stage := Home.Root . "stage"
	FileAppend("stage", Stage, "UTF-8-RAW")
	AssertEqual("1 " . _DWD_Blob("stage"), KLWV_PushPrefetch("apps", Note, 3, , Stage) . " " . Dashboard_Posts(Home))
	KLPF_LAST_JSON := Map()
	Dashboard_Logged(Home)
	AssertEqual("0 0", KLWV_PushPrefetch("apps", Note, 3, (*) => "") . " " . Home.Posts.Length, "nothing in it")
	AssertEqual("0 ", KLWV_PushPrefetch("apps", Note, 3, _DWD_Throw.Bind("held")) . " " . Dashboard_Posts(Home))
	AssertTrue(RegExMatch(Dashboard_Logged(Home), "^ERROR KLWV_PushPrefetch: cannot read '.+': held$"))
	Home.Post := Error("gone")
	AssertEqual("0 ERROR KLWV_PushPrefetch: dashboard delivery failed for 'apps': gone", KLWV_PushPrefetch("apps", Note, 3) . " " . Dashboard_Logged(Home))
	Home.Post := 0, Dashboard_Posts(Home)
	AssertEqual("1 1", KLWV_PushPrefetch("apps", _DWD_Throw.Bind("log"), 3) . " " . Home.Posts.Length, "a note that fails costs nothing")
	Dashboard_Posts(Home)
	AssertEqual("0 0", KLWV_PushPrefetch("apps", Note, 3, (*) => (KLWV.windows["apps"] := Entry.Clone(), "late")) . " " . Home.Posts.Length, "the window changed while it was read")
	KLWV.windows["apps"] := Entry
	Home.Post := () => Entry["delivery_owner"] := Map()
	Entry["last_delivery_seed"] := "before"
	AssertEqual("0 before", KLWV_PushPrefetch("apps", Note, 3) . " " . Entry["last_delivery_seed"], "a later delivery took over")
}
Test("Page delivery: the newest read is sent, or none (delivery-sources)", Dashboard_Run.Bind(_DWD_Sources))

_DWD_History(Home) {
	Entry := Dashboard_Window(Home, "typing"), Path := KLPF_PrefetchPath("typing", Home.Root), Stage := Home.Root . "stage"
	Put(File, Text) => (FSDelete(File), FileAppend(Text, File, "UTF-8-RAW"))
	Put(Path, Dashboard_Snapshot(Home))
	AssertEqual("1 " . _DWD_Blob(Dashboard_Snapshot(Home)), KLWV_PushPrefetch("typing") . " " . Dashboard_Posts(Home))
	AssertEqual(Home.Day . " 0", Entry["last_delivery_seed"]["day"] . " " . Entry.Has("history_seed"), "delivered, not yet the page's history")
	AssertEqual("1 1 1", KLWV_CommitPaint("typing", 1, true) . " " . Entry["full_build_done"] . " " . (Entry["history_seed"] == Entry["last_delivery_seed"]))
	Put(Stage, Dashboard_Snapshot(Home))
	Old := Entry["history_seed"]
	AssertEqual("1 1 0", KLWV_PushPrefetch("typing", , 1, , Stage) . " " . Entry["full_build_done"] . " " . (Entry["history_seed"] == Old), "today's news moves it on")
	AssertEqual("1 1", KLWV_PushPrefetch("typing", , 1) . " " . (Entry["history_seed"] != Entry["last_delivery_seed"]))
	Dashboard_Posts(Home)
	Refused() {
		Answer := KLWV_PushPrefetch("typing", , 1, , Stage) . " " . Home.Posts.Length . " " . Entry["full_build_done"] . " " . Entry.Get("pending_ingest_mode", "")
		Entry["full_build_done"] := true, Entry["pending_ingest_mode"] := "", Dashboard_Posts(Home)
		return Answer
	}
	Put(Stage, Dashboard_Snapshot(Home, "2026-03-04"))
	AssertEqual("0 0 0 full", Refused(), "news of another day need the whole history")
	Put(Stage, "{}")
	AssertEqual("0 0 0 full", Refused())
	Put(Stage, Dashboard_Snapshot(Home)), Entry["history_seed"] := 0
	AssertEqual("0 0 0 full", Refused())
	KLWV_CommitPaint("typing", 1, true)
	Today := Home.Day
	Home.Post := () => Home.Day := "2020-01-01"
	AssertEqual("0 1 0 full", Refused(), "midnight passed while it was sent")
	Home.Post := 0, Home.Day := Today, Entry["full_build_done"] := false
	Put(Stage, "{}")
	AssertEqual("1 1", KLWV_PushPrefetch("typing", , 1, , Stage) . " " . Home.Posts.Length, "without a whole history anything is shown")
	Put(Stage, '{"_history_seed":'), Dashboard_Logged(Home)
	AssertEqual("0", KLWV_PushPrefetch("typing", , 1, , Stage))
	AssertContains(Dashboard_Logged(Home), "ERROR KLWV_PushPrefetch: dashboard delivery failed for 'typing': Metrics snapshot provenance header is truncated or oversized.")
}
Test("Page delivery: today's news only follow the history they belong to (delivery-history)", Dashboard_Run.Bind(_DWD_History))

_DWD_Seeds(Home) {
	Entry := Dashboard_Window(Home, "typing")
	Seed := KLPF_ParseHistorySeedPrefix(Dashboard_Snapshot(Home))
	AssertEqual("1 0", _KLWV_HistorySeedCurrent(Entry, Seed) . " " . _KLWV_HistorySeedCurrent(Entry, 0))
	AssertEqual(0, _KLWV_HistorySeedCurrent(Map("metrics_dir", Home.Root . "other"), Seed))
	AssertEqual(1, _KLWV_HistorySeedCurrent(Map("metrics_dir", RTrim(Home.Root, "\")), Seed))
	Home.Day := "2020-01-01"
	AssertEqual("0 2020-01-01", _KLWV_HistorySeedCurrent(Entry, Seed) . " " . _KLWV_HistoryDay())
	KLWV.history_day_fn := 0
	AssertEqual(FormatTime(, "yyyy-MM-dd"), _KLWV_HistoryDay())
	Owns(Owner := 0, Epoch := 1, Of := Entry) => _KLWV_OwnsDelivery("typing", Of, Epoch, Owner)
	Mine := Map()
	AssertEqual("1 1 0 0 0", Owns() . " " . Owns(, 0) . " " . Owns(, 2) . " " . Owns(, , Entry.Clone()) . " " . Owns(Mine))
	Entry["delivery_owner"] := Mine
	AssertEqual("1 0 0", Owns(Mine) . " " . Owns(Map()) . " " . Owns(, , 0))
}
Test("Page delivery: a receipt holds for its day and store (delivery-seeds)", Dashboard_Run.Bind(_DWD_Seeds))

_DWD_Commit(Home) {
	AssertEqual(0, KLWV_CommitPaint("apps", 1))
	Entry := Dashboard_Window(Home, "apps", 1, "pending_full_build_retry", 1, "full_build_retry_exhausted", 1, "full_build_retry_owner", 1)
	AssertEqual("0 1 1 0 1", KLWV_CommitPaint("apps", 2) . " " . KLWV_CommitPaint("apps", 1) . " " . Entry["first_paint_done"] . " " . Entry.Has("full_build_done") . " " . Entry.Has("full_build_retry_owner"))
	AssertEqual("1 1 0 0 0", KLWV_CommitPaint("apps", 1, true) . " " . Entry["full_build_done"] . " " . Entry.Has("pending_full_build_retry") . " " . Entry.Has("full_build_retry_exhausted") . " " . Entry.Has("full_build_retry_owner"))
	Entry := Dashboard_Window(Home, "typing")
	AssertEqual("0 1 0 full 0", KLWV_CommitPaint("typing", 1, true) . " " . Entry["first_paint_done"] . " " . Entry["full_build_done"] . " " . Entry["pending_ingest_mode"] . " " . Entry.Has("history_seed"), "a typing page needs its receipt")
	for Mode in [50, "Off"] {
		Previous := Critical(Mode), Before := A_IsCritical
		KLWV_CommitPaint("apps", 1), After := A_IsCritical, Critical(Previous)
		AssertEqual(Before, After)
	}
}
Test("Page delivery: a painted page is noted, a whole one with its history (delivery-commit)", Dashboard_Run.Bind(_DWD_Commit))





; ==========================
; ==========================
; ======= 2/ Loading =======
; ==========================
; ==========================

_DWD_Navigated(Home) {
	Done(Epoch := 1) => KLWV_OnNavigationCompleted("apps", Epoch, 0, 0) . "/" . Dashboard_Timers(Home) . "/" . Dashboard_Calls(Home)
	AssertEqual("0//", Done())
	Entry := Dashboard_Window(Home)
	AssertEqual("0//|1/first_paint -1/", Done(2) . "|" . Done())
	Entry["navigation_url"] := "https://page/", Entry["open_started"] := BootClockWallMs(), Dashboard_Logged(Home)
	AssertEqual("0// 0", Done() . " " . Entry["controller"].IsVisible, "still on the page before")
	Entry["webview"].Source := "https://page/"
	AssertEqual("1/first_paint -1/controller.MoveFocus 0 1", Done() . " " . Entry["controller"].IsVisible)
	AssertTrue(RegExMatch(Dashboard_Logged(Home), "^INFO Dashboard apps page ready in \d+(\.\d+)? ms\.$"))
	Home.Last.Call()
	AssertTrue(KLPFWorker.jobs.Has("apps"), "then it is painted")
	Owns(Has := true, Url := "https://page/", View := Entry["webview"], Control := Entry["controller"], Epoch := 1) => _KLWV_OwnsNavigation("apps", Entry, Epoch, View, Has, Url, Control)
	AssertEqual("1 0 0 0 0 0", Owns() . " " . Owns(false) . " " . Owns(, "https://Page/") . " " . Owns(, , 0) . " " . Owns(, , , 0) . " " . Owns(, , , , 2))
	Entry.Delete("navigation_url")
	AssertEqual("0 1", Owns() . " " . Owns(false, "", 0, 0))
}
Test("Page delivery: a page shows once it has loaded (delivery-navigated)", Dashboard_Run.Bind(_DWD_Navigated))

_DWD_Strings(Home) {
	global _SharedDir
	AssertEqual("", KLWV_InjectI18n("apps"))
	Entry := Dashboard_Window(Home, "apps", 4)
	AssertEqual(0, KLWV_InjectI18n("apps", 3))
	; No timer runs meanwhile
	Previous := Critical("On")
	try {
		KLWV_InjectI18n("apps")
		AssertEqual(0, Home.Scripts.Length, "never within the page's own call")
	} finally Critical(Previous)
	Dashboard_LetTimersRun()
	Text := FileRead(_SharedDir . "\core\i18n\data\locales\" . I18nGetLocale() . ".json", "UTF-8")
	AssertEqual("window._i18n_strings=" . Text . ";if(typeof window.i18n_apply==='function')window.i18n_apply(window._i18n_strings);", Home.Scripts[1].Text)
	Saved := _SharedDir
	try {
		_SharedDir := Home.Root . "none"
		KLWV_InjectI18n("apps", 4)
		Dashboard_LetTimersRun()
	} finally _SharedDir := Saved
	AssertEqual("window._i18n_strings={};", SubStr(Home.Scripts[2].Text, 1, 24))
	AssertEqual("0 0", KLWV_RunScript("apps", "x", "fr", 3) . " " . KLWV_RunScript("typing", "x", "fr"))
	AssertEqual("1 x", KLWV_RunScript("apps", "x", "fr", 4) . " " . Home.Scripts[3].Text)
	Entry["navigation_url"] := 'u"'
	AssertEqual('1 if(location.href==="u\""){x}', KLWV_RunScript("apps", "x", "fr", 4) . " " . Home.Scripts[4].Text)
	Dashboard_Logged(Home), Home.Scripts[4].Fail.Call(Error("x"))
	AssertContains(Dashboard_Logged(Home), "ERROR Keystats.locale.apps.fr.epoch=4: script operation failed")
	AssertEqual('{"host_epoch":4,"a":1} x', KLWV_PageMessage(Entry, '{"a":1}') . " " . KLWV_PageScript(Map(), "x"))
	AssertEqual('{"a":1}', KLWV_PageMessage(Map(), '{"a":1}'))
	Entry.Delete("navigation_url"), Entry.Delete("epoch")
	AssertEqual(0, KLWV_InjectI18n("apps"))
	Folder := Home.Root . "profile"
	AssertEqual("1 1", _KLWV_CreateProfileDir(Folder) . " " . (DirExist(Folder) ? 1 : 0))
	Said := []
	AssertEqual("0 Keystats KLWV_Open: cannot create WebView profile directory 'p': full", _KLWV_CreateProfileDir("p", _DWD_Throw.Bind("full"), (Tag, Message, Args*) => Said.Push(Tag . " " . Format(Message, Args*))) . " " . Said[1])
	AssertEqual(0, _KLWV_CreateProfileDir("p", _DWD_Throw.Bind("full"), _DWD_Throw.Bind("log")))
}
Test("Page delivery: the page gets the strings of the language (delivery-strings)", Dashboard_Run.Bind(_DWD_Strings))
