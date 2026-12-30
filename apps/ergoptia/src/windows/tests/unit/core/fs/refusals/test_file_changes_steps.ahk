; tests/unit/core/fs/refusals/test_file_changes_steps.ahk

; ==============================================================================
; MODULE: File Changes Steps
; DESCRIPTION:
; What the file adapter asks of Windows to create, write, move, delete, watch
; and list, over a stand-in of it (file_changes_body.ahk), and what each entry
; answers, undoes and closes when one of these calls is refused or raises.
; A line is the answer, what stays held, then the calls after the refused one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class ChangeStepPiece {
	static Closed := " CloseHandle(p#1):i"
	static Shut := " FileClose(p#1)"
	; A partial file this call created is deleted.
	static Deleted := " DeleteFileW(s'C:\o\a'):i"
	static Dropped := " FileDelete(s'C:\o\a')"
	static Flushed := " FlushFileBuffers(p#1):i"
	static Written := " WriteFile(p#1,p*,u5,u&0,p0):i"
	static Sent := " WriteFile(p#1,p[6],u5,u&0,p0):i"
	; For writing, shared with nobody, only when new, written through.
	static Created := " CreateFileW(s'C:\o\a',u0x40000000,u0,p0,u1,u0x80000080,p0):p"
	; For reading and deletion, shared with nobody, a link opened as itself.
	static Reopened := " CreateFileW(s'C:\o\a',u0x80010000,u0,p0,u3,u0x200000,p0):p"
	static Look := " GetFileInformationByHandle(p#2,p*):i"
	static Marked := " SetFileInformationByHandle(p#2,i4,p[1],u1):i{delete 1}"
	static Guarded := " CreateFileW(s'C:\o\g',u0xC0000000,u0,p0,u4,u0x200080,p0):p"
	static Known := " GetFileInformationByHandle(p#1,p[52]):i"
	static Next := " FindNextFileW(p#1,p[592]):i"
}

; Files created only when their name is free.
_ChangeStep_Create() {
	P := ChangeStepPiece
	return ["create", "1 caf\C3\A9 |" . P.Created . P.Written . P.Flushed . P.Closed,
		"create refused CreateFileW1", "0  |",
		"create refused WriteFile1", "0  |" . P.Closed . P.Deleted,
		"create refused FlushFileBuffers1", "0 caf\C3\A9 |" . P.Closed . P.Deleted,
		"create refused CloseHandle1", "1 caf\C3\A9 held #1 |",
		"create raised CreateFileW1", "0  |",
		"create raised WriteFile1", "0  |" . P.Closed . P.Deleted,
		"create raised FlushFileBuffers1", "0 caf\C3\A9 |" . P.Closed . P.Deleted,
		"create raised CloseHandle1", "1 caf\C3\A9 held #1 |",
		"create in pieces", "1 caf\C3\A9 |" . P.Written . " WriteFile(p#1,p*,u3,u&0,p0):i WriteFile(p#1,p*,u1,u&0,p0):i" . P.Flushed . P.Closed,
		"create not written", "0  |" . P.Written . P.Closed . P.Deleted,
		"create new", "1 caf\C3\A9 |" . P.Created . P.Written . P.Flushed . P.Closed,
		"create new refused CreateFileW1", "0  |",
		"create new refused WriteFile1", "0  |" . P.Closed,
		"create new refused FlushFileBuffers1", "0 caf\C3\A9 |" . P.Closed,
		"create new refused CloseHandle1", "0 caf\C3\A9 |" . P.Closed,
		"create new raised CreateFileW1", "0  |",
		"create new raised WriteFile1", "0  |" . P.Closed,
		"create new raised FlushFileBuffers1", "0 caf\C3\A9 |" . P.Closed,
		"create new raised CloseHandle1", "0 caf\C3\A9 |" . P.Closed,
		"create new in pieces", "1 caf\C3\A9 |" . P.Written . " WriteFile(p#1,p*,u3,u&0,p0):i WriteFile(p#1,p*,u1,u&0,p0):i" . P.Flushed . P.Closed,
		"create new not written", "0  |" . P.Written . P.Closed,
		"create empty", "1 |" . P.Created . P.Flushed . P.Closed,
		"create new empty", "1 |" . P.Created . P.Flushed . P.Closed,
		"create new over 80", "exists  |",
		"create new over 183", "exists  |",
		"create new over 184", "0  |",
		"create new over 5", "0  |"]
}

