; tests/unit/tray/test_tray_menu_adapter.ahk

; ==============================================================================
; MODULE: Tray Menu Adapter Tests
; DESCRIPTION:
; Drives tray/adapters/menu.ahk against the real tray and real native menus:
; which rows setMenu publishes and how, what setIcon and destroy leave behind,
; and the captured-handle reads with their failure sentinels.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ The tray port ========
; =================================
; =================================

; Runs Body over the real tray with an isolated dispatcher ledger, then empties it.
_TMA_WithTray(Body) {
	Saved := A_IconTip
	try Body()
	finally {
		A_TrayMenu.Delete()
		try MenuDispatcher_Reset()
		A_IconTip := Saved
	}
}

_TMA_State(Position) {
	return TrayMenuHandleItemState(A_TrayMenu.Handle, Position)
}

_TMA_SetMenuPublishesRows() {
	A_TrayMenu.Delete()
	A_TrayMenu.Add("stale", (*) => 0)
	Fn := (*) => 0
	TrayMenuSetMenu([
		Map("title", "plain", "fn", Fn),
		Map("separator", true, "title", "never a row", "fn", Fn),
		Map("title", "ticked", "fn", Fn, "checked", true),
		"not a map",
		Map("title", "", "fn", Fn),
		Map("fn", Fn),
		Map("title", "no action"),
		Map("title", "greyed", "fn", Fn, "disabled", true, "checked", false, "separator", false)
	])
	AssertEqual(4, TrayMenuItemCount(A_TrayMenu), "the stale row is replaced, unusable entries skipped")
	AssertEqual("plain", TrayMenuItemCaption(A_TrayMenu, 0))
	AssertTrue(TrayMenuIsSeparatorAt(A_TrayMenu, 1))
	AssertEqual("ticked", TrayMenuItemCaption(A_TrayMenu, 2))
	AssertEqual("greyed", TrayMenuItemCaption(A_TrayMenu, 3))
	AssertEqual(0, _TMA_State(0) & 0xB, "a plain row is enabled and unchecked")
	AssertEqual(0x8, _TMA_State(2) & 0xB, "a checked row is ticked and enabled")
	AssertTrue((_TMA_State(3) & 0x3) != 0, "a disabled row is greyed")
	AssertEqual(0, _TMA_State(3) & 0x8)
}
Test("tray menu adapter: setMenu publishes rows, separators, ticks and greyed rows",
	(*) => _TMA_WithTray(_TMA_SetMenuPublishesRows))

_TMA_RefusedRowDoesNotStopTheNext() {
	A_TrayMenu.Delete()
	TrayMenuSetMenu([
		Map("title", ["not a caption"], "fn", (*) => 0, "checked", true),
		Map("title", "after", "fn", (*) => 0)
	])
	AssertEqual(1, TrayMenuItemCount(A_TrayMenu))
	AssertEqual("after", TrayMenuItemCaption(A_TrayMenu, 0))
}
Test("tray menu adapter: a refused row does not stop the following ones",
	(*) => _TMA_WithTray(_TMA_RefusedRowDoesNotStopTheNext))

_TMA_NonArrayClears() {
	A_TrayMenu.Add("stale", (*) => 0)
	TrayMenuSetMenu("nothing")
	AssertEqual(0, TrayMenuItemCount(A_TrayMenu))
}
Test("tray menu adapter: setMenu without a row list empties the tray",
	(*) => _TMA_WithTray(_TMA_NonArrayClears))

_TMA_DestroyEmptiesRowsAndTip() {
	A_TrayMenu.Add("row", (*) => 0)
	AssertTrue(TrayMenuSetTooltip("owned tip"))
	AssertEqual("owned tip", TrayMenuGetTooltip())
	TrayMenuDestroy()
	AssertEqual(0, TrayMenuItemCount(A_TrayMenu))
	AssertEqual("", TrayMenuGetTooltip())
}
Test("tray menu adapter: destroy removes the rows and the tooltip",
	(*) => _TMA_WithTray(_TMA_DestroyEmptiesRowsAndTip))

