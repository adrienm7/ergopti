; tests/unit/shortcuts/engine/test_ocr_capture_outcomes.ahk

; ==============================================================================
; MODULE: OCR Capture Outcomes (Windows)
; DESCRIPTION:
; What one « Capture → texte » run notifies, logs, removes and reports for each
; outcome, how words become clipboard text, and how the Windows ports reach the
; overlay, the recognizer, the clipboard and the notifier.
; ==============================================================================

#Requires AutoHotkey v2.0

; The capture's owner as the driver loads it, before any test binds ports.
global _A4OcrAtLoad := [OcrCaptureOwner.running, OcrCaptureOwner.ports]

_A4OcrStartsIdle() {
	AssertTrue(_A4OcrAtLoad[1] == false, "the first press is not refused")
	AssertTrue(_A4OcrAtLoad[2] == 0, "and uses the Windows ports")
}
Test("ocr capture: no run is open when the driver loads (ocr-outcomes)", _A4OcrStartsIdle)

_A4OcrTextRules() {
	Words := [Map("text", " `t`r`nun`n", "line", 1), Map("line", 1), Map("text", 7, "line", 1),
		Map("text", " ", "line", 2), Map("text", "deux", "line", 1), Map("text", "trois", "line", 3)]
	Result := OcrCaptureText(Words)
	AssertEqual("un deux`ntrois", Result[1])
	AssertEqual(2, Result[2], "a line with no visible word is no line")
	Result := OcrCaptureText([Map("text", "a"), Map("text", "b", "line", "mutated"), Map("text", "c")])
	AssertEqual("a c`nb", Result[1], "words without a line share one")
	Result := OcrCaptureText([])
	AssertEqual("", Result[1])
	AssertEqual(0, Result[2])
}
Test("ocr capture: words become one clipboard line per OCR line (ocr-outcomes)", _A4OcrTextRules)

_A4OcrNoticeTable() {
	Notices := OcrCaptureNotices()
	AssertEqual(3, Notices.Count)
	for Outcome, Level in Map("copied", "info", "nothing_recognised", "warning", "failed", "error") {
		AssertEqual("ocr_capture." . Outcome, Notices[Outcome][1])
		AssertEqual(Level, Notices[Outcome][2])
	}
}
Test("ocr capture: each spoken outcome has its notice (ocr-outcomes)", _A4OcrNoticeTable)

; Ports answering Select then Recognize with the given values; records the rest.
_A4OcrPorts(Seen, Select, Words := 0, Reason := "", ClipboardOk := true) {
	return Map(
		"select", (Callback) => Callback.Call(Select*),
		"recognize", (Path, Callback) => (Seen.Recognized.Push(Path), Callback.Call(Words, Reason)),
		"set_clipboard", (Text) => (Seen.Clipboard.Push(Text), ClipboardOk),
		"notify", (Args*) => Seen.Notices.Push(Args),
		"remove", (Path) => Seen.Removed.Push(Path),
		"log", (Args*) => _A4OcrLog(Seen, Args*))
}

_A4OcrLog(Seen, Level, Message, Args*) {
	_A4LogRecord(Seen.Logs, Level, "ocr", Message, Args*)
}

_A4OcrRun(Select, Words := 0, Reason := "", ClipboardOk := true) {
	Seen := {Recognized: [], Clipboard: [], Notices: [], Removed: [], Logs: [], Done: []}
	OcrCaptureRun(_A4OcrPorts(Seen, Select, Words, Reason, ClipboardOk),
		(Outcome, Why) => Seen.Done.Push([Outcome, Why]))
	return Seen
}

_A4OcrExpect(Seen, Outcome, Reason, Label) {
	AssertEqual(1, Seen.Done.Length, Label . " ends once")
	AssertEqual(Outcome, Seen.Done[1][1], Label)
	AssertEqual(Reason, Seen.Done[1][2], Label)
}

_A4OcrNotice(Seen, Index, Key, Level, Lines) {
	AssertEqual(Index, Seen.Notices.Length)
	AssertEqual(Key, Seen.Notices[Index][1])
	AssertEqual(Level, Seen.Notices[Index][2])
	AssertEqual(Lines, Seen.Notices[Index][3])
}

_A4OcrSelectionOutcomes() {
	Seen := _A4OcrRun(["", "cancelled"])
	_A4OcrExpect(Seen, "cancelled", "cancelled", "Escape")
	AssertEqual(0, Seen.Notices.Length, "Escape is quiet")
	AssertEqual(0, Seen.Recognized.Length)
	AssertEqual("info ocr OCR capture cancelled.`n", _A4LogText(Seen.Logs))
	Seen := _A4OcrRun(["", ""])
	_A4OcrExpect(Seen, "failed", "capture_empty", "an empty capture")
	_A4OcrNotice(Seen, 1, "ocr_capture.failed", "error", "")
	AssertEqual("warn ocr OCR capture failed: reason=capture_empty.`n", _A4LogText(Seen.Logs))
	Seen := _A4OcrRun(["", "no_screen"])
	_A4OcrExpect(Seen, "failed", "no_screen", "a refused capture")
	Seen := _A4OcrRun([""])
	_A4OcrExpect(Seen, "failed", "capture_empty", "a capture with no reason")
}
Test("ocr capture: a selection that gives no image is told apart (ocr-outcomes)", _A4OcrSelectionOutcomes)

