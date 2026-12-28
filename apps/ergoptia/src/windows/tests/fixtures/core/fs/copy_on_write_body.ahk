; tests/fixtures/core/fs/copy_on_write_body.ahk

; ==============================================================================
; MODULE: Copy-On-Write Overlay Over A Fake Windows
; DESCRIPTION:
; Builds, closes and abandons an overlay over stand-ins of Windows and SQLite,
; each call made to fail in turn. The report gives the calls in order with their
; values, so that a wrong flag, size or address shows. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\references.ahk

class COW {
	static Fail := "", Size := 0, Trace := "", Counts := Map(), Logs := "", File := 9, Answer := 0
	static Reset(Fail := "", Size := 0x25000) {
		this.Fail := Fail, this.Size := Size, this.Trace := "", this.Counts := Map(), this.Logs := "", this.File := 9, this.Answer := 0
		SQLiteCowRegions.ByDb := Map()
	}
	; Whether this call is the one asked to fail: its name and how many times it was made.
	static Fails(Name) {
		this.Counts[Name] := this.Counts.Get(Name, 0) + 1
		return this.Fail == Name . this.Counts[Name]
	}
}
class SQLiteConst {
	static OK := 0, DLL := "sql"
}
SQLite_StrToUtf8(Text, &Bytes) => (Bytes := Text, Text)
SQLite_Open(Path) => (COW.Trace .= " open(" . Path . ")", COW.Fails("open") ? 0 : 700)
SQLite_Exec(Db, Sql) => (COW.Trace .= " exec(" . Db . "," . Sql . ")", !COW.Fails("exec"))
LoggerError(Source, Text, Args*) => COW.Logs .= " E[" . Source . "] " . Format(Text, Args*)
LoggerWarn(Source, Text, Args*) => COW.Logs .= " W[" . Source . "] " . Format(Text, Args*)

DllCall(Target, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	Name := RegExReplace(Target, "^.*\\"), Items := [], Text := ""
	if Name == "GetCurrentProcessId"
		return ProcessExist()
	loop Parts.Length // 2 {
		Item := Parts[A_Index * 2]
		Items.Push(Item)
		if Name == "ReadFile" && (Item is Buffer)
			Item := Format("{:#x}", NumGet(Item, 16, "UInt")) . "+" . Format("{:#x}", NumGet(Item, 20, "UInt")) . "of" . (NumGet(Item, 0, "Int64") | NumGet(Item, 8, "Int64") | NumGet(Item, 24, "Int64"))
		Text .= (A_Index > 1 ? "," : "") . (IsObject(Item) ? "&" : (Item is Integer) && Item > 99 ? Format("{:#x}", Item) : Item)
	}
	; Each value has a type, and so has the answer of most functions.
	for At, Part in Parts
		if (Mod(At, 2) && !(Part ~= "^(Ptr|UPtr|UInt|UInt64|Int|Int64)\*?\z"))
			Text .= " untyped " . At
	COW.Trace .= " " . Name . "(" . Text . ")"
	if COW.Fail == "raise " . Name
		throw Error("broken")
	A_LastError := 5
	Failed := COW.Fails(Name)
	switch Name {
		case "sqlite3_file_control":
			%Items[4]% := COW.File
			return Failed ? 12 : COW.Answer
		case "GetFileSizeEx": %Items[2]% := COW.Size
		case "ReadFile": %Items[4]% := COW.Fail == "short" ? Items[3] - 1 : Items[3]
		case "CreateFileMappingW": return Failed ? 0 : 50
		case "VirtualAlloc2": return Failed ? 0 : (Items[2] ? Items[2] : 0x1000000)
		case "MapViewOfFile3": return Failed ? 0 : Items[3]
		case "sqlite3_deserialize", "sqlite3_close", "sqlite3_close_v2": return Failed ? 5 : 0
	}
	return !Failed
}
#Include ..\..\..\..\core\fs\adapters\sqlite_copy_on_write.ahk

