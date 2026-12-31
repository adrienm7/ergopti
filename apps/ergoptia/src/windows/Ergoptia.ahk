; Last modified on 2026-04-23 at 00:00 (UTC+2)
#Requires Autohotkey v2.0+
#Include %A_LineFile%\..\_generated\config_keys.ahk
; The version resource of the compiled exe (its identity, copyright and
; version) is the generated _generated/exe_version_info.ahk, included right
; after core/lifecycle/engine/bundle.ahk: without it the exe carries only the
; runtime's defaults.
#SingleInstance Force ; Ensure that only one instance of the script can run at once
; No process starts with a tray icon: the driver path reveals it once the custom
; icon and the safe bootstrap menu are in place, and a detached worker never does.
#NoTrayIcon

; The driver re-runs this entry (or its compiled executable) with a worker flag
; for the detached keystats-prefetch and UIA-selection workers and for the
; bundled apps (App Cloner, Encryptor). AutoHotkey
; creates a script's tray icon, main window and load-time hotkeys BEFORE its
; first statement runs, so each worker looked like a second driver: an
; "ErgoptiPlus" tray icon (the default green H in source mode), the driver's
; exact window title, which Reload and #SingleInstance search to find the
; instance they close, and every hotkey armed in a second keyboard hook.
; Before any other statement a worker therefore releases those hotkeys and takes
; a title of its own. Every predicate reads only A_Args and is hoisted.
global _DriverIsDetachedWorker := KLPF_IsWorkerInvocation() || UIASW_IsWorkerInvocation()
	|| BundledApp_IsInvocation() || KbdRegister_IsInvocation()
if _DriverIsDetachedWorker {
	Suspend(true)
	; A pure HWND reaches the hidden main window whatever DetectHiddenWindows
	; says, and ProcessExist() with no argument is this process's own PID.
	WinSetTitle("Ergoptia detached worker " . ProcessExist(), A_ScriptHwnd)
}

BootProfile_Stamp("Auto-execute entered")

; Every process of this entry is Ergoptia to Windows before it shows a window
; or a notification: without the explicit ID a notification is named after the
; interpreter, « AutoHotkey 64-bit » (platform/system/app_identity.ahk).
; core/lifecycle/engine/boot.ahk logs a refusal once the logger runs.
global _AppIdentityProcessError := ""
try AppIdentity_SetProcess(AppIdentity_Id())
catch as _AppIdentityErr
	_AppIdentityProcessError := _AppIdentityErr.Message

SetWorkingDir(A_ScriptDir) ; Set the working directory where the script is located

; The real-process startup smoke runs this exact entry point under a uniquely
; named wrapper and an isolated config tree. It exists because parsing the full
; include graph cannot detect an auto-execute read of a global whose owning
; include has not executed yet. Production launches leave the variable empty.
global _DriverStartupSmokeDir := EnvGet("ERGOPTI_STARTUP_SMOKE_DIR")

; A rollback recovery executable is a byte-for-byte copy of the last known-good
; compiled driver named ``Current.exe.<guid>.recovery.exe``. Detect it before the
; mutex and before any hook can be registered. The helper is defined in the
; updater include below and is available here because AHK hoists function
; definitions across the merged #Include graph.
global _UpdaterRecoveryShapedTarget := A_IsCompiled
	? _Updater_RecoveryTargetForExecutable(A_ScriptFullPath) : ""
global _UpdaterRecoveryDescriptor := A_IsCompiled
	? _Updater_LoadRecoveryDescriptor(A_ScriptFullPath) : 0
; A recovery-shaped filename is data, never authority. A stale artifact that no
; longer owns its tiny transaction claim exits before the mutex, Bundle_Init or
; any message pump, so double-clicking it cannot downgrade a healthy driver.
if (_UpdaterRecoveryShapedTarget != ""
	and !(_UpdaterRecoveryDescriptor is Map))
	ExitApp(0)
if (_UpdaterRecoveryDescriptor is Map)
	try A_TrayMenu.Delete()
global _UpdaterRecoveryPublishTarget := (_UpdaterRecoveryDescriptor is Map)
	? _UpdaterRecoveryDescriptor["Target"] : ""
global _UpdaterRecoveryPublishStage := (_UpdaterRecoveryDescriptor is Map)
	? _UpdaterRecoveryDescriptor["Stage"] : ""
global _UpdaterRecoveryClaimPath := (_UpdaterRecoveryDescriptor is Map)
	? _UpdaterRecoveryDescriptor["Claim"] : ""
global _UpdaterRecoveryCleanupPath := ""
if A_IsCompiled {
	try _UpdaterRecoveryCleanupPath := _Updater_RecoveryCleanupPathForCurrent(
		A_ScriptFullPath, EnvGet("ERGOPTI_UPDATER_RECOVERY_CLEANUP"))
	; The value is single-use inheritance from the recovery process. Clear the
	; parent copy before any later child is spawned.
	try EnvSet("ERGOPTI_UPDATER_RECOVERY_CLEANUP", "")
}
global _UpdaterRecoveryPublishAttemptCount := 0
global _UpdaterRecoveryCleanupAttemptCount := 0
global _UpdaterRecoveryHandoffPending := false
global _UpdaterRecoveryExitInvocation := false
global _UpdaterRecoverySuspendPrepared := false
global _UpdaterInheritedBootReadyName := ""
if A_IsCompiled {
	try _UpdaterInheritedBootReadyName := _Updater_ValidateBootReadyEventName(
		EnvGet("ERGOPTI_UPDATER_BOOT_READY"))
	try EnvSet("ERGOPTI_UPDATER_BOOT_READY", "")
}
global _UpdaterInheritedSwapFailurePath := ""
global _UpdaterInheritedSwapFailure := ""
if A_IsCompiled {
	try {
		_UpdaterInheritedSwapFailurePath := EnvGet(
			"ERGOPTI_UPDATER_SWAP_TERMINAL")
		_UpdaterInheritedSwapFailure := _Updater_LoadSwapFailureTerminal(
			_UpdaterInheritedSwapFailurePath)
		if (_UpdaterInheritedSwapFailure == "")
			_UpdaterInheritedSwapFailurePath := ""
	}
	try EnvSet("ERGOPTI_UPDATER_SWAP_TERMINAL", "")
}
; The launch tick of the reload this process completes (core/timing/engine/reload_timing.ahk),
; taken before any child can inherit it; judged once the boot completes.
; A driver started beside the one it replaces: it prepares, then asks for the keys.
; First of all, before any hotkey is created.
global _ReloadIsPrepared := ReloadHandover_TakeInherited()
global _ReloadInheritedLaunchTick := ""
try _ReloadInheritedLaunchTick := ReloadTimingTakeInherited()
global _ReloadSuccessorStartTick := A_TickCount

; --- Single-owner gate: establish exclusivity BEFORE any hook/log/message pump ---
; #SingleInstance Force only replaces the previous instance at the END of THIS
; script's load (~875-1460 ms parse), and terminating a hung/dialog-blocked old
; instance is best-effort — so during a rapid double-launch two processes can
; briefly co-own the keyboard hook and the log (observed in the field: interleaved
; duplicate log lines for minutes, and a boot killed mid-registration with hotkeys
; already armed). Acquire a named session-local mutex here — the first auto-execute
; statement, before the Bundle_Init RunWait step pumps messages — and, when a
; previous instance still owns it, WAIT a bounded time for it to exit before we
; register anything. #SingleInstance finds a previous instance by its path, so a
; renamed or relocated copy finds none: that launch asks the owner to quit itself
; (core/lifecycle/engine/reload/second_launch.ahk). Only WAIT_OBJECT_0 and WAIT_ABANDONED establish ownership;
; contention and every ambiguous native failure terminate before bootstrap. An
; acquired handle is intentionally never closed: the OS releases the mutex when
; this process exits, so a successor's wait unblocks the instant we die.
;
; EXEMPT: detached keystats-prefetch and UIA-selection workers. The driver
; deliberately re-runs this entry with /force and a worker flag; those workers
; register no hook and no log owner, and hide their tray icon first thing,
; so it is not what this gate exists to prevent. But the gate is the FIRST
; auto-execute statement while the worker's own gate sits ~300 lines below, so
; every worker spawned while the driver is alive blocked the full wait on the
; live driver's mutex, timed out and ExitApp(0)'d before reaching its main —
; the projection could never publish. _DriverIsDetachedWorker, resolved at the
; top of this file, is the single definition of a worker invocation.
#Include _generated/second_launch.ahk
#Include platform/system/second_launch.ahk
#Include core/lifecycle/engine/reload/second_launch.ahk
#Include core/lifecycle/engine/reload/single_instance_gate.ahk
#Include core/lifecycle/engine/reload/take_over.ahk
#Include core/lifecycle/engine/reload/prepared_files.ahk
#Include core/lifecycle/engine/reload/handover.ahk
#Include core/lifecycle/engine/legacy_exe_rename.ahk
global DRIVER_MUTEX_NAME := "Local\ErgoptiaDriver"
; The former driver's mutex is held too, after this one (the same order in every
; instance, so two never deadlock): a stale ErgoptiPlus.exe of a release up to
; 1.1.x yields to this driver instead of hooking the keyboard beside it.
global DRIVER_MUTEX_NAMES := [DRIVER_MUTEX_NAME, LEGACY_DRIVER_MUTEX_NAME]
; A rollback recovery copy never replaces a driver that runs: it waits this long.
global DRIVER_MUTEX_WAIT_MS := 3000
; Any other launch waits for the running copy's controlled exit, as on macOS and
; Linux. A reload successor only waits: asking the instance that started it to quit
; would end both. It gets here once that instance accepted its exit and closed its
; window, so nobody else serves the keys any more, and leaving would leave no driver.
global DRIVER_TAKEOVER_WAIT_MS := RegistryEarlyGet("ui", "user_quit_deadline_ms")
	+ RegistryEarlyGet("ui", "quit_handshake_margin_ms")
global _DriverOnlyWaits := _ReloadInheritedLaunchTick != "" || _UpdaterRecoveryDescriptor is Map
global _DriverAfterReload := _ReloadInheritedLaunchTick != ""
global _DriverMutexHandle := 0
global _DriverMutexDecision := DRIVER_MUTEX_EXEMPT
; A copy that ran under the former name started this one and still holds the
; mutex until it exits (core/lifecycle/engine/legacy_exe_rename.ahk).
global _LegacyRenameRetirePath := ""
global _LegacyRenameOutcome := ""
if (A_IsCompiled && !_DriverIsDetachedWorker && _DriverStartupSmokeDir == "")
	_LegacyRenameRetirePath := LegacyRename_TakeInheritedRetire(&_LegacyRenameOutcome)
if !(_DriverIsDetachedWorker || _DriverStartupSmokeDir != "")
	ReloadTakeOver_Own(_DriverTakeSingleOwnership)
if _ReloadIsPrepared
	ReloadTakeOver_Prepare(ReloadHandover_Ask)
else
	ReloadTakeOver("boot")
; Becomes the only driver, or ends this process.
_DriverTakeSingleOwnership() {
	global _DriverMutexHandle, _DriverMutexDecision
	_DriverMutexError := 0
	_SecondLaunchReason := ""
	for _DriverMutexName in DRIVER_MUTEX_NAMES {
		_DriverMutexWait := 0xFFFFFFFF
		_DriverMutexHandle := DllCall("CreateMutexW", "Ptr", 0, "Int", 0, "Str", _DriverMutexName, "Ptr")
		if !_DriverMutexHandle
			_DriverMutexError := DllCall("kernel32\GetLastError", "UInt")
		else {
			; Take ownership, waiting (bounded) for any previous owner to release it.
			_DriverMutexWait := DllCall("WaitForSingleObject", "Ptr", _DriverMutexHandle,
				"UInt", _DriverOnlyWaits && !_DriverAfterReload ? DRIVER_MUTEX_WAIT_MS : 0, "UInt")
			if (_DriverMutexWait == SECOND_LAUNCH_STILL_OWNED && !_DriverOnlyWaits) {
				; AutoHotkey armed the static hotkeys at load. Without this, this copy
				; would swallow their keys for the whole wait, beside the live owner.
				Suspend(true)
				_SecondLaunchResult := SecondLaunch_TakeOver(
					SecondLaunch_Ports(_DriverMutexHandle), DRIVER_TAKEOVER_WAIT_MS)
				_DriverMutexWait := _SecondLaunchResult["wait"]
				_SecondLaunchReason := _SecondLaunchResult["reason"]
				if (_SecondLaunchReason == "")
					Suspend(false)
			} else if (_DriverMutexWait == SECOND_LAUNCH_STILL_OWNED && _DriverAfterReload) {
				; The same release: the previous instance no longer answers its keys. A
				; prepared driver serves them by now, or holds its hotkeys itself.
				Holds := !A_IsSuspended && !ReloadTakeOver_HasOnlyKeys() && !_ReloadIsPrepared
				if Holds
					Suspend(true)
				_SecondLaunchResult := SecondLaunch_AwaitExit(
					SecondLaunch_Ports(_DriverMutexHandle), DRIVER_TAKEOVER_WAIT_MS)
				_DriverMutexWait := _SecondLaunchResult["wait"]
				_SecondLaunchReason := _SecondLaunchResult["reason"]
				if (_SecondLaunchReason == "" && Holds)
					Suspend(false)
			}
			if DriverMutex_WaitFailed(_DriverMutexWait)
				_DriverMutexError := DllCall("kernel32\GetLastError", "UInt")
		}
		_DriverMutexDecision := DriverMutex_Decide(
			_DriverMutexHandle, _DriverMutexWait)
		if (_DriverMutexDecision != DRIVER_MUTEX_ACQUIRED) {
			; WAIT_TIMEOUT yields to an owner that did not leave. A null handle, WAIT_FAILED, or an
			; unknown native state exits as a startup failure. Neither path may reach a
			; hook: continuing without proven ownership is exactly what lets a rapid
			; multi-launch put N keyboard owners on one machine.
			; Written directly to disk, NOT through the logger. This runs as the
			; second statement of the script: LoggerInit has not run, so
			; LOGGER_LOG_PATH is empty and the logger's severity flags are unset —
			; LoggerWarn would raise UnsetError, the bare `try` would swallow it, and
			; the line would vanish. Then ExitApp fires immediately, so even a queued
			; line would never be flushed. That is why multi-instance contention has
			; been invisible to three audits: the one event that proves it happened
			; was unwritable by construction.
			;
			; Calling LoggerInit() here instead would be worse. It runs the
			; retention purge, which DELETES files in the logs folder the LIVE
			; owner is writing to — a yielding instance must leave that folder to
			; its owner on its way out.
			;
			; LoggerAppendBootstrapLine writes to bootstrap.log in the default logs
			; folder, which needs nothing but %LOCALAPPDATA%: it is reachable before
			; any path resolution and never collides with the live owner's dated
			; log files.
			try {
				_MutexOutcome := (_DriverMutexDecision = DRIVER_MUTEX_YIELD)
					? SecondLaunch_YieldLine(_DriverMutexName == LEGACY_DRIVER_MUTEX_NAME,
						_DriverOnlyWaits && !_DriverAfterReload ? DRIVER_MUTEX_WAIT_MS : DRIVER_TAKEOVER_WAIT_MS)
					: SecondLaunch_LockFailureLine(_DriverMutexWait, _DriverMutexError)
				_MutexSeverity := (_DriverMutexDecision = DRIVER_MUTEX_YIELD)
					? "WARNING" : "ERROR"
				LoggerAppendBootstrapLine(_MutexSeverity, "ErgoptiPlus", _MutexOutcome)
			}
			; Never a silent end. An update and its recovery are watched by the swap
			; worker that started them, which reports their end: a dialog here would only
			; hold it. The instance a reload came from watches nothing any more.
			if ((!_DriverOnlyWaits || _DriverAfterReload) && _UpdaterInheritedBootReadyName == "") {
				Suspend(true)
				; After a reload no driver is left: another try is one click away.
				if SecondLaunch_ShowRefusal(_DriverMutexDecision = DRIVER_MUTEX_YIELD
						? _SecondLaunchReason : SecondLaunchText.REASON_LOCK_FAILED, _DriverAfterReload)
					SecondLaunch_Relaunch()
			}
			ExitApp(_DriverMutexDecision = DRIVER_MUTEX_YIELD ? 0 : 1)
		}
	}
}

