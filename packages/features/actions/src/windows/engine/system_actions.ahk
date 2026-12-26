; gestures/engine/system_actions.ahk

; ==============================================================================
; MODULE: System Actions (Windows)
; DESCRIPTION:
; The system actions of the shared catalogue that run a native command: open
; an application, sleep the displays, toggle dark mode and the microphone,
; clear the clipboard, center the pointer, quit or force-quit the active app,
; empty the Recycle Bin, eject the removable drives, and the Explorer helpers (unblock the selected
; files, open a terminal or create a text file in the current folder).
; show_desktop and minimize_all are plain keystrokes (Win+D, Win+M) generated
; from the catalogue. Mirrors macos/gestures/engine/system_actions.lua.
;
; FEATURES & RATIONALE:
; 1. Every native effect goes through a SystemControl adapter
;    (platform/system/control.ahk) passed in as `Sys`, so the suite pins the
;    exact command line, window message and path with a recording double.
; 2. Registered deferred: the hotkey or gesture thread only schedules the
;    action (Sys.Defer) and returns; COM, broadcasts and Explorer queries run
;    in a timer thread afterwards. That is still the script's one OS thread:
;    they must stay bounded, and slow work (emptying the bin) is a process.
; 3. Explorer's selection is read from the Shell.Application window whose HWND
;    is the active window and, on Windows 11, whose tab is the frame's active
;    tab (every tab shares the frame's HWND). A virtual item (This PC, a
;    library root, Control Panel) has no path a file operation can take: it
;    refuses the whole selection rather than acting on part of it.
; 4. Confirmation is not asked here: GestureInvokeAction (config.ahk) asks for
;    every action the catalogue declares `confirm = true` before it runs.
; ==============================================================================

#Requires AutoHotkey v2.0




; ======================================
; ======================================
; ======= 1/ Native Constants ==========
; ======================================
; ======================================

; WM_SYSCOMMAND / SC_MONITORPOWER, lParam 2 = power the monitors off.
global GESTURE_SYS_WM_SYSCOMMAND := 0x0112
global GESTURE_SYS_SC_MONITORPOWER := 0xF170
global GESTURE_SYS_MONITOR_OFF := 2
; How long the displays stay on after sleep_displays fires: releasing the keys
; that fired it is user input, which would wake them straight back up.
global GESTURE_SYS_DISPLAY_SLEEP_DELAY_MS := 1000

; Where Windows stores the app and system light/dark choice, and the settings
; area Explorer and the apps re-read it for.
global GESTURE_SYS_PERSONALIZE_KEY := "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
global GESTURE_SYS_COLOR_SETTING_AREA := "ImmersiveColorSet"

; Empties every drive's Recycle Bin in a hidden PowerShell, never in the
; driver's own thread: a large bin takes seconds. -ErrorAction Stop turns a
; refused deletion into a nonzero exit, which the completion observer reports.
global GESTURE_SYS_EMPTY_TRASH_SCRIPT := "Clear-RecycleBin -Force -ErrorAction Stop"

; Explorer's « show hidden files » setting: 1 shows them, 2 hides them.
global GESTURE_SYS_EXPLORER_KEY := "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
global GESTURE_SYS_HIDDEN_SHOWN := 1
global GESTURE_SYS_HIDDEN_MASKED := 2

; The settings area Explorer re-reads its view options on.
global GESTURE_SYS_SHELL_STATE_AREA := "ShellState"

; The shell namespace of "This PC", whose drive items carry the Eject verb.
global GESTURE_SYS_CSIDL_DRIVES := 17

; The windows that are the shell itself: closing them logs the user out or
; restarts Explorer, which "quit the active app" never means.
global GESTURE_SYS_SHELL_CLASSES := Map("Progman", true, "WorkerW", true,
	"Shell_TrayWnd", true, "Shell_SecondaryTrayWnd", true)

; The frame every packaged (UWP) app is drawn in. All of them belong to one
; shared ApplicationFrameHost.exe; the app itself runs in its own process.
global GESTURE_SYS_APP_FRAME_CLASS := "ApplicationFrameWindow"

; The desktop windows: their folder actions act on the Desktop folder.
global GESTURE_SYS_DESKTOP_CLASSES := Map("Progman", true, "WorkerW", true)

; The window class of an Explorer folder window.
global GESTURE_SYS_EXPLORER_CLASS := "CabinetWClass"

; SVSI_EDIT | SVSI_DESELECTOTHERS | SVSI_ENSUREVISIBLE | SVSI_FOCUSED: select
; the new file alone, scrolled into view, with its name ready to be typed.
global GESTURE_SYS_SVSI_RENAME := 0x1F

; How many "<name> (N).txt" candidates a new text file tries.
global GESTURE_SYS_NEW_FILE_ATTEMPTS := 100





; ======================================
; ======================================
; ======= 2/ Registration ==============
; ======================================
; ======================================

; Resolves the SystemControl the actions use: the suite passes a double.
_GestureSys(Sys) {
	return IsObject(Sys) ? Sys : SystemControl()
}

