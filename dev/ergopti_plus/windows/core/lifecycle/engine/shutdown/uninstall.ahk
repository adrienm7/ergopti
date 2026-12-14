; core/lifecycle/engine/shutdown/uninstall.ahk
;
; ==============================================================================
; MODULE: Confirmed Portable Application Removal
; DESCRIPTION:
; A separate worker recycles only this compiled executable and its twin beside
; it (the full exe and the one without the AI runtime ship together). It
; receives an exact parent process handle and cannot remove anything until the
; normal shutdown coordinator has accepted every refusal gate and explicitly
; signals COMMIT.
; ==============================================================================

; The holder is initialized on first use, including in the headless test runner.
#Include ../../../logger/engine/tick_count.ahk

UninstallState() {
	static State := Map()
	return State
}

; Closes owned native handles; cancellation terminates only this exact worker.
_UninstallClose(Owner, Cancel) {
	Info := Owner.Get("ProcessInfo", 0)
	if (Info is Buffer) {
		Process := NumGet(Info, 0, "Ptr")
		ThreadHandle := NumGet(Info, A_PtrSize, "Ptr")
		NumPut("Ptr", 0, Info, 0)
		NumPut("Ptr", 0, Info, A_PtrSize)
		if Cancel && Process {
			if !PLC_TerminateProcessHandle(Process)
				LoggerError("Uninstall", "Could not cancel the exact removal worker.")
			PLC_WaitHandle(Process, 5000)
		}
		PLC_CloseNativeHandle(ThreadHandle)
		PLC_CloseNativeHandle(Process)
	}
	for Key in ["Parent", "Ready", "Commit"] {
		PLC_CloseNativeHandle(Owner.Get(Key, 0))
		Owner[Key] := 0
	}
}

/**
 * The removal worker, run in place from the shipped vendor folder. It is never
 * copied to %TEMP% first: a script staged in a temporary folder and run is the
 * dropper pattern antivirus heuristics score (tools/ci/shipped-av-surface.json),
 * and the worker removes only the executable, never the folder it runs from.
 * Windows PowerShell parses the whole -File script before running it
 * (tools/test/test-windows-uninstall.cjs proves it survives its folder).
 * @param {String} VendorDir - The vendor folder of this run.
 * @returns {String} The worker's path.
 * @throws {Error} When the shipped worker is missing.
 */
UninstallWorkerScript(VendorDir) {
	Script := VendorDir . "\ergopti_uninstall.ps1"
	if !FSExists(Script)
		throw Error("The removal worker is missing: " . Script)
	return Script
}

/**
 * The other exe of the pair this run belongs to: the AI-off exe beside a
 * running full exe, or the full exe of a running AI-off exe.
 * @param {String} Running Absolute path of the running exe.
 * @param {String} FullExe Absolute path of the full exe of this run.
 * @param {String} OffExe Absolute path of the AI-off exe that serves it.
 * @param {Func} ExistsFn (Path) => whether the file exists.
 * @returns {String} The twin's path, or "" when there is none on disk.
 */
UninstallTwinExecutable(Running, FullExe, OffExe, ExistsFn := FSExists) {
	Twin := Running = FullExe ? OffExe : FullExe
	if Twin = Running
		throw ValueError("The twin exe is the running exe: " . Running)
	return ExistsFn.Call(Twin) ? Twin : ""
}

; A refused or superseded exit revokes the pending removal permanently.
UninstallCancel() {
	State := UninstallState()
	if !State.Has("Owner")
		return
	Owner := State["Owner"]
	State.Delete("Owner")
	_UninstallClose(Owner, true)
	LoggerInfo("Uninstall", "Removal authorization was canceled.")
}

; Called only after shutdown has become terminal, never from a menu callback.
UninstallCommit(Reason) {
	State := UninstallState()
	if !State.Has("Owner")
		return true
	Owner := State["Owner"]
	if Reason != "Exit" || Owner.Get("Phase", "") != "Ready" {
		UninstallCancel()
		return false
	}
	Info := Owner["ProcessInfo"]
	if PLC_WaitHandle(NumGet(Info, 0, "Ptr"), 0) != 0x102
		|| !PLC_SetEventHandle(Owner["Commit"]) {
		UninstallCancel()
		LoggerError("Uninstall", "The removal worker did not accept terminal authorization.")
		Ui_MsgBox(t("dialog.uninstall.failed"), t("dialog.uninstall.window_title"), "Icon!")
		return false
	}
	State.Delete("Owner")
	_UninstallClose(Owner, false)
	LoggerInfo("Uninstall", "Removal worker authorized to wait for this process's exit.")
	return true
}

