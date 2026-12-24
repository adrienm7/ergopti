; platform/system/control.ahk

; ==============================================================================
; MODULE: SystemControl Adapter (AutoHotkey)
; DESCRIPTION:
; The Win32, COM, registry and shell primitives the system actions
; (gestures/engine/system_actions.ahk) are built from: start a program, post
; a window message, broadcast a setting change, read and write a registry
; value, probe a registry key, name the script's session (the virtual desktop
; actions and the touchpad registry owner use these two), mute the default
; microphone, close a process, read the active window
; and the Explorer windows, create a file exclusively, delete a file's
; Zone.Identifier stream, read and set the display topology, move the pointer,
; and ask or tell the user.
;
; FEATURES & RATIONALE:
; 1. Thin on purpose: each method is one native call with the arguments the
;    module chose, so the module's suite pins the exact message numbers,
;    command lines and paths through a recording double of this class.
; 2. Launch() and SpawnObserved() do not wait for the program; the second
;    reports the worker's exit to a callback. Defer() only lets the hotkey or
;    gesture thread that dispatched an action return first: the deferred
;    action still runs on the script's one OS thread, so while a COM call or
;    BroadcastSettingChange waits (at most its timeout per window), remapped
;    keys queue behind it. Anything that can wait longer belongs in a process.
; 3. Failures are reported, never swallowed: a method either returns its
;    documented failure value or throws, and the module logs it.
; ==============================================================================




; ======================================
; ======================================
; ======= 1/ Win32 Identifiers =========
; ======================================
; ======================================

; The default capture endpoint: eCapture, eConsole (mmdeviceapi.h).
global SYSTEM_CONTROL_E_CAPTURE := 1
global SYSTEM_CONTROL_E_CONSOLE := 0
; CLSCTX_ALL, the context IMMDevice::Activate is asked for.
global SYSTEM_CONTROL_CLSCTX_ALL := 0x17
; SendMessageTimeout: skip a hung window instead of waiting on it.
global SYSTEM_CONTROL_SMTO_ABORTIFHUNG := 0x2
; How long one window may take to process a broadcast setting change.
global SYSTEM_CONTROL_BROADCAST_TIMEOUT_MS := 1000
; CreateFileW for an exclusive creation.
global SYSTEM_CONTROL_GENERIC_WRITE := 0x40000000
global SYSTEM_CONTROL_CREATE_NEW := 1
global SYSTEM_CONTROL_FILE_ATTRIBUTE_NORMAL := 0x80
global SYSTEM_CONTROL_ERROR_FILE_NOT_FOUND := 2
global SYSTEM_CONTROL_ERROR_PATH_NOT_FOUND := 3
global SYSTEM_CONTROL_ERROR_FILE_EXISTS := 80
global SYSTEM_CONTROL_ERROR_INVALID_NAME := 123
; RegOpenKeyExW: the predefined HKEY_CURRENT_USER handle and the least right
; that proves a key exists.
global SYSTEM_CONTROL_HKEY_CURRENT_USER := 0x80000001
global SYSTEM_CONTROL_KEY_QUERY_VALUE := 0x0001
; How long an activated window may take to come to the foreground.
global SYSTEM_CONTROL_ACTIVATE_WAIT_S := 1
; OpenProcess receives a process identifier as a native DWORD.
global SYSTEM_CONTROL_MAX_PROCESS_ID := 0xFFFFFFFF
; Least rights needed by a retained process target.
global SYSTEM_CONTROL_PROCESS_TERMINATE := 0x0001
global SYSTEM_CONTROL_PROCESS_QUERY_LIMITED_INFORMATION := 0x1000
global SYSTEM_CONTROL_SYNCHRONIZE := 0x00100000
global SYSTEM_CONTROL_WAIT_OBJECT_0 := 0
global SYSTEM_CONTROL_WAIT_TIMEOUT := 258
; QueryDisplayConfig (wingdi.h): every path Windows knows, and the topology of
; the current database entry.
global SYSTEM_CONTROL_QDC_ALL_PATHS := 0x1
global SYSTEM_CONTROL_QDC_DATABASE_CURRENT := 0x4
; SetDisplayConfig: apply at once; the topology flags equal the topology ids.
global SYSTEM_CONTROL_SDC_APPLY := 0x80
; Sizes of DISPLAYCONFIG_PATH_INFO and DISPLAYCONFIG_MODE_INFO, and the offsets
; in a path of its target's adapter LUID, id and targetAvailable.
global SYSTEM_CONTROL_DISPLAY_PATH_BYTES := 72
global SYSTEM_CONTROL_DISPLAY_MODE_BYTES := 64
global SYSTEM_CONTROL_DISPLAY_TARGET_ADAPTER_OFFSET := 20
global SYSTEM_CONTROL_DISPLAY_TARGET_ID_OFFSET := 28
global SYSTEM_CONTROL_DISPLAY_TARGET_AVAILABLE_OFFSET := 60
; The buffers are sized by one call and filled by the next: a display plugged in
; between them is answered with this status, and the sizes are read again.
global SYSTEM_CONTROL_ERROR_INSUFFICIENT_BUFFER := 122
global SYSTEM_CONTROL_DISPLAY_QUERY_ATTEMPTS := 3





; ======================================
; ======================================
; ======= 2/ Adapter ===================
; ======================================
; ======================================

