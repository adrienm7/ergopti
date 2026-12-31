; tests/unit/shortcuts/engine/test_user_command_report_outcomes.ahk

; ==============================================================================
; MODULE: User Command Reports (Windows)
; DESCRIPTION:
; What a finished, failed, overflowing, timed out or withdrawn command tells the
; user, what it types or copies, and when its captures are removed. Each command
; is a prepared entry with real capture files and a recording process.
; ==============================================================================

#Requires AutoHotkey v2.0

; A running command's entry, registered under its binding.
_A4Entry(Output := "none", Changes := 0) {
	global _UserCommandEntries, _UserCommandGeneration
	static Counter := 0
	Stem := A_Temp . "\ergopti_a4_capture_" . A_ScriptHwnd . "_" . ++Counter
	Entry := Map("binding", "a4", "output", Output, "out", Stem . ".out", "err", Stem . ".err",
		"started", A_TickCount, "stop_cause", "", "finished", false, "generation", _UserCommandGeneration,
		"acquiring", false, "completion_seen", false, "start_attempted", true, "handle", _A4CmdHandle())
	if Changes
		for Key, Value in Changes
			Entry[Key] := Value
	_UserCommandEntries["a4"] := Entry
	return Entry
}

_A4Write(Path, Text) {
	try FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
}

_A4Bytes(Path, Values*) {
	try FileDelete(Path)
	Bytes := Buffer(Values.Length)
	for Index, Value in Values
		NumPut("UChar", Value, Bytes, Index - 1)
	File := FileOpen(Path, "w")
	if Values.Length
		File.RawWrite(Bytes)
	File.Close()
}

_A4Sized(Path, Size) {
	File := FileOpen(Path, "w")
	File.Length := Size
	File.Close()
}

_A4CaptureCase(Body) {
	_A4CmdCase(_A4Captures.Bind(Body))
}

; The real captures are removed by the test itself: the module's deletion is recorded.
_A4Captures(Body, World) {
	try Body.Call(World)
	finally {
		_A4Unstub()
		loop files A_Temp . "\ergopti_a4_capture_" . A_ScriptHwnd . "_*"
			try FileDelete(A_LoopFileFullPath)
	}
}

_A4ReportSuccess(World) {
	global _UserCommandEntries
	for Output in ["type", "copy"] {
		Entry := _A4Entry(Output)
		_A4Write(Entry["out"], "line one`r`nline two`r`n`r`n")
		AssertTrue(_UserCommandDone(Entry, 0) == true)
		AssertTrue(Entry["completion_seen"] && Entry["finished"])
		AssertEqual(0, _UserCommandEntries.Count)
	}
	AssertEqual("line one`nline two", World.Typed[1])
	AssertEqual("line one`nline two", World.Copied[1])
	AssertEqual(1, World.Typed.Length)
	AssertEqual(1, World.Copied.Length)
	AssertEqual(0, World.Notices.Length)
	AssertContains(_A4LogText(World.Records), "success UserActions The command of a run_command binding exited with code 0.")
	AssertEqual(4, World.Deleted.Length, "both captures of each command are removed")
	Reads := []
	_A4Stub(_UserCommandRead, (Path) => (Reads.Push(Path), "x"))
	_UserCommandDone(_A4Entry("none"), 0)
	AssertEqual(0, Reads.Length, "a command with no output reads none")
}
Test("user command: a success delivers its output (user-command-report)",
	_A4CaptureCase.Bind(_A4ReportSuccess))

_A4ReportFailure(World) {
	Entry := _A4Entry("copy")
	_A4Write(Entry["err"], "`r`nbroken pipe`r`nmore`r`n")
	_UserCommandDone(Entry, 3)
	AssertEqual(StrReplace(StrReplace(t("user_actions.command_failed_detail"), "{1}", "3"), "{2}", "broken pipe"),
		World.Notices[1])
	AssertEqual(1, World.Notices.Length)
	AssertContains(_A4LogText(World.Records), "error UserActions The command of a run_command binding exited with code 3.")
	_UserCommandDone(_A4Entry("copy"), 5)
	AssertEqual(StrReplace(t("user_actions.command_failed"), "{1}", "5"), World.Notices[2])
	Long := _A4Entry()
	_A4Write(Long["err"], _A4Repeat("e", 201))
	_UserCommandDone(Long, 1)
	AssertContains(World.Notices[3], _A4Repeat("e", 200) . "…", "the error line is bounded")
	AssertFalse(InStr(World.Notices[3], _A4Repeat("e", 201)))
	AssertEqual(0, World.Copied.Length, "a failed command delivers nothing")
	AssertFalse(InStr(_A4LogText(World.Records), "exited with code 0"))
}
Test("user command: a failure names its code and first error line (user-command-report)",
	_A4CaptureCase.Bind(_A4ReportFailure))

