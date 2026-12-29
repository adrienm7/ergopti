; tests/unit/metrics/engine/view_edges/test_page_interruptions.ahk

; ==============================================================================
; MODULE: Dashboard Page Interruption Tests
; DESCRIPTION:
; A window that closes, changes its store or finds the worker taken at any look
; the driver has at it: what was begun for it is given up whole, never half.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

_VPX_Sidecar(Home, Which := "apps", Day := unset) {
	Path := KLPF_PrefetchPath(Which, Home.Root)
	FSDelete(Path), FileAppend(Which = "typing" ? Dashboard_Snapshot(Home, Day?) : "{}", Path, "UTF-8-RAW")
}

; Runs Step once for each look it has at a watched table, with Change made right
; after that look, then once undisturbed. A look nothing can interrupt is not one.
; @param Watch {Func} Opens the scene and answers its watched table.
; @param Verbs {String} The looks that count.
; @param Check {Func} Called with Step's answer and whether Change was made.
; @returns {Integer} How many looks there were.
_VPX_AtEachLook(Watch, Verbs, Change, Step, Check) {
	Looks := 0, At := 0
	Look(Verb, *) {
		if !A_IsCritical && InStr(Verbs, Verb) && ++Looks = At
			Change()
	}
	loop {
		At := A_Index, Looks := 0
		Table := Watch(), Table.Told := Look
		Answer := Step()
		Table.Told := (*) => 0
		Check(Answer, Looks >= At)
		AssertTrue(At < 100, "the looks come to an end")
	} until Looks < At
	return At - 1
}

_VPX_Range(Home) {
	Stage := Home.Root . "range"
	Open() {
		Dashboard_Window(Home, "typing"), Home.Scripts := [], Dashboard_Posts(Home)
		FSDelete(Stage), FileAppend("{}", Stage, "UTF-8-RAW")
		return KLWV.windows := Dashboard_Watch(KLWV.windows)
	}
	Check(Answer, Closed) {
		AssertEqual(Answer, Home.Scripts.Length, "only a page that is asked to fetch it got it")
		AssertTrue(Answer || Closed)
		AssertEqual("0 " . (Closed ? 0 : 1), FSExists(Stage) . " " . (DirExist(Stage . ".mount") ? 1 : 0), "no typed word stays behind")
	}
	Looks := _VPX_AtEachLook(Open, "get item", () => KLWV_Close("typing"),
		() => KLWV_OnRangeBuildTerminal("typing", 1, 7, "ok", Stage), Check)
	AssertTrue(Looks > 2)
}
Test("Page interruptions: a range is handed over or removed (page-interrupted-range)", Dashboard_Run.Bind(_VPX_Range))

_VPX_Painting(Home) {
	_VPX_Sidecar(Home)
	Steps := [() => KLWV_OnFirstBuildTerminal("apps", 1, 0, "ok"), () => KLWV_OnBuildTerminal("apps", 1, "ok"),
		() => KLWV_OnFullBuildTerminal("apps", 1, 0, "incomplete"), () => KLWV_DelayedFirstPush("apps", 1)]
	Entry := 0, Number := 0
	Open() {
		Entry := Dashboard_Window(Home), Dashboard_Timers(Home)
		return KLWV.windows := Dashboard_Watch(KLWV.windows)
	}
	Check(Answer, Closed) {
		AssertEqual(Closed ? 0 : 1, Entry.Get("first_paint_done", false), "step " . Number)
		Planned := Dashboard_Timers(Home)
		AssertEqual(Closed ? "" : "full_build", Planned = "" ? "" : StrSplit(Planned, " ")[1], "no read is planned for a closed page: step " . Number)
		AssertEqual(Closed || Number = 4 ? 0 : 1, Answer ? 1 : 0, "it is painted or it is not: step " . Number)
	}
	for Step in Steps {
		Number := A_Index
		AssertTrue(_VPX_AtEachLook(Open, "get", () => KLWV.windows.Delete("apps"), Step, Check) > 2)
	}
}
Test("Page interruptions: a page that closes as it is painted owes nothing (page-interrupted-painting)", Dashboard_Run.Bind(_VPX_Painting))