class SystemControl {
	; Win32 launch and path APIs consume NUL-terminated text. Inspect original
	; counted units before any coercion can alias a different prefix target.
	static _ContainsNativeNul(Value) {
		if !(Value is String)
			return false
		loop StrLen(Value)
			if NumGet(StrPtr(Value), (A_Index - 1) * 2, "UShort") == 0
				return true
		return false
	}

	; Starts a program or opens a target without waiting for it.
	; @param {String} Target Command line, path or URI.
	; @param {String} WorkingDir Directory it starts in ("" = inherited).
	; @param {String} Options Run options ("Hide", "Max", …).
	; @returns {Integer} The process id (0 when the shell did not report one).
	; @throws {Error} When Windows refuses the launch or an argument contains NUL.
	Launch(Target, WorkingDir := "", Options := "") {
		for _, Argument in [Target, WorkingDir, Options]
			if SystemControl._ContainsNativeNul(Argument)
				throw ValueError("Shell launch arguments cannot contain an embedded NUL.", -1)
		Pid := 0
		Run(Target, WorkingDir, Options, &Pid)
		return Pid
	}

	; Starts a hidden worker without waiting for it, and observes its exit.
	; @param {String} Executable Absolute path of the program.
	; @param {Array} Args Its single-line arguments.
	; @param {Func} OnDone Called once with (ExitCode, Output) when it exits.
	; @returns {Boolean} Whether the worker started.
	SpawnObserved(Executable, Args, OnDone) {
		return ShellRunner_Spawn(Executable, Args, OnDone).start()
	}

	; Posts one message to every top-level window, without waiting.
	; @returns {Boolean} Whether PostMessage accepted it.
	PostBroadcast(Msg, WParam, LParam) {
		return DllCall("PostMessageW", "Ptr", 0xFFFF, "UInt", Msg, "UPtr", WParam, "Ptr", LParam, "Int") != 0
	}

	; Posts WM_CLOSE to one window, as its own close button does.
	; @returns {Boolean} Whether PostMessage accepted it.
	PostClose(Hwnd) {
		return DllCall("PostMessageW", "Ptr", Hwnd, "UInt", 0x0010, "UPtr", 0, "Ptr", 0, "Int") != 0
	}

	; Broadcasts WM_SETTINGCHANGE for one settings area ("ImmersiveColorSet").
	; @returns {Boolean} Whether the broadcast was delivered.
	BroadcastSettingChange(Area) {
		global SYSTEM_CONTROL_SMTO_ABORTIFHUNG, SYSTEM_CONTROL_BROADCAST_TIMEOUT_MS
		Result := 0
		return DllCall("SendMessageTimeoutW", "Ptr", 0xFFFF, "UInt", 0x001A, "UPtr", 0, "Str", Area,
			"UInt", SYSTEM_CONTROL_SMTO_ABORTIFHUNG, "UInt", SYSTEM_CONTROL_BROADCAST_TIMEOUT_MS,
			"UPtr*", &Result, "Ptr") != 0
	}

	; @returns {Integer|String} The DWORD value, or "" when it is absent.
	ReadDword(Key, Name) {
		return RegRead(Key, Name, "")
	}

	; @throws {OSError} When the value cannot be written.
	WriteDword(Key, Name, Value) {
		RegWrite(Value, "REG_DWORD", Key, Name)
	}

	; The capture endpoint CaptureMuted read, held until SetCaptureMuted writes
	; it: the default device can change between the two calls, and a toggle
	; that reads one microphone and writes another would mute the wrong one.
	_Capture := 0

	; Reads the default microphone's mute flag and pins that endpoint for the
	; SetCaptureMuted call that follows.
	; @returns {Boolean} Whether the default microphone is muted.
	; @throws {Error} When no capture device is present.
	CaptureMuted() {
		Muted := 0
		this._Capture := 0
		Volume := this._CaptureVolume()
		ComCall(15, Volume, "Int*", &Muted)
		this._Capture := Volume
		return Muted != 0
	}

	; Mutes or unmutes the microphone CaptureMuted read, or the current default
	; when none was read first. The pinned endpoint is released either way.
	; @throws {Error} When no capture device is present.
	SetCaptureMuted(Muted) {
		Volume := this._Capture ? this._Capture : this._CaptureVolume()
		this._Capture := 0
		ComCall(14, Volume, "Int", Muted ? 1 : 0, "Ptr", 0)
	}

	; The IAudioEndpointVolume of the default capture endpoint.
	_CaptureVolume() {
		global SYSTEM_CONTROL_E_CAPTURE, SYSTEM_CONTROL_E_CONSOLE, SYSTEM_CONTROL_CLSCTX_ALL
		static CLSID_MMDeviceEnumerator := "{BCDE0395-E52F-467C-8E3D-C4579291692E}"
		static IID_IMMDeviceEnumerator := "{A95664D2-9614-4F35-A746-DE8DB63617E6}"
		static IID_IAudioEndpointVolume := "{5CDF2C82-841E-4546-9722-0CF74078229A}"
		DeviceEnumerator := ComObject(CLSID_MMDeviceEnumerator, IID_IMMDeviceEnumerator)
		DevicePtr := 0
		ComCall(4, DeviceEnumerator, "Int", SYSTEM_CONTROL_E_CAPTURE, "Int", SYSTEM_CONTROL_E_CONSOLE, "Ptr*", &DevicePtr)
		Device := ComValue(13, DevicePtr)
		Iid := Buffer(16)
		DllCall("ole32\CLSIDFromString", "Str", IID_IAudioEndpointVolume, "Ptr", Iid, "HRESULT")
		VolumePtr := 0
		ComCall(3, Device, "Ptr", Iid, "UInt", SYSTEM_CONTROL_CLSCTX_ALL, "Ptr", 0, "Ptr*", &VolumePtr)
		return ComValue(13, VolumePtr)
	}

