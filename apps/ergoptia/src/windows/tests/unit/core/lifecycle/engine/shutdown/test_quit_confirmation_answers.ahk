; tests/unit/core/lifecycle/engine/shutdown/test_quit_confirmation_answers.ahk

; ==============================================================================
; MODULE: Quit Confirmation Answer Tests
; DESCRIPTION:
; The question the tray's Quit row shows, what each answer does, an accepted
; save, and the values config.toml may hold. The order of the clicks is in
; test_quit_confirmation.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Lines) with the choice set and the log captured, then restores both.
; @param Ready {Boolean} Whether boot has published a choice.
_QCA_With(Ready, Enabled, Body) {
	global _QuitConfirmationReady, _QuitConfirmationEnabled, _QuitConfirmationAsking, _LOGGER_DEDUP_KEY
	Saved := [_QuitConfirmationReady, _QuitConfirmationEnabled, _QuitConfirmationAsking]
	_QuitConfirmationReady := Ready, _QuitConfirmationEnabled := Enabled, _QuitConfirmationAsking := false
	Lines := []
	; The logger folds a line identical to the previous one; each case has its own.
	_LOGGER_DEDUP_KEY := ""
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body.Call(Lines)
	finally {
		LoggerClearTestSink()
		TestMsgBoxResponder("")
		_QuitConfirmationReady := Saved[1], _QuitConfirmationEnabled := Saved[2], _QuitConfirmationAsking := Saved[3]
	}
}

; How many captured lines hold Text.
_QCA_Count(Lines, Text) {
	Count := 0
	for Line in Lines
		Count += InStr(Line, Text, true) > 0
	return Count
}

_QCA_TheQuestion() {
	_QCA_With(true, true, _QCA_TheQuestionBody)
}
_QCA_Answer(Boxes, Answer, Text, Title, Options) {
	Boxes.Push([Text, Title, Options])
	return Answer
}
_QCA_TheQuestionBody(Lines) {
	Boxes := []
	for Row in [["OK", 1], ["Cancel", 0], ["", 0]] {
		TestMsgBoxResponder(_QCA_Answer.Bind(Boxes, Row[1]))
		AssertEqual(Row[2], _QuitConfirmation_Ask(), "the box answered " . Row[1])
	}
	AssertEqual(3, Boxes.Length)
	AssertEqual(t("dialog.quit.question"), Boxes[1][1])
	AssertContains(Boxes[1][2], t("dialog.quit.title"))
	AssertEqual("OKCancel Icon?", Boxes[1][3], "the box offers a way back")
}
Test("quit confirmation: only OK confirms the question (quit-confirmation-question)", _QCA_TheQuestion)

; The runner's ActivateExitApp records the call and throws, so no quit can happen.
_QCA_TheTrayRow() {
	_QCA_With(true, true, _QCA_TheTrayRowBody)
}
_QCA_TheTrayRowBody(Lines) {
	global _MSC_UnexpectedLifecycleCalls, _QuitConfirmationAsking
	Before := _MSC_UnexpectedLifecycleCalls.Length
	TestMsgBoxResponder((*) => "Cancel")
	AssertEqual(0, QuitConfirmation_FromTray("Quit", 3, "menu"), "a cancelled question quits nothing")
	AssertEqual(Before, _MSC_UnexpectedLifecycleCalls.Length)
	AssertEqual(1, _QCA_Count(Lines, "Quit cancelled by the user; the application keeps running."))
	AssertEqual(0, _QuitConfirmationAsking, "the next click may ask again")
	TestMsgBoxResponder((*) => "OK")
	Reached := false
	try QuitConfirmation_FromTray("Quit", 3, "menu")
	catch
		Reached := true
	AssertTrue(Reached, "a confirmed question reaches the driver's own quit")
	AssertEqual(Before + 1, _MSC_UnexpectedLifecycleCalls.Length)
	AssertEqual("quit", _MSC_UnexpectedLifecycleCalls.Pop())
}
Test("quit confirmation: the tray row asks, then quits through the driver (quit-confirmation-question)", _QCA_TheTrayRow)

_QCA_RunReturnsTheQuit() {
	_QCA_With(true, false, (Lines) => (
		AssertEqual("started", QuitConfirmation_Run(() => "started", () => false), "off, the quit's answer is the row's"),
		_QCA_With(true, true, (*) => AssertEqual("started", QuitConfirmation_Run(() => "started", () => true)))))
}
Test("quit confirmation: the row answers what the quit answered (quit-confirmation-question)", _QCA_RunReturnsTheQuit)

