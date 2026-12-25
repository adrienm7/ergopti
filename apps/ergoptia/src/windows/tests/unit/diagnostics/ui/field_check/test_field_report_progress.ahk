; tests/unit/diagnostics/ui/field_check/test_field_report_progress.ahk

; ==============================================================================
; MODULE: In-App Field Report Progress Tests (Windows)
; DESCRIPTION:
; The progress window state: what reaches the page, what each button does, what
; stops the run and what is logged.
; ==============================================================================

#Requires AutoHotkey v2.0

; A recording window, its effects and ports.
_FRW_New(Box) {
	Effects := Map(
		"open_folder", (Dir, File) => (Box.Effects.Push("open:" . Dir . "|" . File), Box.Answer),
		"copy", (Text) => (Box.Effects.Push("copy:" . Text), Box.Answer),
		"issue", (Line, Text) => (Box.Effects.Push("issue"), Box.Answer))
	Ports := Map(
		"confirm_stop", (Done) => Box.Asked.Push(Done),
		"reopen", () => _FRW_Reopen(Box),
		"raise", (Step) => Box.Raised.Push(Step["id"]))
	return FieldReportProgress(Effects, (Step) => "", () => (Box.Cancels += 1, Box.CancelOk), Ports)
}

_FRW_Reopen(Box) {
	Box.Reopens += 1
	if Box.ReopenRaises
		throw Error("no window today")
	return Box.ReopenOk
}

_FRW_Box() {
	return {Effects: [], Asked: [], Raised: [], Pushed: [], Cancels: 0, CancelOk: true, Answer: 1, Reopens: 0,
		ReopenOk: true, ReopenRaises: false, Closed: 0, PushOk: true, CloseRaises: false}
}

_FRW_Window(Box) {
	Window := {}
	Window.DefineProp("Push", {Call: (Self, Json) => (Box.Pushed.Push(Json), Box.PushOk)})
	Window.DefineProp("Close", {Call: (Self) => _FRW_Close(Box)})
	return Window
}

_FRW_Close(Box) {
	Box.Closed += 1
	if Box.CloseRaises
		throw Error("close refused")
}

_FRW_Run() {
	return Map("request_id", "app-1", "steps", [Map("id", "s1")], "not_run", [])
}

_FRW_Summary() {
	return FieldReport_Summary([], [], [], Map("request_id", "app-1", "interrupted", false), "D:\z", Map())
}

_FRW_Logged(Lines, Needle) {
	for Line in Lines
		if InStr(Line, Needle, true)
			return true
	return false
}

_FRW_Construct(Effects, Ports) {
	return FieldReportProgress(Effects, 0, 0, Ports)
}

_FRW_Ownership() {
	Box := _FRW_Box()
	Effects := Map("open_folder", 1, "copy", 1, "issue", 1)
	Ports := Map("confirm_stop", 1, "reopen", 1, "raise", 1)
	for Name in ["open_folder", "copy", "issue"] {
		Less := Effects.Clone()
		Less.Delete(Name)
		AssertThrows(_FRW_Construct.Bind(Less, Ports), "without the effect " . Name)
	}
	for Name in ["confirm_stop", "reopen", "raise"] {
		Less := Ports.Clone()
		Less.Delete(Name)
		AssertThrows(_FRW_Construct.Bind(Effects, Less), "without the port " . Name)
	}
	AssertThrows(_FRW_Construct.Bind(Effects, "ports"), "ports that are no map")
	Progress := _FRW_New(Box)
	Progress.Attach(_FRW_Run())
	AssertThrows(() => Progress.Attach(_FRW_Run()), "one run")
	First := _FRW_Window(Box)
	Progress.Bind(First)
	AssertThrows(() => Progress.Bind(_FRW_Window(Box)), "one window")
	Progress.Detach(_FRW_Window(Box))
	AssertTrue(Progress.Window == First, "another window detaches nothing")
}
Test("field report progress: it refuses missing collaborators and a second owner", _FRW_Ownership)