_A4OcrRecognitionOutcomes() {
	Seen := _A4OcrRun(["shot.png"], 0, "")
	_A4OcrExpect(Seen, "failed", "ocr_failed", "a silent recognizer failure")
	AssertEqual("shot.png", Seen.Recognized[1])
	AssertEqual("shot.png", Seen.Removed[1], "the capture is removed")
	AssertEqual(0, Seen.Clipboard.Length)
	Seen := {Recognized: [], Clipboard: [], Notices: [], Removed: [], Logs: [], Done: []}
	Ports := _A4OcrPorts(Seen, ["shot.png"])
	Ports["recognize"] := (Path, Callback) => Callback.Call(0)
	OcrCaptureRun(Ports, (Outcome, Why) => Seen.Done.Push([Outcome, Why]))
	_A4OcrExpect(Seen, "failed", "ocr_failed", "a recognizer that gives no reason")
	Seen := _A4OcrRun(["shot.png"], 0, "no_language")
	_A4OcrExpect(Seen, "failed", "no_language", "a named recognizer failure")
	Seen := _A4OcrRun(["shot.png"], [Map("text", " ")])
	_A4OcrExpect(Seen, "nothing_recognised", "", "blank words")
	AssertEqual(0, Seen.Clipboard.Length, "the clipboard is unchanged")
	_A4OcrNotice(Seen, 1, "ocr_capture.nothing_recognised", "warning", "")
	AssertContains(_A4LogText(Seen.Logs), "info ocr OCR capture ")
	AssertContains(_A4LogText(Seen.Logs), "nothing; the clipboard is unchanged.`n")
	Seen := _A4OcrRun(["shot.png"], [Map("text", "abc", "line", 1)], "", false)
	_A4OcrExpect(Seen, "failed", "clipboard_write_failed", "a refused clipboard")
	Seen := _A4OcrRun(["shot.png"], [Map("text", "abc", "line", 1), Map("text", "de", "line", 2)])
	_A4OcrExpect(Seen, "copied", "", "read text")
	AssertEqual("abc`nde", Seen.Clipboard[1])
	_A4OcrNotice(Seen, 1, "ocr_capture.copied", "info", 2)
	AssertEqual("info ocr OCR capture copied 2 line(s), 6 character(s).`n", _A4LogText(Seen.Logs))
	AssertEqual("shot.png", Seen.Removed[1])
}
Test("ocr capture: recognition reports what it did (ocr-outcomes)", _A4OcrRecognitionOutcomes)

_A4OcrPortContract() {
	Seen := {Recognized: [], Clipboard: [], Notices: [], Removed: [], Logs: [], Done: []}
	for Name in ["select", "recognize", "set_clipboard", "notify", "remove", "log"] {
		for Bad in ["missing", "not callable"] {
			Ports := _A4OcrPorts(Seen, ["", "cancelled"])
			if Bad == "missing"
				Ports.Delete(Name)
			else
				Ports[Name] := "text"
			Failure := ""
			try OcrCaptureRun(Ports)
			catch ValueError as Err
				Failure := Err.Message
			AssertEqual("the OCR capture needs the port " . Name, Failure, Name . " " . Bad)
		}
	}
	OcrCaptureRun(_A4OcrPorts(Seen, ["", "cancelled"]))
	AssertEqual(1, Seen.Logs.Length, "a run without a completion callback still ends")
}
Test("ocr capture: a missing port is refused by name (ocr-outcomes)", _A4OcrPortContract)

_A4OcrOwnerCase(Body) {
	Held := OcrCaptureOwner.ports, Running := OcrCaptureOwner.running
	try {
		Records := _A4Logs()
		Body.Call(Records)
	} finally {
		_A4Unstub()
		OcrCaptureOwner.ports := Held, OcrCaptureOwner.running := Running
	}
}

_A4OcrOneAtATime(Records) {
	Pending := [], Seen := {Recognized: [], Clipboard: [], Notices: [], Removed: [], Logs: [], Done: []}
	Ports := _A4OcrPorts(Seen, [])
	Ports["select"] := (Callback) => Pending.Push(Callback)
	OcrCaptureOwner.running := true
	OcrCaptureSetPorts(Ports)
	AssertTrue(OcrCaptureAction() == true, "new ports start with no run open")
	AssertTrue(OcrCaptureAction() == false, "a second run is refused while the first is open")
	AssertEqual(1, Pending.Length)
	AssertEqual("info OcrCapture OCR capture refused: a selection is already open.`n", _A4LogText(Records))
	Pending[1].Call("", "cancelled")
	AssertTrue(OcrCaptureAction() == true, "the finished run frees the next one")
	AssertEqual(2, Pending.Length)
}
Test("ocr capture: one selection at a time (ocr-outcomes)", _A4OcrOwnerCase.Bind(_A4OcrOneAtATime))

