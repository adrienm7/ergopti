; tests/unit/shortcuts/engine/desktop/test_workflow_screen_replies.ahk

; ==============================================================================
; MODULE: Workflow Screen Replies
; DESCRIPTION:
; What shortcuts/engine/workflows/screen.ahk answers each screen step, over a
; vision double that keeps every callback until the test answers it: the value
; or the run reason of each reply, and nothing at all, no click included, once
; the step was canceled.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Deferred vision =================
; ============================================
; ============================================

; Every port records its call; its callback waits in World.Next for the test.
_TWSR_Screen(PollMs := 250) {
	World := { Calls: [], Next: 0, Now: 0, Timers: [], Canceled: 0, Results: [] }
	Keep(Name, Done, Args*) {
		World.Calls.Push(Map("name", Name, "args", Args))
		World.Next := Done
	}
	Vision := Map(
		"window_image", (Done) => Keep("window_image", Done),
		"capture", (Mode, Done) => Keep("capture", Done, Mode),
		"template", (Bytes, Key, Done) => Keep("template", Done, Key),
		"match", (Image, Templates, Done) => Keep("match", Done, Templates),
		"recognize", (Capture, Done) => Keep("recognize", Done, Capture),
		"save", (Capture, Done) => Keep("save", Done, Capture),
		"click", (X, Y, Button, Done) => Keep("click", Done, X, Y, Button),
		"click_point", (Frame, Scale, Hit) => [Hit["x"], Hit["y"]],
		"find_text", (Words, Targets) => (World.Calls.Push(Map("name", "find_text", "args", [Targets])),
			Words.Length ? [Map("x", 7, "y", 9)] : []),
		"after", (Ms, Fn) => (World.Timers.Push(Fn), () => World.Canceled += 1),
		"now_ms", () => World.Now)
	World.Screen := WorkflowScreen(Vision, Map("catalogue", WorkflowCatalogue(), "poll_ms", PollMs,
		"text_max_distance", 3, "threshold", 0.75))
	World.Done := (Result) => World.Results.Push(Result)
	return World
}

; Answers the pending vision call.
_TWSR_Reply(World, Args*) {
	Pending := World.Next
	World.Next := 0
	Pending.Call(Args*)
}

_TWSR_Names(World) {
	Out := ""
	for Call in World.Calls
		Out .= (Out == "" ? "" : ",") . Call["name"]
	return Out
}

_TWSR_Image() {
	return Map("frame", 1, "scale", 1)
}

_TWSR_Workflow(Data := "iVBORyBmYWtl") {
	return Map("id", "w", "images", Map("pic", Data))
}

_TWSR_PictureTarget() {
	return Map("type", "image", "image", "pic")
}

_TWSR_TextTarget() {
	return Map("type", "text", "text", "OK")
}

_TWSR_Failed(World, Reason, Label := "") {
	AssertEqual(1, World.Results.Length, Label)
	AssertEqual(false, World.Results[1]["ok"], Label)
	AssertEqual(Reason, World.Results[1]["reason"], Label)
}




; ============================================
; ============================================
; ======= 2/ Construction and text ===========
; ============================================
; ============================================

_TWSR_Refusal(Vision, Options, Message, What) {
	try WorkflowScreen(Vision, Options)
	catch ValueError as Err {
		AssertEqual(Message, Err.Message)
		AssertContains(Err.What, What)
		return
	}
	Assert(false, "accepted: " . Message)
}

_TWSR_Construction() {
	global WORKFLOW_SCREEN_PORTS
	Vision := Map()
	for Name in WORKFLOW_SCREEN_PORTS
		Vision[Name] := (*) => 0
	Catalogue := WorkflowCatalogue()
	Partial := Vision.Clone()
	Partial.Delete("now_ms")
	_TWSR_Refusal(Partial, Map("catalogue", Catalogue, "poll_ms", 1),
		"Workflow screen steps needs the port now_ms.", "__New")
	for Options in [0, Map("poll_ms", 1)]
		_TWSR_Refusal(Vision, Options, "Workflow screen steps need the catalogue.", "__New")
	AssertThrows(() => WorkflowScreen(Vision, Map("catalogue", Catalogue)), "no interval at all")
	for Options in [Map("catalogue", Catalogue, "poll_ms", "5 ms"),
			Map("catalogue", Catalogue, "poll_ms", 0), Map("catalogue", Catalogue, "poll_ms", -1)]
		_TWSR_Refusal(Vision, Options, "Workflow screen steps need a poll interval.", "__New")
	AssertTrue(IsObject(WorkflowScreen(Vision, Map("catalogue", Catalogue, "poll_ms", 1))), "one millisecond polls")
}
Test("workflow screen replies: a screen without a port or an interval is refused (workflow-screen)",
	_TWSR_Construction)

_TWSR_Word(Text, Line) {
	return Map("text", Text, "line", Line)
}