_FRW_Pushes() {
	Box := _FRW_Box()
	Progress := _FRW_New(Box)
	AssertFalse(Progress.Running(), "no run yet")
	Progress.OnReady()
	AssertFalse(Progress.Ready, "a page is not up to date without a run")
	Progress.Attach(_FRW_Run())
	AssertTrue(Progress.Running())
	AssertFalse(Progress._Push("x"), "no window")
	Progress.Bind(_FRW_Window(Box))
	AssertFalse(Progress._Push("x"), "a page not loaded")
	Progress.OnReady()
	AssertTrue(Progress._Push("x"))
	Box.PushOk := 0
	AssertFalse(Progress._Push("x"), "a refused push")
	Progress.Finished(_FRW_Summary(), "r")
	AssertFalse(Progress.Running(), "an ended run")
	Progress.Started(Map("id", "s2"))
	AssertEqual("running", Progress.States["s2"])
	AssertEqual("s2", Box.Raised[1])
	Progress.Recorded("s2", "fail")
	AssertEqual("fail", Progress.States["s2"])
	Progress.Detach(Progress.Window)
	AssertFalse(Progress.Ready)
}
Test("field report progress: a message reaches only a loaded page", _FRW_Pushes)

_FRW_Cancel() {
	Box := _FRW_Box()
	Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Progress := _FRW_New(Box)
		AssertFalse(Progress._CancelRun(), "no run to cancel")
		AssertEqual(0, Box.Cancels)
		Progress.Attach(_FRW_Run())
		Box.CancelOk := 0
		Progress.Lost("because")
		AssertEqual(1, Box.Cancels)
		AssertFalse(_FRW_Logged(Lines, "its window is gone"), "a run that could not be cancelled is not told stopped")
		AssertTrue(_FRW_Logged(Lines, "The field report run could not be cancelled"))
		Box.CancelOk := 1
		Progress.Bind(_FRW_Window(Box))
		Progress.OnReady()
		Progress.Lost("because")
		AssertEqual(0, Progress.Window)
		AssertFalse(Progress.Ready)
		AssertTrue(_FRW_Logged(Lines, "The field report run stopped: its window is gone (because)."))
		Progress.OnClosed()
		AssertFalse(_FRW_Logged(Lines, "Field report window closed."), "no window to close")
	} finally
		LoggerClearTestSink()
}
Test("field report progress: a lost window stops the run and says so", _FRW_Cancel)

_FRW_Answers() {
	Box := _FRW_Box()
	Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Progress := _FRW_New(Box)
		Progress.Attach(_FRW_Run())
		Progress._Answered(false, false)
		AssertEqual(0, Box.Reopens, "continuing with the window open opens nothing")
		AssertTrue(_FRW_Logged(Lines, "The person kept the field report run going."))
		Progress._Answered(true, false)
		AssertEqual(1, Box.Reopens)
		AssertEqual(0, Box.Cancels)
		AssertTrue(_FRW_Logged(Lines, "Field report window opened again; the run goes on."))
		Box.ReopenRaises := true
		Progress._Answered(true, false)
		AssertEqual(1, Box.Cancels, "a raising reopen stops the run")
		AssertTrue(_FRW_Logged(Lines, "raised as it opened again: no window today"))
		AssertTrue(_FRW_Logged(Lines, "could not open again; the run stops."))
		AssertTrue(_FRW_Logged(Lines, "its window is gone (reopen_failed)."))
		Progress.Asking := true
		Progress._Answered(false, true)
		AssertFalse(Progress.Asking, "answered")
		AssertEqual(2, Box.Cancels, "stopping without a window cancels")
		AssertTrue(_FRW_Logged(Lines, "The person stopped the field report run from its window."))
		Progress.Finished(_FRW_Summary(), "r")
		Progress._Reopen()
		AssertEqual(2, Box.Reopens, "an ended run opens no window again")
	} finally
		LoggerClearTestSink()
}
Test("field report progress: each answer to the stop question", _FRW_Answers)

