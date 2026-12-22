; hotstrings/engine/expander/uia_selection_worker.ahk

; ==============================================================================
; MODULE: UIA Probe Worker
; DESCRIPTION:
; Owns the killable, out-of-process UIA selection, password and bounds probes. The
; resident driver only posts an integer request and receives one bounded
; WM_COPYDATA result; every cross-process COM call stays inside the disposable
; worker process, away from the thread that dispatches keyboard hooks.
;
; FEATURES & RATIONALE:
; 1. Persistent worker: process creation happens once, not on every selection
;    gesture. The hot-path request is one non-blocking PostMessage.
; 2. Enforceable deadline: a one-shot timer retires request ownership and kills
;    the worker after 60 ms. A COM call cannot overrun that budget in the driver.
; 3. Context fence: request, worker observation and live publication must agree
;    on top-level HWND, focused-control HWND and physical-input generation.
; 4. Exact-once terminal: timeout, stop, worker exit and WM_COPYDATA all compete
;    for one registry entry; the winner deletes it before any callback or kill.
; 5. Quiet spawn: creating the worker is the one native call the resident
;    driver still makes for it, and it waits on the system: a process start on
;    a PC out of memory held the keyboard hook's thread for 655 ms (field log
;    of 2026-12-17 18:59:48, 98 % of memory in use). UIASW_StartWhenQuiet runs
;    it only when the system has memory to give and, for the idle poll, once
;    the person has stopped typing; it is timed as UIA.WorkerSpawn so a stall it
;    causes names it. Consecutive failed starts double the backoff.
; ==============================================================================

#Requires AutoHotkey v2.0+
; The spawn bounds below are read before the boot loads the timing registry.
#Include %A_LineFile%\..\..\..\..\_generated\registry_limits.ahk





; ====================================
; ====================================
; ======= 1/ Constants & state =======
; ====================================
; ====================================

global UIASW_DEADLINE_MS := 60
; Compiled workers reuse the main executable and may cross a cold bundle check
; before reaching their early exit. This is a startup watchdog, not the 60 ms
; per-request provider deadline, so allow that bounded one-time cost.
global UIASW_START_DEADLINE_MS := 5000
global UIASW_START_BACKOFF_MS := 30000
; Each further consecutive failed start doubles the backoff, up to this bound:
; a worker that cannot start on a starved PC is not respawned every 30 s.
global UIASW_START_BACKOFF_MAX_MS := RegistryEarlyGet("adapters", "uia_worker_start_backoff_max_ms")
; A system memory load at or above this percentage defers the spawn: creating a
; process then pages, and the page-in waits on the thread of the keyboard hook.
global UIASW_SPAWN_MAX_MEMORY_LOAD_PCT := RegistryEarlyGet("adapters", "uia_worker_spawn_max_memory_load_pct")
; The idle poll spawns the worker only after this much physical idle time, so
; no keystroke arrives while the process start holds the thread.
global UIASW_SPAWN_IDLE_MS := RegistryEarlyGet("adapters", "uia_worker_spawn_idle_ms")
global UIASW_MAX_RESULT_BYTES := 40000
global UIASW_READY_MAX_BYTES := 64
; A pushed caret is eleven short numbers and a source name.
global UIASW_CARET_PUSH_MAX_BYTES := RegistryLimitsCount("limits", "caret_push_bytes")
global UIASW_TERMINATION_RETRY_MS := 250

class UIASWState {
	static worker_generation := 0
	; Construction is owned before a shell handle exists, so Stop can cancel it.
	static starting_generation := 0
	static request_generation := 0
	static handle := 0
	static worker_hwnd := 0
	; Kernel HANDLE opened from the worker's ready HWND. Retaining it prevents a
	; recycled numeric PID from ever becoming the target of a deadline teardown.
	static worker_process_handle := 0
	static pending := 0
	static start_deadline_fn := 0
	static start_failure_tick := 0
	; Consecutive failed starts since the last ready handshake; sets the backoff.
	static start_failures := 0
	; Whether the current memory-pressure deferral was already logged.
	static spawn_deferral_logged := false
	; Human-readable startup phase retained for the bounded timeout diagnostic.
	; No provider text or foreground-window metadata is ever stored here.
	static start_diagnostic := "never started"
	static handlers_registered := false
	; The caret feed: its consumer (0 when nobody follows), the rate bound the
	; worker applies, and the subscription a push must name.
	static follow_fn := 0
	static follow_interval_ms := 0
	static follow_generation := 0
	; A refused async tree-kill request remains reachable here until a later retry
	; is accepted. Clearing the primary worker slot before that receipt exists can
	; admit a replacement while the old provider process is still alive forever.
	static cleanup_debt := []
	static cleanup_draining := false
	; Native process handles whose CloseHandle receipt was refused. Keep these
	; exact capabilities reachable and block replacement admission until retry
	; proves that the kernel ownership was released.
	static process_cleanup_debt := []
	static process_cleanup_draining := false
	static cleanup_retry_armed := false
	; Test seams. Production leaves all at 0.
	static spawn_fn := 0
	static post_fn := 0
	static follow_post_fn := 0
	static open_process_fn := 0
	static terminate_process_fn := 0
	static close_process_fn := 0
	static cleanup_timer_fn := 0
	; () => system memory load in percent; () => physical idle ms.
	static memory_load_fn := 0
	static idle_ms_fn := 0
}





; ======================================
; ======================================
; ======= 2/ Resident controller =======
; ======================================
; ======================================

UIASW_EnsureHandlers() {
	if UIASWState.handlers_registered
		return
	OnMessage(0x004A, UIASW_OnCopyData)
	UIASWState.handlers_registered := true
}

; Removes the worker reply handler when the driver exits, before its variables
; are freed (MenuPopulation_Shutdown explains why an exit can still dispatch
; messages).
UIASW_ShutdownHandlers() {
	if !UIASWState.handlers_registered
		return
	OnMessage(0x004A, UIASW_OnCopyData, 0)
	UIASWState.handlers_registered := false
}