; The mutex exemption above lets a smoke boot beside a resident driver, so this
; decision runs before anything can register a hook. Suspended, the boot's hotkeys
; never reach the hook, and every other input path honors the pause.
global _DriverSmokeInputQuarantined := false
if (_DriverStartupSmokeDir != "" && !_DriverIsDetachedWorker) {
	_DriverSmokeInputDecision := DriverSmokeInput_Decide(
		EnvGet("ERGOPTI_STARTUP_SMOKE_LIVE_INPUT") == "1", EnvGet("CI") == "true",
		DriverMutex_ResidentLives(DRIVER_MUTEX_NAME) || DriverMutex_ResidentLives(LEGACY_DRIVER_MUTEX_NAME))
	if (_DriverSmokeInputDecision == DRIVER_SMOKE_INPUT_REFUSE)
		PLC_ExitProcessNow(1, "startup-smoke: live input refused, a resident driver owns this session.")
	if (_DriverSmokeInputDecision == DRIVER_SMOKE_INPUT_QUARANTINE) {
		_DriverSmokeInputQuarantined := true
		Suspend(true)
	}
	StartupSmokeArmDeadline()
}

BootProfile_Stamp("Single-owner gate completed")

; Single source of truth for the driver's baseline (non-boosted) process
; priority class. Every restore site outside a transient boost — LLM_Menu_Init's
; defensive reset, LLM_Deps_Fail, LLM_Deps_Cancel —
; MUST reference this constant instead of a hardcoded "Normal" literal. Before
; this fix those sites restored to the OS default "Normal", silently
; undoing the AboveNormal boot boost below the first time any of them ran
; (driver-baseline-priority-reverted-to-normal).
global DRIVER_BASELINE_PRIORITY_CLASS := "AboveNormal"

; Raise this process above the default OS scheduling class. The keyboard hook
; and hotstring engine are latency-sensitive on every keystroke; at Normal
; priority, Windows can leave them waiting behind other processes that are
; saturating the CPU (a busy IDE/build/watch process, a background scan, …),
; which surfaces as multi-second "Slow OnChar"/"Slow HSE.FeedChar" HotPath
; warnings even though this driver's own per-keystroke work is sub-millisecond.
; AboveNormal (not High) keeps this driver ahead of ordinary background work
; without contending with genuinely real-time OS/driver threads (hotpath-priority-starvation).
; A detached worker owns no hook and does background work: it keeps the default
; class so a long projection never competes with the foreground.
if !_DriverIsDetachedWorker
	try ProcessSetPriority(DRIVER_BASELINE_PRIORITY_CLASS)

; Globals referenced by ``#HotIf`` expressions across the driver. They MUST
; be assigned before any code that pumps the message loop runs — otherwise
; AHK throws "global variable has not been assigned a value" the first time
; a keystroke during early init causes a #HotIf expression to be evaluated.
;
; ``Bundle_Init()`` below shells out to PowerShell via ``RunWait`` (see
; ``core/lifecycle/engine/bundle.ahk``), and RunWait pumps messages. Any key pressed during the
; ~250ms unzip would otherwise trigger #HotIf evaluation on hotkeys like
; ``#HotIf CapsWordEnabled`` or ``#HotIf LayerEnabled`` while those globals
; are still unset — assigning them here keeps the very first message pump
; well-formed.
global CapsWordEnabled := False
; Capture genuine hardware intent before any parse-time callback can run.
global _HardwareCapsLockOn := KS_CapsLockToggleState()
global LayerEnabled := False
global TapHold := Map("keys", Map())
; Read in FIRST position by a parse-time #HotIf (keyboard/engine/keys/altgr.ahk), which
; can be evaluated during Bundle_Init's message-pumping RunWait — long before
; hotstrings/engine/matcher/engine.ahk's include position. Seed it here so that #HotIf
; short-circuits to false instead of throwing; HotstringEngineInit() resolves the
; real value (auto-probe + TOML override) later in boot.
global _ALTGR_KANA_FIXUP := False
; The game chat controller, read by the number row's parse-time #HotIf
; (NumberRowEffectiveMode -> GameChatMode_InGameMode): 0 until GameChatMode_Init.
global _GCM := 0
; Personal hotkeys become callable before layout registration finishes. Their
; callbacks may emit text while the auto-execute thread is still pumping, so the
; registry read by _EmitReachedScreen must already exist. The entries are global
; names because the owning InputHooks are initialised later in separate modules.
global _EMIT_SUPPRESSING_HOOKS := [
	"_SpaceHoldInputHook", "_MagicKeyEditorInputHook"
]
; The global error net must distinguish a recoverable callback fault from an
; init fault. Before this reaches "ready", continuing would leave a resident
; half-driver with a subset of hooks/menu state registered.
global _DriverBootPhase := "starting"
; Registry for runtime-registered personal shortcuts (personal_shortcuts.ahk).
; Stores ordered names + per-name descriptions so the tray menu can render them.
global _PersonalShortcutsRegistry := Map("__Order", [])
; Single source of truth for this process's PID. A_Pid is NOT an AHK v2 built-in
; (reading it throws UnsetError), so every log line and temp-file stem must use
; this global. Assigned in the pre-pump block so it exists before the first
; LoggerStart and before any parse-time-armed callback or deferred worker reads it.
global DriverPid := DllCall("GetCurrentProcessId", "UInt")
#Include menu/engine/manifest_reader.ahk
#Include settings/engine/preferences/feature_io.ahk



; ==================================================================
; ===== Global error net — armed BEFORE the first message pump =====
; ==================================================================
; Without this, any uncaught error pops an AHK dialog mid-keystroke and can leave
; modifiers stuck down. We log and continue so one bad callback never locks the
; keyboard. The handler must return true to consider the error "handled".
; It MUST be armed here, above Bundle_Init(): that call shells out through RunWait,
; which PUMPS MESSAGES, so a key pressed during the extraction can evaluate a
; parse-time #HotIf and throw with no net at all. error_net.ahk has no dependency
; that prevents loading it this early — its Logger calls are try-wrapped and function
; definitions are hoisted across the whole #Include graph before auto-execute runs.
#Include diagnostics/engine/reports/error_net.ahk
if _DriverIsDetachedWorker
	OnError(DetachedWorkerErrorHandler)
else
	OnError(ErgoptiGlobalErrorHandler)

; In compiled mode the .exe ships an embedded zip of every runtime asset
; (hotstrings TOMLs, locales, icons, common tree, vendor DLLs). The bundle
; bootstrapper extracts it next to the .exe on first launch so the rest of
; the driver can keep reading from _StaticDir without caring whether it runs
; from source or from a compiled binary. In dev mode Bundle_Init() is a no-op.
#Include core/lifecycle/engine/bundle.ahk
#Include _generated/exe_version_info.ahk
Bundle_Init()
; First of the retroactive boot stamps (core/logger/engine/boot_profiler.ahk). Everything from
; here to BootProfile_Begin() used to be one opaque "script parse + load: ~N ms"
; number, so a slow start could be attributed to "pre-boot" and no further. A
; stamp only records a tick — the logger does not exist yet — and BootProfile_Begin
; replays them all once it does.
BootProfile_Stamp("Bundle extracted")

