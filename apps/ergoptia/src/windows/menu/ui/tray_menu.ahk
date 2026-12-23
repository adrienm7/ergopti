; menu/ui/tray_menu.ahk

; ==============================================================================
; MODULE: Tray Menu
; DESCRIPTION:
; Builds and manages the Windows system tray icon and right-click context menu.
;
; FEATURES & RATIONALE:
; 1. Full menu hierarchy: hotstrings, metrics, shortcuts, gestures and more.
; 2. Extracted from Ergoptia.ahk to keep the boot file focused on
;    initialization and hotstring routing.
; ==============================================================================

global SubMenus := Map()

#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk
#Include builder/engine.ahk
#Include ../../gestures/ui/menu/gestures.ahk
#Include ../../metrics/ui/menu/metrics.ahk
#Include ../../layouts/ui/menu/layout.ahk
#Include ../../hotstrings/ui/menu/hotstrings.ahk
#Include ../../metrics/ui/menu/actions.ahk
#Include ../../metrics/ui/menu/vault.ahk

; Runs the auto-configure — success is already indicated by the green status label in the UI,
; so only failures surface a blocking dialog (the user must know something went wrong).
GestureAutoConfigureAction() {
	if A_IsSuspended {
		NotifyPausedRefusal("The touchpad auto-configure")
		return
	}
	if !GestureAutoConfigureRegistry(_GestureAutoConfigureActionDone) {
		Ui_MsgBox(
			t("dialog.gestures.auto_configure_error"),
			t("common.error_title"),
			"Icon!"
		)
	}
}

_GestureAutoConfigureActionDone(Ok) {
	if !Ok {
		Ui_MsgBox(
			t("dialog.gestures.auto_configure_error"),
			t("common.error_title"),
			"Icon!"
		)
	}
}

; =========================
; Main menu initialization
; =========================

global MenuHotstrings := "⚡ Hotstrings"
global MenuConfigurationShortcuts := t("menu.script_control.title")
; Holds the « Suspendre » label so UpdateTrayIcon can check/uncheck the
; entry by its exact text on A_TrayMenu. Re-assigned in initMenu so future
; label tweaks (icons, hints) only need to change the menu builder.
global MenuSuspend := t("menu.global.suspend")
global MenuDebugging := t("menu.debug.title")

; Load category lists from the shared manifest instead of hard-coding them here
global _HotstringGroups        := MenuManifest_LoadHotstringGroups()
global HotstringCategories     := _HotstringGroups.all
global HotstringCategoriesStd  := _HotstringGroups.standard
global HotstringCategoriesErgopti := _HotstringGroups.ergopti

; v1 category names for the flat hotstring categories that have a 1:1
; mapping to a manifest section — each rendered as a flat list of
; toggles by InitSubMenus.
global _FLAT_HOTSTRING_V1_CATS := ["Autocorrection", "DistancesReduction",
	"SFBsReduction", "Rolls", "MagicKey"]

; v1 -> v2 category name map used by _CountEnabledForCategory
global _V1CatToV2CatMap := Map(
	"Autocorrection",     "autocorrection",
	"DistancesReduction", ConfigLeaf.DISTANCES_REDUCTION,
	"SFBsReduction",      ConfigLeaf.SFBS_REDUCTION,
	"Rolls",              "rolls",
	"MagicKey",           ConfigLeaf.MAGIC_KEY,
)

; Menu category id (PascalCase, the tray menu's internal category key) -> v2
; config/manifest section path. The menu layer still keys categories by these
; PascalCase ids (CategoryEnabled, _FLAT_HOTSTRING_V1_CATS, …); this map is how
; the bulk/count/collect helpers reach the v2 section. Relocated here from the
; retired infra/path_translator.ahk — it is plain menu data, not path translation.
global _LegacyTopCategoryMap := Map(
	"Layout",             "layout",
	"Gestures",           "gestures",
	"Shortcuts",          "shortcuts",
	"Autocorrection",     ConfigKey.HOTSTRINGS_AUTOCORRECTION,
	"DistancesReduction", ConfigKey.HOTSTRINGS_DISTANCES_REDUCTION,
	"SFBsReduction",      ConfigKey.HOTSTRINGS_SFBS_REDUCTION,
	"Rolls",              ConfigKey.HOTSTRINGS_ROLLS,
	"MagicKey",           ConfigKey.HOTSTRINGS_MAGIC_KEY,
	"DynamicHotstrings",  ConfigKey.HOTSTRINGS_DYNAMIC,
	"Personal",           ConfigKey.HOTSTRINGS_PERSONAL,
)

; Native aliases and render order are both derived from the shared child rows.
; The generic manifest reader is initialized before this tray boot owner.
global _LegacyDynamicHotstringsKeyMap := _MR_DynamicHotstringsKeyMap()
global _DYNAMIC_HOTSTRINGS_ORDER := _MR_DynamicHotstringsOrder()


#Include ../../hotstrings/ui/menu/switches.ahk
#Include builder/submenus.ahk
#Include builder/language_rows.ahk
#Include builder/hotstring_app_rows.ahk
#Include ../../dictionary/menu_rows.ahk
#Include ../../shortcuts/ui/menu/shortcuts.ahk
#Include ../../tap_hold/ui/menu_taphold.ahk
#Include ../../apps/ui/menu/apps.ahk
#Include builder/menu_init.ahk
#Include builder/actions.ahk
#Include ../../diagnostics/ui/log_openers.ahk
#Include ../../diagnostics/engine/log_export.ahk
#Include ../../diagnostics/adapters/log_export_files.ahk
#Include ../../diagnostics/ui/log_export.ahk
#Include builder/rebuild.ahk
