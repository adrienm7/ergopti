; tests/unit/core/fs/test_small_doors_steps.ahk

; ==============================================================================
; MODULE: The Smallest Doors To Windows
; DESCRIPTION:
; Every adapter of a few native calls with each call refused, the checks of a file
; system's owner, the refused writes of a session and the scripts of a page
; (small_doors_body.ahk). A line is what is given, then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class doorsPiece {
	static Lease := "Str,NativeFolderPickerLease,Ptr"
	static Half := "a native publication in this session was not fully acknowledged; restart before further writes"
	static Receipt := "raised ValueError A partial TOML publication requires a real incomplete rename receipt."
	static Reason := "raised ValueError TOML_RefuseWrites needs a path and a reason"
	static Digits := "raised ValueError The driver control token needs an even number of digits."
	static OwnerMap := "raised TypeError FileSystem must be a Map"
	static Failed := "E<WebViewScript,context: script operation failed (phase=native, script_length=3, error_type="
	static Told := "E<WebViewScript,context: script operation failed (phase=callback, script_length=3, error_type="
	static Well := "D<WebViewScript,context: native script call completed (script_length=3).>"
	static Convert := "WideCharToMultiByte(Kernel32,UInt,65001,UInt,"
}

; Files, the database, and a local command.
_doors_Files() {
	P := doorsPiece
	return ["drive", "1 | GetDriveTypeW(Kernel32,Str,D:\,UInt)",
		"drive without GetDriveTypeW1", "0 |",
		"drive without GetDriveTypeW1 raising", "raised Error no GetDriveTypeW1 |",
		"drive of nothing", "raised ValueError A drive type query requires a drive root. |",
		"drive of a number", "raised ValueError A drive type query requires a drive root. |",
		"bytes of a column", "1 | at 99(99,Ptr,7,Int,3,Int)",
		"bytes of a column without at 991", "0 |",
		"bytes of a column without at 991 raising", "raised Error no at 991 |",
		"whole statement", "1 | sqlite3_complete(sqlite3,Ptr,8,Int)",
		"whole statement without sqlite3_complete1", "0 |",
		"whole statement without sqlite3_complete1 raising", "raised Error no sqlite3_complete1 |",
		"whole statement without sqlite3_complete1 answering Integer -1", "1 |",
		"message", "1 | RegisterWindowMessageW(User32,Str,name,UInt)",
		"message without RegisterWindowMessageW1", "raised OSError " . OSError(5).Message . " at DriverControl_RegisterMessage [The driver control message could not be registered.] |",
		"message without RegisterWindowMessageW1 raising", "raised Error no RegisterWindowMessageW1 |",
		"message without a name", "raised ValueError The driver control message needs a name. |",
		"message of a number", "raised ValueError The driver control message needs a name. |",
		"token", "070e15 | BCryptGenRandom(bcrypt,Ptr,0,Ptr,<3>,UInt,3,UInt,2,UInt)",
		"token without BCryptGenRandom1 answering Integer 1", "raised OSError " . OSError(5).Message . " at DriverControl_RandomHex [The driver control token could not be generated.] |",
		"token without BCryptGenRandom1 raising", "raised Error no BCryptGenRandom1 |",
		"token of 0 Integer", P.Digits . " |",
		"token of -2 Integer", P.Digits . " |",
		"token of 1 Integer", P.Digits . " |",
		"token of 3 Integer", P.Digits . " |",
		"token of 2 Integer", "07 | BCryptGenRandom(bcrypt,Ptr,0,Ptr,<1>,UInt,1,UInt,2,UInt)",
		"token of 2.0 Float", P.Digits . " |",
		"token of 2 String", P.Digits . " |"]
}

