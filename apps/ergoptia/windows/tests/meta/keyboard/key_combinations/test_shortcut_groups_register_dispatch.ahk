; tests/meta/keyboard/key_combinations/test_shortcut_groups_register_dispatch.ahk

; ==============================================================================
; MODULE: Keyboard-Shortcut Groups RegisterMenuItem Dispatch
; DESCRIPTION:
; Regression guard for HIGH-04: raw Menu.Add drops menu clicks.
;
; The keyboard-shortcut group submenus were built with raw GMenu.Add(Label,
; Callback) for the per-slot picker and the add-slot item. AHK 2.0's WM_COMMAND
; -> menu-callback dispatch silently drops roughly one click in three.
; menu/engine/dispatcher.ahk installs a parallel WM_COMMAND retry path, but ONLY
; for items registered via RegisterMenuItem(MenuObj, Label, Cb).
;
; Since these items used raw .Add, they were never in the retry path and ~30-50%
; of clicks on a slot picker or the add-slot entry silently did nothing.
;
; WHERE THE ROOT CAUSE LIVES NOW: those rows moved onto the manifest "list" type,
; so the wiring happens once, in _MR_RenderRows, for every list on every menu.
; That makes the guard stronger rather than weaker -- it now covers every current
; and future list section, not just the four keyboard groups -- and it moves with
; the code instead of pinning a function that no longer exists.
;
; The parent Menu.Add(Label, SubMenu) call stays raw: a submenu parent carries no
; callback, so it was never in the dispatch path and never dropped a click. That
; was the sanctioned exception before this moved, and it still is.
;
; SCOPE: the real list renderer over a fresh Menu, and the real slot provider.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================================
; ==================================================
; ======= 1/ The renderer wires every row ==========
; ==================================================
; ==================================================

; A clickable row, at the top level and inside a nested list, must land in the
; dispatcher's retry table under its native item ID; a submenu parent is added
; raw, with no callback.
_KSGRD_RowsUseRegisterMenuItem() {
	global _MenuDispatchCallbacks
	Outer := (*) => "outer"
	Inner := (*) => "inner"
	Target := Menu()
	Rows := [Map("label", "Outer row", "action", Outer),
		Map("label", "Group", "items", [Map("label", "Inner row", "action", Inner)])]
	Rendered := MenuRenderer_AppendRows(Target, "features", "keyboard_shortcut_groups_probe", Rows)
	AssertEqual(2, Rendered, "both rows must be rendered")
	OuterId := _MenuItemIdAtPosition(Target, 0)
	AssertTrue(OuterId && _MenuDispatchCallbacks.Has(OuterId),
		"a clickable row must be registered with the dispatcher, or its clicks miss the WM_COMMAND retry path (HIGH-04)")
	AssertTrue(_MenuDispatchCallbacks[OuterId] == Outer, "the registration must carry the row's own action")
	SubHandle := DllCall("GetSubMenu", "Ptr", Target.Handle, "Int", 1, "Ptr")
	AssertTrue(SubHandle != 0, "the nested list must be a submenu")
	InnerId := DllCall("GetMenuItemID", "Ptr", SubHandle, "Int", 0, "UInt")
	AssertTrue(_MenuDispatchCallbacks.Has(InnerId) && _MenuDispatchCallbacks[InnerId] == Inner,
		"a nested row must be registered with the dispatcher too")
}
Test("meta keyboard-shortcut-groups: list rows are wired via RegisterMenuItem (HIGH-04)", _KSGRD_RowsUseRegisterMenuItem)





; ==================================================
; ==================================================
; ======= 2/ The provider builds no menu ===========
; ==================================================
; ==================================================

; The provider must hand over DATA. One that built a Menu itself would be wiring
; rows outside the renderer again, which is how the raw-Add bug got in.
_KSGRD_ProviderReturnsData() {
	global KeyboardShortcutAssignments, _MenuDispatchCallbacks
	Had := IsSet(KeyboardShortcutAssignments)
	Saved := Had ? KeyboardShortcutAssignments : 0
	try {
		KeyboardShortcutAssignments := ManifestBuildFeaturesMap()["shortcuts"]["keyboard"].Clone()
		Before := _MenuDispatchCallbacks.Count
		Rows := KeyboardSlotRows()
		AssertEqual(Before, _MenuDispatchCallbacks.Count, "KeyboardSlotRows must not register menu items itself")
		Assert(Rows is Array && Rows.Length > 0, "KeyboardSlotRows must return its rows")
		for Row in Rows {
			Assert(Row is Map && Row.Has("label"), "KeyboardSlotRows must produce labelled rows")
			Assert(Row["items"] is Array, "a group must carry its rows as data, never a built Menu")
			for Item in Row["items"]
				AssertFalse(Item is Menu, "a slot row must be data for the renderer")
		}
	} finally {
		if Had
			KeyboardShortcutAssignments := Saved
		else
			KeyboardShortcutAssignments := unset
	}
}
Test("meta keyboard-shortcut-groups: the slot provider returns data, not a menu", _KSGRD_ProviderReturnsData)