_A4ReportOverflow(World) {
	Limit := TimingsGet("limits", "user_action_output_bytes")
	for Stream in ["out", "err"] {
		Entry := _A4Entry("copy")
		_A4Sized(Entry[Stream], Limit)
		AssertFalse(_UserCommandOutputOverflows(Entry), Stream . " at the bound")
		_A4Sized(Entry[Stream], Limit + 1)
		AssertTrue(_UserCommandOutputOverflows(Entry), Stream . " past the bound")
	}
	AssertFalse(_UserCommandOutputOverflows(_A4Entry()), "no capture yet")
	Entry := _A4Entry("copy")
	_A4Sized(Entry["out"], Limit + 1)
	_UserCommandDone(Entry, 0)
	AssertEqual("overflow", Entry["stop_cause"])
	AssertEqual(1, World.Notices.Length)
	AssertEqual(StrReplace(t("user_actions.command_output_too_large"), "{1}", Limit), World.Notices[1])
	AssertContains(_A4LogText(World.Records), "printed more than " . Limit . " bytes and was stopped.")
	AssertFalse(InStr(_A4LogText(World.Records), "exited with code"))
	AssertEqual(0, World.Copied.Length)
}
Test("user command: an output past its bound is refused (user-command-report)",
	_A4CaptureCase.Bind(_A4ReportOverflow))

_A4ReportStoppedKinds(World) {
	_A4Stub(TimingsGet, (Section, Key) => Key == "run_command_timeout_ms" ? 1000000 : 7)
	_UserCommandReportStopped(_A4Entry("none", Map("stop_cause", "timeout")))
	AssertEqual(StrReplace(t("user_actions.command_timeout"), "{1}", "1000"), World.Notices[1])
	AssertContains(_A4LogText(World.Records), "was stopped after 1000 seconds.")
	_UserCommandReportStopped(_A4Entry("none", Map("stop_cause", "cancelled")))
	_UserCommandReportStopped(_A4Entry("none", Map("stop_cause", "start_failure")))
	AssertEqual(1, World.Notices.Length, "a withdrawal is not announced")
	_UserCommandReportStopped(_A4Entry("none", Map("stop_cause", "timeout", "generation", -5)))
	_UserCommandReportStopped(_A4Entry("none", Map("stop_cause", "overflow", "generation", -5)))
	AssertEqual(1, World.Notices.Length)
	AssertEqual(1, World.Records.Length, "a stale command logs nothing")
}
Test("user command: only a timeout or an overflow is announced (user-command-report)",
	_A4CaptureCase.Bind(_A4ReportStoppedKinds))

_A4ReportStoppedRevoked(Cause, World) {
	_A4Stub(LoggerError, (*) => UserActions_StopCommands())
	_UserCommandReportStopped(_A4Entry("none", Map("stop_cause", Cause)))
	AssertEqual(0, World.Notices.Length, "withdrawn while it was logged: " . Cause)
}
for _A4Cause in ["timeout", "overflow"]
	Test("user command: a " . _A4Cause . " withdrawn while logged is silent (user-command-report)",
		_A4CaptureCase.Bind(_A4ReportStoppedRevoked.Bind(_A4Cause)))

