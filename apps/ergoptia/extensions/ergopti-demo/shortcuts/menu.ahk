; static/extensions/ergopti-demo/shortcuts/menu.ahk
;
; Demo extension — AHK shortcuts menu.
; Must define BuildExtMenu_ergopti_demo(ExtMenu, ExtName) which the loader
; calls to populate the extension's submenu in the Shortcuts tray entry.

BuildExtMenu_ergopti_demo(ExtMenu, ExtName) {
    ; The dialogs carry the extension's manifest name, never a typed product name.
    RegisterMenuItem(ExtMenu, t("ext.demo.open_demo_gui"), _ErgoptiDemo_OpenGui.Bind(ExtName))
    RegisterMenuItem(ExtMenu, t("ext.demo.show_info"),     _ErgoptiDemo_ShowInfo.Bind(ExtName))
    ExtMenu.Add()   ; separator
    RegisterMenuItem(ExtMenu, t("ext.demo.visit_docs"),    _ErgoptiDemo_VisitDocs)
}

_ErgoptiDemo_OpenGui(ExtName, *) {
    MsgBox(t("ext.demo.gui_message"), ExtName, "OK")
}

_ErgoptiDemo_ShowInfo(ExtName, *) {
    MsgBox("Extension : " . ExtName . "`nVersion : 1.0.0", "Info", "OK")
}

_ErgoptiDemo_VisitDocs(*) {
    Run("https://github.com/adrienm7/ergopti")
}