COW_Tell(Label, Work) {
	try Answer := Work.Call()
	catch as Err
		Answer := Type(Err) . (Err is OSError ? " " . Err.Number . " " . Err.What : " " . Err.Message)
	FileAppend(Label . ": " . Answer . " |" . COW.Trace . " |" . COW.Logs . "`n", A_Args[1], "UTF-8-RAW")
}
COW_Open(Slack := 0x10000) => SQLite_OpenCopyOnWrite(33, Slack, 256)
OnError((Err, *) => (FileAppend("failed: " . Err.Message . "`n", A_Args[1], "UTF-8-RAW"), ExitApp(1)))

COW.Reset(), COW_Tell("whole", COW_Open)
FileAppend("known: " . SQLite_IsCopyOnWrite(700) . SQLite_IsCopyOnWrite(33) . "`n", A_Args[1], "UTF-8-RAW")
COW.Trace := "", COW_Tell("close", () => SQLite_CloseCopyOnWrite(700))
FileAppend("forgotten: " . SQLite_IsCopyOnWrite(700) . "`n", A_Args[1], "UTF-8-RAW")
COW.Reset(, 0x1000), COW_Tell("small", COW_Open)
COW.Trace := "", COW_Tell("close small", () => SQLite_CloseCopyOnWrite(700))
COW.Reset(, 0x20000), COW_Tell("exact", COW_Open)
; The room asked for ends on a granule, then one byte after it.
COW.Reset(), COW_Tell("room to a granule", () => COW_Open(0xB000))
COW.Reset(), COW_Tell("room past a granule", () => COW_Open(0xB001))
for Step in ["sqlite3_file_control1", "GetFileSizeEx1", "CreateFileMappingW1", "VirtualAlloc21", "VirtualFree1", "MapViewOfFile31",
		"VirtualAlloc22", "ReadFile1", "short", "open1", "sqlite3_deserialize1", "exec1"] {
	COW.Reset(Step), COW_Tell(Step, COW_Open)
}
COW.Reset("VirtualAlloc22", 0x1000), COW_Tell("small room refused", COW_Open)
COW.Reset(, 0), COW_Tell("empty file", COW_Open)
COW.Reset("raise CreateFileMappingW"), COW_Tell("raised", COW_Open)
COW.Reset(, 1), COW_Tell("one byte", COW_Open)
for Held in [0, -1] {
	COW.Reset(), COW.File := Held
	COW_Tell("file handle " . Held, COW_Open)
}
for Args in [[0, 1, 1], [33, 0, 1], [33, "1", 1], [33, 1, 0], [33, 1, "1"]] {
	COW.Reset()
	COW_Tell("refused " . A_Index, SQLite_OpenCopyOnWrite.Bind(Args*))
}
COW.Reset(), COW_Tell("smallest", () => SQLite_OpenCopyOnWrite(33, 1, 1))
; Statements still borrow it: SQLite refuses the close.
COW.Reset(), COW_Open(), COW.Trace := "", COW.Counts := Map(), COW.Fail := "sqlite3_close1"
COW_Tell("borrowed", () => SQLite_CloseCopyOnWrite(700) . SQLite_IsCopyOnWrite(700))
COW.Trace := "", COW.Counts := Map()
COW_Tell("abandoned", () => (SQLite_AbandonCopyOnWrite(700), SQLite_IsCopyOnWrite(700)))
COW.Reset(), COW_Open(), COW.Trace := "", COW.Counts := Map()
COW_Tell("abandoned free", () => (SQLite_AbandonCopyOnWrite(700), SQLite_IsCopyOnWrite(700)))
; Memory Windows does not take back is told, once per overlay.
for Step in ["UnmapViewOfFile1", "VirtualFree1"] {
	COW.Reset(), COW_Open(), COW.Trace := "", COW.Counts := Map(), COW.Fail := Step
	COW_Tell("kept by " . Step, () => SQLite_CloseCopyOnWrite(700))
}
COW.Reset(, 0x1000), COW_Open(), COW.Trace := "", COW.Counts := Map(), COW.Fail := "VirtualFree1"
COW_Tell("kept small", () => SQLite_CloseCopyOnWrite(700))
COW.Reset(), COW_Tell("far tail", () => _SQLiteCow_ReadAt(9, 0x300020000, 0x77000, 0x500))
Region := Map("base", 0x1000000, "head", 0), COW.Reset()
COW_Tell("released once", () => (_SQLiteCow_Release(Region), _SQLiteCow_Release(Region), 1))
ExitApp(0)
