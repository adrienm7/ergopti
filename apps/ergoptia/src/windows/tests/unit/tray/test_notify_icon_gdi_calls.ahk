; tests/unit/tray/test_notify_icon_gdi_calls.ahk

; ==============================================================================
; MODULE: Notification Icon Painter Calls
; DESCRIPTION:
; What NotifyIcon_PaintNumber asks of GDI+, answered by a stand-in that knows the
; signature of each call and the ink box of each character: no face has to be
; installed. The whole drawing is checked against the geometry worked out by
; hand, and every step is refused in turn: the refusal is told, and each object
; made before it is released once.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ GDI+ stand-in =========
; ==================================
; ==================================

; The argument types of each call, as the GDI+ flat API declares them. « Out »
; names what the call makes, « Free » what it releases.
_NGC_Api() {
	return Map(
		"GdipCreateBitmapFromScan0", { Types: "int int int int ptr ptr*", Out: "bitmap" },
		"GdipGetImageGraphicsContext", { Types: "ptr ptr*", Out: "graphics" },
		"GdipSetSmoothingMode", { Types: "ptr int" },
		"GdipSetPixelOffsetMode", { Types: "ptr int" },
		"GdipGraphicsClear", { Types: "ptr uint" },
		"GdipCreatePath", { Types: "int ptr*", Out: "path" },
		"GdipAddPathArc", { Types: "ptr float float float float float float" },
		"GdipClosePathFigure", { Types: "ptr" },
		"GdipCreateSolidFill", { Types: "uint ptr*", Out: "brush" },
		"GdipFillPath", { Types: "ptr ptr ptr" },
		"GdipCreateFontFamilyFromName", { Types: "wstr ptr ptr*", Out: "family" },
		"GdipStringFormatGetGenericTypographic", { Types: "ptr*", Out: "generic" },
		"GdipCloneStringFormat", { Types: "ptr ptr*", Out: "format" },
		"GdipAddPathString", { Types: "ptr wstr int ptr int float ptr ptr" },
		"GdipFlattenPath", { Types: "ptr ptr float" },
		"GdipGetPathWorldBounds", { Types: "ptr ptr ptr ptr" },
		"GdipFillRectangle", { Types: "ptr ptr float float float float" },
		"GdipCreateMatrix2", { Types: "float float float float float float ptr*", Out: "matrix" },
		"GdipTransformPath", { Types: "ptr ptr" },
		"GdipCreateHICONFromBitmap", { Types: "ptr ptr*", Out: "icon" },
		"GdipDeleteMatrix", { Types: "ptr", Free: "matrix" },
		"GdipDeletePath", { Types: "ptr", Free: "path" },
		"GdipDeleteBrush", { Types: "ptr", Free: "brush" },
		"GdipDeleteStringFormat", { Types: "ptr", Free: "format" },
		"GdipDeleteFontFamily", { Types: "ptr", Free: "family" },
		"GdipDeleteGraphics", { Types: "ptr", Free: "graphics" },
		"GdipDisposeImage", { Types: "ptr", Free: "bitmap" })
}

; One run of the stand-in. RefusedStep is the step GDI+ refuses, 0 for none; the
; ink boxes are { x, y, w, h } by character.
class _NGC_Gdi {
	__New(Boxes, RefusedStep := 0) {
		this.Boxes := Boxes, this.RefusedStep := RefusedStep
		this.Lines := [], this.Names := Map(), this.Made := Map(), this.Freed := Map()
		this.Chars := Map(), this.Faults := []
		this.Steps := 0, this.Api := _NGC_Api(), this.ByAddress := Map()
		Module := DllCall("Kernel32\LoadLibraryW", "Str", "gdiplus.dll", "Ptr")
		for Name in this.Api
			this.ByAddress[DllCall("Kernel32\GetProcAddress", "Ptr", Module, "AStr", Name, "Ptr")] := Name
	}

	; The function a call names, "" for one that is not GDI+'s.
	NameOf(Target) {
		if Target is Integer
			return this.ByAddress.Get(Target, "")
		return RegExMatch(Target, "i)^gdiplus\\(\w+)$", &Found) ? Found[1] : ""
	}

	Answer(Args) {
		Name := this.NameOf(Args[1])
		if Name == ""
			return 0
		if !this.Api.Has(Name) {
			this.Faults.Push("unknown call " . Name)
			return { Value: 0 }
		}
		Call := this.Api[Name], Values := this.Values(Name, Args, StrSplit(Call.Types, " "))
		if Call.HasOwnProp("Free") {
			Handle := Values[1]
			this.Freed[Handle] := this.Freed.Get(Handle, 0) + 1
			if this.Made.Get(Handle, "") != Call.Free
				this.Faults.Push(Name . " was given " . this.Shown(Handle))
			return { Value: 0 }
		}
		this.Steps += 1
		if this.Steps == this.RefusedStep
			return { Value: 2 }
		if Name == "GdipAddPathString"
			this.Chars[Values[1]] := Values[2]
		if Name == "GdipGetPathWorldBounds" {
			Box := this.Boxes[this.Chars[Values[1]]]
			NumPut("Float", Box[1], "Float", Box[2], "Float", Box[3], "Float", Box[4], Values[2])
		}
		this.Lines.Push(Name . "(" . this.Join(Values) . ")")
		if Call.HasOwnProp("Out")
			this.Make(Call.Out, Args)
		return { Value: 0 }
	}

