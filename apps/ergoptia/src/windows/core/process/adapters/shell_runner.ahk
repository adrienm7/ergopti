; core/process/adapters/shell_runner.ahk

; ==============================================================================
; MODULE: ShellRunner Adapter (AutoHotkey)
; DESCRIPTION:
; Wraps RunWait (synchronous shell) and Run + SetTimer polling (async subprocess)
; behind a stable adapter surface so domain modules can execute shell commands
; and spawn subprocesses without a direct dependency on those AHK primitives.
;
; FEATURES & RATIONALE:
; 1. ShellRunner_Exec(): synchronous shell execution via RunWait + temp file.
;    Returns the stdout string. Best-effort — failures return "".
; 2. ShellRunner_Spawn(): async subprocess via native process-handle polling. Calls
;    OnDone(exit_code, stdout, stderr) when the process exits. OnChunk streaming
;    is unsupported on AHK (no native stdout pipe interception); a nil-check on
;    the callback makes the parameter accepted but silently ignored.
; 3. ShellRunner_SpawnTreeOwned(): async subprocess whose cmd.exe wrapper is
;    assigned to a kill-on-close Job Object before its first instruction. Its
;    exact process HANDLE is reaped before Job accounting is polled;
;    terminate() returns true only after ActiveProcesses reaches zero.
; 4. All Run/RunWait invocations are wrapped in try/catch so a launch failure
;    never propagates to the caller as an unhandled exception.
; 5. A child inherits its own standard streams and nothing else, and a capture
;    that another process still holds once its task has ended is retried, then
;    left to the next process's sweep, never reported as an error.
;
; SYMMETRY NOTE:
; This adapter mirrors macos/core/process/adapters/shell_runner.lua (Hammerspoon). The surface
; (exec / spawn + handle.start / handle.terminate) is intentionally identical so
; modules that need to be ported can rely on the same contract. Windows handles
; additionally expose optional detach(), requestTerminate(), and terminateAsync()
; helpers. requestTerminate() keeps completion ownership while asking Windows to
; kill the process tree, which lets a canceled owner reap private staging output
; even when the kill request fails. None is part of the shared surface.
; ShellRunner is an OS-infrastructure helper, not a formal port contract — it has
; no counterpart in _shared/core/ports/ — it wraps Windows-only process spawning.
; ==============================================================================

#Include ../../../metrics/engine/perf/phase_stats.ahk

#Include ../../logger/engine/tick_count.ahk

#Include system_programs.ahk



; ===================================
; ===================================
; ======= 1/ Global State ===========
; ===================================
; ===================================

; Map of task_id => exact state Map for all in-flight legacy async tasks. Every
; registry winner verifies ObjPtr(state) before taking ownership, so a stale
; snapshot cannot retire a successor which happens to reuse the same task ID.
global _SR_ActiveTasks  := Map()

; Terminal claims retain native capabilities until their checked close succeeds
global _SR_LegacyReleaseOwners := Map()

; Completed results awaiting callback admission are independent of native debt
global _SR_PendingCallbacks := Map()

; Monotonic counter used to generate unique per-task IDs and temp-file names.
global _SR_TaskCounter  := 0
global _SR_CaptureSerial := 0

; Whether the global completion-poll timer is currently armed.
global _SR_PollRunning  := false

; Poll interval in ms — fast enough to detect sub-second processes without
; hammering the CPU; 100 ms is the floor for a responsive completion callback.
global _SR_POLL_INTERVAL_MS := 100

; Legacy lifecycle phases and start verdicts. The numeric values are internal;
; named constants keep every transition readable in the state-machine tests.
global SR_LEGACY_PHASE_READY := 0
global SR_LEGACY_PHASE_STARTING := 1
global SR_LEGACY_PHASE_RUNNING := 2
global SR_LEGACY_PHASE_TERMINAL := 3
global SR_LEGACY_START_REFUSED := 0
global SR_LEGACY_START_BEGUN := 1
global SR_LEGACY_START_ALREADY_ACTIVE := 2

; Native tree-owned tasks use a separate registry because their lifetime is
; keyed by exact HANDLEs, not reusable PIDs. The two APIs intentionally coexist:
; latency-sensitive legacy owners still depend on ShellRunner_Spawn's async
; taskkill contract, while screenshot workers require synchronous tree teardown.
global _SR_TreeOwnedTasks := Map()
; Includes unpublished launch bundles: a failed close must not erase ownership
global _SR_TreeNativeDebts := Map()
global _SR_TreePollRunning := false

; Win32 constants used by the Job Object transport. Keep every value named: a
; wrong creation/limit flag silently changes process-lifetime semantics.
global SR_TREE_CREATE_SUSPENDED := 0x00000004
global SR_TREE_CREATE_NO_WINDOW := 0x08000000
global SR_TREE_JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE := 0x00002000
global SR_TREE_JOB_OBJECT_BASIC_ACCOUNTING_INFORMATION := 1
global SR_TREE_JOB_OBJECT_EXTENDED_LIMIT_INFORMATION := 9
global SR_TREE_WAIT_OBJECT_0 := 0
global SR_TREE_WAIT_TIMEOUT := 258
global SR_ERROR_FILE_NOT_FOUND := 2
global SR_ERROR_PATH_NOT_FOUND := 3
global SR_TREE_WAIT_FAILED := 0xFFFFFFFF
global SR_TREE_TERMINATE_EXIT_CODE := 1
global SR_TREE_BASIC_ACCOUNTING_BYTES := 48
global SR_TREE_ACTIVE_PROCESSES_OFFSET := 40
; TerminateJobObject is forceful but completion is asynchronous. Give accounting
; 500 ms to observe ActiveProcesses=0, yielding every 10 ms so keyboard messages
; remain dispatchable. On timeout the kill-on-close handle is closed and the
; caller receives false plus a diagnostic; no unbounded wait is permitted.
global SR_TREE_TERMINATION_CONFIRM_BUDGET_MS := 500
global SR_TREE_TERMINATION_CONFIRM_POLL_MS := 10
global SR_TREE_ACCOUNTING_FAILURE_LIMIT := 2

; CreateProcessW with bInheritHandles gives the child EVERY inheritable handle
; this process holds at that instant unless a handle list names the ones to
; pass. STARTUPINFOEXW is STARTUPINFOW followed by the attribute-list pointer.
global SR_EXTENDED_STARTUPINFO_PRESENT := 0x00080000
global SR_PROC_THREAD_ATTRIBUTE_HANDLE_LIST := 0x00020002
global SR_STARTUPINFO_BYTES := (A_PtrSize = 8) ? 104 : 68
global SR_ERROR_INSUFFICIENT_BUFFER := 122

; Refusals that another process's open handle causes, which clear when that
; handle closes: a sharing or lock violation on the capture file, and its folder
; held open or still listing a delete-pending file. A scanner such as Windows
; Defender opens a file its writer has just closed, so a capture can stay locked
; for a moment after its whole tree has exited; any other refusal is a failure.
global SR_ERROR_SHARING_VIOLATION := 32
global SR_ERROR_LOCK_VIOLATION := 33
global SR_ERROR_DIR_NOT_EMPTY := 145
; A capture still locked after this long is left, with one warning, to the sweep
; of the next process, so a stuck foreign handle cannot keep the pollers armed or
; refuse legacy launches for the rest of the session.
global SR_CAPTURE_LOCK_BUDGET_MS := 5000
; Private capture folders are A_Temp\<prefix><owner PID>_<serial>; the sweep
; recognises a folder whose owner has exited by this same name.
global SR_CAPTURE_DIR_PREFIX := "ergopti_sr_capture_"
; Finished tree-owned claims whose capture a foreign handle still locks
global _SR_TreeCaptureDebts := Map()
; The first capture allocation of a process sweeps its dead predecessors' folders
global _SR_CaptureSweepDone := false


; ShellRunner is deliberately valid as an isolated adapter file.  The normal
; driver includes logger.ahk before it, but direct /validate with #Warn must not
; report LoggerError as an unassigned local.  Resolve the logger dynamically and
; keep OutputDebug as a non-throwing diagnostic fallback for standalone use.
;
; The resolution is a dynamic variable dereference, NOT Func("LoggerError").
; In AHK v2 Func is the native CLASS, not a name-lookup built-in, so calling it
; raises `ValueError: Invalid base` every single time — measured, not assumed.
; That throw was caught by this helper's own try and fell through to
; OutputDebug, which is invisible without a debugger attached. Every shell_runner
; error the driver has ever produced was therefore discarded, including the ones
; explaining why a shell-out failed.
_SR_LogError(FormatString, Args*) {
	try {
		LoggerFn := %"LoggerError"%
		LoggerFn.Call("adapters.shell_runner", FormatString, Args*)
	} catch as Err {
		try OutputDebug("[adapters.shell_runner] " . Format(FormatString, Args*))
	}
}

; The same dynamic logger resolution for the other levels. Level is the logger
; function suffix ("Debug", "Info", "Warn").
_SR_LogAt(Level, FormatString, Args*) {
	try {
		LoggerName := "Logger" . Level
		LoggerFn := %LoggerName%
		LoggerFn.Call("adapters.shell_runner", FormatString, Args*)
	} catch as Err {
		try OutputDebug("[adapters.shell_runner] " . Format(FormatString, Args*))
	}
}

; Names the program a composed command runs, never its arguments: a command line
; can carry user text (a path under the profile, a clipboard value, a query).
; @param Cmd {String}
; @returns {String}
_SR_ProgramName(Cmd) {
	if !(Cmd is String) || !RegExMatch(Cmd, '^\s*(?:"([^"]+)"|(\S+))', &M)
		return "unknown"
	SplitPath(M[1] != "" ? M[1] : M[2], &Name)
	return (Name != "" && RegExMatch(Name, "^[\w.+-]+$")) ? Name : "unknown"
}

; Names the program of a spawned executable, never its arguments: unlike a composed
; command, the executable is a whole path, spaces included.
; @param Executable {String}
; @returns {String}
_SR_ExecutableName(Executable) {
	if !(Executable is String)
		return "unknown"
	SplitPath(Executable, &Name)
	return (Name != "" && RegExMatch(Name, "^[\w.+-]+$")) ? Name : "unknown"
}

; Reports a process exit with its status and duration. The first exit of each
; program is logged, then at most one line per program per window (carrying the
; number of runs it summarises), unless a run is slow — a slow child is exactly
; what a user-visible stall has to be traced to. Debug level through the dynamic
; logger lookup, for the same standalone-validity reason as _SR_LogError.
; @param Program {String}
; @param Status {Any} Exit code.
; @param DurationMs {Integer}
; @returns {Boolean} Whether a line was written.
_SR_RecordExit(Program, Status, DurationMs) {
	static WINDOW_MS := 60000
	static SLOW_MS := 1000
	static LastLogged := Map()
	static Suppressed := Map()
	Now := A_TickCount
	PhaseStats_AddMs("process." . Program, DurationMs)
	if (LastLogged.Has(Program) && (Now - LastLogged[Program]) < WINDOW_MS && DurationMs < SLOW_MS) {
		Suppressed[Program] += 1
		return false
	}
	Skipped := Suppressed.Get(Program, 0)
	; The count comes first: a timer that ends the same program between the two
	; lines must find one.
	Suppressed[Program] := 0
	LastLogged[Program] := Now
	try {
		LoggerFn := %"LoggerDebug"%
		LoggerFn.Call("adapters.shell_runner",
			"Process '{1}' exited (status={2}, {3} ms, {4} similar run(s) since the last line).",
			Program, String(Status), DurationMs, Skipped)
	} catch as Err {
		try OutputDebug("[adapters.shell_runner] exit record failed: " . Err.Message)
	}
	return true
}

; LoggerError force-flushes to disk. A failed fire-and-forget tree-kill launch
; must still be diagnosed, but never by putting FileOpen/FileAppend back on the
; latency-sensitive terminateAsync() stack. SetTimer's negative period queues a
; one-shot callback after the current AHK thread returns to the message loop.
_SR_DeferLogError(FormatString, Args*) {
	try SetTimer(_SR_LogError.Bind(FormatString, Args*), -1)
	catch as Err {
		try OutputDebug("[adapters.shell_runner] failed to defer diagnostic: "
			. Err.Message . " | " . Format(FormatString, Args*))
	}
}





; ====================================
; ====================================
; ======= 2/ Synchronous Shell =======
; ====================================
; ====================================

/**
 * Executes a shell command synchronously and returns its stdout.
 * Stdout and stderr are both captured. The command is executed via cmd.exe.
 * Failures return an empty string — the adapter never raises.
 * @param {string} Cmd Shell command string (passed to cmd.exe /c).
 * @return {string} stdout+stderr output, or "" on any error.
 */
ShellRunner_Exec(Cmd) {
	if (Type(Cmd) != "String" or Cmd = "") {
		return ""
	}
	; Run passes a NUL-terminated command line: the prefix would run without
	; the capture redirection that follows it.
	if _SR_HasNul(Cmd) {
		_SR_LogError("exec() refused for '{1}': the command contains NUL, which a native command line cannot carry.",
			_SR_ProgramName(Cmd))
		return ""
	}

	CaptureDir := ""
	try CaptureDir := _SR_AcquireCaptureDirectory()
	catch as Err {
		_SR_LogError("exec() capture allocation failed: {1}", Err.Message)
		return ""
	}
	TmpFile := CaptureDir . "output.tmp"
	Result := ""

	try {
		; /c closes cmd.exe after the command; "Hide" avoids a console flash.
		; Stdout and stderr are both redirected so callers can inspect errors.
		;
		; The whole "Cmd > TmpFile 2>&1" tail must be wrapped in ONE extra pair
		; of quotes. cmd.exe's /c argument only strips a quote pair when the
		; FIRST and LAST character of the text following /c are both a quote;
		; quoting only Cmd (leaving the redirection outside) makes the last
		; character `1` instead, so the strip never fires and cmd.exe tries to
		; run the literal quoted token as a command name — the redirection is
		; silently never applied and TmpFile is never created (reproduced with
		; a standalone probe: identical RunWait call, only the extra outer
		; quote pair differs between a silent no-op and a working capture).
		Started := A_TickCount
		ExitCode := RunWait(ShellRunner_SystemProgramCommand("cmd.exe", '/c "' . Cmd . ' > "' . TmpFile . '" 2>&1"'), , "Hide")
		_SR_RecordExit(_SR_ProgramName(Cmd), ExitCode, A_TickCount - Started)
	} catch as Err {
		; The program name only: the command line can carry user text.
		_SR_LogError("exec() failed for '{1}': {2}", _SR_ProgramName(Cmd), Err.Message)
	} finally {
		if FileExist(TmpFile) {
			try Result := FileRead(TmpFile)
			catch as Err
				_SR_LogError("exec() capture read failed: {1}", Err.Message)
		}
		; RunWait returns on cmd.exe's exit alone; a foreign handle that outlives
		; it leaves the folder to the next process's sweep.
		try {
			Refusal := _SR_CaptureRemove(Map("TmpFile", TmpFile, "CaptureDir", CaptureDir))
			if Refusal
				_SR_LogAt("Warn", "exec() capture is still locked by another process (Win32 {1}); the next start's sweep removes it.",
					Refusal)
		} catch as Err
			_SR_LogError("exec() capture cleanup failed: {1}", Err.Message)
	}

	return Trim(Result, "`r`n")
}





; ===================================
; ===================================
; ======= 3/ Async Subprocess =======
; ===================================
; ===================================

/**
 * The module folder of that executable. A driver started from PowerShell 7 inherits
 * its PSModulePath, whose folders hold modules built for another engine.
 * @returns {String} Absolute path under the Windows directory.
 */
ShellRunner_WinPsModulePath() {
	SplitPath(ShellRunner_WinPsPath(), , &Directory)
	return Directory . "\Modules"
}

; The version the workers' script text is written for.
global SHELL_RUNNER_MIN_WIN_PS_VERSION := "5.1"

; The program's name, from its one spelling: the compiled script's antivirus
; surface counts every other copy.
_ShellRunner_WinPsStem() {
	SplitPath(ShellRunner_WinPsPath(), , , , &Stem)
	return Stem
}

/**
 * The installed version, from the registry, whose names ignore case: starting
 * the program would cost a process at every start of the driver.
 * @returns {String} "" when it is not installed.
 */
