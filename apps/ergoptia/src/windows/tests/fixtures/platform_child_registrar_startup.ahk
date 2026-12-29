; tests/fixtures/platform_child_registrar_startup.ahk

; ==============================================================================
; MODULE: Hotkey Registrar Startup Fixture
; DESCRIPTION:
; Asks the registrar while its own globals do not exist yet, as a #HotIf
; criterion does during the driver's first message pump, then for its first bindings.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\keyboard\engine\layers\chord.ahk

LoggerDebug(*) => 0
LoggerWarn(*) => 0
LoggerError(*) => 0

AsksBeforeItsGlobals() {
	Out("chord=" . HotkeyRegistrarChordOf("hotkey#1"))
	Out("identity=" . HotkeyRegistrarPhysicalIdentityOf("hotkey#1"))
	Live := HotkeyRegistrarLiveSpecs()
	Out("live=" . Type(Live) . " " . Live.Length)
	Out("released " . HotkeyRegistrarUnbind(0))
	Out("switched " . HotkeyRegistrarSetEnabled(0, true))
	Out("activated " . _HotkeyRegistrarActivate(0))
	Out("given back " . _HotkeyRegistrarAbort(0))
	Out("bound <" . HotkeyRegistrarBind("", (*) => 0) . ">")
}

FirstBindings() {
	for Chord in ["Ctrl+J", "Ctrl+K"]
		Out(_HotkeyRegistrarBindOwned(Chord, (*) => 0, "fixture", (*) => 0, (*) => false))
}

if (CHILD_SCENARIO == "startup")
	ChildMain(Map("startup", AsksBeforeItsGlobals))

#Include %A_LineFile%\..\..\..\platform\input\hotkey_registrar.ahk

ChildMain(Map("first", FirstBindings))