	; The arguments without the pointer that receives an object, their types checked.
	Values(Name, Args, Types) {
		Values := []
		if Args.Length != 1 + 2 * Types.Length
			this.Faults.Push(Name . " takes " . Types.Length . " arguments")
		for Type in Types {
			if StrLower(Args[2 * A_Index]) != Type
				this.Faults.Push(Name . " argument " . A_Index . " is a " . Type)
			if Type != "ptr*"
				Values.Push(Args[2 * A_Index + 1])
		}
		return Values
	}

	Make(Kind, Args) {
		Handle := 0x100000 + 16 * (this.Names.Count + 1), Number := 1
		for , Other in this.Made
			Number += Other == Kind
		this.Names[Handle] := Kind . Number, this.Made[Handle] := Kind
		Ref := Args[Args.Length], %Ref% := Handle
	}

	Join(Values) {
		Text := ""
		for Value in Values
			Text .= (A_Index > 1 ? ", " : "") . this.Shown(Value)
		return Text
	}

	Shown(Value) {
		if Value is Buffer
			return Format("[{:g} {:g} {:g} {:g}]", NumGet(Value, 0, "Float"), NumGet(Value, 4, "Float"),
				NumGet(Value, 8, "Float"), NumGet(Value, 12, "Float"))
		if Value is Float
			return Format("{:g}", Round(Value, 4))
		return this.Names.Get(Value, Value)
	}

	; The objects made and never released, or released twice; the typographic
	; format is GDI+'s own, and the icon is the caller's.
	Leaks() {
		Told := ""
		for Handle, Kind in this.Made
			if Kind != "generic" && Kind != "icon" && this.Freed.Get(Handle, 0) != 1
				Told .= Format("{1} was released {2} time(s). ", this.Names[Handle], this.Freed.Get(Handle, 0))
		return Told
	}
}

; Paints a number on the stand-in. @returns {Object} { Gdi, Icon, Err }
_NGC_Paint(RefusedStep := 0, Boxes := 0, Text := "817", Inset := 3) {
	Gdi := _NGC_Gdi(Boxes || Map("1", [1, 4, 6, 15], "I", [2, 4, 3, 15], "8", [1.5, 3.5, 9, 16], "7", [0.5, 4, 8, 15]),
		RefusedStep)
	Icon := 0, Err := 0
	_MSC_Recorded(DllCall, Body, (Args) => Gdi.Answer(Args))
	return { Gdi: Gdi, Icon: Icon, Err: Err }
	Body() {
		try Icon := NotifyIcon_PaintNumber(32, Text, 0xFF336699, 0xFFCC00, 20, 2, Inset, 5, 0.5)
		catch Any as Raised
			Err := Raised
	}
}





; ==============================
; ==============================
; ======= 2/ The drawing =======
; ==============================
; ==============================

; An outline: the character in bold at 20 px, flattened, then its ink box.
_NGC_Outline(Path, Char) {
	return ["GdipCreatePath(0)",
		Format("GdipAddPathString({1}, {2}, -1, family1, 1, 20, [0 0 0 0], format1)", Path, Char),
		Format("GdipFlattenPath({1}, 0, 0.05)", Path)]
}