; The deletion of a file that was looked at first, and of that very file.
_ChangeStep_Verified() {
	P := ChangeStepPiece
	return ["verified", "1 | CreateFileW(s'C:\o\a',u0x80000000,u1,p0,u3,u0x200000,p0):p" . P.Known . " GetFileInformationByHandle(p#1,p*):i verified'C:\o\a' CloseHandle(p#1)" . P.Reopened . P.Look . P.Marked . " CloseHandle(p#2)",
		"verified refused CreateFileW1", "0 |",
		"verified refused GetFileInformationByHandle1", "0 | CloseHandle(p#1)",
		"verified refused GetFileInformationByHandle2", "0 | CloseHandle(p#1)",
		"verified refused CloseHandle1", "1 held #1 |" . P.Reopened . P.Look . P.Marked . " CloseHandle(p#2)",
		"verified refused CreateFileW2", "0 |",
		"verified refused GetFileInformationByHandle3", "0 | CloseHandle(p#2)",
		"verified refused SetFileInformationByHandle1", "0 |{delete 1} CloseHandle(p#2)",
		"verified refused CloseHandle2", "1 held #2 |",
		"verified raised CreateFileW1", "Error raised by CreateFileW1 |",
		"verified raised GetFileInformationByHandle1", "Error raised by GetFileInformationByHandle1 | CloseHandle(p#1)",
		"verified raised GetFileInformationByHandle2", "0 | CloseHandle(p#1)",
		"verified raised CloseHandle1", "Error raised by CloseHandle1 held #1 |",
		"verified raised CreateFileW2", "Error raised by CreateFileW2 |",
		"verified raised GetFileInformationByHandle3", "0 | CloseHandle(p#2)",
		"verified raised SetFileInformationByHandle1", "Error raised by SetFileInformationByHandle1 | CloseHandle(p#2)",
		"verified raised CloseHandle2", "Error raised by CloseHandle2 held #2 |",
		"verified refusal", "0 | CloseHandle(p#1)",
		"verified attribute 10", "0 | CloseHandle(p#1)",
		"verified attribute 400", "0 | CloseHandle(p#1)",
		"verified attribute 21", "1 | CloseHandle(p#1)" . P.Reopened . P.Look . P.Marked . " CloseHandle(p#2)",
		"verified other index high", "0 |" . P.Look . " CloseHandle(p#2)",
		"verified other index low", "0 |" . P.Look . " CloseHandle(p#2)",
		"verified other size", "0 |" . P.Look . " CloseHandle(p#2)",
		"verified other size high", "0 |" . P.Look . " CloseHandle(p#2)",
		"verified other volume", "0 |" . P.Look . " CloseHandle(p#2)",
		"verified other write high", "0 |" . P.Look . " CloseHandle(p#2)",
		"verified other write low", "0 |" . P.Look . " CloseHandle(p#2)"]
}

; The guard file, held without sharing.
_ChangeStep_Guard() {
	P := ChangeStepPiece
	return ["guard", "held,0 held #1 |" . P.Guarded . P.Known,
		"guard refused CreateFileW1", "0,0 |",
		"guard refused GetFileInformationByHandle1", "0,0 | CloseHandle(p#1)",
		"guard raised CreateFileW1", "Error raised by CreateFileW1 |",
		"guard raised GetFileInformationByHandle1", "Error raised by GetFileInformationByHandle1 held #1 |",
		"guard over 32", "0,1 |",
		"guard over 33", "0,1 |",
		"guard over 34", "0,0 |",
		"guard attribute 10", "0,0 |" . P.Known . " CloseHandle(p#1)",
		"guard attribute 400", "0,0 |" . P.Known . " CloseHandle(p#1)",
		"guard attribute 21", "held,0 held #1 |" . P.Known,
		"guard alone", "held held #1 |" . P.Guarded . P.Known]
}