_A4ReportReads(World) {
	Path := _A4Entry()["out"]
	AssertEqual("", UserActionReadCapture(Path), "no file")
	_A4Bytes(Path)
	AssertEqual("", UserActionReadCapture(Path), "an empty file")
	_A4Bytes(Path, 0xC3, 0xA9)
	AssertEqual("é", UserActionReadCapture(Path))
	_A4Bytes(Path, 0xC3, 0x28)
	AssertTrue(UserActionReadCapture(Path) == false, "malformed UTF-8")
	_A4Bytes(Path, 0x41, 0, 0x42)
	AssertTrue(UserActionReadCapture(Path) == false, "a NUL byte")
	_A4Bytes(Path, 0x41, 0x42, 0)
	AssertTrue(UserActionReadCapture(Path) == false, "a last NUL byte")
}
Test("user command: a capture is read as strict UTF-8 (user-command-report)",
	_A4CaptureCase.Bind(_A4ReportReads))

_A4Deliver(World) {
	Max := SendKeysVocabulary()["text_max_code_points"]
	AssertTrue(_UserCommandDeliver("a`n", "copy") == true)
	AssertTrue(_UserCommandDeliver(_A4Repeat("🚀", Max), "type") == true, "the limit counts characters")
	AssertTrue(_UserCommandDeliver(_A4Repeat("a", Max + 1), "type") == false)
	AssertEqual(StrReplace(t("user_actions.output_too_long_to_type"), "{1}", Max), World.Notices[1])
	AssertContains(_A4LogText(World.Records), "warn UserActions A run_command binding printed more than the " . Max)
	AssertTrue(_UserCommandDeliver(_A4Repeat("a", Max + 1), "copy") == true, "a copy has no typing limit")
	AssertTrue(_UserCommandDeliver("`r`n`r`n", "copy") == false)
	AssertContains(_A4LogText(World.Records), "warn UserActions A run_command binding printed no text")
	AssertTrue(_UserCommandDeliver(false, "copy") == false)
	AssertContains(_A4LogText(World.Records), "error UserActions A run_command binding printed text that is not UTF-8")
	AssertEqual(t("user_actions.output_not_text"), World.Notices[2])
	AssertEqual(2, World.Copied.Length)
	AssertEqual(1, World.Typed.Length)
}
Test("user command: what is delivered and what is refused (user-command-report)",
	_A4CaptureCase.Bind(_A4Deliver))

_A4DeliverRefused(World) {
	global _UserActionPorts
	for Answer, Delivered in Map(0, false, 1, true) {
		_UserActionPorts["copy"] := _A4Answer.Bind(Answer)
		_UserActionPorts["type"] := _A4Answer.Bind(Answer)
		AssertTrue(_UserCommandDeliver("a", "copy") == Delivered)
		AssertTrue(_UserCommandDeliver("a", "type") == Delivered)
		AssertEqual(2, World.Records.Length, "the two refusals are logged and no success, answer " . Answer)
	}
	Text := _A4LogText(World.Records)
	AssertContains(Text, "error UserActions The output of a run_command binding could not be copied.")
	AssertContains(Text, "error UserActions The output of a run_command binding could not be typed.")
	AssertEqual(2, World.Records.Length)
}

_A4Answer(Answer, *) {
	return Answer
}
Test("user command: a port that refuses is logged (user-command-report)",
	_A4CaptureCase.Bind(_A4DeliverRefused))

; Ownership lost at its n-th check: nothing after it may happen.
_A4Owned(State) {
	State.Checks += 1
	return State.Checks < State.LostAt
}

_A4DeliverLosing(Text, Output, Checks, World) {
	loop Checks {
		State := {Checks: 0, LostAt: A_Index}
		AssertTrue(_UserCommandDeliver(Text, Output, _A4Owned.Bind(State)) == false, "lost at " . A_Index)
		AssertEqual(A_Index, State.Checks)
		AssertEqual(0, World.Copied.Length + World.Typed.Length + World.Notices.Length,
			"nothing reaches the user once lost at " . A_Index)
	}
}
for _A4Case in [["copy", "a", "copy", 2], ["type", "a", "type", 3], ["rejected text", false, "copy", 2],
	["too long", "", "type", 3]]
	Test("user command: a delivery stops when withdrawn, " . _A4Case[1] . " (user-command-report)",
		_A4CaptureCase.Bind(_A4DeliverLosingCase.Bind(_A4Case*)))

_A4DeliverLosingCase(Name, Text, Output, Checks, World) {
	if Name == "too long"
		Text := _A4Repeat("a", SendKeysVocabulary()["text_max_code_points"] + 1)
	_A4DeliverLosing(Text, Output, Checks, World)
}
