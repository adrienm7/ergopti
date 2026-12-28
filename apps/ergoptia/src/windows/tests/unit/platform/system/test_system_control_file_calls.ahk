; tests/unit/platform/system/test_system_control_file_calls.ahk

; ==============================================================================
; MODULE: SystemControl File, Walk And Display Calls
; DESCRIPTION:
; What platform/system/control.ahk does with files and their Mark of the Web,
; where the unblock walk stops and what it reports incomplete, and what it hands
; the display configuration calls. The calls are recorded in a child process
; (fixtures/platform_child_system_control_files.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_SCF_Files() {
	PlatformChildExpect("system_control_files.ahk", "files", "GetFileAttributesW(Str gone UInt)", "-> <absent>",
		"GetFileAttributesW(Str gone UInt)", "-> <failed>", "GetFileAttributesW(Str link UInt)", "-> <failed>",
		"GetFileAttributesW(Str plain UInt)", "DeleteFileW(Str plain:Zone.Identifier Int)", "-> <removed>",
		"GetFileAttributesW(Str plain UInt)", "DeleteFileW(Str plain:Zone.Identifier Int)", "-> <absent>",
		"GetFileAttributesW(Str plain UInt)", "DeleteFileW(Str plain:Zone.Identifier Int)", "-> <failed>",
		"FileOpen(a.ps1:Zone.Identifier r UTF-8)", "Read(4096)", "Close()", "-> <3>",
		"FileOpen(a.ps1:Zone.Identifier r UTF-8)", "Read(4096)", "Close()", "-> <4>",
		"FileOpen(a.ps1:Zone.Identifier r UTF-8)", "Read(4096)", "Close()", "-> <0>",
		"FileOpen(a.ps1:Zone.Identifier r UTF-8)", "Read(4096)", "Close()", "-> <0>",
		"FileOpen(a.ps1:Zone.Identifier r UTF-8)", "Read(4096)", "Close()", "-> <0>",
		"FileOpen(a.ps1:Zone.Identifier r UTF-8)", "Read(4096)", "Close()", "-> <0>",
		"FileOpen(a.ps1:Zone.Identifier r UTF-8)", "-> <0>", "FileOpen(a.ps1:Zone.Identifier r UTF-8)", "-> <0>",
		"FileOpen(a.ps1:Zone.Identifier r UTF-8)", "OSError 3 in FileOpen ",
		"FileOpen(a.ps1:Zone.Identifier r UTF-8)", "OSError 5 in FileOpen ",
		"CreateFileW(Str new.txt UInt 1073741824 UInt 0 Ptr 0 UInt 1 UInt 128 Ptr 0 Ptr)", "CloseHandle(Ptr 44)",
		"-> <created>", "CreateFileW(Str new.txt UInt 1073741824 UInt 0 Ptr 0 UInt 1 UInt 128 Ptr 0 Ptr)",
		"-> <exists>", "CreateFileW(Str new.txt UInt 1073741824 UInt 0 Ptr 0 UInt 1 UInt 128 Ptr 0 Ptr)",
		"-> <failed>", "FileExist(C:\x)", "-> <1>", "FileExist(C:\x)", "-> <0>", "FileExist(C:\x)", "-> <0>",
		"FileExist(C:\x)", "-> <1>", "FileExist(C:\x)", "-> <0>", "FileExist(C:\x)", "-> <0>", "-> <0>",
		"FileExist(12)", "-> <0>", "-> <0>", "-> <0>", "-> <0>", "-> <0>", "-> <0>", "-> <0>", "-> <0>", "-> <0>",
		"-> <0>", "EnvGet(LOCALAPPDATA)", "FileExist(C:\Local\Microsoft\WindowsApps\wt.exe)",
		"-> <C:\Local\Microsoft\WindowsApps\wt.exe>", "EnvGet(LOCALAPPDATA)",
		"FileExist(C:\Local\Microsoft\WindowsApps\wt.exe)", "-> <>")
}
Test("system control: a file mark, a zone and a new file tell absent from refused (system-control-file-calls)",
	_SCF_Files)

_SCF_Enumeration() {
	PlatformChildExpect("system_control_files.ahk", "enumeration", "under 2 \a.txt \sub\b.txt",
		"GetFileAttributesW(Str R UInt)", "FindFirstFileW(Str R\* Ptr buffer592 Ptr)",
		"FindNextFileW(Ptr 70 Ptr buffer592 Int)", "FindClose(Ptr 70 Int)", "GetFileAttributesW(Str R\sub UInt)",
		"FindFirstFileW(Str R\sub\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"failed 2 files 2 R\a.txt R\sub\b.txt", "GetFileAttributesW(Str R\ UInt)",
		"FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)", "GetFileAttributesW(Str R\sub UInt)",
		"FindFirstFileW(Str R\sub\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"failed 2 files 2 R\a.txt R\sub\b.txt", "GetFileAttributesW(Str R UInt)",
		"FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)", "GetFileAttributesW(Str R\rodir UInt)",
		"FindFirstFileW(Str R\rodir\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"failed 0 files 2 R\ro.txt R\rodir\c.tx", "GetFileAttributesW(Str R UInt)", "failed 1 files 0",
		"GetFileAttributesW(Str R UInt)", "failed 1 files 0", "GetFileAttributesW(Str R UInt)", "failed 1 files 0",
		"GetFileAttributesW(Str R UInt)", "failed 1 files 0", "GetFileAttributesW(Str R UInt)",
		"FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)", "GetFileAttributesW(Str R\sub UInt)",
		"failed 3 files 1 R\a.txt", "GetFileAttributesW(Str R UInt)", "FindFirstFileW(Str R\* Ptr buffer592 Ptr)",
		"failed 0 files 0", "GetFileAttributesW(Str R UInt)", "FindFirstFileW(Str R\* Ptr buffer592 Ptr)",
		"failed 1 files 0", "GetFileAttributesW(Str R UInt)", "FindFirstFileW(Str R\* Ptr buffer592 Ptr)",
		"FindClose(Ptr 70 Int)", "GetFileAttributesW(Str R\sub UInt)",
		"FindFirstFileW(Str R\sub\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"failed 4 files 2 R\a.txt R\sub\b.txt", "GetFileAttributesW(Str R UInt)",
		"FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)", "GetFileAttributesW(Str R\sub UInt)",
		"FindFirstFileW(Str R\sub\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"failed 4 files 2 R\a.txt R\sub\b.txt")
}
Test("system control: the unblock walk skips links and counts what it could not read (system-control-file-calls)",
	_SCF_Enumeration)

_SCF_Bounds() {
	PlatformChildExpect("system_control_files.ahk", "bounds", "failed 1 files 0", "GetFileAttributesW(Str R UInt)",
		"FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindNextFileW(Ptr 70 Ptr buffer592 Int)",
		"FindClose(Ptr 70 Int)", "failed 1 files 1 R\a.txt", "GetFileAttributesW(Str R UInt)",
		"FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)", "failed 1 files 1 R\a.txt",
		"GetFileAttributesW(Str R UInt)", "FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"GetFileAttributesW(Str R\sub UInt)", "FindFirstFileW(Str R\sub\* Ptr buffer592 Ptr)",
		"FindClose(Ptr 70 Int)", "failed 3 files 1 R\a.txt", "GetFileAttributesW(Str R UInt)",
		"FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)", "GetFileAttributesW(Str R\sub UInt)",
		"FindFirstFileW(Str R\sub\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"failed 2 files 2 R\a.txt R\sub\b.txt", "failed 1 files 0", "GetFileAttributesW(Str R UInt)",
		"FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)", "failed 1 files 0",
		"GetFileAttributesW(Str R UInt)", "FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"GetFileAttributesW(Str R\sub UInt)", "FindFirstFileW(Str R\sub\* Ptr buffer592 Ptr)",
		"FindClose(Ptr 70 Int)", "failed 3 files 1 R\a.txt", "GetFileAttributesW(Str R UInt)",
		"FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)", "GetFileAttributesW(Str R\sub UInt)",
		"FindFirstFileW(Str R\sub\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"failed 2 files 2 R\a.txt R\sub\b.txt", "GetFileAttributesW(Str  UInt)",
		"FindFirstFileW(Str \* Ptr buffer592 Ptr)", "failed 1 files 0", "GetFileAttributesW(Str R UInt)",
		"FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"failed 0 files 65536 R\f R\f R\f R\f R\f R\f", "GetFileAttributesW(Str R UInt)",
		"FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"failed 1 files 65536 R\f R\f R\f R\f R\f R\f", "GetFileAttributesW(Str R UInt)",
		"FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"failed 0 files 16383 R\0000000000 R\0000000000 R\0000000000 R\0000000000 R\0000000000 R\0000000000",
		"GetFileAttributesW(Str R UInt)", "FindFirstFileW(Str R\* Ptr buffer592 Ptr)", "FindClose(Ptr 70 Int)",
		"failed 1 files 16383 R\0000000000 R\0000000000 R\0000000000 R\0000000000 R\0000000000 R\0000000000")
}
Test("system control: the unblock walk stops at its entry and path bounds (system-control-file-calls)",
	_SCF_Bounds)

_SCF_Displays() {
	PlatformChildExpect("system_control_files.ahk", "displays",
		"GetDisplayConfigBufferSizes(UInt 4 Ptr address Ptr address)", "room 432", "room 192",
		"QueryDisplayConfig(UInt 4 Ptr address Ptr address Ptr address Ptr address Ptr address)",
		"paths 6 modes 3 topology 1", "path bytes 432 count 6", "-> <4>",
		"GetDisplayConfigBufferSizes(UInt 1 Ptr address Ptr address)", "room 432", "room 192",
		"QueryDisplayConfig(UInt 1 Ptr address Ptr address Ptr address Ptr address Ptr 0)",
		"paths 6 modes 3 topology 0", "path bytes 432 count 6", "-> <5>",
		"GetDisplayConfigBufferSizes(UInt 1 Ptr address Ptr address)", "room 432", "room 192",
		"QueryDisplayConfig(UInt 1 Ptr address Ptr address Ptr address Ptr address Ptr 0)",
		"paths 6 modes 3 topology 0", "path bytes 432 count 6", "-> <4>",
		"GetDisplayConfigBufferSizes(UInt 1 Ptr address Ptr address)", "room 72", "room 64",
		"QueryDisplayConfig(UInt 1 Ptr address Ptr address Ptr address Ptr address Ptr 0)",
		"paths 0 modes 0 topology 0", "path bytes 72 count 0", "-> <0>",
		"SetDisplayConfig(UInt 0 Ptr 0 UInt 0 Ptr 0 UInt 130)", "-> <87>",
		"GetDisplayConfigBufferSizes(UInt 4 Ptr address Ptr address)", "room 72", "room 64",
		"QueryDisplayConfig(UInt 4 Ptr address Ptr address Ptr address Ptr address Ptr address)",
		"paths 0 modes 0 topology 1", "GetDisplayConfigBufferSizes(UInt 4 Ptr address Ptr address)", "room 72",
		"room 64", "QueryDisplayConfig(UInt 4 Ptr address Ptr address Ptr address Ptr address Ptr address)",
		"paths 0 modes 0 topology 1", "GetDisplayConfigBufferSizes(UInt 4 Ptr address Ptr address)", "room 72",
		"room 64", "QueryDisplayConfig(UInt 4 Ptr address Ptr address Ptr address Ptr address Ptr address)",
		"paths 0 modes 0 topology 1", "OSError 122 in QueryDisplayConfig ",
		"GetDisplayConfigBufferSizes(UInt 4 Ptr address Ptr address)", "room 72", "room 64",
		"QueryDisplayConfig(UInt 4 Ptr address Ptr address Ptr address Ptr address Ptr address)",
		"paths 0 modes 0 topology 1", "OSError 31 in QueryDisplayConfig ",
		"GetDisplayConfigBufferSizes(UInt 4 Ptr address Ptr address)", "OSError 50 in GetDisplayConfigBufferSizes ",
		"SetDisplayConfig(UInt 1 Int)", "-> <1>")
}
Test("system control: display queries make room for every row and report refusals (system-control-file-calls)",
	_SCF_Displays)
