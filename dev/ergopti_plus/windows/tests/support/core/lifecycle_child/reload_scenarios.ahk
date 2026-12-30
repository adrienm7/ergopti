; tests/support/core/lifecycle_child/reload_scenarios.ahk

; ==============================================================================
; MODULE: Lifecycle Reload Scenarios
; DESCRIPTION:
; The reloads the child plays, from the request to the prepared driver's answer.
; ==============================================================================

#Requires AutoHotkey v2.0

LCW_Reloads() {
	Out := ""
	for Row in [["plain"], ["suspended"], ["program", "ProgramActions_Stop", 0], ["program text", "ProgramActions_Stop", "1"], ["program raise", "ProgramActions_Stop", "raise"],
			["barrier", "ConfigTransitionRetainedBarrier", {Name: "barrier"}], ["busy", "ConfigWriteAcquireLifecycleBundle", 0],
			["busy quiet", "ConfigWriteAcquireLifecycleBundle", 0], ["stale", "_ConfigWriteLeaseSelectOwner", 0], ["stale quiet", "_ConfigWriteLeaseSelectOwner", 0],
			["quiet"], ["no process", "pid", 0], ["chords", "ScriptShortcutPausedChordsCarry", 0]] {
		LCW_Reset()
		LCW.Muted := Map("PLC_OpenProcessHandle", 1, "KLPF_CancelAll", 1, "UIASW_Stop", 1, "_ConfigWriteTerminalAuthorize", 1, "_ConfigWriteTerminalCancelShutdown", 1)
		Label := Row.RemoveAt(1)
		LCW_Set("_ConfigWriteLeaseSelectOwner", {}, "FSRead", LCW_ReadBack, "FSWriteDurable", LCW_WriteDown)
		LCW_Set(Row*)
		Suspend(Label == "suspended" || Label == "chords")
		Told := ""
		Result := ReloadPreservingSuspend(0, 0, 0, InStr(Label, "quiet") ? (Stage, Path) => Told .= Stage . " " . Path : 0)
		Suspend(0)
		Out .= (Out == "" ? "" : "`n") . Label . ": " . Result . " " . (ReloadTerminalHandoffPending() is Map) . " told=" . Told . " " . RegExReplace(LCW_Trace(), "1 \d+-\d+-\d+", "INTENT")
			. " <" . RegExReplace(LCW_Lines(), "\S+ to ask", "PID to ask") . ">"
	}
	return StrReplace(StrReplace(Out, A_AhkPath, "AHK"), A_ScriptFullPath, "SCRIPT")
}
LCW_WriteDown(Path, Text) => (LCW.Answers["file"] := Text, 1)
LCW_ReadBack(Path) => LCW.Answers.Get("file", "")

LCW_JoinedReloads() {
	Lent := {Name: "lent"}, None := (*) => 0
	LCW_Reset()
	try ReloadPreservingSuspend(0, Lent)
	catch as Err
		Out := Type(Err) . ": " . Err.Message
	LCW_Reset()
	LCW_Pending()
	Out .= "`n" . ReloadPreservingSuspend() . ReloadPreservingSuspend(None) . ReloadPreservingSuspend(0, 0, None) . " " . LCW_Lines()
	; A lent bundle is the caller's until the launch, the hand-off's after it.
	LCW_Reset()
	LCW_Set("_ConfigWriteLeaseSelectOwner", {})
	Out .= "`n" . ReloadPreservingSuspend(0, Lent, None) . " acquired=" . LCW_Times("ConfigWriteAcquireLifecycleBundle") . " same=" . (ReloadTerminalHandoffPending()["bundle"] == Lent)
		. " release=" . HasMethod(ReloadTerminalHandoffPending()["release"], "Call")
	LCW_Reset()
	LCW_Set("_ConfigWriteLeaseSelectOwner", {}, "pid", 0)
	Out .= "`n" . ReloadPreservingSuspend(0, Lent, None) . " released=" . LCW_Times("_ConfigWriteTerminalRelease")
	Out .= "`n"
	for Arguments in [[0, 0, 0, 0], [None, 0, 0, 0], [0, Lent, 0, 0], [0, 0, None, 0], [0, 0, 0, None]]
		Out .= _ReloadRequestIsPlain(Arguments*)
	LCW_Reset()
	Previous := Critical("On")
	Seen := ""
	LCW_Set("ProgramActions_Stop", (*) => (Seen .= A_IsCritical, 0))
	ReloadPreservingSuspend()
	_ReloadAfterConfigWrite("timer")
	Out .= "`n" . Seen . (A_IsCritical != 0)
	Critical(Previous)
	LCW_Reset()
	Told := ""
	_ReloadPreservingSuspendRefused((Reason) => Told := Reason, "late")
	_ReloadPreservingSuspendRefused(0, "late")
	return Out . "`n" . Told . " " . LCW_Trace()
}

