; tests/support/pixel_probe.ahk

; ==============================================================================
; MODULE: Pixel Probe
; DESCRIPTION:
; Reads what a driver surface actually painted, so an accessibility check can
; judge pixels instead of the colours the code meant to use (WCAG 1.4.6
; measured on ink, a glyph that came out as a missing-glyph box, text cut by an
; edge). A window is printed into a 32-bit top-down DIB through PrintWindow,
; which needs no screen pixel and so no visible window; a draw routine is run
; on a memory DC holding the same kind of DIB. The capture can be written as a
; BMP to the folder ERGOPTI_A11Y_SHOTS names, for a person or a vision review
; to look at; without that variable nothing is written.
; ==============================================================================

#Requires AutoHotkey v2.0

; A pixel is ink when one channel differs from the background by more than
; this: ClearType fringes stay ink, JPEG-like noise does not exist in GDI.
global PIXEL_PROBE_INK_DELTA := 40
; The environment variable naming the folder captures are saved to.
global PIXEL_PROBE_SHOTS_ENV := "ERGOPTI_A11Y_SHOTS"





; ===========================
; ===========================
; ======= 1/ Captures =======
; ===========================
; ===========================

; A capture: its size and its BGRA pixels, top row first.
class PixelShot {
	__New(W, H) {
		if (W <= 0 || H <= 0)
			throw ValueError("A capture needs a positive size, got " . W . "x" . H . ".")
		this.W := W
		this.H := H
		this.Bits := Buffer(W * H * 4, 0)
	}

	; The 0xRRGGBB colour of one pixel.
	Get(X, Y) {
		if (X < 0 || Y < 0 || X >= this.W || Y >= this.H)
			throw ValueError("Pixel " . X . "," . Y . " lies outside the " . this.W . "x" . this.H . " capture.")
		return NumGet(this.Bits, (Y * this.W + X) * 4, "UInt") & 0xFFFFFF
	}
}

; Runs Draw(Dc, Bitmap) on a memory DC holding a W x H 32-bit DIB filled with
; Fill, and returns what it painted.
; @param W {Integer}
; @param H {Integer}
; @param Draw {Func} Called with the DC.
; @param Fill {Integer} 0xRRGGBB painted first, so untouched pixels are known.
; @returns {PixelShot}
PixelProbe_Draw(W, H, Draw, Fill := 0xFF00FF) {
	Shot := PixelShot(W, H)
	Info := _PixelProbe_BitmapInfo(W, H)
	Screen := DllCall("GetDC", "Ptr", 0, "Ptr")
	Dc := DllCall("gdi32\CreateCompatibleDC", "Ptr", Screen, "Ptr")
	DllCall("ReleaseDC", "Ptr", 0, "Ptr", Screen)
	Bits := 0
	Bitmap := DllCall("gdi32\CreateDIBSection", "Ptr", Dc, "Ptr", Info, "UInt", 0, "Ptr*", &Bits, "Ptr", 0, "UInt", 0, "Ptr")
	if !Bitmap {
		DllCall("gdi32\DeleteDC", "Ptr", Dc)
		throw OSError(A_LastError, -1, "CreateDIBSection refused a " . W . "x" . H . " capture")
	}
	Previous := DllCall("gdi32\SelectObject", "Ptr", Dc, "Ptr", Bitmap, "Ptr")
	try {
		; The DIB holds BGRA: 0xRRGGBB is its little-endian pixel with alpha 0.
		loop W * H
			NumPut("UInt", Fill, Bits, (A_Index - 1) * 4)
		Draw.Call(Dc)
		DllCall("gdi32\GdiFlush")
		DllCall("RtlMoveMemory", "Ptr", Shot.Bits, "Ptr", Bits, "UPtr", W * H * 4)
	} finally {
		DllCall("gdi32\SelectObject", "Ptr", Dc, "Ptr", Previous)
		DllCall("gdi32\DeleteObject", "Ptr", Bitmap)
		DllCall("gdi32\DeleteDC", "Ptr", Dc)
	}
	return Shot
}

