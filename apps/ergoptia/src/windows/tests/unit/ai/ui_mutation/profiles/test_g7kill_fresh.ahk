; tests/unit/ai/ui_mutation/profiles/test_g7kill_fresh.ahk

; ==============================================================================
; MODULE: Prompt Editor Mutation Tests: a fresh process
; DESCRIPTION:
; Runs the prompt editor module in its own AutoHotkey process, where its load
; time state has not yet been overwritten by any opening.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Load-time state =======
; ==================================
; ==================================

_G7K_FreshEditor() {
	static Retained := []
	Directory := A_Temp . "\ergopti_g7k_" . DllCall("GetCurrentProcessId", "uint") . "_" . A_TickCount
	DirCreate(Directory)
	State := {done: false, exit: "", output: "", errors: ""}
	Done(ExitCode, Output, Errors) {
		State.done := true, State.exit := ExitCode, State.output := Output, State.errors := Errors
	}
	; The module comes first: its initialisers must have run before the probes.
	Source := '#Requires AutoHotkey v2.0`n#Warn All, Off`n#NoTrayIcon`n#SingleInstance Off`n'
		. 'OnError((Err, *) => (FileAppend("RAISED " . Err.Message, "*"), ExitApp(9)))`n'
		. "#Include " . _DriverProductionFileForSymbol("_PromptEdWeb_BeginContext") . "`n"
		. 't(Key, *) => Key`n'
		. 'Early := _PromptEdWeb_IsCurrentContext("", 1)`n'
		. 'Torn := _PromptEdWeb_Reset()`n'
		. 'First := _PromptEdWeb_BeginContext(0).Epoch`n'
		. 'FileAppend("current=" . Early . " reset=" . Torn . " first=" . First, "*")`n'
		. 'ExitApp(0)`n'
	Task := 0, Quiesced := true
	try {
		Script := Directory . "\child.ahk"
		AssertTrue(FSWriteCreateDurable(Script, Source))
		Task := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut", Script], Done, , , 65536)
		Quiesced := false
		AssertTrue(Task.start())
		Started := A_TickCount
		while !State.done && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		AssertTrue(State.done, "the child must exit by itself")
		AssertEqual(0, State.exit, State.output . State.errors)
		AssertEqual("current=0 reset=1 first=1", State.output,
			"no context is current before the first opening, which is the first epoch")
	} finally {
		if IsObject(Task) {
			try Quiesced := Task.requestTerminate() == true
			catch
				Quiesced := false
		}
		if Quiesced
			DirDelete(Directory, true)
		else {
			Retained.Push({task: Task, directory: Directory, state: State})
			throw Error("The child process retains retirement debt.")
		}
	}
}
Test("prompt editor g7kill: a fresh process has no open context", _G7K_FreshEditor)
