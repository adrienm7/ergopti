; tests/fixtures/platform_child_system_control_files.ahk

; ==============================================================================
; MODULE: SystemControl File, Walk And Display Calls
; DESCRIPTION:
; What control.ahk asks Windows for files, the unblock walk and the display
; configuration (recorders: platform_child_system_control_recorders.ahk).
; ==============================================================================

#Include %A_LineFile%\..\platform_child_system_control_recorders.ahk

; ---------- Files ----------

Files() {
	Native := SystemControl()
	; A read-only file (0x21) is an ordinary one.
	Set("attributes", Map("gone", 0xFFFFFFFF, "link", 0x420, "plain", 0x21))
	for Code in [2, 5] {
		Set("error", Code)
		Ask(() => Native.DeleteZoneIdentifier("gone"))
	}
	Set("error", 5)
	Ask(() => Native.DeleteZoneIdentifier("link"))
	Ask(() => Native.DeleteZoneIdentifier("plain"))
	Set("DeleteFileW", 0)
	for Code in [2, 5] {
		Set("error", Code)
		Ask(() => Native.DeleteZoneIdentifier("plain"))
	}
	for Text in ["[ZoneTransfer]`r`nZoneId=3`r`nHostUrl=x", "zoneid=4  `r`n", "XZoneId=3", "ZoneId=3x", "ZoneId=", ""] {
		Set("text", Text)
		Ask(() => Native.ZoneId("a.ps1"))
	}
	for Code in [2, 123, 3, 5] {
		Set("open", Code)
		Ask(() => Native.ZoneId("a.ps1"))
	}
	Ask(() => Native.CreateNewFile("new.txt"))
	Set("CreateFileW", -1)
	for Code in [80, 5] {
		Set("error", Code)
		Ask(() => Native.CreateNewFile("new.txt"))
	}
	for Attribute in ["D", "A", ""] {
		Set("FileExist", Attribute)
		Ask(() => Native.IsDirectory("C:\x"))
		Ask(() => Native.IsExistingFile("C:\x"))
	}
	Set("FileExist", "A")
	Ask(() => Native.IsDirectory("a" . Chr(0) . "b"))
	Ask(() => Native.IsDirectory(12))
	for Path in [12, "", "a" . Chr(0) . "b", "a*", "a?", 'a"b', "a<", "a>", "a|b"]
		Ask(ObjBindMethod(Native, "IsExistingFile", Path))
	Ask(() => Native.WindowsTerminalPath())
	Set("FileExist", "")
	Ask(() => Native.WindowsTerminalPath())
}

; ---------- The unblock walk ----------

; The real directory walk, over a scratch folder of the scenario.
Under() {
	global CHILD_OUT
	Root := CHILD_OUT . ".dir"
	DirCreate(Root . "\sub")
	FileAppend("x", Root . "\a.txt")
	FileAppend("x", Root . "\sub\b.txt")
	Found := SystemControl().FilesUnder(Root)
	Line := "under " . Found.Length
	for Path in Found
		; The walk may spell the scratch folder in full where the root is short.
		Line .= " " . RegExReplace(Path, "^.*\.dir")
	Out(Line)
}

Walk(Native, Root, Limits*) {
	Result := Native.EnumerateUnblockFiles(Root, Limits*)
	Line := "failed " . Result.Failed . " files " . Result.Files.Length
	for Index, Path in Result.Files {
		if Index > 6
			break
		Line .= " " . SubStr(Path, 1, 12)
	}
	Out(Line)
}

Tree() {
	return Map("R", Rows([".", 0x10], ["..", 0x10], ["a.txt", 0x20], ["sub", 0x10], ["jump", 0x410], ["ref", 0x420]),
		"R\sub", Rows(["b.txt", 0]))
}