_TMA_SetIconTitle() {
	Logo := RepoPaths.Abs("site_img", A_LineFile) . "\logo\logo_simple.ico"
	A_IconTip := "before"
	AssertTrue(TrayMenuSetIcon(Map("image", Logo)))
	AssertEqual("before", A_IconTip, "no title leaves the tooltip")
	AssertTrue(TrayMenuSetIcon(Map("image", Logo, "title", "")))
	AssertEqual("before", A_IconTip, "an empty title leaves the tooltip")
	AssertTrue(TrayMenuSetIcon(Map("image", Logo, "title", "after")))
	AssertEqual("after", A_IconTip)
	TraySetIcon()
}
Test("tray menu adapter: setIcon sets the tooltip only from a given title",
	(*) => _TMA_WithTray(_TMA_SetIconTitle))

_TMA_SetIconRefusesUnusable() {
	Broken := A_Temp . "\tma_broken_" . A_TickCount . ".ico"
	FileAppend("not an icon", Broken)
	try {
		A_IconTip := "before"
		AssertFalse(TrayMenuSetIcon(Map("image", Broken, "title", "after")), "an unreadable image is refused")
		AssertEqual("before", A_IconTip, "a refused icon sets no title")
		for Opts in [Map("image", ""), Map("image", 3), Map(), 0]
			AssertFalse(TrayMenuSetIcon(Opts))
	} finally FileDelete(Broken)
}
Test("tray menu adapter: setIcon refuses an unreadable image without renaming the icon",
	(*) => _TMA_WithTray(_TMA_SetIconRefusesUnusable))





; ========================================
; ========================================
; ======= 2/ Captured-handle reads =======
; ========================================
; ========================================

_TMA_Probe() {
	Child := Menu()
	Child.Add("inside", (*) => 0)
	Parent := Menu()
	Parent.Add("first", (*) => 0)
	Parent.Add()
	Parent.Add("sub", Child)
	return { Parent: Parent, Child: Child }
}

_TMA_ReadsAndSentinels() {
	P := _TMA_Probe()
	H := P.Parent.Handle
	AssertEqual(3, TrayMenuHandleItemCount(H))
	AssertEqual(-1, TrayMenuHandleItemCount(0))
	AssertEqual(0xFFFFFFFF, TrayMenuHandleItemState(H, 9))
	AssertEqual("first", TrayMenuHandleItemText(H, 0))
	AssertEqual("", TrayMenuHandleItemText(H, 1))
	AssertEqual("", TrayMenuHandleItemText(H, 9))
	AssertEqual("first", TrayMenuHandleItemCaption(H, 0))
	AssertEqual("", TrayMenuHandleItemCaption(H, 1))
	AssertEqual("", TrayMenuHandleItemCaption(H, 9))
	AssertEqual(P.Child.Handle, TrayMenuSubmenuHandle(H, 2))
	AssertEqual(0, TrayMenuSubmenuHandle(H, 0))
	AssertEqual(0xFFFFFFFF, TrayMenuHandleItemId(H, 2), "a submenu row has no command id")
	Id := TrayMenuHandleItemId(H, 0)
	AssertTrue(Id != 0 && Id != 0xFFFFFFFF, "a command row has its id")
	AssertFalse(TrayMenuIsSeparatorAt(P.Parent, 9), "a missing row is no separator")
	AssertEqual(0, TrayMenuItemCount(TrayMenuNew()))
}
Test("tray menu adapter: captured-handle reads answer their row or their sentinel", _TMA_ReadsAndSentinels)

_TMA_AssertThrowsValue(Fn, Why) {
	Caught := 0
	try Fn()
	catch ValueError as Err
		Caught := Err
	AssertTrue(Caught is ValueError, Why)
}

_TMA_CaptionNeedsARow() {
	P := _TMA_Probe()
	_TMA_AssertThrowsValue(() => TrayMenuItemCaption(P.Parent, -1), "a negative position")
	_TMA_AssertThrowsValue(() => TrayMenuItemCaption(P.Parent, 3), "one past the last row")
	_TMA_AssertThrowsValue(() => TrayMenuItemCaption(P.Parent, "0"), "a textual position")
	_TMA_AssertThrowsValue(() => TrayMenuItemCaption(P.Parent.Handle, 0), "a handle is no menu")
}
Test("tray menu adapter: a caption is read only from an existing row", _TMA_CaptionNeedsARow)





