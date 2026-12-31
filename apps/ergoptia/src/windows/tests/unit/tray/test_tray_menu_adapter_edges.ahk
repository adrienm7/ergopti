; tests/unit/tray/test_tray_menu_adapter_edges.ahk

; ==============================================================================
; MODULE: Tray Menu Adapter Edges
; DESCRIPTION:
; What tray/adapters/menu.ahk does at the edges of its rows: the dispatcher is
; reset before a new menu, rows named like any text publish, a row is grayed only
; when asked, one-letter captions and grayed separators read as they are, and
; each refused rebinding names its reason.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ setMenu =======
; ==========================
; ==========================

_TME_SetMenuResetsTheDispatcher() {
	Resets := []
	_MWT_Override(MenuDispatcher_Reset, (Fn, Args*) => Resets.Push(1), () => TrayMenuSetMenu([]))
	AssertEqual(1, Resets.Length, "stale dispatcher ids are dropped before the tray is rebuilt")
}
Test("tray menu adapter edges: a new tray menu resets the dispatcher first",
	(*) => _TMA_WithTray(_TME_SetMenuResetsTheDispatcher))

_TME_RowsPublishWhateverTheirText() {
	Fn := (*) => 0
	Lines := _MWT_Logged(() => TrayMenuSetMenu([Map("title", "", "fn", Fn), Map("title", "mutated", "fn", Fn),
		Map("title", "enabled", "fn", Fn, "disabled", false)]))
	AssertEqual(2, TrayMenuItemCount(A_TrayMenu), "an untitled row is skipped, any other text is a row")
	AssertEqual("mutated", TrayMenuItemCaption(A_TrayMenu, 0))
	AssertEqual(0, _MWT_Count(Lines, "could not be published"), "an untitled row is skipped silently")
	AssertEqual(0, _TMA_State(1) & 0x3, "a row whose disabled flag is false stays enabled")
}
Test("tray menu adapter edges: a row is published by its text and grayed only when asked",
	(*) => _TMA_WithTray(_TME_RowsPublishWhateverTheirText))





; ======================================
; ======================================
; ======= 2/ Captions and states =======
; ======================================
; ======================================

_TME_OneLetterCaptionIsRead() {
	M := Menu()
	M.Add("X", (*) => 0)
	AssertEqual("X", TrayMenuHandleItemCaption(M.Handle, 0), "a one-letter caption is a caption")
}
Test("tray menu adapter edges: a one-letter caption is read", _TME_OneLetterCaptionIsRead)

_TME_GrayedRowsKeepTheirKind() {
	static MF_BYPOSITION := 0x400, MF_GRAYED := 0x1
	M := Menu()
	M.Add("row", (*) => 0)
	M.Add()
	for Position in [0, 1]
		DllCall("EnableMenuItem", "ptr", M.Handle, "uint", Position, "uint", MF_BYPOSITION | MF_GRAYED)
	AssertEqual(MF_GRAYED, TrayMenuHandleItemState(M.Handle, 0) & MF_GRAYED, "control: the row is grayed")
	AssertFalse(TrayMenuIsSeparatorAt(M, 0), "a grayed row is no separator")
	AssertTrue(TrayMenuIsSeparatorAt(M, 1), "a grayed separator is still one")
}
Test("tray menu adapter edges: grayed rows and separators keep their kind", _TME_GrayedRowsKeepTheirKind)





; ============================
; ============================
; ======= 3/ Rebinding =======
; ============================
; ============================

_TME_RebindRefusalsNameTheirReason() {
	M := Menu(), Sub := Menu()
	M.Add("row", (*) => 0)
	Requirement := "Rebinding a submenu requires a native menu, a caption and a submenu"
	for Call in [() => TrayMenuRebindSubmenu("menu", "row", Sub), () => TrayMenuRebindSubmenu(M, "row", "submenu"),
			() => TrayMenuRebindSubmenu(M, 5, Sub), () => TrayMenuRebindSubmenu(M, "", Sub)] {
		Err := _MWT_Thrown(Call)
		AssertTrue(Err is ValueError, "refusal " . A_Index)
		AssertEqual(Requirement, Err.Message)
	}
	Err := _MWT_Thrown(() => TrayMenuRebindSubmenu(M, "ghost", Sub))
	AssertTrue(Err is ValueError)
	AssertEqual("No existing row named 'ghost' to rebind", Err.Message)
	M.Add("mutated", (*) => 0)
	TrayMenuRebindSubmenu(M, "mutated", Sub)
	AssertEqual(Sub.Handle, TrayMenuSubmenuHandle(M.Handle, 1), "any non-empty caption can be rebound")
}
Test("tray menu adapter edges: each refused rebinding names its reason", _TME_RebindRefusalsNameTheirReason)