; The folder dialog of Windows.
_doors_Dialog1() {
	P := doorsPiece
	return ["start", "1 | CoInitializeEx(Ole32,Ptr,0,UInt,2,Int)",
		"start without CoInitializeEx1", "0 |",
		"start without CoInitializeEx1 raising", "raised Error no CoInitializeEx1 |",
		"end", "- | CoUninitialize(Ole32)",
		"end without CoUninitialize1", "- |",
		"end without CoUninitialize1 raising", "raised Error no CoUninitialize1 |",
		"process", "1 | GetCurrentProcessId(Kernel32,UInt)",
		"process without GetCurrentProcessId1", "0 |",
		"process without GetCurrentProcessId1 raising", "raised Error no GetCurrentProcessId1 |",
		"thread", "1 | GetCurrentThreadId(Kernel32,UInt)",
		"thread without GetCurrentThreadId1", "0 |",
		"thread without GetCurrentThreadId1 raising", "raised Error no GetCurrentThreadId1 |",
		"exists", "1 | IsWindow(User32,Ptr,5)",
		"exists without IsWindow1", "0 |",
		"exists without IsWindow1 raising", "raised Error no IsWindow1 |",
		"exists for none", "0 |",
		"claim", "0 | GetPropW(User32,Ptr,5," . P.Lease . ")",
		"claim without GetPropW1", "1 | SetPropW(User32,Ptr,5," . P.Lease . ",6,Int)",
		"claim without GetPropW1 raising", "raised Error no GetPropW1 |",
		"claim of a free window", "1 | GetPropW(User32,Ptr,5," . P.Lease . ") SetPropW(User32,Ptr,5," . P.Lease . ",6,Int)",
		"claim refused", "0 | GetPropW(User32,Ptr,5," . P.Lease . ") SetPropW(User32,Ptr,5," . P.Lease . ",6,Int)",
		"claim answered less than 0", "1 | GetPropW(User32,Ptr,5," . P.Lease . ") SetPropW(User32,Ptr,5," . P.Lease . ",6,Int)",
		"owns", "1 | GetPropW(User32,Ptr,5," . P.Lease . ")",
		"owns without GetPropW1", "0 |",
		"owns without GetPropW1 raising", "raised Error no GetPropW1 |",
		"owns another", "0 | GetPropW(User32,Ptr,5," . P.Lease . ")",
		"owns another without GetPropW1", "0 |",
		"owns another without GetPropW1 raising", "raised Error no GetPropW1 |",
		"matches", "1 | IsWindow(User32,Ptr,5) GetWindowThreadProcessId(User32,Ptr,5,UInt*,&,UInt)",
		"matches without IsWindow1", "0 |",
		"matches without GetWindowThreadProcessId1", "0 |",
		"matches without IsWindow1 raising", "raised Error no IsWindow1 |",
		"matches without GetWindowThreadProcessId1 raising", "raised Error no GetWindowThreadProcessId1 |",
		"matches another process", "0 | IsWindow(User32,Ptr,5) GetWindowThreadProcessId(User32,Ptr,5,UInt*,&,UInt)",
		"matches another process without IsWindow1", "0 |",
		"matches another process without GetWindowThreadProcessId1", "0 |",
		"matches another process without IsWindow1 raising", "raised Error no IsWindow1 |",
		"matches another process without GetWindowThreadProcessId1 raising", "raised Error no GetWindowThreadProcessId1 |",
		"matches another thread", "0 | IsWindow(User32,Ptr,5) GetWindowThreadProcessId(User32,Ptr,5,UInt*,&,UInt)",
		"matches another thread without IsWindow1", "0 |",
		"matches another thread without GetWindowThreadProcessId1", "0 |",
		"matches another thread without IsWindow1 raising", "raised Error no IsWindow1 |",
		"matches another thread without GetWindowThreadProcessId1 raising", "raised Error no GetWindowThreadProcessId1 |",
		"matches none", "0 |",
		"root", "0 44 | SHParseDisplayName(Shell32,Str,C:\,Ptr,0,Ptr*,&,UInt,0,Ptr,0,Int)",
		"root without SHParseDisplayName1", "0 44 |",
		"root without SHParseDisplayName1 raising", "raised Error no SHParseDisplayName1 |",
		"root freed", "- | CoTaskMemFree(Ole32,Ptr,44)",
		"root freed without CoTaskMemFree1", "- |",
		"root freed without CoTaskMemFree1 raising", "raised Error no CoTaskMemFree1 |",
		"callback", "77 | callback(Door,F,4)",
		"callback without callback1", "0 |",
		"callback without callback1 raising", "raised Error no callback1 |",
		"callback freed", "- | callback freed(77)",
		"callback freed without callback freed1", "- |",
		"callback freed without callback freed1 raising", "raised Error no callback freed1 |",
		"browse", "1 | SHBrowseForFolderW(Shell32,Ptr,<8>,Ptr)",
		"browse without SHBrowseForFolderW1", "0 |",
		"browse without SHBrowseForFolderW1 raising", "raised Error no SHBrowseForFolderW1 |",
		"caption", "1 | IsWindow(User32,Ptr,5) SetWindowTextW(User32,Ptr,5,Str,title,Int)",
		"caption without IsWindow1", "0 |",
		"caption without SetWindowTextW1", "0 |",
		"caption without IsWindow1 raising", "raised Error no IsWindow1 |",
		"caption without SetWindowTextW1 raising", "raised Error no SetWindowTextW1 |",
		"caption without IsWindow1 answering Integer -1", "1 | SetWindowTextW(User32,Ptr,5,Str,title,Int)",
		"caption without SetWindowTextW1 answering Integer -1", "1 |",
		"first folder", "- | SendMessageW(User32,Ptr,5,UInt,1127,Ptr,1,Str,C:\x,Ptr)",
		"first folder without SendMessageW1", "- |",
		"first folder without SendMessageW1 raising", "raised Error no SendMessageW1 |",
		"close", "1 | PostMessageW(User32,Ptr,5,UInt,16,Ptr,0,Ptr,0,Int)"]
}