; ======================================
; ======================================
; ======= 3/ Owned frame receipt =======
; ======================================
; ======================================

_TMA_CaptureReceipt() {
	P := _TMA_Probe()
	Receipt := TrayMenuFrameNative("capture", P.Parent)
	AssertTrue(Receipt is Array)
	H := P.Parent.Handle
	AssertEqual(H, Receipt[1])
	Rows := Receipt[2]
	AssertEqual(3, Rows.Length)
	AssertEqual("first", Rows[1][1])
	AssertEqual(TrayMenuHandleItemId(H, 0), Rows[1][2])
	AssertEqual(0, Rows[1][4])
	AssertEqual("", Rows[2][1])
	AssertEqual(0x800, Rows[2][3] & 0x800, "the separator's state is kept")
	AssertEqual(P.Child.Handle, Rows[3][4])
	AssertEqual(3, TrayMenuFrameNative("count", false, H))
	Ids := TrayMenuFrameNative("ids", P.Parent, H)
	AssertEqual(3, Ids.Length)
	AssertEqual(Rows[1][2], Ids[1])
	AssertEqual(0xFFFFFFFF, Ids[3])
	AssertTrue(TrayMenuFrameNative("release", P.Parent, H))
	AssertEqual(0, TrayMenuItemCount(P.Parent), "release deletes the owned rows")
}
Test("tray menu adapter: the frame receipt captures, counts, lists and releases one menu", _TMA_CaptureReceipt)

_TMA_FrameRefusals() {
	P := _TMA_Probe()
	H := P.Parent.Handle
	AssertFalse(TrayMenuFrameNative("capture", Map()), "no menu")
	Shadowed := _TMA_Probe()
	Shadowed.Parent.DefineProp("Handle", { Value: H })
	AssertFalse(TrayMenuFrameNative("capture", Shadowed.Parent), "a menu with its own handle property")
	for Handle in [0, -1, "1"]
		_TMA_AssertThrowsValue(TrayMenuFrameNative.Bind("count", false, Handle), "handle " . Handle)
	for Args in [["ids", P.Child, H], ["release", P.Child, H], ["release", Map(), H]] {
		Caught := 0
		try TrayMenuFrameNative(Args*)
		catch Error as Err
			Caught := Err
		AssertTrue(Caught is Error, Args[1] . " refuses a menu that does not own the handle")
	}
	AssertEqual(1, TrayMenuItemCount(P.Child), "a refused release deletes nothing")
	_TMA_AssertThrowsValue(() => TrayMenuFrameNative("other", P.Parent, H), "an unknown operation")
}
Test("tray menu adapter: the frame receipt refuses foreign menus, handles and operations", _TMA_FrameRefusals)

_TMA_TamperedIntrinsics() {
	P := _TMA_Probe()
	H := P.Parent.Handle
	AssertTrue(TrayMenuFrameNative("current"), "control")
	DllCall.DefineProp("tma_probe", { Value: 1 })
	try {
		AssertFalse(TrayMenuFrameNative("current"))
		AssertFalse(TrayMenuFrameNative("capture", P.Parent))
		Caught := 0
		try TrayMenuFrameNative("count", false, H)
		catch Error as Err
			Caught := Err
		AssertTrue(Caught is Error, "an owned operation fails loudly")
	} finally DllCall.DeleteProp("tma_probe")
	Original := Menu.Prototype.GetOwnPropDesc("Delete")
	Menu.Prototype.DefineProp("Delete", { Call: (*) => 0 })
	try AssertFalse(TrayMenuFrameNative("current"), "a replaced native method is not current")
	finally Menu.Prototype.DefineProp("Delete", Original)
	AssertTrue(TrayMenuFrameNative("current"), "the repaired class is current again")
}
Test("tray menu adapter: a tampered intrinsic is not current and owned operations refuse",
	_TMA_TamperedIntrinsics)
