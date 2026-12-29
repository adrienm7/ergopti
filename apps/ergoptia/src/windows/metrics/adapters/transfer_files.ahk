; metrics/adapters/transfer_files.ahk

; ==============================================================================
; MODULE: Statistics Transfer Files (Windows)
; DESCRIPTION:
; The file and program boundary of the statistics transfer and of the daily
; copy (metrics/engine/transfer): exact byte copies in slices, publication over
; an existing file, the system's own tar, and what a folder holds.
;
; FEATURES & RATIONALE:
; 1. Slices: a year of statistics can be larger than what memory should hold,
;    and AutoHotkey serves its hotkeys between two of them.
; 2. tar.exe is the one Windows ships since 10 1803, by its absolute path. It
;    runs in the work folder and receives relative names, so no path of the
;    user reaches its argument parser.
; ==============================================================================

#Requires AutoHotkey v2.0

; KL_TRANSFER_SLICE_BYTES: bytes read at a time, whole AES blocks.
; KL_TRANSFER_UNREADABLE_FOLDER: why a listing that Windows refuses stops a copy.
#Include ../../_generated/metrics_vault.ahk

; Opens a file to read its bytes.
; @returns {File}
KL_TransferFiles_Open(Path) {
	return FileOpen(Path, "r")
}

; Copies bytes of one file to the end of an open one.
; @param Count {Integer} Bytes to copy from Start, or -1 to the end.
; @throws When the source is shorter or a write is refused.
KL_TransferFiles_Append(Source, Target, Start := 0, Count := -1) {
	Handle := KL_TransferFiles_Open(Source)
	try {
		Left := Count >= 0 ? Count : Handle.Length - Start
		Handle.Pos := Start
		Slice := Buffer(KL_TRANSFER_SLICE_BYTES)
		while Left > 0 {
			Wanted := Min(Left, KL_TRANSFER_SLICE_BYTES)
			if Handle.RawRead(Slice, Wanted) != Wanted
				throw Error("'" . Source . "' ended early")
			if Target.RawWrite(Slice, Wanted) != Wanted
				throw OSError(A_LastError, -1, "short write")
			Left -= Wanted
		}
	} finally Handle.Close()
}

; Copies the first bytes of a file to a new one.
; @param Count {Integer} Bytes to copy, or -1 for the whole file.
KL_TransferFiles_Copy(Source, Destination, Count := -1) {
	Target := KL_TransferFiles_Create(Destination)
	try KL_TransferFiles_Append(Source, Target, 0, Count)
	finally Target.Close()
}

; Opens a file to write bytes in, emptied first.
; @returns {File}
KL_TransferFiles_Create(Path) {
	return FileOpen(Path, "w", "UTF-8-RAW")
}

; Puts a finished file in place of another.
KL_TransferFiles_Publish(Stage, Destination) {
	; FileMove puts a file inside a folder of that name, and answers success
	if DirExist(Destination)
		throw Error("'" . Destination . "' is a folder")
	if !FSMove(Stage, Destination, true)
		throw OSError(A_LastError, -1, "'" . Destination . "' could not be replaced")
}

; Removes the unfinished file of a write that failed; it may not exist yet.
KL_TransferFiles_Discard(Path) {
	try FileDelete(Path)
	catch as Err
		LoggerDebug("Keystats", "No unfinished file to remove: {1}.", RTrim(Err.Message, "."))
}

; Whether two paths lead to one file.
KL_TransferFiles_Same(PathA, PathB) {
	Identities := []
	for Path in [PathA, PathB] {
		Handle := FileOpen(Path, "r")
		try Snapshot := FSHandleSnapshot(Handle.Handle)
		finally Handle.Close()
		if !Snapshot["ok"]
			throw Error("the identity of '" . Path . "' cannot be read")
		Identities.Push(Snapshot["volume"] . ":" . Snapshot["index_high"] . ":" . Snapshot["index_low"])
	}
	return Identities[1] == Identities[2]
}

; Runs the system's tar in a folder.
; @param Arguments {String} Fixed text and relative names of this module only.
KL_TransferFiles_Tar(Folder, Arguments) {
	ExitCode := RunWait(ShellRunner_SystemProgramCommand("tar.exe", Arguments), Folder, "Hide")
	if ExitCode != 0
		throw Error("tar.exe exited with code " . ExitCode)
}

; Removes a folder and what it holds. Another program (an antivirus, the exiting
; tar) may still hold it for a moment, so a refusal is tried again for a second.
KL_TransferFiles_RemoveFolder(Folder) {
	static ATTEMPTS := 10, WAIT_MS := 100
	loop ATTEMPTS {
		try {
			DirDelete(Folder, true)
			return true
		} catch as Err {
			if A_Index == ATTEMPTS
				LoggerWarn("Keystats", "The transfer work folder could not be removed: {1}.", Err.Message)
			else
				Sleep(WAIT_MS)
		}
	}
	return false
}

; Throws when something stands at Folder that Windows does not list: « loop files »
; finds nothing there, as in an empty folder. The error's Reason names it.
_KL_TransferFiles_RequireListed(Folder) {
	if !FileExist(Folder)
		return
	; WIN32_FIND_DATAW
	Found := Buffer(592)
	Opened := DllCall("FindFirstFileW", "Str", Folder . "\*", "Ptr", Found, "Ptr")
	if Opened == -1 {
		Refusal := OSError(A_LastError)
		Refusal.Reason := KL_TRANSFER_UNREADABLE_FOLDER
		throw Refusal
	}
	DllCall("FindClose", "Ptr", Opened)
}

; The names in a folder, empty when it does not exist. Throws when Windows refuses
; to list it.
; @param Mode {String} "D" for folders, "F" for files.
; @param Pattern {String} A file pattern.
; @returns {Array} Names; links are left out.
KL_TransferFiles_Names(Folder, Mode, Pattern := "*") {
	_KL_TransferFiles_RequireListed(Folder)
	Names := []
	loop files Folder . "\" . Pattern, Mode
		if !InStr(A_LoopFileAttrib, "L")
			Names.Push(A_LoopFileName)
	return Names
}
