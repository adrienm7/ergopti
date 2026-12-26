; tests/unit/core/ui/tooltip/test_gdi_receipt_settlement.ahk

; ==============================================================================
; MODULE: Tooltip GDI Receipt Settlement Tests
; DESCRIPTION:
; A GDI handle Windows refuses to free stays in its receipt until a retry. These
; tests refuse one step at a time in the three owners (border, region, text
; measure), and check what each still holds, what it calls next, and the real
; native calls on handles of their own.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ A recording native =======
; =====================================
; =====================================

; Records every call as "name:arguments". Refuse maps a method name to the value
; it answers instead, or to an Error it throws.
class _TGOR_Native {
	static Defaults := Map("SelectObject", 900, "CreateRegion", 1201, "CreateFont", 301, "GetScreenDC", 201,
		"GetVerticalDpi", 96)

	__New(Refuse := Map()) {
		this.Refuse := Refuse
		this.Calls := []
	}

	__Call(Name, Args) {
		Texts := []
		for Arg in Args
			Texts.Push(IsObject(Arg) ? Type(Arg) : Arg)
		this.Calls.Push(Name . ":" . _TTK_Join(Texts, "/"))
		Answer := this.Refuse.Has(Name) ? this.Refuse[Name] : _TGOR_Native.Defaults.Get(Name, true)
		if Answer is Error
			throw Answer
		return Answer
	}

	Log() {
		return _TTK_Join(this.Calls, " ")
	}
}

_TGOR_SelectionAnswers() {
	AssertFalse(_TooltipGdiSelectSucceeded(0), "NULL is a refusal")
	AssertFalse(_TooltipGdiSelectSucceeded(-1), "HGDI_ERROR is a refusal")
	AssertTrue(_TooltipGdiSelectSucceeded(1))
}
Test("tooltip GDI receipts: NULL and HGDI_ERROR refuse a selection", _TGOR_SelectionAnswers)





; =========================
; =========================
; ======= 2/ Border =======
; =========================
; =========================

_TGOR_BorderState(Receipt) {
	return _TTK_Join([Receipt["bitmap_selected"], Receipt["bitmap"], Receipt["memory_dc"], Receipt["screen_dc"]])
}

_TGOR_BorderStopsAtTheRefusedStep() {
	New := _TooltipBorderNewGdiReceipt()
	AssertEqual("0,0,0,0", _TGOR_BorderState(New), "a new receipt owns nothing")
	AssertEqual(0, New["old_bitmap"])
	Cases := [
		[Map("SelectObject", 0), "1,12,13,11", "SelectObject:13/14"],
		[Map("SelectObject", -1), "1,12,13,11", "SelectObject:13/14"],
		[Map("DeleteObject", false), "0,12,13,11", "SelectObject:13/14 DeleteObject:12"],
		[Map("DeleteDC", false), "0,0,13,11", "SelectObject:13/14 DeleteObject:12 DeleteDC:13"],
		[Map("ReleaseScreenDC", false), "0,0,0,11",
			"SelectObject:13/14 DeleteObject:12 DeleteDC:13 ReleaseScreenDC:11"],
		[Map("DeleteDC", Error("injected")), "0,0,13,11", "SelectObject:13/14 DeleteObject:12 DeleteDC:13"]]
	for Row in Cases {
		Native := _TGOR_Native(Row[1])
		Receipt := Map("screen_dc", 11, "bitmap", 12, "memory_dc", 13, "old_bitmap", 14, "bitmap_selected", true)
		AssertTrue(_TooltipBorderGdiRelease(Receipt, Native) == false, "a refused step is not a release")
		AssertEqual(Row[2], _TGOR_BorderState(Receipt), "the refused handle and those below it stay owned")
		AssertEqual(Row[3], Native.Log(), "nothing is called past the refusal")
	}
	Native := _TGOR_Native()
	AssertTrue(_TooltipBorderGdiRelease(0, Native) == true, "no receipt, nothing owed")
	AssertTrue(_TooltipBorderGdiRelease(Map(), Native) == true)
	AssertEqual("", Native.Log())
}
Test("tooltip GDI receipts: the border keeps what a refused step still owns", _TGOR_BorderStopsAtTheRefusedStep)

