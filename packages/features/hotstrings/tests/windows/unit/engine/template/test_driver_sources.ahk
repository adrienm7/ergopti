; tests/unit/hotstrings/engine/template/test_driver_sources.ahk

; ==============================================================================
; MODULE: Hotstring Template Sources of the Driver
; DESCRIPTION:
; What each {variable} of a template reads on a real desktop: the clipboard, the
; selection, the browser's address, the window in front, the account and the
; personal information, and the reason it gives when it cannot be read. A fake
; worker answers for the browser; the window is this test's own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk





; ==========================
; ==========================
; ======= 1/ Reading =======
; ==========================
; ==========================

; A request with some time left, as a fetch hands it to a source.
_TDS_Request(RemainingMs := 1000) {
	return { Finished: false, Remaining: (*) => RemainingMs,
		Options: Map("poll_ms", 15, "limits", Map("file_max_bytes", 20)) }
}

; Asks one source and returns « value:… » or « reason:… », "" while it is silent.
_TDS_Ask(Name, Argument := "", Request := 0) {
	Box := { Answer: "", Calls: 0 }
	Take(Result) {
		Box.Calls += 1
		Box.Answer := Result.Has("value") ? "value:" . Result["value"] : "reason:" . Result["reason"]
	}
	HsTplDefaultSources()[Name].Call(Argument, IsObject(Request) ? Request : _TDS_Request(), Take)
	return Box
}

_TDS_AssertAnswer(Expected, Name, Argument, Message) {
	Box := _TDS_Ask(Name, Argument)
	AssertTrue(Box.Answer == Expected, Message . ": " . Box.Answer)
	AssertEqual(1, Box.Calls, Message . ", answered once")
}

; The window in front, which a refused activation is explained by.
_TDS_InFront() {
	Hwnd := WinExist("A")
	return Hwnd ? WinGetProcessName(Hwnd) . " " . WinGetClass(Hwnd) . " « " . WinGetTitle(Hwnd) . " »" : "no window"
}

; Runs Body(Window) while a window of this test is in front.
_TDS_WithWindow(Title, Body) {
	Window := Gui("+AlwaysOnTop", Title)
	Edit := Window.AddEdit("w200", "typed text")
	Window.Show("w220 h60")
	try {
		WinActivate("ahk_id " . Window.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) != 0, "the test window comes in front of " . _TDS_InFront())
		Edit.Focus()
		Body.Call(Window)
	} finally Window.Destroy()
}





; ================================
; ================================
; ======= 2/ Plain sources =======
; ================================
; ================================

_TDS_Clipboard() {
	Saved := ClipboardAll()
	try {
		A_Clipboard := "copied by the user"
		_TDS_AssertAnswer("value:copied by the user", "clipboard", "", "the clipboard's text")
		CBClipboardOwner.active["template-source-test"] := Map("suppress_paste", true)
		try _TDS_AssertAnswer("reason:unavailable", "clipboard", "", "while the driver borrows it for a paste")
		finally CBClipboardOwner.active.Delete("template-source-test")
	} finally A_Clipboard := Saved
}
Test("template sources: {clipboard} reads the user's text, never the driver's own paste (template-driver-sources)",
	_TDS_Clipboard)

_TDS_WindowAndAccount() {
	_TDS_WithWindow("Letter to the bank", Body)
	Body(Window) {
		_TDS_AssertAnswer("value:Letter to the bank", "title", "", "the title of the window in front")
		SplitPath(A_AhkPath, , , , &Program)
		_TDS_AssertAnswer("value:" . Program, "app", "", "its program, without .exe")
	}
	_TDS_AssertAnswer("value:" . A_UserName, "user", "", "the account")
	_TDS_AssertAnswer("value:" . A_ComputerName, "host", "", "the computer")
	_TDS_AssertAnswer("value:" . I18nGetLocale(), "lang", "", "the driver's language")
	AssertTrue(A_UserName != "" && A_ComputerName != "" && I18nGetLocale() != "", "each has a value to read")
}
Test("template sources: the window, the account, the computer and the language (template-driver-sources)",
	_TDS_WindowAndAccount)

