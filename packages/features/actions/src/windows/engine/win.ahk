; shortcuts/engine/win.ahk

; ==============================================================================
; MODULE: Shortcuts — Win-key Action Owners
; DESCRIPTION:
; The actions the Win chords shipped with and that have no home of their own:
; keep-awake simulation (activity_simulation), search/regedit/path navigation
; (copy_selected_path) and the Downloads opener (open_downloads). The chords
; themselves are keyboard slots (shortcuts.keyboard).
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 5/ WIN SHORTCUTS =======
; ================================
; ================================

; The jitter radius, the tick bounds and the return delay are the shared
; registry's [keep_awake], which macOS reads too.

; Origin captured at toggle-on; shared between Start and SimulateActivity
global AwakeOriginX := 0, AwakeOriginY := 0

; GetTickCount64 at the session's start: its length is the day's awake_ms.
global AwakeStartedTick := 0

; InputHook used to detect any real keypress while keep-awake is active
global AwakeInputHook := ""

StartActivitySimulation(*) {
		global ActivitySimulation, AwakeOriginX, AwakeOriginY, AwakeInputHook, AwakeStartedTick
		; Tray callbacks remain available while native Suspend is active. Refuse
		; a new session here because its timers and InputHook bypass Suspend.
		if A_IsSuspended
				return false
		if ActivitySimulation
				return true
		; A previous Stop refusal leaves the exact observer owned for retry. Never
		; overwrite that handle, or repeated sessions would leak native hooks.
		if IsObject(AwakeInputHook) and !AwakeStopCancellationHook() {
				LoggerError("shortcuts", "Keep-awake cannot restart while its prior keypress observer remains live.")
				return false
		}
		ActivitySimulation := True
		AwakeStartedTick := DllCall("GetTickCount64", "Int64")
		; Capture the current cursor position as the jitter origin
		Position := MCGetPos()
		AwakeOriginX := Position["x"], AwakeOriginY := Position["y"]
		; Reset the user-move baseline so the first tick never self-cancels
		SimulateActivity(True)
		SetTimer(SimulateActivity, AwakeNextTickMs())
		; Arm mouse-button cancel hooks
		; These arm the CANCELLATION paths — swallowing a failure silently would leave
		; keep-awake running with no way for the user to interrupt it (§5.3: never
		; swallow without at minimum a LoggerError).
		try {
				Hotkey("~*$LButton", AwakeCancelOnMouse, "On")
				Hotkey("~*$RButton", AwakeCancelOnMouse, "On")
				Hotkey("~*$MButton", AwakeCancelOnMouse, "On")
		} catch as Err {
				LoggerError("shortcuts", "Keep-awake mouse-cancel hook arming failed: {1}.", Err.Message)
				StopActivitySimulation(false)
				return false
		}
		; Suspend can arrive after a tray callback enters this function. Do not
		; arm a second cancellation mechanism after lifecycle teardown began.
		if A_IsSuspended {
				StopActivitySimulation(false)
				return false
		}
		; Start a fast timer to instantly detect if the user moves the mouse
		SetTimer(AwakeCheckMouseMoved, TimingsGet("keep_awake", "mouse_check_poll_ms"))
		; Use InputHook to detect any keypress -- does not conflict with other hotkeys
		try {
				AwakeInputHook := AwakeCreateCancellationHook()
				AwakeInputHook.Start()
		} catch as Err {
				LoggerError("shortcuts", "Keep-awake keypress-cancel InputHook arming failed: {1}.", Err.Message)
				StopActivitySimulation(false)
				return false
		}
		if A_IsSuspended {
				StopActivitySimulation(false)
				return false
		}
		LoggerInfo("shortcuts", "Keep-awake started.")
		try NotifierSend(t("keepawake.started"), Map("title", t("keepawake.title")))
		return true
}

; The next jitter tick, drawn between the shared [keep_awake] bounds.
AwakeNextTickMs() {
		return Random(TimingsGet("keep_awake", "tick_min_ms"), TimingsGet("keep_awake", "tick_max_ms"))
}

; The largest jitter offset per axis, and the move that marks the user's own
; mouse: the shared [keep_awake] jitter_px, an integer so Random draws whole
; pixels.
AwakeJitterPx() {
		return TimingsGet("keep_awake", "jitter_px")
}

