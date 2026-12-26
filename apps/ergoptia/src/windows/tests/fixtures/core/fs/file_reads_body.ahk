; tests/fixtures/core/fs/file_reads_body.ahk

; ==============================================================================
; MODULE: File Reads And Conditions Over A Fake Windows
; DESCRIPTION:
; The entries of the file adapter that read, compare and publish on a condition,
; over stand-ins of Windows, with each call refused or raising in turn, and the
; configuration entries when one of their own functions was replaced.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\fake_windows.ahk
#Include ..\stand_ins\fake_files.ahk
#Include ..\..\..\..\core\fs\adapters\file_system.ahk

class ReadsCalls {
	static GetFileSizeEx(Items, Refused) {
		Size := Items[2], %Size% := FakeWindows.Answers.Get("size" . FakeWindows.Counts["GetFileSizeEx"], FakeWindows.Bytes[Items[1]].Length)
		return !Refused
	}
	static ReadFile(Items, Refused) {
		Got := Items[4], Kept := FakeWindows.Bytes[Items[1]], Place := FakeWindows.Places[Items[1]]
		Count := Min(Items[3], Kept.Length - Place, FakeWindows.Answers.Get("read limit", Items[3]))
		loop Count
			NumPut("UChar", Kept[Place + A_Index], Items[2], A_Index - 1)
		FakeWindows.Places[Items[1]] := Place + Count, %Got% := Count
		return !Refused
	}
	static GetFileInformationByHandle(Items, Refused) {
		loop 13
			NumPut("UInt", 0x01010101 * A_Index, Items[2], 4 * (A_Index - 1))
		return !Refused
	}
	static memchr(Items, Refused) {
		loop Items[3]
			if NumGet(Items[1], A_Index - 1, "UChar") == Items[2]
				return Items[1] + A_Index - 1
		return 0
	}
	static GetFullPathNameW(Items, Refused) => Refused ? 0 : StrPut(Items[1], Items[3], "UTF-16") - 1
	static MoveFileExW(Items, Refused) => !Refused
	; What another part of the program does while Windows opens a file.
	static CreateFileW(Items, Refused) {
		if FakeWindows.Answers.Has("during")
			FakeWindows.Answers["during"]()
		return Refused ? -1 : FakeWindows.Opened(Items[1])
	}
	static IsWindow(Items, Refused) => FakeWindows.Answers.Get("window", 0)
}
FakeWindowsLearn(ReadsCalls)
FakeWindows.Files["C:\a"] := "one" . Chr(0xC3) . Chr(0xA9), FakeWindows.Files["C:\mark"] := Chr(0xEF) . Chr(0xBB) . Chr(0xBF) . "x"
FakeWindows.Files["C:\broken"] := "x" . Chr(0xFF), FakeWindows.Files["C:\holes"] := [0, 97, 0, 0, 98]

Told(Label, Work, Refused := "", Raised := "", From := "", Settings*) {
	FakeWindows.Reset(Refused, Raised, Map(Settings*)), FakeWindowsTell(Label, Work, From)
}
; A text between brackets, and what is no text by its value.
Quoted(Value) => Value is String ? "<" . RegExReplace(Value, "\x{FEFF}", "(mark)") . ">" : (IsObject(Value) ? Type(Value) : Value)
; The readers still counted as at work, by the handle each one kept.
Busy() {
	State := _FileReadActivityState(), Text := ""
	for , Row in State.owners
		Text .= " busy on " . (Row.handle == -1 ? "nothing" : FakeWindows.Handles.Get(Row.handle, "a closed handle"))
	return Text . (Text == "" && State.paths.Count ? " busy" : "")
}
Idle() => (State := _FileReadActivityState(), State.owners := Map(), State.paths := Map())