ShellRunner_WinPsVersion() {
	Stem := _ShellRunner_WinPsStem()
	return RegRead("HKLM\SOFTWARE\Microsoft\" . Stem . "\3\" . Stem . "Engine", Stem . "Version", "")
}

/**
 * Says at start, in words, that the workers cannot run. Scheduled after the boot
 * is ready, since a modal dialog freezes the auto-execute thread under it.
 * @param {Func} VersionFn Test seam, ShellRunner_WinPsVersion by default.
 * @param {Func} NoticeFn Test seam taking the text, a dialog by default.
 * @returns {Boolean} True when the version is supported.
 */
ShellRunner_CheckWinPsAtStart(VersionFn := 0, NoticeFn := 0) {
	global SHELL_RUNNER_MIN_WIN_PS_VERSION
	Version := HasMethod(VersionFn, "Call") ? VersionFn.Call() : ShellRunner_WinPsVersion()
	if (Version != "" && VerCompare(Version, SHELL_RUNNER_MIN_WIN_PS_VERSION) >= 0)
		return true
	Name := "Windows " . StrReplace(StrTitle(_ShellRunner_WinPsStem()), "shell", "Shell")
	LoggerError("ShellRunner", "{1} {2} is required, found '{3}'.", Name, SHELL_RUNNER_MIN_WIN_PS_VERSION, Version)
	Text := StrReplace(t(Version == "" ? "startup.winps_missing" : "startup.winps_too_old"),
		"{1}", SHELL_RUNNER_MIN_WIN_PS_VERSION)
	Text := StrReplace(StrReplace(Text, "{2}", Version), "{3}", Name)
	if HasMethod(NoticeFn, "Call")
		NoticeFn.Call(Text)
	else
		Ui_MsgBox(Text, Name, "Icon!")
	return false
}

/**
 * The one spelling of every PowerShell stage's argv: Leading, then the
 * execution policy, then Args. RemoteSigned, for this process only, runs the
 * local unsigned scripts Ergopti ships or writes, which the default Windows
 * client policy (Restricted) refuses, and still refuses an unsigned script
 * downloaded from the internet. A Group Policy setting overrides it either
 * way. No stage asks for a hidden window style: each launcher hides the
 * console itself (CREATE_NO_WINDOW or the "Hide" show command).
 * @param {Array} Leading The items before the policy: the stage's switches,
 *   after the executable when the caller builds a whole command line.
 * @param {String} Args The stage's own arguments (-File or -Command first).
 * @returns {Array}
 */
ShellRunner_WinPsArgv(Leading, Args*) {
	if !(Leading is Array)
		throw TypeError("Leading arguments must be an Array", -1, Type(Leading))
	Out := Leading.Clone()
	Out.Push("-ExecutionPolicy", "RemoteSigned")
	Out.Push(Args*)
	return Out
}

/**
 * The arguments a PowerShell stage starts with: no profile, no prompt, and
 * the execution policy, followed by Args.
 * @param {String} Args The stage's own arguments (-File or -Command first).
 * @returns {Array}
 */
ShellRunner_WinPsArgs(Args*) {
	return ShellRunner_WinPsArgv(["-NoProfile", "-NonInteractive"], Args*)
}

/**
 * Spawns an async subprocess and returns an opaque handle.
 * The handle exposes start(), terminate(), and the optional Windows-only
 * processId()/detach()/terminateAsync(); all are safe on a not-yet-started or
 * already-exited process. processId() identifies the native root process while
 * detach() only retires OnDone ownership; the poller still reaps output.
 *
 * Stdout and stderr are captured to a temp file; both are passed to OnDone as
 * the stdout argument (stderr is always "" to match the macOS contract surface).
 *
 * OnChunk streaming is accepted in the signature but silently ignored: AHK has
 * no native mechanism to intercept a subprocess's stdout mid-run without
 * COM-based pipe redirection, which would require a dedicated background thread.
 *
 * Every argument must be single-line. Native inherited handles capture output
 * without interpreting percent variables or shell operators in literal Args.
 *
 * @param {string}        Executable Absolute path to the binary (e.g. "C:\...\curl.exe").
 * @param {Array}         Args       Array of single-line string arguments (no shell expansion).
 * @param {Func|unset}    OnDone     Completion callback: fn(exit_code, stdout, stderr).
 * @param {Func|unset}    OnChunk    Streaming callback (accepted but unused on AHK).
 * @return {Object}       Handle with start() and terminate() methods.
 */
ShellRunner_Spawn(Executable, Args, OnDone?, OnChunk?) {
	global _SR_TaskCounter
	local previous_critical := Critical("On")
	local task_id := 0
	try task_id := ++_SR_TaskCounter
	finally Critical(previous_critical)
	; Index of the first Arg carrying a newline, or 0 when every Arg is single-line.
	local bad_arg_index := 0
	; Index of the first NUL-bearing value (0 = the executable), or -1 when none.
	local nul_arg_index := _SR_HasNul(Executable) ? 0 : -1
	for Arg in Args {
		if (bad_arg_index = 0 and (InStr(Arg, "`n") or InStr(Arg, "`r")))
			bad_arg_index := A_Index
		if (nul_arg_index < 0 and _SR_HasNul(Arg))
			nul_arg_index := A_Index
	}
	local command_line := nul_arg_index < 0 ? _SR_BuildDirectCommandLine(Executable, Args) : ""

	local state := _SR_LegacyNewState(task_id, "",
		IsSet(OnDone) && IsObject(OnDone) ? OnDone : 0)
	state["PhaseProgram"] := _SR_ExecutableName(Executable)
	state["PhaseStartedTick"] := A_TickCount
	local handle := {}

	; AHK v2 fat-arrow bodies must be a single expression — a multi-statement
	; block after `=>` is a parse error that aborts tokenising the WHOLE
	; compilation unit (Ergoptia.ahk #Includes this adapter). Nested named
	; functions close over the enclosing locals the same way, so start()/
	; terminate() are defined as ordinary nested functions instead.
	_SR_HandleStart(*) {
		; Refuse before allocating a capture owner or spawning anything.
		if nul_arg_index >= 0 {
			_SR_LogError("spawn() refused for '{1}': {2} contains NUL, which a native command line cannot carry.",
				_SR_ProgramName(nul_arg_index = 0 ? "" : Executable),
				nul_arg_index = 0 ? "the executable path" : "argument " . nul_arg_index)
			return false
		}
		if bad_arg_index {
			_SR_LogError("spawn() refused for '{1}': argument {2} contains a newline. Native process arguments must be single-line; stage a multi-line payload to a file and pass the path instead.",
				Executable, bad_arg_index)
			return false
		}
		if state["Phase"] = SR_LEGACY_PHASE_READY && !_SR_LegacyDrainReleases()
			return false
		local start_verdict := _SR_LegacyBeginStart(state)
		if start_verdict = SR_LEGACY_START_ALREADY_ACTIVE {
			return true
		}
		if start_verdict = SR_LEGACY_START_REFUSED
			return false

		local spawned_pid := 0
		try {
			state["CaptureDir"] := _SR_AcquireCaptureDirectory()
			state["TmpFile"] := state["CaptureDir"] . "output.tmp"
			_SR_LegacyCreateDirect(Executable, command_line, state["TmpFile"], state)
			spawned_pid := state["Native"]["Pid"]
			local publication := _SR_LegacyPublishStart(state, spawned_pid)
			if !publication["Published"] {
				local cancelled_claim := publication["Claim"]
				if IsObject(cancelled_claim)
					_SR_LegacyTerminateClaim(cancelled_claim, true)
				return false
			}
			_SR_EnsurePoller()
			; requestTerminate() owns completion even when it arrives while Run is
			; pumping. Publish first, then issue the deferred tree-kill request so
			; the ordinary poller can still reap output and invoke OnDone.
			if publication["RequestKill"]
				_SR_LegacyRequestTreeKill(spawned_pid)
			return !publication["StartCanceled"]
		} catch as Err {
			local failed_claim := _SR_LegacyFailStart(state, spawned_pid)
			if IsObject(failed_claim)
				_SR_LegacyTerminateClaim(failed_claim, true)
			_SR_LogError("spawn.start() failed for '{1}': {2}", Executable, Err.Message)
			return false
		}
	}

	_SR_HandleTerminate(*) {
		local claim := _SR_LegacyClaimTerminate(state)
		if !IsObject(claim) {
			if state["Phase"] = SR_LEGACY_PHASE_TERMINAL && state["TerminalOwner"] != "completion"
				claim := state["TerminalClaim"]
			else
				return state["Phase"] = SR_LEGACY_PHASE_READY
		}
		return IsObject(claim) && _SR_LegacyTerminateClaim(claim, true)
	}

	; Retire callback ownership without touching the live process. A caller which
	; holds a native process HANDLE can terminate that exact process without a PID
	; reuse race, then detach the shell callback while the ordinary poller reaps the
	; cmd.exe wrapper and its temp file.
	_SR_HandleDetach(*) {
		return _SR_LegacyClaimDetach(state)
	}

	_SR_HandleProcessId(*) {
		return _SR_LegacyProcessId(state)
	}

	; Ask Windows to terminate the process tree without retiring the task or its
	; OnDone callback. Owners which stage output privately need that callback even
	; after cancellation: taskkill itself can fail, and the naturally completing
	; worker must then be observed so its stage can be removed without publication.
	_SR_HandleRequestTerminate(*) {
		local pid_to_kill := _SR_LegacyClaimRequestTerminate(state)
		return _SR_LegacyRequestTreeKill(pid_to_kill)
	}

	; Fire-and-forget tree kill for latency-sensitive owners. ProcessClose can
	; block inside TerminateProcess when a filter driver stalls; callers such as
	; the keyboard-thread UIA deadline have already retired logical ownership and
	; must not replace a bounded provider wait with an unbounded synchronous kill.
	_SR_HandleTerminateAsync(*) {
		local outcome := _SR_LegacyClaimAsyncTerminate(state)
		if !outcome["Accepted"]
			return false
		return _SR_LegacyRequestTreeKill(outcome["Pid"])
	}

	handle.start          := _SR_HandleStart
	handle.terminate      := _SR_HandleTerminate
	handle.processId      := _SR_HandleProcessId
	handle.detach         := _SR_HandleDetach
	handle.requestTerminate := _SR_HandleRequestTerminate
	handle.terminateAsync := _SR_HandleTerminateAsync

	return handle
}

; Creates the one identity object shared by the handle and registry. A shallow
; registry Clone keeps this exact Map reference, which makes ObjPtr a stable
; stale-snapshot discriminator across every lifecycle callback.
_SR_LegacyNewState(TaskId, TmpFile, OnDone) {
	local callback_token := _SR_CompletionNewToken(OnDone)
	local state := Map(
		"TaskId", TaskId,
		"Identity", 0,
		"Phase", SR_LEGACY_PHASE_READY,
		"Pid", 0,
		"Native", 0,
		"ProcessDiagnostic", "",
		"TerminalClaim", 0,
		"TmpFile", TmpFile,
		"CaptureDir", "",
		"CallbackToken", callback_token,
		"CancelLaunch", false,
		"TerminationRequested", false,
		"AsyncTerminationRequested", false,
		"TerminalOwner", "")
	state["Identity"] := ObjPtr(state)
	return state
}

; Caller owns Critical. Identity is checked both against the state's immutable
; token and the live registry object; copying the token into another Map is not
; sufficient to claim a task.
_SR_LegacyRegistryOwnsLocked(State) {
	if !(State is Map) || ObjPtr(State) != State.Get("Identity", 0)
		return false
	local task_id := State["TaskId"]
	if !_SR_ActiveTasks.Has(task_id)
		return false
	local current := _SR_ActiveTasks[task_id]
	return current is Map
		&& ObjPtr(current) = ObjPtr(State)
		&& current.Get("Identity", 0) = State["Identity"]
}

; The first caller moves READY to STARTING. Re-entrant start() calls which Run
; pumps see STARTING and do not launch a second process.
_SR_LegacyBeginStart(State) {
	local previous_critical := Critical("On")
	try {
		local phase := State["Phase"]
		if phase = SR_LEGACY_PHASE_READY {
			if State["TerminationRequested"]
				return SR_LEGACY_START_REFUSED
			State["Phase"] := SR_LEGACY_PHASE_STARTING
			return SR_LEGACY_START_BEGUN
		}
		if phase = SR_LEGACY_PHASE_STARTING
			|| phase = SR_LEGACY_PHASE_RUNNING
			|| phase = SR_LEGACY_PHASE_TERMINAL
			return SR_LEGACY_START_ALREADY_ACTIVE
		return SR_LEGACY_START_REFUSED
	} finally {
		Critical(previous_critical)
	}
}

; Caller owns Critical. Non-completion claims retire the callback immediately;
; completion keeps one shared revocation token reachable from both state and
; claim until callback dispatch takes its own final ownership transition.
_SR_LegacyBuildClaimLocked(State, Pid, FireDone, Owner) {
	local callback_token := State["CallbackToken"]
	if !FireDone
		_SR_LegacyDetachCallbackLocked(State)
	State["Phase"] := SR_LEGACY_PHASE_TERMINAL
	State["Pid"] := 0
	State["TerminalOwner"] := Owner
	local claim := Map(
		"TaskId", State["TaskId"],
		"Identity", State["Identity"],
		"Pid", Pid,
		"TmpFile", State["TmpFile"],
		"CaptureDir", State.Get("CaptureDir", ""),
		"Owner", Owner,
		"Native", State["Native"],
		"ReleaseRequested", false,
		"ReleaseBusy", false,
		"ReleaseDiagnostic", "",
		"ReleaseArmDiagnostic", "",
		"CapturePending", State["TmpFile"] != "" || State.Get("CaptureDir", "") != "",
		"TeardownRequested", false,
		"TeardownComplete", false,
		"CleanupBusy", false,
		"ProcessExited", false,
		"TreeKillAccepted", false,
		"DirectKillAccepted", false,
		"UseDirectFallback", false,
		"TreeKillFn", 0,
		"DirectKillFn", 0,
		"CleanupDiagnostics", Map(),
		"PhaseProgram", State.Get("PhaseProgram", ""),
		"PhaseStartedTick", State.Get("PhaseStartedTick", 0))
	_SR_CompletionInitClaim(claim, callback_token)
	State["Native"] := 0
	State["TerminalClaim"] := claim
	if IsObject(claim["Native"]) || claim["CapturePending"]
		_SR_LegacyReleaseOwners[ObjPtr(claim)] := claim
	return claim
}

; Publishes a completed native launch atomically. Synchronous cancellation which arrived
; while Run pumped messages wins a private claim; async cancellation is instead
; published detached so no blocking teardown returns to the interrupted stack.
_SR_LegacyPublishStart(State, Pid) {
	local previous_critical := Critical("On")
	try {
		if State["Phase"] != SR_LEGACY_PHASE_STARTING
			return Map("Published", false, "Claim", 0,
				"RequestKill", false, "StartCanceled", false)
		if State["CancelLaunch"] || Pid = 0 {
			local cancelled_claim := _SR_LegacyBuildClaimLocked(
				State, Pid, false, "launch_cancelled")
			return Map("Published", false, "Claim", cancelled_claim,
				"RequestKill", false, "StartCanceled", false)
		}
		local task_id := State["TaskId"]
		if _SR_ActiveTasks.Has(task_id) {
			local collision_claim := _SR_LegacyBuildClaimLocked(
				State, Pid, false, "identity_collision")
			return Map("Published", false, "Claim", collision_claim,
				"RequestKill", false, "StartCanceled", false)
		}
		State["Pid"] := Pid
		State["Phase"] := SR_LEGACY_PHASE_RUNNING
		_SR_ActiveTasks[task_id] := State
		local start_cancelled := State["AsyncTerminationRequested"]
		return Map("Published", true, "Claim", 0,
			"RequestKill", State["TerminationRequested"] || start_cancelled,
			"StartCanceled", start_cancelled)
	} finally {
		Critical(previous_critical)
	}
}

; Claims a launch which threw, including the narrow case where publication won
; but arming the poller failed. No cleanup starts until the registry entry and
; callback have been retired under Critical.
_SR_LegacyFailStart(State, SpawnedPid) {
	local previous_critical := Critical("On")
	try {
		local phase := State["Phase"]
		if phase = SR_LEGACY_PHASE_RUNNING {
			if !_SR_LegacyRegistryOwnsLocked(State)
				return 0
			_SR_ActiveTasks.Delete(State["TaskId"])
			return _SR_LegacyBuildClaimLocked(State,
				State["Pid"], false, "start_failed")
		}
		if phase = SR_LEGACY_PHASE_STARTING
			return _SR_LegacyBuildClaimLocked(State,
				State["Pid"] != 0 ? State["Pid"] : SpawnedPid, false, "start_failed")
		return 0
	} finally {
		Critical(previous_critical)
	}
}

; terminate() before start is deliberately a no-op. Once Run is in flight it
; records a launch cancellation; once published it atomically wins the exact
; registry entry before any process or filesystem work begins.
_SR_LegacyClaimTerminate(State) {
	local previous_critical := Critical("On")
	try {
		local phase := State["Phase"]
		if phase = SR_LEGACY_PHASE_READY
			return 0
		if phase = SR_LEGACY_PHASE_STARTING {
			State["CancelLaunch"] := true
			_SR_LegacyDetachCallbackLocked(State)
			State["TerminalOwner"] := "terminate_pending_launch"
			return 0
		}
		if phase = SR_LEGACY_PHASE_TERMINAL {
			_SR_LegacyDetachCallbackLocked(State)
			return 0
		}
		if phase != SR_LEGACY_PHASE_RUNNING
			return 0
		if !_SR_LegacyRegistryOwnsLocked(State)
			return 0
		_SR_ActiveTasks.Delete(State["TaskId"])
		return _SR_LegacyBuildClaimLocked(State,
			State["Pid"], false, "terminate")
	} finally {
		Critical(previous_critical)
	}
}

; Completion owns the same exact-identity transition as terminate(). The winner
; removes the task before FileRead, FileDelete, or callback dispatch.
_SR_LegacyClaimCompletion(TaskId, SnapshotState) {
	local previous_critical := Critical("On")
	try {
		if !(SnapshotState is Map)
			return 0
		if SnapshotState["TaskId"] != TaskId
			return 0
		if SnapshotState["Phase"] != SR_LEGACY_PHASE_RUNNING
			return 0
		if !_SR_LegacyRegistryOwnsLocked(SnapshotState)
			return 0
		_SR_ActiveTasks.Delete(TaskId)
		return _SR_LegacyBuildClaimLocked(SnapshotState,
			SnapshotState["Pid"], true, "completion")
	} finally {
		Critical(previous_critical)
	}
}

; Caller owns Critical. The callback token stays reachable through State after a
; completion claim leaves the registry, so detach/terminate can still revoke a
; callback which has not crossed its final dispatch linearization point.
_SR_LegacyDetachCallbackLocked(State) {
	local token := State["CallbackToken"]
	if token["Detached"]
		return true
	if token["DispatchClaimed"]
		return false
	token["Detached"] := true
	token["Callback"] := 0
	return true
}

; Detach is remembered before start and is exact after publication. A stale
; handle cannot clear a successor's callback under a reused task ID.
_SR_LegacyClaimDetach(State) {
	local previous_critical := Critical("On")
	try {
		if State["Phase"] = SR_LEGACY_PHASE_RUNNING
			&& !_SR_LegacyRegistryOwnsLocked(State)
			return false
		return _SR_LegacyDetachCallbackLocked(State)
	} finally {
		Critical(previous_critical)
	}
}

; requestTerminate() deliberately differs from terminate(): before start it
; makes the later start refuse, and after publication it retains OnDone so the
; owner can observe a naturally completing worker when taskkill fails.
_SR_LegacyClaimRequestTerminate(State) {
	local previous_critical := Critical("On")
	try {
		local phase := State["Phase"]
		if phase = SR_LEGACY_PHASE_READY {
			State["TerminationRequested"] := true
			return 0
		}
		if phase = SR_LEGACY_PHASE_STARTING {
			; Run already owns a launch. Publication will preserve this request and
			; hand the returned PID back to start() for a deferred tree kill.
			State["TerminationRequested"] := true
			return 0
		}
		if phase != SR_LEGACY_PHASE_RUNNING
			return 0
		if !_SR_LegacyRegistryOwnsLocked(State)
			return 0
		State["TerminationRequested"] := true
		return State["Pid"]
	} finally {
		Critical(previous_critical)
	}
}

; Async termination retires callback ownership but leaves the exact state in
; the registry so the ordinary poller can delete captured output off the caller's
; latency-sensitive stack.
_SR_LegacyClaimAsyncTerminate(State) {
	local previous_critical := Critical("On")
	try {
		local outcome := Map("Accepted", false, "Pid", 0)
		local phase := State["Phase"]
		if phase = SR_LEGACY_PHASE_READY {
			; The controller may retire a published handle before start reaches
			; BeginStart. Preserve cancellation after its watchdog is removed so
			; the interrupted start cannot resume into an untracked process.
			State["TerminationRequested"] := true
			State["AsyncTerminationRequested"] := true
			outcome["Accepted"] := _SR_LegacyDetachCallbackLocked(State)
			return outcome
		}
		if phase = SR_LEGACY_PHASE_STARTING {
			; Unlike synchronous terminate(), keep the returning PID poller-owned.
			; start() will publish this detached state, launch taskkill, and return
			; false without ProcessClose or filesystem work on its resumed stack.
			State["AsyncTerminationRequested"] := true
			outcome["Accepted"] := _SR_LegacyDetachCallbackLocked(State)
			return outcome
		}
		if phase = SR_LEGACY_PHASE_TERMINAL {
			outcome["Accepted"] := _SR_LegacyDetachCallbackLocked(State)
			return outcome
		}
		if phase != SR_LEGACY_PHASE_RUNNING
			return outcome
		if !_SR_LegacyRegistryOwnsLocked(State)
			return outcome
		State["TerminationRequested"] := true
		State["AsyncTerminationRequested"] := true
		outcome["Accepted"] := _SR_LegacyDetachCallbackLocked(State)
		if outcome["Accepted"]
			outcome["Pid"] := State["Pid"]
		return outcome
	} finally {
		Critical(previous_critical)
	}
}

_SR_LegacyProcessId(State) {
	local previous_critical := Critical("On")
	try return State["Phase"] = SR_LEGACY_PHASE_RUNNING
		&& _SR_LegacyRegistryOwnsLocked(State) ? State["Pid"] : 0
	finally Critical(previous_critical)
}

_SR_LegacyRequestTreeKill(Pid) {
	if Pid = 0
		return true
	try {
		Run(ShellRunner_SystemProgramCommand("taskkill.exe", "/PID " . Pid . " /T /F"), , "Hide")
		return true
	} catch as Err {
		_SR_DeferLogError("process-tree termination request failed for PID {1}: {2}",
			Pid, Err.Message)
		return false
	}
}

_SR_CompletionNewToken(Callback) {
	return Map("Callback", IsObject(Callback) ? Callback : 0,
		"Detached", false, "DispatchClaimed", false)
}

_SR_CompletionInitClaim(Claim, Token) {
	local previous_critical := Critical("On")
	try {
		if Claim.Has("ClaimIdentity")
			throw Error("Completion claim is already initialized.")
		Claim["ClaimIdentity"] := ObjPtr(Claim)
		Claim["CallbackToken"] := Token
		Claim["Finished"] := false
		Claim["CompletionBusy"] := false
		Claim["CompletionResult"] := 0
	} finally {
		Critical(previous_critical)
	}
}

; Finalization is claimed before diagnostics or capture I/O can yield
_SR_CompletionBegin(Claim) {
	if !(Claim is Map)
		return false
	local previous_critical := Critical("On")
	try {
		if ObjPtr(Claim) != Claim["ClaimIdentity"] || Claim["Finished"]
			return false
		Claim["Finished"] := true
		Claim["CompletionBusy"] := true
		; One claim per process, one-shot: the phase is counted exactly once.
		if (Claim.Get("PhaseProgram", "") != "")
			PhaseStats_AddMs("process." . Claim["PhaseProgram"], A_TickCount - Claim["PhaseStartedTick"])
		return true
	} finally {
		Critical(previous_critical)
	}
}

; Whether a pause keeps the end of this task or claim until the resume.
_SR_HeldByPause(Owner) {
	return A_IsSuspended && !Owner.Get("AllowWhileSuspended", false)
}

; Takes callback ownership immediately before dispatch. Detach remains able to
; clear the shared token while completion performs exit lookup or file I/O, but
; loses explicitly once this short Critical transition claims dispatch.
_SR_CompletionClaimCallback(Claim, &Callback) {
	Callback := 0
	local previous_critical := Critical("On")
	try {
		if !(Claim is Map) || !Claim["Finished"] || _SR_HeldByPause(Claim)
			return false
		local token := Claim["CallbackToken"]
		if token["Detached"] || token["DispatchClaimed"]
			return false
		if !IsObject(token["Callback"]) {
			token["Detached"] := true
			return false
		}
		token["DispatchClaimed"] := true
		Callback := token["Callback"]
		token["Callback"] := 0
		return true
	} finally {
		Critical(previous_critical)
	}
}

; Terminal teardown runs only after a state-machine winner has removed shared
; ownership. The direct fallback preserves the original terminate() contract;
; terminateAsync() never calls this path.
_SR_LegacyTerminateClaim(Claim, UseDirectFallback, TreeKillFn := 0, DirectKillFn := 0) {
	if !_SR_LegacyBeginTeardown(Claim, UseDirectFallback, TreeKillFn, DirectKillFn)
		return Claim["TeardownComplete"]
	try {
		if !_SR_LegacyObserveTeardownExit(Claim) {
			_SR_LegacyRequestTeardown(Claim)
			if !_SR_LegacyObserveTeardownExit(Claim)
				return false
		}
		if !_SR_LegacyCleanupCaptureDirectory(Claim)
			return false
		if !_SR_LegacyReleaseProcess(Claim)
			return false
		Claim["Finished"] := true
		Claim["TeardownComplete"] := true
		Claim["TreeKillFn"] := 0
		Claim["DirectKillFn"] := 0
		return true
	} catch as Err {
		_SR_LegacyCleanupError(Claim, "teardown", Err.Message)
		return false
	} finally {
		Claim["CleanupBusy"] := false
		if !Claim["TeardownComplete"]
			_SR_LegacyArmCleanupRetry(Claim)
	}
}

; Logical callback retirement and physical teardown have independent receipts
_SR_LegacyBeginTeardown(Claim, UseDirectFallback, TreeKillFn, DirectKillFn) {
	local previous_critical := Critical("On")
	try {
		if ObjPtr(Claim) != Claim["ClaimIdentity"]
			|| Claim["TeardownComplete"] || Claim["CleanupBusy"]
			|| (Claim["Finished"] && !Claim["TeardownRequested"])
			return false
		_SR_LegacyDetachCallbackLocked(Claim)
		_SR_LegacyReleaseOwners[ObjPtr(Claim)] := Claim
		Claim["TeardownRequested"] := true
		Claim["CleanupBusy"] := true
		Claim["UseDirectFallback"] := UseDirectFallback
		Claim["TreeKillFn"] := TreeKillFn
		Claim["DirectKillFn"] := DirectKillFn
		return true
	} finally {
		Critical(previous_critical)
	}
}

_SR_LegacyObserveTeardownExit(Claim) {
	if Claim["ProcessExited"]
		return true
	local native := Claim["Native"]
	if !IsObject(native) {
		if Claim["Pid"] != 0
			throw Error("Legacy teardown lost its process capability.")
		Claim["ProcessExited"] := true
		return true
	}
	local diagnostic := ""
	if !_SR_TreeProcessHasExited(native["ProcessHandle"], &diagnostic) {
		if diagnostic != ""
			throw Error(diagnostic)
		return false
	}
	Claim["ProcessExited"] := true
	return true
}

; Preserve the legacy asynchronous tree request, but terminate the exact root
; capability rather than reopening a PID. Acceptance is not proof of exit
_SR_LegacyRequestTeardown(Claim) {
	if !Claim["TreeKillAccepted"] {
		try {
			local accepted := IsObject(Claim["TreeKillFn"])
				? Claim["TreeKillFn"].Call(Claim["Pid"])
				: _SR_LegacyRequestTreeKill(Claim["Pid"])
			if !accepted
				throw Error("Legacy tree termination request was refused.")
			Claim["TreeKillAccepted"] := true
		} catch as Err {
			_SR_LegacyCleanupError(Claim, "tree termination", Err.Message)
		}
	}
	if Claim["UseDirectFallback"] && !Claim["DirectKillAccepted"] {
		try {
			local process_handle := Claim["Native"]["ProcessHandle"]
			local accepted := IsObject(Claim["DirectKillFn"])
				? Claim["DirectKillFn"].Call(process_handle)
				: DllCall("Kernel32\TerminateProcess", "Ptr", process_handle,
					"UInt", SR_TREE_TERMINATE_EXIT_CODE, "Int")
			if !accepted
				throw Error("TerminateProcess failed (Win32 " . A_LastError . ").")
			Claim["DirectKillAccepted"] := true
		} catch as Err {
			_SR_LegacyCleanupError(Claim, "direct termination", Err.Message)
		}
	}
}

_SR_LegacyCleanupError(Claim, Operation, Diagnostic) {
	local previous_critical := Critical("On")
	try {
		local diagnostics := Claim["CleanupDiagnostics"]
		if diagnostics.Get(Operation, "") = Diagnostic
			return
		diagnostics[Operation] := Diagnostic
	} finally {
		Critical(previous_critical)
	}
	_SR_LogError("Legacy task {1} retains {2} cleanup debt: {3}", Claim["TaskId"], Operation, Diagnostic)
}

; Completion capture is deliberately downstream of the atomic task claim. The
; claim becomes one-shot before FileRead, while callback ownership is delayed
; until after I/O so detach can still revoke a not-yet-dispatched completion.
_SR_LegacyFinishCompletion(Claim, ExitCode, ReadFn := 0) {
	if !_SR_CompletionBegin(Claim)
		return false
	try {
		local stdout := "", stderr := ""
		try {
			try {
				local tmp_file := Claim["TmpFile"]
				if tmp_file != "" {
					local output := IsObject(ReadFn) ? ReadFn.Call(tmp_file) : FileRead(tmp_file)
					stdout := Trim(output, "`r`n")
				}
			} catch as Err {
				stderr := Err.Message
				_SR_LegacyCleanupError(Claim, "output read", Err.Message)
			}
			_SR_LegacyCleanupCaptureDirectory(Claim)
		} finally {
			_SR_LegacyReleaseProcess(Claim)
		}
		_SR_CompletionQueue(Claim, ExitCode, stdout, stderr)
	} finally {
		Claim["CompletionBusy"] := false
		if _SR_LegacyReleaseOwners.Has(ObjPtr(Claim))
			_SR_LegacyArmCleanupRetry(Claim)
	}
	_SR_CompletionDispatch(Claim)
	return true
}

_SR_CompletionQueue(Claim, ExitCode, Stdout, Stderr) {
	local previous_critical := Critical("On")
	try {
		local identity := ObjPtr(Claim)
		if identity != Claim["ClaimIdentity"] || IsObject(Claim["CompletionResult"])
			throw Error("Completion result ownership is invalid.")
		Claim["CompletionResult"] := [ExitCode, Stdout, Stderr]
		_SR_PendingCallbacks[identity] := Claim
	} finally {
		Critical(previous_critical)
	}
	try _SR_EnsurePoller()
	catch as Err
		_SR_TreeLogError(Claim, "Task {1} completion retry timer failed: {2}", Claim["TaskId"], Err.Message)
}

; Admission is atomic, but arbitrary client callbacks never run under our lock
_SR_CompletionDispatch(Claim) {
	local callback := 0, result := 0
	local previous_critical := Critical("On")
	try {
		local identity := ObjPtr(Claim)
		if !_SR_PendingCallbacks.Has(identity)
			|| ObjPtr(_SR_PendingCallbacks[identity]) != identity
			|| Claim["CompletionBusy"]
			return false
		local token := Claim["CallbackToken"]
		if token["Detached"] || token["DispatchClaimed"] || !IsObject(token["Callback"]) {
			_SR_PendingCallbacks.Delete(identity)
			Claim["CompletionResult"] := 0
			return false
		}
		if !_SR_CompletionClaimCallback(Claim, &callback)
			return false
		result := Claim["CompletionResult"]
		_SR_PendingCallbacks.Delete(identity)
		Claim["CompletionResult"] := 0
	} finally {
		Critical(previous_critical)
	}
	try callback.Call(result*)
	catch as Err {
		if (Claim is Map) && Claim.Get("PrivateDiagnostics", false) == true
			_SR_TreeLogError(Claim, "Task {1} on_done callback threw: {2}", Claim["TaskId"], Err.Message)
		else
			_SR_LogError("Task {1} on_done callback threw: {2}", Claim["TaskId"], Err.Message)
	}
	return true
}

_SR_CompletionDrain() {
	local snapshot := 0
	local previous_critical := Critical("On")
	try snapshot := _SR_PendingCallbacks.Clone()
	finally Critical(previous_critical)
	for identity, claim in snapshot
		_SR_CompletionDispatch(claim)
}

; A foreign handle's refusal keeps CapturePending for the poller to retry until
; the lock budget hands the folder to the next process's sweep; any other
; refusal is retained as an error, as before.
_SR_LegacyCleanupCaptureDirectory(Claim, DeleteFn := 0) {
	local refusal := 0
	try refusal := _SR_CaptureRemove(Claim, DeleteFn)
	catch as Err {
		_SR_LegacyCleanupError(Claim, "capture", Err.Message)
		return false
	}
	if _SR_CaptureSettle(Claim, refusal, "Legacy task " . Claim["TaskId"]) = "retry"
		return false
	Claim["CapturePending"] := false
	return true
}

; Legacy callers own the root PID, not a kill-on-close job. Reuse the native
; stream setup while leaving descendant lifetime to their existing contract.
_SR_LegacyCreateDirect(Executable, CommandLine, CapturePath, State, ResumeFn := 0, ThreadCloseFn := 0) {
	local native := _SR_TreeCreateSuspended(Executable,
		CommandLine, CapturePath, false)
	local previous_critical := Critical("On")
	try {
		State["Native"] := native
		State["Pid"] := native["Pid"]
		local resumed := IsObject(ResumeFn) ? ResumeFn.Call(native["ThreadHandle"])
			: DllCall("Kernel32\ResumeThread", "Ptr", native["ThreadHandle"], "UInt")
		if resumed = 0xFFFFFFFF
			throw Error("ResumeThread failed (Win32 " . A_LastError . ").")
		local closed := IsObject(ThreadCloseFn) ? ThreadCloseFn.Call(native["ThreadHandle"])
			: DllCall("Kernel32\CloseHandle", "Ptr", native["ThreadHandle"], "Int")
		if !closed
			throw Error("CloseHandle(ThreadHandle) failed (Win32 " . A_LastError . ").")
		native["ThreadHandle"] := 0
		return native
	} finally {
		Critical(previous_critical)
	}
}






; ================================================
; ====== 3.1) Native process-tree ownership ======
; ================================================

; A command line is NUL-terminated and Loop Parse stops at the first NUL code
; unit, so such a value would reach the child silently shortened.
_SR_HasNul(Text) {
	return RegExMatch(Text, "\x00") != 0
}

_SR_QuoteCreateProcessArgument(Value) {
	Text := Value . ""
	if _SR_HasNul(Text)
		throw ValueError("A native process argument cannot contain NUL.")
	Result := '"'
	BackslashCount := 0
	Loop Parse Text {
		Character := A_LoopField
		if (Character == "\") {
			BackslashCount += 1
			continue
		}
		if (Character == '"') {
			Loop BackslashCount * 2 + 1
				Result .= "\"
			Result .= '"'
			BackslashCount := 0
			continue
		}
		Loop BackslashCount
			Result .= "\"
		BackslashCount := 0
		Result .= Character
	}
	Loop BackslashCount * 2
		Result .= "\"
	return Result . '"'
}

_SR_BuildDirectCommandLine(Executable, Args) {
	CommandLine := _SR_QuoteCreateProcessArgument(Executable)
	for Arg in Args
		CommandLine .= " " . _SR_QuoteCreateProcessArgument(Arg)
	return CommandLine
}

_SR_AcquireCaptureDirectory() {
	global _SR_CaptureSerial, _SR_CaptureSweepDone
	OwnerPid := DllCall("Kernel32\GetCurrentProcessId", "UInt")
	if !_SR_CaptureSweepDone {
		_SR_CaptureSweepDone := true
		_SR_CaptureSweepStale(A_Temp, OwnerPid)
	}
	loop 128 {
		_SR_CaptureSerial += 1
		Candidate := A_Temp . "\" . SR_CAPTURE_DIR_PREFIX . OwnerPid . "_"
			. _SR_CaptureSerial
		if DllCall("Kernel32\CreateDirectoryW", "Str", Candidate, "Ptr", 0, "Int")
			return Candidate . "\"
		if (A_LastError != 183)
			throw OSError(A_LastError, "CreateDirectoryW")
	}
	throw Error("unable to acquire an exclusive shell capture directory")
}

_SR_ResolveExecutableForCreateProcess(Executable) {
	if FileExist(Executable)
		return Executable
	BufferChars := 32768
	PathBuffer := Buffer(BufferChars * 2, 0)
	FoundChars := DllCall("Kernel32\SearchPathW", "Ptr", 0,
		"Str", Executable, "Ptr", 0, "UInt", BufferChars,
		"Ptr", PathBuffer.Ptr, "Ptr", 0, "UInt")
	if (FoundChars = 0 || FoundChars >= BufferChars)
		throw Error("SearchPathW could not resolve executable '" . Executable . "'.")
	return StrGet(PathBuffer, "UTF-16")
}

_SR_QuoteArgument(Arg) {
	; cmd.exe needs doubled quotes; the child's argv parser needs doubled final
	; backslashes so a directory separator cannot escape the closing quote.
	Escaped := StrReplace(Arg, '"', '""')
	Escaped := RegExReplace(Escaped, "(\\+)$", "$1$1")
	return '"' . Escaped . '"'
}

/**
 * Validates a spawn request and composes the quoted inner command line.
 *
 * Extracted from ShellRunner_SpawnTreeOwned so callers can be pinned against
 * the exact refusal the spawn boundary applies. Every argument must already be
 * a String: a command line has no other type, and a caller that hands over an
 * Integer (a timing constant, a byte budget) is refused before any process is
 * created (keystats-worker-timings-must-be-strings).
 *
 * @param Executable {String} Absolute path to the child executable.
 * @param Args {Array} Argument vector; every element must be a String.
 * @returns {Map} "error" (empty when admissible), "bad_arg_index" (first
 *   newline-bearing argument, 0 when none) and "inner_cmd" (the quoted line).
 */
ShellRunner_ValidateSpawnArgs(Executable, Args) {
	local inner_cmd := ""
	local bad_arg_index := 0
	local validation_error := ""
	if Type(Executable) != "String" or Executable = "" {
		validation_error := "Executable must be a non-empty string."
	} else if _SR_HasNul(Executable) {
		validation_error := "Executable must not contain NUL."
	} else if !(Args is Array) {
		validation_error := "Args must be an Array."
	} else {
		inner_cmd := '"' . Executable . '"'
		for Arg in Args {
			if Type(Arg) != "String" {
				validation_error := "Argument " . A_Index . " must be a string."
				break
			}
			; Only the index is reported: the refused bytes can carry user text.
			if _SR_HasNul(Arg) {
				validation_error := "Argument " . A_Index . " must not contain NUL."
				break
			}
			if (bad_arg_index = 0 and (InStr(Arg, "`n") or InStr(Arg, "`r")))
				bad_arg_index := A_Index
			inner_cmd .= " " . _SR_QuoteArgument(Arg)
		}
	}
	return Map("error", validation_error, "bad_arg_index", bad_arg_index,
		"inner_cmd", inner_cmd)
}

/**
 * Builds a lazily-started async subprocess whose complete descendant tree is
 * owned by a Windows Job Object.
 *
 * CreateProcessW creates the cmd.exe wrapper suspended. The wrapper is assigned
 * to a JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE job before ResumeThread, so there is
 * no launch window in which its PowerShell child can escape the owner. Polling
 * and teardown use the exact process/job HANDLEs; a recycled PID can neither be
 * mistaken for completion nor killed accidentally.
 *
 * terminate() and requestTerminate() synchronously request tree termination.
 * True means ActiveProcesses=0 was confirmed before return; false also covers
 * an accepted STARTING cancellation whose private suspended handles must be
 * finalized by the interrupted start stack. requestTerminate() retains the
 * completion callback contract needed by staging owners; terminate() suppresses
 * it. detach() only retires an unclaimed callback.
 * BeforeNativeAdoptFn is a deterministic regression seam invoked only after Job
 * assignment; production callers omit it. CaptureOutput=false redirects the
 * child tree to NUL so a long-lived task whose output is unused cannot grow an
 * unbounded staging file.
 */
ShellRunner_SpawnTreeOwned(Executable, Args, OnDone?, OnChunk?,
		BeforeNativeAdoptFn?, MaxOutputBytes := 0, CaptureOutput := true, PrivateDiagnostics := false) {
	return _SR_NewTreeOwnedTask(Executable, Args, OnDone?, OnChunk?, BeforeNativeAdoptFn?,
		MaxOutputBytes, CaptureOutput, PrivateDiagnostics)
}

; The absolute path of an executable on the search path, "" when there is none.
ShellRunner_FindOnPath(Name) {
	Found := Buffer(2 * 32768)
	return DllCall("Kernel32\SearchPathW", "Ptr", 0, "Str", Name, "Ptr", 0, "UInt", 32768, "Ptr", Found, "Ptr", 0, "UInt")
		? StrGet(Found, "UTF-16") : ""
}

/**
 * Owns a trusted complete command line with a private Unicode environment.
 * Unlike the argv entry, this preserves shell syntax already composed by its
 * caller. Both entries share native construction, Job custody and retirement.
 */
ShellRunner_SpawnTreeOwnedCommand(ApplicationPath, CommandLine, Environment, WorkingDir := "", OnDone?,
		OnChunk?, BeforeNativeAdoptFn?, MaxOutputBytes := 0, CaptureOutput := true, PrivateDiagnostics := false) {
	if !(ApplicationPath is String) || !RegExMatch(ApplicationPath, "^[A-Za-z]:\\")
			|| !(CommandLine is String) || CommandLine == "" || !(WorkingDir is String)
		throw TypeError("A raw tree launch requires an absolute application and command strings.")
	for Text in [ApplicationPath, CommandLine, WorkingDir] {
		Loop StrLen(Text)
			if NumGet(StrPtr(Text), (A_Index - 1) * 2, "UShort") == 0
				throw ValueError("Raw tree launch strings cannot contain NUL.")
	}
	Launch := Map("command", CommandLine, "environment", _SR_CaptureEnvironment(Environment), "directory", WorkingDir)
	return _SR_NewTreeOwnedTask(ApplicationPath, [], OnDone?, OnChunk?, BeforeNativeAdoptFn?,
		MaxOutputBytes, CaptureOutput, PrivateDiagnostics, Launch)
}

/**
 * The argv entry of ShellRunner_SpawnTreeOwned with a private Unicode environment:
 * what the child alone must see stays out of this process's own environment, so
 * nothing else this driver starts can inherit it.
 */
ShellRunner_SpawnTreeOwnedPrivate(Environment, Executable, Args, OnDone?, OnChunk?,
		BeforeNativeAdoptFn?, MaxOutputBytes := 0, CaptureOutput := true, PrivateDiagnostics := false) {
	Launch := Map("environment", _SR_CaptureEnvironment(Environment), "directory", "")
	return _SR_NewTreeOwnedTask(Executable, Args, OnDone?, OnChunk?, BeforeNativeAdoptFn?,
		MaxOutputBytes, CaptureOutput, PrivateDiagnostics, Launch)
}

_SR_CaptureEnvironment(Environment) {
	if !(Environment is Buffer) || Environment.Size < 4 || Mod(Environment.Size, 2)
			|| NumGet(Environment, Environment.Size - 4, "UInt") != 0
		throw TypeError("A raw tree launch requires a terminated Unicode environment block.")
	Captured := Buffer(Environment.Size, 0)
	DllCall("RtlMoveMemory", "Ptr", Captured, "Ptr", Environment, "UPtr", Environment.Size)
	return Captured
}

/**
 * A copy of this process's environment with some variables replaced, for a child.
 * @param {Map} Overrides Names and string values, added or replacing what is there.
 * @returns {Buffer} A sorted, doubly terminated Unicode environment block.
 */
ShellRunner_BuildEnvironment(Overrides) {
	if !(Overrides is Map)
		throw TypeError("Environment overrides must be a Map.")
	Values := Map()
	Values.CaseSense := "Off"
	EnvironmentPtr := DllCall("Kernel32\GetEnvironmentStringsW", "Ptr")
	if !EnvironmentPtr
		throw OSError(A_LastError)
	try {
		Cursor := EnvironmentPtr
		while NumGet(Cursor, 0, "UShort") {
			Entry := StrGet(Cursor, "UTF-16")
			Cursor += (StrLen(Entry) + 1) * 2
			; Hidden drive-current-directory entries start with '=' and must survive.
			Separator := InStr(Entry, "=", true, 2)
			if !Separator
				throw Error("The inherited environment contains an invalid entry.")
			Name := SubStr(Entry, 1, Separator - 1)
			; An inherited ERRORLEVEL masks cmd's dynamic process status.
			if StrLower(Name) != "errorlevel"
				Values[Name] := SubStr(Entry, Separator + 1)
		}
	} finally DllCall("Kernel32\FreeEnvironmentStringsW", "Ptr", EnvironmentPtr)
	for Name, Value in Overrides {
		if !(Name is String) or Name == "" or InStr(Name, "=") or !(Value is String)
			throw TypeError("Environment entries require valid names and string values.")
		if _SR_HasNul(Name) || _SR_HasNul(Value)
			throw ValueError("Native environment names and values cannot contain NUL.")
		if StrLower(Name) == "errorlevel"
			throw ValueError("Environment overrides must not shadow the process exit status.")
		Values[Name] := Value
	}
	; Native environment blocks use case-insensitive ordinal ordering. Sort keys
	; without a text delimiter, since inherited names and values may contain one.
	Names := []
	CharacterCount := 1
	for Name, Value in Values {
		Low := 1
		High := Names.Length
		while Low <= High {
			Middle := (Low + High) // 2
			Comparison := DllCall("Kernel32\CompareStringOrdinal", "Str", Name, "Int", -1,
				"Str", Names[Middle], "Int", -1, "Int", true, "Int")
			if !Comparison
				throw OSError(A_LastError)
			if Comparison == 1
				High := Middle - 1
			else
				Low := Middle + 1
		}
		Names.InsertAt(Low, Name)
		CharacterCount += StrLen(Name) + StrLen(Value) + 2
	}
	; Each entry includes its own NUL; the zero-filled tail supplies the second.
	Result := Buffer(Max(2, CharacterCount) * 2, 0)
	Offset := 0
	for Name in Names {
		Entry := Name . "=" . Values[Name]
		StrPut(Entry, Result.Ptr + Offset, StrLen(Entry) + 1, "UTF-16")
		Offset += (StrLen(Entry) + 1) * 2
	}
	return Result
}

_SR_NewTreeOwnedTask(Executable, Args, OnDone?, OnChunk?, BeforeNativeAdoptFn?,
		MaxOutputBytes := 0, CaptureOutput := true, PrivateDiagnostics := false, NativeLaunch := 0) {
	global _SR_TaskCounter
	local previous_critical := Critical("On")
	local task_id := 0
	try task_id := ++_SR_TaskCounter
	finally Critical(previous_critical)

	local capture_output := !!CaptureOutput
	local validation := ShellRunner_ValidateSpawnArgs(Executable, Args)
	local bad_arg_index := PrivateDiagnostics == true ? 0 : validation["bad_arg_index"]
	local validation_error := validation["error"]

	; The argv entry quotes once; the trusted command entry keeps its exact
	; caller-composed shell text. Both attach stdout/stderr natively below.
	; A refused vector is never quoted: start() reports its validation error.
	local cmd := NativeLaunch is Map && NativeLaunch.Has("command") ? NativeLaunch["command"]
		: validation_error == "" ? _SR_BuildDirectCommandLine(Executable, Args) : ""
	local state := Map(
		"TaskId", task_id,
		"Executable", Executable,
		"PhaseProgram", _SR_ExecutableName(Executable),
		"PhaseStartedTick", A_TickCount,
		"Command", cmd,
		"NativeLaunch", NativeLaunch,
		"TmpFile", "",
		"CaptureDir", "",
		"CaptureOutput", capture_output,
		"PrivateDiagnostics", PrivateDiagnostics == true,
		"AllowWhileSuspended", false,
		"MaxOutputBytes", Max(0, Integer(MaxOutputBytes)),
		"BadArgIndex", bad_arg_index,
		"ValidationError", validation_error,
		"OnDone", IsSet(OnDone) && IsObject(OnDone) ? OnDone : 0,
		"BeforeNativeAdopt", IsSet(BeforeNativeAdoptFn)
			&& IsObject(BeforeNativeAdoptFn) ? BeforeNativeAdoptFn : 0,
		"Starting", false,
		"Started", false,
		"TerminationRequested", false,
		"PendingTerminationCallback", 0,
		"TerminalClaimed", false,
		"TerminalClaim", 0,
		"TreeQuiesced", false,
		"FinalizationPending", false,
		"AccountingDiagnosticLogged", false,
		"AccountingFailureCount", 0,
		"RootReaped", false,
		"ExitQueryDiagnostic", "",
		"ExitCode", 0,
		"Detached", false,
		"ProcessHandle", 0,
		"ThreadHandle", 0,
		"JobHandle", 0,
		"Pid", 0)
	local handle := {}

	_SR_TreeOwnedStart(*) {
		return _SR_TreeHandleStart(state)
	}
	_SR_TreeOwnedTerminate(*) {
		return _SR_TreeHandleTerminate(state, false)
	}
	_SR_TreeOwnedRequestTerminate(*) {
		return _SR_TreeHandleTerminate(state, true)
	}
	_SR_TreeOwnedProcessId(*) {
		return _SR_TreeHandleProcessId(state)
	}
	_SR_TreeOwnedDetach(*) {
		return _SR_TreeHandleDetach(state)
	}
	_SR_TreeOwnedAllowWhileSuspended(*) {
		return _SR_TreeHandleAllowWhileSuspended(state)
	}
	_SR_TreeOwnedOutputTail(Self, MaxBytes) {
		return _SR_TreeHandleOutputTail(state, MaxBytes)
	}

	handle.start := _SR_TreeOwnedStart
	handle.terminate := _SR_TreeOwnedTerminate
	handle.processId := _SR_TreeOwnedProcessId
	handle.detach := _SR_TreeOwnedDetach
	handle.requestTerminate := _SR_TreeOwnedRequestTerminate
	handle.outputTail := _SR_TreeOwnedOutputTail
	handle.allowWhileSuspended := _SR_TreeOwnedAllowWhileSuspended
	; A tree-owned termination cannot honestly be fire-and-forget: its defining
	; contract is that no descendant exists on return. Keep the optional method
	; for handle-shape compatibility, but route it through the same hard fence.
	handle.terminateAsync := _SR_TreeOwnedTerminate
	return handle
}

/**
 * Lets a task end and tell its result during a pause: the user asked for its work,
 * which a pause of the typing does not stop. Off by default, chosen before the start.
 * @param {Map} State The task.
 * @returns {Boolean} False once the task has started, which keeps what it had.
 */
_SR_TreeHandleAllowWhileSuspended(State) {
	if State["Starting"] || State["Started"]
		return false
	State["AllowWhileSuspended"] := true
	return true
}

/**
 * Reads the last bytes a running tree-owned child wrote to its capture, for a
 * progress display (an Ollama pull's percentage). The capture is opened
 * read-only and shared, as the child's own handle shares it; nothing is read
 * once the task stopped capturing, and a refused read is no progress, not an
 * error.
 * @param {Map} State The task.
 * @param {Integer} MaxBytes Most bytes read from the end.
 * @returns {String} The tail, "" when unavailable.
 */
_SR_TreeHandleOutputTail(State, MaxBytes) {
	if !(MaxBytes is Integer) || MaxBytes <= 0 || !State["CaptureOutput"] || !State["Started"]
			|| State["TreeQuiesced"] || !(State["TmpFile"] is String) || State["TmpFile"] == ""
		return ""
	try {
		Capture := FileOpen(State["TmpFile"], "r", "UTF-8-RAW")
		Capture.Pos := Max(0, Capture.Length - MaxBytes)
		Tail := Capture.Read()
		Capture.Close()
		return Tail
	} catch as Err {
		_SR_LogAt("Debug", "tree-owned capture tail unavailable for '{1}': {2}", State["Executable"], Err.Message)
		return ""
	}
}

_SR_TreeLogError(Owner, Message, Arguments*) {
	if (Owner is Map) && Owner.Get("PrivateDiagnostics", false) == true
		_SR_LogError("Private user program native operation remains unacknowledged.")
	else
		_SR_LogError(Message, Arguments*)
}

_SR_TreeHandleStart(State, CreateSuspendedFn := _SR_TreeCreateSuspendedForState) {
	local validation_error := State["ValidationError"]
	local bad_arg_index := State["BadArgIndex"]
	if validation_error != "" {
		local invalid_claim := _SR_TreeClaimTask(State, false)
		_SR_TreeQuiesceNative(invalid_claim, true)
		_SR_TreeRecordQuiesced(State, invalid_claim)
		_SR_TreeFinishClaim(invalid_claim)
		_SR_TreeLogError(State, "tree-owned spawn() refused for '{1}': {2}",
			State["Executable"], validation_error)
		return false
	}
	if bad_arg_index {
		local newline_claim := _SR_TreeClaimTask(State, false)
		_SR_TreeQuiesceNative(newline_claim, true)
		_SR_TreeRecordQuiesced(State, newline_claim)
		_SR_TreeFinishClaim(newline_claim)
		_SR_TreeLogError(State, "tree-owned spawn() refused for '{1}': argument {2} contains a newline. The cmd.exe /c transport truncates at the first newline; stage a multi-line payload to a file and pass its path instead.",
			State["Executable"], bad_arg_index)
		return false
	}

	local previous_critical := Critical("On")
	try {
		if State["TerminalClaimed"] or State["TerminationRequested"]
			return false
		if State["Started"]
			return true
		if State["Starting"]
			return false
		State["Starting"] := true
	} finally {
		Critical(previous_critical)
	}

	if State["CaptureOutput"] {
		try {
			State["CaptureDir"] := _SR_AcquireCaptureDirectory()
			State["TmpFile"] := State["CaptureDir"] . "output.tmp"
		} catch as Err {
			previous_critical := Critical("On")
			try State["Starting"] := false
			finally Critical(previous_critical)
			_SR_TreeLogError(State, "tree-owned capture allocation failed for '{1}': {2}",
				State["Executable"], Err.Message)
			return false
		}
	}

	local native := 0
	local failure_carrier := 0
	try {
		failure_carrier := _SR_TreeCreationFailureCarrier(State)
		native := CreateSuspendedFn.Call(State["Executable"], State["Command"],
			State["TmpFile"], failure_carrier)
	} catch Any as Err {
		local failed_claim := 0
		if IsObject(failure_carrier) && failure_carrier["Published"] {
			; The producer has already transferred its exact native tuple. A failed
			; adopter cannot replace this capsule with an unowned empty-State claim.
			failed_claim := failure_carrier["Claim"]
			try _SR_TreeAttachCreationFailure(failure_carrier)
			catch Any
				failure_carrier["AdoptionFailed"] := true
		} else {
			previous_critical := Critical("On")
			try State["Starting"] := false
			finally Critical(previous_critical)
			failed_claim := _SR_TreeClaimTask(State, false)
		}
		_SR_TreeQuiesceNative(failed_claim, true)
		if State["TerminalClaim"] == failed_claim {
			_SR_TreeRecordQuiesced(State, failed_claim)
			; Its child never ran: there is no output to read, nor to miss.
			failed_claim["NeverRan"] := true
			_SR_TreeFinishClaim(failed_claim)
		}
		_SR_TreeLogError(State, "tree-owned spawn.start() failed for '{1}': {2}",
			State["Executable"], Err is Error ? Err.Message : "Native creation raised a non-Error value.")
		return false
	} finally {
		if State.Has("CreationFailureCarrier") && (!failure_carrier["Published"]
				|| State["TerminalClaim"] == failure_carrier["Claim"])
			State.Delete("CreationFailureCarrier")
	}
	local before_adopt_failed := false
	local before_adopt_error := ""
	local before_adopt := State["BeforeNativeAdopt"]
	State["BeforeNativeAdopt"] := 0
	if IsObject(before_adopt) {
		try before_adopt.Call(State, native)
		catch Any as Err {
			before_adopt_failed := true
			if Err is Error
				before_adopt_error := Err.Message != "" ? Err.Message : "no message"
			else if Err is String
				before_adopt_error := Err != "" ? Err : "empty String"
			else
				before_adopt_error := "thrown value type " . Type(Err)
		}
	}
	if before_adopt_failed {
		previous_critical := Critical("On")
		try {
			if !State["TerminationRequested"] {
				State["TerminationRequested"] := true
				State["FinalizationPending"] := true
				State["PendingTerminationCallback"] := 0
				State["OnDone"] := 0
			}
		} finally {
			Critical(previous_critical)
		}
	}

	local canceled_before_resume := false
	local canceled_claim := 0
	local resume_claim := 0
	local resume_error := ""
	local thread_close_error := ""
	previous_critical := Critical("On")
	try {
		if State["TerminalClaimed"] {
			State["Starting"] := false
			canceled_before_resume := true
		} else {
			; Ownership transfer is take-and-zero: after this block, either State
			; owns each native value or native does, never both. Starting remains
			; true through the transfer, so an emergency callback can only latch a
			; pending cancellation, never claim a half-populated State.
			State["ProcessHandle"] := native["ProcessHandle"]
			native["ProcessHandle"] := 0
			State["ThreadHandle"] := native["ThreadHandle"]
			native["ThreadHandle"] := 0
			State["JobHandle"] := native["JobHandle"]
			native["JobHandle"] := 0
			State["Pid"] := native["Pid"]
			native["Pid"] := 0
			State["Starting"] := false

			if State["TerminationRequested"] {
				; STARTING request/terminate/detach calls already resolved the
				; still-unclaimed callback disposition. Claim the complete suspended
				; bundle without publishing it or allowing the wrapper to execute.
				canceled_claim := _SR_TreeClaimTaskLocked(State, false, false)
			} else {
				State["Started"] := true
				_SR_TreeOwnedTasks[State["TaskId"]] := State

				local resume_result := SR_TREE_WAIT_FAILED
				try resume_result := DllCall("Kernel32\ResumeThread",
					"Ptr", State["ThreadHandle"], "UInt")
				catch as Err
					resume_error := "ResumeThread threw: " . Err.Message
				if resume_result = SR_TREE_WAIT_FAILED {
					if resume_error = ""
						resume_error := "ResumeThread failed (Win32 " . A_LastError . ")."
					resume_claim := _SR_TreeClaimTaskLocked(State, false, false)
				} else {
					; Critical excludes competing owners; retain a refused close
					local thread_handle := State["ThreadHandle"]
					if thread_handle {
						try {
							if !DllCall("Kernel32\CloseHandle",
									"Ptr", thread_handle, "Int")
								thread_close_error := "CloseHandle(thread) failed (Win32 "
									. A_LastError . ")."
							else
								State["ThreadHandle"] := 0
						} catch as Err {
							thread_close_error := "CloseHandle(thread) threw: " . Err.Message
						}
					}
				}
			}
		}
	} finally {
		Critical(previous_critical)
	}

	if canceled_before_resume {
		; A cancellation may interrupt the native setup between its fast Win32
		; calls. The wrapper is still suspended, hence it has created no child;
		; this owner now kills and closes the unpublished handles exactly once.
		_SR_TreeQuiesceNative(native, true)
		for NativeError in native["NativeErrors"]
			_SR_TreeLogError(State, "tree-owned canceled-start cleanup warning for '{1}': {2}",
				State["Executable"], NativeError)
		if before_adopt_failed
			_SR_TreeLogError(State, "tree-owned before-adopt hook failed for '{1}': {2}",
				State["Executable"], before_adopt_error)
		return false
	}
	if IsObject(canceled_claim) {
		_SR_TreeQuiesceNative(canceled_claim, true)
		_SR_TreeRecordQuiesced(State, canceled_claim)
		_SR_TreeFinishClaim(canceled_claim)
		if before_adopt_failed
			_SR_TreeLogError(State, "tree-owned before-adopt hook failed for '{1}': {2}",
				State["Executable"], before_adopt_error)
		return false
	}
	if IsObject(resume_claim) {
		_SR_TreeQuiesceNative(resume_claim, true)
		_SR_TreeRecordQuiesced(State, resume_claim)
		_SR_TreeFinishClaim(resume_claim)
		_SR_TreeLogError(State, "tree-owned spawn.start() failed for '{1}': {2}",
			State["Executable"], resume_error)
		return false
	}
	if thread_close_error != ""
		_SR_TreeLogError(State, "tree-owned spawn.start() cleanup warning for '{1}': {2}",
			State["Executable"], thread_close_error)
	_SR_TreeEnsurePoller()
	return true
}

_SR_TreeHandleTerminate(State, FireDone) {
	local claim := 0
	local already_quiesced := false
	local finalization_pending := false
	local starting_pending := false
	local previous_critical := Critical("On")
	try {
		if !FireDone
			_SR_TreeHandleDetach(State)
		local carrier := State.Get("CreationFailureCarrier", 0)
		if State["Starting"] && !State["TerminalClaimed"] {
			if !State["TerminationRequested"] {
				State["TerminationRequested"] := true
				State["FinalizationPending"] := true
				State["PendingTerminationCallback"] := FireDone
					&& !State["Detached"] && IsObject(State["OnDone"])
					? State["OnDone"] : 0
				State["OnDone"] := 0
			}
			if !FireDone
				State["PendingTerminationCallback"] := 0
			starting_pending := true
		} else {
			; A STARTING request above must retain its callback disposition even
			; while the published capsule still awaits State binding.
			if IsObject(carrier) && carrier["Published"]
					&& State["TerminalClaim"] != carrier["Claim"]
				return false
			State["TerminationRequested"] := true
			claim := _SR_TreeClaimTaskLocked(State, FireDone, false)
			if !IsObject(claim) && State["FinalizationPending"]
				claim := State["TerminalClaim"]
			if !IsObject(claim) {
				already_quiesced := State["TreeQuiesced"]
				finalization_pending := State["FinalizationPending"]
			}
		}
	} finally {
		Critical(previous_critical)
	}
	if starting_pending
		return false
	if IsObject(claim) {
		; TerminateJobObject completion is asynchronous. Confirm the exact job's
		; ActiveProcesses count outside Critical with a small bounded/yielding
		; poll; never wait on the job HANDLE, which is not generally signaled.
		_SR_TreeQuiesceNative(claim, true)
		_SR_TreeRecordQuiesced(State, claim)
		_SR_TreeFinishClaim(claim)
		return claim["TreeQuiesced"]
	}
	if finalization_pending
		_SR_TreeLogError(State, "tree-owned task {1} termination is already being finalized; returning false instead of claiming an unverified empty tree.",
			State["TaskId"])
	return already_quiesced
}

_SR_TreeHandleDetach(State) {
	local previous_critical := Critical("On")
	try {
		State["Detached"] := true
		State["OnDone"] := 0
		State["PendingTerminationCallback"] := 0
		local terminal_claim := State.Get("TerminalClaim", 0)
		if IsObject(terminal_claim) {
			terminal_claim["CallbackToken"]["Detached"] := true
			terminal_claim["CallbackToken"]["Callback"] := 0
		}
		; Every registry access is inside the same non-yielding window as the
		; State mutation. Poll completion can therefore win before or after
		; detach, but can never observe a half-detached task Map.
		local task_id := State["TaskId"]
		if _SR_TreeOwnedTasks.Has(task_id)
			_SR_TreeOwnedTasks[task_id]["OnDone"] := 0
		return true
	} finally {
		Critical(previous_critical)
	}
}

_SR_TreeHandleProcessId(State) {
	local previous_critical := Critical("On")
	try return State["Pid"]
	finally Critical(previous_critical)
}

; Returns {ProcessHandle, ThreadHandle, JobHandle, Pid, Assigned}. On every
; failure the exact handles acquired so far are terminated/closed before the
; exception escapes. CreateProcessW requires a mutable UTF-16 command buffer.
;
; The child's standard streams are inheritable handles of this process from
; their CreateFileW to their CloseHandle, and CreateProcessW with inheritance
; copies every inheritable handle into the child it creates. A driver thread
; that started another task inside that window therefore gave this task's
; capture to that child, outside this task's job and possibly alive for the
; session: its copy, opened without FILE_SHARE_DELETE, made DeleteFileW fail
; with ERROR_SHARING_VIOLATION once this tree had ended. The window is Critical,
; so no other driver thread launches inside it, and a handle list passes this
; child its own two streams and nothing else.
_SR_TreeCreateSuspended(Executable, CommandLine, CapturePath, OwnTree := true,
		CreateFn := PLC_CreateProcessWithInheritedHandles,
		CloseStreamFn := _SR_TreeCloseLaunchStream, FailureCarrier := 0) {
	if !(FailureCarrier is Integer) || FailureCarrier != 0
		_SR_TreeValidateCreationFailureCarrier(FailureCarrier)
	if !HasMethod(CreateFn, "Call") || !HasMethod(CloseStreamFn, "Call")
		throw TypeError("Native launch ports must be callable")
	local job_handle := 0
	local process_handle := 0
	local thread_handle := 0
	local input_handle := 0
	local output_handle := 0
	local pid := 0
	local assigned := false
	try {
		if OwnTree {
			job_handle := DllCall("Kernel32\CreateJobObjectW", "Ptr", 0,
				"Ptr", 0, "Ptr")
			if !job_handle
				throw Error("CreateJobObjectW failed (Win32 " . A_LastError . ").")

			local extended_bytes := (A_PtrSize = 8) ? 144 : 112
			local limit_info := Buffer(extended_bytes, 0)
			; LimitFlags follows two LARGE_INTEGER fields on both architectures
			NumPut("UInt", SR_TREE_JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE,
				limit_info, 16)
			if !DllCall("Kernel32\SetInformationJobObject",
					"Ptr", job_handle,
					"Int", SR_TREE_JOB_OBJECT_EXTENDED_LIMIT_INFORMATION,
					"Ptr", limit_info.Ptr,
					"UInt", limit_info.Size,
					"Int")
				throw Error("SetInformationJobObject failed (Win32 " . A_LastError . ").")
		}

		; STARTUPINFOEXW: STARTUPINFOW, then the attribute-list pointer
		local startup_info := Buffer(SR_STARTUPINFO_BYTES + A_PtrSize, 0)
		NumPut("UInt", startup_info.Size, startup_info, 0)
		local security := Buffer((A_PtrSize = 8) ? 24 : 12, 0)
		NumPut("UInt", security.Size, security, 0)
		NumPut("Int", true, security, (A_PtrSize = 8) ? 16 : 8)
		local invalid_handle := -1
		local output_target := CapturePath != "" ? CapturePath : "NUL"
		local output_disposition := CapturePath != "" ? 1 : 3
		local process_info := Buffer(2 * A_PtrSize + 8, 0)
		local command_buffer := Buffer(StrPut(CommandLine, "UTF-16"))
		StrPut(CommandLine, command_buffer, "UTF-16")
		local creation_flags := SR_TREE_CREATE_SUSPENDED | SR_TREE_CREATE_NO_WINDOW
			| SR_EXTENDED_STARTUPINFO_PRESENT
		local application_path := _SR_ResolveExecutableForCreateProcess(Executable)
		local handle_list := 0
		local previous_critical := Critical("On")
		try {
			input_handle := DllCall("Kernel32\CreateFileW", "Str", "NUL",
				"UInt", 0x80000000, "UInt", 3, "Ptr", security.Ptr,
				"UInt", 3, "UInt", 0x80, "Ptr", 0, "Ptr")
			if (input_handle = invalid_handle)
				throw Error("CreateFileW(NUL input) failed (Win32 " . A_LastError . ").")
			output_handle := DllCall("Kernel32\CreateFileW", "Str", output_target,
				"UInt", 0x40000000, "UInt", 3, "Ptr", security.Ptr,
				"UInt", output_disposition, "UInt", 0x80, "Ptr", 0, "Ptr")
			if (output_handle = invalid_handle)
				throw Error("CreateFileW(capture output) failed (Win32 " . A_LastError . ").")
			handle_list := _SR_NewInheritedHandleList([input_handle, output_handle])
			NumPut("UInt", 0x00000100, startup_info, 60)
			NumPut("Ptr", input_handle, startup_info, (A_PtrSize = 8) ? 80 : 56)
			NumPut("Ptr", output_handle, startup_info, (A_PtrSize = 8) ? 88 : 60)
			NumPut("Ptr", output_handle, startup_info, (A_PtrSize = 8) ? 96 : 64)
			NumPut("Ptr", handle_list["List"].Ptr, startup_info, SR_STARTUPINFO_BYTES)
			CreateFn.Call(application_path, command_buffer,
				creation_flags, startup_info, process_info)
			; Cleanup must own the successful creation before any stream close can fail.
			process_handle := NumGet(process_info, 0, "Ptr")
			thread_handle := NumGet(process_info, A_PtrSize, "Ptr")
			pid := NumGet(process_info, 2 * A_PtrSize, "UInt")
			if !CloseStreamFn.Call(input_handle)
				throw Error("CloseHandle(input) failed (Win32 " . A_LastError . ").")
			input_handle := 0
			if !CloseStreamFn.Call(output_handle)
				throw Error("CloseHandle(output) failed (Win32 " . A_LastError . ").")
			output_handle := 0
		} finally {
			; An inheritable stream never outlives the Critical window, even refused
			for stream_handle in [input_handle, output_handle] {
				if stream_handle && stream_handle != invalid_handle
					try DllCall("Kernel32\CloseHandle", "Ptr", stream_handle, "Int")
			}
			input_handle := 0
			output_handle := 0
			_SR_DeleteInheritedHandleList(handle_list)
			Critical(previous_critical)
		}

		if OwnTree {
			if !DllCall("Kernel32\AssignProcessToJobObject",
					"Ptr", job_handle, "Ptr", process_handle, "Int")
				throw Error("AssignProcessToJobObject failed (Win32 " . A_LastError . ").")
			assigned := true
		}
		local owned := Map(
			"ProcessHandle", process_handle,
			"ThreadHandle", thread_handle,
			"JobHandle", job_handle,
			"Pid", pid,
			"Assigned", assigned)
		process_handle := 0
		thread_handle := 0
		job_handle := 0
		return owned
	} catch Any as Err {
		local partial := IsObject(FailureCarrier) ? FailureCarrier["Claim"] : Map()
		local previous_critical := Critical("On")
		try {
			; The call-scoped capsule was allocated before CreateProcessW. Publish
			; its exact tuple and take-and-zero before any adopter or native poll yields.
			partial["ProcessHandle"] := process_handle
			partial["ThreadHandle"] := thread_handle
			partial["JobHandle"] := job_handle
			partial["Pid"] := pid
			partial["Assigned"] := assigned
			process_handle := 0
			thread_handle := 0
			job_handle := 0
			pid := 0
			if IsObject(FailureCarrier)
				FailureCarrier["Published"] := true
		} finally Critical(previous_critical)
		if IsObject(FailureCarrier) {
			try {
				local receipt := FailureCarrier["AdoptFn"].Call(FailureCarrier)
				FailureCarrier["AdoptionFailed"] := !(receipt is Integer) || receipt != 1
			} catch Any {
				; Arbitrary receipt/exception contents are never diagnostic data.
				FailureCarrier["AdoptionFailed"] := true
			} finally {
				; A refusing or throwing port cannot orphan an already transferred
				; capsule. The internal binder is idempotent and has no callback port.
				try _SR_TreeAttachCreationFailure(FailureCarrier)
				catch Any
					FailureCarrier["AdoptionFailed"] := true
			}
		}
		_SR_TreeQuiesceNative(partial, true)
		throw Err
	}
}

_SR_TreeCloseLaunchStream(Handle) {
	return DllCall("Kernel32\CloseHandle", "Ptr", Handle, "Int")
}

; Builds a PROC_THREAD_ATTRIBUTE_HANDLE_LIST naming exactly Handles, the only
; inheritable handles CreateProcessW then passes to the child. Every handle must
; be inheritable and listed once. The returned Map owns the attribute list and
; the handle array it points into until _SR_DeleteInheritedHandleList.
_SR_NewInheritedHandleList(Handles) {
	local list_bytes := 0
	local sized := DllCall("Kernel32\InitializeProcThreadAttributeList", "Ptr", 0,
		"UInt", 1, "UInt", 0, "UPtr*", &list_bytes, "Int")
	local size_error := A_LastError
	if sized || size_error != SR_ERROR_INSUFFICIENT_BUFFER || list_bytes <= 0
		throw Error("InitializeProcThreadAttributeList could not size the handle list (Win32 "
			. size_error . ").")
	local attribute_list := Buffer(list_bytes, 0)
	if !DllCall("Kernel32\InitializeProcThreadAttributeList", "Ptr", attribute_list.Ptr,
			"UInt", 1, "UInt", 0, "UPtr*", &list_bytes, "Int")
		throw Error("InitializeProcThreadAttributeList failed (Win32 " . A_LastError . ").")
	local handle_values := Buffer(Handles.Length * A_PtrSize, 0)
	for index, handle_value in Handles
		NumPut("Ptr", handle_value, handle_values, (index - 1) * A_PtrSize)
	if !DllCall("Kernel32\UpdateProcThreadAttribute", "Ptr", attribute_list.Ptr,
			"UInt", 0, "UPtr", SR_PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
			"Ptr", handle_values.Ptr, "UPtr", handle_values.Size,
			"Ptr", 0, "Ptr", 0, "Int") {
		local update_error := A_LastError
		DllCall("Kernel32\DeleteProcThreadAttributeList", "Ptr", attribute_list.Ptr)
		throw Error("UpdateProcThreadAttribute(handle list) failed (Win32 " . update_error . ").")
	}
	return Map("List", attribute_list, "Values", handle_values)
}

_SR_DeleteInheritedHandleList(Owner) {
	if Owner is Map
		DllCall("Kernel32\DeleteProcThreadAttributeList", "Ptr", Owner["List"].Ptr)
}

_SR_TreeClaimTask(State, FireDone, AccountingConfirmedZero := false) {
	local previous_critical := Critical("On")
	try return _SR_TreeClaimTaskLocked(State, FireDone, AccountingConfirmedZero)
	finally Critical(previous_critical)
}

; Caller owns Critical. Every HANDLE is copied and zeroed in one atomic step;
; the returned claim becomes their sole owner until _SR_TreeQuiesceNative.
_SR_TreeClaimTaskLocked(State, FireDone, AccountingConfirmedZero) {
	if State["TerminalClaimed"]
		return 0
	State["TerminalClaimed"] := true
	State["FinalizationPending"] := true
	State["Starting"] := false
	local task_id := State["TaskId"]
	if _SR_TreeOwnedTasks.Has(task_id)
		_SR_TreeOwnedTasks.Delete(task_id)
	local pending_callback := State["PendingTerminationCallback"]
	local callback := IsObject(pending_callback) ? pending_callback
		: (FireDone && !State["Detached"] && IsObject(State["OnDone"])
			? State["OnDone"] : 0)
	State["PendingTerminationCallback"] := 0
	State["OnDone"] := 0
	local claim := _SR_TreeNewTerminalClaim(State, callback, AccountingConfirmedZero)
	State["TerminalClaim"] := claim
	State["ProcessHandle"] := 0
	State["ThreadHandle"] := 0
	State["JobHandle"] := 0
	State["Pid"] := 0
	return claim
}

; Returns the exact number of processes still assigned to JobHandle, or -1 on
; failure. QueryInformationJobObject is non-blocking; a job HANDLE itself is not
; a general completion event and must never be passed to an infinite wait.
_SR_TreeActiveProcessCount(JobHandle, &Diagnostic) {
	Diagnostic := ""
	try {
		local accounting := Buffer(SR_TREE_BASIC_ACCOUNTING_BYTES, 0)
		if !DllCall("Kernel32\QueryInformationJobObject",
				"Ptr", JobHandle,
				"Int", SR_TREE_JOB_OBJECT_BASIC_ACCOUNTING_INFORMATION,
				"Ptr", accounting.Ptr,
				"UInt", accounting.Size,
				"Ptr", 0,
				"Int") {
			Diagnostic := "QueryInformationJobObject failed (Win32 "
				. A_LastError . ")."
			return -1
		}
		return NumGet(accounting, SR_TREE_ACTIVE_PROCESSES_OFFSET, "UInt")
	} catch as Err {
		Diagnostic := "QueryInformationJobObject threw: " . Err.Message
		return -1
	}
}

; TerminateJobObject queues forced termination; accounting is the completion
; predicate. This bounded poll runs only outside Critical and uses AHK Sleep so
; other driver threads remain dispatchable during the 500 ms maximum budget.
_SR_TreeConfirmJobEmpty(JobHandle, Errors) {
	local attempts := Floor(SR_TREE_TERMINATION_CONFIRM_BUDGET_MS
		/ SR_TREE_TERMINATION_CONFIRM_POLL_MS) + 1
	local active_processes := -1
	loop attempts {
		local diagnostic := ""
		active_processes := _SR_TreeActiveProcessCount(JobHandle, &diagnostic)
		if active_processes = 0
			return true
		if active_processes < 0 {
			errors.Push(diagnostic)
			return false
		}
		if A_Index < attempts
			Sleep(SR_TREE_TERMINATION_CONFIRM_POLL_MS)
	}
	errors.Push("Job still reports " . active_processes . " active process(es) after the bounded "
		. SR_TREE_TERMINATION_CONFIRM_BUDGET_MS . " ms termination confirmation budget.")
	return false
}

_SR_TreeProcessHasExited(ProcessHandle, &Diagnostic) {
	Diagnostic := ""
	try {
		local wait_result := DllCall("Kernel32\WaitForSingleObject",
			"Ptr", ProcessHandle, "UInt", 0, "UInt")
		if wait_result = SR_TREE_WAIT_OBJECT_0
			return true
		if wait_result = SR_TREE_WAIT_FAILED
			Diagnostic := "WaitForSingleObject(process) failed (Win32 "
				. A_LastError . ")."
		return false
	} catch as Err {
		Diagnostic := "WaitForSingleObject(process) threw: " . Err.Message
		return false
	}
}

; Callers confirm this exact handle has signaled: 259 is then a valid exit code,
; not evidence that the process is still running.
_SR_TreeReadExitCode(ProcessHandle, &ExitCode, &Diagnostic) {
	ExitCode := 0
	Diagnostic := ""
	try {
		local code := 0
		if !DllCall("Kernel32\GetExitCodeProcess", "Ptr", ProcessHandle,
				"UInt*", &code, "Int") {
			Diagnostic := "GetExitCodeProcess failed (Win32 "
				. A_LastError . ")."
			return false
		}
		ExitCode := code
		return true
	} catch as Err {
		Diagnostic := "GetExitCodeProcess threw: " . Err.Message
		return false
	}
}

; Used only for a suspended root whose Job assignment failed. It has no child,
; but TerminateProcess completion is still confirmed with the same finite budget.
_SR_TreeConfirmProcessExit(ProcessHandle, Errors) {
	local attempts := Floor(SR_TREE_TERMINATION_CONFIRM_BUDGET_MS
		/ SR_TREE_TERMINATION_CONFIRM_POLL_MS) + 1
	loop attempts {
		local diagnostic := ""
		if _SR_TreeProcessHasExited(ProcessHandle, &diagnostic)
			return true
		if diagnostic != "" {
			errors.Push(diagnostic)
			return false
		}
		if A_Index < attempts
			Sleep(SR_TREE_TERMINATION_CONFIRM_POLL_MS)
	}
	errors.Push("Process did not exit within the bounded "
		. SR_TREE_TERMINATION_CONFIRM_BUDGET_MS . " ms confirmation budget.")
	return false
}

; Native-only teardown. Always call outside Critical: forced termination uses a
; bounded, yielding accounting poll. The natural-completion path never kills;
; it trusts the zero accounting snapshot atomically captured by _SR_TreePoll.
; Native debt outlives logical completion, including unpublished launch bundles
_SR_TreeQuiesceNative(Claim, TerminateTree, WaitForExit := true) {
	if !IsObject(Claim)
		return false
	local previous_critical := Critical("On")
	try {
		if Claim.Get("NativeBusy", false)
			return false
		; Natural polling must retain query authority until the root code is known
		if !TerminateTree && Claim["ProcessHandle"]
			throw Error("Natural tree quiescence requires a reaped root; native ownership was retained")
		Claim["NativeBusy"] := true
		Claim["TerminateTree"] := TerminateTree
		_SR_TreeNativeDebts[ObjPtr(Claim)] := Claim
	} finally {
		Critical(previous_critical)
	}
	local process_handle := Claim["ProcessHandle"]
	local thread_handle := Claim["ThreadHandle"]
	local job_handle := Claim["JobHandle"]
	local assigned := Claim["Assigned"]
	; A busy claim remains the sole owner across yielding confirmation polls
	local errors := Claim.Get("NativeAttempted", false) ? Array() : Claim.Get("NativeErrors", Array())
	Claim["NativeAttempted"] := true
	Claim["NativeErrors"] := errors
	local exit_code := TerminateTree && !Claim.Get("NativeExitObserved", false) ? SR_TREE_TERMINATE_EXIT_CODE
		: Claim.Get("ExitCode", 0)
	local job_empty := (job_handle = 0 || !assigned)
	local process_exited := (process_handle = 0)

	try {
		if job_handle && assigned {
			if TerminateTree {
				try {
					if !DllCall("Kernel32\TerminateJobObject", "Ptr", job_handle,
							"UInt", SR_TREE_TERMINATE_EXIT_CODE, "Int")
						errors.Push("TerminateJobObject failed (Win32 " . A_LastError . ").")
				} catch as Err {
					errors.Push("TerminateJobObject threw: " . Err.Message)
				}
				; Observe the exact root before releasing references needed by job
				; accounting. A refused stop must retain this query capability
				if process_handle {
					local termination_exit_diagnostic := ""
					process_exited := WaitForExit
						? _SR_TreeConfirmProcessExit(process_handle, errors)
						: _SR_TreeProcessHasExited(process_handle, &termination_exit_diagnostic)
					if termination_exit_diagnostic != ""
						errors.Push(termination_exit_diagnostic)
					if process_exited {
						local observed_code := 0
						local code_diagnostic := ""
						if _SR_TreeReadExitCode(process_handle, &observed_code, &code_diagnostic) {
							exit_code := observed_code
							Claim["NativeExitObserved"] := true
						} else {
							errors.Push(code_diagnostic)
						}
					}
				}
				if _SR_TreeCloseNativeHandle("thread", thread_handle, errors)
					thread_handle := 0
				if process_exited && _SR_TreeCloseNativeHandle("process", process_handle, errors)
					process_handle := 0
				if !process_handle && !thread_handle {
					local accounting_diagnostic := ""
					job_empty := WaitForExit ? _SR_TreeConfirmJobEmpty(job_handle, errors)
						: _SR_TreeActiveProcessCount(job_handle, &accounting_diagnostic) = 0
					if accounting_diagnostic != ""
						errors.Push(accounting_diagnostic)
				}
			} else {
				job_empty := Claim.Get("AccountingConfirmedZero", false)
				if !job_empty
					errors.Push("Natural completion lacked an atomic ActiveProcesses=0 claim; refusing to report completion.")
			}
		} else if process_handle && TerminateTree {
			; CreateProcessW succeeded but assignment failed. The suspended root
			; has no descendants yet, so terminating that exact HANDLE is complete.
			try {
				if !DllCall("Kernel32\TerminateProcess", "Ptr", process_handle,
						"UInt", SR_TREE_TERMINATE_EXIT_CODE, "Int")
					errors.Push("TerminateProcess failed (Win32 " . A_LastError . ").")
			} catch as Err {
				errors.Push("TerminateProcess threw: " . Err.Message)
			}
		}

		if process_handle && !assigned {
			local process_diagnostic := ""
			if TerminateTree && !assigned {
				process_exited := WaitForExit ? _SR_TreeConfirmProcessExit(process_handle, errors)
					: _SR_TreeProcessHasExited(process_handle, &process_diagnostic)
				if process_diagnostic != ""
					errors.Push(process_diagnostic)
			} else {
				process_exited := _SR_TreeProcessHasExited(process_handle,
					&process_diagnostic)
				if process_diagnostic != ""
					errors.Push(process_diagnostic)
				else if !process_exited
					errors.Push("Process HANDLE was not signaled after accounting reached zero.")
			}
			if process_exited {
				local final_observed_code := 0
				local final_exit_diagnostic := ""
				if _SR_TreeReadExitCode(process_handle, &final_observed_code,
						&final_exit_diagnostic) {
					exit_code := final_observed_code
					Claim["NativeExitObserved"] := true
				} else {
					errors.Push(final_exit_diagnostic)
				}
			}
		}
	} finally {
		if _SR_TreeCloseNativeHandle("thread", thread_handle, errors)
			thread_handle := 0
		if process_exited && _SR_TreeCloseNativeHandle("process", process_handle, errors)
			process_handle := 0
		if job_empty && process_exited && !process_handle && !thread_handle
			&& _SR_TreeCloseNativeHandle("job", job_handle, errors)
			job_handle := 0
		previous_critical := Critical("On")
		try {
			Claim["ProcessHandle"] := process_handle
			Claim["ThreadHandle"] := thread_handle
			Claim["JobHandle"] := job_handle
			Claim["ExitCode"] := exit_code
			Claim["TreeQuiesced"] := job_empty && process_exited && !process_handle && !thread_handle && !job_handle
			Claim["NativeBusy"] := false
			if process_handle || thread_handle || job_handle
				_SR_TreeEnsurePoller()
			else if _SR_TreeNativeDebts.Has(ObjPtr(Claim))
				_SR_TreeNativeDebts.Delete(ObjPtr(Claim))
		} finally {
			Critical(previous_critical)
		}
	}
	_SR_TreeLogNativeDebt(Claim)
	return Claim["TreeQuiesced"]
}

; Retry without a bounded sleep on every timer tick; callback admission remains
; governed by the shared pause/revocation token, independently of native cleanup
_SR_TreeDrainNativeDebts() {
	local previous_critical := Critical("On")
	local snapshot := 0
	try snapshot := _SR_TreeNativeDebts.Clone()
	finally Critical(previous_critical)
	for identity, claim in snapshot {
		if !_SR_TreeNativeDebts.Has(identity) || claim.Get("NativeBusy", false)
			continue
		_SR_TreeQuiesceNative(claim, claim["TerminateTree"], false)
		local state := claim.Get("OwnerState", 0)
		if IsObject(state) {
			_SR_TreeRecordQuiesced(state, claim)
			_SR_TreeFinishClaim(claim)
		}
	}
}

_SR_TreeLogNativeDebt(Claim) {
	local diagnostic := ""
	for native_error in Claim.Get("NativeErrors", [])
		diagnostic .= native_error . " "
	if diagnostic = Claim.Get("NativeDiagnostic", "")
		return
	Claim["NativeDiagnostic"] := diagnostic
	if diagnostic != ""
		_SR_TreeLogError(Claim, "tree-owned task {1} native teardown diagnostic: {2}",
			Claim.Get("TaskId", "unpublished"), RTrim(diagnostic))
}

_SR_TreeCloseNativeHandle(Kind, NativeHandle, Errors) {
	if !NativeHandle
		return true
	try {
		if DllCall("Kernel32\CloseHandle", "Ptr", NativeHandle, "Int")
			return true
		Errors.Push("CloseHandle(" . Kind . ") failed (Win32 "
			. A_LastError . ").")
	} catch as Err {
		Errors.Push("CloseHandle(" . Kind . ") threw: " . Err.Message)
	}
	return false
}

; Central metadata preparation does not take native ownership or mutate State.
_SR_TreeNewTerminalClaim(State, Callback, AccountingConfirmedZero) {
	local task_id := State["TaskId"]
	local claim := Map(
		"OwnerState", State,
		"PrivateDiagnostics", State.Get("PrivateDiagnostics", false),
		"AllowWhileSuspended", State.Get("AllowWhileSuspended", false),
		"NativeExitObserved", State["RootReaped"],
		"TaskId", task_id,
		"Executable", State["Executable"],
		"PhaseProgram", State.Get("PhaseProgram", ""),
		"PhaseStartedTick", State.Get("PhaseStartedTick", 0),
		"TmpFile", State["TmpFile"],
		"CaptureDir", State.Get("CaptureDir", ""),
		"MaxOutputBytes", State.Get("MaxOutputBytes", 0),
		"AccountingConfirmedZero", AccountingConfirmedZero,
		"ProcessHandle", State["ProcessHandle"],
		"ThreadHandle", State["ThreadHandle"],
		"JobHandle", State["JobHandle"],
		"Assigned", State["JobHandle"] != 0,
		"ExitCode", State["ExitCode"],
		"TreeQuiesced", false,
		"NativeErrors", Array())
	_SR_CompletionInitClaim(claim, _SR_CompletionNewToken(Callback))
	return claim
}

; This private seam receives the per-call capsule, never a global debt fence.
_SR_TreeCreateSuspendedForState(Executable, CommandLine, CapturePath, Carrier) {
	Launch := Carrier["State"].Get("NativeLaunch", 0)
	Create := Launch is Map ? _SR_TreeCreatePrivateEnvironment.Bind(Launch) : PLC_CreateProcessWithInheritedHandles
	return _SR_TreeCreateSuspended(Executable, CommandLine, CapturePath, true,
		Create, _SR_TreeCloseLaunchStream, Carrier)
}

_SR_TreeCreatePrivateEnvironment(Launch, ApplicationPath, CommandBuffer, CreationFlags, StartupInfo, ProcessInfo) {
	return PLC_CreateProcessWithInheritedHandles(ApplicationPath, CommandBuffer, CreationFlags, StartupInfo,
		ProcessInfo, Launch["environment"], Launch["directory"])
}

_SR_TreeCreationFailureCarrier(State, AdoptFn := _SR_TreeAttachCreationFailure) {
	if !HasMethod(AdoptFn, "Call")
		throw TypeError("Creation failure adopter must be callable")
	local claim := _SR_TreeNewTerminalClaim(State, 0, false)
	claim["Pid"] := 0
	local carrier := Map("State", State, "Claim", claim, "Published", false,
		"AdoptFn", AdoptFn, "AdoptionFailed", false)
	_SR_TreeValidateCreationFailureCarrier(carrier)
	State["CreationFailureCarrier"] := carrier
	return carrier
}

_SR_TreeValidateCreationFailureCarrier(Carrier) {
	if !(Carrier is Map) || !(Carrier.Get("State", 0) is Map)
			|| !(Carrier.Get("Claim", 0) is Map) || Carrier.Get("Published", true)
			|| !HasMethod(Carrier.Get("AdoptFn", 0), "Call")
		throw TypeError("Invalid creation failure capsule")
	local state := Carrier["State"], claim := Carrier["Claim"]
	if !state["Starting"] || state["Started"] || state["TerminalClaimed"]
			|| claim["OwnerState"] != state || claim["ClaimIdentity"] != ObjPtr(claim)
			|| claim["ProcessHandle"] || claim["ThreadHandle"] || claim["JobHandle"]
			|| state["ProcessHandle"] || state["ThreadHandle"] || state["JobHandle"]
		throw Error("Creation failure capsule cannot borrow native ownership")
}

_SR_TreeAttachCreationFailure(Carrier) {
	local previous_critical := Critical("On")
	try {
		local state := Carrier["State"], claim := Carrier["Claim"]
		if !Carrier["Published"]
			throw Error("Creation failure capsule has no native receipt")
		if state["TerminalClaimed"] {
			if state["TerminalClaim"] != claim
				throw Error("Creation failure capsule has a competing owner")
			return true
		}
		if !state["Starting"] || state["Started"]
				|| state["ProcessHandle"] || state["ThreadHandle"] || state["JobHandle"]
			throw Error("Creation failure State cannot borrow native ownership")
		local pending_callback := state["PendingTerminationCallback"]
		claim["CallbackToken"]["Callback"] := IsObject(pending_callback) ? pending_callback : 0
		state["PendingTerminationCallback"] := 0
		state["OnDone"] := 0
		state["TerminalClaim"] := claim
		state["TerminalClaimed"] := true
		state["FinalizationPending"] := true
		state["Starting"] := false
		return true
	} finally Critical(previous_critical)
}

_SR_TreeRecordQuiesced(State, Claim) {
	if !IsObject(Claim)
		return
	local previous_critical := Critical("On")
	try {
		State["TreeQuiesced"] := Claim["TreeQuiesced"]
		State["FinalizationPending"] := !Claim["TreeQuiesced"]
		if Claim["TreeQuiesced"]
			Claim["OwnerState"] := 0
	}
	finally Critical(previous_critical)
}

; Filesystem capture and callbacks are intentionally separated from the native
; ownership fence so neither can run while Critical. The capture is read, then
; removed; a foreign handle that still locks it defers only the removal, never
; the completion (DeleteFn is a regression seam for DeleteFileW).
_SR_TreeFinishClaim(Claim, ReadFn := 0, DeleteFn := 0) {
	if !IsObject(Claim)
		return false
	if !Claim.Get("TreeQuiesced", false)
		return false
	if !_SR_CompletionBegin(Claim)
		return false
	try {
		_SR_TreeLogNativeDebt(Claim)
		local stdout := "", stderr := ""
		local tmp_file := Claim["TmpFile"]
		try {
			if tmp_file != "" && !Claim.Has("NeverRan") {
				local max_output_bytes := Claim.Get("MaxOutputBytes", 0)
				local output_bytes := FileGetSize(tmp_file)
				if max_output_bytes > 0 && output_bytes > max_output_bytes {
					Claim["ExitCode"] := 63
					_SR_TreeLogError(Claim, "tree-owned task {1} output exceeded its {2}-byte ceiling; body was not read.",
						Claim["TaskId"], max_output_bytes)
				} else {
					local output := IsObject(ReadFn) ? ReadFn.Call(tmp_file) : FileRead(tmp_file)
					stdout := Trim(output, "`r`n")
				}
			}
		} catch as Err {
			stderr := Err.Message
			if (Claim is Map) && Claim.Get("PrivateDiagnostics", false) == true
				_SR_TreeLogError(Claim, "tree-owned task {1} output cleanup failed: {2}",
					Claim["TaskId"], Err.Message)
			else
				_SR_LogError("tree-owned task {1} output cleanup failed: {2}",
					Claim["TaskId"], Err.Message)
		} finally {
			_SR_TreeCleanupCapture(Claim, DeleteFn)
		}
		_SR_CompletionQueue(Claim, Claim["ExitCode"], stdout, stderr)
	} finally {
		Claim["CompletionBusy"] := false
	}
	_SR_CompletionDispatch(Claim)
	return true
}

; Removes a finished task's capture. A refusal that another process's handle
; explains keeps the claim as capture debt, retried by the tree poller until
; the lock budget hands the folder to the next process's sweep; any other
; refusal is an error. Returns true once this process owns nothing of it.
_SR_TreeCleanupCapture(Claim, DeleteFn := 0) {
	local refusal := 0
	try refusal := _SR_CaptureRemove(Claim, DeleteFn)
	catch as Err {
		_SR_TreeSetCaptureDebt(Claim, false)
		_SR_TreeLogError(Claim, "tree-owned task {1} output deletion failed: {2}",
			Claim["TaskId"], Err.Message)
		return true
	}
	local outcome := _SR_CaptureSettle(Claim, refusal, "Tree-owned task " . Claim["TaskId"])
	_SR_TreeSetCaptureDebt(Claim, outcome = "retry")
	return outcome != "retry"
}

; Publishes or retires the exact claim as capture debt; a retained debt keeps
; the tree poller armed, published first so the next tick can reach it.
_SR_TreeSetCaptureDebt(Claim, Pending) {
	local previous_critical := Critical("On")
	try {
		local identity := ObjPtr(Claim)
		if Pending
			_SR_TreeCaptureDebts[identity] := Claim
		else if _SR_TreeCaptureDebts.Has(identity)
			_SR_TreeCaptureDebts.Delete(identity)
	} finally {
		Critical(previous_critical)
	}
	if !Pending
		return
	; Completion never depends on the retry timer; any later poll still drains it
	try _SR_TreeEnsurePoller()
	catch as Err
		_SR_TreeLogError(Claim, "tree-owned task {1} capture retry timer failed: {2}",
			Claim["TaskId"], Err.Message)
}

; Retries every retained capture; each retry runs the same one-shot settlement
_SR_TreeDrainCaptureDebts(DeleteFn := 0) {
	local previous_critical := Critical("On")
	local snapshot := 0
	try snapshot := _SR_TreeCaptureDebts.Clone()
	finally Critical(previous_critical)
	for identity, claim in snapshot {
		if _SR_TreeCaptureDebts.Has(identity)
			_SR_TreeCleanupCapture(claim, DeleteFn)
	}
}

; Caller owns Critical. Applying the timer before publishing its logical flag
; makes the two states one transaction: a failing SetTimer cannot commit a lie,
; and an old empty tick cannot disarm a newly published owner's poller.
_SR_TreeSetPollerRunningLocked(Desired, ApplyTimer := 0) {
	global _SR_TreePollRunning, _SR_POLL_INTERVAL_MS
	if !A_IsCritical
		throw Error("tree-owned poller transition requires Critical")
	local period := Desired ? _SR_POLL_INTERVAL_MS : 0
	if IsObject(ApplyTimer)
		ApplyTimer.Call(period)
	else if Desired
		SetTimer(_SR_TreePoll, _SR_POLL_INTERVAL_MS)
	else
		SetTimer(_SR_TreePoll, 0)
	_SR_TreePollRunning := Desired
}

_SR_TreeEnsurePoller(ApplyTimer := 0) {
	global _SR_TreePollRunning
	local previous_critical := Critical("On")
	try {
		if !_SR_TreePollRunning
			_SR_TreeSetPollerRunningLocked(true, ApplyTimer)
	} finally {
		Critical(previous_critical)
	}
}

; Poll exact process HANDLEs. ProcessExist(PID) is forbidden here: PID reuse can
; keep a completed task alive or make teardown target an unrelated process.
_SR_TreePoll(ApplyTimer := 0) {
	_SR_TreeDrainNativeDebts()
	_SR_TreeDrainCaptureDebts()
	_SR_CompletionDrain()
	local snapshot := 0
	local previous_critical := Critical("On")
	try {
		if _SR_TreeOwnedTasks.Count = 0 && _SR_TreeNativeDebts.Count = 0
			&& _SR_TreeCaptureDebts.Count = 0 {
			_SR_TreeSetPollerRunningLocked(false, ApplyTimer)
			return
		} else {
			; A pause holds each task below, except one its owner let run through it.
			snapshot := _SR_TreeOwnedTasks.Clone()
		}
	} finally {
		Critical(previous_critical)
	}
	if !IsObject(snapshot)
		return

	for task_id, state in snapshot {
		local claim := 0
		local poll_diagnostic := ""
		local force_terminate := false
		previous_critical := Critical("On")
		try {
			if _SR_HeldByPause(state) || state["TerminalClaimed"]
				continue
			if state["ThreadHandle"] {
				local thread_errors := []
				if _SR_TreeCloseNativeHandle("thread", state["ThreadHandle"], thread_errors)
					state["ThreadHandle"] := 0
				else if state.Get("ThreadCloseDiagnostic", "") != thread_errors[1] {
					state["ThreadCloseDiagnostic"] := thread_errors[1]
					poll_diagnostic := thread_errors[1]
				}
			}

			; Root reap: once the exact root HANDLE signals, capture its exit code,
			; take-and-zero it, then close it. Job accounting cannot decrement
			; ActiveProcesses while this retained process reference still exists.
			if !state["RootReaped"] {
				local process_handle := state["ProcessHandle"]
				if !process_handle
					continue
				local wait_diagnostic := ""
				if _SR_TreeProcessHasExited(process_handle, &wait_diagnostic) {
					local observed_exit_code := 0
					local exit_diagnostic := ""
					if _SR_TreeReadExitCode(process_handle, &observed_exit_code,
							&exit_diagnostic) {
						state["ExitCode"] := observed_exit_code
						state["ExitQueryDiagnostic"] := ""
						local close_errors := Array()
						if _SR_TreeCloseNativeHandle("process", process_handle, close_errors) {
							state["ProcessHandle"] := 0
							state["Pid"] := 0
							state["RootReaped"] := true
						}
						if close_errors.Length > 0 && state.Get("ProcessCloseDiagnostic", "") != close_errors[1] {
							state["ProcessCloseDiagnostic"] := close_errors[1]
							poll_diagnostic := close_errors[1]
						}
					} else if state["ExitQueryDiagnostic"] != exit_diagnostic {
						; A signaled process can still refuse a code query. Preserve its
						; exact handle for retry instead of publishing the default zero
						state["ExitQueryDiagnostic"] := exit_diagnostic
						poll_diagnostic := exit_diagnostic . " Native ownership retained for retry."
					}
				} else if wait_diagnostic != "" {
					poll_diagnostic := wait_diagnostic
					force_terminate := true
					claim := _SR_TreeClaimTaskLocked(state, true, false)
					if IsObject(claim)
						claim["NativeErrors"].Push(wait_diagnostic)
				}
			}

			; Tree drain: retain the JobHandle and task registry entry while any
			; descendant remains. Natural completion never terminates that valid
			; survivor; OnDone becomes claimable only at ActiveProcesses == 0.
			if !IsObject(claim) && state["RootReaped"] {
				local accounting_diagnostic := ""
				local active_processes := _SR_TreeActiveProcessCount(
					state["JobHandle"], &accounting_diagnostic)
				if active_processes = 0 {
					state["AccountingDiagnosticLogged"] := false
					state["AccountingFailureCount"] := 0
					claim := _SR_TreeClaimTaskLocked(state, true, true)
				} else if active_processes < 0 {
					state["AccountingFailureCount"] += 1
					if !state["AccountingDiagnosticLogged"] {
						poll_diagnostic := accounting_diagnostic
						state["AccountingDiagnosticLogged"] := true
					}
					if state["AccountingFailureCount"] >= SR_TREE_ACCOUNTING_FAILURE_LIMIT {
						force_terminate := true
						claim := _SR_TreeClaimTaskLocked(state, true, false)
						if IsObject(claim)
							claim["NativeErrors"].Push("Repeated job-accounting failure forced fail-closed teardown: "
								. accounting_diagnostic)
					}
				} else {
					state["AccountingDiagnosticLogged"] := false
					state["AccountingFailureCount"] := 0
				}
			}
		} finally {
			Critical(previous_critical)
		}
		if poll_diagnostic != ""
			_SR_TreeLogError(state, "tree-owned task {1} poll diagnostic: {2}",
				task_id, poll_diagnostic)
		if IsObject(claim) {
			_SR_TreeQuiesceNative(claim, force_terminate)
			_SR_TreeRecordQuiesced(state, claim)
			_SR_TreeFinishClaim(claim)
		}
	}
}






; =============================================
; =============================================
; ======= 3.2) Legacy completion poller =======
; =============================================
; =============================================