; The source checkout is never an uninstall target. Personal data and cached
; assets are deliberately outside this operation's single-file authority.
; On a source run the About row is greyed and names why, so a click that still
; arrives does nothing: it is logged, with no failure dialog for a removal that
; was never possible.
ShowUninstallErgopti(*) {
	global _VendorDir
	if Updater_IsLocalSource() {
		LoggerInfo("Uninstall", "Uninstall ignored: this is a local version run from source, with nothing to remove.")
		return false
	}
	State := UninstallState()
	if State.Has("Owner")
		return false
	Owner := Map("Phase", "Confirming")
	State["Owner"] := Owner
	try {
		ExecutableDigest := CryptoSha256Bytes(FSReadBytesStrict(A_ScriptFullPath))
		if !RegExMatch(ExecutableDigest, "^[0-9a-f]{64}$")
			throw Error("Could not capture the executable identity")
		FullExe := AiOffVariant_FullExePath()
		TwinExe := UninstallTwinExecutable(A_ScriptFullPath, FullExe, AiOffVariant_OffExePath(FullExe))
		TwinDigest := TwinExe == "" ? "" : CryptoSha256Bytes(FSReadBytesStrict(TwinExe))
		if TwinExe != "" && !RegExMatch(TwinDigest, "^[0-9a-f]{64}$")
			throw Error("Could not capture the twin executable identity")
	} catch as Err {
		if State.Get("Owner", 0) == Owner
			UninstallCancel()
		LoggerError("Uninstall", "Executable identity capture failed: {1}.", Err.Message)
		Ui_MsgBox(t("dialog.uninstall.failed"), t("dialog.uninstall.window_title"), "Icon!")
		return false
	}
	if Ui_MsgBox(t("dialog.uninstall.confirm"), t("dialog.uninstall.window_title"), "YesNo Default2 Icon?") != "Yes" {
		if State.Get("Owner", 0) == Owner
			UninstallCancel()
		return false
	}
	if State.Get("Owner", 0) != Owner
		return false
	Owner["Phase"] := "Preparing"
	try {
		RandomBytes := Buffer(16)
		if DllCall("bcrypt\BCryptGenRandom", "Ptr", 0, "Ptr", RandomBytes,
			"UInt", RandomBytes.Size, "UInt", 2, "UInt") != 0
			throw Error("Could not create a private uninstall identity")
		Nonce := ""
		Loop RandomBytes.Size
			Nonce .= Format("{:02x}", NumGet(RandomBytes, A_Index - 1, "UChar"))
		ReadyName := "Local\ErgoptiPlus.Uninstall.Ready." . Nonce
		CommitName := "Local\ErgoptiPlus.Uninstall.Commit." . Nonce
		Owner["Script"] := UninstallWorkerScript(_VendorDir)
		Owner["Ready"] := PLC_CreateNamedManualResetEvent(ReadyName)
		Owner["Commit"] := PLC_CreateNamedManualResetEvent(CommitName)
		Owner["Parent"] := PLC_OpenCurrentProcessHandle(0x100000)
		if !Owner["Parent"]
			throw Error("Could not acquire the exact parent process")
		PowerShell := _Updater_PowerShellPath()
		Args := ShellRunner_WinPsArgv([PowerShell, "-NoProfile", "-NonInteractive"],
			"-File", Owner["Script"], "-ParentHandle", Owner["Parent"],
			"-ReadyName", ReadyName, "-CommitName", CommitName,
			"-ExpectedHash", ExecutableDigest,
			"-Executable", A_ScriptFullPath, "-FailureTitle", t("dialog.uninstall.window_title"),
			"-FailureText", t("dialog.uninstall.failed"))
		; Named only when it exists: an empty -File argument is not a reliable value.
		if TwinExe != ""
			Args.Push("-TwinExecutable", TwinExe, "-TwinExpectedHash", TwinDigest)
		Command := ""
		for Arg in Args
			Command .= (Command == "" ? "" : " ") . _Updater_QuoteCreateProcessArg(Arg)
		CommandBuffer := Buffer((StrLen(Command) + 1) * 2, 0)
		StrPut(Command, CommandBuffer, "UTF-16")
		Startup := Buffer(A_PtrSize == 8 ? 104 : 68, 0)
		NumPut("UInt", Startup.Size, Startup, 0)
		Info := Buffer(A_PtrSize * 2 + 8, 0)
		Owner["ProcessInfo"] := Info
		PLC_CreateProcessWithInheritedHandles(PowerShell, CommandBuffer, 0x08000004, Startup, Info)
		if !State.Has("Owner") || State["Owner"] != Owner
			throw Error("Removal was canceled during worker creation")
		Resumed := PLC_ResumeThreadHandle(NumGet(Info, A_PtrSize, "Ptr"))
		if Resumed["Value"] == 0xFFFFFFFF
			throw Error("Could not resume the removal worker")
		_UninstallAwaitReady(Owner, Info)
		Owner["Phase"] := "Ready"
		LifecycleNoteExitRequester("the uninstaller")
		ExitApp()
		; ExitApp returns only when an OnExit owner refuses the shutdown.
		UninstallCancel()
		Ui_MsgBox(t("dialog.uninstall.failed"), t("dialog.uninstall.window_title"), "Icon!")
		return false
	} catch as Err {
		if State.Get("Owner", 0) == Owner
			UninstallCancel()
		else
			; Cancellation can run just before CreateProcess writes the shared
			; buffer. Clean the local owner even after its global slot was revoked.
			_UninstallClose(Owner, true)
		LoggerError("Uninstall", "Removal preparation failed: {1}.", Err.Message)
		Ui_MsgBox(t("dialog.uninstall.failed"), t("dialog.uninstall.window_title"), "Icon!")
		return false
	}
}

/** Waits for this owner's READY capability without caching revocable handles. */
_UninstallAwaitReady(Owner, Info, ClockFn := unset, WaitFn := unset, SleepFn := unset) {
	Clock := IsSet(ClockFn) ? ClockFn : () => A_TickCount
	Wait := IsSet(WaitFn) ? WaitFn : PLC_WaitHandle
	Nap := IsSet(SleepFn) ? SleepFn : Sleep
	Started := Clock.Call()
	loop {
		Ready := Owner.Get("Ready", 0)
		if Wait.Call(Ready, 0) == 0 {
			; Native success belongs to the exact capability observed by this
			; wait, not to a local owner that cancellation has already retired.
			if !Ready || Owner.Get("Ready", 0) != Ready
				throw Error("The removal worker readiness was revoked during its native wait")
			return true
		}
		if TickElapsed64(Started, Clock.Call()) > 10000 || Wait.Call(NumGet(Info, 0, "Ptr"), 0) != 0x102
			throw Error("The removal worker did not become ready")
		Nap.Call(20)
	}
}