	; Terminates one process at once.
	; @returns {Boolean} Whether the process was closed.
	CloseProcess(Pid) {
		return ProcessClose(Pid) != 0
	}

	; Acquires one non-inheritable process capability before destructive approval.
	; @param {Integer} Pid The resolved positive DWORD process id; reused ids are never reopened.
	; @returns {Object} The retained native handle and its process id.
	; @throws {TypeError} When the PID is outside the native DWORD domain.
	; @throws {OSError} When Windows refuses the process access.
	AcquireProcessTarget(Pid) {
		global SYSTEM_CONTROL_PROCESS_TERMINATE, SYSTEM_CONTROL_PROCESS_QUERY_LIMITED_INFORMATION, SYSTEM_CONTROL_SYNCHRONIZE
		global SYSTEM_CONTROL_MAX_PROCESS_ID
		if !(Pid is Integer) || Pid <= 0 || Pid > SYSTEM_CONTROL_MAX_PROCESS_ID
			throw TypeError("A process target requires a positive DWORD PID.")
		Access := SYSTEM_CONTROL_PROCESS_TERMINATE | SYSTEM_CONTROL_PROCESS_QUERY_LIMITED_INFORMATION | SYSTEM_CONTROL_SYNCHRONIZE
		Handle := DllCall("Kernel32\OpenProcess", "UInt", Access, "Int", false, "UInt", Pid, "Ptr")
		if !Handle
			throw OSError(A_LastError, -1, "OpenProcess target")
		return { Handle: Handle, Pid: Pid }
	}

	; @returns {Boolean} Whether the retained process still runs.
	; @throws {OSError} When Windows cannot query its retained handle.
	ProcessTargetIsLive(Lease) {
		global SYSTEM_CONTROL_WAIT_OBJECT_0, SYSTEM_CONTROL_WAIT_TIMEOUT
		if !IsObject(Lease) || !Lease.HasOwnProp("Handle") || !Lease.Handle
			return false
		Status := DllCall("Kernel32\WaitForSingleObject", "Ptr", Lease.Handle, "UInt", 0, "UInt")
		if Status == SYSTEM_CONTROL_WAIT_OBJECT_0
			return false
		if Status != SYSTEM_CONTROL_WAIT_TIMEOUT
			throw OSError(A_LastError, -1, "WaitForSingleObject target")
		return true
	}

	; Terminates only the exact retained process object, never a numeric lookup.
	; @returns {Boolean} Whether native termination accepted this process handle.
	TerminateProcessTarget(Lease) {
		if !IsObject(Lease) || !Lease.HasOwnProp("Handle") || !Lease.Handle
			throw ValueError("The process target has already been released.")
		return DllCall("Kernel32\TerminateProcess", "Ptr", Lease.Handle, "UInt", 1, "Int") != 0
	}

	; Releases the capability once; this cleanup also runs during suspension.
	; @throws {OSError} When native handle cleanup fails.
	ReleaseProcessTarget(Lease) {
		PreviousCritical := Critical("On")
		try {
			if !IsObject(Lease) || !Lease.HasOwnProp("Handle") || !Lease.Handle
				return
			Handle := Lease.Handle
			Lease.Handle := 0
		} finally Critical(PreviousCritical)
		if !DllCall("Kernel32\CloseHandle", "Ptr", Handle, "Int")
			throw OSError(A_LastError, -1, "CloseHandle process target")
	}

	; @returns {Integer} This script's own process id.
	OwnPid() {
		return DllCall("GetCurrentProcessId", "UInt")
	}

	; @returns {Integer} The Remote Desktop Services session this script runs
	;   in, which names the per-session registry keys Explorer keeps.
	; @throws {OSError} When Windows does not report the session.
	SessionId() {
		Session := 0
		if !DllCall("ProcessIdToSessionId", "UInt", this.OwnPid(), "UInt*", &Session)
			throw OSError(A_LastError, -1, "ProcessIdToSessionId")
		return Session
	}