; Compute _StaticDir and _VendorDir early so i18n.ahk and any module-level
; t() calls that run during #Include processing can resolve locale file paths.
; _AppDir is the folder that holds windows/ and common/ side by side: in
; compiled mode its repository-relative path under the extracted bundle dir in
; LocalAppData (resolved by Bundle_Init above, the bundle mirrors the repository
; layout), in dev mode the parent of the script folder. _StaticDir is the folder
; that holds the whole application, and _VendorDir is the vendor/ sibling of the
; entry script in dev mode and of the bundle in compiled mode.
; _ImgDir is the site's image folder (the manifest's site_img id), which holds
; the tray logos, the language flags and the app icons: the bundle keeps its
; repository-relative path under _BundleDir, a source run finds it from the
; checkout root.
#Include _generated/repo_paths.ahk
if A_IsCompiled {
		SplitPath(_BundleDir . "\" . StrReplace(RepoPaths.Ids["ergoptia.shared"], "/", "\"), , &_AppDir)
		_VendorDir := _BundleDir . "\vendor"
		_ImgDir := _BundleDir . "\" . StrReplace(RepoPaths.Ids["site_img"], "/", "\")
		SplitPath(_BundleDir . "\" . StrReplace(RepoPaths.Ids["ergoptia"], "/", "\"), , &_StaticDir)
} else {
		SplitPath(A_ScriptDir, , &_AppDir)    ; parent of windows/
		_VendorDir := A_ScriptDir . "\vendor"
		_ImgDir := RepoPaths.Abs("site_img", A_ScriptDir)
		SplitPath(RepoPaths.Abs("ergoptia", A_ScriptDir), , &_StaticDir)
}
global _AppDir
global _StaticDir
global _VendorDir
global _ImgDir
; Sub-roots derived from _AppDir — declared here so every #Include below can use them.
global _SharedDir := _AppDir . "\common"
global _DriverDir := _AppDir . "\windows"
; Extension packs sit beside common. Resolved once here because two read sites
; had independently derived the pre-reorg path and both failed silently behind
; a DirExist() guard.
global _ExtensionsDir := _AppDir . "\extensions"

; #Warn directives apply to the whole compilation unit in AHK v2 — they
; cannot be scoped to a single #Include. VarUnset and LocalSameAsGlobal are
; disabled globally because UIA.ahk (third-party) triggers both intentionally.
#Warn All
#Warn VarUnset, Off
#Warn LocalSameAsGlobal, Off

; Its own screen reader flag is off: it would set the session's flag before the
; previous driver puts it back (A11ySystem_AnnounceUiaUse).
global IUIAutomationActivateScreenReader := 0
#Include *i vendor/UIA.ahk ; UIA v2 library — third-party, kept verbatim in vendor/ (source: https://github.com/Descolada/UIA-v2)
BootProfile_Stamp("UIA include initialised")
; *i = no error if the file isn't found. UIA is used by WrapTextIfSelected
; (a Shift/AltGr shortcut that wraps the selection with the typed symbol) and by
; TakeNote to tell the Windows 11 Notepad tabs apart. If you want to trim boot
; time / memory, you can delete ``vendor\UIA.ahk``: WrapTextIfSelected falls
; back to a plain SendNewResult via ``isSet(UIA)`` at the call site (see
; layouts/engine/layout.ahk), and TakeNote binds a note to a whole Notepad window.
; AHK v2 resolves #Include at parse time, so there is no true runtime lazy-load.

; The global error net itself is armed far above, before Bundle_Init()'s
; message-pumping RunWait — see the "Global error net" block there.
#Include settings/engine/preferences/personal_features.ahk
#Include menu/engine/helpers.ahk

; #Hotstring EndChars -()[]{}:;'"/\,.?!`n`s`t   ; Adds the no breaking spaces as hotstrings triggers
A_MenuMaskKey := "vkff" ; Change the masking key to the void key
A_MaxHotkeysPerInterval := 150 ; Reduce messages saying too many hotkeys pressed in the interval

; AHK silently DROPS new pseudo-threads (hotkey callbacks, tray-menu items,
; OnMessage handlers, SetTimer callbacks) once #MaxThreads concurrent
; threads are already active. The default ceiling of 10 is easy to hit
; with the keystats's ~6 background timers + mouse/keyboard hooks. The
; menu-dispatcher bypass in menu/engine/dispatcher.ahk also relies on a free
; slot for its retry SetTimer, so the headroom matters even more there.
; A directive: AutoHotkey v2 has no variable for it, and « A_MaxThreads := 64 » left
; the ceiling at 10 until 2026-12-26.
#MaxThreads 64

SetKeyDelay(0) ; No delay between key presses
SendMode("Event") ; Mode of the calls that do not name a primitive: Send, Click and MouseMove. The gestures hold
; buttons with Click, and SendInput would remove the mouse hook around them. Nothing of the hotstring layer
; depends on it: an expansion is one SendInput at TEXT_SENDER_SEND_LEVEL, and its output is final, so it
; completes no other hotstring (hotstring-output-is-final). The layout types with SendEvent by name.

; Logger pulled in first so every other infra/module can call it during init.
; ``LoggerInit()`` is invoked after the configuration file is parsed so the
; minimum log level can be honoured from the very first INFO/START line.
; Application folder, logs folder and log file names, generated from
; common/core/fs/data/paths/app_dirs.toml; functions too, read by the logger.
#Include _generated/app_dirs.ahk
; What « Export the logs (zip) » archives and its privacy rules, generated from
; common/core/logger/data/log_export.toml; a function, read at click time.
#Include _generated/log_export_data.ahk
; The Ergoptia root and its purpose folders, and the one-time move of the folders
; of the builds before the single folder name (run by core/lifecycle/engine/boot.ahk).
#Include core/fs/engine/app_folders.ahk
#Include settings/engine/migration/legacy_folder_migration.ahk
#Include core/logger/engine/tick_count.ahk
#Include core/logger/engine/wall_clock.ahk
#Include core/logger/engine/logger.ahk
#Include core/logger/engine/boot_profiler.ahk
#Include diagnostics/engine/field_run/startup_smoke.ahk
#Include diagnostics/engine/reports/snapshot.ahk
#Include diagnostics/engine/reports/issue_link.ahk
#Include diagnostics/engine/reports/redact.ahk
#Include diagnostics/engine/reports/issue_report.ahk
#Include diagnostics/engine/reports/error_policy.ahk
#Include diagnostics/engine/reports/error_report.ahk
#Include metrics/engine/perf/hotpath_profiler.ahk
#Include core/logger/engine/perf_budget.ahk
#Include settings/engine/registry.ahk
#Include core/lifecycle/engine/app_state.ahk
BootProfile_Stamp("Diagnostics and core state initialised")

; The chord notation the HotkeyRegistrar adapter parses with, loaded before the
; adapters block that consumes it
#Include keyboard/engine/layers/chord.ahk

; Port adapters — thin OS wrappers that isolate every DllCall, Send*, and
; WinGet* from the domain modules. Loaded before any infra/ or module/ file
; that references adapter functions (e.g. NI_GetSsidHash in keystats_network).
#Include core/crypto/crypto.ahk
#Include clipboard/adapters/clipboard.ahk
#Include clipboard/adapters/picture.ahk
#Include clipboard/adapters/picture_codec.ahk
#Include core/events/timer_scheduler.ahk
#Include core/fs/adapters/file_system.ahk
if !ReloadTakeOver_IsDone() {
	FSWriteGate.Fn := ReloadTakeOver_BeforeWrite
	ReloadTakeOver_Own(() => FSWriteGate.Fn := 0)
}
; Crash-safe multi-file config transitions bind strict Windows-only filesystem
; operations at this integration boundary; the portable core remains OS-free.
#Include settings/engine/migration/transition.ahk
#Include settings/engine/migration/transition_runtime.ahk
#Include platform/focus/window_info.ahk
#Include core/ui/engine/caret_geometry.ahk
#Include core/process/adapters/uia_worker.ahk
#Include platform/input/hotkey_registrar.ahk
#Include platform/input/created_hotkeys.ahk
#Include ../common/shortcuts/data/star_slot.ahk
#Include keyboard/engine/star_slot.ahk
#Include platform/system/notifier.ahk
#Include platform/system/app_identity.ahk
#Include platform/system/accessibility.ahk
if IsSet(UIA)
	ReloadTakeOver_Own(A11ySystem_AnnounceUiaUse)
#Include shortcuts/engine/text_target.ahk
#Include platform/system/vision/screen_vision.ahk
#Include platform/system/vision/region_select.ahk
#Include core/ui/engine/font_scale.ahk
#Include tray/adapters/menu.ahk
#Include tray/state_tip.ahk
#Include platform/input/text_sender.ahk
#Include ../common/core/network/data/failure.ahk
#Include core/network/adapters/http_client.ahk
#Include platform/focus/secure_field_detector.ahk
#Include core/fs/adapters/storage.ahk
#Include core/process/adapters/lifecycle.ahk
#Include platform/input/key_state.ahk
#Include platform/input/keyboard_hook_guard.ahk
#Include layouts/adapters/keyboard_layout_switch.ahk
#Include apps/adapters/launcher.ahk
#Include core/network/adapters/info.ahk
#Include core/network/adapters/wifi_probe.ahk
#Include platform/input/keyboard_hook.ahk
#Include ai/adapters/nav_event_owner.ahk
#Include ai/adapters/automation.ahk
#Include shortcuts/adapters/mouse_control.ahk
#Include platform/focus/window_manager.ahk
#Include platform/system/control.ahk
#Include core/ui/adapters/graphics_renderer.ahk
#Include tray/adapters/notify_icon.ahk
#Include core/ui/adapters/tooltip_renderer.ahk
#Include core/process/adapters/shell_runner.ahk
#Include core/process/adapters/vendor_program.ahk
#Include ../common/shortcuts/data/actions/brightness.ahk
#Include shortcuts/adapters/screen_brightness.ahk
#Include diagnostics/adapters/crash_report_worker.ahk
#Include hotstrings/engine/expander/uia_selection_worker.ahk
BootProfile_Stamp("Adapters initialised")
SFD_ConfigureUiaWorker(
	UIASW_RequestPassword, UIASW_Start, UIASW_ContextMatches)

; Compiled workers reuse this executable. Exit into the minimal worker loop as
; soon as its UIA/window dependencies exist, before loading keystats/WebView
; modules or running any normal-driver initialiser.
if UIASW_IsWorkerInvocation()
	UIASW_WorkerMain()

; INI helpers extracted to their own lib so the test runner can ``#Include``
; them without bootstrapping the rest of the driver.
#Include core/text/engine/toml/helpers.ahk
; Shared timing registry reader (TimingsLoadShared / TimingsGet). Needs
; ParseTomlFile (above); consumed by the reassign-at-boot loaders below.
#Include core/timing/engine/config.ahk
#Include core/timing/engine/reload_timing.ahk
#Include layouts/engine/registry/ergopti.ahk
#Include layouts/engine/accented_shortcuts.ahk
#Include layouts/engine/shortcut_layout.ahk

; Active-app cache must come before hotstring_engine.ahk because both
; ``HotstringHandler`` and ``MicrosoftApps``.
#Include core/ui/engine/window_utils.ahk
#Include core/network/engine/external_url_policy.ahk
#Include core/text/engine/utils.ahk
#Include hotstrings/engine/text_case.ahk
#Include keyboard/engine/wrap_pair.ahk
#Include shortcuts/engine/open_target.ahk
#Include settings/engine/send_input_parameter.ahk
#Include core/ui/ui/spotlight/init.ahk
#Include keyboard/engine/layers/nav_layer_helpers.ahk
#Include keyboard/engine/capsword_state.ahk

; Core hotstring engine (send primitives, hotstring builders, text helpers)
; and TOML reader helpers (UnescapeTomlString, LoadHotstringsSection,
; FoldAsciiLower) extracted into dedicated submodules so the main file
; stays focused on ErgoptiPlus-specific logic.
#Include hotstrings/engine/matcher/engine.ahk
; The AltGr family HotstringEngineInit decides at boot and that then follows
; the foreground window's layout (AltGrFamilyStartFollowing, below).
#Include keyboard/engine/keys/altgr_family.ahk
#Include hotstrings/engine/matcher/engine_main.ahk
#Include hotstrings/engine/matcher/buffer_effects.ahk
#Include hotstrings/engine/matcher/live_toggle.ahk
#Include hotstrings/engine/matcher/count_policy.ahk
#Include hotstrings/engine/matcher/collisions.ahk
; The programmable-hotstring owner's state must exist before the first tray
; render counts its rules and before a startup failure runs the shutdown
; preflight that invalidates it. Its globals initialise at this include
; position; hotstrings/hotstrings.ahk's later #Include of it is then a no-op.
#Include hotstrings/engine/dynamic/user_code.ahk
; The hotstring output templates (engine, providers, executor): the loader
; below admits a template entry with them, and the matcher runs it.
#Include hotstrings/engine/template/expansion.ahk
; Generated terminator catalogue (single source of truth — shared with macOS via
; common/core/text/data/domain/Terminators.spec.js). Both the tray and config-window delimiter
; menus render this catalogue so the word-terminator list never drifts between
; drivers. Included before the menus and before HSE_Terminators is instantiated.
#Include _generated/terminators.ahk
#Include core/text/engine/toml/loader.ahk
#Include hotstrings/engine/catalogue/extension_packs.ahk
#Include core/text/engine/toml/config_loader.ahk
BootProfile_Stamp("Hotstring and TOML state initialised")
; The config.toml schema migration the boot runs before any reader or writer.
#Include settings/engine/migration/migrate.ahk
; manifest_reader.ahk + feature_io.ahk are loaded at the top of the file so
; Features / feature-IO functions are available before any #HotIf expression is
; evaluated. Re-listing them here would cause AHK to complain about the same
; script being included twice.
#Include onboarding/engine/first_boot.ahk
#Include ../common/settings/data/outdated.ahk
#Include tap_hold/engine/loader.ahk
#Include tap_hold/engine/writer.ahk
; Tap-hold timing constants must load HERE, before core/lifecycle/engine/boot.ahk calls
; TapHoldsLoadTimings(): AHK v2 executes a file's top-level `global X := sentinel`
; assignments at its #Include position, so if constants.ahk loaded at its natural
; spot (inside keyboard/adapters/remap.ahk, far below boot.ahk) the sentinel 0s would
; re-clobber the registry values boot.ahk just loaded. #Include dedupes by path,
; so the later include via keyboard/adapters/remap.ahk is a no-op (mirrors the
; DYN_HOTSTRINGS_DEFAULT_DELAY early-layer precedent).
#Include keyboard/engine/keys/constants.ahk
#Include core/lifecycle/engine/master_gates.ahk
#Include menu/engine/manifest_descriptions.ahk
#Include menu/engine/dispatcher.ahk
#Include platform/input/hook_dispatcher.ahk
#Include menu/engine/manifest.ahk
#Include menu/engine/manifest_menu.ahk
#Include ai/engine/defaults.ahk
#Include updater/updater.ahk
#Include core/lifecycle/engine/shutdown/uninstall.ahk
#Include onboarding/engine/start_at_login.ahk
#Include onboarding/engine/pending_window.ahk
#Include onboarding/engine/import_request.ahk
#Include onboarding/engine/widgets_request.ahk
#Include hotstrings/engine/import_detection.ahk
#Include updater/ui/changelog/init.ahk
#Include diagnostics/ui/healthcheck/init.ahk
#Include diagnostics/engine/field_run/input_probe.ahk
#Include core/lifecycle/engine/driver_control.ahk
#Include diagnostics/ui/error_dialog.ahk
#Include diagnostics/ui/report_shortcut.ahk
#Include updater/ui/update_check.ahk
#Include diagnostics/engine/reports/crash_reporter.ahk
#Include core/text/engine/json.ahk
; After the reading preferences (updater/ui/changelog/init.ahk) and the JSON reader,
; before the boot calls TrayMenuFont_Init. It includes tray/adapters/menu_style.ahk.
#Include tray/adapters/menu_font.ahk
#Include settings/engine/program_parameter.ahk
#Include core/process/adapters/program_providers.ahk
#Include shortcuts/engine/program_actions.ahk
#Include shortcuts/engine/user_actions.ahk
#Include keyboard/engine/layers/sticky_modifiers.ahk
; i18n layer — must come after toml_loader.ahk (TOML_BatchWrite), logger.ahk, and json.ahk.
; locale.ahk (string loading + t()) precedes i18n.ahk (locale management), which calls into it.
#Include core/i18n/engine/locale.ahk
#Include _generated/gesture_emit_actions.ahk
#Include _generated/terminal_chords.ahk
#Include gestures/engine/terminal_chords.ahk
#Include _generated/action_catalogue.ahk
#Include _generated/locale_table.ahk
#Include core/i18n/engine/i18n.ahk
#Include onboarding/ui/init.ahk
BootProfile_Stamp("Manifest, updater and locale state initialised")
#Include hotstrings/engine/catalogue/config.ahk
#Include hotstrings/ui/hotstrings_config_window/init.ahk
#Include hotstrings/ui/hotstring_palette.ahk
#Include hotstrings/ui/hotstring_choice.ahk
#Include clipboard/engine/history.ahk
#Include clipboard/engine/service.ahk
#Include clipboard/engine/store.ahk
#Include clipboard/engine/watcher.ahk
#Include clipboard/engine/runtime.ahk
#Include clipboard/ui/clipboard_history.ahk
#Include shortcuts/ui/sequences_editor.ahk
#Include hotstrings/ui/hotstrings_config_window/webview.ahk
#Include keyboard/engine/wrap_symbols_config.ahk
#Include _generated/window_titles.ahk
#Include core/ui/engine/native_dialogs.ahk
#Include core/ui/engine/style.ahk
#Include core/ui/ui/tooltip/init.ahk
#Include hotstrings/engine/matcher/prefix_watcher.ahk
; Self-healing hotstring cache for the bundled TOMLs. Replaces the old ~1 MB of
; committed generated_*.ahk (tokenised at boot, before the tray icon could appear)
; with a gitignored flat .tsv read at registration — the same pattern as the i18n
; locale cache. LoadHotstringsSection ensures + consults it, falling back to the
; runtime TOML parser on a cache miss. No generated CODE is kept in the repo.
#Include hotstrings/engine/catalogue/cache.ahk
#Include hotstrings/ui/personal_toml_editor.ahk
#Include hotstrings/ui/personal_toml_editor_webview.ahk
#Include hotstrings/ui/hotstring_editor_shortcut.ahk
#Include layouts/engine/registry/altgr.ahk
#Include ../common/settings/data/features/number_row_policy.ahk
#Include ../common/settings/data/features/layout_rows_policy.ahk
#Include ../common/settings/data/features/caps_word_auto_off_policy.ahk
#Include ../common/settings/data/features/pause_switch_policy.ahk
#Include layouts/engine/registry/shift_caps.ahk
#Include layouts/engine/registry/emulation_hotkeys.ahk
#Include layouts/engine/digit_row_bindings.ahk
#Include layouts/engine/emulation/number_row_send.ahk
; .keylayout reading (registry layout emulation and the Ergopti tables):
; definitions only. The hotkeys are registered by KeylayoutEmulation_Boot below
; and the Ergopti tables are read by layouts/engine/layout.ahk.
#Include layouts/engine/keylayout/parser.ahk
#Include layouts/engine/keylayout/tables.ahk
#Include layouts/engine/keylayout/emulation.ahk
#Include layouts/engine/keylayout/source_emulation.ahk
#Include layouts/engine/keylayout/registry.ahk
#Include layouts/engine/keylayout/catalogue.ahk
#Include layouts/engine/keylayout/extension.ahk
#Include apps/engine/picker.ahk
#Include settings/engine/shortcuts.ahk
#Include metrics/engine/shortcuts.ahk
#Include metrics/engine/filters.ahk
#Include metrics/ui/wpm/init.ahk
#Include widgets/ui/window.ahk
#Include core/fs/engine/sqlite3.ahk
#Include vendor/ComVar.ahk
#Include vendor/Promise.ahk
#Include vendor/WebView2.ahk
BootProfile_Stamp("WebView and metrics UI state initialised")
#Include core/ui/engine/webview/utils.ahk
; Before the boot reads its setting: this include seeds the unread value.
#Include core/lifecycle/engine/shutdown/quit_confirmation.ahk
#Include core/network/adapters/failure_host.ahk
#Include updater/ui/download_window/session.ahk
#Include updater/ui/download_window/init.ahk
#Include diagnostics/ui/console_window.ahk
#Include metrics/engine/apps/categories.ahk
#Include metrics/engine/keystats.ahk
#Include metrics/engine/journal/hotstring_log.ahk
#Include metrics/engine/walker/walker.ahk
#Include metrics/engine/capture/hook.ahk
#Include metrics/engine/system/watchers.ahk
#Include metrics/engine/capture/mouse.ahk
#Include metrics/engine/capture/sensors.ahk
#Include metrics/engine/ergonomics.ahk
#Include metrics/engine/system/window_topology.ahk
#Include metrics/engine/capture/av_state.ahk
#Include metrics/engine/system/network.ahk
#Include metrics/engine/capture/clipboard.ahk
#Include metrics/engine/privacy/roi_prune.ahk
#Include metrics/engine/privacy/trigger_roi.ahk

; The menu of the demo extension, which defines BuildExtMenu_ergopti_demo().
; The demo is the example the documentation shows: a run from the sources lists
; it, and the compiled exe carries neither its code nor its files. ONE ``..``
; only: this file lives in apps/ergoptia/src/windows/. A path that leads
; nowhere is silent under ``*i`` (tools/test/test-extensions-path-resolves.cjs).
;@Ahk2Exe-IgnoreBegin
#Include *i ..\extensions\ergopti-demo\shortcuts\menu.ahk
;@Ahk2Exe-IgnoreEnd
#Include metrics/engine/reader/reader.ahk
#Include metrics/engine/journal/prefetch.ahk
#Include metrics/engine/view/webview.ahk
#Include metrics/engine/view/ui.ahk
BootProfile_Stamp("Keystats modules initialised")

; A detached prefetch worker shares these projection modules but must never run
; the normal driver boot: no hooks, timers, tray, WebView, or config mutation.
; It publishes one staged JSON file and exits; the live instance validates the
; generation before atomically making that file visible to a dashboard.
if KLPF_IsWorkerInvocation()
		KLPF_WorkerMain()

; A bundled app (App Cloner, Encryptor, windows/apps/) reuses this executable in
; a compiled release, as the workers above do; a source run starts
; apps/bundled_app_entry.ahk instead. It never returns into the driver's boot.
#Include apps/adapters/bundled_apps_native.ahk
#Include apps/strings.ahk
#Include apps/encryptor_core.ahk
#Include apps/cloner_core.ahk
#Include apps/bundled_apps.ahk
if BundledApp_IsInvocation()
	BundledApp_Main(_SharedDir)
; The elevated keyboard layout DLL registration (layouts/ui/layout_manager/kbd_register.ahk
; in a source run) reuses this executable too, and exits from there.
#Include layouts/ui/layout_manager/kbd_register_core.ahk
if KbdRegister_IsInvocation()
	KbdRegister_Main()
ReloadTakeOver_Own(KLPF_InitializeCleanup)

; The download progress window the updater shares with the Ollama installer.
#Include ai/engine/ollama/webview.ahk
; The AI action catalogue the gestures and the picker read: ai/catalogue.ahk.
#Include ai/catalogue.ahk
; Which AI graph the next start parses, and the off variant's menu snapshot.
#Include ai/off_variant.ahk
; The AI runtime (providers, prediction, agent, IA menu): ai/graph.ahk, unless
; the boot selected the variant without it (ai/off_variant.ahk): the directory
; include then reads ai\graph.ahk from _generated\ai_off, a forwarder to
; ai/graph_off.ahk. An absent folder is skipped. The compiled exe keeps the
; full graph; its AI-off build is a second exe.
;@Ahk2Exe-IgnoreBegin
#Include *i %A_ScriptDir%\_generated\ai_off
;@Ahk2Exe-IgnoreEnd
#Include ai\graph.ahk
#Include %A_ScriptDir%
; Closes the include graph: every module's top-level initialiser has now run.
BootProfile_Stamp("Module includes initialised")

; ======================================================
; ======================================================
; ======================================================
; ================ 1/ SCRIPT MANAGEMENT ================
; ======================================================
; ======================================================
; ======================================================

; The code in this section shouldn't be modified
; All features can be changed by using the configuration file





; =============================================
; =============================================
; ======= 1.1) Variables initialization =======
; =============================================
; =============================================

#Include core/lifecycle/engine/reload/suspend_handoff.ahk
; Before boot.ahk: a developer run reads the installed build's paths.toml.
#Include core/lifecycle/engine/dev_source.ahk
#Include diagnostics/engine/field_run/field_run.ahk
#Include core/lifecycle/engine/boot.ahk
#Include core/lifecycle/engine/boot_hotkey_window.ahk
BootProfile_Stamp("Paths and shared configuration loaded")
#Include settings/engine/preferences/feature_state.ahk
; Settle parse-time personal includes before any process reveals the tray icon.
try {
		if !EnsurePersonalShortcutsFile(ScriptInformation["PersonalAhkPath"],
				_PersonalShortcutsBootAllowsReload(A_IsCompiled,
						_DriverStartupSmokeDir != "" and EnvGet("ERGOPTI_STARTUP_SMOKE_BOOTSTRAP") != "1"))
				throw Error("personal shortcuts bootstrap was not durable")
} catch as _epsErr {
		try LoggerError("ErgoptiPlus", "EnsurePersonalShortcutsFile failed: {1}.", _epsErr.Message)
		LoggerAppendBootstrapLine("ERROR", "ErgoptiPlus", "Personal shortcuts bootstrap failed: " . _epsErr.Message)
		ExitApp(1)
}
BootProfile_Stamp("Personal shortcuts file ensured")
#Include tray/bootstrap.ahk
#Include tray/adapters/startup_click.ahk
#Include tray/adapters/startup_commands.ahk

; AHK-21: atomically replace the stock AHK tray items
; (Pause/Suspend/Reload/Exit/Edit) BEFORE the blocking onboarding wizard so
; those stock actions are never live
; during first-run setup. On a normal (non-first-run) boot Onboarding_Run is
; a no-op, so this move is safe — and it closes the brief stock-menu window
; regardless of the boot path (normal OR first-run).
_InstallSafeBootstrapTray()
global _TrayStartupCommands := TrayStartupCommands(
	() => IsSet(_DriverReady) && _DriverReady, TrayStartupCommand)
global _TrayStartupClick := TrayStartupClick(
	TrayStartupClickReadyNow,
	_DriverStartupSmokeDir != "" ? (*) => 0 : 0, 0, 0, 0, 0,
	_DriverStartupSmokeDir != "" ? 0 : TrayStartupOnboarding)
; Retain context requests until the complete root exists and input is ready.
; Entering a native menu blocks auto-execute for the user's navigation interval.
if (_DriverStartupSmokeDir != "" && IsSet(_DriverStartupSmokeInspectBootstrap))
	_DriverStartupSmokeInspectBootstrap.Call()
; #NoTrayIcon keeps the icon hidden until the driver reveals it here: with the
; custom icon, the safe menu and its name, never with AutoHotkey's default icon,
; its stock items or the script's file name.
_DriverRevealTrayIcon() {
		A_IconHidden := false
}
BootProfile_Stamp("Safe tray and startup commands installed")
; Before I18nInit the active locale is the module default, French, so a normal
; boot shows its icon only once the configured locale is read (below). A first
; run never reaches I18nInit: its wizard reloads the driver. Its icon brings the
; wizard forward, so it appears now, in the language the wizard opens in.
if !FileExist(ConfigurationFile) {
		; The wizard that follows has a tray icon and waits for the user.
		ReloadTakeOver("no configuration yet")
		_InstallSafeBootstrapTray(TrayBootstrapInertLabel(ONBOARDING_FIRST_RUN_LOCALE))
		TrayRevealNamed(_Onboarding_Translate(ONBOARDING_FIRST_RUN_LOCALE, "accessibility.tray_tip"),
				_DriverRevealTrayIcon)
}
; Read-only construction precedes the wizard; the genuine migration stays below it.
ConfigSchemaPrepareSource(ConfigurationFile)
BootProfile_Stamp("Configuration schema source prepared")
if (_DriverStartupSmokeDir != "") {
		; The real onboarding WebView pumps messages while startup is incomplete.
		; Reproduce that hazard without an interactive window: the suspend watchdog
		; must remain unarmed here until the later lifecycle include initializes all
		; state consumed by marker restoration.
		_StartupSmokePumpStarted := A_TickCount
		while !TickExpired(_StartupSmokePumpStarted, 650)
				Sleep(20)
} else {
		Onboarding_Run()
}
; Blocking on a first run, a no-op otherwise — which is exactly why it needs its
; own stamp: a first-run boot and a normal boot are otherwise indistinguishable
; in the timings.
BootProfile_Stamp("Tray reset + onboarding")

; Version config.toml before anything reads it: the snapshot below,
; ApplyBootConfigToml and the boot full save all see the migrated file. A file
; this build cannot version (a newer schema, a failed migration) stays
; untouched and every write to it is refused for the session
; (settings/engine/migration/migrate.ahk, docs/adr/009-config-versioning.md).
ConfigMigrateBoot(ConfigurationFile)
; From here to readiness the boot only reads config.toml: one registry comparison
; serves those reads, and the close below compares again.
ConfigMigrateBootReadsOpen()
BootProfile_Stamp("Configuration migration checked")

global _IniCache := ParseConfigTomlFile(ConfigurationFile)
BootProfile_Stamp("Configuration TOML snapshot parsed")
; Latch the session sentinel SaveFullConfig honours when that parse could not
; READ an existing config.toml. This snapshot is taken once and never refreshed,
; yet it seeds the locale, the magic key, every category master gate, both
; shortcut tables, the gesture assignments and the WPM widget — all of which
; SaveFullConfig serialises back a few hundred ms later. By then the transient
; lock has usually cleared, so no write-time check can tell that the payload was
; derived from nothing; only latching at the instant of the failed read can.
if TOML_UnreadableFile(ConfigurationFile) {
		_ConfigBootReadFailed := true
		try LoggerError("ErgoptiPlus", "Cannot read '{1}' at boot: every setting below stays at its compiled-in default, so persistence is blocked for this session. Restart the driver once the file is readable.", ConfigurationFile)
}
ReadScriptConfig(_IniCache)
HotstringsConfigApplyMagicKey(ScriptInformation["MagicKey"])
BootProfile_Stamp("Script preferences applied")
; Language-pack category gates come from the shared hotstring index, so they are
; added before the gates are read from config.toml.
HotstringsSeedLanguageCategoryGates(CategoryEnabled)
ReadCategoryEnabled(_IniCache)
I18nInit(_IniCache)
BootProfile_Stamp("Config parsed (TOML + i18n)")

; Resolve _ALTGR_KANA_FIXUP: TOML override (ScriptInformation["AltGrIsKanaRemap"])
; wins when set; otherwise auto-detect via the reverse VK_RMENU→SC probe. Must
; run before the first hotstring fires. After boot the family follows the
; foreground window's layout without a reload (AltGrFamilyStartFollowing and
; the layout poll at the bottom of this file).
HotstringEngineInit()
; The layout the one boot registration that reads the keyboard layout is built
; for: the magic-key source scan, without the Ergopti emulation (the digit-row
; swap reads the foreground layout per press, DigitRowIsSwapped). It is the
; layout the boot probe read, so that registration and the AltGr family
; describe one layout, and the layout poll starts from it.
global _LAYOUT_REMAP_HKL := _ALTGR_LAYOUT_PROBE["hkl"]
BootProfile_Stamp("Hotstring engine initialised")

