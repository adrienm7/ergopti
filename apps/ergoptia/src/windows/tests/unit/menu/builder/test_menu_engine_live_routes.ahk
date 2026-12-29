; tests/unit/menu/builder/test_menu_engine_live_routes.ahk

; ==============================================================================
; MODULE: Live Switch Routes of the Menu Engine
; DESCRIPTION:
; Which owner a tray switch reaches when it is clicked: the typography layer
; takes only the switches below its own section, never the section's name
; itself nor a sibling whose name starts the same way.
;
; FEATURES & RATIONALE:
; 1. The driver is paused while the routes are asked: the typography layer
;    then answers its paused refusal and writes nothing, while a path that is
;    no hotstring section is still told apart as unhandled.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMELR_TypographyOwnsItsChildren() {
	Suspend(true)
	try {
		Child := _HS_TryLiveToggleV2(ConfigKey.HOTSTRINGS_TYPOGRAPHY . ".enabled")
		AssertTrue(Child.handled && Child.HasOwnProp("paused"), "a switch below the section reaches the typography layer")
		Section := _HS_TryLiveToggleV2(ConfigKey.HOTSTRINGS_TYPOGRAPHY)
		AssertFalse(Section.handled, "the section's own name is no switch of the layer")
		AssertFalse(Section.HasOwnProp("paused"), "and it never reaches the layer's paused refusal")
	} finally Suspend(false)
}
Test("menu engine: the typography layer takes only the switches below its section", _TMELR_TypographyOwnsItsChildren)
