; tests/unit/updater/engine/test_install_phases.ahk

; ==============================================================================
; MODULE: Install Phases And Hand-Off Tests
; DESCRIPTION:
; Who is told how an install goes, and what the download process is given. The
; window that asked is told each step once and no other window ever is; without
; one, a failure opens a message box. What the process inherits is taken back
; from the driver's environment whatever happens.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/install_state.ahk





; ==============================
; ==============================
; ======= 1/ Who is told =======
; ==============================
; ==============================

_TIPH_Told() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterInstallObserver, _UpdaterInstallObserverEpoch
		Answer := "unset"
		Tell(Arguments*) => UpdaterLog_Of(() => Answer := _Updater_NotifyInstallPhase(Arguments*))
		AssertEqual("", Tell("installing"))
		AssertEqual(false, Answer, "nobody follows")
		Heard := []
		_UpdaterInstallObserver := (Parts*) => Heard.Push(Parts)
		Observation := _Updater_CaptureInstallObservation()
		AssertEqual("", Tell("installing"))
		AssertEqual(true, Answer)
		AssertEqual("2 installing ", Heard[1].Length . " " . Heard[1][1] . " " . Heard[1][2])
		Receipt := Map("stage", "connect")
		Tell("failed", "a.reason", Observation, Receipt)
		AssertEqual(true, Answer)
		AssertEqual("3 failed a.reason", Heard[2].Length . " " . Heard[2][1] . " " . Heard[2][2])
		AssertTrue(Heard[2][3] == Receipt)
		Tell("failed", , Observation)
		AssertEqual(false, Answer, "a failure is the last word")
		AssertEqual(2, Heard.Length)
		Install.Follow()
		Tell("restarting", , Observation)
		AssertEqual(false, Answer, "the window of a newer install hears nothing of the old one")
		Tell("failed", , {Observer: (*) => 0, Epoch: _UpdaterInstallObserverEpoch})
		AssertEqual(false, Answer)
		Tell("failed", , 0)
		AssertEqual(false, Answer)
		AssertEqual(0, Install.Phases.Length)
		Broken(*) {
			throw Error("no window")
		}
		_UpdaterInstallObserver := Broken
		AssertEqual("[ERROR] [Updater] The Versions window's install observer raised: no window.`n", Tell("installing"))
		AssertEqual(true, Answer)
	}
}
Test("updater install: the window that asked is told each step, and no other", _TIPH_Told)

_TIPH_Failures() {
	UpdaterInstall_With(Check)
	Check(Install) {
		Report(Arguments*) => _Updater_ReportInstallFailure("updater.install_error", "a.reason", Arguments*)
		Text := t("updater.install_error")
		AssertEqual(true, Report())
		AssertEqual(Text . "|Icon!", Install.Boxes[1])
		AssertEqual(true, Report(_Updater_CaptureInstallObservation(), "Iconi"))
		AssertEqual(Text . "|Iconi", Install.Boxes[2])
		Old := _Updater_CaptureInstallObservation()
		Install.Follow()
		AssertEqual(false, Report(Old), "an older install says nothing over the new one")
		AssertEqual(0, Install.Phases.Length)
		AssertEqual(true, Report())
		AssertEqual("failed|a.reason", Install.Phases[1])
		AssertEqual(2, Install.Boxes.Length, "the window shows the failure itself")
	}
}
Test("updater install: a failure is shown where the install was asked", _TIPH_Failures)





; ============================================
; ============================================
; ======= 2/ What the process is given =======
; ============================================
; ============================================

_TIPH_Build(Url := "u", Worker := "w.ps1", More*) => _Updater_BuildStagingTransport(Worker, "s.ps1", Url, "d", "n", "p", "c", 1, 2, More*)

; What a variable takes in the environment every later process inherits: 0 once
; it is gone, 1 for one left empty. Names are never reused, and Windows
; PowerShell compiles nothing once the names alone pass 65535 characters.
_TIPH_EnvironmentSize(Name) => DllCall("Kernel32\GetEnvironmentVariableW", "Str", Name, "Ptr", 0, "UInt", 0, "UInt")

