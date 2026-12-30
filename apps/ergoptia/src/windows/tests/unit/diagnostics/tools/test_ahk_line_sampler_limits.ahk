; tests/unit/diagnostics/tools/test_ahk_line_sampler_limits.ahk

; ==============================================================================
; MODULE: Executed-Line Sampler Limits
; DESCRIPTION:
; Which window ahk-line-sampler.ahk samples among several, that a run without
; time samples nothing, and a line that ends twice. The helpers stand in test_ahk_line_sampler.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Starts one fake of the fixtures folder and waits until its window is up. Extra
; stands between the ready file and the view: the request log of a fake script.
_AHKLS_Fake(Fixture, Folder, Name, Title, Extra := "") {
	View := Folder . "\" . Name . ".view", Ready := Folder . "\" . Name . ".ready"
	FileAppend(_AHKLS_View("---- C:\work\" . Name . ".ahk", "003: Run()"), View, "UTF-8")
	Run('"' . A_AhkPath . '" /ErrorStdOut "' . A_ScriptDir . "\fixtures\diagnostics\" . Fixture . '" "' . Title . '" "'
		. Ready . '"' . Extra . ' "' . View . '"', , "Hide", &Pid)
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !FileExist(Ready) {
		AssertTrue(A_TickCount < Deadline, "the fake " . Name . " must come up")
		Sleep(20) ; host-bound: polls for the file another process writes, under a bound
	}
	return Pid
}

; Samples in front of the fakes Start opens; Body reads the report.
_AHKLS_Among(Start, Seconds, Titles, Body) {
	Folder := DiagnosticChild_Folder("ahk_line_sampler")
	Pids := []
	try {
		Start(Folder, Pids)
		Report := Folder . "\report.txt"
		Result := DiagnosticChild_Run(_AHKLS_Script(), [Seconds, Report, Titles*], Folder)
		AssertTrue(Result.Ended, "the sampler must end by itself: " . Result.Output)
		AssertEqual(0, Result.Exit, Result.Output)
		Body(FileRead(Report, "UTF-8"))
	} finally {
		for Pid in Pids
			ProcessClose(Pid)
		try DirDelete(Folder, true)
	}
}

_AHKLS_OnlyTheSuite() {
	; The other script is opened last, so it stands above every other window.
	Start(Folder, Pids) {
		for Name, Title in Map("a_suite", "C:\fake\run_all.ahk", "b_other", "C:\fake\another script")
			Pids.Push(_AHKLS_Fake("sampler_target.ahk", Folder, Name, Title, ' "' . Folder . "\" . Name . '.log"'))
	}
	Body(Report) {
		AssertContains(Report, "a_suite.ahk | 003: Run()", "the suite is sampled")
		AssertFalse(InStr(Report, "b_other.ahk"), "a script nobody named is left alone: " . Report)
	}
	_AHKLS_Among(Start, "1", [], Body)
}
Test("AHK line sampler: without a title it takes no other script than run_all.ahk (ahk-line-sampler-other-script)",
	_AHKLS_OnlyTheSuite)

_AHKLS_OnlyScripts() {
	Title := "sampler-fake-window"
	Start(Folder, Pids) {
		Pids.Push(_AHKLS_Fake("sampler_window.ahk", Folder, "ordinary", Title))
	}
	Body(Report) {
		AssertEqual("samples=0`n", Report, "a window that only shares the title is no running script")
	}
	_AHKLS_Among(Start, "1", [Title], Body)
}
Test("AHK line sampler: samples the main window of a script only (ahk-line-sampler-window-class)", _AHKLS_OnlyScripts)

_AHKLS_NoTimeNoSample() {
	Title := "sampler-fake-zero"
	Start(Folder, Pids) {
		Pids.Push(_AHKLS_Fake("sampler_target.ahk", Folder, "zero", Title, ' "' . Folder . '\zero.log"'))
	}
	Body(Report) {
		AssertEqual("samples=0`n", Report, "no time given, nothing sampled")
	}
	_AHKLS_Among(Start, "0", [Title], Body)
}
Test("AHK line sampler: a run of zero seconds samples nothing (ahk-line-sampler-zero)", _AHKLS_NoTimeNoSample)

; A source saved with doubled line ends shows them in the view.
_AHKLS_DoubledLineEnd() {
	View := _AHKLS_View("---- C:\work\twice.ahk", "003: Run()`r")
	Body(Report, Requests, *) {
		AssertEqual("samples=" . Requests.Length . "`n" . Format("{:06d}", Requests.Length) . " twice.ahk | 003: Run()`n",
			Report, "the line is counted, without its carriage returns")
	}
	_AHKLS_Sample("sampler-fake-twice", [View], ["1", "<report>", "sampler-fake-twice"], Body)
}
Test("AHK line sampler: counts a line that ends with two carriage returns (ahk-line-sampler-doubled-end)",
	_AHKLS_DoubledLineEnd)
