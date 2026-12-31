; tests/unit/metrics/engine/privacy/test_private_memory.ahk

; ==============================================================================
; MODULE: Private Window Memory Tests
; DESCRIPTION:
; A page of a private window of Chrome has the title of any window: what was typed there
; was recorded. The window is known by the blank private tab it opened on, or by the name
; it gives to screen readers. Titles and names were read from a real Chromium in each
; language (private_window_vectors.json).
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/privacy_home.ahk

global _PWM_CLASS := "Chrome_WidgetWin_1"
global _PWM_PAGE := "Example page - Google Chrome"

_PWM_Vectors() => JsonParse(FileRead(A_ScriptDir . "\..\..\common\tests\corpus\metrics\private_window_vectors.json", "UTF-8"))

; Each test starts and ends with nothing remembered.
_PWM_Run(Body, Home) {
	PrivateMemory_Reset()
	MetricsFilters.private_browsing := true
	try Body.Call()
	finally PrivateMemory_Reset()
}

_PWM_Window(Hwnd, Title, ClassName := _PWM_CLASS) => {ok: true, valid: true, last_at: 0, hwnd: Hwnd,
	process_name: "chrome.exe", title: Title, class: ClassName, failure_reason: "", timed_out: false}

; Puts a window in front the way the driver reads it.
_PWM_Front(Window) {
	AssertTrue(_MF_RefreshFocusNonCritical(true, (*) => Window, () => 1000))
	return MF_ShouldFilter()
}

_PWM_Names() {
	Wrong := ""
	for Case_ in _PWM_Vectors()["names"] {
		if PrivateMemory_IsMarkedName(Case_["title"], Case_["name"]) != Case_["private"]
			Wrong .= Case_["language"] . ": " . Case_["name"] . "`n"
	}
	AssertEqual("", Wrong)
}
Test("private memory: the names of the shared cases (metrics-private-memory-2026-12-31)",
	PrivacyHome_Run.Bind(_PWM_Run.Bind(_PWM_Names)))

_PWM_NewTabs() {
	Vectors := _PWM_Vectors(), Pages := Map(), Tabs := 0, Wrong := ""
	for Case_ in Vectors["names"]
		Pages[Case_["name"]] := true
	for Case_ in Vectors["cases"] {
		Expected := Case_["browser"] == "chrome" && Case_["private"] && !Pages.Has(Case_["title"])
		Tabs += Expected
		if PrivateMemory_IsNewTab(Case_["title"]) != Expected
			Wrong .= Case_["language"] . ": " . Case_["title"] . "`n"
	}
	AssertEqual("", Wrong)
	AssertTrue(Tabs > 20, "every language gave its blank tab")
	AssertFalse(PrivateMemory_IsNewTab("How to open a New Incognito Tab - Google Chrome"))
}
Test("private memory: the blank private tab in each language (metrics-private-memory-2026-12-31)",
	PrivacyHome_Run.Bind(_PWM_Run.Bind(_PWM_NewTabs)))

_PWM_PageAfterTheTab() {
	AssertFalse(_PWM_Front(_PWM_Window(7, _PWM_PAGE)), "an ordinary window is recorded")
	AssertTrue(_PWM_Front(_PWM_Window(8, "New Incognito Tab - Google Chrome")))
	AssertTrue(_PWM_Front(_PWM_Window(8, "Bank - Google Chrome")), "the page opened there says nothing itself")
	AssertTrue(MF_IsPrivateWindow(8, "Bank - Google Chrome"))
	AssertFalse(_PWM_Front(_PWM_Window(7, _PWM_PAGE)), "the other window is still recorded")
	AssertTrue(MF_ShouldFilterFor("Chrome.exe", "Bank - Google Chrome"), "the private window that was left")
	AssertFalse(MF_ShouldFilterFor("chrome.exe", _PWM_PAGE))
	MetricsFilters.private_browsing := false
	AssertFalse(_PWM_Front(_PWM_Window(8, "Bank - Google Chrome")), "the filter is off")
	AssertFalse(MF_ShouldFilterFor("chrome.exe", "Bank - Google Chrome"))
}
Test("private memory: a page opened from the blank tab is not recorded (metrics-private-memory-2026-12-31)",
	PrivacyHome_Run.Bind(_PWM_Run.Bind(_PWM_PageAfterTheTab)))