; Initialise the logger now that the ini cache is built and ScriptInformation
; reflects user overrides — LoggerInit reads [Script] LogLevel from the ini.
; It opens the log files and deletes the old ones, so it is the owner's; the lines
; written before wait in the queue.
ReloadTakeOver_Own(LoggerInit)
; Right after the logger: every later ERROR of the boot can open the error
; window, which waits for the driver to be ready before it shows
ErrorDialog_Init(_IniCache)
; The windows' font and spacing, read before any window can open
ReadingPrefs_Init(_IniCache)
QuitConfirmation_Init(_IniCache)
; The native menus take the Windows 11 corners and the system's dark mode
; before the tray is first shown, and the tray menu draws in that font too
TrayMenuStyle_Init()
TrayMenuFont_Init()
ManagedNetworkFailureWindows_Init()
ProxyOverride_Init(_IniCache)
Updater_ConfigureManagedFailurePresenter(ManagedNetworkFailureWindows_Contract(),
	_Updater_ShowManagedDownloadFailure, _Updater_RetireManagedDownloadFailure)
; An update download's progress and Cancel, in the shared download window
Updater_ConfigureDownloadProgressPresenter(UpdateDownloadProgressWindow)
bootScriptName := IsSet(A_ScriptName) ? A_ScriptName : "ErgoptiPlus"
if !IsSet(A_ScriptName) && IsSet(A_ScriptFullPath) {
		bootScriptName := A_ScriptFullPath
}
if !IsSet(A_ScriptName) {
		LoggerWarn("ErgoptiPlus", "A_ScriptName was not set during boot; using fallback name='{1}'.", bootScriptName)
}
try Updater_LoadChannel()
try Updater_LoadCheckInterval()
; Schedule the background update poller. No-op in dev / source mode, or
; when the user has chosen "never" — those checks happen inside the helper.
_DriverStartUpdateChecks() {
	try Updater_StartBackgroundChecks()
	try Updater_InitTrayNotifyHandler()
}
ReloadTakeOver_Own(_DriverStartUpdateChecks)
ReloadHandover_ReportFallback()
LoggerStart("ErgoptiPlus", "Booting ErgoptiPlus driver (pid={1}, script='{2}')…", DriverPid, bootScriptName)
; Boot phase profiling — emits one INFO line per phase so a slow start can be
; diagnosed from the log alone (see core/logger/engine/boot_profiler.ahk).
BootProfile_Begin()
HotPath_StartStatistics()
; The environment is logged FIRST, not only in the post-ready snapshot: a boot
; that dies half-way never reaches the snapshot, and then these facts are the
; only description of the machine it died on.
try LoggerInfo("ErgoptiPlus", "{1}", DiagSnapshot_EarlyLine())
catch as _EnvErr
	LoggerError("ErgoptiPlus", "Boot environment could not be described: {1}.", _EnvErr.Message)

; Eager-load the ACTIVE i18n locale now. It is otherwise lazy on the first t()
; call, which lands mid-config and buries its JSON parse inside a later, unrelated
; mark. The tray menu needs it within milliseconds anyway. Only the active locale
; is parsed here; the EN/FR fallbacks are consulted solely on a missing key,
; which a complete catalogue never has, so they load only on such a miss.
BootProfile_StageBegin("i18n")
I18nPreload()
BootProfile_StageEnd("i18n", "locale " . I18nGetLocale())
BootProfile_Mark("i18n locale preloaded")
ConfigNotifyOlderSchemaAtBoot()
ConfigBackup_TellUndone()

; Load tooltip visual constants from common/core/ui/data/tooltip/constants.toml so the
; runtime values stay in sync with the TOML single source of truth.
; Must run after _SharedDir is set (line ~51) and ParseTomlFile is available.
UiStyle_LoadSharedConst()
; A contrast theme or a text size chosen while the driver runs restyles the
; next tooltip without a restart.
UiStyle_WatchSystemAccessibility()
WebView_WatchAppearance()
; Now that UI_AI_LOADING_HEX is loaded, source the llm_prediction hotstring tint
; from it (single canonical AI loading colour) — must run after the line above
; and before the tray menu build / any HotstringsResolve.
HotstringsConfigLoadLlmPredictionColor()

