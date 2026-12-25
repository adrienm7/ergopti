; tests/unit/core/fs/refusals/test_held_publication_steps.ahk

; ==============================================================================
; MODULE: Held Publication Steps
; DESCRIPTION:
; The verified copy of a file over another and the owned replacement of a text,
; over a stand-in of Windows (held_publication_body.ahk): their exact calls, and
; what is deleted, closed and told when one of them is refused.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

class HeldStep {
	; The unpublished stage loses its attributes, then is deleted through its own handle.
	static Gone(Rank) => " SetFileInformationByHandle(p#" . Rank . ",i0,p[40],u40):i{0 0 0 0 80/0} SetFileInformationByHandle(p#" . Rank . ",i4,p[4],u1):i{delete 1}"
	static Closed(Rank) {
		Text := ""
		loop Rank
			Text .= " CloseHandle(p#" . (Rank + 1 - A_Index) . "):i"
		return Text
	}
	static Undone(Rank) => this.Gone(Rank) . this.Closed(Rank)
	static Opened(Within, Name, Shape := "u0x1000A7,p[48],p[16],p0,u16,u3,u3,u0x200021") {
		return " NtCreateFile(p&0," . Shape . ",p0,u0):u" . this.Object(Within, Name)
	}
	static Object(Within, Name) => "{p#" . Within . " " . Name . " " . StrLen(Name) * 2 . "/" . StrLen(Name) * 2 . " size30 flags40 p0}"
	static Stage(Within, Name, Attributes) => this.Opened(Within, Name, "u0xC0110000,p[48],p[16],p0," . Attributes . ",u0,u2,u0x200062")
	static Renamed(Rank, Folder, Name, Replace := 1) {
		return " NtSetInformationFile(p#" . Rank . ",p[16],p[32],u32,u10):u{" . Replace . " p#" . Folder . " " . Name . " " . StrLen(Name) * 2 . "}"
	}
	static Flushed(Rank) => " FlushFileBuffers(p#" . Rank . "):i"
	static Read(Rank, Into := "p*", Context := "0") => " BackupRead(p#" . Rank . "," . Into . ",u8,u&0,i0,i0,p&" . Context . "):i"
	static Ended(Kind, Rank) => " Backup" . Kind . "(p#" . Rank . ",p0,u0,u&0,i1,i0,p&" . (Kind == "Read" ? "reading#" : "writing#") . Rank . "):i"
	static Metadata(Attributes) => " SetFileInformationByHandle(p#5,i0,p[40],u40):i{0 0 12884901891 0 " . Attributes . "/0}"
	static Copied(Attributes := "27") => this.Metadata(Attributes) . this.Flushed(5) . this.Published()
	static Published() => this.Renamed(5, 3, "b.txt") . this.Flushed(5) . this.Closed(5)
}

_HeldStep_WholeCopy() {
	S := HeldStep, Both := S.Read(4, , "reading#4") . S.Read(5, , "reading#5"), Rewound := " SetFilePointerEx(p#4,l0,p0,u0):i"
	Look := (Rank) => " GetFileInformationByHandleEx(p#" . Rank . ",i0,p[40],u40):i"
	; Folders are held without sharing their deletion, the source without sharing its writing.
	return "1 <> 0123456789ab | CreateFileW(s'C:\root',u0x1000A7,u3,p0,u3,u0x2000000,p0):p" . S.Opened(1, "sub") . Look(2) . S.Opened(2, "deep") . Look(3)
		. " CreateFileW(s'C:\in\a.txt',u0x80000000,u1,p0,u3,u0,p0):p" . Look(4) . S.Stage(3, "b.txt.ergopti-restore.tmp", "u0x4080")
		. Rewound . S.Read(4, "p[8]") . " BackupWrite(p#5,p[8],u8,u&0,i0,i0,p&0):i" . S.Read(4, "p[8]", "reading#4")
		. " BackupWrite(p#5,p[8],u4,u&0,i0,i0,p&writing#5):i" . S.Read(4, "p[8]", "reading#4") . S.Ended("Read", 4) . S.Ended("Write", 5)
		. Rewound . " SetFilePointerEx(p#5,l0,p0,u0):i" . S.Read(4) . S.Read(5) . " RtlCompareMemory(p[8],p[8],q8):q" . Both
		. " RtlCompareMemory(p[8],p[8],q4):q" . Both . S.Ended("Read", 4) . S.Ended("Read", 5) . S.Copied()
}