Read := () => Quoted(FSRead("C:\a"))
FakeWindowsTellEach("read", Read)
Bounded(Size := 5) => Quoted(FSReadBounded("C:\a", Size))
FakeWindowsTellEach("bounded", Bounded)
Told("bounded too long", Bounded.Bind(4)), Told("bounded grown", Bounded, , , "$", "length after", 6)
; Four bytes when asked, five when read: one more character than allowed tells it.
Told("bounded grown at once", Bounded.Bind(4), , , "$", "length before", 4)
for Size in [0, 0.5, "x"]
	Told("bounded by " . Size, Bounded.Bind(Size))

Exact(Path := "C:\a", Size := 0) {
	Idle(), Text := Size ? FSReadUtf8ExactBounded(Path, Size) : FSReadUtf8Exact(Path)
	return Quoted(Text) . Busy()
}
FakeWindowsTellEach("exact", Exact)
Told("exact in pieces", Exact, , , "ReadFile", "read limit", 2), Told("exact cut", Exact, , , "ReadFile", "read limit", 0)
Told("exact with its mark", Exact.Bind("C:\mark")), Told("exact broken", Exact.Bind("C:\broken"), , , "RtlCompareMemory|CloseHandle"), Told("exact empty", Exact.Bind("C:\none"))
for Size in [-1, 0x80000000]
	Told("exact of size " . Size, Exact, , , "CloseHandle", "size1", Size)
Told("exact resized", Exact, , , "CloseHandle", "size2", 4)
for Size in [4, 5]
	Told("exact within " . Size, Exact.Bind(, Size), , , "CloseHandle")
for Size in [-1, 1, "5"]
	FileAppend("exact bound " . A_Index . ": " . Quoted(FSReadUtf8ExactBounded("C:\a", Size)) . "`n", A_Args[1], "UTF-8-RAW")
Told("matches", () => FSUtf8ExactMatches("C:\a", "one" . Chr(0xE9)) . FSUtf8ExactMatches("C:\a", "ONE" . Chr(0xE9)) . FSUtf8ExactMatches("C:\a", 5), , , "$")

Config(Path := "C:\a") {
	Idle(), Code := 77, Text := FSConfigReadUtf8Exact(Path, &Code)
	return Quoted(Text) . " " . Code . Busy()
}
FakeWindowsTellEach("config", Config)
Told("config alone", () => Quoted(FSConfigReadUtf8Exact("C:\a")), , , "$")
Status(Path := "C:\a", Fn := 0) {
	Found := FSReadWithStatus(Path, Fn)
	return Quoted(Found["content"]) . " " . Found["status"] . " " . Found["detail"]
}
Told("status", Status, , , "$")
for Code in [2, 3, 5]
	Told("status " . Code, Status.Bind(, (Category) => FakeWindows.Say(" told " . Category)), "CreateFileW1", , , "error", Code)
Told("status cut", Status, "ReadFile1", , "$")

