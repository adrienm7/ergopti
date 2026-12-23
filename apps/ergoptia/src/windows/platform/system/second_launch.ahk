; platform/system/second_launch.ahk

; ==============================================================================
; MODULE: Second Launch Native Adapter
; DESCRIPTION:
; Win32 facts about the process that owns the single-owner mutex, and the close
; request sent to it. core/lifecycle/engine/reload/second_launch.ahk decides.
;
; Runs before the bundle, the logger and every module global exist: it uses no
; other adapter's state, only hoisted functions and its own constants.
; ==============================================================================

#Requires AutoHotkey v2.0

; PROCESS_QUERY_LIMITED_INFORMATION: granted across integrity levels, so a
; driver running as administrator can still be identified.
global SECOND_LAUNCH_QUERY_LIMITED := 0x1000
global SECOND_LAUNCH_ERROR_ACCESS_DENIED := 5

; The session files a running driver may have published (driver_control.json
; `folders.windows` and `files.session`; the bundle that holds it is not
; extracted yet): the application's folder, then every former one, because a
; release of before a rename still writes there.
; @returns {Array}
SecondLaunch_SessionPaths() {
	Root := RTrim(EnvGet("LOCALAPPDATA"), "\/"), Paths := []
	for Folder in [AppDirsFolderName(), AppDirsMigrationFormerFolderNames()*]
		Paths.Push(Root . "\" . Folder . "\control\session.json")
	return Paths
}

; Identifies the running driver through the session files.
; @param Paths {Array}
; @returns {Map} The identified owner, or "refusal": the first file's reason
;     other than its absence.
SecondLaunch_Owner(Paths := SecondLaunch_SessionPaths()) {
	Refusal := "no_session"
	for Path in Paths {
		Owner := SecondLaunch_OwnerIn(Path)
		if Owner.Has("pid")
			return Owner
		if Refusal == "no_session"
			Refusal := Owner["refusal"]
	}
	return Map("refusal", Refusal)
}

; Identifies the driver one session file names. An identified owner carries a
; process handle, which keeps its id from being reused until it is closed.
; @param Path {String} The session file.
; @returns {Map} "pid", "handle" and "window", or "refusal".
SecondLaunch_OwnerIn(Path) {
	Text := "", Published := 0
	try {
		if FileExist(Path) && FileGetSize(Path) <= RegistryEarlyGet("ui", "session_file_max_bytes") {
			Published := SecondLaunch_FileWriteTime(Path)
			Text := FileRead(Path, "UTF-8")
		}
	} catch
		; The owner replaces the file while this reads it: the next look retries.
		return Map("refusal", "unreadable_session")
	Pid := SecondLaunch_SessionPid(Text)
	if !Pid
		return Map("refusal", Text == "" ? "no_session" : "malformed_session")
	Handle := PLC_OpenProcessHandle(Pid, SECOND_LAUNCH_QUERY_LIMITED)
	if !Handle
		return Map("refusal", "session_process_gone")
	Refusal := "unreadable_process", Window := 0
	try {
		Window := SecondLaunch_MainWindow(Pid, &Title)
		Image := SecondLaunch_ImagePath(Handle)
		Refusal := SecondLaunch_OwnerRefusal(Map(
			"own_session", SecondLaunch_WindowsSession(PLC_CurrentProcessIdStrict()),
			"session", SecondLaunch_WindowsSession(Pid),
			"created", SecondLaunch_CreationTime(Handle),
			"published", Published,
			"image", Image,
			"product", SecondLaunch_ProductName(Image),
			"title", Title))
	} catch {
		; It ended while it was being read: the next look retries.
		Refusal := "unreadable_process"
	} finally {
		if Refusal != ""
			PLC_CloseNativeHandle(Handle)
	}
	return Refusal == "" ? Map("pid", Pid, "handle", Handle, "window", Window) : Map("refusal", Refusal)
}

; Asks an identified driver for its ordinary exit, as closing its window does.
; @param Owner {Map} From SecondLaunch_Owner.
; @returns {String} "asked", "denied" (it runs with more rights) or "failed".
SecondLaunch_Ask(Owner) {
	static WM_CLOSE := 0x0010
	if DllCall("User32\PostMessageW", "Ptr", Owner["window"], "UInt", WM_CLOSE, "Ptr", 0, "Ptr", 0, "Int")
		return "asked"
	return A_LastError == SECOND_LAUNCH_ERROR_ACCESS_DENIED ? "denied" : "failed"
}

; A process's AutoHotkey main window, hidden or not. FindWindowEx rather than
; WinGetList: DetectHiddenWindows would become this script's default setting.
; @param Pid {Integer}
; @param Title {VarRef} Its title, "" when there is none.
; @returns {Integer} The window handle, 0 when there is none.
SecondLaunch_MainWindow(Pid, &Title) {
	Title := "", Window := 0
	while Window := DllCall("User32\FindWindowExW", "Ptr", 0, "Ptr", Window, "Str", "AutoHotkey", "Ptr", 0, "Ptr") {
		OwnerPid := 0
		DllCall("User32\GetWindowThreadProcessId", "Ptr", Window, "UInt*", &OwnerPid, "UInt")
		if OwnerPid != Pid
			continue
		; Read by the window manager, not by the process, which may be busy.
		Text := Buffer(65536, 0)
		DllCall("User32\InternalGetWindowText", "Ptr", Window, "Ptr", Text, "Int", 32767, "Int")
		Title := StrGet(Text, "UTF-16")
		return Window
	}
	return 0
}

; @returns {Integer} The Windows session of a process.
SecondLaunch_WindowsSession(Pid) {
	SessionId := 0
	if !DllCall("Kernel32\ProcessIdToSessionId", "UInt", Pid, "UInt*", &SessionId, "Int")
		throw OSError(A_LastError, -1, "ProcessIdToSessionId")
	return SessionId
}

; @returns {Integer} When a process started, as a UTC FILETIME.
SecondLaunch_CreationTime(Handle) {
	Times := Buffer(32, 0)
	if !DllCall("Kernel32\GetProcessTimes", "Ptr", Handle, "Ptr", Times, "Ptr", Times.Ptr + 8,
			"Ptr", Times.Ptr + 16, "Ptr", Times.Ptr + 24, "Int")
		throw OSError(A_LastError, -1, "GetProcessTimes")
	return NumGet(Times, 0, "Int64")
}

; @returns {Integer} When a file was last written, as a UTC FILETIME.
SecondLaunch_FileWriteTime(Path) {
	; WIN32_FILE_ATTRIBUTE_DATA: ftLastWriteTime follows the attributes and two times.
	Data := Buffer(36, 0)
	if !DllCall("Kernel32\GetFileAttributesExW", "Str", Path, "Int", 0, "Ptr", Data, "Int")
		throw OSError(A_LastError, -1, "GetFileAttributesExW")
	return NumGet(Data, 20, "Int64")
}

; @returns {String} The executable a process runs, under its current name.
SecondLaunch_ImagePath(Handle) {
	Size := 32767, Name := Buffer((Size + 1) * 2, 0)
	if !DllCall("Kernel32\QueryFullProcessImageNameW", "Ptr", Handle, "UInt", 0, "Ptr", Name, "UInt*", &Size, "Int")
		throw OSError(A_LastError, -1, "QueryFullProcessImageNameW")
	return StrGet(Name, Size, "UTF-16")
}

; @returns {String} The ProductName of an executable's version resource, "" without one.
SecondLaunch_ProductName(Path) {
	Size := DllCall("Version\GetFileVersionInfoSizeW", "Str", Path, "Ptr", 0, "UInt")
	if !Size
		return ""
	Info := Buffer(Size, 0), Value := 0, Length := 0
	if !DllCall("Version\GetFileVersionInfoW", "Str", Path, "UInt", 0, "UInt", Size, "Ptr", Info, "Int")
		return ""
	if !DllCall("Version\VerQueryValueW", "Ptr", Info, "Str", "\VarFileInfo\Translation", "Ptr*", &Value,
			"UInt*", &Length, "Int") || Length < 4
		return ""
	Block := Format("\StringFileInfo\{:04x}{:04x}\ProductName", NumGet(Value, 0, "UShort"), NumGet(Value, 2, "UShort"))
	if !DllCall("Version\VerQueryValueW", "Ptr", Info, "Str", Block, "Ptr*", &Value, "UInt*", &Length, "Int") || !Length
		return ""
	return StrGet(Value, "UTF-16")
}

; The takeover's ports for a mutex this process opened.
; @param MutexHandle {Integer}
; @returns {Map}
SecondLaunch_Ports(MutexHandle) {
	return Map(
		"wait", (Ms) => _SecondLaunchWait(MutexHandle, Ms),
		"owner", () => SecondLaunch_Owner(),
		"ask", SecondLaunch_Ask,
		"close", (Owner) => PLC_CloseNativeHandle(Owner["handle"]),
		"log", (Text) => _SecondLaunchLog("INFO", Text),
		"now", () => A_TickCount)
}

; One bounded wait. The messages it retrieves let a third launch of this same
; path close this one; the caller suspended the hotkeys, so no key runs here.
_SecondLaunchWait(MutexHandle, Ms) {
	Sleep(-1)
	return DllCall("Kernel32\WaitForSingleObject", "Ptr", MutexHandle, "UInt", Ms, "UInt")
}

; A log that cannot be written must not stop the takeover.
_SecondLaunchLog(Severity, Text) {
	try LoggerAppendBootstrapLine(Severity, "SecondLaunch", Text)
}

; Tells the user why this copy does not start.
; @param Reason {String} One of the SECOND_LAUNCH_* names.
; @param OfferRetry {Boolean} Whether to offer another try, for a launch that
;     leaves no driver behind it.
; @returns {Boolean} Whether the user asked for another try.
SecondLaunch_ShowRefusal(Reason, OfferRetry := false) {
	return Ui_MsgBox(SecondLaunchMessage(NativeSystemUiLanguageCode(), Reason), "",
		OfferRetry ? "RetryCancel Icon!" : "Icon!") == "Retry"
}

; Launches this copy again, as the user opening it would.
SecondLaunch_Relaunch() {
	Run(SecondLaunch_Command(A_IsCompiled, A_AhkPath, A_ScriptFullPath), A_InitialWorkingDir)
}

; The command line of an ordinary launch of this copy: it asks the owner to quit.
; @param IsCompiled {Boolean} A_IsCompiled.
; @param AhkPath {String} The interpreter, unused when compiled.
; @param ScriptPath {String} The script, or the compiled executable.
; @returns {String}
SecondLaunch_Command(IsCompiled, AhkPath, ScriptPath) {
	return (IsCompiled ? "" : '"' . AhkPath . '" ') . '"' . ScriptPath . '"'
}
