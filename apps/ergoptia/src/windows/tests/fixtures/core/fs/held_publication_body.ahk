; tests/fixtures/core/fs/held_publication_body.ahk

; ==============================================================================
; MODULE: Held Publications Over A Fake Windows
; DESCRIPTION:
; The verified copy of a file over another and the owned replacement of a text,
; over stand-ins of the native calls, with each call refused or raising in turn.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\fake_windows.ahk
#Include ..\..\..\..\core\fs\adapters\file_system.ahk

; Blocks of eight bytes, so that twelve bytes take two.
FS_RESTORE_COPY_BLOCK := 8
FakeWindows.Files["C:\in\a.txt"] := "0123456789ab"

HeldCopy(Relative := "sub\deep/b.txt") {
	Detail := "before"
	Copied := FSCopyReplaceAtomic("C:\in\a.txt", "C:\root", Relative, &Detail)
	return Copied . " <" . Detail . "> " . FakeWindowsHeld(5)
}
HeldCopyWith(Label, From, Refused, Settings*) {
	FakeWindows.Reset(Refused, , Map("attributes#4", 0x40A7, Settings*)), FakeWindowsTell(Label, HeldCopy.Bind(), From)
}
FakeWindowsTellEach("copy", HeldCopy.Bind(), Map("attributes#4", 0x40A7),
	"^(CloseHandle\d|BackupRead(4|11|12)|BackupWrite3|RtlCompareMemory\d)$")
; The two sides of the comparison split their readings differently.
HeldCopyWith("uneven", "FlushFileBuffers", "", "read limit#4", 5, "read limit#5", 3)
HeldCopyWith("altered", "SetFileInformationByHandle", "", "altered", 1)
HeldCopyWith("grown", "SetFileInformationByHandle", "", "grown", 2)
HeldCopyWith("short", "SetFileInformationByHandle", "", "short", 1)
HeldCopyWith("link", "CloseHandle", "", "attributes#3", 0x410)
HeldCopyWith("linked source", "SetFileInformationByHandle", "", "attributes#4", 0xFFFFFFFF)
HeldCopyWith("plain source", "SetFileInformationByHandle", "", "attributes#4", 0x10)
HeldCopyWith("stuck stage", "", "FlushFileBuffers1 SetFileInformationByHandle2")
HeldCopyWith("stuck deletion", "", "FlushFileBuffers1 SetFileInformationByHandle3")
FakeWindows.Reset(), FakeWindowsTell("at the root", HeldCopy.Bind("b.txt"), "NtSetInformationFile")
FakeWindows.Reset(), FakeWindowsTell("outside", HeldCopy.Bind("..\b.txt"))

HeldText(Text := "caf" . Chr(0xE9), Arguments*) {
	Detail := "before"
	Answer := FSWriteReplaceOwned("C:\out\a.txt", Text, ".new", &Detail, Arguments*)
	return Answer . " <" . Detail . "> " . FakeWindowsHeld(2)
}
HeldTextWith(Label, From, Refused, Raised, Settings*) {
	FakeWindows.Reset(Refused, Raised, Map(Settings*)), FakeWindowsTell(Label, HeldText.Bind(), From)
}
HeldAdmission(Answer) => (FakeWindows.Say(" admission" . A_IsCritical), Answer)
FakeWindowsTellEach("text", HeldText.Bind())
HeldTextWith("text in pieces", "WriteFile", "", "", "write limit", 2)
HeldTextWith("text not written", "SetFile", "", "", "write limit", 0)
HeldTextWith("text written too much", "SetFile", "", "", "write excess", 1)
HeldTextWith("text written too much later", "SetFile", "", "", "write limit", 2, "write excess", 1)
HeldTextWith("text stuck", "", "FlushFileBuffers1 SetFileInformationByHandle1", "")
HeldTextWith("text closes refused", "", "CloseHandle1 CloseHandle2", "")
FakeWindows.Reset(), FakeWindowsTell("text empty", HeldText.Bind(""), "FlushFileBuffers")
FakeWindows.Reset(), FakeWindowsTell("text admitted", HeldText.Bind("a", , , () => HeldAdmission(1)), "admission")
FakeWindows.Reset(), FakeWindowsTell("text not admitted", HeldText.Bind("a", , , () => HeldAdmission(0)), "admission")
FakeWindows.Reset(), FakeWindowsTell("text new only", HeldText.Bind("a", , , , false), "NtSetInformationFile")
; An error of another origin is told as it is, whatever its number.
HeldTold(Failure) => (*) => HeldThrow(Failure)
HeldThrow(Failure) {
	throw Failure
}
FakeWindows.Reset(), FakeWindowsTell("text preflight", HeldText.Bind("a", , HeldTold(OSError(5, "elsewhere"))), "SetFile")
FakeWindows.Reset(), FakeWindowsTell("text preflight words", HeldText.Bind("a", , HeldTold(Error("words", "owned text stage write"))), "SetFile")
; Without the receipts nothing but the answer changes.
HeldPlain() => FSWriteReplaceOwned("C:\out\a.txt", "a", ".new")
FakeWindows.Reset(), FakeWindowsTell("text without receipts", HeldPlain, "FlushFileBuffers")
ExitApp(0)