	; Strictly probes a key under HKEY_CURRENT_USER: only "not found" means
	; absent. A key that exists but cannot be opened is an error, never a
	; missing key, so a caller cannot mistake a refusal for an empty key.
	; @param {String} SubKey Key path below HKEY_CURRENT_USER.
	; @returns {Boolean} True when the key exists.
	; @throws {OSError} On any other failure to open the key.
	CurrentUserKeyExists(SubKey) {
		global SYSTEM_CONTROL_HKEY_CURRENT_USER, SYSTEM_CONTROL_KEY_QUERY_VALUE
		global SYSTEM_CONTROL_ERROR_FILE_NOT_FOUND, SYSTEM_CONTROL_ERROR_PATH_NOT_FOUND
		Handle := 0
		Status := DllCall("Advapi32\RegOpenKeyExW", "Ptr", SYSTEM_CONTROL_HKEY_CURRENT_USER,
			"WStr", SubKey, "UInt", 0, "UInt", SYSTEM_CONTROL_KEY_QUERY_VALUE, "PtrP", &Handle, "UInt")
		if (Status == 0) {
			DllCall("Advapi32\RegCloseKey", "Ptr", Handle, "UInt")
			return true
		}
		if (Status == SYSTEM_CONTROL_ERROR_FILE_NOT_FOUND || Status == SYSTEM_CONTROL_ERROR_PATH_NOT_FOUND)
			return false
		throw OSError(Status, -1, "HKEY_CURRENT_USER\" . SubKey . " could not be opened.")
	}

	; @returns {Object|String} { Hwnd, Pid, Class } of the active window, or "".
	ActiveWindow() {
		Hwnd := WinExist("A")
		if !Hwnd
			return ""
		; A menu, a tooltip or a quitting app can close between the reads: it is
		; then no longer the active window, and there is none to report.
		try
			return { Hwnd: Hwnd, Pid: WinGetPID(Hwnd), Class: WinGetClass(Hwnd) }
		catch TargetError
			return ""
	}

	; Reads exactly one window, including a hidden one, without choosing a new
	; foreground target. HWND, process and class are the available Win32 receipt;
	; they do not claim an unavailable unique window-generation identity.
	; @param {Integer} Hwnd The admitted window handle, 0 when no window was read.
	; @returns {Object|String} Detached { Hwnd, Pid, Class }, or "" when absent.
	WindowSnapshot(Hwnd) {
		if !(Hwnd is Integer)
			throw TypeError("A window snapshot requires an integer HWND.")
		if !Hwnd || !DllCall("IsWindow", "Ptr", Hwnd, "Int")
			return ""
		PreviousHidden := DetectHiddenWindows(true)
		try {
			Pid := WinGetPID("ahk_id " . Hwnd)
			ClassName := WinGetClass("ahk_id " . Hwnd)
			if !DllCall("IsWindow", "Ptr", Hwnd, "Int")
				return ""
			return { Hwnd: Hwnd, Pid: Pid, Class: ClassName }
		} catch TargetError {
			return ""
		} finally DetectHiddenWindows(PreviousHidden)
	}
	; @returns {Integer} The process id of the desktop shell, whose explorer.exe
	;   owns the desktop and the taskbar, or 0 when no shell is running.
	ShellPid() {
		Hwnd := DllCall("GetShellWindow", "Ptr")
		return Hwnd ? this._WindowPid(Hwnd) : 0
	}

	; The process of the packaged app an ApplicationFrameWindow frames: its
	; Windows.UI.Core.CoreWindow child is the only child owned by another
	; process than the shared ApplicationFrameHost.exe.
	; @returns {Integer} The app's process id, or 0 when the frame holds none (a
	;   minimized or suspended app takes its CoreWindow out of the frame).
	FramedAppPid(FrameHwnd) {
		FramePid := this._WindowPid(FrameHwnd)
		for Child in WinGetControlsHwnd("ahk_id " . FrameHwnd) {
			Pid := this._WindowPid(Child)
			if (Pid && Pid != FramePid)
				return Pid
		}
		return 0
	}

	; @returns {Integer} The process id owning a window or control, 0 if none.
	_WindowPid(Hwnd) {
		Pid := 0
		DllCall("GetWindowThreadProcessId", "Ptr", Hwnd, "UInt*", &Pid, "UInt")
		return Pid
	}

	; @returns {Array} The visible top-level windows of one process.
	WindowsOfProcess(Pid) {
		return WinGetList("ahk_pid " . Pid)
	}

	; Brings one window back to the foreground, waiting briefly for it.
	; @returns {Boolean} Whether it is active.
	Activate(Hwnd) {
		global SYSTEM_CONTROL_ACTIVATE_WAIT_S
		if !WinExist("ahk_id " . Hwnd)
			return false
		WinActivate("ahk_id " . Hwnd)
		return WinWaitActive("ahk_id " . Hwnd, , SYSTEM_CONTROL_ACTIVATE_WAIT_S) != 0
	}

	; @returns {ComObject} The Shell.Application automation object.
	ShellApplication() {
		return ComObject("Shell.Application")
	}

	; The active tab of an Explorer frame: the topmost ShellTabWindowClass child
	; (the inactive tabs are hidden below it).
	; @returns {Integer} Its HWND, or 0 for an Explorer without tabs.
	ActiveExplorerTab(FrameHwnd) {
		; A frame without that control is an Explorer from before tabs, whose one
		; Shell.Application window is matched by the frame's HWND alone.
		try
			return ControlGetHwnd("ShellTabWindowClass1", FrameHwnd)
		catch TargetError
			return 0
	}

	; The tab one Shell.Application window draws in, from its IShellBrowser
	; (IOleWindow::GetWindow).
	; @returns {Integer} The tab's HWND.
	ExplorerTabOf(Window) {
		static IID_IShellBrowser := "{000214E2-0000-0000-C000-000000000046}"
		Browser := ComObjQuery(Window, IID_IShellBrowser, IID_IShellBrowser)
		Tab := 0
		ComCall(3, Browser, "Ptr*", &Tab)
		return Tab
	}