; Ensures the global completion-poll timer is running.
; Called lazily when the first task is spawned.
_SR_EnsurePoller() {
	; Assigned below (line "_SR_PollRunning := true"), so without this
	; declaration AHK v2 treats the name as a function-local for the WHOLE
	; function body — the read on the very next line then throws "This local
	; variable has not been assigned a value" instead of seeing the module
	; global's current state.
	global _SR_PollRunning
	local previous_critical := Critical("On")
	try {
		if !_SR_PollRunning {
			SetTimer(_SR_Poll, _SR_POLL_INTERVAL_MS)
			_SR_PollRunning := true
		}
	} finally {
		Critical(previous_critical)
	}
}

; Periodic timer: checks every active task and fires OnDone when the process exits.
; Self-disarms when no tasks remain so it consumes no CPU at idle.
_SR_Poll() {
	; Same auto-local shadowing hazard as _SR_EnsurePoller() above — this
	; function also assigns _SR_PollRunning.
	global _SR_PollRunning
	_SR_LegacyDrainReleases()
	_SR_CompletionDrain()
	local snapshot := 0
	local previous_critical := Critical("On")
	try {
		if _SR_ActiveTasks.Count = 0 && _SR_LegacyReleaseOwners.Count = 0
			&& _SR_PendingCallbacks.Count = 0 {
			; Disarming under the same Critical span closes the empty->new-task race:
			; an intervening start cannot arm the timer and then have this tick erase it.
			_SR_PollRunning := false
			SetTimer(_SR_Poll, 0)
			return
		}

		; This periodic SetTimer bypasses native Suspend() (only Hotkeys/Hotstrings
		; are disarmed) — skip firing OnDone callbacks while paused. Tasks stay in
		; _SR_ActiveTasks and the next tick after resume picks them back up.
		if A_IsSuspended
			return
		snapshot := _SR_ActiveTasks.Clone()
	} finally {
		Critical(previous_critical)
	}

	; The Clone is shallow: task remains the exact state Map whose ObjPtr was
	; published. Every terminal path must win _SR_LegacyClaimCompletion first.
	for task_id, task in snapshot {
		local claim := 0
		try claim := _SR_LegacyObserveCompletion(task_id, task)
		catch as Err {
			if task["ProcessDiagnostic"] != Err.Message {
				task["ProcessDiagnostic"] := Err.Message
				_SR_LogError("Legacy task {1} exit observation failed: {2}", task_id, Err.Message)
			}
			continue
		}
		if !IsObject(claim)
			continue
		_SR_LegacyFinishCompletion(claim, claim["ExitCode"])
	}
}