; Built in a helper rather than inline: a closure created in a loop would
; capture the loop variable, and every action would run the last one.
; @param {Object} Sys The SystemControl that defers it (a double in tests).
_GestureMakeSystemRunner(ActionId, ActionFn, Sys := 0) {
	global _LifecycleLatestTransition
	; Capture on each invocation: the factory itself is built once at boot.
	return (*) => _GestureSys(Sys).Defer(
		_GestureRunSystemAction.Bind(ActionId, ActionFn, _LifecycleLatestTransition))
}

; Runs one deferred system action. Its body runs after _GestureRunAction's
; containment has returned, so a failure is contained and logged here rather
; than escaping the timer thread into the global error handler.
_GestureRunSystemAction(ActionId, ActionFn, Transition) {
	global _LifecycleLatestTransition
	if A_IsSuspended || Transition != _LifecycleLatestTransition {
		LoggerInfo("gestures", "System action '{1}' was cancelled before its deferred execution: suspended or original lifecycle transition retired.", ActionId)
		return false
	}
	try {
		ActionFn.Call()
	} catch as Err {
		LoggerError("gestures", "System action '{1}' threw: {2}.", ActionId, Err.Message)
	}
}

; Only the native confirmed actions opt in to this explicit target port.
; Ordinary action extensions still receive their established zero arguments.
_GestureMakeConfirmedSystemRunner(ActionId, ActionFn) {
	return (Target, Sys) => _GestureScheduleConfirmedSystemAction(ActionId, ActionFn, Target, Sys)
}

_GestureScheduleConfirmedSystemAction(ActionId, ActionFn, Target, Sys) {
	global _LifecycleLatestTransition
	Transition := _LifecycleLatestTransition
	Sys := _GestureSys(Sys)
	try {
		Sys.Defer(_GestureRunConfirmedSystemAction.Bind(ActionId, ActionFn, Target, Sys, Transition))
		if IsObject(Target) && Target.HasOwnProp("ProcessLease")
			Target.ProcessLeaseDeferred := true
		return true
	} catch {
		_GestureReleaseProcessTarget(Target, Sys)
		throw
	}
}

; The second callback owns cleanup even when the ordinary runner refuses pause
; before invoking its action, or contains an exception from native validation.
_GestureRunConfirmedSystemAction(ActionId, ActionFn, Target, Sys, Transition) {
	try return _GestureRunSystemAction(ActionId,
		_GestureInvokeConfirmedSystemAction.Bind(ActionId, ActionFn, Target, Sys, Transition), Transition)
	finally _GestureReleaseProcessTarget(Target, Sys)
}

_GestureInvokeConfirmedSystemAction(ActionId, ActionFn, Target, Sys, Transition) {
	global _LifecycleLatestTransition
	if !_GestureConfirmedTargetIsLive(Target, Sys) {
		LoggerWarn("gestures", "Confirmed system action '{1}' was refused before execution: its original window target is no longer owned.", ActionId)
		return false
	}
	if A_IsSuspended || Transition != _LifecycleLatestTransition {
		LoggerInfo("gestures", "Confirmed system action '{1}' was cancelled after ownership validation: suspended or original lifecycle transition retired.", ActionId)
		return false
	}
	return ActionFn.Call(Sys, Target)
}
for _SysActionId, _SysActionFn in Map(
	"sleep_displays", GestureSysSleepDisplays,
	"toggle_dark_mode", GestureSysToggleDarkMode,
	"hidden_files_toggle", GestureSysToggleHiddenFiles,
	"mic_mute_toggle", GestureSysMicMuteToggle,
	"clear_clipboard", GestureSysClearClipboard,
	"center_mouse", GestureSysCenterMouse,
	"quit_frontmost_app", GestureSysQuitFrontmostApp,
	"force_quit_frontmost", GestureSysForceQuitFrontmost,
	"empty_trash", GestureSysEmptyTrash,
	"eject_all_disks", GestureSysEjectAllDisks,
	"unblock_file_selection", GestureSysUnblockFileSelection,
	"open_terminal_here", GestureSysOpenTerminalHere,
	"new_text_file_here", GestureSysNewTextFileHere) {
	_SysActionEntry := { Fn: _GestureMakeSystemRunner(_SysActionId, _SysActionFn) }
	if _SysActionId == "force_quit_frontmost" || _SysActionId == "unblock_file_selection"
		_SysActionEntry.ConfirmedFn := _GestureMakeConfirmedSystemRunner(_SysActionId, _SysActionFn)
	GESTURE_ACTIONS[_SysActionId] := _SysActionEntry
}

; Not deferred: Launch returns as soon as the shell accepted the target, and the
; binding id must reach the action to name its application.
GESTURE_ACTIONS["brightness_up"] := { Fn: (*) => ScreenBrightnessRequest("brightness_up") }
GESTURE_ACTIONS["brightness_down"] := { Fn: (*) => ScreenBrightnessRequest("brightness_down") }

GESTURE_ACTIONS["open_app"] := { Fn: (BindingId := "") => GestureSysOpenApp(BindingId) }





; ======================================
; ======================================
; ======= 3/ System State ==============
; ======================================
; ======================================

