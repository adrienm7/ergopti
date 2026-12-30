; tests/unit/diagnostics/ui/field_check/test_field_report_window_edges.ahk

; ==============================================================================
; MODULE: Field Report Window Edge Tests (Windows)
; DESCRIPTION:
; Opening, fronting and closing the field report window over a stand-in web
; view, the question it owns, what Explorer is asked to show, the messages of a
; broken run folder or coverage file, and the pushes a page receives.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Replaces a function's behavior for Body, then restores it.
_FRWE_Stubbed(Stubs, Body) {
	try {
		for Stub in Stubs
			Stub[1].DefineProp("Call", { Call: Stub[2] })
		Body.Call()
	} finally {
		for Stub in Stubs
			Stub[1].DeleteProp("Call")
	}
}

; An owner recording what the window tells it.
_FRWE_Owner(Heard, Running := false) {
	Owner := {}
	Owner.DefineProp("Bind", { Call: (Self, Host) => Heard.Push("bind") })
	Owner.DefineProp("Detach", { Call: (Self, Host) => Heard.Push("detach") })
	Owner.DefineProp("OnReady", { Call: (Self) => Heard.Push("ready") })
	Owner.DefineProp("OnAction", { Call: (Self, Name) => Heard.Push("action " . Name) })
	Owner.DefineProp("OnClosed", { Call: (Self) => Heard.Push("closed") })
	Owner.DefineProp("Running", { Call: (Self) => Running })
	return Owner
}

_FRWE_Join(Items) {
	Text := ""
	for Item in Items
		Text .= Item . "|"
	return Text
}

; The build of a host, without a web view: a hidden window whose events are kept.
_FRWE_Build(Events, Built, Host) {
	Window := Gui()
	Window.DefineProp("OnEvent", { Call: (Self, Name, Fn) => (Events[Name] := Fn, 0) })
	Host.Gui := Window
	if Built = "raise"
		throw Error("no web view")
	return Built
}

; Runs Body with WebView2 admitted and the window's build replaced.
_FRWE_Opening(Events, Built, Body) {
	Saved := FieldReportWindow.Current
	FieldReportWindow.Current := 0
	FieldReportWindow.Prototype.DefineProp("_Build", { Call: (Host) => _FRWE_Build(Events, Built, Host) })
	try _FRWE_Stubbed([[WebView_RequireAvailable, (*) => true]], Body)
	finally {
		FieldReportWindow.Prototype.DeleteProp("_Build")
		if IsObject(FieldReportWindow.Current)
			FieldReportWindow.Current.Close()
		FieldReportWindow.Current := Saved
	}
}





; =============================
; =============================
; ======= 2/ The Window =======
; =============================
; =============================

_FRWE_Opens() {
	Events := Map(), Heard := []
	Body() {
		AssertTrue(FieldReportWindow.Open(_FRWE_Owner(Heard)))
		Host := FieldReportWindow.Current
		AssertTrue(Host.Opened)
		AssertEqual(true, Host.Opts["RunsWhilePaused"], "the page answers while paused")
		Host.Opts["OnReady"].Call(Host)
		Host.Opts["OnMessage"].Call(Host, Map("action", "copy"))
		Host.Opts["OnMessage"].Call(Host, Map())
		Host.Opts["OnMessage"].Call(Host, "text")
		Events["Escape"].Call()
		AssertEqual("bind|ready|action copy|action |action |action close|", _FRWE_Join(Heard))
		; A second run's window replaces the one still open.
		Second := []
		AssertTrue(FieldReportWindow.Open(_FRWE_Owner(Second)))
		AssertTrue(Host.ResetDone, "the earlier window is closed")
		AssertEqual("closed", Heard[Heard.Length])
		AssertTrue(FieldReportWindow.Current != Host)
	}
	_FRWE_Opening(Events, true, Body)
}
Test("field report window: it opens, forwards the page and replaces an earlier one (field-report-window-edges)",
	_FRWE_Opens)

