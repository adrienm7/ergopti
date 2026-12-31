; tests/fixtures/core/stand_ins/fake_files.ahk

; ==============================================================================
; MODULE: Fake Files For The File Adapter
; DESCRIPTION:
; Stands in for the built-in file functions beside fake_windows.ahk: they are
; written down, refused and made to raise like the native calls, and a file
; object is a handle of that fake Windows.
; ==============================================================================

#Requires AutoHotkey v2.0

class FakeFile {
	__New(Handle) => (this.Handle := Handle, this.Encoding := FakeWindows.Answers.Get("encoding", "UTF-8"))
	; A file another process changes has another length before its text is read, or after.
	Length => FakeWindows.Answers.Get(FakeWindows.Counts.Has("FileText") ? "length after" : "length before", FakeWindows.Bytes[this.Handle].Length)
	Pos {
		get => FakeWindows.Places[this.Handle]
		set => FakeWindows.Say(" place" . (FakeWindows.Places[this.Handle] := Value))
	}
	Read(Count := "") {
		Kept := FakeWindows.Bytes[this.Handle], Room := Buffer(Kept.Length + 1, 0)
		FakeWindows.Call("FileText", ["Ptr", this.Handle, "Str", Count, "Str"])
		for Byte in Kept
			NumPut("UChar", Byte, Room, A_Index - 1)
		Text := StrGet(Room, "UTF-8"), Text := Count == "" ? Text : SubStr(Text, 1, Count)
		FakeWindows.Places[this.Handle] := StrPut(Text, "UTF-8") - 1
		return Text
	}
	RawRead(Into, Count) => FakeWindows.Call("FileRawRead", ["Ptr", this.Handle, "Ptr", Into, "UInt", Count, "UInt"])
	RawWrite(From, Count) => FakeWindows.Call("FileRawWrite", ["Ptr", this.Handle, "Ptr", From, "UInt", Count, "UInt"])
	Close() => FakeWindows.Call("FileClose", ["Ptr", this.Handle])
}
class FakeFileCalls {
	static FileOpen(Items, Refused) {
		if Refused
			return 0
		Handle := FakeWindows.Opened(Items[1])
		; Opening to write empties the file
		if SubStr(Items[2], 1, 1) == "w"
			FakeWindows.Bytes[Handle] := []
		return FakeFile(Handle)
	}
	static FileText(Items, Refused) => 0
	static FileRawRead(Items, Refused) {
		Kept := FakeWindows.Bytes[Items[1]], Place := FakeWindows.Places[Items[1]], Count := Min(Items[3], Kept.Length - Place)
		loop Count
			NumPut("UChar", Kept[Place + A_Index], Items[2], A_Index - 1)
		return Refused ? Count - 1 : Count
	}
	static FileRawWrite(Items, Refused) {
		loop Items[3]
			FakeWindows.Bytes[Items[1]].Push(NumGet(Items[2], A_Index - 1, "UChar"))
		return Refused ? Items[3] - 1 : Items[3]
	}
	static FileClose(Items, Refused) => FakeWindows.Take(Items[1])
	static FileDelete(Items, Refused) => ""
	static FileMove(Items, Refused) => ""
	static FileExist(Items, Refused) => FakeWindows.Answers.Get("exists", "A")
	static DirExist(Items, Refused) => Refused ? "" : "D"
}
FakeWindowsLearn(FakeFileCalls)

FileOpen(Path, Flags, Encoding := "") => FakeWindows.Call("FileOpen", ["Str", Path, "Str", Flags, "Str", Encoding])
FileDelete(Path) => FakeWindows.Call("FileDelete", ["Str", Path])
FileMove(Source, Destination, Overwrite) => FakeWindows.Call("FileMove", ["Str", Source, "Str", Destination, "Int", Overwrite])
FileExist(Path) => FakeWindows.Call("FileExist", ["Str", Path])
DirExist(Path) => FakeWindows.Call("DirExist", ["Str", Path])
