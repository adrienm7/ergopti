; tests/fixtures/core/fs/file_changes_body.ahk

; ==============================================================================
; MODULE: File Changes Over A Fake Windows
; DESCRIPTION:
; The entries of the file adapter that create, write, move, delete, watch and
; list, over stand-ins of Windows, with each call refused or raising in turn.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\fake_windows.ahk
#Include ..\stand_ins\fake_files.ahk
#Include ..\..\..\..\core\fs\adapters\file_system.ahk

class ChangesCalls {
	; Attributes at 0, then numbers of their own for the time, the volume, the size and the identity.
	static GetFileInformationByHandle(Items, Refused) {
		Handle := FakeWindows.Handles[Items[1]]
		loop 13
			NumPut("UInt", 0x01010101 * A_Index, Items[2], 4 * (A_Index - 1))
		NumPut("UInt", FakeWindows.Answers.Get("attributes" . Handle, 0x20), Items[2])
		if FakeWindows.Answers.Has("changed") && Handle == "#2"
			NumPut("UInt", 7, Items[2], FakeWindows.Answers["changed"])
		return !Refused
	}
	static FindFirstChangeNotificationW(Items, Refused) => Refused ? -1 : FakeWindows.Give()
	static WaitForSingleObject(Items, Refused) => FakeWindows.Answers.Get("wait", 0)
	static FindNextChangeNotification(Items, Refused) => !Refused
	static FindCloseChangeNotification(Items, Refused) => Refused ? 0 : (FakeWindows.Take(Items[1]), 1)
	static GetFileAttributesW(Items, Refused) => Refused ? 0xFFFFFFFF : 0x10
	static CreateDirectoryW(Items, Refused) => !Refused
	static MoveFileExW(Items, Refused) => !Refused
	static CopyFileW(Items, Refused) => !Refused
	; An entry of a folder: its attributes at 0 and its name at 44.
	static Entry(Into, Rank) {
		static Names := [".", "..", "kept.txt", "sub", "locked"], Attributes := [0x10, 0x10, 0x21, 0x10, 0x11]
		if Rank > Names.Length
			return 0
		NumPut("UInt", Attributes[Rank], Into), StrPut(Names[Rank], Into.Ptr + 44, "UTF-16")
		return 1
	}
	static FindFirstFileW(Items, Refused) => Refused ? -1 : (this.Entry(Items[2], 1), FakeWindows.Give())
	static FindNextFileW(Items, Refused) => !Refused && this.Entry(Items[2], FakeWindows.Counts["FindNextFileW"] + 1)
	static FindClose(Items, Refused) => Refused ? 0 : (FakeWindows.Take(Items[1]), 1)
	; The length without the final zero when it fits, else the room it needs.
	static Path(Text, Room, Units) {
		if !Units
			return StrLen(Text) + 1
		StrPut(Text, Room, "UTF-16")
		return StrLen(Text)
	}
	static GetFullPathNameW(Items, Refused) => Refused ? 0 : FakeWindows.Answers.Get("full" . FakeWindows.Counts["GetFullPathNameW"], 0) || this.Path(FakeWindows.Answers.Get("path", "C:\LONG~1\"), Items[3], Items[2])
	static GetLongPathNameW(Items, Refused) => Refused ? 0 : FakeWindows.Answers.Get("long" . FakeWindows.Counts["GetLongPathNameW"], 0) || this.Path(FakeWindows.Answers.Get("path", "C:\long name\"), Items[2], Items[3])
}
FakeWindowsLearn(ChangesCalls)
FakeWindowsCalls.DefineProp("Entry", ChangesCalls.GetOwnPropDesc("Entry")), FakeWindowsCalls.DefineProp("Path", ChangesCalls.GetOwnPropDesc("Path"))

Told(Label, Work, Refused := "", Raised := "", From := "", Settings*) {
	FakeWindows.Reset(Refused, Raised, Map(Settings*)), FakeWindowsTell(Label, Work, From)
}
Word := "caf" . Chr(0xE9)

Create := () => FSWriteCreateDurable("C:\o\a", Word) . " " . FakeWindowsHeld(1)
CreateNew := () => FSWriteCreateNewDurable("C:\o\a", Word) . " " . FakeWindowsHeld(1)
for Label, Work in Map("create", Create, "create new", CreateNew) {
	FakeWindowsTellEach(Label, Work)
	Told(Label . " in pieces", Work, , , "WriteFile", "write limit", 2)
	Told(Label . " not written", Work, , , "WriteFile", "write limit", 0)
}
Told("create empty", () => FSWriteCreateDurable("C:\o\a", ""))
Told("create new empty", () => FSWriteCreateNewDurable("C:\o\a", ""))
for Code in [80, 183, 184, 5]
	Told("create new over " . Code, CreateNew, "CreateFileW1", , , "error", Code)

Verify := (Path) => (FakeWindows.Say(" verified'" . Path . "'"), true)
Verified := () => FSDeleteVerified("C:\o\a", Verify)
FakeWindowsTellEach("verified", Verified)
Told("verified refusal", () => FSDeleteVerified("C:\o\a", (Path) => false), , , "CloseHandle")
for Attribute in [0x10, 0x400, 0x21]
	Told(Format("verified attribute {:X}", Attribute), Verified, , , "CloseHandle", "attributes#1", Attribute)
for Name, Place in Map("write low", 20, "write high", 24, "volume", 28, "size", 36, "size high", 32, "index high", 44, "index low", 48)
	Told("verified other " . Name, Verified, , , "GetFileInformationByHandle\(p#2", "changed", Place)

Guard(Held := 7) {
	Handle := FSOpenExclusiveGuard("C:\o\g", &Held)
	return (Handle ? "held" : Handle) . "," . Held
}
FakeWindowsTellEach("guard", Guard)
for Code in [32, 33, 34]
	Told("guard over " . Code, Guard, "CreateFileW1", , , "error", Code)
for Attribute in [0x10, 0x400, 0x21]
	Told(Format("guard attribute {:X}", Attribute), Guard, , , "GetFile", "attributes#1", Attribute)
Told("guard alone", () => FSOpenExclusiveGuard("C:\o\g") ? "held" : 0)

Watch() => FSChangeNotificationOpen("C:\o", true, 3) ? "open" : "none"
Told("watch", Watch), Told("watch refused", Watch, "FindFirstChangeNotificationW1")
Taken() => FSChangeNotificationTaken(FakeWindows.Give())
Told("taken", Taken), Told("not taken", Taken, , , , "wait", 0x102), Told("wait refused", Taken, , , , "wait", 0xFFFFFFFF)
Told("not armed again", Taken, "FindNextChangeNotification1")
Ended() => FSChangeNotificationClose(FakeWindows.Give())
Told("watch ended", Ended), Told("watch not ended", Ended, "FindCloseChangeNotification1")

Joined(List) {
	Text := ""
	for Item in List
		Text .= "<" . Item . ">"
	return Type(List) . Text
}
Told("files", () => Joined(FSListDirectoryStrict("C:\o\")), , , , "error FindNextFileW5", 18)
Told("folders", () => Joined(FSListDirectoryStrict("C:/o/", true)), , , "FindClose", "error FindNextFileW5", 18)
Told("no folder", () => Joined(FSListDirectoryStrict("C:\o")), "GetFileAttributesW1", , , "error", 3)
Told("a file as a folder", () => FSListDirectoryStrict("C:\o"), "DirExist1")
Told("folder emptied", () => Joined(FSListDirectoryStrict("C:\o")), "FindFirstFileW1", , "Find", "error", 2)
Told("folder unread", () => FSListDirectoryStrict("C:\o"), "FindFirstFileW1", , "Find")
Told("folder half read", () => FSListDirectoryStrict("C:\o"), "FindNextFileW1", , "FindNext")
Told("folder kept open", () => FSListDirectoryStrict("C:\o"), "FindClose1", , , "error FindNextFileW5", 18)

Whole := () => FSResolveAbsolutePath("a")
Told("whole path", Whole), Told("whole path refused", Whole, "GetFullPathNameW1")
Told("whole path too long", Whole, , , , "full1", 32768), Told("longest path", () => StrLen(Whole()), , , , "path", Format("{:032767}", 0))
Real := () => FSResolveDirectoryPath("a")
FakeWindowsTellEach("real path", Real, , "^DirExist1$")
Told("real path absent", Real, "DirExist1"), Told("real path of a root", Real, , , "GetLong", "path", "c:\")
for Call in ["full", "long"]
	Told("real path cut " . Call, Real, , , "GetLong|$", Call . "2", 12 + 2 * (Call == "long"))
for Name in ["*", "?"]
	Told("real path with " . Name, () => FSResolveDirectoryPath("a" . Name))

Told("exists", () => FSStrictExists("C:\o")), Told("unknown", () => FSStrictExists("C:\o"), "GetFileAttributesW1")
Told("delete", () => FSDeleteStrict("C:\o")), Told("undeleted", () => FSDeleteStrict("C:\o"), "DeleteFileW1")
Told("new folder", () => FSCreateDirectoryExclusiveStrict("C:\o")), Told("taken folder", () => FSCreateDirectoryExclusiveStrict("C:\o"), "CreateDirectoryW1")

Move(Code := 9) {
	Moved := FSAtomicMoveReplace("C:\a", "C:\b", &Code)
	return Moved . "," . Code
}
FakeWindowsTellEach("move", Move)
Told("move alone", () => FSAtomicMoveReplace("C:\a", "C:\b")), Told("move create", () => FSAtomicMoveCreate("C:\a", "C:\b"))
Told("move create refused", () => FSAtomicMoveCreate("C:\a", "C:\b"), "MoveFileExW1"), Told("move create raised", () => FSAtomicMoveCreate("C:\a", "C:\b"), , "MoveFileExW1")

for Name, Write in Map("write", FSWrite, "write durable", FSWriteDurable, "append", FSAppend) {
	Work := ((Write, *) => Write("C:\o\a", Word) . " " . FakeWindowsHeld(1)).Bind(Write)
	FakeWindowsTellEach(Name, Work)
	Told(Name . " in another encoding", Work, , , , "encoding", "CP0"), Told(Name . " in part", Work, , , , "write limit", 2)
	Told(Name . " of a number", ((Write, *) => Write("C:\o\a", 5) . " " . FakeWindowsHeld(1)).Bind(Write))
}
Told("bytes", () => FSWriteBytesStrict("C:\o\a", FSUtf8Bytes("ab")) . FakeWindowsHeld(1), , , "File")
Told("no bytes", () => FSWriteBytesStrict("C:\o\a", Buffer(0))), Told("bytes in part", () => FSWriteBytesStrict("C:\o\a", Buffer(2, 65)), "FileRawWrite1")
Told("bytes nowhere", () => FSWriteBytesStrict("C:\o\a", Buffer(2, 65)), "FileOpen1")
Told("stream", () => FSOpenWrite("C:\o\a") is FakeFile), Told("stream refused", () => "<" . FSOpenWrite("C:\o\a") . ">", "FileOpen1"), Told("stream raised", () => "<" . FSOpenWrite("C:\o\a") . ">", , "FileOpen1")

; The gate is asked before anything changes.
FSWriteGate.Fn := (Path) => FakeWindows.Say(" gate'" . Path . "'")
for Name, Work in Map("move", Move, "move create", () => FSAtomicMoveCreate("C:\a", "C:\b"), "file move", () => FSMove("C:\a", "C:\b", true), "stream", () => FSOpenWrite("C:\o\a") is FakeFile,
		"copy", () => FSCopyReplaceAtomic("C:\a", "C:\r", "..\b"), "delete", () => FSDeleteStrict("C:\o"), "nothing to delete", () => FSDelete("C:\o"))
	Told("gate of " . Name, Work, , , , "exists", Name == "nothing to delete" ? "" : "A")
FSWriteGate.Fn := 0
for Name, Work in Map("strict read", () => FSReadStrict(""), "byte read", () => FSReadBytesStrict(""), "open", () => FSOpenStrict("", "r"), "exists", () => FSStrictExists(""), "whole path", () => FSResolveAbsolutePath(""),
		"new folder", () => FSCreateDirectoryExclusiveStrict(""), "folder", () => FSEnsureDirectoryStrict(""), "guard", () => FSOpenExclusiveGuard(""), "delete", () => FSDeleteStrict(""), "reader", () => FSOpenReadStrict(""), "bytes", () => FSWriteBytesStrict("", Buffer(1)))
	Told("no path for " . Name, Work)
ExitApp(0)