; Change notifications.
_ChangeStep_Watch() {
	return ["watch", "open held #1 | FindFirstChangeNotificationW(s'C:\o',i1,u3):p",
		"watch refused", "OSError (5) at FSChangeNotificationOpen [FindFirstChangeNotificationW C:\o] |",
		"taken", "1 held #1 | WaitForSingleObject(p#1,u0):u FindNextChangeNotification(p#1):i",
		"not taken", "0 held #1 | WaitForSingleObject(p#1,u0):u",
		"wait refused", "OSError (5) at FSChangeNotificationTaken [WaitForSingleObject on a change notification] held #1 | WaitForSingleObject(p#1,u0):u",
		"not armed again", "OSError (5) at FSChangeNotificationTaken [FindNextChangeNotification] held #1 |",
		"watch ended", "1 | FindCloseChangeNotification(p#1):i",
		"watch not ended", "0 held #1 |",
		"taken folder", "OSError (5) at FSCreateDirectoryExclusiveStrict [C:\o] |"]
}

; The entries of one folder.
_ChangeStep_Folder() {
	P := ChangeStepPiece
	return ["files", "Array<C:\o\kept.txt> | GetFileAttributesW(s'C:\o\'):u DirExist(s'C:\o\') FindFirstFileW(s'C:\o\*',p[592]):p" . P.Next . P.Next . P.Next . P.Next . P.Next . " FindClose(p#1):i",
		"folders", "Array<C:/o\sub><C:/o\locked> | FindClose(p#1):i",
		"no folder", "Array |",
		"a file as a folder", "ValueError Directory enumeration requires a directory. |",
		"folder emptied", "Array | FindFirstFileW(s'C:\o\*',p[592]):p",
		"folder unread", "OSError (5) at FSListDirectoryStrict [Directory enumeration could not start.] | FindFirstFileW(s'C:\o\*',p[592]):p",
		"folder half read", "OSError (5) at FSListDirectoryStrict [Directory enumeration did not complete.] |" . P.Next . " FindClose(p#1):i",
		"folder kept open", "OSError (5) at FSListDirectoryStrict [Directory enumeration handle did not close.] held #1 |"]
}

; Whole and real paths, strict existence, deletion and creation.
_ChangeStep_Paths() {
	return ["whole path", "C:\LONG~1\ | GetFullPathNameW(s'a',u0x8000,p[65536],p0):u",
		"whole path refused", "OSError (5) at FSResolveAbsolutePath |",
		"whole path too long", "Error Absolute path capture did not complete | GetFullPathNameW(s'a',u0x8000,p[65536],p0):u",
		"longest path", "32767 | GetFullPathNameW(s'a',u0x8000,p[65536],p0):u",
		"real path", "C:\long name | DirExist(s'a') GetFullPathNameW(s'a',u0,p0,p0):u GetFullPathNameW(s'a',u11,p[22],p0):u GetLongPathNameW(p[22],p0,u0):u GetLongPathNameW(p[22],p[28],u14):u",
		"real path refused GetFullPathNameW1", "OSError (5) at FSResolveDirectoryPath |",
		"real path refused GetFullPathNameW2", "Error Startup working directory resolution did not complete |",
		"real path refused GetLongPathNameW1", "OSError (5) at FSResolveDirectoryPath |",
		"real path refused GetLongPathNameW2", "Error Startup working directory long-name resolution did not complete |",
		"real path raised GetFullPathNameW1", "Error raised by GetFullPathNameW1 |",
		"real path raised GetFullPathNameW2", "Error raised by GetFullPathNameW2 |",
		"real path raised GetLongPathNameW1", "Error raised by GetLongPathNameW1 |",
		"real path raised GetLongPathNameW2", "Error raised by GetLongPathNameW2 |",
		"real path absent", "Error Startup working directory does not exist |",
		"real path of a root", "c:\ | GetLongPathNameW(p[8],p0,u0):u GetLongPathNameW(p[8],p[8],u4):u",
		"real path cut full", "Error Startup working directory resolution did not complete |",
		"real path cut long", "Error Startup working directory long-name resolution did not complete | GetLongPathNameW(p[22],p0,u0):u GetLongPathNameW(p[22],p[28],u14):u",
		"real path with *", "Error Startup working directory cannot be resolved |",
		"real path with ?", "Error Startup working directory cannot be resolved |",
		"exists", "1 | GetFileAttributesW(s'C:\o'):u",
		"unknown", "OSError (5) at FSStrictExists [GetFileAttributesW failed for 'C:\o'.] |",
		"delete", "1 | DeleteFileW(s'C:\o'):i",
		"undeleted", "OSError (5) at FSDeleteStrict [DeleteFileW failed for 'C:\o'.] |",
		"new folder", "1 | CreateDirectoryW(w'C:\o',p0):i"]
}