Enumeration() {
	Native := SystemControl()
	Under()
	Set("tree", Tree())
	Set("error", 18)
	Walk(Native, "R")
	Walk(Native, "R\")
	; Read-only entries stay what they are, and so does a read-only root.
	Set("tree", Map("R", Rows(["ro.txt", 0x21], ["rodir", 0x11]), "R\rodir", Rows(["c.txt", 0x20])))
	Set("attributes", Map("R", 0x11, "R\rodir", 0x11))
	Walk(Native, "R")
	Set("attributes", Map("R", 0x21))
	Walk(Native, "R")
	Clear("attributes")
	Set("tree", Tree())
	; A root that vanished, is a file or is a junction is not entered.
	for Attribute in [0xFFFFFFFF, 0x20, 0x410] {
		Set("attributes", Map("R", Attribute))
		Walk(Native, "R")
	}
	Clear("attributes")
	; A queued folder is checked again before it is entered.
	Set("attributes", Map("R\sub", 0x410))
	Walk(Native, "R")
	Clear("attributes")
	Set("tree", Map())
	for Code in [2, 5] {
		Set("error", Code)
		Walk(Native, "R")
	}
	Set("tree", Tree())
	; The end of a folder is told by one code; another one is an incomplete walk.
	Set("error", 5)
	Walk(Native, "R")
	Set("error", 18)
	Set("FindClose", 0)
	Walk(Native, "R")
}

Bounds() {
	Native := SystemControl()
	Set("error", 18)
	Set("tree", Tree())
	for Limit in [0, 1, 2, 4, 5]
		Walk(Native, "R", Limit)
	; "R" is 1 unit; its entries add 7, 5, 6 and 5, then R\sub\b.txt 11.
	for Units in [0, 1, 34, 35]
		Walk(Native, "R", 100, Units)
	Walk(Native, "", 1, 0)
	Set("tree", Map("R", Many(65536, "f")))
	Walk(Native, "R")
	Set("tree", Map("R", Many(65537, "f")))
	Walk(Native, "R")
	; 16384 paths of 256 units are 4 Mi units: with the root's 1, one too many.
	Long := Format("{:0254}", 0)
	Set("tree", Map("R", Many(16383, Long)))
	Walk(Native, "R")
	Set("tree", Map("R", Many(16384, Long)))
	Walk(Native, "R")
}

Many(Count, Name) {
	return {Count: Count, Row: (Index) => [Name, 0x20]}
}

; ---------- Display configuration ----------

class Screen extends SystemControl {
	DisplayConfigCall(Name, Args*) {
		Log(Name, Args)
		switch Name {
			case "GetDisplayConfigBufferSizes":
				NumPut("UInt", Answer("paths", 6), Args[4])
				NumPut("UInt", Answer("modes", 3), Args[6])
				return Answer(Name, 0)
			case "QueryDisplayConfig":
				Out("paths " . NumGet(Args[4], 0, "UInt") . " modes " . NumGet(Args[8], 0, "UInt") . " topology " . (Args[12] != 0))
				for Index, Row in Answer("rows", []) {
					At := Args[6] + (Index - 1) * 72
					NumPut("UInt", Row[1], At + 20)
					NumPut("Int", Row[2], At + 24)
					NumPut("UInt", Row[3], At + 28)
					NumPut("UInt", Row[4], At + 60)
				}
				if Args[12]
					NumPut("UInt", 4, Args[12])
				return Answer(Name, 0)
		}
		return 87
	}
}

; The buffers' sizes, which only the calls that fill them can tell.
class Sized extends Screen {
	_DisplayConfigRead(Flags) {
		Read := super._DisplayConfigRead(Flags)
		Out("path bytes " . Read.Paths.Size . " count " . Read.Count)
		return Read
	}
}

; Writes the size of every buffer big enough to hold display rows.
RoomsOfBuffers() {
	Own := Buffer.GetOwnPropDesc("Call")
	Allocate := Buffer.Call
	Room(Self, Size, Fill*) {
		if Size >= 64
			Out("room " . Size)
		return Allocate(Self, Size, Fill*)
	}
	Buffer.DefineProp("Call", {Call: Room})
	return () => Buffer.DefineProp("Call", Own)
}

Displays() {
	Restore := RoomsOfBuffers()
	Native := Sized()
	Ask(() => Native.DisplayTopology())
	; Two sources of one display, a second adapter's low and high parts, another
	; id and a target that is not there.
	Set("rows", [[9, 9, 9, 1], [7, 1, 5, 1], [7, 1, 5, 1], [8, 1, 5, 1], [7, 2, 5, 1], [7, 1, 6, 1]])
	Ask(() => Native.ConnectedDisplayCount())
	; Adapter parts and target ids whose digits run into each other stay apart,
	; and a target that is not there does not count.
	Set("rows", [[1, 23, 5, 1], [12, 3, 5, 1], [1, 2, 34, 1], [1, 23, 4, 1], [6, 6, 6, 0], [6, 6, 7, 0]])
	Ask(() => Native.ConnectedDisplayCount())
	Clear("rows")
	Set("paths", 0), Set("modes", 0)
	Ask(() => Native.ConnectedDisplayCount())
	Ask(() => Native.ApplyDisplayTopology(2))
	Set("QueryDisplayConfig", 122)
	Ask(() => Native.DisplayTopology())
	Set("QueryDisplayConfig", 31)
	Ask(() => Native.DisplayTopology())
	Set("GetDisplayConfigBufferSizes", 50)
	Ask(() => Native.DisplayTopology())
	; The production seam ends each call with its return type.
	Ask(() => SystemControl().DisplayConfigCall("SetDisplayConfig", "UInt", 1))
	Restore()
}

ChildMain(Map("files", Files, "enumeration", Enumeration, "bounds", Bounds, "displays", Displays))