UIASW_IsReady() {
	return IsObject(UIASWState.handle) && UIASWState.worker_hwnd != 0
}

UIASW_TerminateHandle(Handle) {
	if !IsObject(Handle)
		return true
	if HasMethod(Handle, "terminateAsync") {
		Succeeded := false
		try Succeeded := Handle.terminateAsync() == true
		catch as Err
			try LoggerError("Layout",
				"UIA worker termination request threw: {1}.", Err.Message)
		return Succeeded
	}
	; Test/dummy handles may only implement the original interface.
	if !HasMethod(Handle, "terminate")
		return false
	try {
		Handle.terminate()
		return true
	} catch as Err {
		try LoggerError("Layout", "UIA worker termination threw: {1}.", Err.Message)
		return false
	}
}

UIASW_ArmTerminationRetry() {
	global UIASW_TERMINATION_RETRY_MS
	PreviousCritical := Critical("On")
	try {
		if (UIASWState.cleanup_debt.Length = 0
				&& UIASWState.process_cleanup_debt.Length = 0)
			return true
		if UIASWState.cleanup_retry_armed
			return true
		UIASWState.cleanup_retry_armed := true
	} finally Critical(PreviousCritical)
	try {
		if HasMethod(UIASWState.cleanup_timer_fn, "Call")
			UIASWState.cleanup_timer_fn.Call(UIASW_RetryTerminationDebt,
				-UIASW_TERMINATION_RETRY_MS)
		else
			SetTimer(UIASW_RetryTerminationDebt, -UIASW_TERMINATION_RETRY_MS)
		return true
	} catch as Err {
		PreviousCritical := Critical("On")
		try UIASWState.cleanup_retry_armed := false
		finally Critical(PreviousCritical)
		try LoggerError("Layout",
			"Could not arm UIA worker termination retry: {1}.", Err.Message)
		return false
	}
}

UIASW_QueueTerminationDebt(Handle, ArmRetry := true) {
	if !IsObject(Handle)
		return false
	PreviousCritical := Critical("On")
	try {
		for Existing in UIASWState.cleanup_debt {
			if ObjPtr(Existing) = ObjPtr(Handle)
				return false
		}
		UIASWState.cleanup_debt.Push(Handle)
	} finally Critical(PreviousCritical)
	if ArmRetry
		UIASW_ArmTerminationRetry()
	return true
}

UIASW_RemoveTerminationDebt(Handle) {
	PreviousCritical := Critical("On")
	try {
		for Index, Existing in UIASWState.cleanup_debt {
			if ObjPtr(Existing) = ObjPtr(Handle) {
				UIASWState.cleanup_debt.RemoveAt(Index)
				return true
			}
		}
		return false
	} finally Critical(PreviousCritical)
}

UIASW_DrainTerminationDebt() {
	PreviousCritical := Critical("On")
	try {
		if UIASWState.cleanup_debt.Length = 0
			return true
		if UIASWState.cleanup_draining
			return false
		UIASWState.cleanup_draining := true
		Pending := UIASWState.cleanup_debt.Clone()
	} finally Critical(PreviousCritical)
	try {
		for Handle in Pending {
			if UIASW_TerminateHandle(Handle)
				UIASW_RemoveTerminationDebt(Handle)
		}
	} finally {
		PreviousCritical := Critical("On")
		try UIASWState.cleanup_draining := false
		finally Critical(PreviousCritical)
	}
	PreviousCritical := Critical("On")
	try Complete := UIASWState.cleanup_debt.Length = 0
	finally Critical(PreviousCritical)
	if !Complete
		UIASW_ArmTerminationRetry()
	return Complete
}

UIASW_QueueProcessCleanupDebt(ProcessHandle, ArmRetry := true) {
	if !ProcessHandle
		return false
	PreviousCritical := Critical("On")
	try {
		for ExistingHandle in UIASWState.process_cleanup_debt {
			if ExistingHandle = ProcessHandle
				return false
		}
		UIASWState.process_cleanup_debt.Push(ProcessHandle)
	} finally Critical(PreviousCritical)
	if ArmRetry
		UIASW_ArmTerminationRetry()
	return true
}

UIASW_RemoveProcessCleanupDebt(ProcessHandle) {
	PreviousCritical := Critical("On")
	try {
		for Index, ExistingHandle in UIASWState.process_cleanup_debt {
			if ExistingHandle = ProcessHandle {
				UIASWState.process_cleanup_debt.RemoveAt(Index)
				return true
			}
		}
		return false
	} finally Critical(PreviousCritical)
}

UIASW_DrainProcessCleanupDebt() {
	PreviousCritical := Critical("On")
	try {
		if UIASWState.process_cleanup_debt.Length = 0
			return true
		if UIASWState.process_cleanup_draining
			return false
		UIASWState.process_cleanup_draining := true
		Pending := UIASWState.process_cleanup_debt.Clone()
	} finally Critical(PreviousCritical)
	try {
		for ProcessHandle in Pending {
			if UIASW_CloseProcessHandle(ProcessHandle)
				UIASW_RemoveProcessCleanupDebt(ProcessHandle)
		}
	} finally {
		PreviousCritical := Critical("On")
		try UIASWState.process_cleanup_draining := false
		finally Critical(PreviousCritical)
	}
	PreviousCritical := Critical("On")
	try Complete := UIASWState.process_cleanup_debt.Length = 0
	finally Critical(PreviousCritical)
	if !Complete
		UIASW_ArmTerminationRetry()
	return Complete
}

UIASW_ReleaseProcessHandle(ProcessHandle) {
	if !ProcessHandle
		return true
	UIASW_QueueProcessCleanupDebt(ProcessHandle, false)
	return UIASW_DrainProcessCleanupDebt()
}