; Publications by a move.
_ChangeStep_Moves() {
	return ["move", "1,5 | SetLastError(u0) MoveFileExW(s'C:\a',s'C:\b',u9):i",
		"move refused SetLastError1", "1,5 | MoveFileExW(s'C:\a',s'C:\b',u9):i",
		"move refused MoveFileExW1", "0,5 |",
		"move raised SetLastError1", "0,0 |",
		"move raised MoveFileExW1", "0,0 |",
		"move alone", "1 | SetLastError(u0) MoveFileExW(s'C:\a',s'C:\b',u9):i",
		"move create", "1 | MoveFileExW(s'C:\a',s'C:\b',u8):i",
		"move create refused", "0 |",
		"move create raised", "0 |"]
}

; Texts and bytes written through a file object.
_ChangeStep_Writes() {
	P := ChangeStepPiece
	return ["append", "1 caf\C3\A9 | FileOpen(s'C:\o\a',s'a',s'UTF-8-RAW')" . P.Sent . P.Shut,
		"append refused FileOpen1", "0  |",
		"append refused WriteFile1", "0  |" . P.Shut,
		"append refused FileClose1", "1 caf\C3\A9 |",
		"append raised FileOpen1", "0  |",
		"append raised WriteFile1", "0  |" . P.Shut,
		"append raised FileClose1", "0 caf\C3\A9 |" . P.Shut,
		"append in another encoding", "0  | FileOpen(s'C:\o\a',s'a',s'UTF-8-RAW')" . P.Shut,
		"append in part", "0 ca | FileOpen(s'C:\o\a',s'a',s'UTF-8-RAW')" . P.Sent . P.Shut,
		"append of a number", "1  | FileOpen(s'C:\o\a',s'a',s'UTF-8-RAW')" . P.Shut,
		"write", "1 caf\C3\A9 | FileOpen(s'C:\o\a',s'w',s'UTF-8-RAW')" . P.Sent . P.Shut,
		"write refused FileOpen1", "0  |",
		"write refused WriteFile1", "0  |" . P.Shut . P.Dropped,
		"write refused FileClose1", "1 caf\C3\A9 |",
		"write raised FileOpen1", "0  |",
		"write raised WriteFile1", "0  |" . P.Shut . P.Dropped,
		"write raised FileClose1", "0 caf\C3\A9 |" . P.Shut . P.Dropped,
		"write in another encoding", "0  | FileOpen(s'C:\o\a',s'w',s'UTF-8-RAW')" . P.Shut . P.Dropped,
		"write in part", "0 ca | FileOpen(s'C:\o\a',s'w',s'UTF-8-RAW')" . P.Sent . P.Shut . P.Dropped,
		"write of a number", "1  | FileOpen(s'C:\o\a',s'w',s'UTF-8-RAW')" . P.Shut,
		"write durable", "1 caf\C3\A9 | FileOpen(s'C:\o\a',s'w',s'UTF-8-RAW')" . P.Sent . P.Flushed . P.Shut,
		"write durable refused FileOpen1", "0  |",
		"write durable refused WriteFile1", "0  |" . P.Shut . P.Dropped,
		"write durable refused FlushFileBuffers1", "0 caf\C3\A9 |" . P.Shut . P.Dropped,
		"write durable refused FileClose1", "1 caf\C3\A9 |",
		"write durable raised FileOpen1", "0  |",
		"write durable raised WriteFile1", "0  |" . P.Shut . P.Dropped,
		"write durable raised FlushFileBuffers1", "0 caf\C3\A9 |" . P.Shut . P.Dropped,
		"write durable raised FileClose1", "0 caf\C3\A9 |" . P.Shut . P.Dropped,
		"write durable in another encoding", "0  | FileOpen(s'C:\o\a',s'w',s'UTF-8-RAW')" . P.Shut . P.Dropped,
		"write durable in part", "0 ca | FileOpen(s'C:\o\a',s'w',s'UTF-8-RAW')" . P.Sent . P.Shut . P.Dropped,
		"write durable of a number", "1  | FileOpen(s'C:\o\a',s'w',s'UTF-8-RAW')" . P.Flushed . P.Shut,
		"bytes", "ab | FileOpen(s'C:\o\a',s'w',s'') FileRawWrite(p#1,p[2],u2):u" . P.Shut,
		"no bytes", " | FileOpen(s'C:\o\a',s'w',s'')" . P.Shut,
		"bytes in part", "OSError (5) at FSWriteBytesStrict [Short write to 'C:\o\a'.] |" . P.Shut,
		"bytes nowhere", "OSError (5) at FSWriteBytesStrict [Cannot open 'C:\o\a' for writing.] |",
		"stream", "1 held #1 | FileOpen(s'C:\o\a',s'w',s'UTF-8-RAW')",
		"stream refused", "<> |",
		"stream raised", "<> |"]
}

