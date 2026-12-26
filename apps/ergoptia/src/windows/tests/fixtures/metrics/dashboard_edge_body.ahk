; tests/fixtures/metrics/dashboard_edge_body.ahk

; ==============================================================================
; MODULE: Dashboard Browser Child
; DESCRIPTION:
; Runs the way a dashboard opens without WebView2, in a browser of its own, in a
; process where the browser, the workers and the dialogs are recorded doubles.
; Writes one line per case to the file named on the command line.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include child_harness.ahk
#Include ../../../metrics/engine/view/ui.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

global _SharedDir := "C:\shared", _ConfigDir := "C:\config\"

class KLWV {
	static windows := Map()
}
EnvGet(Name) => "C:\" . Name
FileExist(Path) => InStr(Child.answers.Get("there", ""), "|" . Path . "|") ? "A" : ""
DirCreate(Path) => Called("folder", Path)
FileCopy(From, To, Over := 0) => Called("copy", From, To, Over)
t(Key) => Key
Ui_MsgBox(Text, Title, Options) => Called("dialog", Text, Title, Options)
FilePathToUrl(Path) => "file:" . Path
UriEncode(Text) => "<" . Text . ">"
KL_IngestOnce() => Called("ingest")
KL_MetricsDirFor(Folder) => Folder . "metrics\"
KLWV_IsAvailable() => Child.answers.Get("available", false)
KLWV_Close(Which) => Called("close", Which)
KLWV_Open(Which, Folder) => Called("open", Which, Folder)
KLWV_CloseAll() => Called("closeAll")
KLPF_PrefetchPath(Which, Folder) => Folder . Which . ".json"
KLPF_RequestBuild(Which, Folder, Mode, Epoch, Terminal) => (Child.terminal := Terminal, Called("build", Which, Folder, Mode, Epoch))
KLPF_CancelBuild(Which) => Called("cancel", Which)
WebView_NewProfilePath(Prefix) => Prefix . "1"
WebView_SweepStaleProfiles(Prefix) => Called("sweep", Prefix)
WebView_ConfirmProfileExit(Path) => Called("confirm", Path)
WebView_AbandonProfile(Path) => Called("abandon", Path)
ShellRunner_SpawnTreeOwned(Exe, Arguments, Done, Extra*) {
	Child.done := Done, Child.arguments := Arguments, Child.extra := Extra
	Called("spawn", Exe, Arguments[1])
	return Surface("task")
}





; ========================
; ========================
; ======= 2/ Cases =======
; ========================
; ========================

Reset() {
	KLUI.typing_owner := 0, KLUI.apps_owner := 0, KLUI.typing_url := "", KLUI.apps_url := "", KLUI.pending := Map(), KLUI.launch_edge_fn := 0
	KLWV.windows := Map()
}
global Opened := "sweep ergopti_metrics_edge_, folder ergopti_metrics_edge_1, "
Throw_(Message) {
	throw Error(Message)
}

