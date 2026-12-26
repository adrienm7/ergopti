; tests/unit/tray/test_notify_icon_paint.ahk

; ==============================================================================
; MODULE: Notification Icon Paint Tests
; DESCRIPTION:
; Looks at the icon tray/adapters/notify_icon.ahk paints, where its face is not
; installed too: a child process is given a copy of a shipped reading face,
; renamed to the readout's face for that process only. Also the
; refusal of a character without ink, the measures a refusal reports and the
; worker's counters before any frame.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ The readout face ========
; ====================================
; ====================================

_MWN_Put16(Data, Offset, Value) {
	NumPut("uchar", (Value >> 8) & 0xFF, "uchar", Value & 0xFF, Data, Offset)
}

; Writes a copy of a TrueType file whose name table calls the face Family.
_MWN_WriteRenamedFace(Source, Target, Family) {
	Font := FileRead(Source, "RAW")
	Entry := 0
	loop (NumGet(Font, 4, "uchar") << 8) | NumGet(Font, 5, "uchar") {
		At := 12 + 16 * (A_Index - 1)
		if StrGet(Font.Ptr + At, 4, "CP0") == "name"
			Entry := At
	}
	AssertTrue(Entry > 0, "setup: the source face has a name table")
	Records := [[1, Family], [2, "Regular"], [4, Family], [6, StrReplace(Family, " ")]]
	Head := 6 + 12 * Records.Length, Length := 0
	for Record in Records
		Length += 2 * StrLen(Record[2])
	Start := (Font.Size + 3) & ~3
	Out := Buffer(Start + Head + Length, 0)
	DllCall("RtlMoveMemory", "ptr", Out, "ptr", Font, "uptr", Font.Size)
	_MWN_Put16(Out, Start + 2, Records.Length)
	_MWN_Put16(Out, Start + 4, Head)
	Offset := 0
	for Record in Records {
		At := Start + 6 + 12 * (A_Index - 1)
		; Windows platform, Unicode BMP, US English.
		for Value in [3, 1, 0x409, Record[1], 2 * StrLen(Record[2]), Offset]
			_MWN_Put16(Out, At + 2 * (A_Index - 1), Value)
		Text := Record[2]
		loop parse Text
			_MWN_Put16(Out, Start + Head + Offset + 2 * (A_Index - 1), Ord(A_LoopField))
		Offset += 2 * StrLen(Text)
	}
	for Value in [Start, Head + Length] {
		_MWN_Put16(Out, Entry + 8 + 4 * (A_Index - 1), Value >> 16)
		_MWN_Put16(Out, Entry + 10 + 4 * (A_Index - 1), Value & 0xFFFF)
	}
	File := FileOpen(Target, "w")
	File.RawWrite(Out)
	File.Close()
}

; The painting runs in a child: GDI+ lists the installed faces once, at the
; first face a process asks for, so a face added here would never be seen.
_MWN_ChildSource(FacePath, ResultPath) {
	global _DriverDir
	Quote := Chr(34)
	Source := "
	(
#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off
global _VendorDir := ''
; A runtime error would otherwise wait in a dialog nobody answers.
OnError(Fail)
Main(A_Args[1], A_Args[2])
Fail(Thrown, *) {
	FileAppend(Thrown.Message, '*', 'UTF-8-RAW')
	ExitApp(4)
}
Say(Line) {
	FileAppend(Line . '``n', A_Args[2], 'UTF-8-RAW')
}
Main(FacePath, ResultPath) {
if FacePath != '' && DllCall('gdi32\AddFontResourceExW', 'wstr', FacePath, 'uint', 0x10, 'ptr', 0, 'int') < 1
	ExitApp(2)
DllCall('Kernel32\LoadLibraryW', 'str', 'gdiplus.dll', 'ptr')
Startup := Buffer(24, 0), NumPut('uint', 1, Startup), Token := 0
if DllCall('gdiplus\GdiplusStartup', 'ptr*', &Token, 'ptr', Startup, 'ptr', 0)
	ExitApp(3)
for Spec in [['888', 6, 4], ['188', 6, 4], ['1', 2, 4], ['8', 2, 4], ['1', 2, 10]] {
	HIcon := NotifyIcon_PaintNumber(32, Spec[1], 0xFF336699, 0xFFCC00, 24, 3.2, Spec[2], Spec[3], 0.75)
	Shot := PixelProbe_Draw(32, 32, (Dc) => DllCall('User32\DrawIconEx', 'ptr', Dc, 'int', 0, 'int', 0,
		'ptr', HIcon, 'int', 32, 'int', 32, 'uint', 0, 'ptr', 0, 'uint', 3), 0x00FF00)
	Pixels := ''
	loop 32 {
		Y := A_Index - 1
		loop 32
			Pixels .= Shot.Get(A_Index - 1, Y) . ','
	}
	Say(Pixels)
	NotifyIcon_DestroyIcon(HIcon)
}
Family := 0, TextFormat := 0
DllCall('gdiplus\GdipCreateFontFamilyFromName', 'wstr', 'Segoe UI', 'ptr', 0, 'ptr*', &Family)
DllCall('gdiplus\GdipStringFormatGetGenericTypographic', 'ptr*', &TextFormat)
Outline := _NotifyIcon_GlyphOutline(Family, '8', 24, TextFormat)
Say(Outline.w > 0 && Outline.h > Outline.w ? 'ink' : 'flat')
try {
	_NotifyIcon_GlyphOutline(Family, ' ', 24, TextFormat)
	Say('accepted')
} catch OSError as Refusal
	Say(InStr(Refusal.Message, 'no ink') ? 'refused' : Refusal.Message)
ExitApp(0)
}
	)"
	Includes := ""
	for Included in [_DriverProductionFileForSymbol("_NotifyIcon_GlyphOutline"), _DriverDir . "\tests\support\pixel_probe.ahk"]
		Includes .= "#Include " . Included . "`n"
	return Chr(0xFEFF) . Source . "`n" . Includes
}

