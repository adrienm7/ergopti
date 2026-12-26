; tests/unit/hotstrings/engine/engine/test_output_host_receipts.ahk

; ==============================================================================
; MODULE: Receipts of the Window That Receives the Text
; DESCRIPTION:
; Which window an expansion is typed in, what the driver knows of it, and every
; reason for which it does not trust what it read.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with probes answered by Desk, then gives the resolver back.
_HOR_With(Desk, Body) {
	global _OUTPUT_HOST_CACHE, _OUTPUT_HOST_IDENTITY_PROBE, _OUTPUT_HOST_METADATA_PROBE, _OUTPUT_HOST_TITLE_PROBE
	Saved := [_OUTPUT_HOST_IDENTITY_PROBE, _OUTPUT_HOST_METADATA_PROBE, _OUTPUT_HOST_TITLE_PROBE]
	Read(Name) => (Args*) => (Desk.Calls.Push(Name . (Args.Length ? " " . _HUI_Join(Args) : "")), Desk.%Name%.Call())
	Desk.Calls := []
	try {
		OutputHostResolverConfigure(Read("identity"), Read("metadata"), Read("title"))
		return Body.Call()
	} finally OutputHostResolverConfigure(Saved*)
}

_HOR_Desk() {
	return { identity: () => Map("Hwnd", 10, "Pid", 20), metadata: () => Map("Exe", "app.exe", "Class", "Main"),
		title: () => Map("Ok", true, "Title", "Doc", "TimedOut", false) }
}

; A receipt as text, its fields in one order.
_HOR_Shown(Receipt) {
	Text := ""
	for Field in ["Valid", "Failure", "TimedOut", "Hwnd", "Pid", "Exe", "Class", "Title"]
		Text .= (A_Index > 1 ? "|" : "") . Receipt[Field]
	return Text
}

_HOR_Throw(*) {
	throw Error("busy")
}





; ======================================
; ======================================
; ======= 1/ What is known of it =======
; ======================================
; ======================================

_HOR_Known() {
	Desk := _HOR_Desk()
	_HOR_With(Desk, Body)
	Body() {
		global _OUTPUT_HOST_CACHE
		AssertTrue(_HOR_Shown(OutputHostResolve()) == "1||0|10|20|app.exe|Main|")
		AssertTrue(_HUI_Join(Desk.Calls, ";") == "identity;metadata 10|20;identity", _HUI_Join(Desk.Calls, ";"))
		Desk.Calls.Length := 0
		AssertTrue(_HOR_Shown(OutputHostResolve(true)) == "1||0|10|20|app.exe|Main|Doc")
		AssertTrue(_HUI_Join(Desk.Calls, ";") == "identity;title 10|20;identity", "what was read of the same window is kept, not its title")
		AssertEqual(4, _OUTPUT_HOST_CACHE.Count)
		Desk.identity := () => Map("Hwnd", 11, "Pid", 20), Desk.Calls.Length := 0
		AssertTrue(_HOR_Shown(OutputHostResolve()) == "1||0|11|20|app.exe|Main|")
		AssertTrue(_HUI_Join(Desk.Calls, ";") == "identity;metadata 11|20;identity", "another window of the same program is read again")
		Desk.identity := () => Map("Hwnd", 11, "Pid", 21), Desk.Calls.Length := 0
		OutputHostResolve()
		AssertTrue(_HUI_Join(Desk.Calls, ";") == "identity;metadata 11|21;identity", "and another program behind the same window")
		Asked := []
		AssertTrue(_HOR_Shown(OutputHostResolve((Exe) => (Asked.Push(Exe), 1))) == "1||0|11|21|app.exe|Main|Doc")
		AssertTrue(_HOR_Shown(OutputHostResolve((Exe) => 0)) == "1||0|11|21|app.exe|Main|", "a title nobody asks for is not read")
		AssertTrue(Asked[1] == "app.exe")
		Desk.title := () => "Plain"
		AssertTrue(_HOR_Shown(OutputHostResolve(true)) == "1||0|11|21|app.exe|Main|Plain")
		Desk.title := () => Map("Title", "Given")
		AssertTrue(_HOR_Shown(OutputHostResolve(true)) == "1||0|11|21|app.exe|Main|Given", "a title is enough")
		Desk.title := () => Map("Ok", false, "TimedOut", true)
		AssertTrue(_HOR_Shown(OutputHostResolve(true)) == "1||1|11|21|app.exe|Main|", "a busy window is still the window")
	}
}
Test("output window: what is read of it, and what is read again (output-host-receipts)", _HOR_Known)