_FRWE_DoesNotOpen() {
	for Built in [false, "raise"] {
		Heard := []
		Body() {
			AssertFalse(FieldReportWindow.Open(_FRWE_Owner(Heard)))
			AssertEqual(0, FieldReportWindow.Current)
			AssertEqual("bind|detach|", _FRWE_Join(Heard), "a window that never opened closes nobody")
		}
		_FRWE_Opening(Map(), Built, Body)
	}
}
Test("field report window: a build that fails opens nothing (field-report-window-edges)", _FRWE_DoesNotOpen)

_FRWE_Front() {
	Saved := FieldReportWindow.Current
	Raised := []
	Body() {
		Window := Gui()
		try {
			Live := { ResetDone: false, CloseRequested: false, Gui: Window }
			FieldReportWindow.Current := Live
			AssertTrue(FieldReportWindow.BringToFront())
			AssertEqual(Window.Hwnd, Raised[1])
			for Change in [["ResetDone", true], ["CloseRequested", true], ["Gui", 0]] {
				Gone := { ResetDone: false, CloseRequested: false, Gui: Window }
				Gone.%Change[1]% := Change[2]
				FieldReportWindow.Current := Gone
				AssertFalse(FieldReportWindow.BringToFront(), Change[1])
			}
			AssertEqual(1, Raised.Length)
		} finally Window.Destroy()
	}
	try _FRWE_Stubbed([[WMPresentWindow, (Self, Shown) => Raised.Push(Shown.Hwnd)]], Body)
	finally FieldReportWindow.Current := Saved
}
Test("field report window: only a live window is brought forward (field-report-window-edges)", _FRWE_Front)

_FRWE_CloseBox() {
	Heard := []
	Running := FieldReportWindow()
	Running.Owner := _FRWE_Owner(Heard, true)
	AssertTrue(Running._OnClose())
	AssertEqual("action close|", _FRWE_Join(Heard), "during the run the close box asks")
	AssertFalse(Running.ResetDone, "the window stays")
	Alone := FieldReportWindow()
	AssertTrue(Alone._OnClose(), "a window with no owner closes")
	AssertTrue(Alone.ResetDone)
}
Test("field report window: the close box asks only during a run (field-report-window-edges)", _FRWE_CloseBox)

_FRWE_QuestionOwner() {
	Saved := FieldReportWindow.Current
	Owners := []
	Body() {
		Window := Gui()
		try {
			for Sample in [[0, 0], [{ ResetDone: false, Gui: Window }, Window],
				[{ ResetDone: true, Gui: Window }, 0], [{ ResetDone: false, Gui: 0 }, 0]] {
				FieldReportWindow.Current := Sample[1]
				FieldReport_Ask("t", "b", "one", "two", (*) => 0)
				AssertTrue(Owners[Owners.Length] == Sample[2], "owner " . A_Index)
			}
		} finally Window.Destroy()
	}
	try _FRWE_Stubbed([[ChoiceQuestion_Ask, (Self, Title, Text, First, Second, Done, Owner) => Owners.Push(Owner)]],
		Body)
	finally FieldReportWindow.Current := Saved
}
Test("field report window: it owns the question while it is open (field-report-window-edges)", _FRWE_QuestionOwner)





; ==============================
; ==============================
; ======= 3/ The Command =======
; ==============================
; ==============================

_FRWE_Reopen() {
	Box := _FRC_Box()
	Run := Map("request_id", "app-7", "dir", "D:\k", "steps", [], "not_run", [])
	Deps := _FRC_Deps(_FRC_Fake(Run), Box)
	Windows := []
	Deps["window"] := (Progress) => (Windows.Push(Progress), Box.Progress := Progress, true)
	try {
		AssertTrue(FieldReport_Command(Deps))
		AssertTrue(Box.Progress.Ports["reopen"].Call(), "the run opens its window again")
		AssertEqual(2, Windows.Length)
		AssertTrue(Windows[2] == Box.Progress)
	} finally _FieldReport_SetBusy(false)
}
Test("field report command: the window can be opened again for a run (field-report-window-edges)", _FRWE_Reopen)

