; tests/fixtures/core/fs/sqlite_refusals_body.ahk

; ==============================================================================
; MODULE: SQLite Wrapper Over A Fake SQLite
; DESCRIPTION:
; The SQLite wrapper over stand-ins of its library, each call made to fail in
; turn. The report gives the answer, the calls that matter and the log, and
; tells a handle, a statement, a backup or a library reference left open.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\references.ahk

global _VendorDir := "vendor"

; Addresses and handles are numbers this script gives out; what they open is
; counted by kind until it is closed.
class FSQ {
	static Fail := "", Trace := "", Faults := "", Logs := "", Counts := Map(), Open := Map(), Exports := Map(), Next := 1000
	static Rows := 0, Seen := 0, NoPointer := "", Stuck := false, Napped := 0
	static Reset(Fail := "", Rows := 0) {
		this.Fail := Fail, this.Rows := Rows, this.Seen := 0, this.Trace := "", this.Faults := "", this.Logs := "", this.Counts := Map()
		this.Open := Map(), this.Stuck := false, this.NoPointer := "", this.Napped := 0
	}
	static Give(Kind) => (this.Next += 1, this.Open[this.Next] := Kind, this.Next)
	static Take(Handle, Kind) {
		if this.Open.Get(Handle, "") != Kind
			this.Faults .= " closed " . Kind . " " . Handle
		else
			this.Open.Delete(Handle)
	}
	static Left() {
		Kinds := ""
		for , Kind in this.Open
			Kinds .= Kind . " "
		return Kinds
	}
	static Fails(Name) {
		this.Counts[Name] := this.Counts.Get(Name, 0) + 1
		if this.Fail == "raise " . Name . this.Counts[Name]
			throw Error("broken")
		return this.Fail == Name . this.Counts[Name]
	}
}
LoggerError(Source, Text, Args*) => FSQ.Logs .= " E[" . Source . "] " . Format(Text, Args*)
LoggerWarn(*) => 0
Sleep(Ms) => FSQ.Napped += Ms == -1 ? 1 : 100

DllCall(Target, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	Name := FSQ.Exports.Get(Target, RegExReplace(Target, "^.*\\")), Items := []
	if Name == "GetCurrentProcessId"
		return ProcessExist()
	loop Parts.Length // 2
		Items.Push(Parts[A_Index * 2])
	for At, Part in Parts
		if (Mod(At, 2) && !(Part ~= "^(Ptr|UInt|Int|Int64|Double|Str|AStr)\*?\z"))
			FSQ.Faults .= " untyped " . Name
	Failed := FSQ.Fails(Name)
	A_LastError := 126
	switch Name {
		case "LoadLibraryW":
			FSQ.Trace .= " load:" . Items[1]
			return Failed ? 0 : FSQ.Give("library")
		case "FreeLibrary":
			if !Failed
				FSQ.Take(Items[1], "library")
			return !Failed
		case "GetProcAddress":
			if Failed
				return 0
			FSQ.Next += 1, FSQ.Exports[FSQ.Next] := Items[2]
			return FSQ.Next
		case "sqlite3_libversion":
			static Version := FSQ_Bytes("3.é")
			return Failed ? 0 : Version.Ptr
		case "sqlite3_open_v2":
			FSQ.Trace .= " open:" . StrGet(Items[1], "UTF-8") . "/" . Items[3] . "/" . Items[4]
			if FSQ.NoPointer != "open"
				%Items[2]% := FSQ.Give("database")
			return Failed ? 14 : 0
		case "sqlite3_close", "sqlite3_close_v2":
			FSQ.Trace .= " " . SubStr(Name, 9)
			if !Failed
				FSQ.Take(Items[1], "database")
			return Failed ? 5 : 0
	}
	return FSQ_Statement(Name, Items, Failed)
}
FSQ_Statement(Name, Items, Failed) {
	switch Name {
		case "sqlite3_prepare_v2":
			if (Items[3] != -1)
				FSQ.Faults .= " a length"
			%Items[4]% := (Failed || FSQ.NoPointer == "prepare") ? 0 : FSQ.Give("statement")
			; The text ends at its next semicolon, as SQLite's tail does.
			if Items[5] {
				Text := StrGet(Items[2], "UTF-8")
				FSQ.Trace .= " sql:" . Text
				%Items[5]% := FSQ.Stuck == "null" ? 0 : FSQ.Stuck ? Items[2] : Items[2] + StrPut(SubStr(Text, 1, InStr(Text, ";") || StrLen(Text)), "UTF-8") - 1
			} else
				FSQ.Trace .= " sql:" . StrGet(Items[2], "UTF-8")
			return Failed ? 1 : 0
		case "sqlite3_step":
			FSQ.Seen += 1
			return Failed ? 19 : FSQ.Seen <= FSQ.Rows ? 100 : 101
		case "sqlite3_finalize":
			FSQ.Take(Items[1], "statement")
			return Failed ? 10 : 0
		case "sqlite3_progress_handler":
			FSQ.Trace .= " progress:" . Items[2] . "/" . (Items[3] != 0) . "/" . Items[4]
		case "sqlite3_extended_errcode": return 787
		case "sqlite3_errstr":
			static Refusal := FSQ_Bytes("refusé")
			return Refusal.Ptr
		case "sqlite3_column_count": return 0
		case "sqlite3_get_autocommit": return !Failed
		case "sqlite3_backup_init":
			FSQ.Trace .= " init:" . StrGet(Items[2], "UTF-8") . "/" . StrGet(Items[4], "UTF-8")
			return Failed ? 0 : FSQ.Give("backup")
		case "sqlite3_backup_step":
			FSQ.Trace .= " pages:" . Items[2]
			return Failed ? 10 : 101
		case "sqlite3_backup_finish":
			FSQ.Take(Items[1], "backup")
			return Failed ? 10 : 0
	}
	return 0
}
FSQ_Bytes(Text) => (Bytes := Buffer(StrPut(Text, "UTF-8")), StrPut(Text, Bytes, "UTF-8"), Bytes)

FSQ_Tell(Label, Work, Fail := "", Rows := 0) {
	FSQ.Reset(Fail, Rows)
	FSQ_Told(Label . (Fail == "" ? "" : " " . Fail), Work)
}
FSQ_Told(Label, Work) {
	try Answer := Work.Call()
	catch as Err
		Answer := "raised " . Type(Err) . " " . (Err is OSError ? Err.Number . Err.Extra : Err.Message)
	if IsObject(Answer)
		Answer := "rows " . Answer.Length
	FileAppend(Label . ": " . (Answer is String || Answer < 1000 ? Answer : "handle") . " |" . FSQ.Trace . " | left=" . Trim(FSQ.Left()) . " faults="
		. FSQ.Faults . " naps=" . FSQ.Napped . " |" . FSQ.Logs . "`n", A_Args[1], "UTF-8-RAW")
}
OnError((Err, *) => (FileAppend("failed: " . Err.Message . " " . Err.Line . "`n", A_Args[1], "UTF-8-RAW"), ExitApp(1)))
#Include ..\..\..\..\core\fs\engine\sqlite3.ahk
#Include sqlite_refusals_scenarios.ahk