; The page takes another store while a background read of the first is given to it.
_VPX_Store(Home) {
	_VPX_Sidecar(Home)
	Entry := 0, Whole := 0
	Open() {
		Entry := Dashboard_Watch(Dashboard_Window(Home, "apps", 3)), Whole := 1
		return KLWV.windows["apps"] := Entry
	}
	Change() {
		Whole := Entry.Has("full_build_done") ? Entry["full_build_done"] : 0
		Entry["metrics_dir"] := "C:\other\"
	}
	Check(Answer, *) => AssertEqual(Whole . " " . Whole, Answer . " " . Entry.Get("full_build_done", 0), "it never counts as the history of the other")
	Looks := _VPX_AtEachLook(Open, "get", Change, () => KLWV_DeliverWarmWindow("apps", Entry, 3, Home.Root, "ok", 1, 0), Check)
	AssertTrue(Looks > 2)
}
Test("Page interruptions: a background read never counts for another store (page-interrupted-store)", Dashboard_Run.Bind(_VPX_Store))

; Another read takes the worker right before one is started.
_VPX_Taken(Home) {
	Other := 0
	Take(Which) {
		KLPF_RequestBuild(Which, Home.Root, "manifest"), Other := KLPFWorker.jobs[Which]
	}
	; The typing page's news: the calendar is read just before
	Seed := KLPF_ParseHistorySeedPrefix(Dashboard_Snapshot(Home))
	for Whole in [true, false] {
		KLPFWorker.jobs := Map(), Other := 0
		Entry := Dashboard_Window(Home, "typing", 1, "first_paint_done", true, "full_build_done", Whole, "history_seed", Seed, "pending_ingest_mode", "live")
		KLWV.history_day_fn := () => (Other ? 0 : Take("typing"), Home.Day)
		AssertEqual("0 live 1", KLWV_DrainPendingIngest("typing", 1) . " " . Entry["pending_ingest_mode"] . " " . (KLPFWorker.jobs["typing"] == Other), "the news wait for it")
	}
	; The background chain
	KLWV.windows := Map(), KLWV.warm_metrics_dir := Home.Root
	loop 2 {
		Looks := 0, At := A_Index, Other := 0
		Jobs := KLPFWorker.jobs := Dashboard_Watched()
		Jobs.Told := (Verb, Key) => Verb = "has" && Key = "typing" && ++Looks = At ? Take("typing") : 0
		KLWV_WarmRun()
		AssertTrue(Other && Jobs["typing"] == Other, "a background read never ends another: look " . At)
	}
}
Test("Page interruptions: a read that just began is left to its owner (page-interrupted-taken)", Dashboard_Run.Bind(_VPX_Taken))

_VPX_Retry(Home) {
	Entry := 0, Owner := 0, Other := 0, Looks := 0
	Open() {
		Entry := Dashboard_Window(Home, "apps", 3), Owner := Map("revision", 0, "attempt", 1, "warm_store", Home.Root), Entry["full_build_retry_owner"] := Owner
		Dashboard_Timers(Home), Looks := 0, Other := Map("generation", 99)
		return KLPFWorker.jobs := Dashboard_Watched()
	}
	Go() => KLWV_ResumeWarmWindow("apps", Entry, 3, Owner) . " " . Dashboard_Timers(Home) . " " . (Entry.Get("full_build_retry_owner", 0) == Owner)
	Open().Told := (Verb, Key) => Verb = "has" && ++Looks = 1 ? KLPFWorker.jobs["apps"] := Other : 0
	AssertEqual("1 warm -1000 1 1", Go() . " " . (KLPFWorker.jobs["apps"] == Other), "the page's retry waits for the read that began")
	Open().Told := (Verb, Key) => Verb = "has" && ++Looks = 1 ? KLPFWorker.jobs["apps"] := Other : Verb = "has" && Looks = 2 ? KLPFWorker.jobs.Delete("apps") : 0
	AssertEqual("1 warm -1000 1", Go(), "even when that one ends at once")
	; Its timer comes again while its worker starts
	Again := ""
	Open(), Home.Start := () => (Again := KLWV_ResumeWarmWindow("apps", Entry, 3, Owner), true)
	AssertEqual("1  1 1 1", Go() . " " . Again . " " . Owner.Has("generation"), "it starts once, and is still the page's")
	; Nothing may come between the start and the note of whose read it is
	Free := "", Started := false
	Open(), Home.Start := () => Started := true
	KLWV.windows := Dashboard_Watch(KLWV.windows)
	KLWV.windows.Told := (Verb, *) => Started && Verb = "get" ? Free .= A_IsCritical ? "held " : "free " : 0
	Go()
	AssertEqual("held", StrSplit(Free, " ")[1], Free)
	; A read of another store is waited for, not asked to leave
	Open(), KLPFWorker.jobs := Map("apps", Map("generation", 4, "destination", "other", "epoch", 3)), KLPFWorker.last_build_refusal := ""
	AssertEqual("1 warm -1000 1 ", Go() . " " . KLPF_LastBuildRefusal())
}
Test("Page interruptions: a page's retry keeps its turn (page-interrupted-retry)", Dashboard_Run.Bind(_VPX_Retry))