_NGC_TheWholeDrawing() {
	Painted := _NGC_Paint()
	AssertEqual(0, Painted.Err, "the number is painted")
	AssertEqual("icon1", Painted.Gdi.Shown(Painted.Icon), "the caller receives the icon")
	Expected := ["GdipCreateBitmapFromScan0(32, 32, 0, 2498570, 0)", "GdipGetImageGraphicsContext(bitmap1)",
		"GdipSetSmoothingMode(graphics1, 4)", "GdipSetPixelOffsetMode(graphics1, 4)", "GdipGraphicsClear(graphics1, 0)",
		"GdipCreatePath(0)", "GdipAddPathArc(path1, 0, 0, 10, 10, 180, 90)", "GdipAddPathArc(path1, 22, 0, 10, 10, 270, 90)",
		"GdipAddPathArc(path1, 22, 22, 10, 10, 0, 90)", "GdipAddPathArc(path1, 0, 22, 10, 10, 90, 90)",
		"GdipClosePathFigure(path1)", "GdipCreateSolidFill(4281558681)", "GdipFillPath(graphics1, brush1, path1)",
		"GdipCreateFontFamilyFromName(Segoe UI, 0)", "GdipStringFormatGetGenericTypographic()",
		"GdipCloneStringFormat(generic1)"]
	; The font's « 1 » for the band, its « I » for the stem, then the digits drawn from their outline.
	for Pair in [["path2", "1"], ["path3", "I"], ["path4", "8"], ["path5", "7"]]
		Expected.Push(_NGC_Outline(Pair*)*)
	; The band of 15 snaps to 14 on a side of 32: a scale of 14/15, a top at 9. The
	; widths 9, 3 and 8 become 8, 3 and 7 columns with gaps of 2, from column 5.
	Expected.Push("GdipCreateSolidFill(4294953984)", "GdipCreateMatrix2(0.8889, 0, 0, 0.9333, 3.6667, 5.2667)",
		"GdipTransformPath(path4, matrix1)", "GdipFillPath(graphics1, brush2, path4)",
		"GdipFillRectangle(graphics1, brush2, 15, 9, 3, 14)", "GdipCreateMatrix2(0.875, 0, 0, 0.9333, 19.5625, 5.2667)",
		"GdipTransformPath(path5, matrix2)", "GdipFillPath(graphics1, brush2, path5)", "GdipCreateHICONFromBitmap(bitmap1)")
	Drawn := []
	for Line in Painted.Gdi.Lines
		if !InStr(Line, "GdipGetPathWorldBounds")
			Drawn.Push(Line)
	loop Max(Expected.Length, Drawn.Length)
		AssertEqual(Expected.Has(A_Index) ? Expected[A_Index] : "", Drawn.Has(A_Index) ? Drawn[A_Index] : "",
			"step " . A_Index)
	AssertEqual("", _NIL_Join(Painted.Gdi.Faults), "each call has GDI+'s own signature")
	AssertEqual("", Painted.Gdi.Leaks(), "nothing but the icon outlives the painting")
}
Test("notify icon gdi calls: a number is a rounded fill and its digits laid on whole columns (notify-gdi)",
	_NGC_TheWholeDrawing)

; Of 32 pixels, an inset of 5 on both sides leaves the 22 columns the row takes.
_NGC_TheInsetIsKeptOnBothSides() {
	Wide := _NGC_Paint(), Exact := _NGC_Paint(, , , 5)
	AssertEqual(_NIL_Join(Wide.Gdi.Lines), _NIL_Join(Exact.Gdi.Lines), "a row that just fits is not narrowed")
	Narrow := _NGC_Paint(, , , 6)
	AssertTrue(_NIL_Join(Wide.Gdi.Lines) != _NIL_Join(Narrow.Gdi.Lines), "two columns less narrow it")
}
Test("notify icon gdi calls: a number takes what the two insets leave (notify-gdi)", _NGC_TheInsetIsKeptOnBothSides)

_NGC_OnlyANumberIsPainted() {
	Painted := _NGC_Paint(, , "8a")
	AssertTrue(Painted.Err is ValueError)
	AssertEqual("The readout icon paints digits only", Painted.Err.Message)
	AssertEqual("8a", Painted.Err.Extra, "the refusal names the text")
	AssertEqual("NotifyIcon_PaintNumber", Painted.Err.What)
	AssertEqual(0, Painted.Gdi.Steps, "and nothing is drawn")
}
Test("notify icon gdi calls: a text that is no number is named (notify-gdi)", _NGC_OnlyANumberIsPainted)

_NGC_EveryRefusalReleasesWhatWasMade() {
	Steps := _NGC_Paint().Gdi.Steps
	AssertTrue(Steps > 40, "setup: the painting has its steps")
	loop Steps {
		Painted := _NGC_Paint(A_Index)
		AssertTrue(Painted.Err is OSError, "step " . A_Index . " refused fails the painting")
		AssertEqual("GDI+ status 2 while painting the readout icon.", Painted.Err.Message, "and says the status")
		AssertEqual(0, Painted.Icon, "no icon is answered")
		AssertEqual(A_Index, Painted.Gdi.Steps, "nothing is drawn after the refusal")
		AssertEqual("", _NIL_Join(Painted.Gdi.Faults), "only what was made is released, step " . A_Index)
		AssertEqual("", Painted.Gdi.Leaks(), "refused step " . A_Index)
	}
}
Test("notify icon gdi calls: a refusal at any step is told and leaks nothing (notify-gdi)",
	_NGC_EveryRefusalReleasesWhatWasMade)

_NGC_AFlatCharacterIsRefused() {
	for Box in [[0, 0, 0, 15], [0, 0, 6, 0]] {
		Painted := _NGC_Paint(, Map("1", Box))
		AssertTrue(Painted.Err is OSError, "a character without width or height has no ink")
		AssertEqual("The font has no ink for « 1 ».", Painted.Err.Message)
		AssertEqual("", Painted.Gdi.Leaks())
	}
	Painted := _NGC_Paint(, Map("1", [0, 0, 0.5, 0.5], "I", [0, 0, 0.5, 0.5], "8", [0, 0, 0.5, 0.5], "7", [0, 0, 0.5, 0.5]))
	AssertEqual(0, Painted.Err, "half a pixel of ink is ink")
}
Test("notify icon gdi calls: a character without ink is named (notify-gdi)", _NGC_AFlatCharacterIsRefused)