_QCA_AFailedQuestionFreesTheRow() {
	_QCA_With(true, true, _QCA_AFailedQuestionBody)
}
_QCA_AFailedQuestionBody(Lines) {
	Quits := 0
	Threw := false
	try QuitConfirmation_Run(() => Quits += 1, _QCA_Raise)
	catch
		Threw := true
	AssertTrue(Threw, "the failure reaches the caller")
	AssertEqual(0, Quits)
	QuitConfirmation_Run(() => Quits += 1, () => true)
	AssertEqual(1, Quits, "a box that failed must not block every later Quit")
}
_QCA_Raise() {
	throw Error("no box")
}
Test("quit confirmation: a question that fails leaves the row usable (quit-confirmation-question)",
	_QCA_AFailedQuestionFreesTheRow)

_QCA_BeforeBoot() {
	; A value left without a publication is not the user's choice.
	_QCA_With(false, true, (*) => AssertEqual(0, QuitConfirmation_IsEnabled(), "before boot the default holds"))
	_QCA_With(true, true, (*) => AssertEqual(1, QuitConfirmation_IsEnabled()))
}
Test("quit confirmation: a click before boot follows the default (quit-confirmation-boot)", _QCA_BeforeBoot)

_QCA_MalformedValues() {
	for Row in [[2, 1], [-1, 1], [1.0, 1], ["1", 1], ["true", 1], [1, 0], [0, 0]]
		_QCA_With(false, true, _QCA_MalformedBody.Bind(Row[1], Row[2]))
}
_QCA_MalformedBody(Raw, Errors, Lines) {
	QuitConfirmation_Init(Map("script", Map("confirm_quit", Raw)))
	AssertEqual(Raw is Integer && Raw == 1 ? 1 : 0, QuitConfirmation_IsEnabled(), "config.toml holds " . String(Raw))
	AssertEqual(Errors, _QCA_Count(Lines, "script.confirm_quit must be a boolean; Quit keeps the default."),
		"the refusal of " . String(Raw) . " is logged")
}
Test("quit confirmation: only 0 and 1 are read from config.toml (quit-confirmation-boot)", _QCA_MalformedValues)

_QCA_AnAbsentValueIsSilent() {
	_QCA_With(false, true, _QCA_AbsentBody)
}
_QCA_AbsentBody(Lines) {
	QuitConfirmation_Init(Map("script", Map()))
	AssertEqual(0, QuitConfirmation_IsEnabled())
	AssertEqual(0, _QCA_Count(Lines, "must be a boolean"), "a file that names nothing is no error")
}
Test("quit confirmation: a file without the setting is no error (quit-confirmation-boot)", _QCA_AnAbsentValueIsSilent)

_QCA_AcceptedSave() {
	global ConfigurationFile
	Folder := A_Temp . "\lifecycle_quit_confirm_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Folder)
	SavedFile := ConfigurationFile
	ConfigurationFile := Folder . "\config.toml"
	try {
		ConfigMigrateBoot(ConfigurationFile)
		_QCA_With(true, false, _QCA_AcceptedBody)
	} finally {
		ConfigurationFile := SavedFile
		DirDelete(Folder, true)
	}
}
_QCA_AcceptedBody(Lines) {
	global ConfigurationFile
	Rebuilds := 0
	for Row in [[5, 1, "true", "enabled"], [0, 0, "false", "disabled"]] {
		AssertEqual(1, QuitConfirmation_SetEnabled(Row[1], 0, 0, () => Rebuilds += 1), Lines.Length ? Lines[1] : "")
		AssertEqual(Row[2], QuitConfirmation_IsEnabled(), "the live choice follows the file")
		AssertTrue(RegExMatch(FileRead(ConfigurationFile, "UTF-8"), "m)^confirm_quit\s*=\s*" . Row[3] . "\s*$") > 0,
			"config.toml holds a boolean: " . FileRead(ConfigurationFile, "UTF-8"))
		AssertEqual(A_Index, Rebuilds, "the menu shows the new tick")
		AssertEqual(1, _QCA_Count(Lines, "Quit confirmation " . Row[4] . "."))
	}
}
Test("quit confirmation: an accepted save is written, published and shown (quit-confirmation-save)", _QCA_AcceptedSave)
