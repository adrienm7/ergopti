; tests/unit/ai/actions/test_vision_capture_custody.ahk

; ==============================================================================
; MODULE: Screen Reading Capture Custody (Windows)
; DESCRIPTION:
; A screen reading writes what the user sees to a private file, reads it once
; and deletes it. Every way a capture ends is played with a real file on disk:
; read, superseded, withdrawn, paused, canceled, failed, empty, unreadable, or
; refused by a later step. The capture itself is the action's own test seam: the
; screen is never copied.
;
; ROOT CAUSE ENCODED:
; A screenshot left in the temporary folder is a copy of the user's messages
; that nothing removes. The deletion must not depend on how the reading ends.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body(Calls, Lines, Fx) with the screen-reading fixture, no notice pending
; and no earlier log line to merge with.
_LVCP_Run(Body, Menu := 0) {
	_LVS_Run(Menu is Map ? Menu : _LPP_Menu(), _Ready)
	_Ready(Calls, Lines, Sent, Fx) {
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		TooltipHide("ScreenReadingTest", true)
		Body.Call(Calls, Lines, Fx)
	}
}

_LVCP_Write(Path, Text) {
	File := FileOpen(Path, "w", "UTF-8-RAW")
	File.Write(Text)
	File.Close()
}

; Runs Body while the driver is paused.
_LVCP_Paused(Body) {
	Suspend(true)
	try Body.Call()
	finally Suspend(false)
}

; A flow as the trigger builds it, on a file of its own; its requester is always
; current unless Changes say otherwise.
; @param {Any} Changes Field, value, field, value.
_LVCP_Flow(Changes*) {
	global _LLM_Vision_Generation
	Config := LLM_Vision_Config()
	Flow := Map("generation", _LLM_Vision_Generation, "requester_current", () => true, "kind", "region",
		"backend", "openai", "model", "m", "target", Map("format", "openai"),
		"path", _LLM_Vision_CapturePath(_LLM_Vision_Generation), "config", Config, "prompts", Config["answers"],
		"screen", "", "answers", [], "index", 0, "source", "")
	loop Changes.Length // 2
		Flow[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Flow
}

; Starts a reading and returns its capture, whose file already holds Text.
_LVCP_Started(Fx, Text := "ABC", Action := "llm_screen_region") {
	AssertEqual(true, _LVS_Invoke(Action, "openai"), "the reading starts")
	Capture := Fx.Captures[Fx.Captures.Length]
	_LVCP_Write(Capture.Path, Text)
	return Capture
}

; What a finished capture must leave: no file and no request.
_LVCP_AssertGone(Capture, Fx, Why) {
	AssertEqual("", FileExist(Capture.Path), Why . ": the screenshot is deleted")
	AssertEqual(0, Fx.Vision.Length + Fx.Ollama.Length, Why . ": nothing is sent")
}





; ===================================
; ===================================
; ======= 2/ The private file =======
; ===================================
; ===================================

_LVCP_PathIsPrivate() {
	SplitPath(_LLM_Vision_CapturePath(7), &Name, &Folder, &Extension)
	AssertEqual(_LLM_Ollama_TempDir(), Folder, "the driver's private folder")
	AssertEqual("png", Extension, "a PNG")
	AssertTrue(RegExMatch(Name, "^[a-z]+_vision_7_\d+\.png$") > 0, "named after its reading: " . Name)
}
Test("screen reading: the screenshot goes to the driver's private folder", _LVCP_PathIsPrivate)

_LVCP_DeletesTheFile() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		Flow := _LVCP_Flow("generation", 41)
		_LVCP_Write(Flow["path"], "ABC")
		_LLM_Vision_DeleteCapture(Flow)
		AssertEqual("", FileExist(Flow["path"]), "the file is gone")
		AssertEqual(0, Lines.Length, "and nothing is logged")
		_AAG_WithFn(FSDelete, (Self, Path) => false, () => _LLM_Vision_DeleteCapture(Flow))
		AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", "Screen reading #41: the temporary screenshot could not be deleted."),
			"a file that stays is an error, never hidden")
	}
}
Test("screen reading: a screenshot that cannot be deleted is an error", _LVCP_DeletesTheFile)