; Observe and claim under one non-yielding identity fence. Never reopen a PID:
; the original process handle remains valid even after Windows collects the PID
_SR_LegacyObserveCompletion(TaskId, State, ReadFn := 0) {
	local previous_critical := Critical("On")
	try {
		if A_IsSuspended || !(State is Map) || State["TaskId"] != TaskId
			|| State["Phase"] != SR_LEGACY_PHASE_RUNNING
			|| !_SR_LegacyRegistryOwnsLocked(State)
			return 0
		local native := State["Native"]
		if !(native is Map) || !native["ProcessHandle"]
			throw Error("Legacy process capability is missing.")
		local wait_result := DllCall("Kernel32\WaitForSingleObject",
			"Ptr", native["ProcessHandle"], "UInt", 0, "UInt")
		if wait_result = SR_TREE_WAIT_TIMEOUT
			return 0
		if wait_result != SR_TREE_WAIT_OBJECT_0
			throw Error("WaitForSingleObject failed (Win32 " . A_LastError . ").")
		local code := IsObject(ReadFn) ? ReadFn.Call(native["ProcessHandle"])
			: _SR_LegacyReadExitCode(native["ProcessHandle"])
		local claim := _SR_LegacyClaimCompletion(TaskId, State)
		claim["ExitCode"] := code
		return claim
	} finally {
		Critical(previous_critical)
	}
}