_FRW_ActionFailures() {
	Box := _FRW_Box()
	Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Progress := _FRW_New(Box)
		Progress.Attach(_FRW_Run())
		Progress.Bind(_FRW_Window(Box))
		Progress.OnReady()
		Before := Box.Pushed.Length
		Progress.OnAction(5)
		Progress.OnAction("Delete")
		AssertEqual(Before, Box.Pushed.Length)
		AssertEqual(0, Box.Effects.Length)
		AssertTrue(_FRW_Logged(Lines, "Refused a field report window message"))
		for Name in ["open_folder", "copy", "issue"] {
			Progress.OnAction(Name)
			AssertEqual('{"type":"action","action":"' . Name . '","ok":false}', Box.Pushed[Box.Pushed.Length],
				Name . " before the end")
		}
		AssertEqual(0, Box.Effects.Length, "nothing leaves before the end")
		AssertTrue(_FRW_Logged(Lines, "action 'open_folder' failed: the run has no results folder yet"))
		AssertTrue(_FRW_Logged(Lines, "action 'copy' failed: the run has no report yet"))
		Progress.OnAction("cancel")
		AssertEqual(1, Box.Cancels)
		AssertEqual(Before + 3, Box.Pushed.Length, "a done cancel is not answered")
		AssertThrows(() => Progress._Perform("zoom"), "no handler")
	} finally
		LoggerClearTestSink()
}
Test("field report progress: unknown and premature actions", _FRW_ActionFailures)

_FRW_ActionOutcomes() {
	Box := _FRW_Box()
	Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Progress := _FRW_New(Box)
		Progress.Attach(_FRW_Run())
		Progress.Bind(_FRW_Window(Box))
		Progress.OnReady()
		Progress.Finished(_FRW_Summary(), "the text")
		for Answer in [1, 0] {
			Box.Answer := Answer
			for Name in ["open_folder", "copy", "issue"] {
				Progress.OnAction(Name)
				AssertEqual('{"type":"action","action":"' . Name . '","ok":' . (Answer ? "true" : "false") . "}",
					Box.Pushed[Box.Pushed.Length])
			}
		}
		AssertEqual("open:D:\z|", Box.Effects[1])
		AssertEqual("copy:the text", Box.Effects[2])
		for Needle in ["Field report copy done.", "Field report copy refused.", "Field report issue form opened.",
				"The field report issue form could not be opened."]
			AssertTrue(_FRW_Logged(Lines, Needle), Needle)
		Before := Box.Pushed.Length
		Progress.OnAction("close")
		AssertEqual(1, Box.Closed)
		AssertEqual(0, Progress.Window)
		AssertEqual(Before, Box.Pushed.Length, "a done close is not answered")
		AssertEqual(0, Box.Asked.Length)
	} finally
		LoggerClearTestSink()
}
Test("field report progress: each button answers what its effect did", _FRW_ActionOutcomes)

_FRW_HostWindow() {
	Saved := FieldReportWindow.Current
	try {
		Window := FieldReportWindow()
		Evaluated := []
		Window.DefineProp("Eval", {Call: (Self, Script) => Evaluated.Push(Script)})
		AssertTrue(Window.Push('{"a":1}'))
		AssertEqual('if(window.receiveFieldReport)window.receiveFieldReport({"a":1})', Evaluated[1])
		Window.CloseRequested := true
		AssertFalse(Window.Push("x"), "a closing window takes nothing")
		Window.CloseRequested := false, Window.ResetDone := true
		AssertFalse(Window.Push("x"), "a reset window takes nothing")
		AssertEqual(1, Evaluated.Length)
		Calls := []
		Owner := {}
		Owner.DefineProp("Ping", {Call: (Self, Value) => Calls.Push(Value)})
		Window.Owner := Owner
		Window._Owned("Ping", "reset")
		Window.ResetDone := false, Window.CloseRequested := true
		Window._Owned("Ping", "closing")
		Window.CloseRequested := false
		Window._Owned("Ping", "live")
		Window.Owner := 0
		Window._Owned("Ping", "orphan")
		AssertEqual(1, Calls.Length)
		AssertEqual("live", Calls[1])
		FieldReportWindow.Current := 0
		AssertFalse(FieldReportWindow.BringToFront(), "nothing to bring")
		FieldReportWindow.Current := Window
		Window.ResetDone := true
		AssertFalse(FieldReportWindow.BringToFront())
		Window.Close()
		AssertEqual(0, FieldReportWindow.Current, "a closed window is no longer current")
		Other := FieldReportWindow(), Stale := FieldReportWindow()
		FieldReportWindow.Current := Other
		Stale.ResetDone := true
		Stale.Close()
		AssertTrue(FieldReportWindow.Current == Other, "a stale close keeps the newer window")
	} finally
		FieldReportWindow.Current := Saved
}
Test("field report progress: the host window pushes and owns only while live", _FRW_HostWindow)
