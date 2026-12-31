; tests/fixtures/platform_child_screen_vision_reports.ahk

; ==============================================================================
; MODULE: Screen Vision Reports Fixture
; DESCRIPTION:
; What a fresh service holds, what platform/system/vision/screen_vision.ahk logs and
; answers at each refusal, and its bounds to the millisecond, over the stubbed
; worker. A scenario writes nothing when every check holds.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_screen_vision.ahk
#Include %A_LineFile%\..\platform_child_screen_vision_worker.ahk

global READY := '{"ok":true,"capture":{"ok":true},"ocr":{"ok":true}}'

_SVR_Start(Json := READY) {
	_SVL_Reset()
	AssertTrue(ScreenVisionInit())
	_SVL_Ready(Json)
}

_SVR_Said(Line, Fn) {
	Text := _SVL_Logged(Fn)
	AssertTrue(InStr(Text, Line . "`n", true) > 0, "expected « " . Line . " » in: " . Text)
	return Text
}

_SVR_Message(Fn) {
	try Fn.Call()
	catch as Err
		return Err.Message
	return "nothing raised"
}

_SVR_Reply(Number, Json) {
	Path := ScreenVisionOwner.queue . "\" . Format("{:08}", Number) . ".res.json"
	FileAppend(Json, Path, "UTF-8-RAW")
	_ScreenVisionPoll()
	AssertFalse(FileExist(Path) != "", "an answer that was read is removed")
	AssertEqual(0, ScreenVisionOwner.pending.Count, "and waited for no more")
}

_SVR_Fresh() {
	for Name, Value in Map("state", "stopped", "queue", "", "counter", 0, "ready", 0, "started", 0, "spawn_fn", 0,
			"handle", 0, "polling", false)
		AssertEqual(Value, ScreenVisionOwner.%Name%, Name)
	AssertEqual("", _SVL_Logged(ScreenVisionStop), "nothing to stop, nothing to say")
}

_SVR_StartReports() {
	_SVL_Reset()
	try {
		for Id in ["4294967", "4294963"] {
			DirCreate(_SVL_Root() . Id)
			FileAppend("p", _SVL_Root() . Id . "\capture-1.png")
			ScreenVisionOwner.pending["left"] := 1
			Text := _SVR_Said("start ScreenVision Starting the screen vision worker.", ScreenVisionInit)
			AssertTrue(InStr(Text, "info ScreenVision Removed 1 stale queue folder(s) left by earlier runs.") > 0, Text)
			AssertTrue(InStr(Text, "success ScreenVision Screen vision worker started; waiting for its readiness.") > 0, Text)
			AssertFalse(DirExist(_SVL_Root() . Id) != "", "a dead queue goes with its captures")
			AssertEqual(0, ScreenVisionOwner.pending.Count, "a start waits for no earlier call")
			AssertEqual("The screen vision service is already initialized.", _SVR_Message(ScreenVisionInit))
			_SVR_Said("info ScreenVision Screen vision worker stopped.", ScreenVisionStop)
		}
		Broken(*) {
			throw Error("no powershell")
		}
		_SVL_Reset(Broken)
		_SVR_Said("error ScreenVision The worker could not be started: no powershell.", ScreenVisionInit)
		_SVL_Reset((*) => 0)
		_SVR_Said("error ScreenVision The screen vision worker refused to start.", ScreenVisionInit)
		_SVL_Reset()
		DirDelete(EnvGet("SVF_CACHE"), true)
		FileAppend("a file, not a folder", EnvGet("SVF_CACHE"))
		Text := _SVL_Logged(ScreenVisionInit)
		AssertTrue(InStr(Text, "error ScreenVision The queue folder cannot be prepared: ") > 0, Text)
		FileDelete(EnvGet("SVF_CACHE"))
	} finally _SVL_Finish()
}