	; @returns {String} The letters of the removable drives, e.g. "EF".
	RemovableDrives() {
		return DriveGetList("REMOVABLE")
	}

	; Deletes a file's Zone.Identifier stream (its Mark of the Web).
	; @returns {String} "removed", "absent" or "failed".
	DeleteZoneIdentifier(Path) {
		global SYSTEM_CONTROL_ERROR_FILE_NOT_FOUND
		; Inspect the selected entry itself before touching its stream. A selected
		; file symlink is an incomplete operation, not an absent target stream.
		; This remains a cooperative pathname check, not an identity lease.
		Attributes := DllCall("Kernel32\GetFileAttributesW", "Str", Path, "UInt")
		if Attributes == 0xFFFFFFFF
			return (A_LastError = SYSTEM_CONTROL_ERROR_FILE_NOT_FOUND) ? "absent" : "failed"
		if Attributes & 0x400 ; FILE_ATTRIBUTE_REPARSE_POINT
			return "failed"
		if DllCall("DeleteFileW", "Str", Path . ":Zone.Identifier", "Int")
			return "removed"
		return (A_LastError = SYSTEM_CONTROL_ERROR_FILE_NOT_FOUND) ? "absent" : "failed"
	}

	; The security zone a file's Zone.Identifier stream (its Mark of the Web)
	; records: 3 for the internet and 4 for an untrusted site are the zones
	; whose unsigned scripts the RemoteSigned execution policy refuses.
	; @returns {Integer} The ZoneId, or 0 when the file carries no zone (a
	;   file system without streams, such as FAT, reports an invalid name).
	ZoneId(Path) {
		global SYSTEM_CONTROL_ERROR_FILE_NOT_FOUND, SYSTEM_CONTROL_ERROR_INVALID_NAME
		try Stream := FileOpen(Path . ":Zone.Identifier", "r", "UTF-8")
		catch OSError as Err {
			if (Err.Number = SYSTEM_CONTROL_ERROR_FILE_NOT_FOUND
					|| Err.Number = SYSTEM_CONTROL_ERROR_INVALID_NAME)
				return 0
			throw
		}
		try Text := Stream.Read(4096)
		finally Stream.Close()
		return RegExMatch(Text, "im)^ZoneId=(\d+)\s*$", &Match) ? Integer(Match[1]) : 0
	}

	; Creates an empty file only when no file has that name.
	; @returns {String} "created", "exists" or "failed".
	CreateNewFile(Path) {
		global SYSTEM_CONTROL_GENERIC_WRITE, SYSTEM_CONTROL_CREATE_NEW
		global SYSTEM_CONTROL_FILE_ATTRIBUTE_NORMAL, SYSTEM_CONTROL_ERROR_FILE_EXISTS
		Handle := DllCall("CreateFileW", "Str", Path, "UInt", SYSTEM_CONTROL_GENERIC_WRITE, "UInt", 0,
			"Ptr", 0, "UInt", SYSTEM_CONTROL_CREATE_NEW, "UInt", SYSTEM_CONTROL_FILE_ATTRIBUTE_NORMAL, "Ptr", 0, "Ptr")
		if (Handle = -1)
			return (A_LastError = SYSTEM_CONTROL_ERROR_FILE_EXISTS) ? "exists" : "failed"
		DllCall("CloseHandle", "Ptr", Handle)
		return "created"
	}

	; @returns {Boolean} Whether Path is a directory.
	IsDirectory(Path) {
		if SystemControl._ContainsNativeNul(Path)
			return false
		return InStr(FileExist(Path), "D") > 0
	}

	; True only when the whole value names an existing file. Wildcards and
	; command-line quoting cannot be literal Windows file-name characters.
	IsExistingFile(Path) {
		if !(Path is String) || Path == "" || SystemControl._ContainsNativeNul(Path)
				|| RegExMatch(Path, '[*?"<>|]')
			return false
		Attributes := FileExist(Path)
		return Attributes != "" && !InStr(Attributes, "D")
	}

	; @returns {Array} Every file below a directory, recursively.
	FilesUnder(Dir) {
		Files := []
		Loop Files, Dir . "\*", "FR"
			Files.Push(A_LoopFileFullPath)
		return Files
	}