LCW_Workers() {
	Out := ""
	for Row in [[1, 1, 0], [1, 0, 0], [1, 0, 1], [0, 1, 0], ["raise", 1, 0], [1, "raise", 0], [1, "raise", 1], [1, 1, 1]] {
		LCW_Reset()
		LCW_Set("KLPF_CancelAll", Row[1], "UIASW_Stop", Row[2])
		UIASWState.handle := Row[3] ? {} : 0
		Out .= (Out == "" ? "" : "`n") . Row[1] . " " . Row[2] . " " . Row[3] . ": " . LifecycleRetireWorkers() . " " . LCW_Trace() . " <" . LCW_Lines() . ">"
	}
	UIASWState.handle := 0
	return Out
}

LCW_Launches() {
	LCW_Reset()
	Out := ""
	for Prepared in [0, 1] {
		Seen := ""
		Features["script"]["prepared_reload"] := Prepared
		LCW_Set("Run", (Target) => Seen := Target . " offer=" . (EnvGet("ERGOPTI_RELOAD_OFFER") != ""))
		Successor := LifecycleLaunchSuccessor({Name: "bundle"})
		Out .= (Out == "" ? "" : "`n") . Seen . " after=" . EnvGet("ERGOPTI_RELOAD_OFFER") . " " . Successor["pid"] . " " . Successor["handle"]
	}
	return StrReplace(StrReplace(Out, A_AhkPath, "AHK"), A_ScriptFullPath, "SCRIPT")
}

; The prepared driver's question, and the ordinary boot that replaces it.
LCW_Handover() {
	Out := ""
	Same := {Change: (*) => ""}, Other := {Change: (*) => "a changed file: x"}
	for Row in [["released", [Same], 0, 0x102], ["ended", [Same], 0x102, 0], ["silent", [Same], 0x102, 0x102], ["changed", [Same, Other, Same], 0, 0x102]] {
		LCW_Reset()
		ReloadHandoverPrepared.Offer := Map("pid", 9, "hwnd", 8, "event", "E"), ReloadHandoverPrepared.Files := Row[2]
		Reason := ""
		LCW_Set("PLC_OpenNamedEvent", 55, "PLC_WaitHandle", LCW_WaitAnswer.Bind(Row[3], Row[4]), "PLC_WaitServing", (*) => Sleep(5),
			"Run", (*) => Reason := EnvGet("ERGOPTI_RELOAD_FALLBACK"))
		; The real ExitApp does not come back.
		LCW_Set("ExitApp", "raise")
		try ReloadHandover_Ask("why")
		Out .= (Out == "" ? "" : "`n") . Row[1] . ": " . LCW_Trace() . " reason=" . Reason . " after=" . EnvGet("ERGOPTI_RELOAD_FALLBACK")
			. " <" . RegExReplace(LCW_Lines(), "after \d+ ms", "after N ms") . ">"
	}
	LCW_Reset()
	Out .= "`n" . ReloadHandover_ReleaseKeys() . LCW_Trace()
	for Row in [[1, 1], [0, 0]] {
		LCW_Reset()
		ReloadHandoverOffered.Event := 66
		LCW_Set("KeyboardHookGuard_RemoveHooks", Row[1], "PLC_SetEventHandle", Row[2])
		Out .= "`n" . ReloadHandover_ReleaseKeys() . " " . LCW_Trace() . " <" . LCW_Lines() . ">"
	}
	return StrReplace(StrReplace(Out, A_AhkPath, "AHK"), A_ScriptFullPath, "SCRIPT")
}
LCW_WaitAnswer(EventAnswer, ProcessAnswer, Handle, Ms) => Handle == 55 ? EventAnswer : ProcessAnswer