; Log the probe that decided the AltGr family (HotstringEngineInit), not a
; second read of the layout: the HKL, the raw reverse-probe result (VK_RMENU →
; SC; 0 means a Kana-like remap), the AltGr key's virtual key, the resolved flag
; and what decided it ("override" for the [Script] AltGrIsKanaRemap flag).
if (_ALTGR_LAYOUT_PROBE["source"] == "unresolved") {
		LoggerError("AltGrDetect",
				"No keyboard layout could be read at boot; AltGr is handled as a standard AltGr layout until the next layout change, _ALTGR_KANA_FIXUP={1}.",
				_ALTGR_KANA_FIXUP ? "true" : "false")
} else if (_ALTGR_KANA_FIXUP and !_ALTGR_LAYOUT_PROBE["altgr_vk"]) {
		LoggerError("AltGrDetect",
				"HKL=0x{1:X}: a Kana-style AltGr is set (source={2}) but the layout gives the AltGr key no virtual key; every press or release of it the driver sends is refused.",
				_ALTGR_LAYOUT_PROBE["hkl"], _ALTGR_LAYOUT_PROBE["source"])
} else if AltGrFamilyOverrideContradictsProbe(_ALTGR_LAYOUT_PROBE) {
		; The same facts as the line below, as a warning: every AltGr feature now
		; names the key of the family the layout does not have.
		LoggerWarn("AltGrDetect",
				"HKL=0x{1:X}, VK_RMENU→SC=0x{2:X}, AltGr VK=0x{3:X}, AltGr level={4}: [script] alt_gr_is_kana_remap forces _ALTGR_KANA_FIXUP={5} against what the layout reads as; AltGr shortcuts and tap-holds name the other family's key unless the probe is wrong.",
				_ALTGR_LAYOUT_PROBE["hkl"], _ALTGR_LAYOUT_PROBE["rmenu_sc"], _ALTGR_LAYOUT_PROBE["altgr_vk"],
				_ALTGR_LAYOUT_PROBE["altgr_level"] ? "true" : "false",
				_ALTGR_KANA_FIXUP ? "true" : "false")
} else {
		LoggerInfo("AltGrDetect",
				"HKL=0x{1:X}, VK_RMENU→SC=0x{2:X}, AltGr VK=0x{3:X}, AltGr level={4}, _ALTGR_KANA_FIXUP={5} (source={6}).",
				_ALTGR_LAYOUT_PROBE["hkl"], _ALTGR_LAYOUT_PROBE["rmenu_sc"], _ALTGR_LAYOUT_PROBE["altgr_vk"],
				_ALTGR_LAYOUT_PROBE["altgr_level"] ? "true" : "false",
				_ALTGR_KANA_FIXUP ? "true" : "false", _ALTGR_LAYOUT_PROBE["source"])
}

; Under this text is the configuration of the features, especially whether or not they are enabled.
; It is advised to modify which features are enabled by using the ErgoptiPlus_Configuration.ini file.
; This configuration file will automatically be created or updated as soon as one element of the tray menu is toggled on/off.
; It can also be created manually. The content will look like this, with the different categories in brackets:
; [Layout]
; ErgoptiBase.Enabled=0
; [TapHolds]
; AltGr.Enabled=1

; It is best to modify those values by using the option in the script menu.
; The first-boot placeholders come from the shared defaults.json, the single
; source every driver writes, shows and recognises.
#Include _generated/personal_info_defaults.ahk
global PersonalInformation := PersonalInfoDefaultInfo()
global PersonalInformationLetters := PersonalInfoDefaultLetters()





; ======================================================================
; ======================================================================
; ======= 1.2) Variables update if there is a configuration file =======
; ======================================================================
; ======================================================================

; Configuration is hydrated from the user's v2 config.toml by
; ApplyConfigToml below. The legacy INI-based ReadConfiguration path
; and the v1 Features Map are gone.

; Materialise personal_info.toml from defaults if missing, so renaming or
; deleting the file simply triggers a fresh re-creation on the next launch
; (same guarantee EnsurePersonalShortcutsFile gives for personal_shortcuts.ahk).
BootProfile_StageBegin("configuration")
EnsurePersonalInfoTomlFile(ScriptInformation["PersonalInfoTomlPath"])
ReadPersonalInfoToml(ScriptInformation["PersonalInfoTomlPath"])