; Credits a finished session to the day's awake_ms, as macOS and Linux do
; (maintainer decision KMD-3): a passive_period row of kind awake.
; @param StartedTick {Integer} GetTickCount64 at the session's start.
; @returns {Integer} True once the metrics owner accepted the session.
AwakeCreditSession(StartedTick) {
		DurationMs := Max(0, DllCall("GetTickCount64", "Int64") - StartedTick)
		if !IsSet(KL_RecordAwakeSession)
				return false
		try Credited := KL_RecordAwakeSession(DurationMs)
		catch as Err {
				LoggerWarn("shortcuts", "The keep-awake session was not credited to the metrics: {1}.", Err.Message)
				return false
		}
		if Credited != true
				LoggerWarn("shortcuts", "The keep-awake session was not credited to the metrics.")
		return Credited == true
}

; Ctrl+M: the anti-sleep mode runs the active preset, keep awake, automatic
; clicks or both (shortcuts/engine/auto_click.ahk); a second press stops both.
ToggleActivitySimulation(*) {
		global ActivitySimulation
		return AutoClickToggleMode(StartActivitySimulation, StopActivitySimulation, (*) => ActivitySimulation)
}

StopActivitySimulation(Notify := true) {
		global ActivitySimulation, AwakeInputHook, AwakeStartedTick
		; Ergopti_OnSuspendEnter calls this unconditionally on every pause so
		; keep-awake can never outlive a suspend ("pause = tout eteint"
		; invariant). Capture the prior state so the "stopped" toast below only
		; fires when keep-awake was actually running -- otherwise every single
		; pause (AltGr+Enter included) shows a false "antiveille desactive"
		; notification even when it was never turned on.
		WasActive := ActivitySimulation
		ActivitySimulation := False
		; Retire this session's queued cancellation before a successor starts.
		SetTimer(StopActivitySimulation, 0)
		SetTimer(SimulateActivity, 0)
		SetTimer(AwakeCheckMouseMoved, 0)
		SetTimer(AwakeReturnToOrigin, 0)
		; Disarm mouse-button cancel hooks
		try Hotkey("~*$LButton", AwakeCancelOnMouse, "Off")
		try Hotkey("~*$RButton", AwakeCancelOnMouse, "Off")
		try Hotkey("~*$MButton", AwakeCancelOnMouse, "Off")
		; Stop the keypress detector
		HookStopped := AwakeStopCancellationHook()
		if WasActive {
				LoggerInfo("shortcuts", "Keep-awake stopped.")
				AwakeCreditSession(AwakeStartedTick)
		}
		; One short notice for every end (toggle, user activity, pause), the same
		; key on the three OS (maintainer decision SNU-12, 21 November 2026).
		if WasActive and Notify
				try NotifierSend(t("shortcuts.keep_awake_ended"), Map("title", t("keepawake.title")))
		return HookStopped
}

AwakeStopCancellationHook() {
		global AwakeInputHook
		if !IsSet(AwakeInputHook) or !IsObject(AwakeInputHook)
				return true
		Hook := AwakeInputHook
		FailureMessage := ""
		PreviousCritical := Critical("On")
		try {
				try Hook.Stop()
				catch as Err
						FailureMessage := Err.Message
				if FailureMessage == "" and AwakeInputHook == Hook
						AwakeInputHook := ""
		} finally Critical(PreviousCritical)
		if FailureMessage != "" {
				LoggerError("shortcuts", "Could not stop the keep-awake keypress observer; cleanup ownership was retained: {1}.", FailureMessage)
				return false
		}
		return true
}

AwakeReturnToOrigin() {
		if A_IsSuspended
				return
		global ActivitySimulation, AwakeOriginX, AwakeOriginY
		if ActivitySimulation {
				MCSetPos(AwakeOriginX, AwakeOriginY)
		}
}

AwakeCheckMouseMoved() {
		if A_IsSuspended
				return
		global ActivitySimulation, AwakeOriginX, AwakeOriginY
		if not ActivitySimulation
				return
		Position := MCGetPos()
		CurX := Position["x"], CurY := Position["y"]
		JitterPx := AwakeJitterPx()
		if (Abs(CurX - AwakeOriginX) > JitterPx or Abs(CurY - AwakeOriginY) > JitterPx) {
				SetTimer(StopActivitySimulation, -1)
		}
}

AwakeCancelOnMouse(*) {
		if A_IsSuspended
				return
		global ActivitySimulation
		if ActivitySimulation {
				StopActivitySimulation()
		}
}