; The caller first proves the handle signaled, so 259 is a legitimate exit code
_SR_LegacyReadExitCode(ProcessHandle) {
	local code := 0
	if !DllCall("Kernel32\GetExitCodeProcess", "Ptr", ProcessHandle, "UInt*", &code, "Int")
		throw Error("GetExitCodeProcess failed (Win32 " . A_LastError . ").")
	return code
}

; A refused close retains the exact claim independently of logical completion.
; Retry only native release, never output capture or the one-shot callback
_SR_LegacyReleaseProcess(Claim, CloseFn := 0, ArmFn := 0) {
	local diagnostic := "", released := false
	local previous_critical := Critical("On")
	try {
		if Claim["TeardownRequested"] && !Claim["ProcessExited"]
			return false
		local native := Claim.Get("Native", 0)
		local identity := ObjPtr(Claim)
		if !IsObject(native) {
			Claim["ReleaseRequested"] := true
			if Claim["CapturePending"]
				return false
			if _SR_LegacyReleaseOwners.Has(identity)
				_SR_LegacyReleaseOwners.Delete(identity)
			return true
		}
		if !_SR_LegacyReleaseOwners.Has(identity)
			|| ObjPtr(_SR_LegacyReleaseOwners[identity]) != identity
			throw Error("Legacy native release owner is missing.")
		Claim["ReleaseRequested"] := true
		if Claim["ReleaseBusy"]
			return false
		Claim["ReleaseBusy"] := true
		try {
			for key in ["ThreadHandle", "ProcessHandle"] {
				local native_handle := native.Get(key, 0)
				if !native_handle
					continue
				local accepted := IsObject(CloseFn) ? CloseFn.Call(native_handle)
					: DllCall("Kernel32\CloseHandle", "Ptr", native_handle, "Int")
				if !accepted
					throw Error("CloseHandle(" . key . ") failed (Win32 " . A_LastError . ").")
				native[key] := 0
			}
			Claim["Native"] := 0
			released := !Claim["CapturePending"]
			if released
				_SR_LegacyReleaseOwners.Delete(identity)
		} catch as Err {
			if Claim["ReleaseDiagnostic"] != Err.Message {
				Claim["ReleaseDiagnostic"] := Err.Message
				diagnostic := Err.Message
			}
		} finally {
			Claim["ReleaseBusy"] := false
		}
	} finally {
		Critical(previous_critical)
	}
	if diagnostic != ""
		_SR_LogError("Legacy task {1} retains native release debt: {2}", Claim["TaskId"], diagnostic)
	if !released
		_SR_LegacyArmCleanupRetry(Claim, ArmFn)
	return released
}