_TGOR_BorderBuildIsAdmittedAgainAfterItsEnd() {
	AssertTrue(_TooltipBorderGdiTryBegin() == true)
	AssertTrue(_TooltipBorderGdiTryBegin() == false)
	_TooltipBorderGdiEnd()
	AssertTrue(_TooltipBorderGdiTryBegin() == true, "the end admits the next build")
	AssertFalse(A_IsCritical, "neither call leaves the thread critical")
}
Test("tooltip GDI receipts: a finished border build admits the next one", () => _TTK_WithGlobals(
	Map("_TooltipBorderGdiBusy", false), _TGOR_BorderBuildIsAdmittedAgainAfterItsEnd))

_TGOR_RealBorderHandles() {
	Native := _TooltipBorderGdiNative
	Screen := DllCall("User32\GetDC", "Ptr", 0, "Ptr")
	Memory := DllCall("Gdi32\CreateCompatibleDC", "Ptr", Screen, "Ptr")
	Bitmap := DllCall("Gdi32\CreateCompatibleBitmap", "Ptr", Screen, "Int", 4, "Int", 4, "Ptr")
	Old := Native.SelectObject(Memory, Bitmap)
	AssertTrue(_TooltipGdiSelectSucceeded(Old))
	AssertEqual(Bitmap, DllCall("Gdi32\GetCurrentObject", "Ptr", Memory, "UInt", 7, "Ptr"), "the bitmap is selected")
	AssertEqual(Bitmap, Native.SelectObject(Memory, Old), "the previous selection is answered")
	AssertTrue(Native.DeleteObject(Bitmap) == true)
	; Asked to describe itself into a buffer: its type, and the size of its description,
	; are read by Windows in the handle alone, which answers for a deleted bitmap too.
	Description := Buffer(A_PtrSize == 8 ? 32 : 24, 0)
	AssertEqual(0, DllCall("Gdi32\GetObjectW", "Ptr", Bitmap, "Int", Description.Size, "Ptr", Description, "Int"),
		"the bitmap is gone")
	AssertTrue(Native.DeleteDC(Memory) == true)
	AssertEqual(0, DllCall("Gdi32\GetCurrentObject", "Ptr", Memory, "UInt", 7, "Ptr"), "the memory DC is gone")
	AssertTrue(Native.ReleaseScreenDC(Screen) == true)
	AssertTrue(Native.DeleteObject(0) == false, "a refusal is false")
	AssertTrue(Native.DeleteDC(0) == false)
	AssertTrue(Native.ReleaseScreenDC(0) == false)
}
Test("tooltip GDI receipts: the border's native calls free real handles", _TGOR_RealBorderHandles)





; =========================
; =========================
; ======= 3/ Region =======
; =========================
; =========================

_TGOR_RegionStaysOwnedUntilDeleted() {
	global _TooltipRegionCleanupDebt
	Refusing := _TGOR_Native(Map("DeleteRegion", false))
	Throwing := _TGOR_Native(Map("DeleteRegion", Error("injected")))
	Healthy := _TGOR_Native()
	Receipt := Map("region", 7)
	AssertTrue(_TooltipRegionRelease(Receipt, Refusing) == false)
	AssertTrue(_TooltipRegionRelease(Receipt, Throwing) == false)
	AssertEqual(7, Receipt["region"], "a refused region stays owned")
	AssertEqual(0, _TooltipRegionCleanupDebt.Length, "a release alone records no debt")
	AssertTrue(_TooltipRegionSettle(Receipt, Refusing) == false)
	AssertEqual(1, _TooltipRegionCleanupDebt.Length)
	Assert(_TooltipRegionCleanupDebt[1] == Receipt, "the debt is the exact receipt")

	; Only 8 can be freed: the other one waits.
	Picky := _TGOR_Native()
	Picky.DefineProp("DeleteRegion", { Call: (This, Region) => Region == 8 })
	_TooltipRegionCleanupDebt.Push(Map("region", 8))
	AssertTrue(_TooltipRegionDrainDebt(Picky) == false)
	AssertEqual(1, _TooltipRegionCleanupDebt.Length)
	AssertEqual(7, _TooltipRegionCleanupDebt[1]["region"])
	AssertTrue(_TooltipRegionDrainDebt(Healthy) == true)
	AssertEqual(0, _TooltipRegionCleanupDebt.Length)
	AssertEqual("DeleteRegion:7", Healthy.Log())
	AssertEqual(0, Receipt["region"])

	AssertTrue(_TooltipRegionSettle(Receipt, Refusing) == true, "nothing owned, nothing to refuse")
	AssertTrue(_TooltipRegionRelease(0, Refusing) == true)
	AssertTrue(_TooltipRegionRelease(Map(), Refusing) == true)
	AssertEqual(0, _TooltipRegionCleanupDebt.Length)
}
Test("tooltip GDI receipts: a region is owned until Windows deletes it", () => _TTK_WithGlobals(
	Map("_TooltipRegionCleanupDebt", []), _TGOR_RegionStaysOwnedUntilDeleted))

