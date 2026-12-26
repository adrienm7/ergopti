; tests/unit/diagnostics/engine/test_error_net_exit.ahk

; ==============================================================================
; MODULE: Error Net Exit Tests (Windows)
; DESCRIPTION:
; An uncaught error ends a detached worker or a starting driver: what the user is
; told, what is retired first, and what never reaches the standard output.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Child Process =======
; ================================
; ================================

; Runs one fatal path in a child and returns its exit code, output and events.
_ENX_Run(Mode) {
	global _DriverDir
	Base := A_Temp . "\diag_error_net_" . Mode . "_" . DllCall("Kernel32\GetCurrentProcessId", "UInt")
		. "_" . A_TickCount
	Events := Base . ".events", Output := Base . ".out"
	Child := _DriverDir . "\tests\fixtures\error_net_exit_child.ahk"
	try {
		Code := RunWait('"' . A_ComSpec . '" /d /c ""' . A_AhkPath . '" /ErrorStdOut "' . Child . '" ' . Mode
			. ' "' . Events . '" > "' . Output . '" 2>&1"', , "Hide")
		return { Code: Code, Output: FileExist(Output) ? FileRead(Output, "UTF-8") : "",
			Events: FileExist(Events) ? FileRead(Events, "UTF-8") : "" }
	} finally {
		for Path in [Events, Output]
			if FileExist(Path)
				FileDelete(Path)
	}
}





; ==============================
; ==============================
; ======= 2/ Fatal Paths =======
; ==============================
; ==============================

_ENX_Detached() {
	Result := _ENX_Run("detached")
	AssertEqual(1, Result.Code, Result.Output)
	AssertEqual("detached-worker: uncaught ValueError.", Trim(Result.Output, "`r`n"),
		"one line naming the type only: the message can hold typed text")
	AssertEqual("", Result.Events, "a worker writes no log and shows no dialog")
}
Test("error net: a detached worker ends with the error's type alone (error-net-detached)", _ENX_Detached)

_ENX_Startup() {
	Result := _ENX_Run("startup")
	AssertEqual(1, Result.Code, Result.Output)
	Lines := StrSplit(RTrim(Result.Events, "`n"), "`n")
	AssertEqual(6, Lines.Length, Result.Events)
	AssertEqual("error|", SubStr(Lines[1], 1, 6), "the failure is logged as an error")
	AssertContains(Lines[1], "|Fatal startup error during phase 'config': loader failed (loader-extra) at error_net_exit_child.ahk:")
	AssertEqual("logger-init", Lines[2], "a fault before the logger started still reaches a file")
	AssertEqual("flush|1", Lines[3])
	AssertContains(Lines[4], "msgbox|")
	AssertContains(Lines[4], Identifiers.ProductNames.ByName["app"])
	AssertContains(Lines[4], "config")
	AssertContains(Lines[4], "loader failed")
	AssertContains(Lines[4], "|Iconx")
	AssertEqual("metrics-stop", Lines[5])
	AssertEqual("hooks-stop", Lines[6])
}
Test("error net: a fault during startup is logged, shown, then the driver exits (error-net-startup)", _ENX_Startup)

_ENX_Smoke() {
	Result := _ENX_Run("smoke")
	AssertEqual(1, Result.Code, Result.Output)
	AssertFalse(InStr(Result.Events, "msgbox|"), "a smoke run never waits on a dialog")
	AssertContains(Result.Events, "hooks-stop`n")
	AssertContains(Result.Events, "exit-process|startup-smoke: uncaught ValueError during phase 'ready' in ")
}
Test("error net: a smoke run ends on any error, without a dialog (error-net-smoke)", _ENX_Smoke)

_ENX_Stuck() {
	Result := _ENX_Run("stuck")
	AssertEqual(98, Result.Code, Result.Output)
	Lines := StrSplit(RTrim(Result.Events, "`n"), "`n")
	AssertEqual("send|mask", Lines[1], "a lone Alt release would open the window menu")
	AssertEqual("send|{LAlt Up}", Lines[2])
}
Test("error net: a stuck Alt is masked, then released (error-net-stuck)", _ENX_Stuck)