; A service that failed before it had a queue: its stop touches no file.
_SVR_StopWithoutQueue() {
	SetWorkingDir(A_Temp)
	Written := []
	try {
		Missing := _ScreenVisionWorkerFiles()[2]
		FileDelete(Missing)
		_SVL_Reset()
		_SVR_Said("error ScreenVision The bundle lacks " . Missing . "; screen vision is unavailable.", ScreenVisionInit)
		ScreenVisionOwner.queue := ""
		AssertEqual("The screen vision service is not initialized.", _SVR_Message(ScreenVisionCacheDir),
			"a service without a queue has no folder")
		; The write is recorded here and not looked for on the disk: "\stop" is one path for
		; every process of the machine, so another run could leave it there. The checks below
		; report through FileAppend, so it is itself again before them.
		FileAppend.DefineProp("Call", {Call: (Self, Content, Path, *) => Written.Push(Path)})
		try Text := _SVL_Logged(ScreenVisionStop)
		finally FileAppend.DeleteProp("Call")
		AssertEqual(0, Written.Length, "no stop file at the root of the drive")
		AssertEqual("info ScreenVision Screen vision worker stopped.`n", Text)
	} finally _SVL_Finish()
}

_SVR_Readiness() {
	try {
		_SVL_Reset()
		ScreenVisionInit()
		_SVR_Said("info ScreenVision Screen vision worker ready: capture ready, ocr langue absente à installer.",
			() => _SVL_Ready('{"ok":true,"capture":{"ok":true},"ocr":{"ok":false,"reason":"langue absente à installer"}}'))
		AssertEqual("", _SVL_Logged(_ScreenVisionPoll), "a service that is ready is not told so again")
		ScreenVisionStop()
		AssertEqual(0, ScreenVisionOwner.ready, "a stop forgets what worked")
		_SVR_Start('{"ok":false,"reason":"graphics_capture_missing"}')
		Capture := ScreenVisionAvailability()["capture"]
		AssertEqual(false, Capture["ok"])
		AssertEqual("graphics_capture_missing", Capture["reason"])
		Answers := []
		ScreenVisionImport("a", "b", (Answer, Reason) => Answers.Push([Answer, Reason]))
		AssertEqual(1, Answers.Length, "a failed service answers at once")
		AssertEqual(0, Answers[1][1])
		AssertEqual("graphics_capture_missing", Answers[1][2])
		ScreenVisionOwner.ready := 0
		ScreenVisionImport("a", "b", (Answer, Reason) => Answers.Push([Answer, Reason]))
		AssertEqual("capture_unavailable", Answers[2][2], "and gives a reason when nobody told one")
		ScreenVisionStop()
		AssertEqual("The screen vision service is not initialized.", _SVR_Message(ScreenVisionImport.Bind("a", "b", 0)))
		AssertEqual("The screen vision service is not initialized.", _SVR_Message(ScreenVisionCacheDir))
		AssertEqual("The screen vision service is not initialized.", _SVR_Message(ScreenVisionAvailability))
	} finally _SVL_Finish()
}

; What Check(Now) answers within one tick of the clock, Now being that tick.
_SVR_WithinOneTick(Check) {
	loop 10000 {
		Now := A_TickCount
		Answer := Check(Now)
		if (A_TickCount == Now)
			return Answer
	}
	throw Error("the clock never stood still")
}

_SVR_Bounds() {
	try {
		AtTheLimit(Now) {
			_SVL_Reset()
			ScreenVisionInit()
			ScreenVisionOwner.started := A_TickCount - TimingsGet("screen_vision", "worker_start_timeout_ms")
			Asked := A_TickCount
			_ScreenVisionPoll()
			return Asked == A_TickCount ? ScreenVisionOwner.state : "the clock moved"
		}
		loop {
			State := AtTheLimit(0)
		} until State != "the clock moved"
		AssertEqual("starting", State, "the whole time allowed is allowed")
		ScreenVisionOwner.started := A_TickCount - TimingsGet("screen_vision", "worker_start_timeout_ms") - 1
		_SVR_Said("error ScreenVision The screen vision worker did not become ready in time.", _ScreenVisionPoll)
		_SVR_Start()
		Waiting(Now) {
			ScreenVisionOwner.pending["x"] := Map("callback", (*) => 0, "op", "import", "deadline", Now)
			_ScreenVisionPoll()
			return ScreenVisionOwner.pending.Count
		}
		AssertEqual(1, _SVR_WithinOneTick(Waiting), "a call is late after its deadline, not at it")
	} finally _SVL_Finish()
}