EnsureUserConfigsExist()
; Guard: the generated manifest must be present and loaded before we build
; the Features Map. If it is missing (e.g. after a fresh clone or when the
; codegen has not been run yet), ManifestBuildFeaturesMap returns an empty
; Map and every downstream Features["llm"]["enabled"] access throws a
; cryptic "Item has no value" error. Fail loudly here instead.
if !ManifestEnsureLoaded() {
	try LoggerError("ErgoptiPlus", "Startup aborted: the generated manifest is missing.")
	Ui_MsgBox(t("startup.manifest_missing"), t("startup.manifest_window_title"), "OK Iconx")
	ExitApp(1)
}
global Features := ManifestBuildFeaturesMap()
; Seed file-discovered personal hotstring sections (beyond the manifest's fixed 5) into
; Features["hotstrings"]["personal"] BEFORE ApplyConfigToml, so a persisted toggle for a
; custom section is accepted (not rejected as an unknown path) and the section's hotstrings
; register + honour the tray toggle like the built-ins (personal-hotstring-seed).
try {
	_PersonalHsData := ReadPersonalToml()
	if (_PersonalHsData is Map and _PersonalHsData.Has("sections_order")) {
		for _, _PHSec in _PersonalHsData["sections_order"] {
			if (_PHSec != "-")
				EnsurePersonalHotstringFeature(_PHSec)
		}
	}
}
_HotstringExtensionPacks := HotstringExtensions_Prepare(Features,
	HotstringExtensions_Roots(_ConfigDir, _ExtensionsDir))
_BootConfigApplied := ApplyBootConfigToml(Features, _ConfigDir . _AhkSubDir . "config.toml", &_BootConfigSnapshot)
HotstringsTerminatorRecordsInitBoot(_BootConfigSnapshot)
; The override file stores delays as offsets of hotstrings.expansion_delay, which
; is only known now; this also migrates the absolute delays of earlier builds.
HotstringsOverridesBoot()
; The delimiter strings of earlier builds sit in the same file; they move to
; config.toml leaves and records once the owner exists. After the delays: the
; file is rewritten from memory, which must hold the migrated delays by then.
HotstringsDelimitersBoot()
; Versions the file once, before anything reads it; a file this build cannot
; version is left alone and refuses every later write of this session.
TapHoldMigrateFile(_ConfigDir . _AhkSubDir . "tap_hold.toml", _SharedDir . "\tap_hold\data\defaults.toml")
global TapHold := LoadTapHoldToml(_ConfigDir . _AhkSubDir . "tap_hold.toml",
	_SharedDir . "\tap_hold\data\defaults.toml")
ReloadTakeOver_Own(GestureSystemRetireDismissals)
BootProfile_StageEnd("configuration", Format("{1} config.toml value(s) applied, {2} tap-hold key(s)",
	_BootConfigApplied, (TapHold is Map && TapHold.Has("keys")) ? TapHold["keys"].Count : 0))



; Safe nested read
_SpaceAroundSymbolsNode := (Features.Has("hotstrings")
	and Features["hotstrings"].Has(ConfigLeaf.DISTANCES_REDUCTION)
	and Features["hotstrings"][ConfigLeaf.DISTANCES_REDUCTION].Has("space_around_symbols"))
	? Features["hotstrings"][ConfigLeaf.DISTANCES_REDUCTION]["space_around_symbols"]
	: Map()
global SpaceAroundSymbols := (_SpaceAroundSymbolsNode.Has("enabled") and _SpaceAroundSymbolsNode["enabled"]) ? " " : ""

#Include menu/ui/tray_menu.ahk




/**
 * Only source-mode startup can reload a newly generated parse-time include.
 * Compiled includes are embedded at build time; restarting the same executable
 * cannot load a newly written personal file or forwarding stub. Keep the empty
 * first-use template durable without retiring the instance before readiness.
 * @param {Boolean} IsCompiled - The actual A_IsCompiled capability.
 * @param {Boolean} IsStartupSmoke - Whether the owned startup smoke is active.
 * @returns {Boolean} Whether source-mode bootstrap may perform its terminal reload.
 */
_PersonalShortcutsBootAllowsReload(IsCompiled, IsStartupSmoke) {
	if !(IsCompiled is Integer) || (IsCompiled != 0 && IsCompiled != 1)
		throw TypeError("personal-shortcuts compiled capability must be Boolean")
	if !(IsStartupSmoke is Integer) || (IsStartupSmoke != 0 && IsStartupSmoke != 1)
		throw TypeError("personal-shortcuts startup-smoke capability must be Boolean")
	return !IsCompiled && !IsStartupSmoke
}

EnsurePersonalShortcutsFile(Path, AllowReload := true, WriterFn := 0,
		ReplaceFn := 0, ReadFn := 0) {
		InheritedCritical := A_IsCritical
		if InheritedCritical {
				Critical("Off")
				try return EnsurePersonalShortcutsFile(Path, AllowReload,
						WriterFn, ReplaceFn, ReadFn)
				finally Critical(InheritedCritical)
		}
		if (!IsSet(Path) or Type(Path) != "String" or Path == "") {
				try LoggerWarn("ErgoptiPlus", "EnsurePersonalShortcutsFile called with empty Path — skipping.")
				return false
		}
		FileWasCreated := false
		if !FileExist(Path) {
				try {
						Dir := RegExReplace(Path, "\\[^\\]+$", "")
						if (Dir != "" and !DirExist(Dir)) {
								FSEnsureDirectoryStrict(Dir)
						}
						Template := PersonalShortcutsTemplate()
						; A complete same-directory stage is published atomically. The old
						; FileAppend path could leave a truncated AHK source on interruption.
						if !_PersonalShortcutsPublishFile(Path, Chr(0xFEFF) . Template,
								WriterFn, ReplaceFn, ReadFn, true)
								throw Error("the personal shortcuts file could not be published atomically")
						FileWasCreated := true
						try LoggerInfo("ErgoptiPlus", "Personal shortcuts file created from template at '{1}'.", Path)
				} catch as e {
						try LoggerWarn("ErgoptiPlus", "Could not create personal shortcuts file at '{1}': {2}.",
								Path, e.Message)
						return false
				}
		}
		StubDir := ""
		if A_IsCompiled {
				LocalAppData := ResolveLocalAppDataDir()
				if (LocalAppData == "") {
						try LoggerWarn("ErgoptiPlus", "EnsurePersonalShortcutsFile: cannot resolve LocalAppData — skipping stub creation.")
						return false
				}
				; The compile-time #Include below spells the same folder.
				StubDir := AppFoldersRoot() . "_generated"
		} else {
				StubDir := A_ScriptDir . "\_generated"
		}
		try FSEnsureDirectoryStrict(StubDir)
		StubPath := StubDir . "\personal_shortcuts.ahk"
		DesiredStub := "; Auto-generated forwarding stub — do not edit.`n"
				. "; Forwards to the user's personal shortcuts file located at:`n"
				. ";     " . Path . "`n"
				. "; Edit that file (e.g. via the tray menu) rather than this stub.`n"
				. "#Include *i " . Path . "`n"
		Existing := ""
		if FileExist(StubPath) {
				try Existing := HasMethod(ReadFn, "Call")
						? ReadFn.Call(StubPath) : FSRead(StubPath)
		}
		if (Existing is String) and SubStr(Existing, 1, 1) == Chr(0xFEFF)
				Existing := SubStr(Existing, 2)
		StubMatches := (Existing == DesiredStub)
		if !StubMatches {
				try {
						if !_PersonalShortcutsPublishFile(StubPath,
								Chr(0xFEFF) . DesiredStub, WriterFn, ReplaceFn, ReadFn)
								throw Error("the forwarding stub could not be published atomically")
						try LoggerInfo("ErgoptiPlus", "Personal shortcuts forwarding stub refreshed at '{1}'.", StubPath)
				} catch as e {
						try LoggerWarn("ErgoptiPlus", "Could not write forwarding stub at '{1}': {2}.",
								StubPath, e.Message)
						return false
				}
		}
		if FileWasCreated or !StubMatches {
				if !AllowReload {
						; A runtime caller (the "open personal shortcuts" gesture/menu) wants to open
						; the file for editing, NOT restart the driver mid-session — the freshly
						; written file is an empty template, so nothing needs re-including before the
						; user has even edited it. Their next Reload picks up the edits.
						try LoggerInfo("ErgoptiPlus", "Personal shortcuts file/stub (re)created; skipping Reload (caller opted out).")
						return true
				}
				try LoggerInfo("ErgoptiPlus", "Reloading to pick up freshly-written personal shortcuts chain.")
				; The one bare Reload left, and deliberately so: only the boot
				; auto-execute thread gets here (a runtime caller passes
				; AllowReload=false), before OnExit(Ergopti_OnShutdown) is
				; registered, so no gate can refuse the successor's close request,
				; before the process can be paused and before any reload can be
				; pending. The terminal hand-off needs the configuration bundle and
				; lifecycle state that do not exist yet here.
				Reload
				; Reload starts the replacement instance but returns to this
				; auto-execute thread. Continuing would register the old instance's
				; hooks/layout beside the replacement for one scheduling window.
				; Exit immediately: native input remains available until the new
				; process is ready, but there is never two owners of the keyboard.
				ExitApp(0)
		}
		return true
}

; Publish one generated AHK file only after its full bytes can be re-read from
; the stage. This helper is deliberately status-bearing so menu/gesture callers
; never open a path whose creation silently failed.
_PersonalShortcutsPublishFile(Path, Content, WriterFn := 0, ReplaceFn := 0,
		ReadFn := 0, CreateOnly := false) {
		static StageSequence := 0
		OwnerToken := _ConfigWriteLeaseTryAcquire(
				Path, "personal-shortcuts-publication")
		if !(OwnerToken is Object) {
				try LoggerError("ErgoptiPlus",
						"Could not publish generated personal shortcuts at '{1}': another configuration transaction owns the target.",
						Path)
				return false
		}
		StagePath := ""
		try {
				StageSequence += 1
				StagePath := Path . "." . A_NowUTC . "." . A_ScriptHwnd . "."
						. A_TickCount . "." . StageSequence . ".stage"
				Written := HasMethod(WriterFn, "Call")
						? WriterFn.Call(StagePath, Content) : FSWriteDurable(StagePath, Content)
				if !((Written is Integer) && Written == 1) {
						try LoggerError("ErgoptiPlus",
								"Generated personal-shortcuts stage write was not durable at '{1}' (status={2}).",
								StagePath, String(Written))
						return false
				}
				Observed := HasMethod(ReadFn, "Call") ? ReadFn.Call(StagePath) : false
				StageMatches := HasMethod(ReadFn, "Call")
						? ((Observed is String) and Observed == Content)
						: FSUtf8ExactMatches(StagePath, Content)
				if !StageMatches {
						try LoggerError("ErgoptiPlus",
								"Generated personal-shortcuts stage verification failed at '{1}' (expected={2} chars/U+{3}, observed={4} chars/U+{5}).",
								StagePath, StrLen(Content), Ord(SubStr(Content, 1, 1)),
								(Observed is String) ? StrLen(Observed) : -1,
								(Observed is String) && Observed != "" ? Ord(SubStr(Observed, 1, 1)) : -1)
						try FSDelete(StagePath)
						return false
				}
				; The writer/read seam can yield to a path relocation or another
				; user action. Only the exact still-live owner may publish its stage.
				if !_ConfigWriteLeaseOwns(OwnerToken, Path) {
						try LoggerError("ErgoptiPlus",
								"Generated personal-shortcuts publication lost its config lease for '{1}'.", Path)
						try FSDelete(StagePath)
						return false
				}
				Replaced := HasMethod(ReplaceFn, "Call")
						? ReplaceFn.Call(StagePath, Path, CreateOnly)
						: (CreateOnly ? FSAtomicMoveCreate(StagePath, Path)
								: FSAtomicMoveReplace(StagePath, Path))
				if !((Replaced is Integer) && Replaced == 1) {
						try LoggerError("ErgoptiPlus",
								"Generated personal-shortcuts atomic publication failed from '{1}' to '{2}' (status={3}).",
								StagePath, Path, String(Replaced))
						try FSDelete(StagePath)
						; Another process may have won creation after our initial absence
						; probe. Its user-owned file is success, never something to replace.
						if CreateOnly && FileExist(Path)
								return true
						return false
				}
				return true
		} finally {
				_ConfigWriteLeaseRelease(OwnerToken)
		}
}

#InputLevel 2
#Include *i _generated/personal_shortcuts.ahk
#Include *i %LocalAppData%\Ergoptia\_generated\personal_shortcuts.ahk
#Include %A_ScriptDir%
#InputLevel 0
; Every personal shortcut has registered by now: a saved switch no name claims
; is unused from here on, for the configuration cleanup as for this boot.
PersonalShortcutsInventorySeal(Features)
; Capture configuration intent once before deriving the effective runtime.
BootProfile_StageBegin("feature gates")
_GateCountsBefore := DiagSnapshot_CountFeatures(Features)
MasterGateInitialize(Features, TapHold, IsCategoryGated, LoggerDebug)
_GateCountsAfter := DiagSnapshot_CountFeatures(Features)
; The master gates silently zero whole categories. Without the counts a user log
; cannot tell "the feature is off" from "its category is off".
BootProfile_StageEnd("feature gates", Format("{1}/{2} feature switch(es) enabled, {3} forced off by a disabled category",
	_GateCountsAfter["enabled"], _GateCountsAfter["total"],
	_GateCountsBefore["enabled"] - _GateCountsAfter["enabled"]))

#Include shortcuts/engine/take_note.ahk
; The touchpad registry table and its one owner (backup, write, restore).
; Functions only: the first-run wizard above already calls them.
#Include _generated/touchpad_registry.ahk
#Include gestures/adapters/touchpad_registry.ahk
#Include gestures/engine/init.ahk
#Include gestures/engine/click.ahk
#Include gestures/adapters/screenshots.ahk
#Include gestures/adapters/window_cycle.ahk
#Include gestures/adapters/virtual_desktops.ahk
#Include gestures/engine/config.ahk
BootProfile_StageBegin("shortcuts")
ReadScriptShortcutsConfig()
ReadKeyboardShortcutsConfig()

#Include settings/engine/io.ahk
#Include settings/engine/volume.ahk
#Include settings/engine/scope/scope.ahk
#Include ../common/hotstrings/data/catalogue/scope_overrides.ahk
#Include hotstrings/engine/catalogue/scope.ahk
#Include platform/system/session_end_watch.ahk
#Include settings/engine/scope/global_scope.ahk
_BootMetricsCache := CS_Load()
global _SaveFullConfigReady := true
global _ParseExtTomlSectionsCache := Map()
; Loaded with Metrics off too: SaveFullConfig writes the widget booleans back, so
; they must carry the user's or the manifest's answer, not the class placeholders.
WPMWidget_LoadConfig(_BootMetricsCache)
WPMTrayReadout_LoadConfig(_BootMetricsCache)

BootProfile_StageEnd("shortcuts", KeyboardShortcutAssignments.Count . " configured keyboard slot(s) read")
BootProfile_Mark("Config, features & shortcuts loaded")
; The configured native root is published once the input surface is registered
; (below the prefix watcher). Leaf pickers finish before paint or prewarm after
; input readiness; command admission retains feature selections until their
; runtime owners genuinely exist.
; Stock tray items (Pause/Suspend/Reload/Exit/Edit) are cleared once at boot,
; before Onboarding_Run (AHK-21), so they are never live during the first-run wizard.
; The real native commands, published in the configured locale right after
; I18nInit, stay until then. No temporary loading surface replaces the tray root.
_DriverReady := false
_LangMenuRef := ""
_LangMenuBuildPending := false
LANG_MENU_DEFER_MS := 120  ; short post-ready delay for the language-submenu populate
MENU_BUILD_DEFER_MS := 16  ; offer optional configuration maintenance after ready
#Include keyboard/engine/tap_keys.ahk
TapKeysReadConfig(_IniCache)
#Include keyboard/engine/keys/combinations.ahk
KeyCombinationsReadConfig(_IniCache)
TapHoldLoneTapReadConfig(_IniCache)
TapHoldOneShotTimeoutReadConfig(_IniCache)
#Include core/lifecycle/engine/shutdown/key_release.ahk
#Include core/lifecycle/engine/shutdown/process_end.ahk
#Include core/lifecycle/engine/shutdown/quit_admission.ahk
#Include core/lifecycle/engine/lifecycle.ahk
; Cleanup must own windows before the configured menu admits diagnostic clicks.
; Empty, uninitialized metrics now pass the reversible persistence preflight.
OnExit(Ergopti_OnShutdown, -1)
; Nothing runs after this one. A prepared driver starts its logger as it takes over, so
; this waits for that turn too: the logger's last flush is registered first.
ReloadTakeOver_Own(() => OnExit(Driver_EndProcess))
global _DriverUiCleanupReady := true
LoggerInfo("ErgoptiPlus", "Shutdown handler registered before configured menu publication.")
global _DriverInputInitPending := true
; True until the ready line: the boot's full save is requested earlier, written after.
global _DriverBootTailPending := true
global _DriverMenuReady := false
; Commands clicked while the previous instance's reload was pending are replayed
; first, once input is ready (menu/engine/reload_replay.ahk).
; The previous instance writes them as it ends.
_DriverReplayMenuCommands() {
	MenuStartupCommands_Begin(() => _DriverReady && _LLM_Menu_RuntimeActivated, MenuReloadReplay_Consume())
}
ReloadTakeOver_Own(_DriverReplayMenuCommands)
_TrayRootBootDetailsPending := true
; This canonicalizer is optional once a terminal transition owns the old boot.
; Recheck after refusal because schema admission and queue setup can yield.
_DriverQueueBootFullSave() {
	if !_ConfigWriteTerminalIsActive() && ConfigFullStateCanPersist() {
		if !_ConfigQueueFullSave(CONFIG_FULL_SAVE_BOOT_DELAY_MS, 0, false) && !_ConfigWriteTerminalIsActive()
			ConfigReportPersistenceFailure("the boot full-configuration save wake-up")
	}
}
ReloadTakeOver_Own(_DriverQueueBootFullSave)

; HookDispatcher owns the process-wide mouse Hotkeys consumed by four independent
; features (hotstring prefix-watcher click-reset, CapsWord cancel, gesture
; click-toggle cross-release, LLM tooltip dismiss-on-click). None of those are
; gated by the keystats/metrics flag, so Start() must be unconditional here.
; Start() is idempotent (guarded by _started), so a stray second call is harmless.
; HookDispatcher.Stop() is called by Ergopti_OnShutdown (already registered via
; OnExit) — do NOT register a second anonymous OnExit lambda here; double-Stop
; can trigger a "hook already released" error on some AHK builds.
_DriverStartKeyboardHook() {
	BootProfile_StageBegin("keyboard hook")
	if !HookDispatcher.Start() {
		; The shared hook is the driver’s keyboard ownership boundary. Publishing
		; readiness without it would create a half-boot where menu/UI state looks
		; healthy but remaps and hook consumers silently never receive input.
		LoggerError("ErgoptiPlus", "Startup aborted: unified keyboard hook could not start.")
		ExitApp(1)
	}
	BootProfile_StageEnd("keyboard hook", "unified hook armed")
}
ReloadTakeOver_OwnKeys(_DriverStartKeyboardHook)

#Include core/ui/ui/editors.ahk




#Include shortcuts/ui/action_picker/init.ahk
#Include shortcuts/ui/action_picker_webview.ahk
#Include settings/ui/paths_editor/init.ahk
#Include layouts/ui/layout_manager/init.ahk
#Include layouts/ui/layout_manager/editor_window.ahk
#Include layouts/ui/typing_trainer_window.ahk
#Include keyboard/engine/keyboard_map.ahk
#Include keyboard/ui/keyboard_map_window.ahk
#Include keyboard/ui/emoji_picker.ahk
#Include keyboard/engine/gifs/window.ahk
#Include layouts/ui/layout_manager/composer.ahk
#Include layouts/ui/layout_manager/composer_check.ahk
#Include layouts/ui/layout_manager/source_store.ahk
#Include diagnostics/ui/field_check/network_check.ahk
#Include core/ui/adapters/choice_question.ahk
#Include diagnostics/ui/field_check/field_report.ahk
#Include core/network/proxy_override.ahk
#Include hotstrings/ui/personal_info_editor/init.ahk
; The physical slots a user saved in config.toml, and their delivery. The editor window is removed.
#Include shortcuts/engine/physical_slots.ahk
#Include shortcuts/engine/physical_delivery.ahk

#Include keyboard/engine/suppressive_inputhook_ownership.ahk

#Include keyboard/engine/script_altgr_hotkeys.ahk
#Include tap_hold/engine/home_row.ahk
#Include tap_hold/engine/home_row_settings.ahk
#Include tap_hold/engine/home_row_input.ahk
#Include tap_hold/ui/home_row_window.ahk
BootProfile_StageBegin("layout and remaps")
; Every dynamic hotkey of the stage is created suspended and the suspension
; lifted once: AutoHotkey re-manifests all hotkeys after each enabled creation,
; a cost quadratic in their number (core/lifecycle/engine/boot_hotkey_window.ahk).
if !BootHotkeyWindowIsOpen()
	BootHotkeyWindowOpen()
; The hotkeys that need no setting, before every other: the first created variant wins.
; Written with `::`, AutoHotkey would take the keyboard for them before it can judge
; their criterion, and a key struck in between would end the driver.
AiMenuHotkeys()
TabAcceptHotkeys()
GesturesHotkeys()
TapKeysHotkeys()
LayoutHotkeys()
CapswordHotkeys()
HomeRowHotkeys()
CombinationKeysHotkeys()
TapDanceKeysHotkeys()
RollKeysHotkeys()
CapslockHotkeys()
LshiftLctrlHotkeys()
LaltHotkeys()
SpaceHotkeys()
AltgrHotkeys()
RctrlHotkeys()
RshiftHotkeys()
TabHotkeys()
EnterHotkeys()
BackspaceHotkeys()
EscapeHotkeys()
DeleteHotkeys()
WinHotkeys()
CopilotHotkeys()
ContextMenuHotkeys()
NavLayerHotkeys()
; The home row modifiers, before any other hotkey of a letter.
HomeRowLoad(_ConfigDir . _AhkSubDir . "tap_hold.toml")
HomeRowKeysCreate()
_RegisterScriptAltGrHotkeys()
; Update the original static slots in place: creating runtime variants would
; move the direct digits behind the static typing tap-hold roll variants.
DigitRow_RegisterBindings()
; The release of every key the emulation holds (« Touches de jeu »), before any
; other release hotkey of those keys: each held down gets its up.
GameKeys_RegisterReleases()
; Game mode and chat mode in a listed game (layouts/engine/keylayout/game_chat_mode.ahk):
; its key observer joins the HookDispatcher, its resync chord registers here.
GameChatMode_Init()
; Before layouts/engine/layout.ahk: AHK fires the earliest-created hotkey variant
; whose criterion holds, so the registry layout emulation must register first to
; own its keys over every Ergopti layer. A no-op when no registry layout is chosen.
KeylayoutEmulation_Boot(_ConfigDir)
BootProfile_Mark("LAYOUT: registry emulation registered")

; Personal hotstrings are loaded exactly once, inside RegisterAllHotstrings()
; below. There used to be an inline forward-order load here at #InputLevel 0,
; but personal hotstrings register through HSE (CreateHotstring → HSE_Register),
; not AHK-native Hotstring(), so #InputLevel never applied to them — the inline
; loop was a pre-HSE leftover that double-registered all 263 personal specs and
; re-parsed their TOML on every boot/reload. RegisterAllHotstrings now loads
; them in forward order so first-declared (prominent) sections win HSE's
; first-registered-wins collision tiebreak, matching the old effective order.
#InputLevel 2
; The number-row tap keys first: AutoHotkey fires the earliest-created eligible
; #HotIf variant of a hotkey, and the digit-row emulation below binds the same
; three scancodes. Their assignments are read before a press can reach them.
#Include shortcuts/engine/tap_keys.ahk
; The key combinations: their slots are read before the pair hotkeys of
; keyboard/adapters/remap.ahk can answer a press.
#Include layouts/engine/layout.ahk
BootProfile_Mark("LAYOUT: Ergopti layout registered")
#Include shortcuts/shortcuts.ahk
; After the layout: a slot's letter is the key that types it under the emulation,
; which RemappedList only knows from here. Before StarSlotStart: a Win slot on
; a remapped key joins the physical broker, which acquires its keys once.
KeyboardShortcutsBindAll()
; The double-tap and chord-sequence shortcuts (ADR 013), after the keyboard
; slots: a first step an assigned slot takes is refused, never bound twice. A
; configuration they cannot read is logged and leaves them unbound.
#Include shortcuts/engine/sequences/runtime.ahk
try ShortcutSequencesStart(_IniCache)
catch as SequenceFailure
	LoggerError("Shortcuts", "Shortcut sequences not started: {1}", SequenceFailure.Message)
; [shortcuts.caps_word], read before the first activation arms its listeners.
CapsWordAutoOffReadConfig(_IniCache)
BootProfile_Mark("LAYOUT: shortcut modules registered")
#Include keyboard/adapters/remap.ahk
BootProfile_Mark("LAYOUT: tap-holds and navigation registered")
#Include hotstrings/hotstrings.ahk
; Inside the window too: each of the broker's 36 variants created enabled after
; it re-manifested every hotkey. Its admission does not read the window's own
; suspension as a pause (StarSlotPaused).
StarSlotStart()
; A prepared driver serves no key before it has them.
if ReloadTakeOver_IsDone()
	BootHotkeyWindowClose()
; The module now only DEFINES RegisterAllHotstrings(); invoke it here so the
; registration runs at the same boot point (and A_InputLevel) as before the
; in-process refactor. A_InputLevel is still 2 from the #InputLevel 2 above.
; Split the former single "hotstrings + prefix watcher" mark into three so the
; boot log bisects the late-startup cost: everything since the last mark (the
; layout / shortcuts / tap-hold / AltGr module includes registered above), then
; the ~5400-hotstring HSE registration, then the prefix-watcher index build. A
; micro-bench (tests/bench_boot_hotstrings.ahk) shows magic-key text expansion is
; the heaviest registration category by a wide margin.
BootProfile_StageEnd("layout and remaps")
BootProfile_StageBegin("tray icon")
; Once the layout answers the keys, which waited for the locale's texts and for the
; taskbar before. The native startup commands and the icon's name in the configured locale,
; then the icon: never French rows or the file name for a user of another
; language (the Linux daemon had the same order bug, test_i18n_is_ready_before_the_tray).
_InstallNativeStartupTray(ObjBindMethod(_TrayStartupCommands, "Request"))
; Two icons side by side would be two drivers for the user.
ReloadTakeOver_Own(() => TrayRevealNamed(
	TrayStateTipText(A_IsSuspended && !BootHotkeyWindowHoldsSuspend()), _DriverRevealTrayIcon))
BootProfile_StageEnd("tray icon")
BootProfile_Mark("Layout/shortcuts/tap-holds + AltGr registered")
; Clear any phantom modifier carried across a Reload BEFORE the input hook starts
; observing keystrokes, so a Reload that landed mid-AltGr cannot leave this fresh
; process stuck on the AltGr layer for the first keystrokes (transient
; « AltGr bloqué »). See _ReleasePhantomModifiers in core/lifecycle/engine/lifecycle.ahk.
ReloadTakeOver_OwnKeys(_ReleasePhantomModifiers)
; Every trigger registers before ready except the autocorrection (0.3-0.6 s;
; maintainer decision of 12 December 2026: about a second without it after each
; load) and the emoji and symbol sections (about 1,600 rows): their sequence
; blocks are reserved at their inline positions, so the collision tie-break is
; unchanged, and their rows register in slices of at most about 20 ms once ready
; (HSE_DeferredRegistrationStart below). An
; earlier deferral ran them as one 1.5 s-late block that stalled the first typing
; burst; a slice holds the keyboard for at most its budget. The preview catalogue
; is built from the cache, complete, before ready.
BootProfile_StageBegin("hotstrings")
_BootHotstringsReceipt := RegisterAllHotstrings(true, true)
if !(_BootHotstringsReceipt is Map) || !_BootHotstringsReceipt.Get("committed", false)
	throw Error("Cold hotstring registration did not return a committed receipt.")
BootProfile_StageEnd("hotstrings")
if _BootHotstringsReceipt["complete"]
	BootProfile_Mark("Hotstrings registered (HSE complete)")
else {
	LoggerWarn("Hotstrings", "Common autocorrection is unavailable after override admission refusal; unrelated hotstrings were registered.")
	BootProfile_Mark("Hotstrings registered (common autocorrection unavailable)")
}
; The last point where the keys can be taken: from here on they are served.
ReloadTakeOver_Keys("everything is prepared")
BootProfile_StageBegin("prefix watcher")
HotstringPrefixWatcherInit()
; Install the shared low-level keyboard arbiter after the prefix InputHook. Its
; terminal capture then runs first in the hook chain and can hold physical edges
; while paced terminal output completes. A failed native admission is reported
; by the adapter and terminal expansions remain fail-open. It runs whatever the
; AI's state: the press ledger serves every user's first-key order.
; The native hook does not obey Suspend: a quarantined smoke never starts it.
if !_DriverSmokeInputQuarantined
	KeyboardArbiterEnsureForLedger()
BootProfile_StageEnd("prefix watcher")
BootProfile_Mark("Prefix watcher started")
; Whatever made this boot take over, and whenever it did, its hotkeys start here at
; the latest.
if BootHotkeyWindowIsOpen()
	BootHotkeyWindowClose()
ReloadTimingKeysServed(_ReloadInheritedLaunchTick, _ReloadSuccessorStartTick)
; What follows needs the previous driver to be gone: the keys do not wait for it.
ReloadTakeOver("the keys are served")
; The metrics start once the keyboard is served: with a long history their recovery
; reads the ledger's tail, and no key waits for it. A key struck meanwhile is served
; and not counted; when the metrics started first it was neither. The live metrics
; switch starts them after every other subscriber too, so no owner relies on them.
BootProfile_StageBegin("metrics")

if MetricsShortcuts.enabled {
		LoggerDebug("Startup", "Metrics enabled — WPMWidget.visible={1}, show_graph={2}.",
				WPMWidget.visible, WPMWidget.show_graph)
		; Refresh one canonical focus snapshot from a resident periodic timer. The
		; title transaction has an OS-enforced deadline and every partial identity is
		; published invalid, so same-thread keyboard consumers remain bounded and
		; privacy fail-closed. Arm inside the metrics gate and BEFORE KL_Init: with
		; metrics off, no consumer needs this snapshot.
		MF_StartFocusRefresh()
		BootProfile_Step("metrics", "focus refresh")
		; (The WebView2 widget cold-start is armed at the very END of boot — after
		; "Driver fully initialised" — NOT here. A timer armed mid-boot fires ~its
		; delay later, while the hotstring registration is still running, and AHK
		; preempts that auto-execute thread to run it: WebView2's ~3 s startup gets
		; dragged back onto the critical path, AND the interruption pumps the message
		; queue, painting a tray click queued during boot against a half-built menu.
		; See the deferred-task block after LoggerSuccess("…ready").)
		KeystatsReady := false
		try KeystatsReady := KL_Init(KL_MetricsDirFor(_ConfigDir), true)
		catch as Err
			try LoggerError("Keystats", "Initialization failed: {1}.", Err.Message)
		BootProfile_Step("metrics", "keystats initialisation")
		if !KeystatsReady {
			LoggerError("ErgoptiPlus",
				"Startup aborted because keystats persistence is unavailable.")
			ExitApp(1)
		}
		; HookDispatcher is already started unconditionally above.
		for _RefusedCapture in KL_CaptureStart((Label) => BootProfile_Step("metrics", Label))
			LoggerError("Keystats", "The {1} capture refused to start.", _RefusedCapture)
} else
		KL_CleanWhileOff(KL_MetricsDirFor(_ConfigDir))

BootProfile_StageEnd("metrics", MetricsShortcuts.enabled ? "keystats and sensors started" : "metrics disabled")
BootProfile_Mark("Metrics/keystats started")
; The keyboard is registered first and the configured tray root after it, so the
; first keystroke never waits for the menu build (maintainer decision, 3 November
; 2026). A tray clicked meanwhile keeps the bootstrap menu, or is queued until
; input is ready (_TrayStartupClick): an open native menu stops this thread.
; A pause pressed while the root is staged refuses it: the lifecycle keeps the
; request, and the watchdog armed just below publishes it under the pause. Only a
; root nobody will build again ends the boot.
if !BuildTrayMenuDeferred() && _TrayRootRequestedGeneration <= _TrayRootPublishedGeneration
	throw Error("the configured startup menu could not be published")
if (_DriverStartupSmokeDir != "" && IsSet(_DriverStartupSmokeInspectShell))
	_DriverStartupSmokeInspectShell.Call()
ConfigRegistryCacheFlushPending()
SuspendWatchdogStart()
_SuspendStateWatchdog()
_DriverInputInitPending := false
#InputLevel 0
LLM_Menu_ActivateRuntime()
if !ConfigMigrateBootReadsClose(ConfigurationFile)
	LoggerError("ErgoptiPlus", "The configuration registry changed during boot; every later write of this session is refused.")
; The stretch served its boot consumers one admitted snapshot; prove it once.
if !ConfigTomlBootReadsRelease(ConfigurationFile)
	LoggerError("ErgoptiPlus", "The configuration snapshot the boot read is no longer its admitted generation.")
_DriverReady := true
if _LLM_Menu_RuntimeActivated
	_MenuStartupCommands.NotifyReady()
; Absent while the root waits for its watchdog, whose build then starts its own.
if _MenuPopulationPublished is MenuPopulation
	_MenuPopulationPublished.Start()
_DriverBootPhase := "ready"
; The layout of the live pause state, as macOS applies once its boot settles. A
; quarantined smoke never touches the user's keyboard layout.
if !_DriverSmokeInputQuarantined {
	try {
		if !PauseLayoutSwitch_ApplyStartup(A_IsSuspended ? 1 : 0)
			LoggerError("ErgoptiPlus", "The startup keyboard layout switch was refused.")
	} catch as _StartupLayoutErr
		LoggerError("ErgoptiPlus", "The startup keyboard layout switch failed: {1}.", _StartupLayoutErr.Message)
}
SetTimer(ShellRunner_CheckWinPsAtStart, -1)
ProxyOverride_ScheduleSealAtStart()
HTTP_ScheduleCurlCheck(_LLM_Menu.Get("enabled", false))
HealthCheck_StartWindowControl()
ReportShortcut_Init()
; The counted operations of the whole boot (parses, reads, rebuilds), published as
; their own window so the first minute's interval record starts from ready. Flushed
; before the boot tail ends: a save or a queued tray waiting for it would run at the
; first yield and be counted as boot work.
PerfCount("config_migrate.registry_checks", ConfigMigrateRegistryChecks)
PerfCount("config_migrate.registry_deep_compares", ConfigMigrateRegistryDeepCompares)
PerfCounters_Flush()
LoggerSuccess("ErgoptiPlus", "Driver fully initialised — ready.")
_DriverBootTailPending := false
; The autocorrection, emoji and symbol rows the hotstring stage queued at their boot rank.
HSE_DeferredRegistrationStart()
; The prefix watcher's trigger index feeds near-miss analytics and catalogue
; diagnostics, never expansion or the preview row, so it is built once ready
; (maintainer decision, 4 December 2026). Built before ready it held the boot
; thread about 250 ms (field log, 3 December 2026).
TimerArmOneShotMs(HotstringPrefixWatcherRebuildIndex, 1)
; Off the boot path too: the hotstrings learn which field holds a password.
TimerArmOneShotMs(SFD_StartFieldWatch.Bind(() => IsCategoryGated("Hotstrings")), 1)
; And keep the last word typed, for the shortcut that creates a hotstring.
TimerArmOneShotMs(TypedWord_Start.Bind(SessionEnd_Watch), 1)
; A lock or a sleep lets go of the modifiers the home row holds.
TimerArmOneShotMs(SessionEnd_Watch.Bind(HomeRowOnSessionEnd), 1)
; The dictionary layer reads its data and, when one of its switches is on, loads
; its dictionaries a file per timer turn: hundreds of milliseconds that serve no
; boot step (apps/ergoptia/docs/design/dictionary-autocorrect.md).
TimerArmOneShotMs(DictionaryLayer_BootStart, 1)
; Typography while typing reads its rules only when its switch is on.
TimerArmOneShotMs(TypographyLayer_BootStart, 1)
; The metrics ingest replays the journal into data.sql with a durable append:
; armed in the metrics stage, it fired in the middle of the boot (KL_Init).
if MetricsShortcuts.enabled && !KL_IngestStart()
	LoggerError("Keystats", "The metrics ingest could not start after ready: keystats is not initialized.")
; Release retained lifecycle commands only after real input readiness.
_TrayStartupCommands.NotifyReady()
; A tray clicked while the keyboard was registering opens now, from a timer, and
; never earlier (maintainer decision, 3 November 2026). A root a restored pause
; refused publishes later and releases the click itself (_TrayRootBuildBoot).
if _DriverMenuReady
	_TrayStartupClick.NotifyReady()
_BootTotalMs := BootProfile_CompletedBootMs(BootProfile_TotalBootMs())
_BootOpenStages := BootProfile_OpenStageNames()
if (_BootOpenStages != "")
	LoggerWarn("BootProfile", "Boot completed with unclosed stage(s): {1}.", _BootOpenStages)
LoggerInfo("BootProfile", "Boot complete in {1} ms (since process start).", _BootTotalMs)
; The process CPU beside the wall total, the line macOS writes, so the field log
; analyser reads boot.cpu on every driver (boot profiler parity BPF-05).
_BootCpuMs := BootClockCpuMs()
if (_BootCpuMs >= 0)
	LoggerEvidence("BootProfile", "Boot CPU: {1} ms of process CPU over {2} ms of boot.", Round(_BootCpuMs), _BootTotalMs)
else
	LoggerWarn("BootProfile", "Boot CPU unreadable: GetProcessTimes refused, so the boot's process CPU is not measured.")
try PerfBudget_Report("BootProfile", "boot", _BootTotalMs, TimingsGet("budgets", "boot_total_ms"))
catch as _BootBudgetErr
	LoggerError("BootProfile", "The boot could not be judged against its budget: {1}.", _BootBudgetErr.Message)
; The reload this boot follows, from its launch in the previous instance.
try ReloadTimingComplete(_ReloadInheritedLaunchTick)
catch as _ReloadTimingErr
	LoggerError("Lifecycle", "The reload could not be judged against its budget: {1}.", _ReloadTimingErr.Message)
; Evidence, never collapsed: the per-stage table that boot-time comparisons need.
LoggerEvidence("BootProfile", "Boot summary: total_ms={1} stage_ms: {2}.", _BootTotalMs,
	BootProfile_StageSummary())
; One environment summary with the same field names on every driver. A probe
; failure is reported and never allowed to turn a ready driver into a dead one.
try DiagSnapshot_Emit(_BootTotalMs)
catch as _SnapshotErr
	LoggerError("Diagnostics", "Diagnostic snapshot could not be collected: {1}.", _SnapshotErr.Message)
; The local reload control and the developer watchers serve no keystroke and no
; tray row, so they start after ready instead of before it: the developer
; watcher's first walk of the source tree alone took about 100 ms of every
; developer reload (field log, 3 December 2026). They still start before the
; smoke publishes its verdict, which checks the reload control.
; The local reload command is optional: a control that cannot start is
; reported and the ready driver keeps running without it.
try DriverControl_Start()
catch as _DriverControlErr
	LoggerError("ErgoptiPlus", "Local reload control unavailable: {1}.", _DriverControlErr.Message)
; The clipboard history serves no key either. After ready too: a driver prepared
; by a reload would read the file the running one still writes.
try ClipboardHistory_Start()
catch as _ClipboardHistoryErr
	LoggerError("ClipboardHistory", "The clipboard history could not start: {1}.", _ClipboardHistoryErr.Message)
; A developer run (tools/dev/run-app/run-windows-dev.ps1, or this script double-clicked
; in a clone) reloads on a saved .ahk.
try {
	if (DevSource_Root() != "") {
		LoggerInfo("ErgoptiPlus", "Developer source mode; the driver runs from {1} (clone root from {2}).",
			_DriverDir, DevSource_Resolution()["origin"])
		DevSourceWatcher_Start(_DriverDir, DevSource_GitDir(DevSource_Root()), ReloadPreservingSuspend)
		; The collector's field run (diagnostics/engine/field_run/field_run.ahk) is optional too: the
		; driver keeps running without it.
		try FieldRun_Start(DevSource_Root(), () => ReloadPreservingSuspend())
		catch as _FieldRunErr
			LoggerError("FieldRun", "The developer field run could not start: {1}.", _FieldRunErr.Message)
	}
} catch as _DevSourceErr
	LoggerError("ErgoptiPlus", "Developer source mode refused: {1}.", _DevSourceErr.Message)
; An in-app field report its driver died under (a reload, a quit, a crash) is
; told now, with the step it stopped at and its partial report's folder: its
; window died with the previous instance. After FieldRun_Start, so a developer
; run reads the clone's folder.
try FieldReport_ShowInterruptedRun()
catch as _FieldReportNoticeErr
	LoggerError("ErgoptiPlus", "The interrupted field report notice failed: {1}.", _FieldReportNoticeErr.Message)
if (_DriverStartupSmokeDir != "") {
		if _DriverSmokeInputQuarantined
				LoggerInfo("Lifecycle", "Startup smoke quarantined from session input.")
		_StartupSmokeExpectedSuspend :=
				EnvGet("ERGOPTI_STARTUP_SMOKE_EXPECT_SUSPENDED") == "1"
		if _StartupSmokeExpectedSuspend {
				_StartupSmokeSuspendStarted := A_TickCount
				while (!A_IsSuspended
						and !TickExpired(_StartupSmokeSuspendStarted, 750))
						Sleep(20)
				if !A_IsSuspended
						throw Error("suspend marker was not restored before ready")
		}
		; The complete configured root follows input registration and precedes
		; readiness, including a paused reload (maintainer decision, 3 November
		; 2026); the wrapper's shell receipt proves both sides of that order.
		if !_DriverMenuReady
				throw Error("the complete configured menu was not published before input readiness")
		if IsSet(_DriverStartupSmokeInspectAdmission)
				_DriverStartupSmokeInspectAdmission.Call()
		; The same driver must come back from that pause: lift it and wait for the
		; AI hotkeys its paused build deferred. Any error the resume logs fails
		; the fixture like any other. A quarantined smoke stays paused.
		if _StartupSmokeExpectedSuspend && !_DriverSmokeInputQuarantined {
				ToggleSuspend()
				_StartupSmokeResumeStarted := A_TickCount
				while ((A_IsSuspended or _LLM_Menu_FirstRestoreHotkeysDeferred)
						and !TickExpired(_StartupSmokeResumeStarted, 3000))
						Sleep(20)
				if A_IsSuspended
						throw Error("the restored pause could not be lifted")
				if _LLM_Menu_FirstRestoreHotkeysDeferred
						throw Error("the AI hotkeys deferred by the pause were not activated on resume")
		}
		; #NoTrayIcon hides every process's icon at load; the driver path alone
		; reveals it. A driver that reaches ready without it has no tray at all.
		if A_IconHidden
				throw Error("the driver reached ready without revealing its tray icon")
		; The isolated wrapper can inspect the ready registry before ExitProcess
		; deliberately bypasses production teardown and OnExit callbacks.
		if IsSet(_DriverStartupSmokeInspect)
				_DriverStartupSmokeInspect.Call()
		; The compiled save observer uses the accepted boot obligation itself;
		; neither resident teardown nor a source-only wrapper proves this boundary.
		if EnvGet("ERGOPTI_STARTUP_SMOKE_FULL_SAVE") == "1"
				StartupSmokePublishFullSave(_DriverStartupSmokeDir,
						EnvGet("ERGOPTI_STARTUP_SMOKE_NONCE"))
		if !LoggerPrepareShutdown(&_StartupSmokeLoggerRefusal) {
				; The smoke already retains stdout on failure; never enqueue more debt.
				try FileAppend("startup-smoke-logger-refusal: phase="
						. _StartupSmokeLoggerRefusal["phase"]
						. " flush_active=" . _StartupSmokeLoggerRefusal["flush_active"]
						. " force_flush_pending=" . _StartupSmokeLoggerRefusal["force_flush_pending"]
						. " append_owners=" . _StartupSmokeLoggerRefusal["append_owners"]
						. " append_debts=" . _StartupSmokeLoggerRefusal["append_debts"]
						. " append_repairs=" . _StartupSmokeLoggerRefusal["append_repairs"]
						. " main_lines=" . _StartupSmokeLoggerRefusal["main_lines"]
						. " error_lines=" . _StartupSmokeLoggerRefusal["error_lines"]
						. " last_append_failure=" . _StartupSmokeLoggerRefusal["last_append_failure"] . "`n",
						"*", "UTF-8-RAW")
				throw Error("The startup smoke could not make its diagnostic logs durable.")
		}
		_StartupSmokeNonce := EnvGet("ERGOPTI_STARTUP_SMOKE_NONCE")
		if _StartupSmokeNonce != ""
				StartupSmokePublishReady(_DriverStartupSmokeDir, _StartupSmokeNonce, true)
		if EnvGet("ERGOPTI_STARTUP_SMOKE_ACK") == "1"
				StartupSmokeAwaitObserver(_DriverStartupSmokeDir, _StartupSmokeNonce)
		; This isolated probe has just materialised a deep native Menu tree and must
		; not run the production OnExit teardown against test-only paths/owners. AHK's
		; immediate destruction of that fresh tree can itself raise STATUS_HEAP_CORRUPTION
		; while the OS is already ending the disposable process. ExitProcess preserves
		; the startup verdict without turning teardown into an unrelated smoke target.
		DllCall("ExitProcess", "UInt", 0)
}

; A last-known-good rollback copy first becomes a fully functional driver. Only
; after the ready contract exists may it republish itself atomically to the
; canonical Current.exe and request the guarded OnExit handoff. A canonical
; Current.exe similarly retires the old recovery copy only after it is ready.
_Updater_ArmRecoveryMaintenanceAfterReady()
_Updater_ReportSwapAttempts()
_Updater_ArmInheritedSwapFailureNotice()
; After the inherited boot-ready signal above: a copy started by a 1.1.x update
; as ErgoptiPlus.exe moves to Ergoptia.exe, and the copy it started deletes it.
if (A_IsCompiled && _DriverStartupSmokeDir == "")
	LegacyRename_ArmAfterReady(_LegacyRenameRetirePath, _LegacyRenameOutcome)

; Warm the persistent selection worker after the ready contract is published.
; Its dedicated source entry parses only UIA + the worker, so this does not
; replay the full driver boot, and no provider call happens until an idle-gated
; request arrives. Starting it here prevents the first wrap action after a
; reload from racing a cold worker process. UIASW_WarmStart keeps the memory
; gate: on a starved PC the process start would page on this thread.
if Features.Has("shortcuts") && Features["shortcuts"].Has(ConfigLeaf.WRAP_TEXT_IF_SELECTED)
	&& Features["shortcuts"][ConfigLeaf.WRAP_TEXT_IF_SELECTED]
	SetTimer(UIASW_WarmStart, -1)

if _DriverStartupSmokeDir == "" && IsCategoryGated("Hotstrings")
	SetTimer(TooltipPositionWarmStart, -1)

; The shared browser warm-up only makes the first window open faster. Started
; before the keyboard registration, it held the boot thread 25-90 ms and its
; environment callbacks interrupted the registration that followed (field log,
; 3 December 2026); after ready, both land on the idle message loop.
if _DriverStartupSmokeDir == ""
	WebView_BeginBrowserWarmup()

; ── Deferred post-"ready" tasks ──────────────────────────────────────────────
; All the heavy off-critical-path work is armed HERE, after the driver is ready,
; rather than mid-boot. A SetTimer armed earlier fires ~its-delay later and AHK
; preempts the still-running auto-execute (the ~5400-hotstring registration) to
; run it — which (a) drags heavy work like the WebView2 cold-start back into
; contention with registration, and (b) pumps the message queue mid-boot, so a
; heavy background work competes with the first native menu. Arming after
; "ready" leaves early publication free of optional provider and widget work.
;
; Order by delay so the passes never contend (same-priority AHK timers serialise,
; they never preempt one another): the LLM submenu populates first (fast, so its
; dropdown is ready), then the text-expansion pass (core magic-key abbreviations,
; brought online quickly), then the emoji/symbol pass, then the WebView2 widget
; last (its delay clears the registration passes).
; The configured root and language rows are already published. Only remaining
; native leaf rows and optional post-ready work need the idle message loop.
; Obsolete configuration keys are a maintenance task, not a runtime error.
; Offer the existing backed-up cleanup only after the driver is ready.
SetTimer(ConfigUnusedKeysOffer.Bind(ConfigurationFile), -MENU_BUILD_DEFER_MS)
; The setup wizard's last answer: the import dialog it asked for before the
; Reload that applied its answers.
TimerSetCallback(OnboardingImportRequest_OpenPending.Bind(OpenPersonalEditorImport), -MENU_BUILD_DEFER_MS)
; And the gallery of the widgets, when it asked for it.
TimerSetCallback(OnboardingWidgetsRequest_OpenPending.Bind(WidgetWindow_Open.Bind("gallery")), -MENU_BUILD_DEFER_MS)
; A configuration folder behind the network delays keystrokes; say so once.
ConfigVolumeWarnIfRemote(_ConfigDir)
if _LangMenuBuildPending
	SetTimer(BuildLanguageMenuDeferred, -LANG_MENU_DEFER_MS)
; The deferred boot worker owns the OFF-state IA population. It arms that
; request only after the initial root publishes, so the LLM timer cannot
; invalidate the boot generation and force a duplicate full submenu scan. The
; enabled path is still owned by asynchronous dependency readiness.
; Hotstrings and their preview index were completed before ready above. Do not arm a
; duplicate post-ready registration timer: even a no-op timer can contend with the
; first keystroke and must not define feature availability.
if (MetricsShortcuts.enabled and WPMWidget.visible) {
	; Graph mode: pre-create the GDI+ layered window + warm GDI+ in the quiet slot
	; before the emoji pass, so its one-time DWM allocation is paid off the typing
	; path rather than as a ~110 ms tooltip blip when the widget first appears.
	if WPMWidget.show_graph
		SetTimer(WPMWidget_PrewarmGraph, -WPMWidgetConst.PREWARM_DELAY_MS)
	SetTimer(WPMWidget_BootShow, -WPMWidgetConst.BOOT_SHOW_DELAY_MS)
}
; The notification-area readout follows its own choice; it stays hidden until
; the user types, and hides itself while metrics are off.
WPMTrayReadout_BootStart()
; The widgets of the desktop, once the boot has settled; nothing starts without one.
TimerArmOneShotMs(WidgetDesk_BootStart, WPMWidgetConst.BOOT_SHOW_DELAY_MS)
; Publish the metrics dashboards' sidecars in a background worker once boot has
; settled, so the first open paints from disk at once instead of waiting for a
; cold projection (keystats_webview.ahk, background sidecar warm-up).
if MetricsShortcuts.enabled
	KLWV_WarmSchedule(KL_MetricsDirFor(_ConfigDir), KLWV.WARM_START_DELAY_MS)

global _LAYOUT_POLL_INTERVAL_MS := 1000
; The baseline is the layout the boot registrations were built for, the one the
; boot probe decided the AltGr family on, not a second read: a switch made
; during the seconds of boot then shows up as a change, and reloads when those
; registrations do not fit the new layout (LayoutRemapNeedsReload).
global _LAST_KEYBOARD_HKL := _LAYOUT_REMAP_HKL
global _PENDING_KEYBOARD_HKL := 0

; The quiescence decision is a pure function extracted to infra/ so the headless
; test suite can exercise it without #including this whole entry point (which
; registers every hotkey at load). Single source of truth — defined once there,
; consumed here and by tests/meta/test_layout_quiescence.ahk.
#Include layouts/engine/registry/poll_helper.ahk
; Sees a keyboard-layout registry change at once and runs the poll's capture.
#Include layouts/engine/registry/watch.ahk
; Layout on pause / resume: run by the lifecycle owner "keyboard-layout".
#Include layouts/engine/emulation/pause_layout_switch.ahk
#Include layouts/engine/system_layout_install.ahk

