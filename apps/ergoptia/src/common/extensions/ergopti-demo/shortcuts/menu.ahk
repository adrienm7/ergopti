; common/extensions/ergopti-demo/shortcuts/menu.ahk
;
; The demo's own submenu in the Shortcuts menu, on Windows, in a run from the
; sources only: this code has to be part of the driver, so an extension a user
; adds has no menu there.
; BuildExtMenu_ergopti_demo(ExtMenu, ExtName) is the name the driver calls.

BuildExtMenu_ergopti_demo(ExtMenu, ExtName) {
	RegisterMenuItem(ExtMenu, "Say hello", _ErgoptiDemo_SayHello.Bind(ExtName))
	ExtMenu.Add()   ; a line between two groups of rows
	RegisterMenuItem(ExtMenu, "Open the website", _ErgoptiDemo_OpenWebsite)
}

_ErgoptiDemo_SayHello(ExtName, *) {
	MsgBox("Hello from " . ExtName . "!", ExtName, "OK")
}

_ErgoptiDemo_OpenWebsite(*) {
	Run("https://ergopti.fr")
}