; Step, words of the refusal, bytes of the stage by then, what follows. A raised call says its own
; words; the backup contexts it did not open are not given back.
_HeldStep_CopyRefusals() {
	S := HeldStep, Relative := "relative open of a held folder refused (NTSTATUS 0xC0000022)", All := "0123456789ab", One := "01234567"
	Reading := S.Ended("Read", 4), Written := Reading . S.Ended("Write", 5), Compared := Reading . S.Ended("Read", 5)
	Rows := [["CreateFileW1", "(5)", "", "", ""], ["CreateFileW2", "(5)", "", S.Closed(3), S.Closed(3)],
		["NtCreateFile1", Relative, "", S.Object(1, "sub") . S.Closed(1), S.Closed(1)], ["NtCreateFile2", Relative, "", S.Object(2, "deep") . S.Closed(2), S.Closed(2)],
		["NtCreateFile3", Relative, "", S.Object(3, "b.txt.ergopti-restore.tmp") . S.Closed(4), S.Closed(4)],
		["GetFileInformationByHandleEx3", "(5)", "", S.Closed(4), S.Closed(4)],
		["SetFilePointerEx1", "(5)", "", S.Undone(5), S.Undone(5)], ["SetFilePointerEx2", "(5)", All, S.Undone(5), S.Undone(5)], ["SetFilePointerEx3", "(5)", All, S.Undone(5), S.Undone(5)],
		["BackupRead1", "(5)", "", Reading . S.Undone(5), S.Undone(5)], ["BackupWrite1", "(5)", "", Written . S.Undone(5), Reading . S.Undone(5)],
		["BackupRead2", "(5)", One, Written . S.Undone(5), Written . S.Undone(5)], ["BackupWrite2", "(5)", One, Written . S.Undone(5), Written . S.Undone(5)],
		["BackupRead3", "(5)", All, Written . S.Undone(5), Written . S.Undone(5)],
		["BackupRead5", "(5)", All, Reading . S.Undone(5), S.Undone(5)], ["BackupRead6", "(5)", All, Compared . S.Undone(5), Reading . S.Undone(5)],
		["SetFileInformationByHandle1", "(5)", All, "{0 0 12884901891 0 27/0}" . S.Undone(5), S.Undone(5)], ["FlushFileBuffers1", "(5)", All, S.Undone(5), S.Undone(5)],
		["NtSetInformationFile1", "rename refused (NTSTATUS 0xC0000022)", All, "{1 p#3 b.txt 10}" . S.Undone(5), S.Undone(5)],
		["FlushFileBuffers2", "published, but (5)", All, S.Closed(5), S.Closed(5)]]
	loop 4
		Rows.Push(["BackupRead" . (A_Index + 6), "(5)", All, Compared . S.Undone(5), Compared . S.Undone(5)])
	Expected := _HeldStep_Refused("copy", Rows)
	; A folder that cannot be looked at is closed before those above it.
	for Rank in [1, 2]
		Expected.Push("copy refused GetFileInformationByHandleEx" . Rank, "0 <(5)>  |" . S.Closed(Rank + 1),
			"copy raised GetFileInformationByHandleEx" . Rank, "0 <raised by GetFileInformationByHandleEx" . Rank . ">  held #" . (Rank + 1) . " |" . S.Closed(Rank))
	return Expected
}

_HeldStep_Refused(Label, Rows) {
	Expected := []
	for Row in Rows
		Expected.Push(Label . " refused " . Row[1], "0 <" . Row[2] . "> " . Row[3] . " |" . Row[4],
			Label . " raised " . Row[1], "0 <" . (InStr(Row[2], "published, but ") == 1 ? "published, but " : "") . "raised by " . Row[1] . "> " . Row[3] . " |" . Row[5])
	return Expected
}