; The folder dialog of Windows.
_doors_Dialog2() {
	return ["close without PostMessageW1", "0 |",
		"close without PostMessageW1 raising", "raised Error no PostMessageW1 |",
		"close without PostMessageW1 answering Integer -1", "1 |",
		"path", "C:\chosen | SHGetPathFromIDListW(Shell32,Ptr,44,Ptr,<520>,Int)",
		"path without SHGetPathFromIDListW1", "- |",
		"path without SHGetPathFromIDListW1 raising", "raised Error no SHGetPathFromIDListW1 |"]
}

; Numbers and texts, by address.
_doors_Texts() {
	P := doorsPiece
	return ["finite 1", "1 |",
		"finite 2", "1 |",
		"finite 3", "1 | _finite(msvcrt,double,1.5,cdecl int)",
		"finite 3 without _finite1", "0 |",
		"finite 3 without _finite1 raising", "raised Error no _finite1 |",
		"finite 4", "0 |",
		"finite 5", "0 |",
		"finite 6", "1 | _finite(msvcrt,double,5.0,cdecl int)",
		"finite 6 without _finite1", "0 |",
		"finite 6 without _finite1 raising", "raised Error no _finite1 |",
		"finite 7", "0 |",
		"run without", "1 | wcscspn(msvcrt,Ptr,100,Ptr,<4>,Cdecl UPtr)",
		"run without without wcscspn1", "0 |",
		"run without without wcscspn1 raising", "raised Error no wcscspn1 |",
		"run within", "1 | wcsspn(msvcrt,Ptr,100,Ptr,<4>,Cdecl UPtr)",
		"run within without wcsspn1", "0 |",
		"run within without wcsspn1 raising", "raised Error no wcsspn1 |",
		"bounded length", "1 | wcsnlen(msvcrt,Ptr,100,UPtr,9,Cdecl UPtr)",
		"bounded length without wcsnlen1", "0 |",
		"bounded length without wcsnlen1 raising", "raised Error no wcsnlen1 |",
		"well formed of -1", "1 |",
		"bytes of -1", "0 |",
		"well formed of 0", "1 |",
		"bytes of 0", "0 |",
		"well formed of 1", "1 | " . P.Convert . "128,Ptr,100,Int,1,Ptr,0,Int,0,Ptr,0,Ptr,0,Int)",
		"well formed of 1 without WideCharToMultiByte1", "0 |",
		"well formed of 1 without WideCharToMultiByte1 raising", "raised Error no WideCharToMultiByte1 |",
		"well formed of 1 without WideCharToMultiByte1 answering Integer -1", "0 |",
		"bytes of 1", "1 | " . P.Convert . "0,Ptr,100,Int,1,Ptr,0,Int,0,Ptr,0,Ptr,0,Int)",
		"bytes of 1 without WideCharToMultiByte1", "0 |",
		"bytes of 1 without WideCharToMultiByte1 raising", "raised Error no WideCharToMultiByte1 |",
		"well formed of 2", "1 | " . P.Convert . "128,Ptr,100,Int,2,Ptr,0,Int,0,Ptr,0,Ptr,0,Int)",
		"well formed of 2 without WideCharToMultiByte1", "0 |",
		"well formed of 2 without WideCharToMultiByte1 raising", "raised Error no WideCharToMultiByte1 |",
		"well formed of 2 without WideCharToMultiByte1 answering Integer -1", "0 |",
		"bytes of 2", "1 | " . P.Convert . "0,Ptr,100,Int,2,Ptr,0,Int,0,Ptr,0,Ptr,0,Int)",
		"bytes of 2 without WideCharToMultiByte1", "0 |",
		"bytes of 2 without WideCharToMultiByte1 raising", "raised Error no WideCharToMultiByte1 |"]
}

