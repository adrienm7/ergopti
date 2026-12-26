; tests/support/metrics/dashboard_home.ahk

; ==============================================================================
; MODULE: Dashboard Home Fixture
; DESCRIPTION:
; Runs a test body with dashboard windows that exist only as records: pages,
; controllers and windows write down what is asked of them, timers are kept for
; the test to run, and the workers are those of the prefetch home. The host's own
; state is put back afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include prefetch_home.ahk

; @param Body {Func} Called with a Home as PrefetchHome_Run gives it, plus:
;   Timers {Array} of {Kind, Callback, Period}, and Arm, what arming one answers
;   (an Error is thrown); Calls {Array}, what was asked of a window; Posts
;   {Array} of messages, and Post, what a page answers; Scripts {Array} of
;   {Text, Ok, Fail}; Memory and Day, what the computer answers.
Dashboard_Run(Body) {
	PrefetchHome_Run(_Dashboard_Body.Bind(Body))
}

_Dashboard_Body(Body, Home) {
	Saved := []
	for Owner in [KLWV, KLUI]
		for Name in Owner.OwnProps()
			if Owner.GetOwnPropDesc(Name).HasOwnProp("Value") && Name != "Prototype" && Name != "__Init"
				Saved.Push([Owner, Name, Owner.%Name%])
	Busy := KLMaintenance.active, Generation := KLMaintenance.purge_generation
	try {
		_Dashboard_Open(Home)
		Body.Call(Home)
	} finally {
		Suspend(false)
		for Entry in Saved
			Entry[1].%Entry[2]% := Entry[3]
		KLMaintenance.active := Busy, KLMaintenance.purge_generation := Generation
	}
}

_Dashboard_Open(Home) {
	Home.Timers := [], Home.Arm := true, Home.Calls := [], Home.Posts := [], Home.Post := 0, Home.Scripts := [], Home.Script := 0, Home.Memory := 10, Home.Day := FormatTime(, "yyyy-MM-dd")
	for Name in ["windows", "warm_hosts", "opening", "close_during_open", "retiring"]
		KLWV.%Name% := Map()
	KLWV.epoch := 0, KLWV.metrics_dir := "", KLWV.warm_metrics_dir := "", KLWV.warm_timer := 0, KLWV.first_paint_push_fn := 0
	KLWV.memory_load_fn := () => Home.Memory, KLWV.history_day_fn := () => Home.Day
	for Kind in ["first_paint", "full_build", "ingest_drain", "rebuild_watch", "warm"]
		KLWV.%Kind%_timer_fn := _Dashboard_Arm.Bind(Home, Kind)
	KLUI.typing_owner := 0, KLUI.apps_owner := 0, KLUI.typing_url := "", KLUI.apps_url := "", KLUI.pending := Map(), KLUI.launch_edge_fn := 0
}

_Dashboard_Arm(Home, Kind, Callback, Period) {
	Home.Timers.Push({Kind: Kind, Callback: Callback, Period: Period})
	return PrefetchHome_Answer(Home.Arm)
}

; Opens a recorded dashboard over the home's folder.
; @param Extra {Any*} Name, value pairs its entry also holds.
; @returns {Map} The entry, as the host keeps it.
Dashboard_Window(Home, Which := "apps", Epoch := 1, Extra*) {
	Entry := Map("which", Which, "metrics_dir", Home.Root, "epoch", Epoch, "gui", Dashboard_Surface(Home, "gui"), "controller", Dashboard_Surface(Home, "controller"), "webview", Dashboard_Page(Home),
		"udir", "", "reuse_key", "key", Extra*)
	Entry["controller"].IsVisible := false
	KLWV.windows[Which] := Entry
	return Entry
}

; An object whose methods are written down as "name.method arguments"; the one
; its Fails names throws.
Dashboard_Surface(Home, Name) {
	Surface := {Fails: "", Hwnd: A_ScriptHwnd}
	for Method in ["Hide", "Destroy", "Close", "Fill", "MoveFocus"]
		Surface.DefineProp(Method, {Call: _Dashboard_Call.Bind(Home, Name, Method)})
	return Surface
}

; A page: it takes messages, scripts and folders.
Dashboard_Page(Home) {
	Page := Dashboard_Surface(Home, "page")
	Page.Source := ""
	Page.DefineProp("PostWebMessageAsString", {Call: (This, Text) => (Home.Posts.Push(Text), PrefetchHome_Answer(Home.Post))})
	Page.DefineProp("ExecuteScriptAsync", {Call: _Dashboard_Script.Bind(Home)})
	for Method in ["SetVirtualHostNameToFolderMapping", "ClearVirtualHostNameToFolderMapping"]
		Page.DefineProp(Method, {Call: _Dashboard_Call.Bind(Home, "page", Method)})
	return Page
}