; The layout poll's seams onto the reload lifecycle (see LayoutPollTick). Its
; reload reports a refused stage without the "save failed" notice, and it asks
; whether OnExit could still refuse before starting one.
LayoutPollPort() {
		static Port := Map(
				"needs_reload", LayoutRemapNeedsReload,
				"reload", (RefusedFn) => ReloadPreservingSuspend(0, 0, RefusedFn, LayoutPollStageRefused),
				"pending", ReloadTerminalHandoffPending,
				"veto_honored", LifecycleShutdownVetoHonored,
				"now", () => A_TickCount,
				"notify", ReloadRefusedNotify,
				"number_row", (Hkl) => NumberRowLayoutObserved(Hkl, (*) => RebuildTrayMenu()))
		return Port
}

CheckKeyboardLayoutChange() {
		global HSE_Suppressed, _PrefixWatcherSuppressed
		
		suspended := A_IsSuspended
		isBlacklisted := false
		try {
				if IsSet(MF_ShouldFilter) && MF_ShouldFilter()
						isBlacklisted := true
		}
		
		curHkl := GetForegroundKeyboardLayout()
		; The AltGr family follows the foreground layout without a reload. The
		; foreground hook switches it with the window; this catches what that
		; hook cannot see: a layout switched inside one window (Win+Space), or a
		; UWP app whose focused control settles on its own thread after the event.
		AltGrFamilyFollow(curHkl)
		hseSup := (IsSet(HSE_Suppressed)) ? HSE_Suppressed : 0
		pwSup := (IsSet(_PrefixWatcherSuppressed)) ? _PrefixWatcherSuppressed : 0
	inputBusy := (IsSet(InDeadKeySequence) and InDeadKeySequence)
		or (IsSet(_SpaceHoldInputHook) and IsObject(_SpaceHoldInputHook))
		or SIHO_HasActive()
		or GetKeyState("SC039", "P") or GetKeyState("SC038", "P") or GetKeyState("SC138", "P")
		
		LayoutPollTick(curHkl, suspended, isBlacklisted, hseSup, pwSup, A_TimeIdlePhysical,
				inputBusy, LayoutPollPort())
}
AltGrFamilyStartFollowing()
; A stall span: a slow poll is named by the keyboard hook stall alarm.
SetTimer(HotPath_TimerSpan("Layout.Poll", CheckKeyboardLayoutChange), _LAYOUT_POLL_INTERVAL_MS)
; The poll stays the backstop; the watch captures a registry change at once.
LayoutRegistryWatch_Start(CheckKeyboardLayoutChange)
; Windows removes a slow low-level hook in silence: reinstall it while idle.
KeyboardHookGuard_Start()
; A submenu built before paint holds the menu's loop: answer the hook between rows.
MenuRenderer_BetweenRows(KeyboardHookGuard_ServeHook)