Case_Addresses() {
	Same("file:C:\shared\ui\metrics_apps\index.html#prefetch=<file:C:\m\apps.json>", KLUI_ResolveAssetUrl("apps", "C:\m\"))
	Same("page#prefetch=<file:b> page#prefetch=<file:b> page#x#prefetch=<file:b>", KLUI_WithPrefetchPath("page", "b") . " " . KLUI_WithPrefetchPath("page#prefetch=a", "b") . " " . KLUI_WithPrefetchPath("page#x", "b"))
	KLUI_EnsureUrls("C:\m\"), KLUI_EnsureUrls("C:\n\")
	Same(KLUI_ResolveAssetUrl("typing", "C:\n\") . KLUI_ResolveAssetUrl("apps", "C:\n\"), KLUI.typing_url . KLUI.apps_url, "each opening names its own store")
}

Case_Browser() {
	Same("msedge.exe", KLUI_FindMsedge(), "Windows finds it by name")
	Tail := "\Microsoft\Edge\Application\msedge.exe"
	Paths := ["C:\ProgramFiles" . Tail, "C:\ProgramFiles(x86)" . Tail, "C:\LOCALAPPDATA" . Tail]
	for Path in Paths {
		Child.answers["there"] := "|" . Path . "|"
		Same(Path, KLUI_FindMsedge())
	}
	Child.answers["there"] := "|" . Paths[2] . "|" . Paths[1] . "|" . Paths[3] . "|"
	Same(Paths[1], KLUI_FindMsedge())
}

Case_Window() {
	Same("0 ingest", KLUI_LaunchWindow("file:other", "T", "C:\m\") . " " . Calls())
	for Which in ["typing", "apps"] {
		Same("0 ingest, build " . Which . " C:\m\ full 0 1", KLUI_LaunchWindow("file:metrics_" . Which, "T", "C:\m\") . " " . Calls() . " " . KLUI.pending.Has(Which))
		Old := Child.terminal
		KLUI_LaunchWindow("file:metrics_" . Which, "T", "C:\m\"), Calls()
		Old("ok")
		Same(" 1", Calls() . " " . KLUI.pending.Has(Which), "an earlier read opens nothing")
		KLUI.launch_edge_fn := (Args*) => Called("edge", Args*)
		(Child.terminal)("ok")
		Same("edge " . Which . " file:metrics_" . Which . " T 0", Calls() . " " . KLUI.pending.Has(Which))
	}
	Child.answers["ingest"] := (*) => Throw_("busy"), Child.answers["build"] := 0
	Same("0 ingest, build apps C:\m\ full 0 0", KLUI_LaunchWindow("metrics_apps", "T", "C:\m\") . " " . Calls() . " " . KLUI.pending.Has("apps"))
	Later := Map()
	Child.answers["build"] := (*) => (KLUI.pending["apps"] := Later, 0)
	KLUI_LaunchWindow("metrics_apps", "T", "C:\m\")
	Same(1, KLUI.pending["apps"] == Later, "a later opening keeps its turn")
}

Case_Read() {
	KLUI.launch_edge_fn := (Args*) => Called("edge", Args*)
	End(Status, Stage*) {
		Attempt := Map(), KLUI.pending["apps"] := Attempt
		KLUI_OnPrefetchTerminal("apps", "u", "T", Attempt, Status, Stage*)
		return Calls() . "/" . Logs() . "/" . KLUI.pending.Count
	}
	Same("edge apps u T//0", End("ok", "s"))
	for Status in ["failed", "canceled"]
		Same("/error Keystats Edge metrics prefetch failed for 'apps' (status=" . Status . "); dashboard was not launched./0", End(Status))
	None := "/error Keystats Edge metrics prefetch for 'apps' read an incomplete history but handed over no stage; dashboard was not launched./0"
	Same(None . None, End("incomplete") . End("incomplete", "gone"))
	Child.answers["there"] := "|s|"
	Same("edge apps u T s/warn Keystats Edge metrics prefetch for 'apps' read an incomplete history; the dashboard shows the partial counts./0", End("incomplete", "s"))
	KLUI_OnPrefetchTerminal("apps", "u", "T", Map(), "ok")
	Same("", Calls())
}

Case_Launch() {
	Same(1, KLUI_LaunchEdge("apps", "u#prefetch=a", "T"))
	Same(Opened . "spawn msedge.exe --app=u#prefetch=a, task.start", Calls())
	Same("--user-data-dir=ergopti_metrics_edge_1 --window-size=1400,900 --allow-file-access-from-files --disable-sync --disable-extensions --no-first-run --no-default-browser-check --disable-default-apps"
		. " --disable-features=msEdgeTrackingPrevention,EdgeSync,MicrosoftEdgeAccountSignedIn", Joined(Child.arguments))
	Same("5 0 0", Child.extra.Length + 1 . " " . Child.extra[3] . " " . Child.extra[4])
	Owner := KLUI.apps_owner
	Same("running ergopti_metrics_edge_1 0", Owner["state"] . " " . Owner["profile"] . " " . KLUI.typing_owner)
	Same("0 " . Opened . "spawn msedge.exe --app=u, abandon ergopti_metrics_edge_1, dialog keystats_ui.launch_error common.error_title Iconx", KLUI_LaunchEdge("apps", "u", "T") . " " . Calls())
	Same("error Keystats The apps dashboard did not launch: an Edge metrics owner is already active 1", Logs() . " " . (KLUI.apps_owner == Owner), "the window on show stays")
}
Joined(List) {
	Text := ""
	for Index, Item in List
		if Index > 1
			Text .= (Index > 2 ? " " : "") . Item
	return Text
}

Case_Partial() {
	Same(1, KLUI_LaunchEdge("typing", "u#prefetch=a", "T", "stage"))
	Copy := "copy stage ergopti_metrics_edge_1\partial_prefetch.json 1"
	Same(Opened . Copy . ", spawn msedge.exe --app=u#prefetch=<file:ergopti_metrics_edge_1\partial_prefetch.json>, task.start", Calls())
	KLUI.typing_owner := 0, Child.answers["copy"] := (*) => Throw_("full")
	Same("0 " . Opened . Copy . ", abandon ergopti_metrics_edge_1, dialog keystats_ui.launch_error common.error_title Iconx", KLUI_LaunchEdge("typing", "u", "T", "stage") . " " . Calls())
	Same("error Keystats Could not hand the partial 'typing' read to Edge: full 0", Logs() . " " . KLUI.typing_owner)
}

Case_NotStarted() {
	Tail := "abandon ergopti_metrics_edge_1, dialog keystats_ui.launch_error common.error_title Iconx"
	Child.answers["task.start"] := 0
	Same("0 " . Opened . "spawn msedge.exe --app=u, task.start, " . Tail, KLUI_LaunchEdge("apps", "u", "T") . " " . Calls())
	Same("error Keystats The apps dashboard did not launch: exact Edge metrics process tree did not start 0", Logs() . " " . KLUI.apps_owner)
	Child.answers["task.start"] := (*) => Throw_("denied")
	Same("0 " . Opened . "spawn msedge.exe --app=u, task.start, task.terminate, confirm ergopti_metrics_edge_1, " . Tail, KLUI_LaunchEdge("apps", "u", "T") . " " . Calls())
	Same("error Keystats The apps dashboard did not launch: denied 0", Logs() . " " . KLUI.apps_owner)
	Child.answers["task.start"] := 1, Child.answers["spawn"] := (*) => Throw_("no")
	Same("0 " . Opened . "spawn msedge.exe --app=u, " . Tail, KLUI_LaunchEdge("apps", "u", "T") . " " . Calls())
	Child.answers["spawn"] := 1, Logs()
	Child.answers["task.start"] := (*) => (Child.done.Call(0, "", ""), 1)
	Same("1 0", KLUI_LaunchEdge("apps", "u", "T") . " " . KLUI.apps_owner, "a window closed at once")
}

Case_Closing() {
	Same("1 ", _KLUI_CancelEdgeOwner("apps") . " " . Calls())
	KLUI_LaunchEdge("apps", "u", "T"), Calls()
	Owner := KLUI.apps_owner
	Same("0 running", _KLUI_CancelEdgeOwner("apps", Map()) . " " . Owner["state"])
	Owner["state"] := "cancelling"
	Same("0 ", _KLUI_CancelEdgeOwner("apps") . " " . Calls(), "it is closing already")
	Owner["state"] := "running", Logs()
	for Answer in [0, 2, (*) => Throw_("denied")] {
		Child.answers["task.terminate"] := Answer
		Same("0 task.terminate running 1", _KLUI_CancelEdgeOwner("apps") . " " . Calls() . " " . Owner["state"] . " " . (KLUI.apps_owner == Owner), "a window that stays keeps its owner")
	}
	Same("error Keystats Exact Edge metrics termination for 'apps' threw: denied.", Logs())
	; Asked again while it closes, and replaced by another window meanwhile
	Asked := 0, Again := ""
	Child.answers["task.terminate"] := (*) => (Asked += 1, Again := Asked = 1 ? _KLUI_CancelEdgeOwner("apps") : "ended twice", 1)
	Same("1 0 1 0", _KLUI_CancelEdgeOwner("apps") . " " . Again . " " . Asked . " " . KLUI.apps_owner, "a window is ended once")
	Other := Map("state", "running"), KLUI.apps_owner := Owner, Owner["state"] := "running"
	Child.answers["task.terminate"] := (*) => (KLUI.apps_owner := Other, 1)
	Same("1 1", _KLUI_CancelEdgeOwner("apps") . " " . (KLUI.apps_owner == Other), "the window opened meanwhile stays known")
	KLUI.apps_owner := Owner, Owner["state"] := "running", Calls(), Logs()
	Same("0 1 0", _KLUI_RetireEdgeOwner("apps", Map()) . " " . _KLUI_RetireEdgeOwner("apps", Owner) . " " . KLUI.apps_owner)
	KLUI.apps_owner := Owner
	_KLUI_OnEdgeTerminal("apps", Map("profile", "p"), 0, "", "")
	Same("confirm p 1 ", Calls() . " " . (KLUI.apps_owner == Owner) . " " . Logs())
	_KLUI_OnEdgeTerminal("apps", Owner, 7, "", "")
	Same("confirm ergopti_metrics_edge_1 0 info Keystats Edge metrics process tree for 'apps' exited with code 7.", Calls() . " " . KLUI.apps_owner . " " . Logs())
	Bare := Map(), KLUI.typing_owner := Bare
	_KLUI_OnEdgeTerminal("typing", Bare, 0, "", "")
	Same(" 0", Calls() . " " . KLUI.typing_owner)
	Child.answers["task.terminate"] := 1, KLUI.apps_owner := Owner
	KeepsCritical(() => _KLUI_CancelEdgeOwner("typing"))
	KeepsCritical(() => (KLUI.apps_owner := Owner, Owner["state"] := "running", _KLUI_CancelEdgeOwner("apps")))
	KeepsCritical(() => _KLUI_RetireEdgeOwner("apps", Owner))
	KeepsCritical(() => (KLUI.apps_owner := 0, KLUI_LaunchEdge("apps", "u", "T")))
}

; Whose window it is must not change between a look at it and what follows from it.
Case_Undisturbed() {
	Owner := 0, Looks := 0, Exposed := 0
	KLUI.DefineProp("apps_owner", {Get: (*) => (Looks += 1, Exposed += A_IsCritical ? 0 : 1, Owner), Set: (This, Value) => Owner := Value})
	try {
		KLUI_LaunchEdge("apps", "u", "T")
		Same("running 0", Owner["state"] . " " . Exposed, "a window that opens")
		_KLUI_CancelEdgeOwner("apps")
		Same("0 0 1", Owner . " " . Exposed . " " . (Looks > 0), "a window that closes")
	} finally KLUI.DefineProp("apps_owner", {Value: 0})
}

Case_Toggles() {
	for Pair in [[KLUI_ToggleTyping, "typing"], [KLUI_ToggleApps, "apps"]] {
		Toggle := Pair[1], Which := Pair[2], Folder := "C:\config\metrics\"
		Child.answers["available"] := true, Child.answers["open"] := 1
		Toggle("menu")
		Same("open " . Which . " " . Folder, Calls())
		KLWV.windows[Which] := 1, Toggle()
		Same("close " . Which, Calls()), KLWV.windows := Map()
		Child.answers["open"] := 0, Logs(), Toggle()
		Same("open " . Which . " " . Folder . ", ingest, build " . Which . " " . Folder . " full 0", Calls())
		Same("warn Keystats WebView dashboard open failed for '" . Which . "' — using Edge fallback.", Logs())
		Child.answers["available"] := false, Toggle()
		Same("cancel " . Which . " 0", Calls() . " " . KLUI.pending.Count, "asked again, it does not open")
		KLUI.launch_edge_fn := (Asked, Url, Title) => Called("edge", Asked, Title)
		Toggle(), Calls()
		(Child.terminal)("ok")
		Same("edge " . Which . " keystats_ui." . (Which == "typing" ? "typing" : "app") . "_metrics", Calls(), "the window is named after its page")
		KLUI.launch_edge_fn := 0
		Toggle(), Calls()
		(Child.terminal)("ok")
		Same("spawn msedge.exe --app=" . KLUI.%Which%_url . ", task.start", SubStr(Calls(), StrLen(Opened) + 1))
		Toggle()
		Same("task.terminate, confirm ergopti_metrics_edge_1 0", Calls() . " " . KLUI.%Which%_owner)
	}
}

Case_CloseAll() {
	KLUI_CloseAll()
	Same("closeAll ", Calls() . " " . Logs())
	KLUI_LaunchEdge("apps", "u", "T"), KLUI_LaunchEdge("typing", "u", "T"), KLUI.pending := Map("apps", 1, "typing", 1), Calls()
	Child.answers["cancel"] := (*) => KLUI.pending.Count = 0 ? 1 : Throw_("intent kept"), Child.answers["closeAll"] := (*) => Throw_("busy")
	KLUI_CloseAll()
	Same("cancel apps, cancel typing, closeAll, task.terminate, confirm ergopti_metrics_edge_1, task.terminate, confirm ergopti_metrics_edge_1 0 0", Calls() . " " . KLUI.apps_owner . " " . KLUI.typing_owner)
	KLUI_LaunchEdge("apps", "u", "T"), KLUI_LaunchEdge("typing", "u", "T"), Logs()
	Child.answers["task.terminate"] := 0
	KLUI_CloseAll()
	Same("error Keystats Could not confirm typing Edge metrics termination; ownership was retained., error Keystats Could not confirm apps Edge metrics termination; ownership was retained.", Logs())
	Child.answers["task.terminate"] := (*) => Throw_("denied")
	KLUI_CloseAll()
	Text := Logs()
	for Which in ["typing", "apps"]
		Same(1, InStr(Text, "error Keystats Exact Edge metrics termination for '" . Which . "' threw: denied.") ? 1 : 0, Text)
}

Child_RunCases(Reset, Case_Addresses, Case_Browser, Case_Window, Case_Read, Case_Launch, Case_Partial, Case_NotStarted, Case_Closing, Case_Undisturbed, Case_Toggles, Case_CloseAll)