AwakeCancelOnKeypress(ih, arg1:="", arg2:="") {
		global ActivitySimulation, AwakeInputHook
		if !IsObject(ih) || ih != AwakeInputHook
				return
		if A_IsSuspended
				return
		; Ignore key presses with modifiers to prevent the trigger hotkey
		; from instantly deactivating the keep-awake mode silently.
		if Type(ih) == "InputHook" {
				if Type(arg1) == "Integer" and Type(arg2) == "Integer" and AwakeIsIgnoredModifierKey(arg1, arg2)
						return
				; A Kana-style layout's AltGr is neither Ctrl nor Alt.
				if GetKeyState("Ctrl") or GetKeyState("Alt") or GetKeyState("LWin") or GetKeyState("RWin")
						or GetKeyState(KS_AltGrKeyName())
						return
		}
		if ih == AwakeInputHook && ActivitySimulation {
				StopActivitySimulation()
		}
}

AwakeCreateCancellationHook() {
		; Keep cancellation observational: V preserves the triggering input, while
		; N is required for navigation and other non-text key notifications.
		Hook := InputHook("V L0 I")
		Hook.KeyOpt("{All}", "N")
		Hook.OnChar := AwakeCancelOnKeypress
		Hook.OnKeyDown := AwakeCancelOnKeypress
		return Hook
}

; The AltGr key is matched by scan code: a Kana-style layout gives it a
; virtual key other than VK_RMENU.
AwakeIsIgnoredModifierKey(VirtualKey, ScanCode) {
		return VirtualKey == GetKeyVK("Ctrl") or VirtualKey == GetKeyVK("Alt")
				or VirtualKey == GetKeyVK("LWin") or VirtualKey == GetKeyVK("RWin")
				or VirtualKey == GetKeyVK("LCtrl") or VirtualKey == GetKeyVK("RCtrl")
				or VirtualKey == GetKeyVK("LAlt") or VirtualKey == GetKeyVK("RAlt")
				or ScanCode == KS_AltGrScanCode()
}

SimulateActivity(ResetOnly := False) {
		if A_IsSuspended
				return
		global ActivitySimulation, AwakeOriginX, AwakeOriginY
		; LastX/LastY track where the cursor was after the previous synthetic move,
		; so we can distinguish a real user move from our own jitter.
		; Unset until a tick has moved the pointer: every number, -1 included, is a
		; position on a screen left of or above the primary one.
		static LastX, LastY

		if ResetOnly {
				LastX := unset
				return
		}

		if not ActivitySimulation {
				return
		}

		; If the cursor moved more than the jitter radius from where we left it,
		; the user touched the mouse or touchpad -- stop without moving again.
		JitterPx := AwakeJitterPx()
		Position := MCGetPos()
		CurX := Position["x"], CurY := Position["y"]
		if (IsSet(LastX) and (Abs(CurX - LastX) > JitterPx or Abs(CurY - LastY) > JitterPx)) {
				StopActivitySimulation()
				return
		}

		; Move to a random offset around the captured origin (+-JitterPx)
		OffX := Random(-JitterPx, JitterPx)
		OffY := Random(-JitterPx, JitterPx)
		MCSetPos(AwakeOriginX + OffX, AwakeOriginY + OffY)

		; Signal OS activity without a visible keystroke
		SendFinalResult("{VKFF}")

		; Record the jitter position so the next tick's user-move check is accurate
		LastX := AwakeOriginX + OffX
		LastY := AwakeOriginY + OffY

		; Return to origin via a separate one-shot timer -- avoids blocking the thread
		; with Sleep(), which would delay input-cancel detection by up to the return delay
		SetTimer(AwakeReturnToOrigin, -TimingsGet("keep_awake", "return_delay_ms"))

		; Re-schedule the next tick at a new random interval
		SetTimer(SimulateActivity, AwakeNextTickMs())
}


Search(*) {
		SearchInExplorer := WinActive("ahk_exe explorer.exe") != 0
		GetSelectionAsync((Text) => _SearchSelectionReady(Text, SearchInExplorer))
}

_SearchSelectionReady(Text, SearchInExplorer) {
		SelectedText := Trim(Text)
		; As on Linux, an empty selection opens nothing; the log says so,
		; so the shortcut never ends without a trace.
		if (SelectedText = "") {
				LoggerInfo("Search", "copy_selected_path: the selection is empty; nothing opened.")
				return
		}
		if SearchInExplorer {
				GetPath(SelectedText)
				return
		}
		SearchPath(SelectedText)
}