_TDS_PersonalInformation() {
	global Features, PersonalInformation
	SavedFeatures := Features
	HadInfo := IsSet(PersonalInformation)
	SavedInfo := HadInfo ? PersonalInformation : 0
	Features := ManifestBuildFeaturesMap()
	Family := Features["hotstrings"]["dynamic"]
	Leaf := ConfigLeaf.TEXT_EXPANSION_PERSONAL_INFORMATION
	PersonalInformation := Map("iban", "FR76", "age", 42)
	try {
		Family[Leaf] := Map("enabled", true)
		_TDS_AssertAnswer("value:FR76", "pi", "iban", "a field of the personal information")
		_TDS_AssertAnswer("value:42", "pi", "age", "a number is read as text")
		_TDS_AssertAnswer("reason:not_found", "pi", "nickname", "an unknown field")
		PersonalInformation := unset
		_TDS_AssertAnswer("reason:unavailable", "pi", "iban", "no personal information was loaded")
		PersonalInformation := Map("iban", "FR76")
		Family[Leaf] := Map("enabled", false)
		_TDS_AssertAnswer("reason:unavailable", "pi", "iban", "the family is off")
		Family.Delete(Leaf)
		_TDS_AssertAnswer("reason:unavailable", "pi", "iban", "a configuration without the family")
		Features := unset
		_TDS_AssertAnswer("reason:unavailable", "pi", "iban", "no configuration yet")
	} finally {
		Features := SavedFeatures
		PersonalInformation := HadInfo ? SavedInfo : unset
	}
}
Test("template sources: {pi} reads a field only while the personal family is on (template-driver-sources)",
	_TDS_PersonalInformation)

_TDS_PersonalFolderFile() {
	global ScriptInformation
	Folder := A_Temp . "\template_file_source_" . ProcessExist()
	DirCreate(Folder)
	HadPath := ScriptInformation.Has("PersonalTomlPath")
	SavedPath := HadPath ? ScriptInformation["PersonalTomlPath"] : ""
	ScriptInformation["PersonalTomlPath"] := Folder . "\personal.toml"
	try {
		FileOpen(Folder . "\note.txt", "w", "UTF-8-RAW").Write("twenty bytes at most")
		FileOpen(Folder . "\long.txt", "w", "UTF-8-RAW").Write("twenty-one bytes here")
		_TDS_AssertAnswer("value:twenty bytes at most", "file", "note.txt", "a file beside the personal hotstrings")
		_TDS_AssertAnswer("reason:unavailable", "file", "long.txt", "a file over the limit")
		_TDS_AssertAnswer("reason:not_found", "file", "absent.txt", "a missing file")
	} finally {
		if HadPath
			ScriptInformation["PersonalTomlPath"] := SavedPath
		else
			ScriptInformation.Delete("PersonalTomlPath")
		DirDelete(Folder, true)
	}
}
Test("template sources: {file} reads beside the personal hotstrings, up to the limit (template-driver-sources)",
	_TDS_PersonalFolderFile)





; ================================
; ================================
; ======= 3/ Selected text =======
; ================================
; ================================

_TDS_Selection() {
	global _SelectionCaptureJob, _AHK_SendBatch
	_Stub_WithOutputHost("", () =>
		_TDS_AssertAnswer("reason:unavailable", "selection", "", "a window nobody can name"))
	_Stub_WithOutputHost("windowsterminal.exe", () =>
		_TDS_AssertAnswer("reason:not_supported", "selection", "", "a terminal has no selection to copy"))
	Saved := ClipboardAll()
	try _Stub_WithOutputHost("notes.exe", Body)
	finally {
		if IsObject(_SelectionCaptureJob)
			_SelectionCaptureFinish(_SelectionCaptureJob, "", false, "test end")
		A_Clipboard := Saved
	}
	Body() {
		_TDS_WithWindow("A text to copy", (Window) => TestTimersHeld(Ask.Bind(Window)))
	}
	Ask(Window) {
		Box := _TDS_Ask("selection")
		AssertTrue(IsObject(_SelectionCaptureJob), "the copy is under way")
		AssertEqual("", Box.Answer, "and nothing is answered before it ends")
		Job := _SelectionCaptureJob
		Job["callback"].Call("the selected words")
		AssertEqual("value:the selected words", Box.Answer, "the copied text is the value")
		Job["on_empty"].Call()
		AssertEqual("value:", Box.Answer, "nothing selected is an empty value, not a refusal")
		; A capture still starting refuses the next one.
		Job["starting"] := true
		try _TDS_AssertAnswer("reason:unavailable", "selection", "", "another copy is starting")
		finally Job["starting"] := false
	}
}
Test("template sources: {selection} copies the selected text, or says why it cannot (template-driver-sources)",
	_TDS_Selection)





; ========================================
; ========================================
; ======= 4/ The browser's address =======
; ========================================
; ========================================