; Prints a window's client area as it paints itself, hidden or not.
; @param Hwnd {Integer}
; @returns {PixelShot}
PixelProbe_Window(Hwnd) {
	static PW_CLIENTONLY := 0x1
	Rect := Buffer(16, 0)
	if !DllCall("GetClientRect", "Ptr", Hwnd, "Ptr", Rect)
		throw OSError(A_LastError, -1, "GetClientRect refused the window to capture")
	W := NumGet(Rect, 8, "Int"), H := NumGet(Rect, 12, "Int")
	Printed := 0
	Shot := PixelProbe_Draw(W, H, (Dc) => (Printed := DllCall("PrintWindow", "Ptr", Hwnd, "Ptr", Dc, "UInt", PW_CLIENTONLY)))
	if !Printed
		throw OSError(A_LastError, -1, "PrintWindow refused the window to capture")
	return Shot
}

_PixelProbe_BitmapInfo(W, H) {
	Info := Buffer(40, 0)
	NumPut("UInt", 40, Info, 0)
	NumPut("Int", W, Info, 4)
	NumPut("Int", -H, Info, 8)       ; negative: top-down rows
	NumPut("UShort", 1, Info, 12)
	NumPut("UShort", 32, Info, 14)
	return Info
}

; Writes the capture as Name.bmp into the folder ERGOPTI_A11Y_SHOTS names.
; @returns {String} The path written, "" when no folder is asked for.
PixelProbe_Save(Shot, Name) {
	global PIXEL_PROBE_SHOTS_ENV
	Folder := EnvGet(PIXEL_PROBE_SHOTS_ENV)
	if (Folder == "")
		return ""
	if !RegExMatch(Name, "^[A-Za-z0-9_.-]+$")
		throw ValueError("A capture name is a plain file name, got « " . Name . " ».")
	DirCreate(Folder)
	Path := Folder . "\" . Name . ".bmp"
	Size := Shot.W * Shot.H * 4
	Header := Buffer(54, 0)
	NumPut("UShort", 0x4D42, Header, 0)       ; "BM"
	NumPut("UInt", 54 + Size, Header, 2)
	NumPut("UInt", 54, Header, 10)
	DllCall("RtlMoveMemory", "Ptr", Header.Ptr + 14, "Ptr", _PixelProbe_BitmapInfo(Shot.W, Shot.H), "UPtr", 40)
	Output := FileOpen(Path, "w")
	if !IsObject(Output)
		throw OSError(A_LastError, -1, "The capture " . Path . " could not be written")
	try {
		Output.RawWrite(Header, 54)
		Output.RawWrite(Shot.Bits, Size)
	} finally Output.Close()
	return Path
}





; ======================================
; ======================================
; ======= 2/ Colour and contrast =======
; ======================================
; ======================================

; WCAG 2.2 relative luminance of 0xRRGGBB.
PixelProbe_Luminance(Rgb) {
	Total := 0
	for Weight in [[16, 0.2126], [8, 0.7152], [0, 0.0722]] {
		C := ((Rgb >> Weight[1]) & 0xFF) / 255
		Total += Weight[2] * (C <= 0.04045 ? C / 12.92 : ((C + 0.055) / 1.055) ** 2.4)
	}
	return Total
}

; WCAG 2.2 contrast ratio of two 0xRRGGBB colours, 1 to 21.
PixelProbe_Contrast(A, B) {
	La := PixelProbe_Luminance(A), Lb := PixelProbe_Luminance(B)
	return (Max(La, Lb) + 0.05) / (Min(La, Lb) + 0.05)
}

; 0xRRGGBB of a "RRGGBB" or "#RRGGBB" string.
PixelProbe_Hex(Hex) {
	Hex := LTrim(Hex, "#")
	if !RegExMatch(Hex, "^[0-9A-Fa-f]{6}$")
		throw ValueError("Not a RRGGBB colour: « " . Hex . " ».")
	return Integer("0x" . Hex)
}