_TIPH_Inherited() {
	global UPDATER_STAGING_ENV_MAX_CHARS
	Transport := _TIPH_Build()
	try {
		Wanted := ["_URL", "u", "_DIGEST", "d", "_NEW_EXE", "n", "_SWAP_PATH", "p", "_SWAP_SOURCE", "s.ps1", "_CURRENT", "c",
			"_MINIMUM", "1", "_TIMEOUT", "2", "_DOWNLOAD_MODULE", "", "_DEADLINE", "0", "_STARTED_TICK", "0", "_PROXY_POLICY", "",
			"_UPDATER_DEFAULTS", "", "_AUTHENTICATED_SIZE", "0"]
		AssertEqual(Wanted.Length // 2, Transport.Environment.Length)
		for Index, Pair in Transport.Environment {
			AssertEqual(Transport.Prefix . Wanted[Index * 2 - 1], Pair.Name)
			AssertEqual(Wanted[Index * 2], EnvGet(Pair.Name))
		}
		AssertTrue(InStr(Transport.Prefix, "_" . DllCall("GetCurrentProcessId", "UInt") . "_") > 0)
		Other := _TIPH_Build()
		AssertTrue(Other.Prefix != Transport.Prefix, "two downloads never share a value")
		_Updater_ClearStagingTransport(Other)
		Longest := Format("{:0" . UPDATER_STAGING_ENV_MAX_CHARS . "}", 0)
		_Updater_ClearStagingTransport(_TIPH_Build(Longest))
		Refusal(Arguments*) {
			try _TIPH_Build(Arguments*)
			catch ValueError as Err
				return Err.Message
			return ""
		}
		AssertEqual("Staging environment value exceeds the cmd.exe inheritance budget", Refusal(Longest . "0"))
		for Name in ["w`n.ps1", "w`r.ps1"]
			AssertEqual("Staging worker arguments unexpectedly contain a newline", Refusal("u", Name), "a command holds one line")
	} finally
		_Updater_ClearStagingTransport(Transport)
	for Pair in Transport.Environment
		AssertEqual(0, _TIPH_EnvironmentSize(Pair.Name), Pair.Name)
	_Updater_ClearStagingTransport(0)
}
Test("updater install: the download process inherits its data under one name", _TIPH_Inherited)

; The folder the download is captured in travels with the rest, once, and only
; while it is still the one this driver made.
_TIPH_Captured() {
	global UPDATER_STAGING_ENV_MAX_CHARS
	Longest := Format("{:0" . UPDATER_STAGING_ENV_MAX_CHARS . "}", 0)
	Capture := {Path: Longest, Whole: true}
	Capture.DefineProp("ValidatePaths", {Call: (This) => This.Whole})
	Refusal(Path) {
		Capture.Path := Path
		try _Updater_BindCurlCaptureTransport(Transport, Capture)
		catch as Err
			return Err.Message
		return ""
	}
	Transport := _TIPH_Build()
	try {
		Count := Transport.Environment.Length
		Capture.Whole := false
		AssertEqual("Parent-owned curl capture transport was refused.", Refusal("c"))
		Capture.Whole := true
		AssertEqual("Curl capture exceeds the private inheritance budget.", Refusal(Longest . "0"))
		AssertEqual(Count, Transport.Environment.Length, "nothing travels after a refusal")
		AssertEqual("", Refusal(Longest))
		AssertEqual(Longest, EnvGet(Transport.Prefix . "_CURL_CAPTURE"))
		AssertEqual("Curl capture transport has already been initialized.", Refusal("c"))
	} finally
		_Updater_ClearStagingTransport(Transport)
	AssertEqual(0, _TIPH_EnvironmentSize(Transport.Prefix . "_CURL_CAPTURE"))
}
Test("updater install: the download folder travels once, whole", _TIPH_Captured)

_TIPH_HalfInherited() {
	Set := [], Cleared := []
	Put(Name, Value?) {
		if !IsSet(Value)
			return Cleared.Push(Name)
		if Set.Length == 2
			throw OSError(8)
		Set.Push(Name)
	}
	UpdaterDoubles_With([[EnvSet, Put]], () => AssertThrows(() => _TIPH_Build()))
	AssertEqual(2, Cleared.Length, "what was already given is taken back")
	for Index, Name in Set
		AssertEqual(Name, Cleared[Index])
}
Test("updater install: a hand-off that fails half way leaves nothing behind", _TIPH_HalfInherited)





; ==========================================
; ==========================================
; ======= 3/ What is still to remove =======
; ==========================================
; ==========================================

; A download whose files Windows still holds is tried again, and no install may
; start before.
_TIPH_CaptureDebt() {
	global _UpdaterCurlCaptureRetry
	; What an earlier test leaves while its own second try is still to come.
	_UpdaterCurlCaptureRetry := _Updater_RetryCurlCaptureDebt
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterCurlCaptureDebt, _UpdaterCurlCaptureRetry, UPDATER_SWAP_CLEANUP_RETRY_MS
		; Another test may have left its own retry armed.
		SavedRetry := _UpdaterCurlCaptureRetry
		_UpdaterCurlCaptureRetry := 0
		Capture := _UpdaterCurlCaptureLedger()
		Answer := false, Tries := 0, Armed := [], Arms := true
		Capture.DefineProp("Retire", {Call: (*) => (Tries += 1, Answer is Error ? _TIPH_Throw(Answer) : Answer)})
		; Any part of the program may ask for a timer meanwhile: only the removal's is counted.
		Arm(Fn, DelayMs) {
			if Fn != _Updater_RetryCurlCaptureDebt
				return true
			Armed.Push([Fn, DelayMs])
			return Arms is Error ? _TIPH_Throw(Arms) : Arms
		}
		Retire() => _Updater_RetireCurlCapture(Capture)
		try UpdaterDoubles_With([[TimerArmOneShotMs, Arm]], Body)
		finally {
			_UpdaterCurlCaptureDebt.Clear()
			_UpdaterCurlCaptureRetry := SavedRetry
		}
		Body() {
			AssertEqual(true, _Updater_RetireCurlCapture(0), "no download, nothing to remove")
			AssertEqual("", UpdaterLog_Of(() => AssertEqual(false, Retire())))
			AssertEqual(1, _UpdaterCurlCaptureDebt.Count)
			AssertEqual(1, Armed.Length)
			AssertEqual(UPDATER_SWAP_CLEANUP_RETRY_MS, Armed[1][2])
			AssertEqual(false, Retire())
			AssertEqual(1, Armed.Length, "one timer for all")
			Answer := Error("in use")
			AssertEqual(false, Armed[1][1].Call())
			AssertEqual(2, Armed.Length)
			Answer := true
			AssertEqual(true, Armed[2][1].Call())
			AssertEqual(0, _UpdaterCurlCaptureDebt.Count)
			AssertEqual(4, Tries)
			Answer := false
			for Refusal in [false, Error("no timer")] {
				Arms := Refusal
				AssertEqual("[WARNING] [Updater] Curl capture retirement retry scheduling was refused; ownership debt is retained.`n", UpdaterLog_Of(Retire))
			}
			AssertEqual(1, _UpdaterCurlCaptureDebt.Count)
			Arms := true, Count := Armed.Length
			Retire()
			AssertEqual(Count + 1, Armed.Length, "the next removal arms the timer again")
		}
	}
}
_TIPH_Throw(Err) {
	throw Err
}
Test("updater install: files still held are removed later", _TIPH_CaptureDebt)