	; Enumerate only ordinary entries for the confirmed unblock action. This is
	; a cooperative pathname walk: a component may still be replaced concurrently.
	; Every skipped reparse point, native enumeration failure or bound exhaustion
	; is reported, while files already enumerated remain available to the caller.
	; At most 65536 entries and 4 Mi UTF-16 path units are retained/visited.
	EnumerateUnblockFiles(Dir, MaxEntries := 65536, MaxPathUnits := 4194304) {
		Files := [], Pending := [Dir], Failed := 0, Entries := 0, Units := StrLen(Dir)
		if MaxEntries < 1 || MaxPathUnits < Units
			return { Files: Files, Failed: 1 }
		Exhausted := false
		while Pending.Length && !Exhausted {
			Current := Pending.Pop(), Data := Buffer(592, 0)
			; FindFirstFileW inspects children, so it cannot reject a selected root
			; that is itself a junction. Recheck each queued directory before entry;
			; descendants may also have changed since their enumeration receipt.
			Attributes := DllCall("Kernel32\GetFileAttributesW", "Str", Current, "UInt")
			if Attributes == 0xFFFFFFFF || !(Attributes & 0x10) || (Attributes & 0x400) {
				Failed += 1
				continue
			}
			FindHandle := DllCall("Kernel32\FindFirstFileW", "Str", RTrim(Current, "\/") . "\*", "Ptr", Data, "Ptr")
			if FindHandle == -1 {
				; No matches is a valid empty directory; all other failures are incomplete.
				if A_LastError != 2
					Failed += 1
				continue
			}
			try {
				loop {
					Name := StrGet(Data.Ptr + 44, "UTF-16")
					if Name != "." && Name != ".." {
						Entries += 1
						Path := RTrim(Current, "\/") . "\" . Name
						Units += StrLen(Path)
						if Entries > MaxEntries || Units > MaxPathUnits {
							Failed += 1, Exhausted := true
							break
						}
						Attributes := NumGet(Data, 0, "UInt")
						if Attributes & 0x400 ; FILE_ATTRIBUTE_REPARSE_POINT
							Failed += 1
						else if Attributes & 0x10 ; FILE_ATTRIBUTE_DIRECTORY
							Pending.Push(Path)
						else
							Files.Push(Path)
					}
					if !DllCall("Kernel32\FindNextFileW", "Ptr", FindHandle, "Ptr", Data, "Int") {
						if A_LastError != 18 ; ERROR_NO_MORE_FILES
							Failed += 1
						break
					}
				}
			} finally {
				if !DllCall("Kernel32\FindClose", "Ptr", FindHandle, "Int")
					Failed += 1
			}
		}
		return { Files: Files, Failed: Failed }
	}

	; @returns {String} The Windows Terminal alias, or "" when it is not installed.
	WindowsTerminalPath() {
		Path := EnvGet("LOCALAPPDATA") . "\Microsoft\WindowsApps\wt.exe"
		return FileExist(Path) ? Path : ""
	}

	; @returns {Object} { X, Y } of the pointer, in screen coordinates.
	MousePosition() {
		CoordMode("Mouse", "Screen")
		MouseGetPos(&X, &Y)
		return { X: X, Y: Y }
	}

	; @returns {Array} { Left, Top, Right, Bottom } of each monitor.
	Monitors() {
		Monitors := []
		Loop MonitorGetCount() {
			MonitorGet(A_Index, &Left, &Top, &Right, &Bottom)
			Monitors.Push({ Left: Left, Top: Top, Right: Right, Bottom: Bottom })
		}
		return Monitors
	}