; Who offers the file system.
_doors_Owners() {
	P := doorsPiece
	return ["owner of the needed", "[] |",
		"owner of all", "[ConditionalRemoval,PublicationReceipts,WriteLease] |",
		"owner that is none", P.OwnerMap . " |",
		"owner of nothing", "raised ValueError FileSystem lacks: append, configuration_ports, delete, exists, read, read_with_status, write, write_if_unchanged, write_if_unchanged_admitted |",
		"needs of an owner", "1 |",
		"needs of none", P.OwnerMap . " |",
		"capabilities of none", P.OwnerMap . " |",
		"capabilities of nothing", "[] |",
		"owner whose method is a word", "raised ValueError FileSystem lacks: append |",
		"owner without two methods", "raised ValueError FileSystem lacks: append, configuration_ports |",
		"owner by halves of ConditionalRemoval", "raised ValueError ConditionalRemoval is offered by halves, it lacks: remove_exact |",
		"owner by halves of PublicationReceipts", "raised ValueError PublicationReceipts is offered by halves, it lacks: publication_receipt_chain_restore |",
		"owner by halves of WriteLease", "raised ValueError WriteLease is offered by halves, it lacks: acquire_write_locks |"]
}

; The files a session must not write.
_doors_Refusals() {
	P := doorsPiece
	return ["refusals at first", "-/0 -/0 -/0 |",
		"refused", "newer/0 newer/0 -/0 |",
		"refused twice", "older/0 older/0 -/0 |",
		"half published", P.Half . "/1 " . P.Half . "/1 -/0 |",
		"half published, then refused", "newer/1 newer/1 -/0 |",
		"refused, then half published", P.Half . "/1 " . P.Half . "/1 -/0 |",
		"refused by an object without a part", "why/0 why/0 -/0 |",
		"refused by an object of no part", "why/0 why/0 -/0 |",
		"refused again after an object of no part", "newer/0 newer/0 -/0 |",
		"refused again after an object without a part", "newer/0 newer/0 -/0 |",
		"refused of <> <why>", P.Reason . " |",
		"refused of <a> <>", P.Reason . " |",
		"refused of <5> <why>", P.Reason . " |",
		"refused of <a> <5>", P.Reason . " |",
		"half published by receipt 1", P.Receipt . " |",
		"half published by receipt 2", P.Receipt . " |",
		"half published by receipt 3", P.Receipt . " |",
		"half published by receipt 4", P.Receipt . " |",
		"half published nowhere", "00 |"]
}