_SR_LegacyArmCleanupRetry(Claim, ArmFn := 0) {
	try {
		if IsObject(ArmFn)
			ArmFn.Call()
		else
			_SR_EnsurePoller()
	} catch as Err {
		; Keep the retry owner reachable without suppressing terminal notification
		if Claim["ReleaseArmDiagnostic"] != Err.Message {
			Claim["ReleaseArmDiagnostic"] := Err.Message
			_SR_LogError("Legacy task {1} release retry timer failed: {2}", Claim["TaskId"], Err.Message)
		}
	}
}

; New launches cannot accumulate native close debt indefinitely
_SR_LegacyDrainReleases() {
	local snapshot := 0
	local previous_critical := Critical("On")
	try snapshot := _SR_LegacyReleaseOwners.Clone()
	finally Critical(previous_critical)
	local released := true
	for identity, claim in snapshot {
		if claim["TeardownRequested"] {
			if !_SR_LegacyTerminateClaim(claim, claim["UseDirectFallback"],
				claim["TreeKillFn"], claim["DirectKillFn"])
				released := false
			continue
		}
		if claim["CompletionBusy"] {
			if claim["ReleaseRequested"]
				released := false
			continue
		}
		if claim["Finished"] && claim["CapturePending"] {
			if !_SR_LegacyCleanupCaptureDirectory(claim)
				released := false
		}
		if claim["ReleaseRequested"] && !_SR_LegacyReleaseProcess(claim)
			released := false
	}
	return released
}