_SVR_PollTimer() {
	global Timers
	_SVR_Start()
	try {
		AssertFalse(ScreenVisionOwner.polling, "an idle service does not poll")
		Timers := ""
		_ScreenVisionArmPoll(false)
		AssertEqual("", Timers, "a poll that is off stays as it is")
		ScreenVisionImport("a", "b", (*) => 0)
		AssertTrue(ScreenVisionOwner.polling, "a call is waited for")
		ScreenVisionImport("c", "d", (*) => 0)
		AssertEqual("25 ", Timers, "an armed poll keeps its period")
		_ScreenVisionArmPoll(false)
		AssertEqual("25 0 ", Timers)
	} finally _SVL_Finish()
}

_SVR_Answers() {
	_SVR_Start()
	try {
		Heard := []
		Collect(Answer, Reason) {
			Heard.Push([Answer, Reason])
		}
		Final := ScreenVisionOwner.queue . "\00000001.req.json"
		FileAppend("left over", Final)
		ScreenVisionCaptureWindow(5, Collect)
		AssertEqual("capture", JsonParse(FileRead(Final, "UTF-8"))["op"], "a request replaces a file of its name")
		_SVR_Reply(1, '{"ok":false,"reason":"window_minimized"}')
		AssertEqual(0, Heard[1][1], "no image")
		AssertEqual("window_minimized", Heard[1][2])
		ScreenVisionImport("é.bmp", "b", Collect)
		AssertEqual("é.bmp", JsonParse(FileRead(ScreenVisionOwner.queue . "\00000002.req.json", "UTF-8"))["path"])
		_SVR_Reply(2, '{"ok":false,"reason":"refusé"}')
		AssertEqual(0, Heard[2][1])
		AssertEqual("refusé", Heard[2][2], "an answer is read as the worker wrote it")
		Old := ScreenVisionOwner.queue . "\capture-1.png"
		FileAppend("p", Old)
		ScreenVisionCaptureWindow(5, Collect)
		_SVR_Reply(3, '{"ok":true,"width":1,"height":1,"scale":1,"frame":{},"source":"'
			. StrReplace(ScreenVisionOwner.queue, "\", "\\") . '\\capture-4.png"}')
		AssertFalse(FileExist(Old) != "", "a new capture retires those past the window")
		ScreenVisionImport("a", "b", Collect)
		ScreenVisionOwner.pending["00000004"]["callback"] := Collect
		_SVL_Worker.spawned[1].done.Call(1)
		AssertEqual(0, Heard[4][1], "a dead worker answers nothing")
	} finally _SVL_Finish()
	_SVR_Start()
	try {
		DirDelete(ScreenVisionOwner.queue, true)
		Text := _SVL_Logged(() => ScreenVisionImport("a", "b", (*) => 0))
		AssertTrue(InStr(Text, "error ScreenVision A screen vision request could not be queued: ") > 0, Text)
	} finally _SVL_Finish()
}

_SVR_Scan() {
	_SVR_Start()
	try {
		Scans := []
		Targets := [Map("id", "t", "variants", ["Hi"], "max_distance", 0)]
		ScreenVisionScanWindow(8, Map("templates", [Map("id", "a", "path", "a.png")], "options", Map("threshold", 0.5),
			"text_targets", Targets, "ocr", Map()), (Result, Reason) => Scans.Push(Result))
		Sent := JsonParse(FileRead(ScreenVisionOwner.queue . "\00000001.req.json", "UTF-8"))
		AssertEqual("a.png", Sent["templates"][1]["path"])
		AssertEqual(0.5, Sent["options"]["threshold"])
		_SVR_Reply(1, '{"ok":true,"width":9,"height":8,"scale":1,"frame":{},"hits":[],"refused":{},"words":[{"text":"Hi"}]}')
		AssertEqual(1, Scans[1]["text_hits"][1]["words"], "the words the worker read are searched")
	} finally _SVL_Finish()
}

ChildMain(Map("fresh", _SVR_Fresh, "start", _SVR_StartReports, "queueless", _SVR_StopWithoutQueue,
	"readiness", _SVR_Readiness, "bounds", _SVR_Bounds, "timer", _SVR_PollTimer, "answers", _SVR_Answers,
	"scan", _SVR_Scan))