_HOR_Paste() {
	AssertTrue(OutputHostTakesTextByPaste(Map("Valid", true, "Exe", "notepad.exe")) == true)
	AssertTrue(OutputHostTakesTextByPaste(Map("Valid", true, "Exe", "app.exe")) == false)
	AssertTrue(OutputHostTakesTextByPaste(Map("Valid", false, "Exe", "notepad.exe")) == false)
	AssertTrue(OutputHostTakesTextByPaste(Map("Exe", "notepad.exe")) == false)
	AssertTrue(OutputHostTakesTextByPaste("notepad.exe") == false)
}
Test("output window: only a window surely known is pasted in (output-host-receipts)", _HOR_Paste)

_HOR_Office() {
	Desk := _HOR_Desk()
	_HOR_With(Desk, Body)
	Body() {
		AssertTrue(MicrosoftApps() == false)
		for Exe in ["Teams.exe", "ms-teams.exe", "ONENOTE.exe", "olk.exe", "OUTLOOK.EXE", "WINWORD.EXE", "EXCEL.EXE", "POWERPNT.EXE"] {
			Program := Exe
			Desk.metadata := () => Map("Exe", Program, "Class", "Main")
			Desk.identity := () => Map("Hwnd", 100 + StrLen(Program) * 7 + Ord(Program), "Pid", 20)
			AssertTrue(MicrosoftApps() == true, Exe)
		}
		Desk.identity := _HOR_Throw
		AssertTrue(MicrosoftApps() == false, "an unknown window is none of them")
	}
}
Test("output window: the office programs are known by name (output-host-receipts)", _HOR_Office)





; ======================================
; ======================================
; ======= 2/ What is not trusted =======
; ======================================
; ======================================

_HOR_Refused() {
	Known := "10|20", Zero := "0|0"
	for Row in [["identity", _HOR_Throw, "identity_error", Zero], ["identity", () => 0, "identity_unavailable", Zero],
			["identity", () => Map("Hwnd", 10), "identity_unavailable", Zero], ["identity", () => Map("Pid", 20), "identity_unavailable", Zero],
			["identity", () => Map("Hwnd", 0, "Pid", 20), "identity_unavailable", Zero], ["identity", () => Map("Hwnd", 10, "Pid", 0), "identity_unavailable", Zero],
			["identity", () => Map("Hwnd", -1, "Pid", 20), "identity_unavailable", Zero], ["identity", () => Map("Hwnd", 10, "Pid", -1), "identity_unavailable", Zero],
			["identity", () => Map("Hwnd", "10", "Pid", 20), "identity_unavailable", Zero], ["identity", () => Map("Hwnd", 10, "Pid", "20"), "identity_unavailable", Zero],
			["metadata", _HOR_Throw, "metadata_error", Known], ["metadata", () => "app.exe", "metadata_invalid", Known],
			["metadata", () => Map("Class", "Main"), "metadata_invalid", Known], ["metadata", () => Map("Exe", "app.exe"), "metadata_invalid", Known],
			["metadata", () => Map("Exe", 5, "Class", "Main"), "metadata_invalid", Known], ["metadata", () => Map("Exe", "app.exe", "Class", 5), "metadata_invalid", Known],
			["title", _HOR_Throw, "title_error", Known], ["title", () => 5, "title_error", Known], ["title", () => Map(), "title_error", Known],
			["title", () => Map("Ok", "1", "Title", "Doc"), "title_error", Known], ["title", () => Map("Title", 5), "title_error", Known],
			["title", () => Map("Ok", false, "Title", "Doc", "TimedOut", "1"), "title_error", Known]]
		_HOR_AssertRefused(Row[1], Row[2], true, Row[3], Row[4], "answer " . A_Index)
	_HOR_AssertRefused("title", () => "Doc", _HOR_Throw, "title_policy_error", Known, "a rule that fails")
	for Wrong in ["1", 2, -1, ""]
		_HOR_AssertRefused("title", () => "Doc", ((Answer, Exe) => Answer).Bind(Wrong), "title_policy_invalid", Known, "a rule that answers neither yes nor no")
}
Test("output window: every reading that fails refuses the window with its reason (output-host-receipts)", _HOR_Refused)