; Whether two colours differ enough for one to be ink on the other.
PixelProbe_IsInk(Rgb, Background) {
	global PIXEL_PROBE_INK_DELTA
	loop 3 {
		Shift := (A_Index - 1) * 8
		if Abs(((Rgb >> Shift) & 0xFF) - ((Background >> Shift) & 0xFF)) > PIXEL_PROBE_INK_DELTA
			return true
	}
	return false
}

; The most frequent colour of a rectangle: a fill under a few strokes of ink.
PixelProbe_Dominant(Shot, X, Y, W, H) {
	Counts := Map()
	Best := -1, BestCount := 0
	loop H {
		Row := Y + A_Index - 1
		loop W {
			Rgb := Shot.Get(X + A_Index - 1, Row)
			Seen := Counts.Get(Rgb, 0) + 1
			Counts[Rgb] := Seen
			if (Seen > BestCount)
				Best := Rgb, BestCount := Seen
		}
	}
	return { Rgb: Best, Share: BestCount / (W * H) }
}





; ============================
; ============================
; ======= 3/ Ink shape =======
; ============================
; ============================

; The ink drawn on Background inside a rectangle.
; @param MinContrast {Number} A pixel also needs this contrast against
;   Background to count: a themed highlight's own edge is not ink.
; @returns {Object} { Count, Left, Top, Right, Bottom (inclusive, -1 when no
;   ink), Shapes (4-connected ink components), Rgb (the ink pixel of highest
;   contrast against Background), Contrast (its ratio), Mask (Map of "x,y"
;   relative to the bounding box) }.
PixelProbe_Ink(Shot, X, Y, W, H, Background, MinContrast := 1) {
	Ink := Map()
	Result := { Count: 0, Left: -1, Top: -1, Right: -1, Bottom: -1, Shapes: 0, Rgb: Background, Contrast: 1,
		Mask: Map() }
	loop H {
		Py := Y + A_Index - 1
		loop W {
			Px := X + A_Index - 1
			Rgb := Shot.Get(Px, Py)
			if !PixelProbe_IsInk(Rgb, Background)
				continue
			Ratio := PixelProbe_Contrast(Rgb, Background)
			if (Ratio < MinContrast)
				continue
			Ink[Px . "," . Py] := true
			Result.Count += 1
			Result.Left := Result.Left < 0 ? Px : Min(Result.Left, Px)
			Result.Top := Result.Top < 0 ? Py : Min(Result.Top, Py)
			Result.Right := Max(Result.Right, Px)
			Result.Bottom := Max(Result.Bottom, Py)
			if (Ratio > Result.Contrast)
				Result.Rgb := Rgb, Result.Contrast := Ratio
		}
	}
	; Components by flood fill over the ink map.
	Seen := Map()
	for Key in Ink {
		if Seen.Has(Key)
			continue
		Result.Shapes += 1
		Stack := [Key]
		Seen[Key] := true
		while Stack.Length {
			Parts := StrSplit(Stack.Pop(), ",")
			for Step in [[1, 0], [-1, 0], [0, 1], [0, -1]] {
				Next := (Parts[1] + Step[1]) . "," . (Parts[2] + Step[2])
				if Ink.Has(Next) && !Seen.Has(Next) {
					Seen[Next] := true
					Stack.Push(Next)
				}
			}
		}
	}
	for Key in Ink {
		Parts := StrSplit(Key, ",")
		Result.Mask[(Parts[1] - Result.Left) . "," . (Parts[2] - Result.Top)] := true
	}
	return Result
}

; How much two ink masks overlap once their bounding boxes are aligned:
; |A and B| / |A or B|, 1 for the same shape.
PixelProbe_MaskOverlap(A, B) {
	Both := 0
	for Key in A.Mask
		if B.Mask.Has(Key)
			Both += 1
	Either := A.Mask.Count + B.Mask.Count - Both
	return Either ? Both / Either : 1
}
