; tests/fixtures/platform_child_registrar_startup.ahk

; ==============================================================================
; MODULE: Hotkey Registrar Startup Fixture
; DESCRIPTION:
; Asks the registrar while its own globals do not exist yet, as a #HotIf
; criterion does during the driver's first message pump.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk

AsksBeforeItsGlobals() {
	Out("chord=" . HotkeyRegistrarChordOf("hotkey#1"))
	Out("identity=" . HotkeyRegistrarPhysicalIdentityOf("hotkey#1"))
	Live := HotkeyRegistrarLiveSpecs()
	Out("live=" . Type(Live) . " " . Live.Length)
}

ChildMain(Map("startup", AsksBeforeItsGlobals))

#Include %A_LineFile%\..\..\..\platform\input\hotkey_registrar.ahk