_HOR_AssertRefused(Name, Answer, RequireTitle, Failure, Window, Message) {
	Desk := _HOR_Desk()
	Desk.%Name% := Answer
	_HOR_With(Desk, Body)
	Body() {
		global _OUTPUT_HOST_CACHE
		AssertTrue(_HOR_Shown(OutputHostResolve(RequireTitle)) == "0|" . Failure . "|0|" . Window . "|||", Message . ": " . _HOR_Shown(OutputHostResolve(RequireTitle)))
		AssertFalse(IsObject(_OUTPUT_HOST_CACHE), "nothing is kept of it")
	}
}

_HOR_Moved() {
	Desk := _HOR_Desk(), Turn := 0
	_HOR_With(Desk, Body)
	Body() {
		global _OUTPUT_HOST_CACHE, _OUTPUT_HOST_RESOLVE_SERIAL
		for Second in [Map("Hwnd", 11, "Pid", 20), Map("Hwnd", 10, "Pid", 21), 0] {
			Desk.identity := () => Map("Hwnd", 10, "Pid", 20)
			OutputHostResolve()
			AssertTrue(IsObject(_OUTPUT_HOST_CACHE))
			Turn := 0, Next := Second, Desk.identity := () => (Turn += 1) == 1 ? Map("Hwnd", 10, "Pid", 20) : Next
			AssertTrue(_HOR_Shown(OutputHostResolve()) == "0|focus_changed|0|10|20|||", "the window changed meanwhile")
			AssertFalse(IsObject(_OUTPUT_HOST_CACHE))
		}
		Turn := 0, Desk.identity := () => (Turn += 1) == 1 ? Map("Hwnd", 10, "Pid", 20) : _HOR_Throw()
		AssertTrue(_HOR_Shown(OutputHostResolve()) == "0|identity_error|0|10|20|||", "it could not be read again")
		; A newer reading started while this one waited: its answer is the one kept.
		Desk.identity := () => Map("Hwnd", 10, "Pid", 20)
		Newer := Map("Hwnd", 10, "Pid", 20, "Exe", "newer.exe", "Class", "Main")
		Overtake() {
			_OUTPUT_HOST_RESOLVE_SERIAL += 1
			_OUTPUT_HOST_CACHE := Newer
		}
		Desk.metadata := () => (Overtake(), Map("Exe", "app.exe", "Class", "Main")), _OUTPUT_HOST_CACHE := 0
		AssertTrue(_HOR_Shown(OutputHostResolve()) == "0|superseded|0|10|20|||")
		AssertTrue(_OUTPUT_HOST_CACHE == Newer)
		Desk.metadata := () => (Overtake(), _HOR_Throw()), _OUTPUT_HOST_CACHE := 0
		AssertTrue(_HOR_Shown(OutputHostResolve()) == "0|metadata_error|0|10|20|||")
		AssertTrue(_OUTPUT_HOST_CACHE == Newer, "an overtaken failure forgets nothing")
		Desk.identity := () => (Overtake(), 0)
		OutputHostResolve()
		AssertTrue(_OUTPUT_HOST_CACHE == Newer)
		Turn := 0, Desk.metadata := () => Map("Exe", "app.exe", "Class", "Main"), _OUTPUT_HOST_CACHE := 0
		Desk.identity := () => (Turn += 1) == 1 ? Map("Hwnd", 10, "Pid", 20) : (Overtake(), Map("Hwnd", 12, "Pid", 20))
		AssertTrue(_HOR_Shown(OutputHostResolve()) == "0|focus_changed|0|10|20|||")
		AssertTrue(_OUTPUT_HOST_CACHE == Newer)
	}
}
Test("output window: a window left while it was read is refused (output-host-receipts)", _HOR_Moved)