; Whether GDI resolves the readout's face by its own name on this host.
_MWN_HostHasReadoutFace() {
	Dc := DllCall("gdi32\CreateCompatibleDC", "ptr", 0, "ptr")
	LogFont := Buffer(92, 0)
	StrPut("Segoe UI", LogFont.Ptr + 28, 32, "UTF-16")
	Font := DllCall("gdi32\CreateFontIndirectW", "ptr", LogFont, "ptr")
	Previous := DllCall("gdi32\SelectObject", "ptr", Dc, "ptr", Font, "ptr")
	Name := Buffer(128, 0)
	DllCall("gdi32\GetTextFaceW", "ptr", Dc, "int", 64, "ptr", Name)
	DllCall("gdi32\SelectObject", "ptr", Dc, "ptr", Previous)
	DllCall("gdi32\DeleteObject", "ptr", Font)
	DllCall("gdi32\DeleteDC", "ptr", Dc)
	return StrGet(Name, "UTF-16") == "Segoe UI"
}

; Runs the child once and returns what it wrote, one line per painted icon.
_MWN_Painted() {
	global _SharedDir, TEST_NATIVE_SETTLE_TIMEOUT_MS
	static Lines := 0
	if IsObject(Lines)
		return Lines
	Root := A_Temp . "\mwn_paint_" . A_ScriptHwnd . "_" . A_TickCount
	FSCreateDirectoryExclusiveStrict(Root)
	Face := ""
	if !_MWN_HostHasReadoutFace() {
		Face := Root . "\face.ttf"
		_MWN_WriteRenamedFace(_SharedDir . "\ui\fonts\atkinson-hyperlegible\atkinson-hyperlegible-latin-400-normal.ttf",
			Face, "Segoe UI")
	}
	FileAppend(_MWN_ChildSource(Face, Root . "\result"), Root . "\paint.ahk", "UTF-8-RAW")
	State := { Calls: 0, Code: -1, Output: "" }
	Child := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut=UTF-8", Root . "\paint.ahk", Face, Root . "\result"],
		_MWN_ChildDone.Bind(State))
	AssertTrue(Child.start(), "setup: the painting child starts")
	Started := A_TickCount
	while State.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
		_SR_TreePoll()
		Sleep(10)
	}
	Child.terminate()
	AssertEqual(0, State.Code, "the painting child failed: " . State.Output)
	Read := StrSplit(RTrim(FileRead(Root . "\result", "UTF-8"), "`n"), "`n")
	DirDelete(Root, true)
	return Lines := Read
}

_MWN_ChildDone(State, Code, Output, ErrorText) {
	State.Calls += 1, State.Code := Code, State.Output := Output . ErrorText
}





; ===========================
; ===========================
; ======= 2/ The icon =======
; ===========================
; ===========================

; The pixels of the Nth icon the child painted.
_MWN_Shot(Index) {
	Values := StrSplit(RTrim(_MWN_Painted()[Index], ","), ",")
	return { Get: (Self, X, Y) => Integer(Values[Y * 32 + X + 1]) }
}