; ====================================
; ====================================
; ======= 3.3) Capture cleanup =======
; ====================================
; ====================================

; Deletes a capture file, then its private folder. Returns 0 once both are gone
; (already absent counts), or the Win32 code of a refusal another process's
; handle explains, for the caller to retry; any other refusal throws. Capture
; is a Map holding "TmpFile" and "CaptureDir" ("" skips either); it records the
; file's removal, as a retry would otherwise reopen a delete-pending file and
; read ERROR_ACCESS_DENIED. DeleteFn replaces DeleteFileW in regression tests.
_SR_CaptureRemove(Capture, DeleteFn := 0) {
	local tmp_file := Capture["TmpFile"]
	if tmp_file != "" && !Capture.Get("CaptureFileRemoved", false) {
		local deleted := IsObject(DeleteFn) ? DeleteFn.Call(tmp_file)
			: DllCall("Kernel32\DeleteFileW", "WStr", tmp_file, "Int")
		if !deleted {
			local delete_error := A_LastError
			if delete_error = SR_ERROR_SHARING_VIOLATION || delete_error = SR_ERROR_LOCK_VIOLATION
				return delete_error
			if delete_error != SR_ERROR_FILE_NOT_FOUND && delete_error != SR_ERROR_PATH_NOT_FOUND
				throw Error("DeleteFileW failed (Win32 " . delete_error . ").")
		}
		Capture["CaptureFileRemoved"] := true
	}
	local capture_dir := Capture.Get("CaptureDir", "")
	if capture_dir != "" && !DllCall("Kernel32\RemoveDirectoryW", "WStr", capture_dir, "Int") {
		local directory_error := A_LastError
		if directory_error = SR_ERROR_SHARING_VIOLATION || directory_error = SR_ERROR_DIR_NOT_EMPTY
			return directory_error
		if directory_error != SR_ERROR_FILE_NOT_FOUND && directory_error != SR_ERROR_PATH_NOT_FOUND
			throw Error("RemoveDirectoryW failed (Win32 " . directory_error . ").")
	}
	return 0
}

