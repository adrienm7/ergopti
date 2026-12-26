; tests/unit/shortcuts/engine/workflows/test_effects_vision.ahk

; ==============================================================================
; MODULE: User Workflow Vision Ports (Windows)
; DESCRIPTION:
; Drives the Windows vision ports of workflows/engine/effects.ahk over the
; screen vision service with a private queue folder and no worker: each
; request is read as the worker would read it, answered with a file, and the
; port's answer is what the screen steps receive.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Harness =========================
; ============================================
; ============================================

; Runs Body against a ready service whose queue is a private folder.
_A5V_WithService(Body) {
	static Count := 0
	Count += 1
	Saved := { State: ScreenVisionOwner.state, Queue: ScreenVisionOwner.queue, Pending: ScreenVisionOwner.pending,
		Ready: ScreenVisionOwner.ready, Started: AutoClickOwner.vision_started }
	Queue := A_Temp . "\a5_workflow_vision_" . ProcessExist() . "_" . Count
	DirCreate(Queue)
	ScreenVisionOwner.state := "ready", ScreenVisionOwner.queue := Queue, ScreenVisionOwner.pending := Map()
	ScreenVisionOwner.ready := Map("ok", true)
	AutoClickOwner.vision_started := true
	try Body.Call(Queue)
	finally {
		ScreenVisionOwner.pending := Map()
		_ScreenVisionPoll()
		ScreenVisionOwner.state := Saved.State, ScreenVisionOwner.queue := Saved.Queue
		ScreenVisionOwner.pending := Saved.Pending, ScreenVisionOwner.ready := Saved.Ready
		AutoClickOwner.vision_started := Saved.Started
		try DirDelete(Queue, true)
	}
}

; The one queued request, decoded, then removed. @returns {Object} Id, Body.
_A5V_Request(Queue) {
	Found := []
	loop files, Queue . "\*.req.json"
		Found.Push(A_LoopFileFullPath)
	AssertEqual(1, Found.Length, "one request is queued")
	Body := JsonParse(FileRead(Found[1], "UTF-8"))
	SplitPath(Found[1], &Name)
	FileDelete(Found[1])
	return { Id: StrReplace(Name, ".req.json", ""), Body: Body }
}