_TGOR_RegionApplyChecksItsInput() {
	for Row in [[0, 80, 40], [77, 0, 40], [77, 80, 0], [77, -1, 40], [77, 80, -1], [77, "wide", 40], [77, 80, "tall"]] {
		Native := _TGOR_Native()
		AssertTrue(_TooltipApplyOwnedRegion(Row[1], Row[2], Row[3], 14, Native) == false, _TTK_Join(Row))
		AssertEqual("", Native.Log(), "no region is created for " . _TTK_Join(Row))
	}
	Native := _TGOR_Native()
	AssertTrue(_TooltipApplyOwnedRegion(77, 1, 1, 1, Native) == true, "one pixel is a size")
	Native := _TGOR_Native(Map("CreateRegion", 0))
	AssertTrue(_TooltipApplyOwnedRegion(77, 80, 40, 14, Native) == false)
	AssertEqual("CreateRegion:80/40/14", Native.Log(), "a region that was not created is neither set nor deleted")
	Native := _TGOR_Native(Map("SetWindowRegion", false))
	AssertTrue(_TooltipApplyOwnedRegion(77, 80, 40, 14, Native) == false)
	AssertEqual("CreateRegion:80/40/14 SetWindowRegion:77/1201 DeleteRegion:1201", Native.Log(),
		"a region the window refused is still ours to delete")
}
Test("tooltip GDI receipts: a window region needs a window and an area", () => _TTK_WithGlobals(
	Map("_TooltipRegionCleanupDebt", []), _TGOR_RegionApplyChecksItsInput))

_TGOR_RingFailsClosed() {
	global _TooltipRegionCleanupDebt
	Geometry := { W: 80, H: 40, Diam: 14 }
	Native := _TGOR_Native()
	AssertTrue(_TooltipRasterizeBorderRing(55, Geometry, Native) == true)
	AssertEqual("CreateRegion:80/40/14 FrameRegion:55/1201 DeleteRegion:1201", Native.Log())
	Native := _TGOR_Native(Map("CreateRegion", 0))
	AssertThrows(() => _TooltipRasterizeBorderRing(55, Geometry, Native), "no region, no ring")
	AssertEqual("CreateRegion:80/40/14", Native.Log())
	AssertThrows(() => _TooltipRasterizeBorderRing(55, Geometry, _TGOR_Native(Map("FrameRegion", false))),
		"a frame Windows refused")
	AssertEqual(0, _TooltipRegionCleanupDebt.Length)
	Native := _TGOR_Native(Map("DeleteRegion", false))
	AssertThrows(() => _TooltipRasterizeBorderRing(55, Geometry, Native), "a region that could not be deleted")
	AssertEqual(1, _TooltipRegionCleanupDebt.Length)
	Native := _TGOR_Native(Map("DeleteRegion", false))
	AssertThrows(() => _TooltipRasterizeBorderRing(55, Geometry, Native), "the debt is not cleared")
	AssertEqual("DeleteRegion:1201", Native.Log(), "a pending debt creates no other region")
}
Test("tooltip GDI receipts: the border ring fails closed", () => _TTK_WithGlobals(
	Map("_TooltipRegionCleanupDebt", []), _TGOR_RingFailsClosed))