_LVCP_Encoding() {
	Path := _LLM_Vision_CapturePath(1)
	try {
		_LVCP_Write(Path, "")
		AssertEqual("the screenshot is empty", _LNQF_Refusal(() => _LLM_Vision_Base64File(Path)), "no byte")
		_LVCP_Write(Path, "A")
		AssertEqual("QQ==", _LLM_Vision_Base64File(Path), "one byte is an image like another")
		_AAG_WithFn(CryptoBase64Encode, (Self, Data) => "", () =>
			AssertEqual("the screenshot could not be encoded", _LNQF_Refusal(() => _LLM_Vision_Base64File(Path)),
				"an encoder that answers nothing"))
	} finally FSDelete(Path)
}
Test("screen reading: an empty or unencodable screenshot is refused", _LVCP_Encoding)





; ===========================================
; ===========================================
; ======= 3/ Every way a capture ends =======
; ===========================================
; ===========================================

_LVCP_Read() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		Capture := _LVCP_Started(Fx)
		Capture.OnDone.Call(true, "saved")
		AssertEqual("", FileExist(Capture.Path), "the screenshot is deleted once read")
		AssertEqual(1, Fx.Vision.Length, "and sent once")
		AssertEqual("", _LPP_PendingNotice(), "the user is told nothing")
		AssertEqual(0, _LPP_LinesWith(Lines, "WARNING", "Screen reading"), "and nothing is refused")
	}
}
Test("screen reading: a screenshot read is deleted", _LVCP_Read)

; A stage may be on disk when the selection is canceled or fails.
_LVCP_CaptureNotSaved() {
	for Row in [
		["selection timeout", "", "INFO", " cancelled: selection timeout."],
		["superseded", "", "INFO", " cancelled: superseded."],
		["suspended", "", "INFO", " cancelled: suspended."],
		["driver suspended", "", "INFO", " cancelled: driver suspended."],
		["worker exited", t("llm.vision.capture_failed"), "WARNING", ": the capture failed: worker exited."],
		["", t("llm.vision.capture_failed"), "WARNING", ": the capture failed: ."],
	]
		_LVCP_Run(Body.Bind(Row))
	_LVCP_Run(Unexplained)
	Unexplained(Calls, Lines, Fx) {
		Capture := _LVCP_Started(Fx, "half a picture")
		Capture.OnDone.Call(false)
		_LVCP_AssertGone(Capture, Fx, "without a reason")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", ": the capture failed: ."), "the log invents no reason")
	}
	Body(Row, Calls, Lines, Fx) {
		Capture := _LVCP_Started(Fx, "half a picture")
		Capture.OnDone.Call(false, Row[1])
		_LVCP_AssertGone(Capture, Fx, "<" . Row[1] . ">")
		AssertEqual(Row[2], _LPP_PendingNotice(), "<" . Row[1] . ">: what the user is told")
		AssertEqual(1, _LPP_LinesWith(Lines, Row[3], Row[4]), "<" . Row[1] . ">: what the log says")
	}
}
Test("screen reading: a canceled or failed capture leaves no screenshot", _LVCP_CaptureNotSaved)

_LVCP_Superseded() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		Old := _LVCP_Started(Fx)
		New := _LVCP_Started(Fx, "DEF", "llm_screen_full")
		Old.OnDone.Call(true, "saved")
		_LVCP_AssertGone(Old, Fx, "superseded")
		AssertTrue(FileExist(New.Path) != "", "the newer reading keeps its own screenshot")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", " dropped: a newer one superseded its capture."))
		AssertEqual("", _LPP_PendingNotice(), "a dropped capture says nothing")
		Old.OnDone.Call(false, "worker exited")
		AssertEqual("", _LPP_PendingNotice(), "nor does its failure")
		New.OnDone.Call(true, "saved")
		AssertEqual("", FileExist(New.Path))
		AssertContains(Fx.Vision[1]["body"], "base64,REVG", "the newer screenshot is the one sent")
	}
}
Test("screen reading: a superseded capture deletes its own screenshot only", _LVCP_Superseded)

_LVCP_Withdrawn() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Menu
		Capture := _LVCP_Started(Fx)
		_LLM_Menu["enabled"] := false
		Capture.OnDone.Call(true, "saved")
		_LVCP_AssertGone(Capture, Fx, "AI switched off")
		_LLM_Menu["enabled"] := true
		Capture := _LVCP_Started(Fx)
		_LVCP_Paused(() => Capture.OnDone.Call(true, "saved"))
		_LVCP_AssertGone(Capture, Fx, "paused")
		AssertEqual("", _LPP_PendingNotice(), "neither tells the user anything")
	}
}
Test("screen reading: the AI off or a pause deletes the screenshot unread", _LVCP_Withdrawn)