Snapshot := (Handle) => (Found := FSHandleSnapshot(Handle), Text := "", ReadsEach(Found))
ReadsEach(Found) {
	Text := ""
	for Name, Value in Found
		Text .= " " . Name . "=" . (Value is Integer ? Format("{:X}", Value) : Quoted(Value))
	return Text
}
Told("snapshot", () => Snapshot(FakeWindows.Give())), Told("snapshot refused", () => Snapshot(FakeWindows.Give()), "GetFileInformationByHandle1"), Told("snapshot of nothing", () => Snapshot(0))
Told("written", () => Format("{:X}", FSWriteFiletime("C:\a"))), Told("written unknown", () => FSWriteFiletime("C:\a"), "GetFileInformationByHandle1")
Range(Path, Start, Count, Blank := false) {
	Found := FSReadRange(Path, Start, Count, Blank)
	if !(Found is Map)
		return "no answer"
	Text := Found["ok"] . (Found.Has("snapshot") ? "+" : "") . (Found.Has("nul_bytes") ? " " . Found["nul_bytes"] . " " : "")
	loop Found["ok"] ? Count : 0
		Text .= Format("{:02X}", NumGet(Found["buffer"], A_Index - 1, "UChar"))
	return Text
}
Told("range", Range.Bind("C:\a", 1, 2)), Told("range blanked", Range.Bind("C:\holes", 0, 5, true)), Told("range whole", Range.Bind("C:\holes", 0, 5)), Told("range of nothing", Range.Bind("C:\holes", 0, 0, true))
Told("range short", Range.Bind("C:\a", 4, 2)), Told("range unopened", Range.Bind("C:\a", 0, 1), "FileOpen1"), Told("range blanked at the end", Range.Bind("C:\holes", 1, 2, true), , , "memchr")
Told("stream", () => FSOpenRead("C:\a") is FakeFile), Told("stream refused", () => Quoted(FSOpenRead("C:\a")), "FileOpen1"), Told("stream raised", () => Quoted(FSOpenRead("C:\a")), , "FileOpen1")
Told("reader", () => FSOpenReadStrict("C:\a") is FakeFile)
Same(A, B) => _FSSameBuffers(A, B)
Told("same", () => Same(FSUtf8Bytes("ab"), FSUtf8Bytes("ab")) . Same(FSUtf8Bytes("ab"), FSUtf8Bytes("ac"))), Told("same nothing", () => Same(Buffer(0), Buffer(0)))
for Kind in ["", "L", "DL", "D"]
	Told("link " . Kind, () => FSIsReparsePoint("C:\a"), , , , "exists", Kind)
Told("temporary of a window", () => FSAtomicTempOwnerIsGone("a.txt.4294967295-9.tmp", "a.txt")), Told("temporary of a live one", () => FSAtomicTempOwnerIsGone("a.txt.7-9.tmp", "a.txt"), , , , "window", 1)
Told("temporary past the windows", () => FSAtomicTempOwnerIsGone("a.txt.4294967296-9.tmp", "a.txt"))

; Publications on the condition that the source is still the one read.
Publish(Expected, Admission := 0, Path := "C:\a", Text := "new") {
	Told := (Category) => FakeWindows.Say(" told '" . Category . "'")
	Done := Admission ? FSWriteIfUnchangedAdmitted(Path, Text, Expected, Told, Admission) : FSWriteIfUnchanged(Path, Text, Expected, Told)
	return Done["committed"] . " <" . Done["detail"] . ">"
}
Known := Map("status", "ok", "content", "one" . Chr(0xE9)), Absent := Map("status", "absent")
Admit := (*) => (FakeWindows.Say(" admitted" . A_IsCritical), 1), Ends := "NtSetInformationFile|told|admitted"
Stages := ""
loop 2
	FakeWindows.Reset(), Publish(Known), RegExMatch(FakeWindows.Trace, "a\.(\d+)-(\d+)\.tmp", &Name), Stages .= " " . (Name[1] == A_ScriptHwnd) . "-" . Name[2]
FileAppend("stages:" . Stages . "`n", A_Args[1], "UTF-8-RAW")
Told("publish", Publish.Bind(Known), , , Ends), Told("publish admitted", Publish.Bind(Known, Admit), , , Ends), Told("publish new", Publish.Bind(Absent), "CreateFileW1 CreateFileW3", , "NtSetInformationFile", "error", 2)
Told("publish changed", Publish.Bind(Map("status", "ok", "content", "ONE")), , , Ends), Told("publish over a file", Publish.Bind(Absent), , , Ends), Told("publish refused", Publish.Bind(Known, (*) => 0), , , Ends)
Told("publish unsettled", Publish.Bind(Known), "FlushFileBuffers2", , Ends), Told("publish nowhere", Publish.Bind(Known), "GetFullPathNameW1", , Ends)
Told("publish alone", () => FSWriteIfUnchanged("C:\a", "new", Known)["committed"], , , "$"), Told("publish stage", Publish.Bind(Known), "NtCreateFile1", , Ends)
for Expected in [5, Map(), Map("status", "error"), Map("status", "ok"), Map("status", "ok", "content", 0), Map("status", "ok", "content", 1)]
	Told("publish on nothing " . A_Index, Publish.Bind(Expected))
