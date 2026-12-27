; tests/unit/diagnostics/tools/test_ahk_line_sampler.ahk

; ==============================================================================
; MODULE: Executed-Line Sampler Behavior
; DESCRIPTION:
; Runs tools/diagnostics/ahk-line-sampler.ahk as its user does, in front of a fake
; target script that shows prepared « executed lines » views, and states what the
; report holds, what each refusal says and what the target was asked.
; ==============================================================================

#Requires AutoHotkey v2.0

_AHKLS_Script() => DiagnosticChild_Tool("ahk-line-sampler.ahk")

; One view as AutoHotkey lays it out: a file header, numbered lines and a footer.
_AHKLS_View(Lines*) {
	Text := ""
	for Line in Lines
		Text .= Line . "`r`n"
	return Text . "`r`nPress [F5] to refresh."
}

; Runs the sampler against a fake showing Views under Title; Body reads the result.
_AHKLS_Sample(Title, Views, Arguments, Body) {
	Folder := DiagnosticChild_Folder("ahk_line_sampler")
	Pid := 0
	try {
		Files := ""
		for Index, View in Views {
			FileAppend(View, Folder . "\view" . Index . ".txt", "UTF-8")
			Files .= ' "' . Folder . "\view" . Index . '.txt"'
		}
		Run('"' . A_AhkPath . '" /ErrorStdOut "' . A_ScriptDir . '\fixtures\diagnostics\sampler_target.ahk" "'
			. Title . '" "' . Folder . '\ready" "' . Folder . '\requests"' . Files, , "Hide", &Pid)
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !FileExist(Folder . "\ready") {
			AssertTrue(A_TickCount < Deadline, "the fake target must come up")
			Sleep(20) ; host-bound: polls for the file another process writes, under a bound
		}
		Report := Folder . "\report.txt"
		Resolved := []
		for Argument in Arguments
			Resolved.Push(Argument == "<report>" ? Report : Argument)
		Result := DiagnosticChild_Run(_AHKLS_Script(), Resolved, Folder)
		AssertTrue(Result.Ended, "the sampler must end by itself: " . Result.Output)
		AssertEqual(0, Result.Exit, "a completed sampling exits 0: " . Result.Output)
		Requests := FileExist(Folder . "\requests") ? StrSplit(RTrim(FileRead(Folder . "\requests"), "`n"), "`n", "`r") : []
		Body(FileRead(Report, "UTF-8"), Requests, Report)
	} finally {
		if Pid
			ProcessClose(Pid)
		try DirDelete(Folder, true)
	}
}

_AHKLS_Usage() {
	Folder := DiagnosticChild_Folder("ahk_line_sampler")
	try {
		for Arguments in [[], ["1"]] {
			Result := DiagnosticChild_Run(_AHKLS_Script(), Arguments, Folder)
			AssertTrue(Result.Ended, "a refusal ends at once")
			AssertEqual(2, Result.Exit, "too few arguments are refused: " . Result.Output)
			AssertEqual("Usage: ahk-line-sampler.ahk <seconds> <report> [window title]`n",
				StrReplace(Result.Output, "`r"), "the refusal says how to call it")
		}
	} finally DirDelete(Folder, true)
}
Test("AHK line sampler: refuses without a duration and a report (ahk-line-sampler-usage)", _AHKLS_Usage)

_AHKLS_HottestFirst() {
	; The first sample finds the line that sorts last by name but is the rarest.
	Rare := _AHKLS_View("---- C:\work\deep\zeta.ahk", "090: Zeta()")
	Hot := _AHKLS_View("---- C:\work\deep\alpha.ahk", "012: Total += 1 (0.02)")
	Body(Report, Requests, *) {
		Count := Requests.Length
		AssertEqual("samples=" . Count . "`n" . Format("{:06d}", Count - 1) . " alpha.ahk | 012: Total += 1 (0.02)`n"
			. "000001 zeta.ahk | 090: Zeta()`n", StrReplace(Report, "`r"), "hottest pairs first, by file base name")
		for Request in Requests
			AssertEqual("65406 0", Request, "each sample asks for the executed lines and nothing else")
		AssertTrue(Count >= 3 && Count <= 9, "one sample every quarter second during 2 s: " . Count)
	}
	_AHKLS_Sample("sampler-fake-hot", [Rare, Hot], ["2", "<report>", "sampler-fake-hot"], Body)
}
Test("AHK line sampler: counts interrupted lines and lists the hottest first (ahk-line-sampler-order)",
	_AHKLS_HottestFirst)

