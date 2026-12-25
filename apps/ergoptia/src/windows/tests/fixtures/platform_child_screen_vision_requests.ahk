; tests/fixtures/platform_child_screen_vision_requests.ahk

; ==============================================================================
; MODULE: Screen Vision Requests Fixture
; DESCRIPTION:
; Requests scenarios of platform/system/vision/screen_vision.ahk over the stubbed
; worker of screen_vision.ahk. A scenario writes nothing when every check holds.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_screen_vision.ahk
#Include %A_LineFile%\..\platform_child_screen_vision_worker.ahk

; A ready service over the stubbed worker.
_SVQ_Start() {
	_SVL_Reset()
	ScreenVisionInit()
	_SVL_Ready('{"ok":true,"capture":{"ok":true},"ocr":{"ok":true}}')
}

_SVQ_Request(Number) => JsonParse(FileRead(ScreenVisionOwner.queue . "\" . Format("{:08}", Number) . ".req.json",
	"UTF-8"))

_SVQ_Reply(Number, Json) {
	FileAppend(Json, ScreenVisionOwner.queue . "\" . Format("{:08}", Number) . ".res.json", "UTF-8-RAW")
	_ScreenVisionPoll()
}

_SVQ_JsonIsWrittenByType() {
	AssertEqual('{"a":[1,2.5,"x"],"b":{}}', _ScreenVisionJson(Map("a", [1, 2.5, "x"], "b", Map())))
	AssertEqual('[]', _ScreenVisionJson([]))
	AssertEqual('"say \"hi\""', _ScreenVisionJson('say "hi"'))
	AssertEqual('7', _ScreenVisionJson(7))
	AssertEqual('"7"', _ScreenVisionJson("7"))
}

_SVQ_DeadlinesAllowForTheStart() {
	Limit := TimingsGet("screen_vision", "ocr_timeout_ms")
	Start := TimingsGet("screen_vision", "worker_start_timeout_ms")
	_SVL_Reset()
	try {
		ScreenVisionInit()
		Before := A_TickCount
		ScreenVisionImport("a", "b", (*) => 0)
		Deadline := ScreenVisionOwner.pending["00000001"]["deadline"]
		AssertTrue(Deadline >= Before + Limit + Start && Deadline <= A_TickCount + Limit + Start,
			"a starting worker is allowed its start")
		_SVL_Ready('{"ok":true,"capture":{"ok":true},"ocr":{"ok":true}}')
		Before := A_TickCount
		ScreenVisionImport("c", "d", (*) => 0)
		Deadline := ScreenVisionOwner.pending["00000002"]["deadline"]
		AssertTrue(Deadline >= Before + Limit && Deadline <= A_TickCount + Limit)
		AssertEqual("import", ScreenVisionOwner.pending["00000002"]["op"])
	} finally _SVL_Finish()
}

_SVQ_ALateCallTimesOutOnce() {
	_SVQ_Start()
	try {
		Answers := []
		ScreenVisionImport("a", "b", (Answer, Reason) => Answers.Push([Answer, Reason]))
		Request := ScreenVisionOwner.queue . "\00000001.req.json"
		ScreenVisionOwner.pending["00000001"]["deadline"] := A_TickCount + 60000
		_ScreenVisionPoll()
		AssertEqual(0, Answers.Length, "not yet late")
		ScreenVisionOwner.pending["00000001"]["deadline"] := A_TickCount - 1
		Logged := _SVL_Logged(() => _ScreenVisionPoll())
		AssertTrue(InStr(Logged, "(import) timed out") > 0, Logged)
		AssertEqual(1, Answers.Length)
		AssertEqual(0, Answers[1][1])
		AssertEqual("ocr_timeout", Answers[1][2])
		AssertFalse(FileExist(Request) != "", "the request is withdrawn")
		AssertEqual(0, ScreenVisionOwner.pending.Count)
		AssertFalse(ScreenVisionOwner.polling)
	} finally _SVL_Finish()
}

_SVQ_AQueueThatRefusesWritesAnswers() {
	_SVQ_Start()
	try {
		DirDelete(ScreenVisionOwner.queue, true)
		Answers := []
		ScreenVisionImport("a", "b", (Answer, Reason) => Answers.Push([Answer, Reason]))
		AssertEqual(1, Answers.Length)
		AssertEqual(0, Answers[1][1])
		AssertEqual("capture_unavailable", Answers[1][2])
		AssertEqual(0, ScreenVisionOwner.pending.Count)
		AssertFalse(ScreenVisionOwner.polling)
	} finally _SVL_Finish()
}

_SVQ_CapturesNameTheirFileAndAnswerTheImage() {
	_SVQ_Start()
	try {
		Answers := []
		Collect(Answer, Reason) {
			Answers.Push([Answer, Reason])
		}
		ScreenVisionCaptureRegion(Map("x", 1, "y", 2, "width", 3, "height", 4), Collect)
		Sent := _SVQ_Request(1)
		AssertEqual("capture", Sent["op"])
		AssertEqual(3, Sent["rect"]["width"])
		AssertEqual(ScreenVisionOwner.queue . "\capture-1.png", Sent["out_path"])
		ScreenVisionCaptureWindow(55, Collect)
		AssertEqual(ScreenVisionOwner.queue . "\capture-2.png", _SVQ_Request(2)["out_path"])
		AssertEqual(55, _SVQ_Request(2)["window_id"])
		Image := '{"ok":true,"width":30,"height":20,"scale":2,"frame":{"x":7},"source":"p.png"'
		_SVQ_Reply(1, Image . '}')
		_SVQ_Reply(2, Image . ',"display_scale":1.5}')
		First := Answers[1][1]
		AssertEqual(6, First.Count)
		AssertEqual(30, First["width"])
		AssertEqual(20, First["height"])
		AssertEqual(2, First["scale"])
		AssertEqual(0, First["display_scale"], "0 when Windows did not say")
		AssertEqual(7, First["frame"]["x"])
		AssertEqual("p.png", First["source"])
		AssertEqual("", Answers[1][2])
		AssertEqual(1.5, Answers[2][1]["display_scale"])
	} finally _SVL_Finish()
}

_SVQ_MatchAndWordsAnswers() {
	_SVQ_Start()
	try {
		Templates := [Map("id", "a", "path", "a.png"), Map("id", "b", "path", "b.png")]
		Matched := [], Read := []
		Match(Hits, Refused) {
			Matched.Push([Hits, Refused])
		}
		Words(Found, Reason) {
			Read.Push([Found, Reason])
		}
		Image := Map("source", "s.png")
		ScreenVisionMatch(Image, Templates, Map("threshold", 0.9), Match)
		Sent := _SVQ_Request(1)
		AssertEqual("match", Sent["op"])
		AssertEqual("s.png", Sent["source"])
		AssertEqual("b.png", Sent["templates"][2]["path"])
		AssertEqual(0.9, Sent["options"]["threshold"])
		_SVQ_Reply(1, '{"ok":true,"hits":[{"id":"a"}],"refused":{"b":"image_unreadable"}}')
		AssertEqual("a", Matched[1][1][1]["id"])
		AssertEqual("image_unreadable", Matched[1][2]["b"])
		ScreenVisionMatch(Image, Templates, Map(), Match)
		_SVQ_Reply(2, '{"ok":false,"reason":"image_unreadable"}')
		AssertEqual(0, Matched[2][1].Length)
		AssertEqual(2, Matched[2][2].Count, "every template is refused")
		AssertEqual("image_unreadable", Matched[2][2]["a"])
		AssertEqual("image_unreadable", Matched[2][2]["b"])
		ScreenVisionRecognizeText(Image, Map("layout", "sparse"), Words)
		Sent := _SVQ_Request(3)
		AssertEqual("ocr", Sent["op"])
		AssertEqual("s.png", Sent["source"])
		AssertEqual("sparse", Sent["ocr"]["layout"])
		_SVQ_Reply(3, '{"ok":true,"words":[{"text":"Hi"}]}')
		AssertEqual("Hi", Read[1][1][1]["text"])
		AssertEqual("", Read[1][2])
		ScreenVisionRecognizeFile("f.png", Map(), Words)
		AssertEqual("f.png", _SVQ_Request(4)["source"])
		_SVQ_Reply(4, '{"ok":false,"reason":"ocr_language_missing"}')
		AssertEqual(0, Read[2][1])
		AssertEqual("ocr_language_missing", Read[2][2])
	} finally _SVL_Finish()
}

_SVQ_ScanAnswers() {
	_SVQ_Start()
	try {
		Scans := []
		Scan(Result, Reason) {
			Scans.Push([Result, Reason])
		}
		Request := Map("templates", [], "options", Map("threshold", 0.5))
		ScreenVisionScanWindow(8, Request, Scan)
		Sent := _SVQ_Request(1)
		AssertEqual("scan", Sent["op"])
		AssertEqual(8, Sent["window_id"])
		AssertFalse(Sent.Has("ocr"), "no text target, no OCR")
		Request["text_targets"] := []
		Request["ocr"] := Map("layout", "sparse")
		ScreenVisionScanWindow(8, Request, Scan)
		AssertFalse(_SVQ_Request(2).Has("ocr"))
		Request["text_targets"] := [Map("id", "t", "variants", ["Hi"], "max_distance", 0)]
		ScreenVisionScanWindow(8, Request, Scan)
		AssertEqual("sparse", _SVQ_Request(3)["ocr"]["layout"])
		Reply := '{"ok":true,"width":9,"height":8,"scale":1,"frame":{"x":4},"hits":[{"id":"h"}],"refused":{"r":"x"}'
		_SVQ_Reply(1, Reply . '}')
		_SVQ_Reply(2, Reply . ',"words":[{"text":"Hi","x":1,"y":2,"width":3,"height":4,"line":"1"}]}')
		_SVQ_Reply(3, Reply . ',"text_reason":"ocr_language_missing"}')
		First := Scans[1][1]
		AssertEqual(5, First.Count)
		AssertEqual(4, First["image"].Count)
		AssertEqual(9, First["image"]["width"])
		AssertEqual(8, First["image"]["height"])
		AssertEqual(1, First["image"]["scale"])
		AssertEqual(4, First["image"]["frame"]["x"])
		AssertEqual("h", First["hits"][1]["id"])
		AssertEqual("x", First["refused"]["r"])
		AssertEqual(0, First["text_hits"].Length)
		AssertEqual("", First["text_reason"])
		AssertEqual("", Scans[1][2])
		AssertEqual(0, Scans[2][1]["text_hits"].Length, "words are searched for asked targets only")
		AssertEqual(0, Scans[3][1]["text_hits"][1]["words"], "no word in the answer, none searched")
		AssertEqual(1, Scans[3][1]["text_hits"][1]["targets"])
		AssertEqual("ocr_language_missing", Scans[3][1]["text_reason"])
		ScreenVisionScanWindow(8, Request, Scan)
		_SVQ_Reply(4, '{"ok":false,"reason":"no_foreground_window"}')
		AssertEqual(0, Scans[4][1])
		AssertEqual("no_foreground_window", Scans[4][2])
	} finally _SVL_Finish()
}

_SVQ_ImportAndFindText() {
	_SVQ_Start()
	try {
		Answers := []
		ScreenVisionImport("in.bmp", "out.png", (Info, Reason) => Answers.Push([Info, Reason]))
		Sent := _SVQ_Request(1)
		AssertEqual("import", Sent["op"])
		AssertEqual("in.bmp", Sent["path"])
		AssertEqual("out.png", Sent["out_path"])
		_SVQ_Reply(1, '{"ok":true,"width":2,"height":3}')
		AssertEqual(3, Answers[1][1]["height"])
		AssertEqual("", Answers[1][2])
	} finally _SVL_Finish()
	Words := [Map("text", "Hi", "x", 1, "y", 2, "width", 3, "height", 4, "line", "1")]
	Hits := ScreenVisionFindText(Words, [Map("id", "t", "variants", ["Hi"], "max_distance", 0)])
	AssertEqual(1, Hits[1]["words"], "the words are searched")
	AssertEqual(1, Hits[1]["targets"], "for the targets")
}

ChildMain(Map("1", _SVQ_JsonIsWrittenByType,
	"2", _SVQ_DeadlinesAllowForTheStart,
	"3", _SVQ_ALateCallTimesOutOnce,
	"4", _SVQ_AQueueThatRefusesWritesAnswers,
	"5", _SVQ_CapturesNameTheirFileAndAnswerTheImage,
	"6", _SVQ_MatchAndWordsAnswers,
	"7", _SVQ_ScanAnswers,
	"8", _SVQ_ImportAndFindText))