; The box of the pixels in the text color.
_MWN_Ink(Shot) {
	Box := { Left: 32, Right: -1, Top: 32, Bottom: -1, Count: 0 }
	loop 32 {
		Y := A_Index - 1
		loop 32 {
			X := A_Index - 1
			if Shot.Get(X, Y) != 0xFFCC00
				continue
			Box.Left := Min(Box.Left, X), Box.Right := Max(Box.Right, X)
			Box.Top := Min(Box.Top, Y), Box.Bottom := Max(Box.Bottom, Y)
			Box.Count += 1
		}
	}
	return Box
}

_MWN_FillIsARoundedSquare() {
	Shot := _MWN_Shot(5)
	for Corner in [[0, 0], [31, 0], [0, 31], [31, 31]]
		AssertEqual(0x00FF00, Shot.Get(Corner[1], Corner[2]), "each corner is rounded away")
	for Edge in [[16, 0], [31, 16], [16, 31], [0, 16]]
		AssertEqual(0x336699, Shot.Get(Edge[1], Edge[2]), "the fill reaches every edge")
	for Inner in [[4, 4], [27, 4], [27, 27], [4, 27]]
		AssertEqual(0x336699, Shot.Get(Inner[1], Inner[2]), "the corners keep their radius")
}
Test("notify icon paint: the fill is a square rounded at its four corners (notify-paint)", _MWN_FillIsARoundedSquare)

_MWN_InkKeepsInsetAndCentre() {
	for Index, Text in ["888", "188"] {
		Ink := _MWN_Ink(_MWN_Shot(Index))
		AssertTrue(Ink.Count > 0, Text . " is painted in the asked color")
		AssertTrue(Ink.Left >= 6 && Ink.Right < 26,
			Format("{1} keeps the inset on both sides: {2}..{3}", Text, Ink.Left, Ink.Right))
		AssertTrue(Abs(Ink.Top - (31 - Ink.Bottom)) <= 1,
			Format("{1} is centered vertically: {2}..{3}", Text, Ink.Top, Ink.Bottom))
	}
	One := _MWN_Ink(_MWN_Shot(3)), Eight := _MWN_Ink(_MWN_Shot(4))
	AssertEqual((One.Right - One.Left + 1) * (One.Bottom - One.Top + 1), One.Count, "the one is a solid bar")
	Bar := _MWN_Shot(3)
	loop One.Bottom - One.Top + 1 {
		Y := One.Top + A_Index - 1
		AssertEqual(0x336699, Bar.Get(One.Left - 1, Y), "no soft column left of the bar")
		AssertEqual(0x336699, Bar.Get(One.Right + 1, Y), "nor right of it")
	}
	AssertTrue(Abs(One.Top - Eight.Top) <= 1 && Abs(One.Bottom - Eight.Bottom) <= 1,
		"the bar and the digits share one band")
}
Test("notify icon paint: the digits keep the inset and the centered band (notify-paint)", _MWN_InkKeepsInsetAndCentre)

_MWN_CharacterWithoutInkIsRefused() {
	Lines := _MWN_Painted()
	AssertEqual("ink", Lines[6], "control: a digit's ink is taller than wide")
	AssertEqual("refused", Lines[7], "a blank cannot be laid out on its ink")
}
Test("notify icon paint: a character without ink is refused (notify-paint)", _MWN_CharacterWithoutInkIsRefused)





; ====================================
; ====================================
; ======= 3/ Reports and stats =======
; ====================================
; ====================================

_MWN_RefusalsReportTheirMeasures() {
	Err := _MWT_Thrown(() => NotifyIcon_FitText(10, 12, 14, 2))
	AssertTrue(Err is ValueError)
	AssertEqual("12 14 2", Err.Extra, "font size, room and scale, told apart")
	Err := _MWT_Thrown(() => NotifyIcon_DigitLayout([2, 3], -1, 9, 16, 14, 0.75))
	AssertTrue(Err is ValueError)
	AssertEqual("2 9 -1", Err.Extra, "digit count, height and gap, told apart")
}
Test("notify icon paint: a refused layout reports its measures (notify-paint)", _MWN_RefusalsReportTheirMeasures)

_MWN_StatsBeforeAnyFrame() {
	Stats := NotifyIcon_WorkerStats()
	for Name in ["published", "superseded", "failures", "lastOsError"]
		AssertTrue(Stats.%Name% is Integer && Stats.%Name% >= 0, Name . " is a counter")
}
Test("notify icon paint: the worker answers its counters (notify-paint)", _MWN_StatsBeforeAnyFrame)