; The page closes, or the store changes, as the background chain names its next page.
_VPX_Chain(Home) {
	Run(Change) {
		Done := false, Dashboard_Logged(Home), KLPFWorker.jobs := Map(), KLWV.windows := Map(), KLWV.warm_metrics_dir := Home.Root
		LoggerSetTestSink(Heard)
		Heard(Line) {
			Home.Lines.Push(Line)
			if !Done && InStr(Line, "warm-up started for 'typing'")
				Done := true, Change()
		}
		Answer := KLWV_WarmRun()
		AssertTrue(Done, "the change was made")
		return Answer . " " . RegExReplace(PrefetchHome_Jobs(), ":\d+$")
	}
	AssertEqual("1 typing:prefetch:full", Run(() => 0))
	AssertEqual("0 ", Run(() => KLWV.warm_metrics_dir := "C:\other\"), "another store is wanted now")
	AssertEqual("1 apps:prefetch:full", Run(() => Dashboard_Window(Home, "typing")), "the page that opened reads for itself")
	; A memory that is full does not put off a read nobody asked for
	KLWV.windows := Map(), KLPFWorker.jobs := Map(), KLWV.warm_metrics_dir := "", Home.Memory := 100, Dashboard_Timers(Home)
	AssertEqual("0  ", KLWV_WarmRun() . " " . PrefetchHome_Jobs() . " " . Dashboard_Timers(Home))
}
Test("Page interruptions: the background chain looks again before it starts (page-interrupted-chain)", Dashboard_Run.Bind(_VPX_Chain))

_VPX_Heard(Home) {
	Entry := Dashboard_Window(Home), Page := Entry["webview"], Close := () => KLWV.windows.Delete("apps"), Refresh := '{"action":"request_refresh"}'
	Receipts() {
		Text := ""
		for Line in Home.Lines
			if RegExMatch(Line, "KLWV_OnWebMessage: dashboard=.*", &Found)
				Text .= Found[0]
		Home.Lines.Length := 0
		return Text
	}
	Close()
	AssertEqual(" /", KLWV_OnWebMessage("apps", 1, Page, {}) . " " . PrefetchHome_Jobs() . "/" . Receipts(), "a page that is gone is not heard")
	KLWV.windows["apps"] := Entry
	KLWV_OnWebMessage("apps", 1, Page, {TryGetWebMessageAsString: (*) => (Close(), Refresh)})
	AssertEqual("/", PrefetchHome_Jobs() . "/" . Receipts(), "it closed as its message was read")
	KLWV.windows["apps"] := Entry
	KLWV_OnWebMessage("apps", 1, Page, {TryGetWebMessageAsString: (*) => PrefetchHome_Answer(Error("no text"))})
	AssertEqual("KLWV_OnWebMessage: dashboard=apps, payload_length=0.", Receipts(), "a message that cannot be read is an empty one")
	; Its address is known, then it closes: the browser is asked nothing more
	Asked := 0, Message := {TryGetWebMessageAsString: (*) => (Asked += 1, Refresh)}
	Message.DefineProp("Source", {Get: (*) => (Asked += 1, "u")})
	Entry["navigation_url"] := "u"
	KLWV_OnWebMessage("apps", 1, Page, Message)
	AssertEqual("2 apps:prefetch:full:1", Asked . " " . PrefetchHome_Jobs())
	KLPFWorker.jobs := Map(), Asked := 0
	KLWV.windows["apps"] := Watched := Dashboard_Watch(Entry)
	Watched.Told := (Verb, Key) => Verb = "item" && Key = "navigation_url" && KLWV.windows.Has("apps") ? Close() : 0
	KLWV_OnWebMessage("apps", 1, Page, Message)
	AssertEqual("0 ", Asked . " " . PrefetchHome_Jobs())
}
Test("Page interruptions: a page that closes is not read any further (page-interrupted-message)", Dashboard_Run.Bind(_VPX_Heard))
