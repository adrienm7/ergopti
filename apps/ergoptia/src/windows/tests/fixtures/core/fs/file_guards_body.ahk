; tests/fixtures/core/fs/file_guards_body.ahk

; ==============================================================================
; MODULE: File Guards Over A Fake Windows
; DESCRIPTION:
; Every entry of the file adapter with a path that names nothing, then with the
; gate every write passes first, over stand-ins of Windows; and the held calls
; one by one, with the names their failures carry. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\fake_windows.ahk
#Include ..\stand_ins\fake_files.ahk
#Include ..\..\..\..\core\fs\adapters\file_system.ahk

UsualOpen := FakeWindowsCalls.GetMethod("NtCreateFile"), UsualRename := FakeWindowsCalls.GetMethod("NtSetInformationFile")
class GuardCalls {
	static CreateDirectoryW(Items, Refused) => !Refused
	static MoveFileExW(Items, Refused) => !Refused
	static CopyFileW(Items, Refused) => !Refused
	static GetFileAttributesW(Items, Refused) => FakeWindows.Answers.Get("known", 0x20)
	static GetFileSizeEx(Items, Refused) {
		Size := Items[2], %Size% := FakeWindows.Answers.Get("size", FakeWindows.Bytes[Items[1]].Length)
		return !Refused
	}
	static ReadFile(Items, Refused) => FakeWindowsCalls.FileRawRead([Items[1], Items[2], Items[3]], false) && (Got := Items[4], %Got% := Items[3], !Refused)
	static GetFileInformationByHandle(Items, Refused) => (NumPut("UInt", FakeWindows.Answers.Get("info", 0x20), Items[2], 0), !Refused)
	static FileRead(Items, Refused) {
		Held := FakeWindows.Files.Get(Items[1], ""), Bytes := Buffer(StrLen(Held), 0)
		loop parse Held
			NumPut("UChar", Ord(A_LoopField), Bytes, A_Index - 1)
		return Items[2] == "RAW" ? Bytes : Held
	}
	static IsWindow(Items, Refused) => 0
	static FileGetSize(Items, Refused) => 12
	static DirCreate(Items, Refused) => ""
	static NtCreateFile(Items, Refused) => FakeWindows.Answers.Has("status") ? FakeWindows.Answers["status"] : UsualOpen(FakeWindowsCalls, Items, Refused)
	static NtSetInformationFile(Items, Refused) => FakeWindows.Answers.Has("status") ? FakeWindows.Answers["status"] : UsualRename(FakeWindowsCalls, Items, Refused)
}
FakeWindowsLearn(GuardCalls)
FileRead(Path, Encoding) => FakeWindows.Call("FileRead", ["Str", Path, "Str", Encoding])
FileGetSize(Path) => FakeWindows.Call("FileGetSize", ["Str", Path])
DirCreate(Path) => FakeWindows.Call("DirCreate", ["Str", Path])
FakeWindows.Files["C:\a"] := "one", FakeWindows.Files["C:\b"] := "one", FakeWindows.Files["C:\c"] := "two"

Shown(Value) {
	if Value is String
		return "'" . Value . "'"
	if Value is Map {
		Text := ""
		for Name, Item in Value
			Text .= (A_Index > 1 ? "," : "") . Name . "=" . (IsObject(Item) ? Type(Item) : Shown(Item))
		return "{" . Text . "}"
	}
	return IsObject(Value) ? Type(Value) : String(Value)
}
Told(Label, Work, Refused := "", Raised := "", Settings*) {
	FakeWindows.Reset(Refused, Raised, Map(Settings*)), FakeWindowsTell(Label, () => Shown(Work()))
}
Detailed(Work) {
	Detail := "none", Extra := "none", Answer := Work(&Detail, &Extra)
	return Shown(Answer) . " " . Shown(Detail) . " " . (IsObject(Extra) ? Extra.renamed . Extra.durable : Extra)
}

; Each entry by its name: the path it is given, and what it writes to.
Written := Map("write", FSWrite.Bind(, "x"), "durable", FSWriteDurable.Bind(, "x"), "create", FSWriteCreateDurable.Bind(, "x"), "create new", FSWriteCreateNewDurable.Bind(, "x"), "append", FSAppend.Bind(, "x"), "open to write", FSOpenWrite, "bytes", FSWriteBytesStrict.Bind(, Buffer(1, 65)),
	"folder alone", FSCreateDirectoryExclusiveStrict, "folder", FSEnsureDirectoryStrict, "guard", FSOpenExclusiveGuard, "delete", FSDelete, "delete strict", FSDeleteStrict, "delete checked", FSDeleteVerified.Bind(, (Path) => 1), "move to", FSMove.Bind("C:\a"), "move over", FSAtomicMoveReplace.Bind("C:\a"), "move new", FSAtomicMoveCreate.Bind("C:\a"), "copy new", FSCopyCreateVerified.Bind("C:\a"),
	"replace", (Path) => Detailed((&Detail, &Receipt) => FSWriteReplaceOwned(Path, "x", ".tmp", &Detail, , , , , &Receipt)), "copy over", (Path) => Detailed((&Detail, &Extra) => FSCopyReplaceAtomic("C:\a", Path, "sub/x", &Detail)))