_A4OcrRaises(Records) {
	OcrCaptureSetPorts(Map())
	AssertTrue(OcrCaptureAction() == false)
	AssertFalse(OcrCaptureOwner.running, "a run that raised frees the next one")
	AssertEqual("error OcrCapture OCR capture raised: the OCR capture needs the port select.`n",
		_A4LogText(Records))
}
Test("ocr capture: a run that raises is reported (ocr-outcomes)", _A4OcrOwnerCase.Bind(_A4OcrRaises))

; Drives the native ports with every system function replaced.
_A4OcrNativeRun(World) {
	_A4Stub(AutoClickVision, (*) => World.Vision += 1)
	_A4Stub(RegionSelect, (Callback) => (World.Started ? Callback.Call(World.Rect, World.RectReason) : 0, World.Started))
	_A4Stub(ScreenVisionCaptureRegion, (Rect, Callback) => (World.Captured.Push(Rect),
		Callback.Call(World.Image, "capture_why")))
	_A4Stub(ScreenVisionRecognizeFile, (Path, Options, Callback) => (World.Recognized.Push([Path, Options]),
		Callback.Call(World.Words, "")))
	_A4Stub(CB_Write, (Text) => (World.Clipboard.Push(Text), true))
	_A4Stub(NotifierSend, (Text, Options) => World.Notices.Push([Text, Options]))
	_A4Stub(FSDelete, (Path) => (World.Deleted.Push(Path), true))
	OcrCaptureSetPorts(0)
	AssertTrue(OcrCaptureAction())
	AssertFalse(OcrCaptureOwner.running)
}

_A4OcrWorld() {
	return {Vision: 0, Started: true, Rect: {x: 1}, RectReason: "", Image: Map("source", "C:\shot.png"),
		Words: [Map("text", "lu", "line", 1)], Captured: [], Recognized: [], Clipboard: [], Notices: [], Deleted: []}
}

_A4OcrNativePorts(Records) {
	World := _A4OcrWorld()
	_A4OcrNativeRun(World)
	AssertEqual(1, World.Vision)
	AssertEqual(1, World.Captured[1].x)
	AssertEqual("C:\shot.png", World.Recognized[1][1])
	AssertEqual("block", World.Recognized[1][2]["layout"])
	AssertEqual("lu", World.Clipboard[1])
	AssertEqual("C:\shot.png", World.Deleted[1])
	AssertEqual(StrReplace(t("ocr_capture.copied"), "{1}", "1"), World.Notices[1][1])
	AssertEqual("info", World.Notices[1][2]["level"])
	AssertContains(_A4LogText(Records), "info OcrCapture OCR capture copied 1 line(s), 2 character(s).")
}
Test("ocr capture: the Windows ports read a drawn region (ocr-outcomes)", _A4OcrOwnerCase.Bind(_A4OcrNativePorts))

_A4OcrNativeFailures(Records) {
	World := _A4OcrWorld()
	World.Image := 0
	_A4OcrNativeRun(World)
	AssertContains(_A4LogText(Records), "warn OcrCapture OCR capture failed: reason=capture_why.")
	AssertEqual(0, World.Recognized.Length)
	_A4Unstub()
	Records := _A4Logs()
	World := _A4OcrWorld()
	World.Rect := 0, World.RectReason := "cancelled"
	_A4OcrNativeRun(World)
	AssertEqual(0, World.Captured.Length, "Escape captures nothing")
	AssertEqual("info OcrCapture OCR capture cancelled.`n", _A4LogText(Records))
	_A4Unstub()
	Records := _A4Logs()
	World := _A4OcrWorld()
	World.Started := false
	_A4OcrNativeRun(World)
	AssertContains(_A4LogText(Records), "warn OcrCapture OCR capture failed: reason=capture_unavailable.")
	AssertEqual(t("ocr_capture.failed"), World.Notices[1][1])
	AssertEqual("error", World.Notices[1][2]["level"])
}
Test("ocr capture: the Windows ports say what stopped a capture (ocr-outcomes)",
	_A4OcrOwnerCase.Bind(_A4OcrNativeFailures))

_A4OcrLogLevels(Records) {
	_OcrCaptureLog("error", "failure {1}", "x")
	_OcrCaptureLog("warn", "warning {1}", "y")
	_OcrCaptureLog("debug", "note {1}", "z")
	AssertEqual("error OcrCapture failure x`nwarn OcrCapture warning y`ninfo OcrCapture note z`n",
		_A4LogText(Records))
}
Test("ocr capture: each log level reaches its writer (ocr-outcomes)", _A4OcrOwnerCase.Bind(_A4OcrLogLevels))