; A script given to a page.
_doors_Scripts1() {
	P := doorsPiece
	return ["script ended badly", "1 | script(a()) watched " . P.Failed . "Error, code=0).>",
		"script ended badly without script1", "1 | watched " . P.Failed . "Error, code=0).>",
		"script ended badly without watched1", "1 | " . P.Failed . "Error, code=0).>",
		"script ended badly without script1 raising", "0 | " . P.Failed . "Error, code=0).>",
		"script ended badly without watched1 raising", "0 | " . P.Failed . "Error, code=0).>",
		"script ended badly, told", "1 | script(a()) watched " . P.Failed . "Error, code=0).> settled([0])",
		"script ended badly, told without script1", "1 | watched " . P.Failed . "Error, code=0).> settled([0])",
		"script ended badly, told without watched1", "1 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended badly, told without settled1", "1 |",
		"script ended badly, told without script1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended badly, told without watched1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended badly, told without settled1 raising", "1 | " . P.Told . "Error, code=0).>",
		"script ended badly, told its result", "1 | script(a()) watched " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended badly, told its result without script1", "1 | watched " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended badly, told its result without watched1", "1 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended badly, told its result without settled1", "1 |",
		"script ended badly, told its result without script1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended badly, told its result without watched1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended badly, told its result without settled1 raising", "1 | " . P.Told . "Error, code=0).>",
		"script ended badly for Windows", "1 | script(a()) watched " . P.Failed . "OSError, code=5).>",
		"script ended badly for Windows without script1", "1 | watched " . P.Failed . "OSError, code=5).>",
		"script ended badly for Windows without watched1", "1 | " . P.Failed . "OSError, code=5).>",
		"script ended badly for Windows without script1 raising", "0 | " . P.Failed . "Error, code=0).>",
		"script ended badly for Windows without watched1 raising", "0 | " . P.Failed . "Error, code=0).>",
		"script ended badly for Windows, told", "1 | script(a()) watched " . P.Failed . "OSError, code=5).> settled([0])",
		"script ended badly for Windows, told without script1", "1 | watched " . P.Failed . "OSError, code=5).> settled([0])",
		"script ended badly for Windows, told without watched1", "1 | " . P.Failed . "OSError, code=5).> settled([0])",
		"script ended badly for Windows, told without settled1", "1 |",
		"script ended badly for Windows, told without script1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended badly for Windows, told without watched1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended badly for Windows, told without settled1 raising", "1 | " . P.Told . "Error, code=0).>",
		"script ended badly for Windows, told its result", "1 | script(a()) watched " . P.Failed . "OSError, code=5).> settled([0,])",
		"script ended badly for Windows, told its result without script1", "1 | watched " . P.Failed . "OSError, code=5).> settled([0,])",
		"script ended badly for Windows, told its result without watched1", "1 | " . P.Failed . "OSError, code=5).> settled([0,])",
		"script ended badly for Windows, told its result without settled1", "1 |",
		"script ended badly for Windows, told its result without script1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended badly for Windows, told its result without watched1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended badly for Windows, told its result without settled1 raising", "1 | " . P.Told . "Error, code=0).>",
		"script ended badly with a text", "1 | script(a()) watched " . P.Failed . "String, code=0).>",
		"script ended badly with a text without script1", "1 | watched " . P.Failed . "String, code=0).>",
		"script ended badly with a text without watched1", "1 | " . P.Failed . "String, code=0).>",
		"script ended badly with a text without script1 raising", "0 | " . P.Failed . "Error, code=0).>",
		"script ended badly with a text without watched1 raising", "0 | " . P.Failed . "Error, code=0).>",
		"script ended badly with a text, told", "1 | script(a()) watched " . P.Failed . "String, code=0).> settled([0])",
		"script ended badly with a text, told without script1", "1 | watched " . P.Failed . "String, code=0).> settled([0])",
		"script ended badly with a text, told without watched1", "1 | " . P.Failed . "String, code=0).> settled([0])",
		"script ended badly with a text, told without settled1", "1 |",
		"script ended badly with a text, told without script1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended badly with a text, told without watched1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended badly with a text, told without settled1 raising", "1 | " . P.Told . "Error, code=0).>",
		"script ended badly with a text, told its result", "1 | script(a()) watched " . P.Failed . "String, code=0).> settled([0,])",
		"script ended badly with a text, told its result without script1", "1 | watched " . P.Failed . "String, code=0).> settled([0,])",
		"script ended badly with a text, told its result without watched1", "1 | " . P.Failed . "String, code=0).> settled([0,])",
		"script ended badly with a text, told its result without settled1", "1 |",
		"script ended badly with a text, told its result without script1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended badly with a text, told its result without watched1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended badly with a text, told its result without settled1 raising", "1 | " . P.Told . "Error, code=0).>",
		"script ended never", "1 | script(a()) watched",
		"script ended never without script1", "1 | watched",
		"script ended never without watched1", "1 |",
		"script ended never without script1 raising", "0 | " . P.Failed . "Error, code=0).>",
		"script ended never without watched1 raising", "0 | " . P.Failed . "Error, code=0).>",
		"script ended never, told", "1 | script(a()) watched",
		"script ended never, told without script1", "1 | watched",
		"script ended never, told without watched1", "1 |",
		"script ended never, told without script1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended never, told without watched1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended never, told its result", "1 | script(a()) watched",
		"script ended never, told its result without script1", "1 | watched",
		"script ended never, told its result without watched1", "1 |"]
}

