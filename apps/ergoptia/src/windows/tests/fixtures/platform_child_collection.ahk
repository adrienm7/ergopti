; tests/fixtures/platform_child_collection.ahk

; ==============================================================================
; MODULE: Diagnostic Collection Fixture
; DESCRIPTION:
; Loads the diagnostic collection alone over recorders standing for the timer, the
; exit handler and the active window, which its methods are called with directly.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\diagnostics\ui\healthcheck\collection.ahk

global Held := ""
OnExit(Fn, Mode := 1) => IsObject(Fn) && Fn.HasOwnProp("Told") && Out("exit " . Mode)
SetTimer(Fn, Period) => Out("timer " . Period)
WinExist(Title) => (Out("window " . Title), 5)
GetKeyState(Key, Mode) => Mode = "P" && InStr(Held, Key) > 0

Fresh() {
	Out(_HC_CollectionCreating . " " . IsObject(_HC_Collection))
}
Retire() {
	Session := { Terminal: true, ExitCallback: { Told: 1 }, CollectionTimer: {}, ExitArmed: true }
	Out(DiagnosticCollectionWindows.Prototype.RetireCallbacks.Call(Session))
	Out(Session.ExitCallback . " " . Session.CollectionTimer . " " . Session.ExitArmed)
}
Observe() {
	global Held
	Session := { Gui: { Hwnd: 5, FocusedCtrl: 0 }, Editor: 0, Holds: Map("Ctrl", 0, "Shift", 0) }
	for Keys in ["Ctrl", "Ctrl Shift", ""] {
		Held := Keys
		DiagnosticCollectionWindows.Prototype.ObserveModifiers.Call(Session)
		Out(Session.Holds["Ctrl"] . Session.Holds["Shift"])
	}
}

ChildMain(Map("fresh", Fresh, "retire", Retire, "observe", Observe))