; Opens what the selection names, classified by shortcuts/engine/open_target.ahk
; (the rule the macOS and Linux drivers share): a URL, an IP address, a
; file or folder, a registry key, ms-settings: or shell:. Plain text is
; searched. A target that is recognised but cannot be opened (a path that
; does not exist, a bare file name) is reported, never searched instead:
; the user asked to open that thing.
; Only the native absence receipts allow trying a punctuation-stripped path.
_SearchPathStatus(Path) {
		try {
				Attributes := DllCall("Kernel32\GetFileAttributesW", "Str", Path, "UInt")
				if (Attributes != 0xFFFFFFFF)
						return "present"
				NativeError := A_LastError
				return (NativeError == 2 || NativeError == 3) ? "absent" : "error"
		} catch {
				return "error"
		}
}

SearchPath(SelectedText, LaunchFn := Run, ReportFn := _SearchReportUnopened, PathStatusFn := _SearchPathStatus) {
		Target := OpenTarget_Classify(SelectedText)
		Kind := Target["kind"]
		Value := Target["target"]
		if (Kind == "empty") {
				; A search address its shared value schema declaration refuses
				; throws before the launch and is logged below.
				try LaunchFn.Call(ValueCheckRequire(ConfigKey.SHORTCUTS_SEARCH_SEARCH_ENGINE,
						Features["shortcuts"][ConfigLeaf.SEARCH][ConfigLeaf.SEARCH_ENGINE]))
				catch as SearchError {
						LoggerWarn("Search", "Could not open search engine: {1}.", SearchError.Message)
				}
				return false
		}
		if (Kind == "search") {
				; Preserve the existing CRLF-to-space selection policy, then encode one component.
				Query := UriEncode(StrReplace(Value, "`r`n", " "))
				try LaunchFn.Call(ValueCheckRequire(ConfigKey.SHORTCUTS_SEARCH_SEARCH_ENGINE_URL_QUERY,
						Features["shortcuts"][ConfigLeaf.SEARCH][ConfigLeaf.SEARCH_ENGINE_URL_QUERY]) . Query)
				catch as SearchError {
						LoggerWarn("Search", "Could not open search URL: {1}.", SearchError.Message)
				}
				return false
		}
		LoggerStart("Search", "Opening the selected {1} '{2}'…", Kind, Value)
		if (Kind == "path") {
				if Target.Has("exact_path") {
						try Status := PathStatusFn.Call(Target["exact_path"])
						catch
								Status := "error"
						if (Status != "present" && Status != "absent") {
								ReportFn.Call("open_target.open_failed", Target["exact_path"], "exact selected path could not be inspected")
								return false
						}
						if (Status == "present")
								Value := Target["exact_path"]
				}
				if !FileExist(Value) {
						ReportFn.Call("open_target.missing_path", Value, "no file or folder exists at that path")
						return false
				}
				; Quoted, the whole path is one file for the shell: no part of a
				; selected path can become a program's arguments.
				try LaunchFn.Call('"' . Value . '"', , "Max")
				catch as SearchError {
						ReportFn.Call("open_target.open_failed", Value, SearchError.Message)
						return false
				}
		} else if (Kind == "registry") {
				try Jumped := RegJump(Value)
				catch as SearchError {
						ReportFn.Call("open_target.open_failed", Value, SearchError.Message)
						return false
				}
				if !Jumped {
						LoggerWarn("Search", "Registry navigation to '{1}' did not launch Regedit.", Value)
						return false
				}
		} else if (Kind == "url") {
				; The classifier admits no whitespace in a URL, so the shell
				; receives one target and no arguments.
				try LaunchFn.Call(Value)
				catch as SearchError {
						ReportFn.Call("open_target.open_failed", Value, SearchError.Message)
						return false
				}
		} else if (Kind == "file_name") {
				; Outside Explorer the selection carries no folder, and guessing
				; one would open a different file of the same name.
				ReportFn.Call("open_target.bare_file_name", Value, "a file name without its folder cannot be located")
				return false
		} else {
				ReportFn.Call("open_target.open_failed", Value, "unexpected target kind " . Kind)
				return false
		}
		LoggerSuccess("Search", "Handed the selected {1} '{2}' to the shell.", Kind, Value)
		return true
}

; Logs a recognised target that could not be opened and tells the user why.
; @param {String} MessageKey The locale key, whose %s receives the target.
; @param {String} Target The classified target.
; @param {String} Reason English detail for the log.
_SearchReportUnopened(MessageKey, Target, Reason) {
		LoggerError("Search", "Could not open '{1}': {2}.", Target, Reason)
		try NotifierSend(StrReplace(t(MessageKey), "%s", Target), Map("level", "error"))
		catch as Err {
				LoggerError("Search", "The notice for '{1}' could not be shown: {2}.", Target, Err.Message)
		}
}