_Dashboard_Call(Home, Name, Method, This, Args*) {
	Text := Name . "." . Method
	for Value in Args
		Text .= " " . Value
	Home.Calls.Push(Text)
	if This.Fails == Method
		throw Error(Method . " refused")
}

_Dashboard_Script(Home, This, Text) {
	PrefetchHome_Answer(Home.Script)
	Script := {Text: Text, Ok: 0, Fail: 0}
	Home.Scripts.Push(Script)
	return {onSettled: (Promise, Ok, Fail) => (Script.Ok := Ok, Script.Fail := Fail)}
}

; A table that tells each look at it, once the value was read: Told(Verb, Key), where
; Verb is "get", "has" or "item". What happens there happens between two steps.
class Dashboard_Watched extends Map {
	Told := (*) => 0
	Get(Key, Default*) {
		Value := super.Get(Key, Default*)
		(this.Told)("get", Key)
		return Value
	}
	Has(Key) {
		Found := super.Has(Key)
		(this.Told)("has", Key)
		return Found
	}
	__Item[Key] {
		get {
			Value := super[Key]
			(this.Told)("item", Key)
			return Value
		}
		set => super[Key] := Value
	}
}

; The same table, watched. The caller puts it in the place of the first.
Dashboard_Watch(Table) {
	Watched := Dashboard_Watched()
	for Key, Value in Table
		Watched[Key] := Value
	return Watched
}

; What was asked of the windows since the last call.
Dashboard_Calls(Home) => _Dashboard_Take(Home, "Calls")
; The messages posted to the pages since the last call.
Dashboard_Posts(Home) => _Dashboard_Take(Home, "Posts")
_Dashboard_Take(Home, List) {
	Text := ""
	for Item in Home.%List%
		Text .= (A_Index > 1 ? "|" : "") . Item
	Home.%List% := []
	return Text
}

; The timers armed since the last call, "kind period"; Home.Last is the last one's
; callback.
Dashboard_Timers(Home) {
	Text := ""
	for Timer in Home.Timers
		Text .= (A_Index > 1 ? "|" : "") . Timer.Kind . " " . Timer.Period, Home.Last := Timer.Callback
	Home.Timers := []
	return Text
}

; Ends the last started worker, after it staged Text when it is not empty.
Dashboard_Finish(Home, Code := 0, Text := "{}") {
	Spawn := Home.Spawns[Home.Spawns.Length]
	for , Job in KLPFWorker.jobs
		if Text != "" && Job["generation"] = KLPFWorker.generation
			FileAppend(Text, Job["stage"], "UTF-8-RAW")
	Spawn.Done.Call(Code, "", "")
}

; The host's and the scheduler's lines since the last call, "LEVEL text".
Dashboard_Logged(Home) {
	Text := ""
	for Line in Home.Lines
		if RegExMatch(Line, "\[(\w+)\] \[(Keystats|KLReader|WebView|WebViewScript)\] (.*)$", &Found) && Found[1] != "DEBUG" && Found[1] != "TRACE"
			Text .= (Text = "" ? "" : "|") . Found[1] . " " . Found[3]
	ReaderStore_ForgetLines(Home.Lines)
	return Text
}

; Runs a callback while the driver is paused.
Dashboard_Paused(Callback) {
	Suspend(true)
	try return Callback.Call()
	finally Suspend(false)
}

; What a worker hands over to a typing page: its receipt of today, then the rest.
Dashboard_Snapshot(Home, Day := unset) {
	Seed := Map("version", 2, "store", Home.Root, "day", IsSet(Day) ? Day : Home.Day, "projection_format", KLR_CACHE_FORMAT_VERSION, "walker_timings", KL_JsonEncode(KLW_TimingValues()), "ledgers", Map())
	return '{"_history_seed":' . KL_JsonEncode(Seed) . ",`n" . '"a":1}'
}

; Lets every timer due by now run: a later one is armed and awaited.
; @param DelayMs {Integer} How much later.
Dashboard_LetTimersRun(DelayMs := 20) {
	Ran := 0, Last := () => Ran := 1
	SetTimer(Last, -DelayMs)
	try {
		Started := A_TickCount
		while !Ran && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(5)
		AssertTrue(Ran, "the last timer ran")
	} finally SetTimer(Last, 0)
}

; Runs Body with the metrics on, over a journal state of its own.
Dashboard_MetricsOn(Body, Home) {
	Saved := [Keystats.initialized, Keystats.state_json_path, Keystats.ledger_purge]
	Keystats.initialized := true, Keystats.state_json_path := Home.Root . "\state.json"
	try Body.Call(Home)
	finally {
		SetTimer(KL_LedgerPurge_Tick, 0)
		; Armed for later when the metrics are off: it would run within another test
		SetTimer(_KL_LedgerPurge_CleanWhileOff, 0)
		Keystats.initialized := Saved[1], Keystats.state_json_path := Saved[2], Keystats.ledger_purge := Saved[3]
	}
}