UIASW_RetryTerminationDebt() {
	; This callback owns the one-shot timer receipt. Retire that receipt before
	; either debt class attempts cleanup so another refusal can arm the next tick.
	PreviousCritical := Critical("On")
	try UIASWState.cleanup_retry_armed := false
	finally Critical(PreviousCritical)
	TerminationReleased := UIASW_DrainTerminationDebt()
	ProcessHandlesReleased := UIASW_DrainProcessCleanupDebt()
	return TerminationReleased && ProcessHandlesReleased
}

UIASW_CloseProcessHandle(ProcessHandle) {
	if !ProcessHandle
		return true
	if IsObject(UIASWState.close_process_fn) {
		try return UIASWState.close_process_fn.Call(ProcessHandle) == true
		catch as Err {
			try LoggerError("Layout",
				"UIA worker process-handle close threw: {1}.", Err.Message)
			return false
		}
	}
	try return UIAW_CloseProcessHandle(ProcessHandle) == true
	catch as Err {
		try LoggerError("Layout",
			"UIA worker process-handle close threw: {1}.", Err.Message)
		return false
	}
}

UIASW_OpenWorkerProcess(WorkerHwnd, ExpectedRootPid) {
	PreviousCritical := Critical("On")
	try HasCleanupDebt := UIASWState.process_cleanup_debt.Length != 0
	finally Critical(PreviousCritical)
	if HasCleanupDebt
		return 0
	if IsObject(UIASWState.open_process_fn)
		return UIASWState.open_process_fn.Call(WorkerHwnd, ExpectedRootPid)
	return UIAW_OpenVerifiedWorkerProcess(WorkerHwnd, ExpectedRootPid,
		UIASW_ReleaseProcessHandle)
}

UIASW_TerminateProcessHandle(ProcessHandle) {
	if IsObject(UIASWState.terminate_process_fn)
		return UIASWState.terminate_process_fn.Call(ProcessHandle)
	return UIAW_TerminateProcessHandle(ProcessHandle)
}

UIASW_TerminateWorker(Handle, ProcessHandle := 0) {
	; Publish the exact ShellRunner owner before invoking any native or adapter
	; termination path. Callers also publish this inside their state-retirement
	; transaction so no message can observe an empty ownership gap beforehand.
	CleanupClaimed := false
	if IsObject(Handle) {
		UIASW_QueueTerminationDebt(Handle, false)
		PreviousCritical := Critical("On")
		try {
			if UIASWState.cleanup_draining
				return false
			UIASWState.cleanup_draining := true
			CleanupClaimed := true
		} finally Critical(PreviousCritical)
	}
	ProcessHandleReleased := true
	TerminationAccepted := false
	try {
		if ProcessHandle {
			; Windows specifies TerminateProcess against another process as asynchronous:
			; it initiates termination and returns immediately. The retained kernel HANDLE
			; identifies the exact child even if its numeric PID has already been recycled.
			try TerminationAccepted :=
				UIASW_TerminateProcessHandle(ProcessHandle)
			ProcessHandleReleased := UIASW_ReleaseProcessHandle(ProcessHandle)
			if TerminationAccepted {
				if IsObject(Handle) && HasMethod(Handle, "detach")
					try Handle.detach()
			} else if IsObject(Handle) {
				; If native child termination is denied, the ShellRunner tree owner
				; remains the fallback for the launched root and its descendants.
				TerminationAccepted := UIASW_TerminateHandle(Handle)
			}
		} else if IsObject(Handle) {
			TerminationAccepted := UIASW_TerminateHandle(Handle)
		}
		if TerminationAccepted && IsObject(Handle)
			UIASW_RemoveTerminationDebt(Handle)
	} finally {
		if CleanupClaimed {
			PreviousCritical := Critical("On")
			try UIASWState.cleanup_draining := false
			finally Critical(PreviousCritical)
		}
	}
	if !TerminationAccepted || !ProcessHandleReleased
		UIASW_ArmTerminationRetry()
	return TerminationAccepted && ProcessHandleReleased
}

UIASW_WorkerEntryPath() {
	SplitPath(A_LineFile, , &ModuleDir)
	return ModuleDir . "\uia_selection_worker_entry.ahk"
}