; The gate is asked first, and an empty path is refused by name.
_ChangeStep_Gate() {
	return ["gate of copy", "0 | gate'C:\r\..\b'",
		"gate of delete", "1 | FileExist(s'C:\o') gate'C:\o' DeleteFileW(s'C:\o'):i",
		"gate of file move", "1 | gate'C:\b' SetLastError(u0) MoveFileExW(s'C:\a',s'C:\b',u9):i",
		"gate of move", "1,5 | gate'C:\b' SetLastError(u0) MoveFileExW(s'C:\a',s'C:\b',u9):i",
		"gate of move create", "1 | gate'C:\b' MoveFileExW(s'C:\a',s'C:\b',u8):i",
		"gate of nothing to delete", "1 | FileExist(s'C:\o') DeleteFileW(s'C:\o'):i",
		"gate of stream", "1 held #1 | gate'C:\o\a' FileOpen(s'C:\o\a',s'w',s'UTF-8-RAW')",
		"no path for byte read", "ValueError A strict byte read requires a non-empty path without NUL. |",
		"no path for bytes", "ValueError A byte write requires a non-empty path without NUL. |",
		"no path for delete", "ValueError A strict delete requires a non-empty path without NUL. |",
		"no path for exists", "ValueError A strict existence probe requires a non-empty path without NUL. |",
		"no path for folder", "ValueError A directory creation requires a non-empty path without NUL. |",
		"no path for guard", "ValueError An exclusive guard requires a non-empty path without NUL. |",
		"no path for new folder", "ValueError Exclusive directory creation requires a non-empty path without NUL. |",
		"no path for open", "ValueError A strict open requires a non-empty path without NUL. |",
		"no path for reader", "ValueError A strict reader requires a non-empty path without NUL. |",
		"no path for strict read", "ValueError A strict read requires a non-empty path without NUL. |",
		"no path for whole path", "ValueError An absolute path capture requires a non-empty path without NUL. |"]
}

_ChangeStep_All() {
	Expected := _ChangeStep_Create()
	Expected.Push(_ChangeStep_Verified()*)
	Expected.Push(_ChangeStep_Guard()*)
	Expected.Push(_ChangeStep_Watch()*)
	Expected.Push(_ChangeStep_Folder()*)
	Expected.Push(_ChangeStep_Paths()*)
	Expected.Push(_ChangeStep_Moves()*)
	Expected.Push(_ChangeStep_Writes()*)
	Expected.Push(_ChangeStep_Gate()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\fs\file_changes_body.ahk"))
}
Test("file changes: every refused call is answered, undone and closed (file-changes-steps)", _ChangeStep_All)