_PWM_OtherPrograms() {
	PrivateMemory_See(_PWM_Window(9, "New Incognito Tab - notes.txt", "Notepad"))
	AssertFalse(PrivateMemory_Has(9), "a document may have that name")
	PrivateMemory_See(_PWM_Window(9, "New Incognito Tab - Google Chrome"))
	PrivateMemory_See(_PWM_Window(10, "New Incognito Tab - Google Chrome"))
	AssertTrue(PrivateMemory_Has(10))
	AssertFalse(PrivateMemory_Has(9), "a closed window is forgotten: Windows gives its number again")
	loop PRIVATE_MEMORY_MAX_TITLES + 1
		PrivateMemory_See(_PWM_Window(10, "Page " . A_Index))
	AssertTrue(PrivateMemory.titles.Count <= PRIVATE_MEMORY_MAX_TITLES)
	AssertTrue(PrivateMemory_HasTitle("chrome.exe", "Page " . (PRIVATE_MEMORY_MAX_TITLES + 1)), "the last one is known")
}
Test("private memory: other programs, closed windows and the bound (metrics-private-memory-2026-12-31)",
	PrivacyHome_Run.Bind(_PWM_Run.Bind(_PWM_OtherPrograms)))

; A real window of the class of Chrome, never shown.
_PWM_WithChromeWindow(Body) {
	static Procedure := DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandleW", "Str", "user32", "Ptr"), "AStr", "DefWindowProcW", "Ptr")
	Name := Buffer(2 * (StrLen(_PWM_CLASS) + 1))
	StrPut(_PWM_CLASS, Name, "UTF-16")
	Class_ := Buffer(8 + 8 * A_PtrSize, 0)
	NumPut("Ptr", Procedure, Class_, 8)
	NumPut("Ptr", Name.Ptr, Class_, 8 + 7 * A_PtrSize)
	Atom := DllCall("RegisterClassW", "Ptr", Class_, "UShort")
	Hwnd := DllCall("CreateWindowExW", "UInt", 0, "Str", _PWM_CLASS, "Str", _PWM_PAGE, "UInt", 0, "Int", 0, "Int", 0,
		"Int", 9, "Int", 9, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr")
	Saved := DetectHiddenWindows(true)
	try {
		AssertTrue(Atom && Hwnd, "the window exists")
		Body.Call(Hwnd)
	} finally {
		DetectHiddenWindows(Saved)
		DllCall("DestroyWindow", "Ptr", Hwnd)
		DllCall("UnregisterClassW", "Str", _PWM_CLASS, "Ptr", 0)
	}
}

_PWM_WorkerReads(Hwnd) {
	AssertEqual(_PWM_PAGE, UIASW_WorkerWindowName(Hwnd), "the name the system gives by default is the title")
	AssertEqual("", UIASW_WorkerWindowName(Hwnd, (*) => 0), "a window without an accessible object")
	AssertEqual("", UIASW_WorkerWindowName(Hwnd, _PWM_Refuse))
	AssertEqual("", UIASW_WorkerWindowName(A_ScriptHwnd), "another program is not asked")
	AssertEqual("", UIASW_WorkerWindowName(0))
}
_PWM_Refuse(*) {
	throw Error("the window does not answer")
}
Test("private memory: the worker reads the name of a window of Chrome (metrics-private-memory-2026-12-31)",
	PrivacyHome_Run.Bind(_PWM_Run.Bind(() => _PWM_WithChromeWindow(_PWM_WorkerReads))))

; The answer of the worker about the field, with the name of its window.
_PWM_Answer(Hwnd, Text) {
	Focus := KLPasswordCache.focus_generation
	Context := Map("Hwnd", Hwnd, "Control", Hwnd, "InputEpoch", 5, "ProcName", "chrome.exe")
	return KL_OnPasswordWorkerTerminal(Hwnd, Focus, () => Hwnd, () => Context, "ok", Context,
		Map("Status", "ok", "Hwnd", Hwnd, "Control", Hwnd, "Text", Text))
}

_PWM_AnswerMarks(Hwnd) {
	AssertTrue(_PWM_Answer(Hwnd, "0`nfield"))
	AssertFalse(PrivateMemory_Has(Hwnd), "no name, nothing learned")
	AssertTrue(_PWM_Answer(Hwnd, "0`nfield`n" . _PWM_PAGE))
	AssertFalse(PrivateMemory_Has(Hwnd), "the name of an ordinary window")
	AssertFalse(_PWM_Answer(Hwnd, "0`nfield`nname`nmore"), "an answer of another shape is refused whole")
	AssertTrue(_PWM_Answer(Hwnd, "0`nfield`n" . _PWM_PAGE . " (Incognito)"))
	AssertTrue(PrivateMemory_Has(Hwnd))
	AssertTrue(_PWM_Front(_PWM_Window(Hwnd, "Bank - Google Chrome")), "every page of it from now on")
	AssertTrue(MF_ShouldFilterFor("chrome.exe", _PWM_PAGE), "and the one it was learned on")
}
Test("private memory: the name that comes with the field marks the window (metrics-private-memory-2026-12-31)",
	PrivacyHome_Run.Bind(_PWM_Run.Bind(() => _PWM_WithChromeWindow(_PWM_AnswerMarks))))