_TGOR_RealRegionCoversTheWindow() {
	Native := _TooltipRegionNative
	Region := Native.CreateRegion(40, 20, 6)
	try {
		Box := Buffer(16, 0)
		DllCall("Gdi32\GetRgnBox", "Ptr", Region, "Ptr", Box, "Int")
		AssertEqual("0,0,40,20", _TTK_Join([NumGet(Box, 0, "Int"), NumGet(Box, 4, "Int"),
			NumGet(Box, 8, "Int"), NumGet(Box, 12, "Int")]), "the region reaches the last row and column")
		Holds := (X, Y) => DllCall("Gdi32\PtInRegion", "Ptr", Region, "Int", X, "Int", Y, "Int")
		AssertEqual("0,1,1", _TTK_Join([Holds(0, 0), Holds(20, 0), Holds(39, 10)]), "the corners are cut, the sides are not")
		AssertTrue(Native.SetWindowRegion(0, Region) == false, "no window takes it")
		Brush := Native.MaskBrush
		Native.MaskBrush := 99
		try AssertTrue(Native.FrameRegion(0, Region) == false, "without a brush nothing is framed")
		finally Native.MaskBrush := Brush
	} finally Deleted := Native.DeleteRegion(Region)
	AssertTrue(Deleted == true)
	AssertTrue(Native.DeleteRegion(0) == false)
}
Test("tooltip GDI receipts: a real region covers the whole window but its corners", _TGOR_RealRegionCoversTheWindow)





; ===============================
; ===============================
; ======= 4/ Text measure =======
; ===============================
; ===============================

_TGOR_MeasureState(Receipt) {
	return _TTK_Join([Receipt["font_selected"], Receipt["screen_dc"], Receipt["uncached_font"]])
}

_TGOR_MeasureReleasesWhatItCan() {
	New := _TooltipMeasureNewGdiReceipt()
	AssertEqual("0,0,0", _TGOR_MeasureState(New), "a new receipt owns nothing")
	AssertEqual(0, New["old_font"])
	Cases := [
		[Map(), true, "0,0,0", "SelectObject:21/24 ReleaseScreenDC:21 DeleteObject:23"],
		[Map("SelectObject", 0), true, "0,0,0", "SelectObject:21/24 ReleaseScreenDC:21 DeleteObject:23"],
		[Map("ReleaseScreenDC", false), false, "0,21,0", "SelectObject:21/24 ReleaseScreenDC:21 DeleteObject:23"],
		[Map("DeleteObject", false), false, "0,0,23", "SelectObject:21/24 ReleaseScreenDC:21 DeleteObject:23"],
		[Map("SelectObject", 0, "ReleaseScreenDC", false), false, "1,21,23", "SelectObject:21/24 ReleaseScreenDC:21"],
		[Map("ReleaseScreenDC", Error("injected")), false, "0,21,23", "SelectObject:21/24 ReleaseScreenDC:21"]]
	for Index, Row in Cases {
		Native := _TGOR_Native(Row[1])
		Receipt := Map("screen_dc", 21, "old_font", 24, "font_selected", true, "uncached_font", 23)
		AssertTrue(_TooltipMeasureGdiRelease(Receipt, Native) == Row[2], "case " . Index)
		AssertEqual(Row[3], _TGOR_MeasureState(Receipt), "case " . Index . ": what stays owned")
		AssertEqual(Row[4], Native.Log(), "case " . Index . ": the calls")
	}
	Native := _TGOR_Native()
	AssertTrue(_TooltipMeasureGdiRelease(0, Native) == true)
	AssertTrue(_TooltipMeasureGdiRelease(Map(), Native) == true)
	AssertEqual("", Native.Log(), "an empty receipt calls nothing")
	; An unreleased selection alone is still a debt.
	Refusing := _TGOR_Native(Map("SelectObject", 0))
	AssertTrue(_TooltipMeasureGdiRelease(Map("screen_dc", 0, "old_font", 24, "font_selected", true,
		"uncached_font", 0), Refusing) == false)
}
Test("tooltip GDI receipts: a measure frees every handle it can", _TGOR_MeasureReleasesWhatItCan)

