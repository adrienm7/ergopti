; tests/unit/core/fs/sqlite/test_copy_on_write_steps.ahk

; ==============================================================================
; MODULE: Copy-On-Write Overlay Steps
; DESCRIPTION:
; The calls an overlay makes to Windows and SQLite, in order and with their
; values, over a stand-in of both (copy_on_write_body.ahk). Each one fails in
; turn: the error names it, and what was already built is given back.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; The steps of an overlay on a 0x25000-byte file: two whole granules (64 KiB each)
; are mapped, the last 0x5000 bytes are read into the room that follows them.
; - 0x42000 reserves a placeholder, readable by nobody (1); 0x8002 splits it and keeps both parts;
; - 0x4000 puts a view in its place, copied on write (8); 0x7000 commits memory there (4);
; - 0x8000 releases.
class CowStep {
	static Handle := " sqlite3_file_control(33,main,29,&)", Size := " GetFileSizeEx(9,&)", Section := " CreateFileMappingW(9,0,2,0,0,0)"
	static Split := " VirtualFree(0x1000000,0x20000,0x8002)", View := " MapViewOfFile3(50,-1,0x1000000,0,0x20000,0x4000,8,0,0)"
	static Tail := " ReadFile(9,0x1020000,0x5000,&,0x20000+0of0)", Open := " open(:memory:)", Closed := " CloseHandle(50)"
	static Cache := " exec(700,PRAGMA cache_size=-256;)", Db := " sqlite3_close(0x2bc)", Whole := " VirtualFree(0x1000000,0,0x8000)"
	static Freed := " UnmapViewOfFile(0x1000000) VirtualFree(0x1020000,0,0x8000)"
	static Reserve(Total) => " VirtualAlloc2(0,0," . Total . ",0x42000,1,0,0)"
	static Room(Address, Size) => " VirtualAlloc2(0," . Address . "," . Size . ",0x7000,4,0,0)"
	static Image(Size, Total) => " sqlite3_deserialize(0x2bc,main,0x1000000," . Size . "," . Total . ",0)"
	static Start(Total) => this.Handle . this.Size . this.Section . this.Reserve(Total)
	static Mapped(Total, Room) => this.Start(Total) . this.Split . this.View . this.Room("0x1020000", Room)
	static Line(Answer, Calls, Log := "") => Answer . " |" . Calls . " |" . Log
}
_CowSt_Expect(Expected) {
	Report := TestReportOfChild("fixtures\core\fs\copy_on_write_body.ahk")
	loop Expected.Length // 2
		AssertEqual(Expected[2 * A_Index], Report.Get(Expected[2 * A_Index - 1], "(no such line)"), Expected[2 * A_Index - 1])
}

_CowSt_Builds() {
	S := CowStep, End := S.Cache . S.Closed
	_CowSt_Expect(["whole", S.Line(700, S.Mapped("0x40000", "0x20000") . S.Tail . S.Open . S.Image("0x25000", "0x40000") . End),
		"known", "10", "close", S.Line(0, S.Db . S.Freed), "forgotten", "0",
		; A file below one granule is only read, one of whole granules only mapped.
		"small", S.Line(700, S.Start("0x20000") . S.Room("0x1000000", "0x20000") . " ReadFile(9,0x1000000,0x1000,&,0+0of0)" . S.Open . S.Image("0x1000", "0x20000") . End),
		"close small", S.Line(0, S.Db . S.Whole),
		"one byte", S.Line(700, S.Start("0x20000") . S.Room("0x1000000", "0x20000") . " ReadFile(9,0x1000000,1,&,0+0of0)" . S.Open . S.Image("1", "0x20000") . End),
		"exact", S.Line(700, S.Mapped("0x30000", "0x10000") . S.Open . S.Image("0x20000", "0x30000") . End),
		; The room is rounded up to a granule, never beyond.
		"room to a granule", S.Line(700, S.Mapped("0x30000", "0x10000") . S.Tail . S.Open . S.Image("0x25000", "0x30000") . End),
		"room past a granule", S.Line(700, S.Mapped("0x40000", "0x20000") . S.Tail . S.Open . S.Image("0x25000", "0x40000") . End),
		"smallest", S.Line(700, S.Mapped("0x30000", "0x10000") . S.Tail . S.Open . S.Image("0x25000", "0x30000") . " exec(700,PRAGMA cache_size=-1;)" . S.Closed)])
}
Test("copy-on-write overlay: the file is mapped by whole granules, its tail read, room added (copy-on-write-steps)", _CowSt_Builds)