; Powers the monitors off, as their own sleep timeout does, once the keys that
; fired the action have had time to be released.
GestureSysSleepDisplays(Sys := 0) {
	global GESTURE_SYS_DISPLAY_SLEEP_DELAY_MS, _LifecycleLatestTransition
	Transition := _LifecycleLatestTransition
	Sys := _GestureSys(Sys)
	Sys.Defer(_GestureSysPowerOffDisplays.Bind(Sys, Transition), GESTURE_SYS_DISPLAY_SLEEP_DELAY_MS)
}

_GestureSysPowerOffDisplays(Sys, Transition) {
	global _LifecycleLatestTransition
	if A_IsSuspended || Transition != _LifecycleLatestTransition {
		LoggerInfo("gestures", "Display sleep was cancelled before its delayed execution: suspended or original lifecycle transition retired.")
		return false
	}
	global GESTURE_SYS_WM_SYSCOMMAND, GESTURE_SYS_SC_MONITORPOWER, GESTURE_SYS_MONITOR_OFF
	if Sys.PostBroadcast(GESTURE_SYS_WM_SYSCOMMAND, GESTURE_SYS_SC_MONITORPOWER, GESTURE_SYS_MONITOR_OFF)
		LoggerInfo("gestures", "Displays put to sleep.")
	else
		LoggerError("gestures", "The displays could not be put to sleep (PostMessage refused).")
}

; Switches apps and the system between the light and the dark theme, then
; tells the open windows to re-read it.
GestureSysToggleDarkMode(Sys := 0) {
	global GESTURE_SYS_PERSONALIZE_KEY, GESTURE_SYS_COLOR_SETTING_AREA, _LifecycleLatestTransition
	Transition := _LifecycleLatestTransition
	Sys := _GestureSys(Sys)
	try {
		Light := Sys.ReadDword(GESTURE_SYS_PERSONALIZE_KEY, "AppsUseLightTheme")
		; Absent is Windows' own default, the light theme.
		NewLight := (Light = "" || Light != 0) ? 0 : 1
		if A_IsSuspended || Transition != _LifecycleLatestTransition {
			LoggerInfo("gestures", "toggle_dark_mode was cancelled before its theme change: suspended or original lifecycle transition retired.")
			return false
		}
		Sys.WriteDword(GESTURE_SYS_PERSONALIZE_KEY, "AppsUseLightTheme", NewLight)
		Sys.WriteDword(GESTURE_SYS_PERSONALIZE_KEY, "SystemUsesLightTheme", NewLight)
		if !Sys.BroadcastSettingChange(GESTURE_SYS_COLOR_SETTING_AREA)
			LoggerWarn("gestures", "The theme changed but the open windows were not all told.")
		LoggerInfo("gestures", "Theme switched to {1}.", NewLight ? "light" : "dark")
	} catch as Err {
		LoggerError("gestures", "The theme could not be switched: {1}", Err.Message)
	}
}

; Shows the hidden files in Explorer, or hides them again, as its View menu does.
; Each open window is refreshed: Explorer keeps the old list until then.
GestureSysToggleHiddenFiles(Sys := 0) {
	global GESTURE_SYS_EXPLORER_KEY, GESTURE_SYS_HIDDEN_SHOWN, GESTURE_SYS_HIDDEN_MASKED, GESTURE_SYS_SHELL_STATE_AREA
	Sys := _GestureSys(Sys)
	try {
		Shown := Sys.ReadDword(GESTURE_SYS_EXPLORER_KEY, "Hidden") = GESTURE_SYS_HIDDEN_SHOWN
		Sys.WriteDword(GESTURE_SYS_EXPLORER_KEY, "Hidden", Shown ? GESTURE_SYS_HIDDEN_MASKED : GESTURE_SYS_HIDDEN_SHOWN)
		if !Sys.BroadcastSettingChange(GESTURE_SYS_SHELL_STATE_AREA)
			LoggerWarn("gestures", "hidden_files_toggle: the open windows were not all told.")
		LoggerInfo("gestures", Shown ? "Hidden files are hidden." : "Hidden files are shown.")
	} catch as Err {
		LoggerError("gestures", "The hidden files could not be shown or hidden: {1}", Err.Message)
		return false
	}
	; One window that closes meanwhile must not keep the next from refreshing.
	for Window in Sys.ShellApplication().Windows() {
		try Window.Refresh()
		catch as Err
			LoggerWarn("gestures", "hidden_files_toggle: one Explorer window was not refreshed: {1}", Err.Message)
	}
	return true
}

; Mutes the default microphone, or unmutes it.
GestureSysMicMuteToggle(Sys := 0) {
	global _LifecycleLatestTransition
	Transition := _LifecycleLatestTransition
	Sys := _GestureSys(Sys)
	try {
		Muted := !Sys.CaptureMuted()
		if A_IsSuspended || Transition != _LifecycleLatestTransition {
			LoggerInfo("gestures", "mic_mute_toggle was cancelled before its endpoint change: suspended or original lifecycle transition retired.")
			return false
		}
		Sys.SetCaptureMuted(Muted)
		LoggerInfo("gestures", Muted ? "Microphone muted." : "Microphone unmuted.")
	} catch as Err {
		LoggerError("gestures", "The microphone could not be toggled (no capture device?): {1}", Err.Message)
	}
}