Others := Map("read", FSRead, "read exact", FSReadUtf8Exact, "read configuration", FSConfigReadUtf8Exact, "read bounded", FSReadBounded.Bind(, 9), "read with status", FSReadWithStatus, "read strict", FSReadStrict, "read bytes", FSReadBytesStrict, "open to read", FSOpenRead, "open", FSOpenStrict.Bind(, "r"), "open encoded", FSOpenStrict.Bind(, "r", "UTF-16"), "range", FSReadRange.Bind(, 0, 1), "exists", FSExists, "exists strict", FSStrictExists, "size", FSSize, "link", FSIsReparsePoint,
	"move from", FSMove.Bind(, "C:\b"), "move over from", FSAtomicMoveReplace.Bind(, "C:\b"), "move new from", FSAtomicMoveCreate.Bind(, "C:\b"), "copy from", FSCopyCreateVerified.Bind(, "C:\b"), "same as", FSSameBytes.Bind(, "C:\b"), "same with", FSSameBytes.Bind("C:\a"), "copy over from", FSCopyReplaceAtomic.Bind(, "C:\", "x"), "copy over to", FSCopyReplaceAtomic.Bind("C:\a", "C:\"))
Refuse(Name, Work) {
	Told(Name . " without a path", () => Work("")), Told(Name . " with a number", () => Work(5))
	FSWriteGate.Fn := (Path) => FakeWindows.Say(" gate(" . Path . ")"), Told(Name, () => Work("C:\b"))
	FSWriteGate.Fn := Closed, Told(Name . ", the gate closed", () => Work("C:\b")), FSWriteGate.Fn := 0
}
Closed(Path) {
	throw Error("closed to " . Path)
}
for Names in [Written, Others]
	for Name, Work in Names
		Refuse(Name, Work)
Told("size unknown", () => FSSize("C:\a"), , "FileGetSize1"), Told("exists not", () => FSExists("C:\a"), , , "exists", "")
Told("same bytes", () => FSSameBytes("C:\a", "C:\b") . FSSameBytes("C:\a", "C:\c") . FSSameBytesStrict("C:\a", "C:\b") . FSHoldsBytes("C:\c", FSUtf8Bytes("two")))
Told("same bytes unread", () => FSSameBytes("C:\a", "C:\b"), , "FileRead2"), Told("copy refused", () => FSCopyCreateVerified("C:\a", "C:\b"), "CopyFileW1"), Told("copy of another text", () => FSCopyCreateVerified("C:\a", "C:\c"))
Told("folder there", () => FSEnsureDirectoryStrict("C:\b")), Told("folder missing", () => FSEnsureDirectoryStrict("C:\b"), "DirExist1"), Told("exists as a text", () => FSUtf8ExactMatches("C:\a", 5))
FSWriteGate.Fn := (Path) => FakeWindows.Say(" gate(" . Path . ")"), Told("folder missing at the gate", () => FSEnsureDirectoryStrict("C:\b"), "DirExist1"), FSWriteGate.Fn := 0
for Path in ["C:\", "x.txt", "C:\..", "C:\.", "C:\x:y"]
	Told("replace " . Path, Detailed.Bind(Replaced.Bind(Path, ".tmp")))
Replaced(Path, Suffix, &Detail, &Receipt) => FSWriteReplaceOwned(Path, "x", Suffix, &Detail, , , , , &Receipt)
for Suffix in ["a\b", "a/b", "a:b", ""]
	Told("replace with a stage " . A_Index, Detailed.Bind(Replaced.Bind("C:\b", Suffix)))
for Relative in ["a//b", "a/./b", "../b", "a/x:y", "a\b"]
	Told("copy over " . Relative, Detailed.Bind(Copied.Bind(Relative)))
Copied(Relative, &Detail, &Extra) => FSCopyReplaceAtomic("C:\a", "C:\r", Relative, &Detail)
Told("replace flushed by nobody", Detailed.Bind((&Detail, &Receipt) => FSWriteReplaceOwned("C:\b", "x", ".t", &Detail, , , , , &Receipt, "no")))
Told("replace checked by nobody", Detailed.Bind((&Detail, &Receipt) => FSWriteReplaceOwned("C:\b", "x", ".t", &Detail, , "no", , , &Receipt))), Told("replace admitted by nobody", Detailed.Bind((&Detail, &Receipt) => FSWriteReplaceOwned("C:\b", "x", ".t", &Detail, , , "no", , &Receipt)))
Told("replace strictly", () => FSWriteUtf8ReplaceStrict("C:\b", "x")), Told("replace strictly refused", () => FSWriteUtf8ReplaceStrict("C:\b", "x"), "CreateFileW1")

; What a delete does of any answer.
for Name, Answer in Map("no receipt", 5, "a receipt of nothing", Map(), "deleted as a text", Map("deleted", "1"), "deleted 2", Map("deleted", 2), "an error as a text", Map("error", "2"), "gone", Map("deleted", 0, "error", 2), "its folder gone", Map("error", 3), "denied", Map("error", 5), "deleted", Map("deleted", 1))
	Told("delete with " . Name, _FSDeleteWith.Bind("C:\a", Always.Bind(Answer)))
Always(Answer, Path) => Answer
Told("delete raising", () => _FSDeleteWith("C:\a", (Path) => Closed(Path)))
Before := (Fn) => _FSNativeAdmissionAccepted(Fn)
for Name, Answer in Map("1", 1, "true as a text", "1", "2", 2, "0", 0)
	Told("admission of " . Name, Before.Bind(Always0.Bind(Answer)))
Always0(Answer) => Answer
Told("admission raising", () => Before(() => Closed("x"))), Told("admission of a text", () => Before("no")), Told("admission of 1 itself", () => Before(1)), Told("no admission", () => Before(0))
for Name, Work in Map("acknowledge", FSNativeAcknowledge, "move over admitted", (Rest*) => FSConfigAtomicMoveReplace("C:\a", "C:\b", , Rest*), "move new admitted", FSConfigAtomicMoveCreate.Bind("C:\a", "C:\b"), "delete admitted", FSConfigDeleteStrict.Bind("C:\a"), "rename admitted", (Fn := 0) => FSConfigHeldRename(FakeWindows.Give(), FakeWindows.Give(), "n", true, Fn))
	Told(Name, Work), Told(Name . " by a yes", Work.Bind(Pressed)), Told(Name . " by a no", Work.Bind(Always0.Bind(0)))
Pressed() => (FakeWindows.Say(" asked" . (A_IsCritical ? "!" : "")), 1)

; The held calls one by one, with the name their failure carries.
Bytes(Text) => (Handle := FakeWindows.Give(), FillIt(Handle, Text), Handle)
FillIt(Handle, Text) {
	loop parse Text
		FakeWindows.Bytes[Handle].Push(Ord(A_LoopField))
}
Held(Label, Work, Calls*) {
	Told(Label, Work)
	for Step in Calls
		Told(Label . " without " . Step, Work, Step)
}
Held("root folder", () => _FSHoldRootFolder("C:\r") > 0, "CreateFileW1"), Held("child folder", () => _FSHoldChildFolder(FakeWindows.Give(), "sub") > 0, "NtCreateFile1", "GetFileInformationByHandleEx1"), Held("held source", () => _FSOpenHeldSource("C:\a") > 0, "CreateFileW1")
Told("child folder that is a link", () => _FSHoldChildFolder(FakeWindows.Give(), "sub"), , , "attributes#2", 0x410), Told("child folder that is read-only", () => _FSHoldChildFolder(FakeWindows.Give(), "sub") > 0, , , "attributes#2", 0x11)
Held("metadata", () => _FSHandleBasicInfo(FakeWindows.Give()).Size, "GetFileInformationByHandleEx1"), Held("rewind", () => _FSRewind(FakeWindows.Give()), "SetFilePointerEx1"), Held("metadata carried", () => _FSApplyCopyMetadata(FakeWindows.Give(), Buffer(40, 0)), "SetFileInformationByHandle1")
Held("streams copied", () => _FSBackupStreamsCopy(Bytes("abc"), Bytes("")), "BackupRead1", "BackupWrite1"), Held("streams compared", () => _FSBackupStreamsCompare(Bytes("abc"), Bytes("abc")), "BackupRead1", "BackupRead2")
for Status in [0x7FFFFFFF, 0x80000000, 0xC0000022]
	Told("status " . Format("{:X}", Status) . " of an opening", () => _FSNtCreateRelative(0, "n", 0, 0, 0, 0, 0), , , "status", Status), Told("status " . Format("{:X}", Status) . " of a rename", () => _FSHeldRename(FakeWindows.Give(), 0, "n"), , , "status", Status)
Told("discard", () => _FSDiscardHeldStage(FakeWindows.Give())), Told("discard refused", () => _FSDiscardHeldStage(FakeWindows.Give()), "SetFileInformationByHandle1"), Told("discard refused at the end", () => _FSDiscardHeldStage(FakeWindows.Give()), "SetFileInformationByHandle2")
for Size in [-1, 0x80000000, 0]
	Told("exact text of " . Size . " byte(s)", () => _FSReadUtf8ExactHandle(Bytes(""), 0, false), , , "size", Size)
Told("exact text within one byte", () => FSReadUtf8ExactBounded("C:\a", 1)), Told("exact text within nothing", () => FSReadUtf8ExactBounded("C:\a", 0)), Told("exact text within a text", () => FSReadUtf8ExactBounded("C:\a", "9"))
Told("range of nothing", () => FSReadRange("C:\a", 0, 0)), Told("snapshot raising", () => FSHandleSnapshot(FakeWindows.Give()), , "GetFileInformationByHandle1"), Told("snapshot of nothing", () => FSHandleSnapshot(0)), Told("flush of nothing", () => FSFlushFileBuffers(0)), Told("flush raising", () => FSFlushFileBuffers({Handle: 5}), , "FlushFileBuffers1")
for Name in ["a.txt.12-3.tmp", "b.txt.12-3.tmp", "A.txt.12-3.tmp", "a.txt.0-3.tmp", "a.txt.12-3.tmp2"]
	Told("owner of " . Name, FSAtomicTempOwnerIsGone.Bind(Name, "a.txt"))
Told("owner of no target", () => FSAtomicTempOwnerIsGone(".12-3.tmp", ""))
Told("move over, error kept", () => (Code := 7, FSAtomicMoveReplace("C:\a", "", &Code), Code)), Told("move over, error of Windows", () => (Code := 7, FSAtomicMoveReplace("C:\a", "C:\b", &Code), Code), "MoveFileExW1"), Told("move over, raising", () => (Code := 7, FSAtomicMoveReplace("C:\a", "C:\b", &Code) . Code), , "MoveFileExW1")
Told("ports", () => FSConfigurationPorts())

; What only the entries whose call fails, or the bytes found, tell apart.
for Name, Work in Map("read exact", FSReadUtf8Exact, "read configuration", FSConfigReadUtf8Exact)
	Told(Name . " of a file that does not open", Shut.Bind(Work), "CreateFileW1")
Shut(Work) => Shown(Work("C:\b"))
Told("move from, raising", () => FSMove("C:\a", "C:\b"), , "FileMove1"), Told("exists strict of nothing", () => FSStrictExists("C:\a"), , , "known", 0xFFFFFFFF, "error", 2)
FakeWindows.Files["C:\d"] := "four", Told("same bytes of another length", () => FSSameBytes("C:\a", "C:\d")), Told("bytes of two letters", () => FSUtf8Bytes("a" . Chr(0xE9)).Size)
Mine(Name, Answer, Rest*) => (FakeWindows.Say(" my " . Name), Answer)
Told("write of one letter nobody counted", () => FSWrite("C:\b", "x", , Mine.Bind("delete", 1), Mine.Bind("write", 1))), Told("write, its own delete", () => FSWrite("C:\b", "x", , Mine.Bind("delete", 1), Mine.Bind("write", 0))), Told("durable, its own delete", () => FSWriteDurable("C:\b", "x", , Mine.Bind("delete", 1), , Mine.Bind("write", 0)))
Staged(Folder, Name, Attributes) => (FakeWindows.Say(" stage(" . Name . "," . Attributes . ")"), FakeWindows.Give())
Told("replace with its own stage", Detailed.Bind((&Detail, &Receipt) => FSWriteReplaceOwned("C:\b", "x", ".t", &Detail, Staged, , , , &Receipt)))
Told("replace that writes too much later", Detailed.Bind((&Detail, &Receipt) => FSWriteReplaceOwned("C:\b", "abcde", ".t", &Detail, , , , , &Receipt)), , , "write limit", 2, "write excess", 1)
FS_RESTORE_COPY_BLOCK := 4
Told("streams compared out of step", () => _FSBackupStreamsCompare(Bytes("abcdefghij"), Bytes("abcdefghij")), , , "read limit#2", 3)
; A size at the end of what one call can hold: how much room is asked for it.
Usual := Buffer.GetMethod("Call"), Buffer.DefineProp("Call", {call: (Self, Size := 0, Rest*) => Size > 0x10000 ? Closed("a room of " . Size) : Usual(Self, Size, Rest*)})
for Size in [0x7FFFFFFF, 0x80000000]
	Told("exact text that needs " . Size, () => _FSReadUtf8ExactHandle(Bytes(""), 0, false), , , "size", Size)