_TWSR_WordsText() {
	AssertEqual("", WorkflowScreenWordsText([]), "no word reads as nothing")
	AssertEqual("one", WorkflowScreenWordsText([_TWSR_Word("one", 1)]))
	AssertEqual("a b`nc`nd", WorkflowScreenWordsText([_TWSR_Word("a", 1), _TWSR_Word("b", 1), _TWSR_Word("c", 2),
		_TWSR_Word("d", 3)]))
	AssertEqual("a", WorkflowScreenWordsText([_TWSR_Word("a", 1), _TWSR_Word("", 2)]), "an empty last line adds none")
}
Test("workflow screen replies: words read as their lines (workflow-screen)", _TWSR_WordsText)

_TWSR_AnswerOnce() {
	Seen := [], Stopped := []
	Guard := WorkflowScreenAnswer((Result) => Seen.Push(Result))
	Guard.Answer(1)
	Guard.Answer(2)
	AssertEqual(1, Seen.Length, "a step is answered once")
	Guard.Cancel()
	Guard := WorkflowScreenAnswer((Result) => Seen.Push(Result))
	Guard.Pending := () => Stopped.Push(1)
	Guard.Cancel()
	Guard.Cancel()
	Guard.Answer(3)
	AssertEqual(1, Stopped.Length, "the pending poll is stopped once")
	AssertEqual(1, Seen.Length, "a canceled step is not answered")
}
Test("workflow screen replies: an answer is given once and never after a cancel (workflow-screen)", _TWSR_AnswerOnce)




; ============================================
; ============================================
; ======= 3/ Replies =========================
; ============================================
; ============================================

; Runs a click_target on an image up to the port named Stage.
_TWSR_ClickUpTo(World, Stage) {
	Cancel := World.Screen.click_target(Map("target", _TWSR_PictureTarget(), "button", "right"), World.Done,
		_TWSR_Workflow())
	if Stage == "window_image"
		return Cancel
	_TWSR_Reply(World, _TWSR_Image())
	if Stage == "template"
		return Cancel
	_TWSR_Reply(World, Map())
	return Cancel
}

_TWSR_ImageClick() {
	World := _TWSR_Screen()
	_TWSR_ClickUpTo(World, "match")
	Template := World.Calls[3]["args"][1][1]
	AssertEqual("workflow_image", Template["id"])
	AssertEqual(0.75, Template["threshold"], "a template without a threshold takes the registry's")
	_TWSR_Reply(World, [Map("x", 11, "y", 12)], Map())
	Click := World.Calls[4]["args"]
	AssertEqual(11, Click[1])
	AssertEqual(12, Click[2])
	AssertEqual("right", Click[3], "the step's own button")
	_TWSR_Reply(World, false)
	_TWSR_Failed(World, "step_failed", "a refused click fails the step")
	World := _TWSR_Screen()
	_TWSR_ClickUpTo(World, "template")
	_TWSR_Reply(World, Map("threshold", 0.5))
	AssertEqual(0.5, World.Calls[3]["args"][1][1]["threshold"], "a template keeps its own threshold")
}
Test("workflow screen replies: an image is matched and clicked with its button (workflow-screen)", _TWSR_ImageClick)

_TWSR_CanceledClick() {
	for Stage, Reply in Map("window_image", [_TWSR_Image()], "template", [Map()],
			"match", [[Map("x", 1, "y", 1)], Map()]) {
		World := _TWSR_Screen()
		Cancel := _TWSR_ClickUpTo(World, Stage)
		Made := World.Calls.Length
		Cancel.Call()
		_TWSR_Reply(World, Reply*)
		AssertEqual(Made, World.Calls.Length, "nothing is asked after a cancel during " . Stage)
		AssertEqual(0, World.Results.Length, Stage)
	}
	World := _TWSR_Screen()
	Cancel := World.Screen.click_target(Map("target", _TWSR_TextTarget()), World.Done, _TWSR_Workflow())
	_TWSR_Reply(World, _TWSR_Image())
	Cancel.Call()
	_TWSR_Reply(World, [_TWSR_Word("OK", 1)])
	AssertEqual("window_image,recognize", _TWSR_Names(World), "a canceled reading clicks nothing")
}
Test("workflow screen replies: a canceled click asks and clicks nothing more (workflow-screen)", _TWSR_CanceledClick)

_TWSR_ServiceRefusals() {
	Reason := "capture_permission_missing"
	for Stage in ["window_image", "template", "match"] {
		World := _TWSR_Screen()
		_TWSR_ClickUpTo(World, Stage)
		if Stage == "match"
			_TWSR_Reply(World, [], Map("workflow_image", Reason))
		else
			_TWSR_Reply(World, 0, Reason)
		_TWSR_Failed(World, "screen_permission_missing", Stage)
	}
	World := _TWSR_Screen()
	World.Screen.wait_for(Map("target", _TWSR_TextTarget(), "timeout_ms", 1000), World.Done, _TWSR_Workflow())
	_TWSR_Reply(World, _TWSR_Image())
	_TWSR_Reply(World, 0, Reason)
	_TWSR_Failed(World, "screen_permission_missing", "a refused reading ends the wait")
	AssertEqual(0, World.Timers.Length, "without polling again")
}
Test("workflow screen replies: a refusal of the service is the step's reason (workflow-screen)", _TWSR_ServiceRefusals)