_TGOR_MeasureDebtIsDrainedOneByOne() {
	global _TooltipMeasureGdiCleanupDebt
	Refusing := _TGOR_Native(Map("ReleaseScreenDC", false))
	Receipt := Map("screen_dc", 21, "old_font", 0, "font_selected", false, "uncached_font", 0)
	AssertTrue(_TooltipMeasureSettleGdiReceipt(Receipt, _TGOR_Native()) == true)
	AssertEqual(0, _TooltipMeasureGdiCleanupDebt.Length)
	Receipt["screen_dc"] := 21
	AssertTrue(_TooltipMeasureSettleGdiReceipt(Receipt, Refusing) == false)
	AssertTrue(_TooltipMeasureSettleGdiReceipt(0, Refusing) == true)
	AssertEqual(1, _TooltipMeasureGdiCleanupDebt.Length)
	Assert(_TooltipMeasureGdiCleanupDebt[1] == Receipt)
	Picky := _TGOR_Native()
	Picky.DefineProp("ReleaseScreenDC", { Call: (This, Dc) => Dc == 22 })
	_TooltipMeasureGdiCleanupDebt.Push(Map("screen_dc", 22, "font_selected", false, "uncached_font", 0))
	AssertTrue(_TooltipMeasureDrainGdiDebt(Picky) == false)
	AssertEqual(1, _TooltipMeasureGdiCleanupDebt.Length)
	AssertEqual(21, _TooltipMeasureGdiCleanupDebt[1]["screen_dc"])
	AssertTrue(_TooltipMeasureDrainGdiDebt(_TGOR_Native()) == true)
	AssertEqual(0, _TooltipMeasureGdiCleanupDebt.Length)
}
Test("tooltip GDI receipts: a measure's debt keeps only what is still refused", () => _TTK_WithGlobals(
	Map("_TooltipMeasureGdiCleanupDebt", []), _TGOR_MeasureDebtIsDrainedOneByOne))

_TGOR_FontIsPublishedOnce() {
	Cache := Map()
	Native := _TGOR_Native()
	AssertEqual(301, _TooltipMeasureAcquireCachedFont(-16, "Family", Cache, Native, true))
	AssertEqual(301, _TooltipMeasureAcquireCachedFont(-16, "Family", Cache, Native, true))
	AssertEqual("CreateFont:-16/Family/1", Native.Log(), "a cached font is neither created again nor deleted")
	AssertEqual(1, Cache.Count)
	AssertFalse(A_IsCritical)
	Failing := _TGOR_Native(Map("CreateFont", 0))
	AssertEqual(0, _TooltipMeasureAcquireCachedFont(-12, "Family", Cache, Failing))
	AssertEqual(1, Cache.Count, "a font that was not created is not cached")
	AssertEqual("CreateFont:-12/Family/0", Failing.Log())
	AssertThrows(() => _TooltipMeasureAcquireCachedFont(-12, "Family", 0, Native), "a cache is required")
}
Test("tooltip GDI receipts: a measuring font is published once", () => _TTK_WithGlobals(
	Map("_TooltipMeasureGdiCleanupDebt", []), _TGOR_FontIsPublishedOnce))