; The pause is checked by itself, whatever the requester still answers.
_LVCP_PausedAlone() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		Flow := _LVCP_Flow()
		_LVCP_Write(Flow["path"], "ABC")
		_LVCP_Paused(() => _LLM_Vision_OnCaptured(Flow, true, "saved"))
		AssertEqual("", FileExist(Flow["path"]))
		AssertEqual(0, Fx.Vision.Length + Fx.Ollama.Length, "a paused driver sends nothing")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", " dropped: the driver is paused."))
	}
}
Test("screen reading: a pause stops a screenshot its requester still wants", _LVCP_PausedAlone)

_LVCP_Unreadable() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		Capture := _LVCP_Started(Fx, "")
		Capture.OnDone.Call(true, "saved")
		_LVCP_AssertGone(Capture, Fx, "empty")
		AssertEqual(t("llm.vision.capture_failed"), _LPP_PendingNotice(), "the user is told")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", ": the screenshot could not be read: the screenshot is empty."))
		TooltipHide("ScreenReadingTest", true)

		Capture := _LVCP_Started(Fx)
		FileDelete(Capture.Path)
		Capture.OnDone.Call(true, "saved")
		_LVCP_AssertGone(Capture, Fx, "missing")
		AssertEqual(t("llm.vision.capture_failed"), _LPP_PendingNotice(), "a file that never came is told too")
		AssertEqual(0, _LPP_LinesWith(Lines, "ERROR", "Screen reading"), "and is not a failed deletion")
	}
}
Test("screen reading: an empty or missing screenshot is reported and deleted", _LVCP_Unreadable)

_LVCP_StaleBeforeTheNotice() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		Capture := _LVCP_Started(Fx, "")
		; The driver is asked for a newer reading while the bad file is read.
		_AAG_WithFn(FSReadBytesStrict, Newer, () => Capture.OnDone.Call(true, "saved"))
		AssertEqual("", FileExist(Capture.Path))
		AssertEqual("", _LPP_PendingNotice(), "the old failure is not told over the new reading")
		Newer(Self, Path) {
			global _LLM_Vision_Generation
			_LLM_Vision_Generation += 1
			throw Error("locked")
		}
	}
}
Test("screen reading: a screenshot that fails while a newer reading starts is dropped quietly",
	_LVCP_StaleBeforeTheNotice)

_LVCP_RequestCannotBeBuilt() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		Capture := _LVCP_Started(Fx)
		Refuse(Self, Model) {
			AssertEqual("", FileExist(Capture.Path), "the screenshot is gone before the request is written")
			throw Error("no family")
		}
		_AAG_WithFn(LLM_OllamaThink, Refuse, () =>
			AssertEqual("no family", _LNQF_Refusal(() => Capture.OnDone.Call(true, "saved"))))
		_LVCP_AssertGone(Capture, Fx, "a request that cannot be built")
	}
}
Test("screen reading: a request that cannot be built leaves no screenshot", _LVCP_RequestCannotBeBuilt)





; ==============================================
; ==============================================
; ======= 4/ A capture that cannot start =======
; ==============================================
; ==============================================

_LVCP_CannotStart() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Vision_CaptureFn
		Started := []
		_LLM_Vision_CaptureFn := HalfDone
		AssertEqual(false, _LVS_Invoke("llm_screen_full", "openai"), "the action did not start")
		AssertEqual(1, Started.Length)
		AssertEqual("", FileExist(Started[1]), "what it had written is deleted")
		AssertEqual(t("llm.vision.capture_failed"), _LPP_PendingNotice(), "the user is told")
		AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", ": the capture could not start: no worker."))
		HalfDone(Kind, Path, MaxEdge, OnDone) {
			_LVCP_Write(Path, "half a picture")
			AssertTrue(FileExist(Path) != "", "a stage is on disk")
			Started.Push(Path)
			throw Error("no worker")
		}
	}
}
Test("screen reading: a capture that fails to start leaves no screenshot", _LVCP_CannotStart)

_LVCP_NoPrivateFolder() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		Deletions := []
		_AAG_WithFn(_LLM_Ollama_TempDir, Refuse, () => _AAG_WithFn(FSDelete,
			(Self, Path) => (Deletions.Push(Path), true), () =>
				AssertEqual(false, _LVS_Invoke("llm_screen_full", "openai"))))
		AssertEqual(0, Fx.Captures.Length, "without its private folder nothing is captured")
		AssertEqual(0, Deletions.Length, "and no file is deleted, none was named")
		AssertEqual(t("llm.vision.capture_failed"), _LPP_PendingNotice())
		AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", ": the capture could not start: no folder."))
		Refuse(Self) {
			throw Error("no folder")
		}
	}
}
Test("screen reading: no private folder, no capture", _LVCP_NoPrivateFolder)