GestureSysClearClipboard(Sys := 0) {
	Sys := _GestureSys(Sys)
	if !Sys.ClearClipboard() {
		LoggerError("gestures", "The clipboard could not be cleared.")
		return
	}
	LoggerInfo("gestures", "Clipboard cleared.")
}

; The centre of the monitor holding (X, Y).
; @param {Array} Monitors { Left, Top, Right, Bottom } rectangles.
; @returns {Object|String} { X, Y }, or "" when no monitor holds the point.
GestureSysMonitorCenter(X, Y, Monitors) {
	for Monitor in Monitors {
		if (X >= Monitor.Left && X < Monitor.Right && Y >= Monitor.Top && Y < Monitor.Bottom)
			return { X: (Monitor.Left + Monitor.Right) // 2, Y: (Monitor.Top + Monitor.Bottom) // 2 }
	}
	return ""
}

; Moves the pointer to the centre of the monitor it is on.
GestureSysCenterMouse(Sys := 0) {
	global _LifecycleLatestTransition
	Transition := _LifecycleLatestTransition
	Sys := _GestureSys(Sys)
	Position := Sys.MousePosition()
	Center := GestureSysMonitorCenter(Position.X, Position.Y, Sys.Monitors())
	if A_IsSuspended || Transition != _LifecycleLatestTransition {
		LoggerInfo("gestures", "center_mouse was cancelled before moving the pointer: suspended or original lifecycle transition retired.")
		return false
	}
	if !IsObject(Center) {
		LoggerError("gestures", "center_mouse: no monitor holds the pointer at {1},{2}.", Position.X, Position.Y)
		return
	}
	Sys.MoveMouse(Center.X, Center.Y)
	LoggerInfo("gestures", "Pointer centred at {1},{2}.", Center.X, Center.Y)
}





; ======================================
; ======================================
; ======= 4/ Applications ==============
; ======================================
; ======================================

; Opens the application stored for a binding: a program, a Start-menu
; shortcut, a packaged app (shell:AppsFolder\...) or any target the shell runs.
GestureSysOpenApp(BindingId := "", Sys := 0) {
	Owner := TapHoldNewOwner()
	Sys := _GestureSys(Sys)
	Value := GestureGetActionParameter(BindingId, "open_app")
	if !GestureAppParameterIsValid(Value) {
		LoggerWarn("gestures", "open_app ignored for binding '{1}': no valid application is stored.", BindingId)
		return
	}
	try {
		; A stored file or folder is one shell target. Passing it raw to Run
		; can execute an earlier executable prefix before the first space.
		IsPath := Sys.IsExistingFile(Value)
		if !IsPath && !RegExMatch(Value, '[*?"<>|]')
			IsPath := Sys.IsDirectory(Value)
		if A_IsSuspended || !TapHoldOwnerCurrent(Owner) {
			LoggerInfo("gestures", "open_app was cancelled after inspecting its target: paused or original owner retired.")
			return false
		}
		Target := IsPath ? '"' . Value . '"' : Value
		Sys.Launch(Target)
		LoggerInfo("gestures", "Opened the application '{1}'.", Value)
	} catch as Err {
		LoggerError("gestures", "The application '{1}' could not be opened: {2}", Value, Err.Message)
	}
}

; Why the active window's process must not be closed.
; @param {Object|String} Active { Hwnd, Pid, Class } or "".
; @param {Integer} OwnPid This script's process id.
; @returns {String} The reason, or "" when it may be closed.
GestureSysQuitRefusal(Active, OwnPid) {
	global GESTURE_SYS_SHELL_CLASSES
	if !IsObject(Active)
		return "there is no active window"
	if (Active.Pid = OwnPid)
		return "it is Ergoptia itself (use its Quit command)"
	if GESTURE_SYS_SHELL_CLASSES.Has(Active.Class)
		return "it is the Windows shell"
	return ""
}

; Whether the active window's process also owns windows that are not the
; active application's: the shell's explorer.exe owns the desktop and the
; taskbar (File Explorer folders run in it by default), and
; ApplicationFrameHost.exe owns the frame of every packaged app.
; @param {Object} Active { Hwnd, Pid, Class }.
; @param {Integer} ShellPid The desktop shell's process id (0 = none).
; @returns {Boolean}
GestureSysIsSharedHost(Active, ShellPid) {
	global GESTURE_SYS_APP_FRAME_CLASS
	return (ShellPid && Active.Pid = ShellPid) || (Active.Class = GESTURE_SYS_APP_FRAME_CLASS)
}

; Asks the active application to quit: WM_CLOSE to each of its windows, as
; their close buttons do, so it can still ask to save. In a shared host
; process only the active window is the application's, so only it is closed.
GestureSysQuitFrontmostApp(Sys := 0) {
	global _LifecycleLatestTransition
	Transition := _LifecycleLatestTransition
	Sys := _GestureSys(Sys)
	Active := Sys.ActiveWindow()
	Refusal := GestureSysQuitRefusal(Active, Sys.OwnPid())
	if (Refusal != "") {
		LoggerWarn("gestures", "quit_frontmost_app refused: {1}.", Refusal)
		return
	}
	if GestureSysIsSharedHost(Active, Sys.ShellPid()) {
		if A_IsSuspended || Transition != _LifecycleLatestTransition {
			LoggerInfo("gestures", "quit_frontmost_app was cancelled before its shared window close: suspended or original lifecycle transition retired.")
			return false
		}
		if Sys.PostClose(Active.Hwnd)
			LoggerInfo("gestures", "Asked the active window of shared process {1} to close.", Active.Pid)
		else
			LoggerError("gestures", "The active window of process {1} could not be asked to close.", Active.Pid)
		return
	}
	; PostClose returns the Win32 receipt without throwing: a refused WM_CLOSE
	; (an elevated target, a dead window) is counted here or it is never seen.
	Closed := 0
	Refused := 0
	for Hwnd in Sys.WindowsOfProcess(Active.Pid) {
		if A_IsSuspended || Transition != _LifecycleLatestTransition {
			LoggerInfo("gestures", "quit_frontmost_app was cancelled before a process window close: suspended or original lifecycle transition retired.")
			return false
		}
		if Sys.PostClose(Hwnd)
			Closed += 1
		else
			Refused += 1
	}
	if (Closed = 0 && Refused = 0) {
		LoggerWarn("gestures", "quit_frontmost_app: process {1} has no window to close.", Active.Pid)
		return false
	}
	if (Closed = 0) {
		LoggerError("gestures", "No window of process {1} could be asked to close ({2} refused).", Active.Pid, Refused)
		return false
	}
	if (Refused > 0) {
		LoggerWarn("gestures", "Asked process {1} to close {2} window(s); {3} refused.", Active.Pid, Closed, Refused)
		return false
	}
	LoggerInfo("gestures", "Asked process {1} to close its {2} window(s).", Active.Pid, Closed)
}

; The process force_quit_frontmost terminates for the active window.
; @param {Object|String} Active { Hwnd, Pid, Class } or "".
; @returns {Object} { Pid, Refusal }: Refusal is "" when Pid may be terminated.
GestureSysForceQuitTarget(Active, Sys) {
	global GESTURE_SYS_APP_FRAME_CLASS
	Refusal := GestureSysQuitRefusal(Active, Sys.OwnPid())
	if (Refusal != "")
		return { Pid: 0, Refusal: Refusal }
	if (Active.Pid = Sys.ShellPid())
		return { Pid: 0, Refusal: "its process also runs the desktop and the taskbar" }
	if (Active.Class != GESTURE_SYS_APP_FRAME_CLASS)
		return { Pid: Active.Pid, Refusal: "" }
	; Terminating the frame host would close every packaged app at once.
	AppPid := Sys.FramedAppPid(Active.Hwnd)
	if !AppPid
		return { Pid: 0, Refusal: "the packaged app behind its frame could not be found" }
	if (AppPid = Sys.OwnPid())
		return { Pid: 0, Refusal: "it is Ergoptia itself (use its Quit command)" }
	if (AppPid = Sys.ShellPid())
		return { Pid: 0, Refusal: "its process also runs the desktop and the taskbar" }
	return { Pid: AppPid, Refusal: "" }
}

; Terminates the active application at once, unsaved work included.
; @param {Object|Integer} Sys The SystemControl adapter, or 0 for the native one.
; @param {Object|Integer} ConfirmedTarget The approved window and TargetPid, or
;   0 for direct execution against the current foreground window.
GestureSysForceQuitFrontmost(Sys := 0, ConfirmedTarget := 0) {
	global _LifecycleLatestTransition
	Transition := _LifecycleLatestTransition
	Sys := _GestureSys(Sys)
	if IsObject(ConfirmedTarget) && (!ConfirmedTarget.HasOwnProp("TargetPid") || !ConfirmedTarget.HasOwnProp("ProcessLease")) {
		LoggerWarn("gestures", "force_quit_frontmost refused: a confirmed target requires its already-owned process lease.")
		return false
	}
	if IsObject(ConfirmedTarget) && !_GestureConfirmedTargetIsLive(ConfirmedTarget, Sys) {
		LoggerWarn("gestures", "force_quit_frontmost refused: its original window target is no longer owned.")
		return false
	}
	Target := GestureSysForceQuitTarget(IsObject(ConfirmedTarget) ? ConfirmedTarget : Sys.ActiveWindow(), Sys)
	if (Target.Refusal != "") {
		LoggerWarn("gestures", "force_quit_frontmost refused: {1}.", Target.Refusal)
		return
	}
	if IsObject(ConfirmedTarget) && Target.Pid != ConfirmedTarget.TargetPid {
		LoggerWarn("gestures", "force_quit_frontmost refused: the resolved process differs from its approved target.")
		return false
	}
	OwnsLease := !IsObject(ConfirmedTarget)
	Lease := OwnsLease ? Sys.AcquireProcessTarget(Target.Pid) : ConfirmedTarget.ProcessLease
	try {
		if !Sys.ProcessTargetIsLive(Lease) || (IsObject(ConfirmedTarget) && !_GestureConfirmedTargetIsLive(ConfirmedTarget, Sys)) {
			LoggerWarn("gestures", "force_quit_frontmost refused before termination: its original process target is no longer owned.")
			return false
		}
		if A_IsSuspended || Transition != _LifecycleLatestTransition {
			LoggerInfo("gestures", "force_quit_frontmost was cancelled before termination: suspended or original lifecycle transition retired.")
			return false
		}
		; The native handle remains bound to the acquired process object after exit;
		; a reused numeric PID can never acquire effect authority here.
		if Sys.TerminateProcessTarget(Lease)
			LoggerInfo("gestures", "Process {1} terminated.", Target.Pid)
		else
			LoggerError("gestures", "Process {1} could not be terminated.", Target.Pid)
	} finally {
		if OwnsLease
			Sys.ReleaseProcessTarget(Lease)
	}
}

; Empties the Recycle Bin of every drive. Confirmed by GestureInvokeAction.
; The worker stays asynchronous, but its exit is observed: a launch PID alone
; says nothing about whether the deletion later failed.
GestureSysEmptyTrash(Sys := 0) {
	global GESTURE_SYS_EMPTY_TRASH_SCRIPT
	Sys := _GestureSys(Sys)
	try {
		Started := Sys.SpawnObserved(ShellRunner_WinPsPath(),
			ShellRunner_WinPsArgs("-Command", GESTURE_SYS_EMPTY_TRASH_SCRIPT), _GestureSysEmptyTrashDone)
	} catch as Err {
		LoggerError("gestures", "The Recycle Bin could not be emptied: {1}", Err.Message)
		return false
	}
	if !Started {
		LoggerError("gestures", "The Recycle Bin could not be emptied: its PowerShell worker did not start.")
		return false
	}
	LoggerInfo("gestures", "Emptying the Recycle Bin.")
	return true
}

; Terminal observer of the Recycle Bin worker; its output carries stderr too.
_GestureSysEmptyTrashDone(ExitCode, Output := "", *) {
	if (ExitCode == 0) {
		LoggerInfo("gestures", "Recycle Bin emptied.")
		return
	}
	LoggerError("gestures", "The Recycle Bin could not be emptied: its PowerShell worker exited with {1}: {2}",
		ExitCode, Trim(Output, " `t`r`n"))
}

; Ejects every removable drive through its Eject verb, as Explorer does.
GestureSysEjectAllDisks(Sys := 0) {
	global GESTURE_SYS_CSIDL_DRIVES, _LifecycleLatestTransition
	Transition := _LifecycleLatestTransition
	Sys := _GestureSys(Sys)
	Letters := Sys.RemovableDrives()
	if A_IsSuspended || Transition != _LifecycleLatestTransition {
		LoggerInfo("gestures", "eject_all_disks was cancelled after its drive query: suspended or original lifecycle transition retired.")
		return false
	}
	if (Letters = "") {
		LoggerInfo("gestures", "eject_all_disks: no removable drive.")
		Notice := t("system_actions.no_disk_to_eject")
		if A_IsSuspended || Transition != _LifecycleLatestTransition {
			LoggerInfo("gestures", "eject_all_disks was cancelled before its notice: suspended or original lifecycle transition retired.")
			return
		}
		Sys.Notify(Notice)
		return
	}
	Computer := Sys.ShellApplication().Namespace(GESTURE_SYS_CSIDL_DRIVES)
	Ejected := 0
	for Letter in StrSplit(Letters) {
		try {
			if A_IsSuspended || Transition != _LifecycleLatestTransition {
				LoggerInfo("gestures", "eject_all_disks was cancelled before its next drive: suspended or original lifecycle transition retired.")
				return false
			}
			DriveItem := Computer.ParseName(Letter . ":\")
			if A_IsSuspended || Transition != _LifecycleLatestTransition {
				LoggerInfo("gestures", "eject_all_disks was cancelled before its drive ejection: suspended or original lifecycle transition retired.")
				return false
			}
			DriveItem.InvokeVerb("Eject")
			Ejected += 1
		} catch as Err {
			LoggerError("gestures", "Drive {1}: could not be ejected: {2}", Letter, Err.Message)
		}
	}
	LoggerInfo("gestures", "{1} removable drive(s) ejected.", Ejected)
}





; ======================================
; ======================================
; ======= 5/ Explorer ==================
; ======================================
; ======================================

; Whether a path names a file or folder a file operation can take: a drive
; path or a UNC share, not a shell namespace ("::{…}").
GestureSysIsFileSystemPath(Path) {
	return (Path is String) && RegExMatch(Path, "^(?:[A-Za-z]:\\|\\\\[^\\]+\\[^\\]+)") > 0
}

; The Shell.Application window of the tab an Explorer frame shows. Windows 11
; lists one window per tab, every one with the frame's HWND: only the tab's
; own shell browser window tells them apart.
; @param Windows Shell.Application.Windows(), or any enumerable of windows.
; @param {Integer} TabHwnd The frame's active tab, 0 for a frame without tabs.
; @param {Object} Sys The SystemControl that reads each window's tab.
; @returns {Object|String} The window, or "".
GestureSysExplorerWindowFor(Windows, Hwnd, TabHwnd := 0, Sys := 0) {
	for Window in Windows {
		if (Window.HWND != Hwnd)
			continue
		if (!TabHwnd || Sys.ExplorerTabOf(Window) = TabHwnd)
			return Window
	}
	return ""
}

; The paths of the items an Explorer window has selected.
; @returns {Array|String} The paths in selection order, or "" when one of the
;   items is virtual (the whole selection is then refused).
GestureSysExplorerSelectedPaths(Window) {
	Paths := []
	for Item in Window.Document.SelectedItems() {
		Path := Item.Path
		if !GestureSysIsFileSystemPath(Path)
			return ""
		Paths.Push(Path)
	}
	return Paths
}

; The folder an Explorer window shows.
; @returns {String} Its path, or "" for a virtual folder.
GestureSysExplorerFolderPath(Window) {
	Path := Window.Document.Folder.Self.Path
	return GestureSysIsFileSystemPath(Path) ? Path : ""
}

; The Explorer window the user acted on.
; @returns {Object|String} Its Shell.Application window, or "".
_GestureSysActiveExplorer(Sys, Active) {
	global GESTURE_SYS_EXPLORER_CLASS
	if !IsObject(Active) || (Active.Class != GESTURE_SYS_EXPLORER_CLASS)
		return ""
	return GestureSysExplorerWindowFor(Sys.ShellApplication().Windows(), Active.Hwnd,
		Sys.ActiveExplorerTab(Active.Hwnd), Sys)
}

; The folder of the active Explorer window, or the Desktop when the desktop
; itself is active.
; @returns {Object} { Folder, Window } — Folder "" when there is none.
_GestureSysActiveFolder(Sys) {
	global GESTURE_SYS_DESKTOP_CLASSES
	Active := Sys.ActiveWindow()
	if IsObject(Active) && GESTURE_SYS_DESKTOP_CLASSES.Has(Active.Class)
		return { Folder: A_Desktop, Window: "" }
	Window := _GestureSysActiveExplorer(Sys, Active)
	return { Folder: IsObject(Window) ? GestureSysExplorerFolderPath(Window) : "", Window: Window }
}

; Removes the Mark of the Web (the Zone.Identifier stream) from the selected
; files, and from every file inside a selected folder. Confirmed by
; GestureInvokeAction.
GestureSysUnblockFileSelection(Sys := 0, ConfirmedTarget := 0) {
	global _LifecycleLatestTransition
	Transition := _LifecycleLatestTransition
	Sys := _GestureSys(Sys)
	if IsObject(ConfirmedTarget) && !_GestureConfirmedTargetIsLive(ConfirmedTarget, Sys) {
		LoggerWarn("gestures", "unblock_file_selection refused: its original window target is no longer owned.")
		return false
	}
	Window := _GestureSysActiveExplorer(Sys, IsObject(ConfirmedTarget) ? ConfirmedTarget : Sys.ActiveWindow())
	Paths := IsObject(Window) ? GestureSysExplorerSelectedPaths(Window) : ""
	if A_IsSuspended || Transition != _LifecycleLatestTransition {
		LoggerInfo("gestures", "unblock_file_selection was cancelled after selection inspection: suspended or original lifecycle transition retired.")
		return false
	}
	if !(Paths is Array) || (Paths.Length = 0) {
		LoggerInfo("gestures", "unblock_file_selection: no file is selected in Explorer.")
		Notice := t("system_actions.no_file_selected")
		if A_IsSuspended || Transition != _LifecycleLatestTransition {
			LoggerInfo("gestures", "unblock_file_selection was cancelled before its selection notice: suspended or original lifecycle transition retired.")
			return false
		}
		Sys.Notify(Notice)
		return
	}
	if IsObject(ConfirmedTarget) && !_GestureConfirmedTargetIsLive(ConfirmedTarget, Sys) {
		LoggerWarn("gestures", "unblock_file_selection refused before mutation: its original window target is no longer owned.")
		return false
	}
	Removed := 0, Failed := 0
	for Path in Paths {
		Targets := [Path]
		if Sys.IsDirectory(Path) {
			Scan := Sys.EnumerateUnblockFiles(Path)
			Targets := Scan.Files
			Failed += Scan.Failed
		}
		for Target in Targets {
			if A_IsSuspended || Transition != _LifecycleLatestTransition {
				LoggerInfo("gestures", "unblock_file_selection was cancelled before file mutation: suspended or original lifecycle transition retired.")
				return false
			}
			Result := Sys.DeleteZoneIdentifier(Target)
			if (Result = "removed")
				Removed += 1
			else if (Result = "failed")
				Failed += 1
		}
	}
	if Failed
		LoggerError("gestures", "unblock_file_selection: {1} file(s) unblocked, {2} file(s) or folder(s) could not be processed.", Removed, Failed)
	else
		LoggerInfo("gestures", "unblock_file_selection: {1} file(s) unblocked.", Removed)
}

; Opens a terminal in the current Explorer folder: Windows Terminal when it is
; installed, the command prompt otherwise.
GestureSysOpenTerminalHere(Sys := 0) {
	global _LifecycleLatestTransition
	Transition := _LifecycleLatestTransition
	Sys := _GestureSys(Sys)
	Here := _GestureSysActiveFolder(Sys)
	if A_IsSuspended || Transition != _LifecycleLatestTransition {
		LoggerInfo("gestures", "open_terminal_here was cancelled after its folder query: suspended or original lifecycle transition retired.")
		return false
	}
	if (Here.Folder = "") {
		LoggerInfo("gestures", "open_terminal_here: no Explorer folder is active.")
		Notice := t("system_actions.no_folder")
		if A_IsSuspended || Transition != _LifecycleLatestTransition {
			LoggerInfo("gestures", "open_terminal_here was cancelled before its notice: suspended or original lifecycle transition retired.")
			return
		}
		Sys.Notify(Notice)
		return
	}
	Terminal := Sys.WindowsTerminalPath()
	if A_IsSuspended || Transition != _LifecycleLatestTransition {
		LoggerInfo("gestures", "open_terminal_here was cancelled before launching the terminal: suspended or original lifecycle transition retired.")
		return false
	}
	try {
		; "-d ." starts in the working directory, so the folder is never quoted
		; into a command line (a trailing backslash would escape the quote).
		Sys.Launch((Terminal != "") ? '"' . Terminal . '" -d .' : A_ComSpec, Here.Folder)
		LoggerInfo("gestures", "Terminal opened in '{1}'.", Here.Folder)
	} catch as Err {
		LoggerError("gestures", "The terminal could not be opened in '{1}': {2}", Here.Folder, Err.Message)
	}
}

; Creates an empty text file with a free name in a folder.
; @returns {String} The created path, or "" when none could be created.
GestureSysCreateTextFile(Folder, BaseName, Sys, Transition := unset) {
	global GESTURE_SYS_NEW_FILE_ATTEMPTS, _LifecycleLatestTransition
	if !IsSet(Transition)
		Transition := _LifecycleLatestTransition
	Loop GESTURE_SYS_NEW_FILE_ATTEMPTS {
		Path := RTrim(Folder, "\") . "\" . BaseName . (A_Index = 1 ? "" : " (" . A_Index . ")") . ".txt"
		if A_IsSuspended || Transition != _LifecycleLatestTransition {
			LoggerInfo("gestures", "new_text_file_here was cancelled before creating its file: suspended or original lifecycle transition retired.")
			return ""
		}
		Status := Sys.CreateNewFile(Path)
		if (Status = "created")
			return Path
		if (Status != "exists") {
			LoggerError("gestures", "The new text file '{1}' could not be created.", Path)
			return ""
		}
	}
	LoggerError("gestures", "All {1} new text files are taken in '{2}' — none created.", GESTURE_SYS_NEW_FILE_ATTEMPTS, Folder)
	return ""
}

; Creates an empty text file in the current Explorer folder and selects it
; with its name ready to be typed.
GestureSysNewTextFileHere(Sys := 0) {
	global GESTURE_SYS_SVSI_RENAME, _LifecycleLatestTransition
	Transition := _LifecycleLatestTransition
	Sys := _GestureSys(Sys)
	Here := _GestureSysActiveFolder(Sys)
	if A_IsSuspended || Transition != _LifecycleLatestTransition {
		LoggerInfo("gestures", "new_text_file_here was cancelled after its folder query: suspended or original lifecycle transition retired.")
		return false
	}
	if (Here.Folder = "") {
		LoggerInfo("gestures", "new_text_file_here: no Explorer folder is active.")
		Notice := t("system_actions.no_folder")
		if A_IsSuspended || Transition != _LifecycleLatestTransition {
			LoggerInfo("gestures", "new_text_file_here was cancelled before its notice: suspended or original lifecycle transition retired.")
			return
		}
		Sys.Notify(Notice)
		return
	}
	Path := GestureSysCreateTextFile(Here.Folder, t("system_actions.new_text_file_name"), Sys, Transition)
	if (Path = "")
		return
	LoggerInfo("gestures", "Created the text file '{1}'.", Path)
	if !IsObject(Here.Window)
		return
	SplitPath(Path, &Name)
	try {
		if A_IsSuspended || Transition != _LifecycleLatestTransition {
			LoggerInfo("gestures", "new_text_file_here was cancelled before preparing its rename: suspended or original lifecycle transition retired.")
			return false
		}
		Document := Here.Window.Document
		Folder := Document.Folder
		; Explorer may navigate while the native file creation or logging pumps.
		; A same-named item in its replacement folder is not the file we created.
		if StrCompare(Folder.Self.Path, Here.Folder, false) != 0 {
			LoggerInfo("gestures", "The created text file remains in its original folder; Explorer navigated before rename preparation.")
			return
		}
		Item := Folder.ParseName(Name)
		if !IsObject(Item) || StrCompare(Item.Path, Path, false) != 0 {
			LoggerWarn("gestures", "The created text file could not be identified exactly for Explorer rename preparation.")
			return
		}
		if A_IsSuspended || Transition != _LifecycleLatestTransition {
			LoggerInfo("gestures", "new_text_file_here was cancelled before selecting its created file: suspended or original lifecycle transition retired.")
			return false
		}
		Document.SelectItem(Item, GESTURE_SYS_SVSI_RENAME)
	} catch as Err {
		LoggerWarn("gestures", "The new text file exists but Explorer could not select it: {1}", Err.Message)
	}
}
