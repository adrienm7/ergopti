; tests/support/metrics/prefetch_home.ahk

; ==============================================================================
; MODULE: Prefetch Home Fixture
; DESCRIPTION:
; Runs a test body over a metrics folder of its own with a scheduler that starts
; no process and arms no timer: workers, retries and stage watches are recorded.
; Every field of the scheduler, the dashboard caches and the files it leaves in
; the temporary folder are put back afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include reader_ledger.ahk

; @param Body {Func} Called with a Home as ReaderLedger_Build gives it, plus:
;   Spawns {Array} of {Exe, Args, Done}; Start and Kill, what the next handles
;   answer (an Error is thrown); Kills {Integer}; Retries and Watches {Array} of
;   [callback, period]; Heard {Array} of the terminals; Listen {Func}, one.
PrefetchHome_Run(Body) {
	ReaderLedger_Build(_PrefetchHome_Body.Bind(Body))
}

_PrefetchHome_Body(Body, Home) {
	global _KLPF_CLEANUP_DEBTS, _KLPF_CLEANUP_TIMER, KLPF_LAST_JSON, KLPF_MANIFEST_CACHE, _ConfigDir, Features
	Fields := Map()
	for Name in KLPFWorker.OwnProps()
		if KLPFWorker.GetOwnPropDesc(Name).HasOwnProp("Value") && Name != "Prototype" && Name != "__Init"
			Fields[Name] := KLPFWorker.%Name%
	Debts := _KLPF_CLEANUP_DEBTS, Timer := _KLPF_CLEANUP_TIMER
	Json := IsSet(KLPF_LAST_JSON) ? KLPF_LAST_JSON : 0, Manifest := IsSet(KLPF_MANIFEST_CACHE) ? KLPF_MANIFEST_CACHE : 0
	Folder := _ConfigDir, Switches := Features, App := KLHook.prev_app
	try {
		_KLPF_CLEANUP_DEBTS := Map(), _KLPF_CLEANUP_TIMER := 0, KLPF_LAST_JSON := Map(), KLPF_MANIFEST_CACHE := unset
		_ConfigDir := Home.Root, Features := Map("layout", Map("ergopti_base", false)), KLHook.prev_app := ""
		_PrefetchHome_Open(Home)
		Body.Call(Home)
	} finally {
		Suspend(false)
		_PrefetchHome_RemoveFiles(Home)
		for Name, Value in Fields
			KLPFWorker.%Name% := Value
		_KLPF_CLEANUP_DEBTS := Debts, _KLPF_CLEANUP_TIMER := Timer
		KLPF_LAST_JSON := IsObject(Json) ? Json : unset, KLPF_MANIFEST_CACHE := IsObject(Manifest) ? Manifest : unset
		_ConfigDir := Folder, Features := Switches, KLHook.prev_app := App
	}
}

_PrefetchHome_Open(Home) {
	static Serial := 0
	Serial += 1
	Home.Spawns := [], Home.Start := true, Home.Kill := true, Home.Kills := 0, Home.Retries := [], Home.Watches := [], Home.Heard := []
	Home.Listen := (Status, Stage) => Home.Heard.Push(Status . ":" . (Stage = "" ? "" : FileRead(Stage, "UTF-8")))
	for Name in ["jobs", "settling", "incomplete_reads"]
		KLPFWorker.%Name% := Map()
	for Name in ["publish_fn", "range_delete_fn", "range_encode_fn", "generation"]
		KLPFWorker.%Name% := 0
	for Name in ["last_build_refusal", "last_cancel_reason", "last_projection_refusal"]
		KLPFWorker.%Name% := ""
	KLPFWorker.owner_id := Format("{:08X}-0000-0000-0000-{:012X}", A_ScriptHwnd, Serial)
	KLPFWorker.spawn_fn := _PrefetchHome_Spawn.Bind(Home)
	KLPFWorker.cleanup_schedule_fn := (Callback, Period) => Home.Retries.Push([Callback, Period]) || true
	KLPFWorker.stage_watch_fn := (Callback, Period) => Home.Watches.Push([Callback, Period]) || true
}

_PrefetchHome_Spawn(Home, Exe, Args, Done) {
	Home.Spawns.Push({Exe: Exe, Args: Args, Done: Done})
	return {start: (*) => PrefetchHome_Answer(Home.Start), terminate: (*) => (Home.Kills += 1, PrefetchHome_Answer(Home.Kill))}
}

; A recorded answer: an Error is thrown, a function is called.
PrefetchHome_Answer(Answer) {
	if Answer is Error
		throw Answer
	return HasMethod(Answer, "Call") ? Answer.Call() : Answer
}

_PrefetchHome_RemoveFiles(Home) {
	Bases := [RegExReplace(KLPF_PrefetchPath("typing", Home.Root), "typing\.json$") . "*"]
	loop files A_Temp . "\*" . KLPFWorker.owner_id . "*", "F"
		Bases.Push(A_LoopFileFullPath)
	for Pattern in Bases
		loop files Pattern, "F"
			FileDelete(A_LoopFileFullPath)
}

; Every job under way, "key:kind:mode:generation".
PrefetchHome_Jobs() {
	Text := ""
	for Key, Job in KLPFWorker.jobs
		Text .= (Text = "" ? "" : "|") . Key . ":" . Job["kind"] . ":" . Job.Get("mode", "-") . ":" . Job["generation"]
	return Text
}

; What the listener heard, and forgets it.
PrefetchHome_Heard(Home) {
	Text := ""
	for Terminal in Home.Heard
		Text .= (A_Index > 1 ? "|" : "") . Terminal
	Home.Heard := []
	return Text
}

; The reader's lines logged since the last call, without what precedes the text.
PrefetchHome_Logged(Home) {
	Text := ""
	for Line in Home.Lines
		if InStr(Line, "[KLReader] ", true)
			Text .= (Text = "" ? "" : "|") . RegExReplace(Line, "^.*?\[(\w+)\] \[KLReader\] ", "$1 ")
	ReaderStore_ForgetLines(Home.Lines)
	return Text
}