UIASW_Start() {
	global UIASW_START_DEADLINE_MS, UIASW_START_BACKOFF_MS
	if A_IsSuspended
		return false
	; A compiled worker reuses the driver's executable and holds its window title
	; while it starts; a reload successor would close it instead of the driver
	; (reload-worker-identity, see KLPF_ReloadKeepsWorkersOut).
	if ReloadTerminalHandoffActive()
		return false
	UIASW_EnsureHandlers()
	; A replacement must not coexist with a worker whose termination request was
	; refused. Retry the exact retained handle before considering new admission.
	if (!UIASW_DrainTerminationDebt()
			|| !UIASW_DrainProcessCleanupDebt())
		return false
	PreviousCritical := Critical("On")
	try {
		; Admission and its reservation form one RAM transaction. Constructors,
		; process startup and callbacks below remain interruptible.
		if A_IsSuspended || ReloadTerminalHandoffActive()
			return false
		if IsObject(UIASWState.handle)
			return true
		if UIASWState.starting_generation
			return false
		if UIASWState.start_failure_tick {
			if !TickExpired64(UIASWState.start_failure_tick, UIASW_StartBackoffMs())
				return false
			UIASWState.start_failure_tick := 0
		}
		WorkerGeneration := ++UIASWState.worker_generation
		UIASWState.starting_generation := WorkerGeneration
		UIASWState.start_diagnostic := "ready message not received"
	} finally Critical(PreviousCritical)

	Handle := 0
	ConstructionFailure := 0
	try {
		Executable := A_IsCompiled ? A_ScriptFullPath : A_AhkPath
		Args := A_IsCompiled
			? ["/force", "--uia-selection-worker", A_ScriptHwnd, WorkerGeneration]
			: ["/force", "/ErrorStdOut", UIASW_WorkerEntryPath(), "--uia-selection-worker", A_ScriptHwnd, WorkerGeneration]
		Done := UIASW_OnWorkerExit.Bind(WorkerGeneration)
		Spawn := IsObject(UIASWState.spawn_fn) ? UIASWState.spawn_fn : ShellRunner_Spawn
		Handle := Spawn.Call(Executable, Args, Done)
	} catch as Err {
		ConstructionFailure := Err
	}
	if IsObject(ConstructionFailure) || !IsObject(Handle) {
		PreviousCritical := Critical("On")
		try {
			; A late refusal belongs only to its still-current reservation.
			if UIASWState.starting_generation == WorkerGeneration
					&& UIASWState.worker_generation == WorkerGeneration {
				UIASWState.starting_generation := 0
				UIASW_NoteStartFailure()
			}
		} finally Critical(PreviousCritical)
		if IsObject(ConstructionFailure) {
			try LoggerError("Layout", "Could not create the UIA probe worker: {1}", ConstructionFailure.Message)
		} else {
			try LoggerError("Layout", "Could not create the UIA probe worker handle.")
		}
		return false
	}

	Published := false
	ArmFailure := 0
	PreviousCritical := Critical("On")
	try {
		if UIASWState.starting_generation == WorkerGeneration
				&& UIASWState.worker_generation == WorkerGeneration {
			UIASWState.starting_generation := 0
			if !A_IsSuspended && !ReloadTerminalHandoffActive() {
				; Publish before start(): completion may be synchronous. The
				; native timer admission cannot race a stop or a newer owner.
				UIASWState.handle := Handle
				UIASWState.worker_hwnd := 0
				UIASWState.worker_process_handle := 0
				StartDeadlineFn := UIASW_OnStartDeadline.Bind(WorkerGeneration)
				UIASWState.start_deadline_fn := StartDeadlineFn
				try {
					SetTimer(StartDeadlineFn, -UIASW_START_DEADLINE_MS)
					Published := true
				} catch as Err {
					UIASW_QueueTerminationDebt(Handle, false)
					UIASWState.start_deadline_fn := 0
					UIASWState.handle := 0
					UIASW_NoteStartFailure()
					UIASWState.worker_generation += 1
					ArmFailure := Err
				}
			}
		}
	} finally Critical(PreviousCritical)
	if !Published {
		; Stop may have admitted a replacement while this constructor yielded.
		; Retire only the late capability; never publish it over that successor.
		UIASW_TerminateWorker(Handle)
		if IsObject(ArmFailure)
			try LoggerError("Layout", "Could not arm the UIA probe worker startup deadline: {1}", ArmFailure.Message)
		return false
	}
	try Started := Handle.start()
	catch as Err {
		try LoggerError("Layout", "Could not start the UIA probe worker: {1}", Err.Message)
		UIASW_OnWorkerExit(WorkerGeneration, 1, "", "")
		return false
	}
	; A synchronous completion already retired this generation.
	if (UIASWState.worker_generation != WorkerGeneration || !IsObject(UIASWState.handle))
		return false
	if !Started {
		UIASW_OnWorkerExit(WorkerGeneration, 1, "", "")
		return false
	}
	return true
}

; Records one failed start: the backoff origin and the consecutive count that
; doubles it. Callers hold Critical or own the state transition.
UIASW_NoteStartFailure() {
	UIASWState.start_failure_tick := A_TickCount
	UIASWState.start_failures += 1
}

; The backoff after the latest failed start: UIASW_START_BACKOFF_MS, doubled for
; each further consecutive failure, at most UIASW_START_BACKOFF_MAX_MS.
; @returns {Integer} Milliseconds.
UIASW_StartBackoffMs() {
	global UIASW_START_BACKOFF_MS, UIASW_START_BACKOFF_MAX_MS
	Doublings := Max(0, Min(UIASWState.start_failures - 1, 16))
	return Min(UIASW_START_BACKOFF_MS * (2 ** Doublings), UIASW_START_BACKOFF_MAX_MS)
}

; Whether a failed start is still backed off. Cheap: no native call.
UIASW_StartBackedOff() {
	return UIASWState.start_failure_tick != 0
		&& !TickExpired64(UIASWState.start_failure_tick, UIASW_StartBackoffMs())
}

/**
 * Starts the worker only when its process start cannot hold the keyboard hook:
 * outside a startup backoff, with the system's memory load under
 * UIASW_SPAWN_MAX_MEMORY_LOAD_PCT and, when RequireIdle, after
 * UIASW_SPAWN_IDLE_MS of physical idle time. The start is timed as the
 * UIA.WorkerSpawn segment. A caller refused here skips its probe; nothing falls
 * back to a UIA call on this thread.
 * @param {Boolean} RequireIdle True for the unattended poll; a request the
 *   person just made ({url}, inline completion) passes false.
 * @returns {Boolean} True when a worker is ready or its start was admitted.
 */
UIASW_StartWhenQuiet(RequireIdle := true) {
	global UIASW_SPAWN_MAX_MEMORY_LOAD_PCT, UIASW_SPAWN_IDLE_MS
	if IsObject(UIASWState.handle)
		return true
	if A_IsSuspended || UIASWState.starting_generation || UIASW_StartBackedOff()
		return false
	if RequireIdle {
		IdleFn := UIASWState.idle_ms_fn
		IdleMs := IsObject(IdleFn) ? IdleFn.Call() : A_TimeIdlePhysical
		if (IdleMs < UIASW_SPAWN_IDLE_MS)
			return false
	}
	LoadFn := UIASWState.memory_load_fn
	LoadPct := IsObject(LoadFn) ? LoadFn.Call() : SystemMemoryStatus().load_pct
	if (LoadPct >= UIASW_SPAWN_MAX_MEMORY_LOAD_PCT) {
		if !UIASWState.spawn_deferral_logged {
			UIASWState.spawn_deferral_logged := true
			try LoggerInfo("Layout", "UIA probe worker start deferred: system memory is {1}% in use (limit {2}%); selection, browser-address and inline-completion probes are skipped until it falls.",
				LoadPct, UIASW_SPAWN_MAX_MEMORY_LOAD_PCT)
		}
		return false
	}
	if UIASWState.spawn_deferral_logged {
		UIASWState.spawn_deferral_logged := false
		try LoggerInfo("Layout", "UIA probe worker start resumed: system memory is {1}% in use.", LoadPct)
	}
	HpSpawn := HotPath_Now()
	try return UIASW_Start()
	finally HotPath_LogIfSlow("UIA.WorkerSpawn", HpSpawn, "")
}