; Answers a request as the worker does, then lets the service read it.
_A5V_Reply(Queue, Request, Json) {
	FileAppend(Json, Queue . "\" . Request.Id . ".res.json", "UTF-8-RAW")
	_ScreenVisionPoll()
}

_A5V_ImageJson() {
	return '{"ok":true,"width":4,"height":3,"scale":1,"frame":{"x":0,"y":0,"width":4,"height":3},"source":"C:\\s.png"}'
}




; ============================================
; ============================================
; ======= 2/ Captures ========================
; ============================================
; ============================================

_A5V_FullAndWindow() {
	_A5V_WithService(_A5V_FullBody)
}
_A5V_FullBody(Queue) {
	Answers := []
	Done := (Value, Reason := "") => Answers.Push([Value, Reason])
	_WorkflowCapture("full", Done)
	Request := _A5V_Request(Queue)
	Bounds := MCGetMonitorBounds(1)
	AssertEqual("capture", Request.Body["op"])
	AssertEqual(Bounds["left"], Request.Body["rect"]["x"], "the primary monitor")
	AssertEqual(Bounds["top"], Request.Body["rect"]["y"])
	AssertEqual(Bounds["right"] - Bounds["left"], Request.Body["rect"]["width"])
	AssertEqual(Bounds["bottom"] - Bounds["top"], Request.Body["rect"]["height"])
	_A5V_Reply(Queue, Request, _A5V_ImageJson())
	AssertEqual(1, Answers.Length)
	AssertEqual("C:\s.png", Answers[1][1]["image"]["source"], "the capture is handed back as an image")
	_WorkflowCapture("full", Done)
	_A5V_Reply(Queue, _A5V_Request(Queue), '{"ok":false,"reason":"capture_denied"}')
	AssertEqual(0, Answers[2][1])
	AssertEqual("capture_denied", Answers[2][2], "a refused capture keeps its reason")
	Window := Gui("+AlwaysOnTop", "a5 workflow capture")
	Window.Show("w100 h50")
	try {
		WinActivate(Window.Hwnd)
		AssertTrue(_A5P_Wait(() => WinActive("ahk_id " . Window.Hwnd) != 0))
		_WorkflowCapture("window", Done)
		Request := _A5V_Request(Queue)
		AssertEqual(Window.Hwnd, Request.Body["window_id"], "the front window is captured")
		_A5V_Reply(Queue, Request, _A5V_ImageJson())
		AssertEqual(4, Answers[3][1]["image"]["width"])
		; The port of the screen steps answers the image itself.
		_WorkflowWindowImage(Done)
		_A5V_Reply(Queue, _A5V_Request(Queue), _A5V_ImageJson())
		AssertEqual(3, Answers[4][1]["height"])
	} finally Window.Destroy()
}
Test("workflow vision: a full or window capture asks the service for it (a5-vision)", _A5V_FullAndWindow)

_A5V_Region() {
	_A5V_WithService(_A5V_RegionBody)
}
_A5V_RegionBody(Queue) {
	Answers := []
	Done := (Value, Reason := "") => Answers.Push([Value, Reason])
	_WorkflowCapture("region", Done)
	AssertTrue(IsObject(RegionSelectOwner.overlay), "the selection overlay is up")
	AssertEqual(0, Answers.Length)
	_WorkflowCapture("region", Done)
	AssertEqual(1, Answers.Length, "a second selection is refused while one is open")
	AssertEqual(0, Answers[1][1])
	AssertEqual("capture_refused", Answers[1][2])
	_RegionSelectEnd(Map("x", 1, "y", 2, "width", 30, "height", 40), "")
	Request := _A5V_Request(Queue)
	AssertEqual(30, Request.Body["rect"]["width"], "the drawn rectangle is captured")
	_A5V_Reply(Queue, Request, _A5V_ImageJson())
	AssertEqual("C:\s.png", Answers[2][1]["image"]["source"])
	_WorkflowCapture("region", Done)
	_RegionSelectEnd(0, "cancelled")
	AssertEqual(0, Answers[3][1], "a canceled selection is refused")
	AssertEqual("capture_refused", Answers[3][2])
}
Test("workflow vision: a region capture waits for the drawn rectangle (a5-vision)", _A5V_Region)




; ============================================
; ============================================
; ======= 3/ Templates, match, text ==========
; ============================================
; ============================================

_A5V_Template() {
	_A5V_WithService(_A5V_TemplateBody)
}
_A5V_TemplateBody(Queue) {
	Bytes := Buffer(5, 0x41), Other := Buffer(5, 0x42)
	Bytes.Size := 5
	NumPut("UInt", ProcessExist(), Bytes)
	NumPut("UInt", ProcessExist(), Other)
	Paths := []
	Done := (Value, Reason := "") => Paths.Push(IsObject(Value) ? Value["path"] : Reason)
	ScreenVisionOwner.state := "stopped"
	Log := _A5P_Log(() => _WorkflowTemplate(Bytes, "k", Done))
	ScreenVisionOwner.state := "ready"
	AssertEqual("template_unreadable", Paths[1], "an image that cannot be written is refused")
	AssertContains(Log, "could not be written as a template (Error)")
	_WorkflowTemplate(Bytes, "k", Done)
	_WorkflowTemplate(Bytes, "k", Done)
	_WorkflowTemplate(Other, "k2", Done)
	AssertEqual(1, InStr(Paths[2], Queue . "\workflow_template_"), "a private file of the service")
	AssertEqual(".png", SubStr(Paths[2], -4))
	AssertEqual(Paths[2], Paths[3], "one image is written once")
	AssertTrue(Paths[4] != Paths[2], "another image gets its own file")
	Read := FileRead(Paths[2], "RAW")
	AssertEqual(5, Read.Size, "with the image's bytes")
	AssertEqual(0x41, NumGet(Read, 4, "UChar"))
}
Test("workflow vision: an embedded image becomes one private template file (a5-vision)", _A5V_Template)

_A5V_MatchAndRead() {
	_A5V_WithService(_A5V_MatchBody)
}
_A5V_MatchBody(Queue) {
	Saved := WorkflowsModule.Matcher
	try {
		WorkflowsModule.Matcher := Map("threshold", 0.5)
		Hits := []
		_WorkflowMatch(Map("source", "C:\i.png"), [Map("id", "t", "path", "C:\t.png")],
			(Found, Refused) => Hits.Push([Found, Refused]))
		Request := _A5V_Request(Queue)
		AssertEqual("match", Request.Body["op"])
		AssertEqual("C:\i.png", Request.Body["source"])
		AssertEqual(0.5, Request.Body["options"]["threshold"], "with the matcher's defaults")
		_A5V_Reply(Queue, Request, '{"ok":true,"hits":[{"id":"t"}],"refused":{}}')
		AssertEqual("t", Hits[1][1][1]["id"])
	} finally WorkflowsModule.Matcher := Saved
	Words := []
	Done := (Found, Reason := "") => Words.Push(Found)
	Rows := [[Map("image", Map("source", "C:\i.png")), "C:\i.png", "block"],
		[Map("path", "C:\p.png", "layout", "sparse"), "C:\p.png", "sparse"]]
	for Row in Rows {
		_WorkflowRecognize(Row[1], Done)
		Request := _A5V_Request(Queue)
		AssertEqual("ocr", Request.Body["op"])
		AssertEqual(Row[2], Request.Body["source"])
		AssertEqual(Row[3], Request.Body["ocr"]["layout"], "a block unless the search says sparse")
		_A5V_Reply(Queue, Request, '{"ok":true,"words":[{"text":"w"}]}')
		AssertEqual("w", Words[Words.Length][1]["text"])
	}
}
Test("workflow vision: matching and reading go to the service (a5-vision)", _A5V_MatchAndRead)

_A5V_SaveAndPoints() {
	Saved := []
	Done := (Value) => Saved.Push(Value)
	_WorkflowSave(Map("path", "C:\p.png", "image", Map("source", "C:\other.png")), Done)
	_WorkflowSave(Map("image", Map("source", "C:\s.png")), Done)
	AssertEqual("C:\p.png", Saved[1], "a capture's file is the step's value")
	AssertEqual("C:\s.png", Saved[2])
	Hit := Map("x", 10, "y", 20, "width", 8, "height", 6)
	Point := _WorkflowClickPoint(Map("x", 100, "y", 200), 2, Hit)
	AutoClickClickPoint(100, 200, 2, { X: 10, Y: 20, Width: 8, Height: 6 }, &X, &Y)
	AssertEqual(2, Point.Length)
	AssertEqual(X, Point[1])
	AssertEqual(Y, Point[2])
}
Test("workflow vision: a capture saves as its file and a hit becomes a point (a5-vision)", _A5V_SaveAndPoints)

; The ports map the screen steps are built over.
_A5V_Ports() {
	Vision := _WorkflowVisionPorts()
	global WORKFLOW_SCREEN_PORTS
	for Name in WORKFLOW_SCREEN_PORTS
		AssertTrue(HasMethod(Vision[Name], "Call"), "the screen steps get their port " . Name)
	Before := A_TickCount
	Now := Vision["now_ms"].Call()
	AssertTrue(Now >= Before && Now <= A_TickCount, "now is the tick count")
	Saved := MCGetPos()
	Window := Gui("+AlwaysOnTop -Caption -DPIScale", "a5 workflow hit")
	try {
		Window.Show("x40 y40 w100 h100")
		WinActivate(Window.Hwnd)
		AssertTrue(_A5P_Wait(() => WinActive("ahk_id " . Window.Hwnd) != 0))
		WinGetClientPos(&X, &Y, , , Window.Hwnd)
		Clicked := []
		Vision["click"].Call(X + 30, Y + 31, "left", (Ok) => Clicked.Push(Ok))
		AssertEqual(1, Clicked[1], "a found target is clicked")
		AssertEqual(X + 30, MCGetPos()["x"])
		AssertEqual(Y + 31, MCGetPos()["y"])
	} finally {
		Window.Destroy()
		MCSetPos(Saved["x"], Saved["y"])
	}
}
Test("workflow vision: the screen steps get every Windows port (a5-vision)", _A5V_Ports)