	; One call into User32's display configuration API: the seam the suite answers.
	; @returns {Integer} The Win32 status (0 is success).
	DisplayConfigCall(Name, Args*) {
		Args.Push("Int")
		return DllCall("User32\" . Name, Args*)
	}

	; Reads one view of the display configuration.
	; @param {Integer} Flags The QDC_* view.
	; @returns {Object} { Paths: Buffer, Count, Topology }; Topology is only
	;     meaningful for QDC_DATABASE_CURRENT, the one view allowed to ask for it.
	; @throws {OSError} When Windows refuses, or the buffers never fit.
	_DisplayConfigRead(Flags) {
		global SYSTEM_CONTROL_QDC_DATABASE_CURRENT, SYSTEM_CONTROL_ERROR_INSUFFICIENT_BUFFER
		global SYSTEM_CONTROL_DISPLAY_QUERY_ATTEMPTS, SYSTEM_CONTROL_DISPLAY_PATH_BYTES
		global SYSTEM_CONTROL_DISPLAY_MODE_BYTES
		Status := SYSTEM_CONTROL_ERROR_INSUFFICIENT_BUFFER
		Loop SYSTEM_CONTROL_DISPLAY_QUERY_ATTEMPTS {
			Counts := Buffer(8, 0)
			Status := this.DisplayConfigCall("GetDisplayConfigBufferSizes", "UInt", Flags,
				"Ptr", Counts.Ptr, "Ptr", Counts.Ptr + 4)
			if (Status != 0)
				throw OSError(Status, "GetDisplayConfigBufferSizes")
			Paths := Buffer(Max(1, NumGet(Counts, 0, "UInt")) * SYSTEM_CONTROL_DISPLAY_PATH_BYTES, 0)
			Modes := Buffer(Max(1, NumGet(Counts, 4, "UInt")) * SYSTEM_CONTROL_DISPLAY_MODE_BYTES, 0)
			Topology := Buffer(4, 0)
			Status := this.DisplayConfigCall("QueryDisplayConfig", "UInt", Flags,
				"Ptr", Counts.Ptr, "Ptr", Paths.Ptr, "Ptr", Counts.Ptr + 4, "Ptr", Modes.Ptr,
				"Ptr", (Flags = SYSTEM_CONTROL_QDC_DATABASE_CURRENT) ? Topology.Ptr : 0)
			if (Status = 0)
				return { Paths: Paths, Count: NumGet(Counts, 0, "UInt"), Topology: NumGet(Topology, 0, "UInt") }
			if (Status != SYSTEM_CONTROL_ERROR_INSUFFICIENT_BUFFER)
				throw OSError(Status, "QueryDisplayConfig")
		}
		throw OSError(Status, "QueryDisplayConfig")
	}

	; @returns {Integer} The current DISPLAYCONFIG_TOPOLOGY_ID.
	DisplayTopology() {
		global SYSTEM_CONTROL_QDC_DATABASE_CURRENT
		return this._DisplayConfigRead(SYSTEM_CONTROL_QDC_DATABASE_CURRENT).Topology
	}

	; The displays connected now, active or not. MonitorGetCount cannot answer:
	; duplicated displays count as one monitor, and a laptop on its internal screen
	; does not count its idle external one.
	; @returns {Integer} The distinct available targets.
	ConnectedDisplayCount() {
		global SYSTEM_CONTROL_QDC_ALL_PATHS, SYSTEM_CONTROL_DISPLAY_PATH_BYTES
		global SYSTEM_CONTROL_DISPLAY_TARGET_ADAPTER_OFFSET, SYSTEM_CONTROL_DISPLAY_TARGET_ID_OFFSET
		global SYSTEM_CONTROL_DISPLAY_TARGET_AVAILABLE_OFFSET
		Read := this._DisplayConfigRead(SYSTEM_CONTROL_QDC_ALL_PATHS)
		Targets := Map()
		Loop Read.Count {
			Row := (A_Index - 1) * SYSTEM_CONTROL_DISPLAY_PATH_BYTES
			if !NumGet(Read.Paths, Row + SYSTEM_CONTROL_DISPLAY_TARGET_AVAILABLE_OFFSET, "UInt")
				continue
			; One target appears once per source that could drive it.
			Adapter := Row + SYSTEM_CONTROL_DISPLAY_TARGET_ADAPTER_OFFSET
			Key := NumGet(Read.Paths, Adapter, "UInt") . ":" . NumGet(Read.Paths, Adapter + 4, "Int")
				. ":" . NumGet(Read.Paths, Row + SYSTEM_CONTROL_DISPLAY_TARGET_ID_OFFSET, "UInt")
			Targets[Key] := true
		}
		return Targets.Count
	}

	; Applies one topology, as the Win+P menu does.
	; @param {Integer} Topology A DISPLAYCONFIG_TOPOLOGY_ID.
	; @returns {Integer} The Win32 status (0 is success).
	ApplyDisplayTopology(Topology) {
		global SYSTEM_CONTROL_SDC_APPLY
		return this.DisplayConfigCall("SetDisplayConfig", "UInt", 0, "Ptr", 0, "UInt", 0, "Ptr", 0,
			"UInt", Topology | SYSTEM_CONTROL_SDC_APPLY)
	}

	; How this computer sleeps: with a classic standby state, or as a modern
	; standby device, which has none and sleeps once its displays are off.
	; @returns {Object} { Standby, ModernStandby } booleans.
	; @throws {OSError} When Windows does not report its power capabilities.
	SleepCapabilities() {
		; SYSTEM_POWER_CAPABILITIES: the bytes SystemS1 to SystemS3, and AoAc.
		static STRUCT_SIZE := 76, FIRST_STANDBY := 3, LAST_STANDBY := 5, MODERN_STANDBY := 20
		Capabilities := Buffer(STRUCT_SIZE, 0)
		if !DllCall("PowrProf\GetPwrCapabilities", "Ptr", Capabilities, "Char")
			throw OSError(A_LastError, -1, "GetPwrCapabilities")
		Standby := false
		loop LAST_STANDBY - FIRST_STANDBY + 1
			Standby := Standby || NumGet(Capabilities, FIRST_STANDBY + A_Index - 1, "UChar") != 0
		return { Standby: Standby, ModernStandby: NumGet(Capabilities, MODERN_STANDBY, "UChar") != 0 }
	}

	; Puts the computer in standby. Returns once it woke up.
	; @returns {Boolean} Whether Windows accepted it.
	Suspend() {
		return DllCall("PowrProf\SetSuspendState", "Char", false, "Char", false, "Char", false, "Char") != 0
	}

	; Runs Fn with per-monitor pixels, so the window, its border and its screen
	; are measured in one unit on screens of different scales.
	; @returns {Any} What Fn returned.
	_Physical(Fn) {
		static PER_MONITOR_AWARE := -3
		Previous := 0
		; Absent before Windows 10 1607, where every coordinate is the system's.
		try Previous := DllCall("User32\SetThreadDpiAwarenessContext", "Ptr", PER_MONITOR_AWARE, "Ptr")
		try return Fn.Call()
		finally {
			if Previous
				DllCall("User32\SetThreadDpiAwarenessContext", "Ptr", Previous, "Ptr")
		}
	}

	; Measures one window, given its own size back first when it is maximized.
	; @returns {Object|String} { Area: the free part of its screen, Frame: what the
	;   user sees of it, Border: the invisible resize border { Left, Top, Right,
	;   Bottom } around that }, or "" when the window is hung or gone.
	WindowPlacement(Hwnd) {
		if DllCall("User32\IsHungAppWindow", "Ptr", Hwnd, "Int")
			return ""
		try {
			if WinGetMinMax("ahk_id " . Hwnd) != 0
				WinRestore("ahk_id " . Hwnd)
		} catch TargetError
			return ""
		return this._Physical(() => this._MeasureWindow(Hwnd))
	}

	_MeasureWindow(Hwnd) {
		static DWMWA_EXTENDED_FRAME_BOUNDS := 9, RECT_SIZE := 16
		static MONITOR_DEFAULTTONEAREST := 2, MONITOR_INFO_SIZE := 40, WORK_AREA_OFFSET := 20
		Outer := Buffer(RECT_SIZE, 0)
		if !DllCall("User32\GetWindowRect", "Ptr", Hwnd, "Ptr", Outer, "Int")
			return ""
		; Without desktop composition the rectangle has no invisible border.
		Seen := Buffer(RECT_SIZE, 0)
		if DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", Hwnd, "UInt", DWMWA_EXTENDED_FRAME_BOUNDS,
			"Ptr", Seen, "UInt", RECT_SIZE, "Int") != 0
			Seen := Outer
		Info := Buffer(MONITOR_INFO_SIZE, 0)
		NumPut("UInt", MONITOR_INFO_SIZE, Info)
		Monitor := DllCall("User32\MonitorFromWindow", "Ptr", Hwnd, "UInt", MONITOR_DEFAULTTONEAREST, "Ptr")
		if !Monitor || !DllCall("User32\GetMonitorInfoW", "Ptr", Monitor, "Ptr", Info, "Int")
			return ""
		Edges := (Rect, Offset := 0) => { Left: NumGet(Rect, Offset, "Int"), Top: NumGet(Rect, Offset + 4, "Int"),
			Right: NumGet(Rect, Offset + 8, "Int"), Bottom: NumGet(Rect, Offset + 12, "Int") }
		Whole := Edges(Outer), Visible := Edges(Seen), Work := Edges(Info, WORK_AREA_OFFSET)
		return {
			Area: { X: Work.Left, Y: Work.Top, W: Work.Right - Work.Left, H: Work.Bottom - Work.Top },
			Frame: { X: Visible.Left, Y: Visible.Top, W: Visible.Right - Visible.Left, H: Visible.Bottom - Visible.Top },
			Border: { Left: Visible.Left - Whole.Left, Top: Visible.Top - Whole.Top,
				Right: Whole.Right - Visible.Right, Bottom: Whole.Bottom - Visible.Bottom }
		}
	}