_FRWE_DefaultQuestion() {
	Asked := []
	Run := Map("request_id", "app-8", "dir", "C:\x", "index", 1, "step", "", "total", 2, "kind", "lost",
		"reason", "no_teardown", "done", 0)
	Body() {
		AssertTrue(FieldReport_ShowInterruptedRun(Map("interrupted", () => Run)))
		AssertEqual(1, Asked.Length, "the notice asks through the field report's own question")
	}
	_FRWE_Stubbed([[FieldReport_Ask, (Self, Args*) => Asked.Push(Args[1])]], Body)
}
Test("field report: the interrupted run is asked through the shipped question (field-report-window-edges)",
	_FRWE_DefaultQuestion)





; ===========================
; ===========================
; ======= 4/ Explorer =======
; ===========================
; ===========================

_FRWE_Explorer() {
	Asked := []
	Body() {
		AssertTrue(_FieldReport_OpenFolder(A_ScriptDir, A_ScriptFullPath))
		AssertTrue(_FieldReport_OpenFolder(A_ScriptDir))
		AssertTrue(_FieldReport_OpenFolder(A_ScriptDir, A_ScriptDir . "\no-such-report.json"))
		AssertEqual("reveal " . A_ScriptFullPath . "|folder " . A_ScriptDir . "|folder " . A_ScriptDir . "|",
			_FRWE_Join(Asked))
	}
	_FRWE_Stubbed([[ShellRunner_RevealFile, (Self, Path) => Asked.Push("reveal " . Path)],
		[ShellRunner_OpenFolder, (Self, Dir) => Asked.Push("folder " . Dir)]], Body)
}
Test("field report: Explorer selects the saved report, else opens the folder (field-report-window-edges)",
	_FRWE_Explorer)





; ================================
; ================================
; ======= 5/ Text and Page =======
; ================================
; ================================

_FRWE_Message(Fn) {
	try Fn.Call()
	catch as Err
		return Err
	throw Error("nothing was raised")
}

_FRWE_BrokenFiles() {
	Err := _FRWE_Message(() => FieldReport_PointsByStep(Map()))
	AssertEqual("Field report: the coverage file has no points.", Err.Message)
	AssertEqual("FieldReport_PointsByStep", Err.What)
	Err := _FRWE_Message(() => FieldReport_PointsByStep(Map("points", [Map()])))
	AssertEqual("Field report: a coverage point has no id.", Err.Message)
	AssertEqual("FieldReport_PointsByStep", Err.What)
	Folder := A_Temp . "\lw_frwe_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Folder)
	try {
		FileAppend("{}", Folder . "\accepted.json", "UTF-8-RAW")
		FileAppend("{}", Folder . "\done.json", "UTF-8-RAW")
		Spec := Map("files", Map("accepted", "accepted.json", "done", "done.json"))
		Summary := Map("dir", Folder)
		Spec["report"] := Map("schema", 1)
		Accepted := Folder . "\accepted.json"
		FileDelete(Accepted)
		FileAppend('{"steps":1}', Accepted, "UTF-8-RAW")
		Err := _FRWE_Message(() => FieldReport_Aggregate(Summary, Map(), Spec, (*) => ""))
		AssertEqual("Field report: the accepted file lists no steps.", Err.Message)
	} finally DirDelete(Folder, true)
}
Test("field report: a broken coverage file or run folder is named (field-report-window-edges)", _FRWE_BrokenFiles)

_FRWE_Pushes() {
	Box := _TFR_Box()
	Progress := _TFR_Progress(Box)
	Run := _TFR_ProgressRun()
	Progress.Attach(Run)
	Progress.OnReady()
	Progress.Started(Run["steps"][2])
	Step := JsonParse(Box.Pushed[Box.Pushed.Length])
	AssertEqual("step", Step["type"])
	AssertEqual("field_composer", Step["id"])
	AssertEqual("running", Step["state"])
	Progress.Finished(_TFR_ProgressSummary(), "done")
	Progress.OnClosed()
	Progress.Bind(_TFR_Window(Box))
	Before := Box.Pushed.Length
	Progress.Recorded("field_composer", "pass")
	AssertEqual(Before, Box.Pushed.Length, "a window whose page has not loaded takes nothing")
}
Test("field report progress: a started step reaches the page, a new one waits for it (field-report-window-edges)",
	_FRWE_Pushes)