; The warm start after ready and after a resume: no idle wait, the memory gate
; and the start backoff still apply. A refused warm start is retried by the poll.
UIASW_WarmStart() {
	return UIASW_StartWhenQuiet(false)
}

UIASW_OnWorkerReady(WorkerHwnd, WorkerGeneration, Msg, ReceiverHwnd) {
	PreviousCritical := A_IsCritical
	Critical("On")
	if (ReceiverHwnd != A_ScriptHwnd || WorkerGeneration != UIASWState.worker_generation
		|| !IsObject(UIASWState.handle) || !WorkerHwnd) {
		if (WorkerGeneration = UIASWState.worker_generation)
			UIASWState.start_diagnostic := "ready message rejected by receiver/generation/owner validation"
		Critical(PreviousCritical ? PreviousCritical : "Off")
		return 0
	}
	; A duplicate ready handshake is harmless, but must not replace/leak the
	; retained kernel handle. A different HWND in the same generation is rejected.
	if UIASWState.worker_hwnd {
		Accepted := UIASWState.worker_hwnd = WorkerHwnd
		Critical(PreviousCritical ? PreviousCritical : "Off")
		return Accepted ? 1 : 0
	}
	RootPid := 0
	if IsObject(UIASWState.handle) && HasMethod(UIASWState.handle, "processId")
		try RootPid := UIASWState.handle.processId()
	ProcessHandle := UIASW_OpenWorkerProcess(WorkerHwnd, RootPid)
	if !ProcessHandle {
		UIASWState.start_diagnostic := "ready message received but the child process handle could not be opened"
		Critical(PreviousCritical ? PreviousCritical : "Off")
		return 0
	}
	UIASWState.worker_hwnd := WorkerHwnd
	UIASWState.worker_process_handle := ProcessHandle
	StartDeadlineFn := UIASWState.start_deadline_fn
	UIASWState.start_deadline_fn := 0
	UIASWState.start_failure_tick := 0
	UIASWState.start_failures := 0
	UIASWState.start_diagnostic := "ready accepted"
	Critical(PreviousCritical ? PreviousCritical : "Off")
	if IsObject(StartDeadlineFn)
		try SetTimer(StartDeadlineFn, 0)
	; A new worker knows no subscription.
	_UIASW_PostFollow()
	return 1
}

UIASW_OnStartDeadline(WorkerGeneration) {
	global UIASW_START_DEADLINE_MS
	PreviousCritical := A_IsCritical
	Critical("On")
	if (WorkerGeneration != UIASWState.worker_generation
		|| !IsObject(UIASWState.handle) || UIASWState.worker_hwnd) {
		Critical(PreviousCritical ? PreviousCritical : "Off")
		return false
	}
	Handle := UIASWState.handle
	ProcessHandle := UIASWState.worker_process_handle
	UIASW_QueueTerminationDebt(Handle, false)
	UIASWState.handle := 0
	UIASWState.worker_hwnd := 0
	UIASWState.worker_process_handle := 0
	UIASWState.start_deadline_fn := 0
	UIASW_NoteStartFailure()
	UIASWState.worker_generation += 1
	Critical(PreviousCritical ? PreviousCritical : "Off")
	UIASW_TerminateWorker(Handle, ProcessHandle)
	try LoggerWarn("Layout", "UIA probe worker did not become ready within {1} ms; startup is backed off for {2} ms ({3}).", UIASW_START_DEADLINE_MS, UIASW_StartBackoffMs(), UIASWState.start_diagnostic)
	return true
}

_UIASW_Request(Context, OnTerminal, RequestCode, DeadlineMs := 0) {
	global UIASW_DEADLINE_MS
	if A_IsSuspended || !(Context is Map) || !IsObject(OnTerminal)
		return false
	if !(RequestCode is Integer) || RequestCode <= 0
		return false
	for Field in ["Hwnd", "Control", "InputEpoch", "ProcName"] {
		if !Context.Has(Field)
			return false
	}
	PreviousCritical := A_IsCritical
	Critical("On")
	if !UIASW_IsReady() || IsObject(UIASWState.pending) {
		Critical(PreviousCritical ? PreviousCritical : "Off")
		return false
	}
	RequestGeneration := ++UIASWState.request_generation
	WorkerGeneration := UIASWState.worker_generation
	DeadlineFn := UIASW_OnDeadline.Bind(RequestGeneration, WorkerGeneration)
	UIASWState.pending := Map(
		"request_generation", RequestGeneration,
		"worker_generation", WorkerGeneration,
		"context", Context,
		"on_terminal", OnTerminal,
		"deadline_fn", DeadlineFn
	)
	; A caret probe keeps the fixed owner budget. Only the browser-address
	; request (UIASW_RequestUrl) names its own bound: it walks a whole window and
	; nothing waits on it, but its worker is still killed when the bound passes.
	try {
		if (DeadlineMs > 0)
			SetTimer(DeadlineFn, -DeadlineMs)
		else
			SetTimer(DeadlineFn, -UIASW_DEADLINE_MS)
	} catch as Err {
		Critical(PreviousCritical ? PreviousCritical : "Off")
		UIASW_Complete(RequestGeneration, WorkerGeneration, "failed",
			Map("Error", Err.Message), true)
		return false
	}
	Post := IsObject(UIASWState.post_fn) ? UIASWState.post_fn : UIASW_PostRequest
	try Posted := Post.Call(UIASWState.worker_hwnd, RequestGeneration, RequestCode)
	catch as Err {
		Critical(PreviousCritical ? PreviousCritical : "Off")
		UIASW_Complete(RequestGeneration, WorkerGeneration, "failed",
			Map("Error", Err.Message), true)
		return false
	}
	Critical(PreviousCritical ? PreviousCritical : "Off")
	if !Posted {
		UIASW_Complete(RequestGeneration, WorkerGeneration, "failed",
			Map("Error", "PostMessage rejected the worker request."), true)
		return false
	}
	return true
}