	; Moves and sizes one window so that what the user sees of it fills Rect,
	; without activating it or waiting for its program.
	; @param {Object} Rect { X, Y, W, H }.
	; @param {Object} Border From WindowPlacement.
	; @returns {Boolean} Whether Windows accepted it.
	PlaceWindow(Hwnd, Rect, Border) {
		; SWP_NOZORDER | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS.
		static FLAGS := 0x4 | 0x10 | 0x4000
		return this._Physical(() => DllCall("User32\SetWindowPos", "Ptr", Hwnd, "Ptr", 0,
			"Int", Rect.X - Border.Left, "Int", Rect.Y - Border.Top,
			"Int", Rect.W + Border.Left + Border.Right, "Int", Rect.H + Border.Top + Border.Bottom,
			"UInt", FLAGS, "Int")) != 0
	}

	; @returns {Boolean} Whether the minimize request was posted.
	MinimizeWindow(Hwnd) {
		static WM_SYSCOMMAND := 0x0112, SC_MINIMIZE := 0xF020
		return DllCall("User32\PostMessageW", "Ptr", Hwnd, "UInt", WM_SYSCOMMAND, "UPtr", SC_MINIMIZE,
			"Ptr", 0, "Int") != 0
	}

	; @returns {Boolean} Whether the window stays above the others.
	WindowIsTopmost(Hwnd) {
		static GWL_EXSTYLE := -20, WS_EX_TOPMOST := 0x8
		return (DllCall("User32\GetWindowLongW", "Ptr", Hwnd, "Int", GWL_EXSTYLE, "UInt") & WS_EX_TOPMOST) != 0
	}

	; @returns {Boolean} Whether Windows accepted it.
	SetWindowTopmost(Hwnd, Topmost) {
		; HWND_TOPMOST or HWND_NOTOPMOST; SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS.
		static FLAGS := 0x1 | 0x2 | 0x10 | 0x4000
		return DllCall("User32\SetWindowPos", "Ptr", Hwnd, "Ptr", Topmost ? -1 : -2,
			"Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", FLAGS, "Int") != 0
	}

	; Moves the pointer at once, in screen coordinates.
	MoveMouse(X, Y) {
		CoordMode("Mouse", "Screen")
		MouseMove(X, Y, 0)
	}

	; Empties the clipboard through the clipboard owner (clipboard/adapters/clipboard.ahk),
	; which records the change as the driver's own: the keystats then retires
	; the last copy's provenance instead of logging a user copy.
	; @returns {Boolean} False when the clipboard could not be written.
	ClearClipboard() {
		return CB_Write("")
	}

	; Runs Fn in its own thread, after the current one returns.
	; @param {Integer} DelayMs How long to wait first, in ms (positive).
	Defer(Fn, DelayMs := 1) {
		SetTimer(Fn, -DelayMs)
	}

	; Shows a short notice.
	Notify(Text) {
		NotifierSend(Text, 0)
	}

	; Asks OK/Cancel with Cancel as the default button.
	; @returns {String} "OK" or "Cancel".
	Ask(Text, Title) {
		return Ui_MsgBox(Text, Title, "OKCancel Icon! Default2")
	}
}
