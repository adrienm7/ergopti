; tests/meta/menu/test_hotstring_menu_has_no_section_order.ahk

; ==============================================================================
; MODULE: Hotstring Menus Keep Their Catalogue Order
; DESCRIPTION:
; The user-facing section reordering was withdrawn (drop-section-order): a
; hotstring category submenu shows its sections in the order its catalogue file
; declares, and the Dynamic submenu in its shared family order. No builder tags
; rows for reordering, no « Section order » parent is rendered, and no driver
; code reads or writes [hotstrings.order_overrides]. Each absence is paired with
; a positive anchor on the same body so a renamed builder cannot pass vacuously.
; ==============================================================================

#Requires AutoHotkey v2.0

_HMNSO_BuildersRenderSourceOrder() {
	Category := _StripFullLineComments(_DriverFuncBody("InitSubMenus"))
	Dynamic := _StripFullLineComments(_DriverFuncBody("_BuildDynamicHotstringsSubmenu"))
	Assert(InStr(Category, "_HS_CategoryMenu(V1Cat, TomlPath, Rows") > 0,
		"the category builder must still render its native section rows")
	Assert(InStr(Dynamic, '_HS_CategoryMenu("DynamicHotstrings"') > 0,
		"the Dynamic builder must still render its native family rows")
	for Name, Body in Map("InitSubMenus", Category, "_BuildDynamicHotstringsSubmenu", Dynamic) {
		for Token in ["_HS_Order", "section_order_id"]
			AssertEqual(0, InStr(Body, Token), Name . " must keep the source order: found " . Token)
	}
}
Test("hotstring menu: category and Dynamic submenus render source order (drop-section-order)",
	_HMNSO_BuildersRenderSourceOrder)

_HMNSO_DriverHasNoSectionOrderMenu() {
	Src := _DriverSourceNoComments()
	Assert(InStr(Src, "MenuRenderer_TemplateRows(") > 0,
		"the scan must reach the driver's declared menu templates")
	for Token in ["_HS_Order", "hotstring_order_", "hotstrings.order_overrides", "HOTSTRINGS_ORDER_OVERRIDES",
			"HOTSTRING_ORDER_"]
		AssertEqual(0, InStr(Src, Token), "the withdrawn section-order menu must not return: found " . Token)
}
Test("hotstring menu: no section-order submenu or stored override remains (drop-section-order)",
	_HMNSO_DriverHasNoSectionOrderMenu)