_TGOR_RealMeasureHandles() {
	Native := _TooltipMeasureGdiNative
	Dc := Native.GetScreenDC()
	Font := Native.CreateFont(-20, "Segoe UI")
	Old := 0
	try {
		AssertEqual(A_ScreenDPI, Native.GetVerticalDpi(Dc))
		Old := Native.SelectObject(Dc, Font)
		Short := Buffer(8, 0), Long := Buffer(8, 0)
		AssertTrue(Native.MeasureText(Dc, "abc", Short) == true)
		AssertTrue(Native.MeasureText(Dc, "abcabc&abc`nabc", Long) == true)
		Assert(NumGet(Short, 0, "Int") > 0 && NumGet(Short, 4, "Int") >= 20, "a line is at least its font's height")
		Assert(NumGet(Long, 0, "Int") > 3 * NumGet(Short, 0, "Int"), "a longer text is wider")
		AssertEqual(NumGet(Short, 4, "Int"), NumGet(Long, 4, "Int"), "a line feed starts no second line")
	} finally {
		if Old
			Native.SelectObject(Dc, Old)
		FontFreed := Native.DeleteObject(Font)
		DcFreed := Native.ReleaseScreenDC(Dc)
	}
	AssertTrue(FontFreed == true && DcFreed == true)
	AssertTrue(Native.DeleteObject(0) == false && Native.ReleaseScreenDC(0) == false)
}
Test("tooltip GDI receipts: a real measure is one line in the selected font", _TGOR_RealMeasureHandles)

_TGOR_UnmeasurableTextIsEstimated() {
	global _TooltipMeasureGdiCleanupDebt
	Size := (Native, Text := "abcdefghijklmnop", FontSize := 12) =>
		(S := _TooltipMeasureTextSize(Text, FontSize, Native, Map()), S.W . "x" . S.H)
	AssertEqual("144x20", Size(_TGOR_Native(Map("GetScreenDC", 0))), "nine units a character, eight over the font size")
	AssertEqual("80x20", Size(_TGOR_Native(Map("GetScreenDC", 0)), "abc"), "never narrower than 80")
	AssertEqual("144x20", Size(_TGOR_Native(Map("CreateFont", 0))))
	Refused := _TGOR_Native(Map("SelectObject", 0))
	AssertEqual("144x20", Size(Refused))
	AssertEqual("GetScreenDC: GetVerticalDpi:201 CreateFont:-16/" . _TOOLTIP_FONT_NAME . "/0 SelectObject:201/301"
		. " ReleaseScreenDC:201", Refused.Log(), "a font that was not selected is not restored")
	AssertEqual("144x20", Size(_TGOR_Native(Map("MeasureText", false))))
	for Pair in [[0, 9], [9, 0]] {
		Native := _TGOR_Native()
		Native.DefineProp("MeasureText", { Call: _TGOR_FixedSize.Bind(Pair[1], Pair[2]) })
		AssertEqual("144x20", Size(Native), "an empty extent is no measure")
	}
	AssertEqual(0, _TooltipMeasureGdiCleanupDebt.Length)
}

_TGOR_FixedSize(W, H, This, Dc, Text, Size) {
	NumPut("Int", W, "Int", H, Size)
	return true
}
Test("tooltip GDI receipts: text that cannot be measured is estimated", () => _TTK_WithGlobals(
	Map("_TooltipMeasureGdiCleanupDebt", []), _TGOR_UnmeasurableTextIsEstimated))

_TGOR_MeasureIsConvertedFromDevicePixels() {
	Size := (Dpi, W, H) => (Native := _TGOR_Native(Map("GetVerticalDpi", Dpi)),
		Native.DefineProp("MeasureText", { Call: _TGOR_FixedSize.Bind(W, H) }),
		S := _TooltipMeasureTextSize("text", 11, Native, Map()),
		S.W . "x" . S.H . " " . StrSplit(Native.Calls[3], "/")[1])
	AssertEqual("81x17 CreateFont:-18", Size(120, 101, 21), "rounded up, so no glyph is cut")
	AssertEqual("101x21 CreateFont:-15", Size(96, 101, 21))
	AssertEqual("101x21 CreateFont:-15", Size(0, 101, 21), "an unknown DPI is 96")
	AssertEqual("1x1 CreateFont:-15", Size(96, 1, 1), "one pixel is a measure")
}
Test("tooltip GDI receipts: device pixels become layout units", () => _TTK_WithGlobals(
	Map("_TooltipMeasureGdiCleanupDebt", []), _TGOR_MeasureIsConvertedFromDevicePixels))