_HOR_Reported() {
	Logged := []
	_HUI_With([[LoggerInfo, (Source, Text, Kind) => Logged.Push("info " . Source . " " . Kind)], [LoggerWarn, (Source, Text, Kind) => Logged.Push("warn " . Source . " " . Kind)]], Body)
	Body() {
		_OutputHostLogFailure("receipts_probe")
		_OutputHostLogFailure("receipts_probe")
		_OutputHostLogFailure("identity_unavailable")
		_OutputHostLogFailure("identity_unavailable")
		_OutputHostLogFailure("receipts_probe")
	}
	AssertTrue(_HUI_Join(Logged, ";") == "warn OutputHost receipts_probe;info OutputHost identity_unavailable;warn OutputHost receipts_probe", _HUI_Join(Logged, ";"))
}
Test("output window: the same refusal is reported once in a row (output-host-receipts)", _HOR_Reported)





; ==================================
; ==================================
; ======= 3/ The real window =======
; ==================================
; ==================================

_HOR_RealWindow() {
	Window := Gui("+AlwaysOnTop", "Receipt window")
	Window.Show("w220 h60")
	Pid := DllCall("GetCurrentProcessId", "UInt")
	try {
		WinActivate("ahk_id " . Window.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) != 0, "the test window comes in front")
		Identity := _OutputHostForegroundIdentity()
		AssertTrue(Identity["Hwnd"] == Window.Hwnd && Identity["Pid"] == Pid && Identity.Count == 2)
		Metadata := _OutputHostReadMetadata(Window.Hwnd, Pid)
		AssertTrue(Metadata["Exe"] = WinGetProcessName("ahk_id " . Window.Hwnd), "its program: " . Metadata["Exe"])
		AssertTrue(Metadata["Class"] == WinGetClass("ahk_id " . Window.Hwnd))
		Title := _OutputHostReadTitle(Window.Hwnd, Pid)
		AssertTrue(Title["Ok"] && Title["Title"] == "Receipt window" && !Title["TimedOut"])
		_HTRR_Refuses("Error", "identity changed", () => _OutputHostReadMetadata(Window.Hwnd, Pid + 1), "another program behind the window")
		_HTRR_Refuses("Error", "identity changed", () => _OutputHostReadMetadata(0, 0), "no window")
		_HUI_With([[_WIReadProcessIdentityCached, (*) => { process_id: Pid + 1, name: "x" }]],
			() => _HTRR_Refuses("Error", "metadata unavailable", () => _OutputHostReadMetadata(Window.Hwnd, Pid), "a program gone meanwhile"))
		_HUI_With([[_WIReadProcessIdentityCached, (*) => 0]],
			() => _HTRR_Refuses("Error", "metadata unavailable", () => _OutputHostReadMetadata(Window.Hwnd, Pid), "a program nobody can read"))
		for Class in ["", 0]
			_HUI_With([[_WIReadClassNameLocal, ((Answer, *) => Answer).Bind(Class)]],
				() => _HTRR_Refuses("Error", "class unavailable", () => _OutputHostReadMetadata(Window.Hwnd, Pid), "a window without a class"))
		for Hwnd in [0, 0x7FFFFFF0]
			_HUI_With([[WIGetForegroundHwnd, ((Answer) => Answer).Bind(Hwnd)]], () => AssertTrue(_HUI_Join([_OutputHostForegroundIdentity()["Hwnd"], _OutputHostForegroundIdentity()["Pid"]]) == "0|0"))
	} finally Window.Destroy()
}
Test("output window: the window in front is read from Windows (output-host-receipts)", _HOR_RealWindow)