Told("publish no text", Publish.Bind(Known, , , 5)), Told("publish no path", Publish.Bind(Known, , "")), Told("publish without admission", () => FSWriteIfUnchangedAdmitted("C:\a", "new", Known, 0, 0)["detail"])
Told("control", () => FSWriteUtf8ReplaceStrict("C:\a", "x"), , , "NtCreateFile"), Told("control refused", () => FSWriteUtf8ReplaceStrict("C:\a", "x"), "FlushFileBuffers1", , "$")
Told("control staged", () => FSWriteUtf8ReplaceStrict("C:\a", "x", (*) => (FakeWindows.Say(" staged"), FakeWindows.Give())), , , "staged")
Ports := FSConfigurationPorts(), Text := ""
for Name, Port in Ports
	Text .= " " . Name . "=" . (Port is Func ? Port.Name : IsObject(Port) ? (Port == FILE_SYSTEM_OWNER ? "owner" : "?") : Port)
FileAppend("ports:" . Text . "`nadapter:", A_Args[1], "UTF-8-RAW")
for Name, Port in ADAPTER_FILE_SYSTEM
	FileAppend(" " . Name . "=" . Port.Name, A_Args[1], "UTF-8-RAW")
FileAppend("`n", A_Args[1], "UTF-8-RAW")

; The configuration entries refuse to work through a function someone replaced,
; before the admission is asked or while it answers.
ConfigRename(Admission := 0) => FSConfigHeldRename(1, 2, "n", true, Admission)
ConfigMove(Admission := 0) {
	Code := 77, Moved := FSConfigAtomicMoveReplace("C:\a", "C:\b", &Code, Admission)
	return Moved . "," . Code
}
ConfigCreate(Admission := 0) => FSConfigAtomicMoveCreate("C:\a", "C:\b", Admission)
ConfigDelete(Admission := 0) => FSConfigDeleteStrict("C:\a", Admission)
Accepted := _FSNativeAdmissionAccepted
Rows := [["acknowledge", FSNativeAcknowledge, [Accepted]], ["rename", ConfigRename, [Accepted, _FSHeldRename]], ["replace", ConfigMove, [Accepted, FSAtomicMoveReplace]],
	["create", ConfigCreate, [Accepted, FSAtomicMoveCreate]], ["delete", ConfigDelete, [Accepted, FSDeleteStrict, _FSDeleteNativeReceipt, _FSDeleteWith, FSStrictExists]],
	["read", (Admission := 0) => (FakeWindows.Answers["during"] := Admission, Config()), [FSReadUtf8Exact, _FSReadUtf8ExactHandle, FileReadActivityEnter, FileReadActivityBind, FileReadActivityLeave]]]
Replace(Fn) => Fn.DefineProp("Call", {call: (Self, Arguments*) => (FakeWindows.Say(" replaced"), 1)})
; Not the replaced function's own answer: asked through the prototype.
Restored(Fn) => Object.Prototype.DeleteProp.Call(Fn, "Call")
for Row in Rows {
	Work := Row[2]
	if Row[1] != "read"
		Told("span " . Row[1], Work), Told("span admitted " . Row[1], Work.Bind(Admit)), Told("span not admitted " . Row[1], Work.Bind((*) => 0)), Told("span no admission " . Row[1], Work.Bind("x"))
	for Fn in Row[3] {
		Replace(Fn)
		try Told("span replaced " . Row[1] . A_Index, Work.Bind(Admit))
		finally Restored(Fn)
		Swap := ((Fn, *) => (Replace(Fn), 1)).Bind(Fn)
		try Told("span replaced late " . Row[1] . A_Index, Work.Bind(Swap))
		finally Restored(Fn)
	}
}
FileAppend("critical: " . A_IsCritical . "`n", A_Args[1], "UTF-8-RAW")
ExitApp(0)