_TWSR_TextSearch() {
	World := _TWSR_Screen()
	World.Screen.visible(Map("condition", Map("target", _TWSR_TextTarget())), World.Done, _TWSR_Workflow())
	Image := _TWSR_Image()
	_TWSR_Reply(World, Image)
	Capture := World.Calls[2]["args"][1]
	AssertTrue(Capture["image"] == Image)
	AssertEqual("sparse", Capture["layout"])
	_TWSR_Reply(World, [_TWSR_Word("OK", 1)])
	Target := World.Calls[3]["args"][1][1]
	AssertEqual("workflow_text", Target["id"])
	AssertEqual("OK", Target["variants"][1])
	AssertEqual(3, Target["max_distance"], "the registry's text distance")
	AssertEqual(true, World.Results[1]["ok"])
	AssertEqual(true, World.Results[1]["value"])
}
Test("workflow screen replies: a text is looked for in the words of the window (workflow-screen)", _TWSR_TextSearch)

_TWSR_BadImages() {
	for Workflow in [Map("id", "w"), Map("id", "w", "images", Map()), _TWSR_Workflow(""), _TWSR_Workflow(5),
			Map("id", "w", "images", 0)] {
		World := _TWSR_Screen()
		World.Screen.visible(Map("condition", Map("target", _TWSR_PictureTarget())), World.Done, Workflow)
		Message := ""
		try _TWSR_Reply(World, _TWSR_Image())
		catch ValueError as Err {
			Message := Err.Message
			AssertContains(Err.What, "FindIn")
		}
		AssertEqual("A validated workflow names only its own images.", Message)
		AssertEqual("window_image", _TWSR_Names(World), "no template is made of it")
	}
	World := _TWSR_Screen()
	World.Screen.visible(Map("condition", Map("target", _TWSR_PictureTarget())), World.Done, _TWSR_Workflow("!!!!"))
	_TWSR_Reply(World, _TWSR_Image())
	_TWSR_Failed(World, "screen_read_failed", "bytes that do not decode")
	AssertEqual("window_image", _TWSR_Names(World))
}
Test("workflow screen replies: a missing or unreadable image is refused (workflow-screen)", _TWSR_BadImages)

_TWSR_PollsToItsDeadline() {
	World := _TWSR_Screen(250)
	World.Screen.wait_for(Map("target", _TWSR_TextTarget(), "timeout_ms", 500), World.Done, _TWSR_Workflow())
	Looks := 0
	loop 5 {
		_TWSR_Reply(World, _TWSR_Image())
		_TWSR_Reply(World, [])
		Looks += 1
		if World.Results.Length
			break
		World.Now += 250
		World.Timers[World.Timers.Length].Call()
	}
	AssertEqual(3, Looks, "a look at 0, 250 and 500 ms")
	_TWSR_Failed(World, "text_not_found")
}
Test("workflow screen replies: wait_for looks up to its very timeout (workflow-screen)", _TWSR_PollsToItsDeadline)

_TWSR_CancelReturned() {
	Steps := Map("visible", Map("condition", Map("target", _TWSR_TextTarget())),
		"click_target", Map("target", _TWSR_TextTarget()), "capture", Map("mode", "full"), "ocr", Map("mode", "full"))
	for Name, Effect in Steps {
		World := _TWSR_Screen()
		Cancel := World.Screen.%Name%(Effect, World.Done, _TWSR_Workflow())
		Cancel.Call()
		_TWSR_Reply(World, 0, "capture_refused")
		AssertEqual(0, World.Results.Length, Name)
	}
}
Test("workflow screen replies: each step gives back its cancel (workflow-screen)", _TWSR_CancelReturned)

_TWSR_CaptureSteps() {
	for Name in ["capture", "ocr"] {
		World := _TWSR_Screen()
		World.Screen.%Name%(Map("mode", "full"), World.Done)
		_TWSR_Reply(World, 0, "capture_permission_missing")
		_TWSR_Failed(World, "screen_permission_missing", Name)
		World := _TWSR_Screen()
		Cancel := World.Screen.%Name%(Map("mode", "full"), World.Done)
		Cancel.Call()
		_TWSR_Reply(World, Map())
		AssertEqual("capture", _TWSR_Names(World), "a canceled capture is neither read nor saved")
		World := _TWSR_Screen()
		World.Screen.%Name%(Map("mode", "full"), World.Done)
		_TWSR_Reply(World, Map())
		_TWSR_Reply(World, 0, "capture_permission_missing")
		_TWSR_Failed(World, "screen_permission_missing", Name . " after the capture")
	}
	World := _TWSR_Screen()
	World.Screen.ocr(Map("mode", "full"), World.Done)
	_TWSR_Reply(World, Map())
	_TWSR_Reply(World, [_TWSR_Word("seen", 1)])
	AssertEqual(true, World.Results[1]["ok"])
	AssertEqual("seen", World.Results[1]["value"])
}
Test("workflow screen replies: capture and ocr answer their value or the refusal (workflow-screen)", _TWSR_CaptureSteps)