; A caption Windows shows but AutoHotkey does not know as a row name: Add would
; append a second row instead of rebinding the first.
_TME_AppendingRebindIsRefused() {
	static MF_BYPOSITION := 0x400, MF_STRING := 0x0
	M := Menu(), Sub := Menu()
	M.Add("first", (*) => 0)
	Id := TrayMenuHandleItemId(M.Handle, 0)
	AssertTrue(DllCall("ModifyMenuW", "ptr", M.Handle, "uint", 0, "uint", MF_BYPOSITION | MF_STRING,
		"uptr", Id, "str", "renamed", "int"), "setup: Windows shows another caption")
	Err := _MWT_Thrown(() => TrayMenuRebindSubmenu(M, "renamed", Sub))
	AssertTrue(Err is Error)
	AssertEqual("Rebinding the submenu of 'renamed' appended a row", Err.Message)
}
Test("tray menu adapter edges: a rebinding that appends a row is refused", _TME_AppendingRebindIsRefused)





; =================================
; =================================
; ======= 4/ Refusals named =======
; =================================
; =================================

_TME_RefusalsNameTheirReason() {
	M := Menu()
	M.Add("row", (*) => 0)
	Err := _MWT_Thrown(() => TrayMenuItemCaption(M, 3))
	AssertEqual("Native menu caption requires an existing row position", Err.Message)
	Err := _MWT_Thrown(() => TrayMenuFrameNative("count"))
	AssertTrue(Err is ValueError, "an owned operation without its handle")
	AssertEqual("Owned native menu operation requires its captured handle", Err.Message)
	AssertEqual(-1, TrayMenuFrameNative("count", false, 1), "any positive handle is asked of Windows")
	Err := _MWT_Thrown(() => TrayMenuFrameNative("bogus", M, M.Handle))
	AssertTrue(Err is ValueError)
	AssertEqual("Unknown owned native menu operation", Err.Message)
	Err := _MWT_Thrown(() => _InstallSafeBootstrapTray("", M))
	AssertEqual("tray bootstrap label must be a non-empty string", Err.Message)
}
Test("tray menu adapter edges: each refusal names its reason", _TME_RefusalsNameTheirReason)

_TME_PortMapNamesTheContract() {
	global ADAPTER_TRAY_MENU
	AssertEqual(4, ADAPTER_TRAY_MENU.Count)
	for Name, Fn in Map("setIcon", TrayMenuSetIcon, "setMenu", TrayMenuSetMenu, "setTooltip", TrayMenuSetTooltip,
			"destroy", TrayMenuDestroy)
		AssertTrue(ADAPTER_TRAY_MENU.Has(Name) && ADAPTER_TRAY_MENU[Name] == Fn, Name . " is the port's own")
	Saved := A_IconTip
	try {
		AssertTrue(ADAPTER_TRAY_MENU["setTooltip"].Call("through the port"))
		AssertEqual("through the port", TrayMenuGetTooltip())
	} finally A_IconTip := Saved
}
Test("tray menu adapter edges: the port map names the four TrayMenu operations", _TME_PortMapNamesTheContract)

_MWT_CaptionChanged() {
	M := _MWT_Probe(), Reads := [], Said := 0
	Change(Args) {
		if !_MSC_Is(Args, Text)
			return 0
		Reads.Push(1)
		return Reads.Length == 2 ? { Value: 1 } : 0
	}
	Text := _MSC_Target("user32", "GetMenuStringW")
	_MSC_Recorded(DllCall, () => Said := _MWT_Thrown(() => TrayMenuItemCaption(M, 0)), Change)
	AssertEqual("Native menu caption changed while reading", Said.Message, "half a caption is not handed out")
	AssertEqual("first", TrayMenuItemCaption(M, 0), "control")
}
Test("tray menu adapter: a caption that changes while it is read is refused (menu-frame)", _MWT_CaptionChanged)