; Makes this test's window a browser whose worker answers through Posted.
_TDS_WithBrowser(Body) {
	global UIA
	SplitPath(A_AhkPath, &Program)
	Program := StrLower(Program)
	Fields := ["handle", "worker_hwnd", "pending", "post_fn", "spawn_fn", "start_failure_tick", "memory_load_fn",
		"starting_generation", "request_generation", "worker_generation", "worker_process_handle"]
	Saved := Map()
	for Field in Fields
		Saved[Field] := UIASWState.%Field%
	HadUia := IsSet(UIA)
	SavedUia := HadUia ? UIA : 0
	UIA := {}
	_HsTplBrowserProcesses()[Program] := true
	Posted := []
	UIASWState.handle := { terminateAsync: (*) => true }, UIASWState.worker_hwnd := 4242, UIASWState.pending := 0
	UIASWState.post_fn := (Hwnd, Generation, Code) => (Posted.Push([Hwnd, Generation, Code]), true)
	try _TDS_WithWindow("A web page", (Window) => Body.Call(Window, Posted))
	finally {
		if IsObject(UIASWState.pending)
			SetTimer(UIASWState.pending["deadline_fn"], 0)
		for Field, Value in Saved
			UIASWState.%Field% := Value
		_HsTplBrowserProcesses().Delete(Program)
		UIA := HadUia ? SavedUia : unset
	}
	; A worker the driver could not stop would forbid every later start in this process.
	AssertEqual(0, UIASWState.cleanup_debt.Length, "the browser's worker is stopped for good")
}

_TDS_BrowserAddress() {
	_TDS_WithWindow("Not a browser", (Window) =>
		_TDS_AssertAnswer("reason:no_browser_url", "url", "", "another program has no address"))
	_TDS_WithBrowser((Window, Posted) => TestTimersHeld(Body.Bind(Window, Posted)))
	Body(Window, Posted) {
		global UIA, UIASW_URL_REQUEST_CODE
		for Answer in [["ok", Map("Text", "https://example.org/a"), "value:https://example.org/a"],
				["ok", Map(), "value:"], ["denied", Map(), "reason:permission_missing"],
				["timeout", Map(), "reason:cancelled"], ["no_url", Map(), "reason:no_browser_url"],
				["failed", Map(), "reason:unavailable"]] {
			Box := _TDS_Ask("url")
			AssertEqual("", Box.Answer, "the worker is asked, not waited for")
			Request := Posted[Posted.Length]
			AssertEqual(UIASW_URL_REQUEST_CODE, Request[3], "for the address of the browser")
			Context := UIASWState.pending["context"]
			AssertEqual(Window.Hwnd, Context["Hwnd"], "of the window in front")
			SplitPath(A_AhkPath, &Program)
			AssertEqual(StrLower(Program), Context["ProcName"])
			UIASW_Complete(Request[2], UIASWState.worker_generation, Answer[1], Answer[2])
			AssertEqual(Answer[3], Box.Answer, "when the worker says « " . Answer[1] . " »")
			AssertEqual(1, Box.Calls)
		}
		UIASWState.post_fn := (*) => false
		Refused := _TDS_Ask("url")
		AssertEqual("reason:unavailable", Refused.Answer, "a worker that takes no request")
		UIA := unset
		_TDS_AssertAnswer("reason:not_supported", "url", "", "without the reader")
	}
}
Test("template sources: {url} reads the address of the browser in front (template-driver-sources)",
	_TDS_BrowserAddress)

_TDS_BrowserWorkerBusy() {
	_TDS_WithBrowser(Body)
	Body(Window, Posted) {
		Busy := Map("deadline_fn", (*) => 0)
		UIASWState.pending := Busy
		Late := _TDS_Ask("url", , _TDS_Request(15))
		AssertEqual("reason:cancelled", Late.Answer, "no time is left for another turn")
		Wanted := _TDS_Request(16)
		Patient := _TDS_Ask("url", , Wanted)
		AssertEqual("", Patient.Answer, "with time left, the busy worker is asked again")
		; What is left is also the worker's own real time to answer: no slow host spends it.
		Wanted.Remaining := (*) => TEST_NATIVE_SETTLE_TIMEOUT_MS
		Given := _TDS_Request(1000)
		Gone := _TDS_Ask("url", , Given)
		Given.Finished := true
		UIASWState.pending := 0
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while Posted.Length == 0 && A_TickCount < Deadline
			Sleep(10)
		AssertEqual(1, Posted.Length, "once it is free it gets the one request still wanted")
		UIASW_Complete(Posted[1][2], UIASWState.worker_generation, "ok", Map("Text", "https://example.org"))
		AssertEqual("value:https://example.org", Patient.Answer)
		Sleep(TEST_NATIVE_QUIET_MS)
		AssertEqual(1, Posted.Length, "a finished template asks nothing more")
		AssertEqual("", Gone.Answer)
	}
}
Test("template sources: {url} waits for a busy worker, within the deadline (template-driver-sources)",
	_TDS_BrowserWorkerBusy)
