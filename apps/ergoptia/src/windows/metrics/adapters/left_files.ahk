; metrics/adapters/left_files.ahk

; ==============================================================================
; MODULE: Files a Driver Left Behind
; DESCRIPTION:
; Tells whether the process a temporary file is named after can still own it. Its
; number alone proves nothing: Windows gives it again, after a restart above all, and
; a file of typed words would then be kept for ever. The times alone prove nothing
; either: a clock set back makes a living owner look younger than its own file.
; ==============================================================================

#Requires AutoHotkey v2.0

; @param Path {String} The file or folder.
; @param ProcessId {Integer} The process its name holds.
; @param StartedFn {Func} (ProcessId) => its start as KL_LeftFiles_Started tells it.
; @returns {Boolean} True when no such process runs, or when the file is older than this
;   computer's start and than the process. A clock set back moves that start with it, so
;   what was written since is never older; a clock set forward leaves the process older
;   than its file. A file whose time cannot be read is not called left.
KL_LeftFiles_OwnerIsGone(Path, ProcessId, StartedFn := KL_LeftFiles_Started) {
	if !ProcessExist(ProcessId)
		return true
	Written := KL_LeftFiles_Written(Path)
	if !Written || Written >= KL_LeftFiles_Boot()
		return false
	Started := StartedFn(ProcessId)
	return !Started || Started > Written
}

; Whether the program that names its unfinished writes after its window is gone. A
; number that no window can have proves nothing.
; @param Window {Integer} The number the name holds.
KL_LeftFiles_WriterIsGone(Window) {
	return Window <= 0xFFFFFFFF && !DllCall("User32\IsWindow", "Ptr", Window, "Int")
}

; The last write of a file or folder, 100 ns since 1601 (UTC); 0 when it cannot be read.
KL_LeftFiles_Written(Path) {
	Data := Buffer(36, 0)
	if !DllCall("kernel32\GetFileAttributesExW", "Str", Path, "Int", 0, "Ptr", Data, "Int")
		return 0
	; Unaligned: two halves of WIN32_FILE_ATTRIBUTE_DATA.ftLastWriteTime
	return (NumGet(Data, 24, "UInt") << 32) | NumGet(Data, 20, "UInt")
}

; The start of a process, in the same unit; 0 when it cannot be asked.
KL_LeftFiles_Started(ProcessId) {
	static QUERY_LIMITED_INFORMATION := 0x1000
	Process := DllCall("kernel32\OpenProcess", "UInt", QUERY_LIMITED_INFORMATION, "Int", false, "UInt", ProcessId, "Ptr")
	if !Process
		return 0
	try {
		Times := Buffer(32, 0)
		Read := DllCall("kernel32\GetProcessTimes", "Ptr", Process, "Ptr", Times, "Ptr", Times.Ptr + 8,
			"Ptr", Times.Ptr + 16, "Ptr", Times.Ptr + 24, "Int")
		return Read ? NumGet(Times, 0, "Int64") : 0
	} finally DllCall("kernel32\CloseHandle", "Ptr", Process)
}

; The start of this computer, in the same unit.
KL_LeftFiles_Boot() {
	Now := Buffer(8, 0)
	DllCall("kernel32\GetSystemTimeAsFileTime", "Ptr", Now)
	return NumGet(Now, 0, "Int64") - DllCall("kernel32\GetTickCount64", "Int64") * 10000
}