_TIPH_Artifacts() {
	Asked := []
	Answer := true
	UpdaterDoubles_With([[_Updater_RetireCurlCapture, (Owner) => (Asked.Push(Owner), Answer)]], Body)
	Body() {
		AssertEqual(true, _Updater_RetireCurlCaptureArtifacts(0))
		AssertEqual(true, _Updater_RetireCurlCaptureArtifacts({}))
		AssertEqual(true, _Updater_RetireCurlCaptureArtifacts({}, true))
		AssertEqual(0, Asked.Length)
		Files := {CurlCapture: "capture", StagingRetirement: "staged"}
		AssertEqual(true, _Updater_RetireCurlCaptureArtifacts(Files))
		AssertEqual("capture", Asked[1])
		AssertEqual("", UpdaterLog_Of(() => AssertEqual(true, _Updater_RetireCurlCaptureArtifacts(Files, true))))
		AssertEqual("staged", Asked[2], "a failed install removes the new version too")
		_Updater_RetireCurlCaptureArtifacts({CurlCapture: "capture"}, true)
		AssertEqual("capture", Asked[3])
		Answer := false
		Log := UpdaterLog_Of(() => AssertEqual(false, _Updater_RetireCurlCaptureArtifacts(Files, true)))
		AssertEqual("[WARNING] [Updater] Staged update retirement retains native file or process debt.`n", Log)
	}
}
Test("updater install: a failed install removes what it downloaded", _TIPH_Artifacts)