UIASW_Request(Context, OnTerminal) {
	global UIASW_MAX_TEXT_CHARS
	return _UIASW_Request(Context, OnTerminal, UIASW_MAX_TEXT_CHARS)
}

UIASW_RequestPassword(Context, OnTerminal) {
	global UIASW_PASSWORD_REQUEST_CODE
	return _UIASW_Request(Context, OnTerminal, UIASW_PASSWORD_REQUEST_CODE)
}

; The caret bounds of the focused field. Context may name the caret source
; that last answered for its process ("CaretHint"), which the worker asks first.
UIASW_RequestBounds(Context, OnTerminal) {
	Hint := (Context is Map) ? Context.Get("CaretHint", "") : ""
	return _UIASW_Request(Context, OnTerminal, UIASW_BoundsRequestCode(Hint))
}

; The address of the foreground browser window (a hotstring template's {url}).
; Walking a browser window takes longer than a caret probe, so the caller gives
; what remains of its own deadline; the worker is stopped past it.
; @param {Integer} DeadlineMs The bound of this request.
UIASW_RequestUrl(Context, OnTerminal, DeadlineMs) {
	global UIASW_URL_REQUEST_CODE
	return _UIASW_Request(Context, OnTerminal, UIASW_URL_REQUEST_CODE, DeadlineMs)
}

; Whether the focused field holds a selection, else the text at its caret, for an
; explicit action whose caller has excluded password fields.
; @param {Integer} Limit Characters wanted on each side of the caret.
; @param {Integer} DeadlineMs The bound of this request.
UIASW_RequestCaretText(Context, OnTerminal, Limit, DeadlineMs) {
	global UIASW_CARET_TEXT_REQUEST_BASE
	return _UIASW_Request(Context, OnTerminal, UIASW_CARET_TEXT_REQUEST_BASE + Limit, DeadlineMs)
}

; Reads the worker's caret text payload.
; @param {String} Payload
; @returns {Map|Integer} Map("selected", Boolean, and without a selection "before",
;   "after", "cut_before", "cut_after"), or 0 when it is not one.
UIASW_ParseCaretText(Payload) {
	if (Payload == "selected")
		return Map("selected", true)
	if !RegExMatch(Payload, "^caret\n([01])\n([01])\n(\d+)\n", &Head)
		return 0
	Text := SubStr(Payload, Head.Len + 1)
	Before := Integer(Head[3])
	if (Before > StrLen(Text))
		return 0
	return Map("selected", false, "before", SubStr(Text, 1, Before), "after", SubStr(Text, Before + 1),
		"cut_before", Head[1] == "1", "cut_after", Head[2] == "1")
}

/**
 * Follows the caret: each time the system announces that it moved, the worker
 * sends its rectangle, at most once per IntervalMs. The subscription outlives a
 * worker: one that replaces it is subscribed when it is ready. It starts none.
 * @param {Func} OnPush - Receives a Map { Hwnd, Control, Text }, on the driver's
 *   thread; Text is a bounds payload, "" when the field has no caret.
 * @param {Integer} IntervalMs - [tooltip] caret_follow_min_interval_ms.
 */
UIASW_FollowCaret(OnPush, IntervalMs) {
	if !HasMethod(OnPush, "Call")
		throw TypeError("A caret subscription needs a consumer.")
	if !(IntervalMs is Integer) || IntervalMs <= 0
		throw ValueError("A caret subscription needs a positive interval.", -1, IntervalMs)
	UIASWState.follow_fn := OnPush
	UIASWState.follow_interval_ms := IntervalMs
	UIASWState.follow_generation += 1
	_UIASW_PostFollow()
}

; Ends the caret subscription; a push already under way is refused.
UIASW_UnfollowCaret() {
	if !IsObject(UIASWState.follow_fn)
		return false
	UIASWState.follow_fn := 0
	UIASWState.follow_generation += 1
	_UIASW_PostFollow()
	return true
}

; Tells the ready worker the current subscription. A refused post is reported:
; the tooltip then keeps the idle-time probes it uses without a feed.
_UIASW_PostFollow() {
	if !UIASW_IsReady() || !UIASWState.follow_generation
		return false
	Post := IsObject(UIASWState.follow_post_fn) ? UIASWState.follow_post_fn : UIAW_PostFollow
	Posted := Post.Call(UIASWState.worker_hwnd, UIASWState.follow_generation,
		IsObject(UIASWState.follow_fn) ? UIASWState.follow_interval_ms : 0)
	if !Posted
		try LoggerWarn("Layout", "The UIA probe worker did not take the caret subscription.")
	return !!Posted
}

/**
 * Names the caret feed that is live now, for a cached caret to carry: while the
 * name is the same, no event since means the caret did not move.
 * @returns {String} "" when nothing feeds the caret.
 */
UIASW_CaretFeed() {
	if !IsObject(UIASWState.follow_fn) || !UIASW_IsReady()
		return ""
	return UIASWState.worker_generation . ":" . UIASWState.follow_generation
}

; Reads one pushed caret and hands it to its consumer.
; @returns {Integer} 1 when it was taken, 0 when it is malformed or not current.
_UIASW_OnCaretPush(WorkerHwnd, Payload) {
	global UIASW_FOLLOW_PROTOCOL_VERSION
	Consumer := UIASWState.follow_fn
	if A_IsSuspended || !IsObject(Consumer) || !UIASW_IsReady()
			|| WorkerHwnd != UIASWState.worker_hwnd
		return 0
	Parts := StrSplit(Payload, "`n", , 5)
	if (Parts.Length != 5)
		return 0
	loop 4 {
		if !RegExMatch(Parts[A_Index], "^-?\d{1,19}$")
			return 0
	}
	if (Integer(Parts[1]) != UIASW_FOLLOW_PROTOCOL_VERSION
			|| Integer(Parts[2]) != UIASWState.follow_generation)
		return 0
	try Consumer.Call(Map("Hwnd", Integer(Parts[3]), "Control", Integer(Parts[4]),
		"Text", Parts[5]))
	catch as Err {
		try LoggerError("Layout", "The caret follower failed: {1}.", Err.Message)
		return 0
	}
	return 1
}

; Whether a probe can be requested now: a ready worker with no pending request.
UIASW_IsIdle() {
	return UIASW_IsReady() && !IsObject(UIASWState.pending)
}

UIASW_PostRequest(WorkerHwnd, RequestGeneration, MaxTextChars) {
	return UIAW_PostRequest(WorkerHwnd, RequestGeneration, MaxTextChars)
}

UIASW_OnDeadline(RequestGeneration, WorkerGeneration) {
	UIASW_Complete(RequestGeneration, WorkerGeneration, "timeout", Map(), true)
}

UIASW_Complete(RequestGeneration, WorkerGeneration, Status, Result, StopWorker := false) {
	PreviousCritical := A_IsCritical
	Critical("On")
	if !IsObject(UIASWState.pending)
		|| UIASWState.pending["request_generation"] != RequestGeneration
		|| UIASWState.pending["worker_generation"] != WorkerGeneration {
		Critical(PreviousCritical ? PreviousCritical : "Off")
		return false
	}
	Pending := UIASWState.pending
	UIASWState.pending := 0
	Handle := 0
	ProcessHandle := 0
	if StopWorker && UIASWState.worker_generation = WorkerGeneration {
		Handle := UIASWState.handle
		ProcessHandle := UIASWState.worker_process_handle
		UIASW_QueueTerminationDebt(Handle, false)
		UIASWState.handle := 0
		UIASWState.worker_hwnd := 0
		UIASWState.worker_process_handle := 0
		; Invalidate a late ready/exit/result from the retired process.
		UIASWState.worker_generation += 1
	}
	Critical(PreviousCritical ? PreviousCritical : "Off")

	try SetTimer(Pending["deadline_fn"], 0)
	if IsObject(Handle)
		UIASW_TerminateWorker(Handle, ProcessHandle)
	try Pending["on_terminal"].Call(Status, Pending["context"], Result)
	catch as Err
		try LoggerError("Layout", "UIA probe terminal callback failed ({1}): {2}", Status, Err.Message)
	return true
}

UIASW_Stop(Status := "canceled") {
	PreviousCritical := A_IsCritical
	Critical("On")
	Pending := UIASWState.pending
	Handle := UIASWState.handle
	ProcessHandle := UIASWState.worker_process_handle
	StartDeadlineFn := UIASWState.start_deadline_fn
	HadBackoff := UIASWState.start_failure_tick != 0
	HadConstruction := UIASWState.starting_generation != 0
	HadDebt := UIASWState.cleanup_debt.Length != 0
		|| UIASWState.process_cleanup_debt.Length != 0
	if !IsObject(Pending) && !IsObject(Handle) && !IsObject(StartDeadlineFn)
			&& !HadBackoff && !HadDebt && !HadConstruction {
		Critical(PreviousCritical ? PreviousCritical : "Off")
		return false
	}
	UIASW_QueueTerminationDebt(Handle, false)
	UIASWState.starting_generation := 0
	UIASWState.pending := 0
	UIASWState.handle := 0
	UIASWState.worker_hwnd := 0
	UIASWState.worker_process_handle := 0
	UIASWState.start_deadline_fn := 0
	UIASWState.start_failure_tick := 0
	UIASWState.start_failures := 0
	UIASWState.worker_generation += 1
	Critical(PreviousCritical ? PreviousCritical : "Off")

	if IsObject(StartDeadlineFn)
		try SetTimer(StartDeadlineFn, 0)
	TerminationAccepted := true
	if IsObject(Handle)
		TerminationAccepted := UIASW_TerminateWorker(Handle, ProcessHandle)
	if IsObject(Pending) {
		try SetTimer(Pending["deadline_fn"], 0)
		try Pending["on_terminal"].Call(Status, Pending["context"], Map())
		catch as Err
			try LoggerError("Layout", "UIA probe stop callback failed ({1}): {2}", Status, Err.Message)
	}
	TerminationDebtReleased := UIASW_DrainTerminationDebt()
	ProcessDebtReleased := UIASW_DrainProcessCleanupDebt()
	HadOwnership := IsObject(Pending) || IsObject(Handle)
		|| IsObject(StartDeadlineFn) || HadBackoff || HadDebt || HadConstruction
	return HadOwnership && TerminationAccepted
		&& TerminationDebtReleased && ProcessDebtReleased
}

UIASW_OnWorkerExit(WorkerGeneration, ExitCode, Stdout, Stderr) {
	PreviousCritical := A_IsCritical
	Critical("On")
	if (WorkerGeneration != UIASWState.worker_generation) {
		Critical(PreviousCritical ? PreviousCritical : "Off")
		return
	}
	RequestGeneration := IsObject(UIASWState.pending)
		? UIASWState.pending["request_generation"] : 0
	StartDeadlineFn := UIASWState.start_deadline_fn
	ProcessHandle := UIASWState.worker_process_handle
	; Retire admission before any terminal callback can retry. Cleanup below
	; owns only these captured resources and must never erase a successor.
	UIASWState.starting_generation := 0
	UIASWState.handle := 0
	UIASWState.worker_hwnd := 0
	UIASWState.worker_process_handle := 0
	UIASWState.start_deadline_fn := 0
	UIASW_NoteStartFailure()
	WorkerDetail := Trim(Stdout . " " . Stderr)
	UIASWState.start_diagnostic := WorkerDetail != ""
		? "worker exited: " . SubStr(WorkerDetail, 1, 400)
		: "worker exited without a diagnostic"
	UIASWState.worker_generation += 1
	Critical(PreviousCritical ? PreviousCritical : "Off")
	if IsObject(StartDeadlineFn)
		try SetTimer(StartDeadlineFn, 0)
	UIASW_ReleaseProcessHandle(ProcessHandle)
	if RequestGeneration {
		UIASW_Complete(RequestGeneration, WorkerGeneration, "failed",
			Map("Error", "Worker exited before publishing a result."), false)
	}
	try LoggerWarn("Layout", "UIA probe worker exited unexpectedly (exit={1}).", ExitCode)
}

UIASW_OnCopyData(WorkerHwnd, CopyDataPtr, Msg, ReceiverHwnd) {
	global UIASW_MAX_RESULT_BYTES, UIASW_READY_MAX_BYTES
	global UIASW_CARET_PUSH_TAG, UIASW_CARET_PUSH_MAX_BYTES
	if (ReceiverHwnd != A_ScriptHwnd || !CopyDataPtr)
		return 0
	CopyTag := NumGet(CopyDataPtr, 0, "UPtr")
	ByteCount := NumGet(CopyDataPtr, A_PtrSize, "UInt")
	DataOffset := (A_PtrSize = 8) ? 16 : 8
	DataPtr := NumGet(CopyDataPtr, DataOffset, "Ptr")
	if (ByteCount < 2 || !DataPtr)
		return 0
	if !CopyTag {
		if ByteCount > UIASW_READY_MAX_BYTES
			return 0
		try WorkerGeneration := Integer(
			StrGet(DataPtr, (ByteCount // 2) - 1, "UTF-16"))
		catch
			return 0
		return UIASW_OnWorkerReady(WorkerHwnd, WorkerGeneration,
			Msg, ReceiverHwnd)
	}
	if (CopyTag = UIASW_CARET_PUSH_TAG) {
		if ByteCount > UIASW_CARET_PUSH_MAX_BYTES
			return 0
		try Pushed := StrGet(DataPtr, (ByteCount // 2) - 1, "UTF-16")
		catch
			return 0
		return _UIASW_OnCaretPush(WorkerHwnd, Pushed)
	}
	if ByteCount > UIASW_MAX_RESULT_BYTES
		return 0
	PreviousCritical := A_IsCritical
	Critical("On")
	if !IsObject(UIASWState.pending) || WorkerHwnd != UIASWState.worker_hwnd {
		Critical(PreviousCritical ? PreviousCritical : "Off")
		return 0
	}
	WorkerGeneration := UIASWState.pending["worker_generation"]
	Critical(PreviousCritical ? PreviousCritical : "Off")
	try Payload := StrGet(DataPtr, (ByteCount // 2) - 1, "UTF-16")
	catch
		return 0
	Result := UIASW_ParsePayload(Payload)
	if !(Result is Map)
		return 0
	return UIASW_Complete(CopyTag, WorkerGeneration,
		Result["Status"], Result, false) ? 1 : 0
}

UIASW_ParsePayload(Payload) {
	static Allowed := Map("ok", 1, "empty", 1, "no_text_pattern", 1, "no_url", 1, "denied", 1,
		"stale", 1, "failed", 1)
	First := InStr(Payload, "`n")
	Second := First ? InStr(Payload, "`n", , First + 1) : 0
	Third := Second ? InStr(Payload, "`n", , Second + 1) : 0
	if !First || !Second || !Third
		return 0
	try {
		Status := SubStr(Payload, 1, First - 1)
		Hwnd := Integer(SubStr(Payload, First + 1, Second - First - 1))
		Control := Integer(SubStr(Payload, Second + 1, Third - Second - 1))
	} catch {
		return 0
	}
	if !Allowed.Has(Status)
		return 0
	return Map(
		"Status", Status,
		"Hwnd", Hwnd,
		"Control", Control,
		"Text", SubStr(Payload, Third + 1)
	)
}

UIASW_ContextMatches(Expected, Observed, Live) {
	if !(Expected is Map) || !(Observed is Map) || !(Live is Map)
		return false
	for Field in ["Hwnd", "Control"] {
		if !Expected.Has(Field) || !Observed.Has(Field) || !Live.Has(Field)
			return false
		if !Expected[Field] || Expected[Field] != Observed[Field]
			|| Expected[Field] != Live[Field]
			return false
	}
	return Expected.Has("InputEpoch") && Live.Has("InputEpoch")
		&& Expected["InputEpoch"] = Live["InputEpoch"]
}

; Consumes a short-lived selection capability only when its window, control,
; physical-input generation, and age still match the live caret context.
UIASW_ConsumeSelectionSnapshot(Snapshot, LiveHwnd, LiveControl, LiveInputEpoch,
		ElapsedMs, MaxAgeMs) {
	if !IsObject(Snapshot)
		return ""
	if !(Snapshot.HasOwnProp("Text") and Snapshot.HasOwnProp("Hwnd")
			and Snapshot.HasOwnProp("Control")
			and Snapshot.HasOwnProp("InputEpoch")
			and Snapshot.HasOwnProp("CapturedAt")
			and Snapshot.HasOwnProp("Consumed"))
		return ""
	if !(Snapshot.Text is String) || Snapshot.Text == ""
		return ""
	if Snapshot.Consumed || Snapshot.Hwnd != LiveHwnd
			|| Snapshot.Control != LiveControl
			|| Snapshot.InputEpoch != LiveInputEpoch
			|| ElapsedMs > MaxAgeMs
		return ""
	Snapshot.Consumed := true
	return Snapshot.Text
}
