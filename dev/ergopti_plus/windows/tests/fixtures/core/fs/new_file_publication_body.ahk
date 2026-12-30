; tests/fixtures/core/fs/new_file_publication_body.ahk

; ==============================================================================
; MODULE: New File Publication Over A Fake Windows
; DESCRIPTION:
; Publishes one staged file over stand-ins of the native calls and of the file
; system adapter, each step made to fail in turn. Every line of the report tells
; the receipt, what was called, the handles left open and what Windows or the
; caller would have to complain about. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\references.ahk

class NFP {
	static Fail := "", Length := 0, Trace := "", Faults := "", Open := Map(), Next := 40, Copied := 0, Opens := 0, Names := [], Other := ""
	static Reset(Fail, Length) {
		this.Fail := Fail, this.Length := Length, this.Trace := "", this.Faults := "", this.Open := Map(), this.Copied := 0
		this.Opens := 0, this.Names := [], this.Other := ""
	}
	static Fault(Text) => this.Faults .= " " . Text
	static Expect(Good, Text) => Good ? 0 : this.Fault(Text)
	static Give(Kind) => (this.Next += 1, this.Open[this.Next] := Kind, this.Next)
	static Take(Handle) {
		if !this.Open.Has(Handle)
			return this.Fault("closed a handle nobody holds")
		this.Open.Delete(Handle)
	}
	; The step fails when it is the one asked for, "raise" before its name throws.
	static Fails(Step) {
		if this.Fail == "raise " . Step
			throw Error("broken")
		return this.Fail == Step
	}
}
class NFP_Reader {
	__New() => (this.Handle := NFP.Give("reader"), this.Pos := 3)
	Length => NFP.Length
	RawRead(Bytes, Count) {
		NFP.Expect(this.Pos == 0 && Count <= Bytes.Size, "read from another place")
		return NFP.Fails("read") ? 0 : Count
	}
	Close() => NFP.Take(this.Handle)
}
FSOpenStrict(Path, Mode, Encoding) {
	NFP.Opens += 1, NFP.Trace .= " open:" . Path
	NFP.Expect(Mode == "r-wd" && Encoding == "UTF-8-RAW", "opened as " . Mode . " " . Encoding)
	return NFP.Fails("open" . NFP.Opens) ? 0 : NFP_Reader()
}
FSFolderPath(Path) => Path == "D:" ? "D:\" : Path
FSResolveDirectoryPath(Path) => Path == A_WorkingDir ? "HERE" : Path == "D:\" ? Path : "<" . Path . ">"
_FSNativeWrite(Handle, Bytes, Count, &Written) {
	Written := NFP.Fails("short write") ? Count - 1 : Count, NFP.Copied += Written
	return !NFP.Fails("write")
}
FSHandleSnapshot(Handle) {
	Kind := NFP.Open.Get(Handle, "closed")
	if NFP.Fails("no answer " . Kind)
		return Map()
	Snapshot := Map("ok", !NFP.Fails("snapshot " . Kind), "volume", 5, "index_high", 6, "index_low", 7, "size", NFP.Length)
	if Kind == "reader" && Snapshot.Has(NFP.Other)
		Snapshot[NFP.Other] += 1
	if NFP.Fails("size")
		Snapshot["size"] += 1
	return Snapshot
}
DllCall(Target, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	Name := RegExReplace(Target, "^.*\\"), Items := []
	if Name == "GetCurrentProcessId"
		return ProcessExist()
	loop Parts.Length // 2
		Items.Push(Parts[A_Index * 2])
	if Name == "CreateFileW" {
		; Read, write and delete access; shared with nobody; only a new, normal file.
		NFP.Expect(Items[2] == 0xC0010000 && Items[3] == 0 && Items[4] == 0 && Items[5] == 1 && Items[6] == 0x80 && Items[7] == 0,
			"created otherwise")
		NFP.Names.Push(Items[1]), NFP.Trace .= " create"
		return NFP.Fails("create") ? -1 : NFP.Give("writer")
	}
	NFP.Expect(NFP.Open.Has(Items[1]), Name . " on a closed handle")
	if Name == "FlushFileBuffers"
		return !NFP.Fails("flush")
	if Name == "CloseHandle" {
		NFP.Trace .= " close"
		if NFP.Fails("close")
			return 0
		NFP.Take(Items[1])
		return 1
	}
	if Items[2] == 4 {
		NFP.Trace .= " delete"
		NFP.Expect(Items[4] == 1 && NumGet(Items[3], "UChar") == 1, "a deletion of another size or value")
		return !NFP.Fails("delete")
	}
	NFP_Rename(Items)
	return !NFP.Fails("rename")
}
; FILE_RENAME_INFO on 64-bit Windows: the replace flag at 0, the root folder at 8,
; the byte length of the name at 16 and the name at 20.
NFP_Rename(Items) {
	Info := Items[3], Bytes := NumGet(Info, 16, "UInt")
	NFP.Expect(Items[2] == 3 && Items[4] == Info.Size && Info.Size >= 20 + Bytes, "a rename of another shape")
	NFP.Expect(NumGet(Info, 0, "Int64") == 0 && NumGet(Info, 8, "Int64") == 0, "a rename that replaces")
	NFP.Trace .= " rename:" . StrGet(Info.Ptr + 20, Bytes // 2, "UTF-16") . "/" . Bytes
}

NFP_Tell(Label, Destination := "C:\out\new.bin", Length := 100000, Other := "") {
	NFP.Reset(Label, Length), NFP.Other := Other
	try {
		Receipt := FSPublishCreateOwned("C:\in\stage.bin", Destination)
		Answer := (Receipt is Map) ? Receipt["published"] . "," . (IsObject(Receipt["snapshot"]) ? Receipt["snapshot"]["size"] : Receipt["snapshot"]) : "no receipt"
	} catch as Err
		Answer := "raised " . Err.Message
	FileAppend(Label . Other . ": " . Answer . " copied=" . NFP.Copied . " open=" . NFP.Open.Count . " faults=" . NFP.Faults . " calls=" . NFP.Trace . "`n", A_Args[1], "UTF-8-RAW")
}
OnError((Err, *) => (FileAppend("failed: " . Err.Message . "`n", A_Args[1], "UTF-8-RAW"), ExitApp(1)))
#Include ..\..\..\..\core\fs\adapters\file_publication.ahk

NFP_Tell("whole")
Sibling := NFP.Names[1]
NFP_Tell("empty", , 0)
NFP_Tell("here", "new.bin", 10)
FileAppend("siblings: " . (NFP.Names[1] != Sibling) . " " . RegExReplace(Sibling, "\.\w+-stage\." . ProcessExist() . "\.\d+$", ".STAGE")
	. " " . (Integer(RegExReplace(NFP.Names[1], "^.*\.")) > Integer(RegExReplace(Sibling, "^.*\."))) . "`n", A_Args[1], "UTF-8-RAW")
NFP_Tell("no name", "C:\out\")
NFP_Tell("root", "D:\new.bin")
for Step in ["open1", "raise open1", "create", "read", "write", "short write", "flush", "no answer writer", "snapshot writer", "size",
		"rename", "raise rename", "raise delete", "close", "raise close", "open2", "raise open2", "no answer reader", "snapshot reader"]
	NFP_Tell(Step)
for Key in ["volume", "index_high", "index_low", "size"]
	NFP_Tell("another ", , , Key)
FileAppend("deleted: " . _FSDeleteOwnedHandle(NFP.Give("writer")) . "`n", A_Args[1], "UTF-8-RAW")
NFP.Fail := "delete"
FileAppend("not deleted: " . _FSDeleteOwnedHandle(NFP.Give("writer")) . "`n", A_Args[1], "UTF-8-RAW")
NFP.Fail := "raise delete"
FileAppend("delete raised: " . _FSDeleteOwnedHandle(NFP.Give("writer")) . "`n", A_Args[1], "UTF-8-RAW")
ExitApp(0)