; A script given to a page.
_doors_Scripts2() {
	P := doorsPiece
	return ["script ended never, told its result without script1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended never, told its result without watched1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended well", "1 | script(a()) watched " . P.Well,
		"script ended well without script1", "1 | watched " . P.Well,
		"script ended well without watched1", "1 | " . P.Well,
		"script ended well without script1 raising", "0 | " . P.Failed . "Error, code=0).>",
		"script ended well without watched1 raising", "0 | " . P.Failed . "Error, code=0).>",
		"script ended well, told", "1 | script(a()) watched " . P.Well . " settled([1])",
		"script ended well, told without script1", "1 | watched " . P.Well . " settled([1])",
		"script ended well, told without watched1", "1 | " . P.Well . " settled([1])",
		"script ended well, told without settled1", "1 |",
		"script ended well, told without script1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended well, told without watched1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended well, told without settled1 raising", "1 | " . P.Told . "Error, code=0).>",
		"script ended well, told its result", "1 | script(a()) watched " . P.Well . ' settled([1,"x"])',
		"script ended well, told its result without script1", "1 | watched " . P.Well . ' settled([1,"x"])',
		"script ended well, told its result without watched1", "1 | " . P.Well . ' settled([1,"x"])',
		"script ended well, told its result without settled1", "1 |",
		"script ended well, told its result without script1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended well, told its result without watched1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended well, told its result without settled1 raising", "1 | " . P.Told . "Error, code=0).>",
		"script ended well with a number", "1 | script(a()) watched " . P.Well,
		"script ended well with a number without script1", "1 | watched " . P.Well,
		"script ended well with a number without watched1", "1 | " . P.Well,
		"script ended well with a number without script1 raising", "0 | " . P.Failed . "Error, code=0).>",
		"script ended well with a number without watched1 raising", "0 | " . P.Failed . "Error, code=0).>",
		"script ended well with a number, told", "1 | script(a()) watched " . P.Well . " settled([1])",
		"script ended well with a number, told without script1", "1 | watched " . P.Well . " settled([1])",
		"script ended well with a number, told without watched1", "1 | " . P.Well . " settled([1])",
		"script ended well with a number, told without settled1", "1 |",
		"script ended well with a number, told without script1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended well with a number, told without watched1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0])",
		"script ended well with a number, told without settled1 raising", "1 | " . P.Told . "Error, code=0).>",
		"script ended well with a number, told its result", "1 | script(a()) watched " . P.Well . " settled([1,])",
		"script ended well with a number, told its result without script1", "1 | watched " . P.Well . " settled([1,])",
		"script ended well with a number, told its result without watched1", "1 | " . P.Well . " settled([1,])",
		"script ended well with a number, told its result without settled1", "1 |",
		"script ended well with a number, told its result without script1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended well with a number, told its result without watched1 raising", "0 | " . P.Failed . "Error, code=0).> settled([0,])",
		"script ended well with a number, told its result without settled1 raising", "1 | " . P.Told . "Error, code=0).>",
		"script with callback 1", "raised TypeError WebView script outcome callback must be callable or integer zero |",
		"script with callback 2", "raised TypeError WebView script outcome callback must be callable or integer zero |",
		"script with callback 3", "raised TypeError WebView script outcome callback must be callable or integer zero |",
		"script with callback 4", "raised TypeError WebView script outcome callback must be callable or integer zero |",
		"script with callback 5", "raised TypeError A WebView script result needs a callback |",
		"script with callback 6", "1 | script(a()) watched " . P.Well . " settled([1])",
		"script with callback 7", "1 | script(a()) watched " . P.Well]
}

_doors_All() {
	Expected := _doors_Files()
	Expected.Push(_doors_Dialog1()*)
	Expected.Push(_doors_Dialog2()*)
	Expected.Push(_doors_Texts()*)
	Expected.Push(_doors_Owners()*)
	Expected.Push(_doors_Refusals()*)
	Expected.Push(_doors_Scripts1()*)
	Expected.Push(_doors_Scripts2()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\fs\small_doors_body.ahk"))
}
Test("small doors: each native call is given its exact arguments and its refusal is told (small-doors)", _doors_All)
