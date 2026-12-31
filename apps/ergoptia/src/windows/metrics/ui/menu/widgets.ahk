; metrics/ui/menu/widgets.ahk

; ==============================================================================
; MODULE: Tray Menu / Desktop Widgets
; DESCRIPTION:
; What the rows of the widgets do: their entry of the tray menu, and the menu a right
; click on a widget opens. The rows are the shared manifest's (menu/data/menu.toml); the
; twin of common/metrics/engine/view/widgets/widget_menu.lua.
;
; FEATURES & RATIONALE:
; 1. Without a widget, the rows that show, hide or lock open the gallery: none is a dead
;    end for who has not added one yet.
; 2. A locked widget lets the mouse through, so only the tray menu unlocks it.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the menu ticks.
_WidgetMenu_Getters() {
	return Map("desktop_widgets_visible", WidgetDesk_IsVisible, "desktop_widgets_locked", WidgetDesk_IsLocked)
}

; Builds the submenu of the widgets.
; @returns {Menu}
BuildWidgetsMenu() {
	return MenuRenderer_Build("widgets_menu", "Widgets", "", "", "", Map(
		MenuCommand.DESKTOP_WIDGETS_ADD, (*) => WidgetWindow_Open("gallery"),
		MenuCommand.DESKTOP_WIDGETS_OPEN, (*) => WidgetWindow_Open("settings"),
		MenuCommand.DESKTOP_WIDGETS_SHOWN, (*) => WidgetDesk_Toggle("hidden"),
		MenuCommand.DESKTOP_WIDGETS_LOCKED, (*) => WidgetDesk_Toggle("locked")), _WidgetMenu_Getters())
}

; Stages the entry of the widgets in the tray menu.
_MI_StageWidgets() {
	Receiver := MenuRenderer_GroupReceiver("top_level", "widgets")
	if !Receiver
		throw Error("The declared widgets feature parent was refused before native construction.")
	_MI_StageDeclaredFeature(Receiver, BuildWidgetsMenu(), Map(), true)
}

; Builds the menu of a widget.
; @param {Integer} Id
; @returns {Menu}
WidgetMenu_Build(Id) {
	return MenuRenderer_Build("desktop_widget_menu", "Widgets", "", "", "", Map(
		MenuCommand.DESKTOP_WIDGET_SETTINGS, (*) => WidgetWindow_Open(String(Id)),
		MenuCommand.DESKTOP_WIDGET_ANOTHER, (*) => WidgetWindow_Open("gallery"),
		MenuCommand.DESKTOP_WIDGET_LOCK, (*) => WidgetDesk_Toggle("locked"),
		MenuCommand.DESKTOP_WIDGET_HIDE, (*) => WidgetDesk_Toggle("hidden"),
		MenuCommand.DESKTOP_WIDGET_REMOVE, (*) => (WidgetDesk_Desk().Remove(Id), WidgetDesk_Pace())))
}

; Opens the menu of a widget where the mouse is.
; @param {Integer} Id
WidgetMenu_Open(Id) {
	static Last := 0
	; The rows of the last one are forgotten once another opens: a click is told after the
	; menu closed.
	if Last
		MenuDispatcher_PruneMenu(Last)
	Last := WidgetMenu_Build(Id)
	Last.Show()
}