_CowSt_Refusals() {
	S := CowStep, Room := S.Mapped("0x40000", "0x20000"), Opened := Room . S.Tail . S.Open, Image := Opened . S.Image("0x25000", "0x40000")
	NoFile := "Error The source database has no file to map (SQLite "
	_CowSt_Expect(["sqlite3_file_control1", S.Line(NoFile . "12).", S.Handle), "file handle 0", S.Line(NoFile . "0).", S.Handle),
		"file handle -1", S.Line(NoFile . "0).", S.Handle),
		"GetFileSizeEx1", S.Line("OSError 5 GetFileSizeEx", S.Handle . S.Size),
		"empty file", S.Line("Error The source database file is empty.", S.Handle . S.Size),
		"CreateFileMappingW1", S.Line("OSError 5 CreateFileMappingW", S.Handle . S.Size . S.Section),
		"raised", S.Line("Error broken", S.Handle . S.Size . S.Section),
		"VirtualAlloc21", S.Line("OSError 5 VirtualAlloc2 placeholder", S.Start("0x40000") . S.Closed),
		"VirtualFree1", S.Line("OSError 5 VirtualFree placeholder split", S.Start("0x40000") . S.Split . S.Closed . S.Whole),
		"MapViewOfFile31", S.Line("OSError 5 MapViewOfFile3 copy-on-write", S.Start("0x40000") . S.Split . S.View . S.Closed . S.Whole
			. " VirtualFree(0x1020000,0,0x8000)"),
		"VirtualAlloc22", S.Line("OSError 5 VirtualAlloc2 growth area", Room . S.Closed . S.Freed),
		"small room refused", S.Line("OSError 5 VirtualAlloc2 growth area", S.Start("0x20000") . S.Room("0x1000000", "0x20000") . S.Closed . S.Whole),
		"ReadFile1", S.Line("OSError 5 ReadFile overlay tail", Room . S.Tail . S.Closed . S.Freed),
		"short", S.Line("Error The overlay read 20479 of the last 20480 byte(s) of the image.", Room . S.Tail . S.Closed . S.Freed),
		"open1", S.Line("Error SQLite could not open the overlay connection.", Opened . S.Closed . S.Freed),
		"sqlite3_deserialize1", S.Line("Error SQLite refused the copy-on-write image (5).", Image . S.Closed . S.Db . S.Freed),
		"exec1", S.Line("Error The overlay page cache could not be bounded.", Image . S.Cache . S.Closed . S.Db . S.Freed)])
}
Test("copy-on-write overlay: a step Windows or SQLite refuses is named and leaves nothing (copy-on-write-steps)", _CowSt_Refusals)

_CowSt_Arguments() {
	Needs := "ValueError A copy-on-write overlay needs ", Room := Needs . "a positive growth allowance.", Cache := Needs . "a positive page cache bound in KiB."
	_CowSt_Expect(["refused 1", CowStep.Line(Needs . "an open source database.", ""), "refused 2", CowStep.Line(Room, ""), "refused 3", CowStep.Line(Room, ""),
		"refused 4", CowStep.Line(Cache, ""), "refused 5", CowStep.Line(Cache, "")])
}
Test("copy-on-write overlay: an argument it cannot use is refused before any call (copy-on-write-steps)", _CowSt_Arguments)

_CowSt_Endings() {
	S := CowStep, Kept := "E[sqlite3] A copy-on-write overlay region could not be released (5)."
	_CowSt_Expect(["borrowed", S.Line("51", S.Db),
		"abandoned", S.Line("0", S.Db . " sqlite3_close_v2(0x2bc)", " W[sqlite3] A copy-on-write overlay closed with live statements; its mapping stays until exit."),
		"abandoned free", S.Line("0", S.Db . S.Freed),
		"kept by UnmapViewOfFile1", S.Line("0", S.Db . S.Freed, " " . Kept), "kept by VirtualFree1", S.Line("0", S.Db . S.Freed, " " . Kept),
		"kept small", S.Line("0", S.Db . S.Whole, " " . Kept),
		"released once", S.Line("1", S.Whole),
		; An offset beyond 4 GiB takes both halves of the structure.
		"far tail", S.Line("", " ReadFile(9,0x77000,0x500,&,0x20000+0x3of0)")])
}
Test("copy-on-write overlay: its memory is given back once SQLite lets go, and only then (copy-on-write-steps)", _CowSt_Endings)
