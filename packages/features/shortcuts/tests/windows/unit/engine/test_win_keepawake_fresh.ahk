; tests/unit/shortcuts/engine/test_win_keepawake_fresh.ahk

; ==============================================================================
; MODULE: Keep-Awake Before Its First Session (Windows)
; DESCRIPTION:
; What the actions answer in a process that never started a session: no observer
; held, an origin at zero, a first tick that compares with nothing, and, with no
; metrics owner loaded, a session that is credited nowhere. The suite's own
; process has run sessions already, so each case loads win.ahk in a new one,
; with the pointer, the keystroke, the timings and the log replaced.
; ==============================================================================

#Requires AutoHotkey v2.0




; =========================================
; =========================================
; ======= 1/ A new process ================
; =========================================
; =========================================

; @param Body {String} What the new process does once win.ahk is loaded.
; @returns {String} What it said, one line per answer.
_WKF_Run(Body) {
	static Serial := 0
	Root := A_Temp . "\ergopti-awake-fresh-" . A_ScriptHwnd . "-" . ++Serial
	DirCreate(Root)
	Script := Root . "\subject.ahk", Answers := Root . "\answers.txt"
	Source := "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn All, Off`n"
		. "#Include " . A_ScriptDir . "\..\shortcuts\engine\win.ahk`n"
		. "OnError(Fail)`n"
		. Body . "`n"
		. "ExitApp(0)`n"
		. 'Say(Text) => FileAppend(Text . "``n", A_Args[1], "UTF-8-RAW")`n'
		. 'Fail(Problem, *) {`n`tSay("error " . Problem.Message)`n`tExitApp(3)`n}`n'
		. 'TimingsGet(Section, Key) => Key == "jitter_px" ? 3 : 600000`n'
		. 'MCGetPos() => Map("x", 500, "y", 600)`n'
		. 'MCSetPos(X, Y) => Say("move " . X . " " . Y)`n'
		. 'SendFinalResult(Text, *) => Say("send " . Text)`n'
		. "LoggerInfo(*) => 0`n"
		. 'LoggerWarn(*) => Say("warn")`n'
		. 'LoggerError(*) => Say("log error")`n'
	FileAppend(Source, Script, "UTF-8")
	Pid := 0
	try {
		Run('"' . A_AhkPath . '" /ErrorStdOut=UTF-8 "' . Script . '" "' . Answers . '"', Root, "Hide", &Pid)
		AssertEqual(0, ProcessWaitClose(Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000), "the new process must end by itself")
		AssertTrue(FileExist(Answers) != "", "the new process must answer")
		return FileRead(Answers, "UTF-8")
	} finally {
		if Pid && ProcessExist(Pid)
			ProcessClose(Pid)
		else
			DirDelete(Root, true)
	}
}




; =========================================
; =========================================
; ======= 2/ Cases ========================
; =========================================
; =========================================

_WKF_BeforeAnySession() {
	Body := 'Say("observer <" . AwakeInputHook . ">")`n'
		. "global ActivitySimulation := true`n"
		. "AwakeReturnToOrigin()`n"
		. "SimulateActivity()`n"
		. 'Say("running " . ActivitySimulation)'
	Said := _WKF_Run(Body)
	AssertTrue(RegExMatch(Said,
		"^observer <>\nmove 0 0\nmove -?[0-3] -?[0-3]\nsend \{VKFF\}\nrunning 1\n$"), Said)
}
Test("keep-awake: a process with no session yet holds nothing and compares with nothing", _WKF_BeforeAnySession)

_WKF_NoMetricsOwner() {
	Said := _WKF_Run('Say("credited " . AwakeCreditSession(0))')
	AssertEqual("credited 0`n", Said, "nothing to credit to is no failure to report")
}
Test("keep-awake: with no metrics owner a session is credited nowhere, quietly", _WKF_NoMetricsOwner)

; The length credited counts from the start tick, zero until a session starts.
_WKF_LengthFromStart() {
	Body := "global ActivitySimulation := true`n"
		. 'DllCall.DefineProp("Call", {Call: (This, Args*) => 5000})`n'
		. "StopActivitySimulation(false)`n"
		. "ExitApp(0)`n"
		. 'KL_RecordAwakeSession(Duration) {`n`tSay("duration " . Duration)`n`treturn true`n}'
	AssertEqual("duration 5000`n", _WKF_Run(Body))
}
Test("keep-awake: the credited length counts from the session's start tick", _WKF_LengthFromStart)