_HeldStep_Copies() {
	S := HeldStep, Expected := _HeldStep_CopyRefusals(), Fine := "1 <> 0123456789ab |"
	Expected.Push("copy", _HeldStep_WholeCopy(), "uneven", Fine . S.Flushed(5) . S.Published(),
		"linked source", Fine . S.Copied("2027"), "plain source", Fine . S.Copied("80"),
		"altered", "0 <the verified copy has different bytes> 1032547698``c |" . S.Undone(5),
		"grown", "0 <the verified copy has a different length> 0123456789ab\00 |" . S.Undone(5),
		"short", "0 <short stream write> 01234567 |" . S.Undone(5), "link", "0 <a folder of the path is a link>  |" . S.Closed(3),
		"stuck stage", "0 <(5); the stage stayed on disk (error 5)> 0123456789ab | SetFileInformationByHandle(p#5,i0,p[40],u40):i{0 0 0 0 80/0}" . S.Closed(5),
		"stuck deletion", "0 <(5); the stage stayed on disk (error 5)> 0123456789ab |" . S.Undone(5),
		"at the root", "1 <>  |" . S.Renamed(3, 1, "b.txt") . S.Flushed(3) . S.Closed(3), "outside", "0 <invalid relative path>  |")
	return Expected
}

_HeldStep_Texts() {
	S := HeldStep, All := "caf\C3\A9", Unwritten := "owned text stage write (Win32 5): (5)", Stuck := "owned text stage flush was not acknowledged"
	Ends := (Name := "a.txt", Replace := 1) => S.Renamed(2, 1, Name, Replace) . S.Flushed(2) . S.Closed(2), Write := (Count) => " WriteFile(p#2,p*,u" . Count . ",u&0,p0):i"
	Expected := _HeldStep_Refused("text", [["CreateFileW1", "(5)", "", "", ""],
		["NtCreateFile1", "relative open of a held folder refused (NTSTATUS 0xC0000022)", "", S.Object(1, "a.txt.new") . S.Closed(1), S.Closed(1)],
		["WriteFile1", Unwritten, "", S.Undone(2), S.Undone(2)], ["FlushFileBuffers1", Stuck, All, S.Undone(2), S.Undone(2)],
		["NtSetInformationFile1", "rename refused (NTSTATUS 0xC0000022)", All, "{1 p#1 a.txt 10}" . S.Undone(2), S.Undone(2)],
		["FlushFileBuffers2", "published, but published text flush was not acknowledged", All, S.Closed(2), S.Closed(2)]])
	for Kind in ["refused", "raised"]
		Expected.Push("text " . Kind . " CloseHandle1", "0 <; owned text stage close was not acknowledged> " . All . " held #2 | CloseHandle(p#1):i",
			"text " . Kind . " CloseHandle2", "0 <; owned text folder close was not acknowledged> " . All . " held #1 |")
	Expected.Push("text", "1 <> " . All . " | CreateFileW(s'C:\out',u0x100022,u3,p0,u3,u0x2000000,p0):p" . S.Stage(1, "a.txt.new", "u128") . Write(5) . S.Flushed(2) . Ends(),
		"text in pieces", "1 <> " . All . " |" . Write(5) . Write(3) . Write(1) . S.Flushed(2) . Ends(),
		"text not written", "0 <" . Unwritten . ">  |" . S.Undone(2), "text written too much", "0 <" . Unwritten . "> " . All . " |" . S.Undone(2),
		"text written too much later", "0 <" . Unwritten . "> ca\C3\A9 |" . S.Undone(2),
		"text stuck", "0 <" . Stuck . "; the stage stayed on disk (error 5)> " . All . " | SetFileInformationByHandle(p#2,i0,p[40],u40):i{0 0 0 0 80/0}" . S.Closed(2),
		"text closes refused", "0 <; owned text stage close was not acknowledged; owned text folder close was not acknowledged> " . All . " held #1 #2 | CloseHandle(p#1):i",
		"text empty", "1 <>  |" . S.Flushed(2) . Ends(), "text admitted", "1 <> a | admission16" . Ends(),
		"text not admitted", "0 <owned text publication final admission refused> a | admission16" . S.Undone(2), "text new only", "1 <> a |" . Ends(, 0),
		"text preflight", "0 <(5)> a |" . S.Undone(2), "text preflight words", "0 <words> a |" . S.Undone(2), "text without receipts", "1 |" . S.Flushed(2) . Ends())
	return Expected
}

_HeldStep_All() {
	Expected := _HeldStep_Copies(), Expected.Push(_HeldStep_Texts()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\fs\held_publication_body.ahk"))
}
Test("held publications: every refused step deletes the stage, closes its handles and says why (held-publication-steps)", _HeldStep_All)