; The lines the refresh itself runs sit under the interrupted one, in their own file.
_AHKLS_SkipsHandler() {
	Long := "Value := " . StrReplace(Format("{:0120}", 0), "0", "x")
	View := _AHKLS_View("---- C:\work\lib.ahk", "041: Outer()", "042:    " . Long . "   ", "note without a number",
		"", "---- C:\work\menu.ahk", "100: Return", "101: MenuCommandOrigin(Name)", "102: _menudispatchcallbacks(1)",
		"103: if NotifyCode = 0", "104: ItemId := WParam & 0xFFFF", "105: return")
	; SubStr keeps 110 characters of the trimmed line.
	Kept := SubStr(Long, 1, 110)
	Body(Report, Requests, *) {
		AssertEqual("samples=" . Requests.Length . "`n" . Format("{:06d}", Requests.Length) . " lib.ahk | 042: " . Kept . "`n",
			StrReplace(Report, "`r"), "the interrupted line is named with the file it belongs to")
	}
	_AHKLS_Sample("sampler-fake-handler", [View], ["1", "<report>", "sampler-fake-handler"], Body)
}
Test("AHK line sampler: skips its own refresh handler and bounds the line (ahk-line-sampler-handler)",
	_AHKLS_SkipsHandler)

; « Return » alone is the handler; a longer return statement is the interrupted code.
_AHKLS_KeepsReturnValue() {
	View := _AHKLS_View("---- D:\top.ahk", "007: return Total", "008: Return")
	Body(Report, Requests, *) {
		AssertEqual("samples=" . Requests.Length . "`n" . Format("{:06d}", Requests.Length) . " top.ahk | 007: return Total`n",
			StrReplace(Report, "`r"), "only a bare Return is skipped; the first line of the view can name the file")
	}
	_AHKLS_Sample("sampler-fake-return", [View], ["1", "<report>", "sampler-fake-return"], Body)
}
Test("AHK line sampler: a returned value is interrupted code (ahk-line-sampler-return)", _AHKLS_KeepsReturnValue)

_AHKLS_NoHeaderThenHandlerOnly() {
	Bare := _AHKLS_View("055: Café()")
	Handler := _AHKLS_View("---- C:\work\menu.ahk", "101: MenuCommandOrigin(Name)")
	Body(Report, Requests, Path) {
		AssertEqual("samples=" . Requests.Length . "`n000001  | 055: Café()`n", StrReplace(Report, "`r"),
			"a view without header names no file; a view of handler lines counts a sample and no line")
		Bytes := FileRead(Path, "RAW")
		AssertEqual(0xBFBBEF, NumGet(Bytes, 0, "UInt") & 0xFFFFFF, "the report declares UTF-8")
	}
	_AHKLS_Sample("sampler-fake-bare", [Bare, Handler], ["1", "<report>", "sampler-fake-bare"], Body)
}
Test("AHK line sampler: a line without a known file and a handler-only view (ahk-line-sampler-bare)",
	_AHKLS_NoHeaderThenHandlerOnly)

_AHKLS_DefaultTargetAndOverwrite() {
	View := _AHKLS_View("---- C:\work\default.ahk", "003: Run()")
	Body(Report, Requests, *) {
		AssertTrue(Requests.Length > 0, "without a title the sampler looks for run_all.ahk")
		AssertContains(Report, "default.ahk | 003: Run()")
	}
	_AHKLS_Sample("C:\fake\run_all.ahk - sampled", [View], ["1", "<report>"], Body)
}
Test("AHK line sampler: samples run_all.ahk when no title is given (ahk-line-sampler-default)",
	_AHKLS_DefaultTargetAndOverwrite)

; No target is not a success to read into: the report states zero samples, and
; an older report at the same path does not survive under it.
_AHKLS_NoTarget() {
	Folder := DiagnosticChild_Folder("ahk_line_sampler")
	try {
		Report := Folder . "\report.txt"
		FileAppend("samples=999`nstale`n", Report, "UTF-8")
		Result := DiagnosticChild_Run(_AHKLS_Script(), ["1", Report, "no-such-sampled-window-" . A_TickCount], Folder)
		AssertTrue(Result.Ended, "the duration bounds the run: " . Result.Output)
		AssertEqual(0, Result.Exit, Result.Output)
		AssertEqual("samples=0`n", StrReplace(FileRead(Report, "UTF-8"), "`r"), "an absent target gives zero samples")
	} finally DirDelete(Folder, true)
}
Test("AHK line sampler: an absent target reports zero samples over any older report (ahk-line-sampler-absent)",
	_AHKLS_NoTarget)
