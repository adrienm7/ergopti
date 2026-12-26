; tests/fixtures/error_net_exit_child.ahk

; ==============================================================================
; MODULE: Error Net Exit Child
; DESCRIPTION:
; The fatal paths of the error net end their process, so they run in a child.
; The dialog, the process exit, the logger files and the hooks are recorded to
; the file named by the second argument instead of reaching the machine.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off
#Include %A_LineFile%\..\..\..\_generated\identifiers.ahk
#Include %A_LineFile%\..\..\..\diagnostics\engine\reports\error_net.ahk

global _Events := A_Args[2]
global _DriverBootPhase := "config"

; host-bound: a child that neither exits nor fails must not outlive its test
SetTimer(() => ExitApp(99), -30000)

switch A_Args[1] {
	case "detached":
		OnError(DetachedWorkerErrorHandler)
		throw ValueError("typed-secret-text", , "private-extra")
	case "startup":
		ErgoptiGlobalErrorHandler(ValueError("loader failed", "Loader", "loader-extra"), "Exit")
	case "smoke":
		_DriverBootPhase := "ready"
		global _DriverStartupSmokeDir := "smoke"
		ErgoptiGlobalErrorHandler(ValueError("smoke failed", "Loader"), "Exit")
	case "stuck":
		; A running driver whose left Alt is down without the user holding it.
		_DriverBootPhase := "ready"
		ErgoptiGlobalErrorHandler(ValueError("stuck", "Loader"), "Return")
}
ExitApp(98)

_Record(Text) {
	global _Events
	FileAppend(StrReplace(Text, "`n", " ") . "`n", _Events, "UTF-8-RAW")
}
LoggerError(Module, Template, Args*) => _Record("error|" . Module . "|" . Format(Template, Args*))
LoggerInfo(*) => 0
LoggerInit() => _Record("logger-init")
_LoggerFlush(Force) => _Record("flush|" . Force)
Ui_MsgBox(Text, Title, Options) => _Record("msgbox|" . Text . "|" . Title . "|" . Options)
KL_Stop() => _Record("metrics-stop")
class HookDispatcher {
	static Stop() => _Record("hooks-stop")
}
GetKeyState(Key, Mode := "") => Key = "LAlt" && Mode = ""
SendEvent(Keys) => _Record("send|" . (Keys = "{Blind}{" . A_MenuMaskKey . "}" ? "mask" : Keys))
KS_AltGrKeyName() => "RAlt"
KS_IsMenuModifier(Key) => Key = "LAlt"
TapHoldReleaseSyntheticKeys() => true
UpdateCapsLockLED() => 0
PLC_ExitProcessNow(Code, Line) {
	_Record("exit-process|" . Line)
	ExitApp(Code)
}