; Open Regedit and navigate to RegPath.
; RegPath accepts both HKEY_LOCAL_MACHINE and HKLM formats.
RegJump(RegPath, CommitFn := _RegJumpCommit) {
		return CommitFn.Call(_RegJumpNormalizePath(RegPath), Reg_WriteString, WMExists, WMKill, Run)
}

; Search accepts roots and optional machine labels without regard to case.
; Strip that label before finding the root, then expand only its own span.
_RegJumpNormalizePath(RegPath) {
		RegPath := Trim(RegExReplace(RegPath, "i)^(?:Computer|Ordinateur)\\"), "\")
		RootKey := StrSplit(RegPath, "\")[1]
		KeyMap := Map(
				"HKCR", "HKEY_CLASSES_ROOT",
				"HKCU", "HKEY_CURRENT_USER",
				"HKLM", "HKEY_LOCAL_MACHINE",
				"HKU", "HKEY_USERS",
				"HKCC", "HKEY_CURRENT_CONFIG"
		)
		return KeyMap.Get(StrUpper(RootKey), RootKey) . SubStr(RegPath, StrLen(RootKey) + 1)
}

_RegJumpCommit(RegPath, WriteFn, ExistsFn, KillFn, RunFn) {
		global _SelectionCaptureNextId
		SelectionId := _SelectionCaptureNextId
		; Persist first so a refused registry write cannot destroy the user's
		; currently open Registry Editor session and then reopen a stale key.
		if !WriteFn.Call("HKCU\Software\Microsoft\Windows\CurrentVersion\Applets\Regedit",
				"LastKey", RegPath)
				throw Error("Regedit LastKey registry write was refused")
		if ExistsFn.Call("Registry Editor") && !KillFn.Call("Registry Editor")
				throw Error("existing Registry Editor window could not be closed")
		; WinKill pumps messages during its native window delay. A completed
		; close cannot authorize a new launch after pause or command revocation.
		if A_IsSuspended || _SelectionCaptureNextId != SelectionId {
				LoggerInfo("Search", "Registry navigation cancelled before launch: {1}.",
						A_IsSuspended ? "driver paused" : "selection command superseded")
				return false
		}
		RunFn.Call(ShellRunner_SystemProgramCommand("regedit.exe"))
		return true
}

GetPath(Path) {
		PathWithBackslash := Path
		PathWithSlash := StrReplace(Path, "\", "/")
		return _GetPathCopyFlow(PathWithSlash, PathWithBackslash,
				CB_Write, SetTimer, MsgBox, Sleep, ChangeButtonNames)
}

_GetPathCopyFlow(PathWithSlash, PathWithBackslash, WriteFn,
		ScheduleFn, PromptFn, SleepFn, RenameFn) {
		global _SelectionCaptureNextId
		SelectionId := _SelectionCaptureNextId
		if !_GetPathCopyCurrent(SelectionId)
				return false
		if !WriteFn.Call(PathWithSlash) {
				try LoggerWarn("shortcuts",
						"GetPath could not copy the slash-form path; success UI was suppressed.")
				return false
		}
		; One-shot timer (-50 ms): fires once only, so it auto-cancels even if the
		; MsgBox is dismissed before the timer tick, preventing an infinite loop.
		if !_GetPathCopyCurrent(SelectionId)
				return false
		ScheduleFn.Call(_GetPathRenameCurrent.Bind(SelectionId, RenameFn), -50)
		if !_GetPathCopyCurrent(SelectionId)
				return false
		; The shared locale strings use printf-style ``%s`` for cross-platform
		; compatibility with the Hammerspoon driver. AHK v2's Format() expects
		; ``{1}``-style placeholders and would leave ``%s`` verbatim, so the
		; substitution is done with StrReplace here.
		Result := PromptFn.Call(StrReplace(t("dialog.path_copy.msg_with_question"), "%s", PathWithSlash),
				t("dialog.path_copy.title"), "YesNo")
		; MsgBox pumps hotkeys: a pause or newer selection revokes this response.
		if !_GetPathCopyCurrent(SelectionId)
				return false
		if (Result == "No") {
				if !WriteFn.Call(PathWithBackslash) {
						try LoggerWarn("shortcuts",
								"GetPath could not copy the backslash-form path; success UI was suppressed.")
						return false
				}
				if !_GetPathCopyCurrent(SelectionId)
						return false
				SleepFn.Call(200)
				if !_GetPathCopyCurrent(SelectionId)
						return false
				PromptFn.Call(StrReplace(t("dialog.path_copy.msg_simple"), "%s", PathWithBackslash))
		}
		return true
}
_GetPathCopyCurrent(SelectionId) {
		global _SelectionCaptureNextId
		return !A_IsSuspended && _SelectionCaptureNextId == SelectionId
}

_GetPathRenameCurrent(SelectionId, RenameFn) {
		if !_GetPathCopyCurrent(SelectionId)
				return false
		return RenameFn.Call()
}

ChangeButtonNames() {
		return _ChangeButtonNamesWith(WMExists, WMActivate, ControlSetText)
}

_ChangeButtonNamesWith(ExistsFn, ActivateFn, SetTextFn) {
		Title := t("dialog.path_copy.title")
		if !ExistsFn.Call(Title)
				return false
		if !ActivateFn.Call(Title)
				return false
		try {
				SetTextFn.Call(t("dialog.path_copy.btn_quit"), "Button1")
				SetTextFn.Call(t("dialog.path_copy.btn_backslash"), "Button2")
				return true
		} catch as Err {
				; The MsgBox can close between any two window operations. This timer
				; is cosmetic, so retire the lost-window race without escalating it.
				try LoggerDebug("shortcuts",
						"Path-copy button rename stopped after the dialog closed: {1}.",
						Err.Message)
				return false
		}
}

; SpotlightMouseAt is defined in infra/spotlight.ahk and included globally before this module.

OpenDownloads(*) {
		try {
				return _OpenDownloadsWith(GetKnownFolderDownloads, Run)
		} catch as Err {
				LoggerError("Shortcuts", "OpenDownloads failed: {1}", Err.Message)
				try NotifierSend(t("notify.open_downloads_failed"), Map("level", "error"))
				return false
		}
}

; Explorer opens the current Shell-known path asynchronously, including a
; folder redirected by the user or by company policy.
_OpenDownloadsWith(ResolveFn, LaunchFn) {
		DownloadsPath := ResolveFn.Call()
		LaunchFn.Call(ShellRunner_SystemProgramCommand("explorer.exe", '"' . DownloadsPath . '"'))
		return true
}

; Converts a file:// URL (as returned by IE/Explorer LocationURL) to a
; standard Windows path. Returns "" if the URL is not a local file.
DOMPathToFilesystem(Url) {
		if (SubStr(Url, 1, 8) != "file:///") {
				return ""
		}
		Path := SubStr(Url, 9)
		Path := StrReplace(Path, "/", "\")
		; Decode percent-encoded characters (spaces, accents, ...)
		Path := UriDecode(Path)
		return Path
}

; The Downloads known-folder id is stable across display languages and
; profile relocation. The Shell owns both its path and the allocated string.
; @param CallFn {Func} Test seam for DllCall.
; @param Create {Boolean} Create the configured folder when it is missing, as
;   the Shell does for a writer; otherwise resolve the configured path even if
;   its directory is temporarily offline.
; @returns {String} The Downloads folder path.
GetKnownFolderDownloads(CallFn := DllCall, Create := false) {
		static KF_FLAG_CREATE := 0x8000, KF_FLAG_DONT_VERIFY := 0x4000
		FolderId := Buffer(16, 0)
		NumPut("UInt", 0x374DE290, "UShort", 0x123F, "UShort", 0x4565,
				"UInt", 0xC4396491, "UInt", 0x7B465E92, FolderId)
		PathSlot := Buffer(A_PtrSize, 0)
		Result := CallFn.Call("shell32\SHGetKnownFolderPath", "Ptr", FolderId,
				"UInt", Create ? KF_FLAG_CREATE : KF_FLAG_DONT_VERIFY, "Ptr", 0, "Ptr", PathSlot, "Int")
		PathPtr := NumGet(PathSlot, 0, "Ptr")
		try {
				if Result < 0
						throw Error(Format("Downloads known-folder lookup failed (HRESULT 0x{:08X}).", Result & 0xFFFFFFFF))
				if !PathPtr
						throw Error("Downloads known-folder lookup returned no path.")
				return StrGet(PathPtr, "UTF-16")
		} finally {
				if PathPtr
						CallFn.Call("ole32\CoTaskMemFree", "Ptr", PathPtr)
		}
}

; UriDecode is defined in core/text/engine/utils.ahk and visible globally.