; ===================================
; ===================================
; ======= 5/ What is captured =======
; ===================================
; ===================================

_LVCP_NativeCapture() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Vision_CaptureFn
		_LLM_Vision_CaptureFn := 0
		Regions := [], Rectangles := []
		_AAG_WithFn(GestureScreenshotRegion, (Self, Args*) => Regions.Push(Args), () =>
			_AAG_WithFn(GestureCaptureRegion, (Self, Args*) => Rectangles.Push(Args), () =>
				_AAG_WithFn(_LLM_Vision_PointerMonitorBounds, (Self) => Map("x", 1, "y", 2, "w", 3, "h", 4), Both)))
		AssertEqual(1, Regions.Length, "a region is drawn by the user")
		AssertEqual("save", Regions[1][1], "into a file")
		AssertEqual(_LLM_Ollama_TempDir(), SubStr(Regions[1][3], 1, InStr(Regions[1][3], "\", , -1) - 1), "the private one")
		AssertEqual(1568, Regions[1][4], "shrunk to the configured edge")
		AssertEqual(1, Rectangles.Length, "the whole screen needs no drawing")
		for Index, Value in [1, 2, 3, 4, "save"]
			AssertEqual(Value, Rectangles[1][Index], "argument " . Index . " of the pointer's monitor")
		AssertEqual(_LLM_Ollama_TempDir(), SubStr(Rectangles[1][6], 1, InStr(Rectangles[1][6], "\", , -1) - 1))
		AssertEqual(1568, Rectangles[1][8])
		_LVCP_Write(Rectangles[1][6], "ABC")
		Rectangles[1][7].Call(true, "saved")
		AssertEqual("", FileExist(Rectangles[1][6]), "the native capture's file is deleted the same way")
		AssertEqual(1, Fx.Vision.Length, "and read")
	}
	Both() {
		AssertEqual(true, LLM_Vision_Trigger("region", "openai"), "a region")
		AssertEqual(true, LLM_Vision_Trigger("full", "openai"), "the whole screen")
	}
}
Test("screen reading: the native capture writes the private file of its reading", _LVCP_NativeCapture)

; Two screens side by side, the second higher and with negative coordinates above.
_LVCP_PointerMonitor() {
	Screens := [[0, 0, 100, 50], [100, -20, 180, 40]]
	for Row in [
		[0, 0, "0,0,100,50"], [99, 49, "0,0,100,50"], [100, 0, "100,-20,80,60"], [100, -20, "100,-20,80,60"],
		[179, 39, "100,-20,80,60"], [50, 25, "0,0,100,50"],
		[-1, 0, ""], [0, -1, ""], [180, 0, ""], [100, 40, ""], [0, 50, ""], [100, -21, ""], [99, -1, ""],
	]
		AssertEqual(Row[3], Bounds(Row[1], Row[2]), "the pointer at " . Row[1] . "," . Row[2])
	_AAG_WithFn(MCGetPosStrict, (Self) => Map("x", -5, "y", 9), () => _AAG_WithFn(MonitorGetCount, (Self) => 0, () =>
		AssertEqual("No monitor contains the mouse pointer at -5,9.", _LNQF_Refusal(_LLM_Vision_PointerMonitorBounds),
			"the refusal names the point")))
	Bounds(X, Y) {
		Text := ""
		_AAG_WithFn(MCGetPosStrict, (Self) => Map("x", X, "y", Y), () => _AAG_WithFn(MonitorGetCount,
			(Self) => Screens.Length, () => _AAG_WithFn(MonitorGet, Read, Ask)))
		return Text
		Ask() {
			try Found := _LLM_Vision_PointerMonitorBounds()
			catch
				return
			Text := Found["x"] . "," . Found["y"] . "," . Found["w"] . "," . Found["h"]
		}
	}
	Read(Self, Index, &Left, &Top, &Right, &Bottom) {
		Screen := Screens[Index]
		Left := Screen[1], Top := Screen[2], Right := Screen[3], Bottom := Screen[4]
	}
}
Test("screen reading: the full capture takes the monitor under the pointer", _LVCP_PointerMonitor)