; Settles one removal attempt on the claim that owns the capture: "done" once
; removed, "retry" while another process's handle refuses it within
; SR_CAPTURE_LOCK_BUDGET_MS, "abandoned" once that budget is spent. A scanner
; holding a just-closed file is expected, so the first refusal and a later
; removal are DEBUG. A lock outliving the budget is WARN, once: the next
; process's sweep recovers the folder, but a handle held that long needs a look.
; ERROR stays for the refusals no foreign handle explains.
_SR_CaptureSettle(Claim, Refusal, Owner, NowTick := unset) {
	if !IsSet(NowTick)
		NowTick := A_TickCount
	if !Refusal {
		if Claim.Has("CaptureLockSince")
			_SR_LogAt("Debug", "{1} capture removed {2} ms after another process first held it (Win32 {3}).",
				Owner, TickElapsed64(Claim["CaptureLockSince"], NowTick), Claim["CaptureLockCode"])
		return "done"
	}
	if !Claim.Has("CaptureLockSince") {
		Claim["CaptureLockSince"] := NowTick
		Claim["CaptureLockCode"] := Refusal
		_SR_LogAt("Debug", "{1} capture is held by another process (Win32 {2}); retrying its removal for up to {3} ms.",
			Owner, Refusal, SR_CAPTURE_LOCK_BUDGET_MS)
		return "retry"
	}
	local held_ms := TickElapsed64(Claim["CaptureLockSince"], NowTick)
	if held_ms < SR_CAPTURE_LOCK_BUDGET_MS
		return "retry"
	local capture_dir := Claim.Get("CaptureDir", "")
	_SR_LogAt("Warn", "{1} capture '{2}' is still held by another process after {3} ms (Win32 {4}); the next start's sweep removes it.",
		Owner, capture_dir != "" ? capture_dir : Claim["TmpFile"], held_ms, Refusal)
	return "abandoned"
}

; Removes the capture folders of processes that have exited: a lock that
; outlived its budget, or an owner that exited with cleanup pending, left them.
; A folder whose owner PID is live, even a reused one, waits for a later start.
; Never throws: it runs inside the first capture allocation of a process.
; @param Directory {String} Folder holding the capture folders.
; @param CurrentPid {Integer} This process, whose folders are never swept.
; @returns {Map} "removed" and "kept" folder counts.
_SR_CaptureSweepStale(Directory, CurrentPid) {
	local removed := 0, kept := 0, first_refusal := ""
	local name_pattern := "^" . SR_CAPTURE_DIR_PREFIX . "([1-9]\d{0,9})_[1-9]\d*$"
	try {
		Loop Files Directory . "\" . SR_CAPTURE_DIR_PREFIX . "*", "D" {
			if !RegExMatch(A_LoopFileName, name_pattern, &name_match)
				continue
			local owner_pid := Integer(name_match[1])
			if owner_pid > 0xFFFFFFFF || owner_pid = CurrentPid
				|| ProcessExist(owner_pid) = owner_pid
				continue
			local capture := Map("TmpFile", A_LoopFileFullPath . "\output.tmp",
				"CaptureDir", A_LoopFileFullPath . "\")
			local refusal := 0, diagnostic := ""
			try {
				; A folder reached through a link is not this adapter's to empty.
				if !InStr(A_LoopFileAttrib, "L")
					_SR_CaptureSweepMembers(A_LoopFileFullPath)
				refusal := _SR_CaptureRemove(capture)
			} catch as Err
				diagnostic := Err.Message
			if !refusal && diagnostic = "" {
				removed += 1
				continue
			}
			kept += 1
			if first_refusal = ""
				first_refusal := A_LoopFileName . ": "
					. (diagnostic != "" ? diagnostic : "Win32 " . refusal)
		}
	} catch as Err {
		kept += 1
		first_refusal := "enumeration failed: " . Err.Message
	}
	if removed
		_SR_LogAt("Info", "Removed {1} capture folder(s) that exited processes left in '{2}'.",
			removed, Directory)
	if kept
		_SR_LogAt("Warn", "{1} stale capture folder(s) could not be removed ({2}); the next start retries.",
			kept, first_refusal)
	return Map("removed", removed, "kept", kept)
}

; Deletes the files an exited owner left in its capture folder. A managed HTTP
; request stages more than the capture file there, and its transport.json holds
; the request's headers and body in clear: left alone, they outlive the crash and
; the folder refuses removal at every later start. A file another process still
; holds stays; the folder's own removal then reports the refusal.
; @param Folder {String} The capture folder of an exited owner.
_SR_CaptureSweepMembers(Folder) {
	Loop Files Folder . "\*", "F"
		DllCall("Kernel32\DeleteFileW", "WStr", A_LoopFileFullPath, "Int")
}
