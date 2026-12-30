; tests/fixtures/platform_child_probe_native_refusals.ahk

; ==============================================================================
; MODULE: Probe Native Refusals Fixture
; DESCRIPTION:
; Loads probe_native.ahk over a recorder that refuses the hook calls, so a
; scenario reads the error each refusal raises: its type, the Windows error
; code and the native call it names. No hook is installed.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\input\probe_native.ahk

DllCall(Name, A*) {
	switch Name {
		case "GetModuleHandleW":
			return 4000
		case "SetWindowsHookExW":
			A_LastError := 87
			return 0
		case "UnhookWindowsHookEx":
			A_LastError := 6
			return 0
	}
	throw Error("Unexpected native call " . Name)
}

; The install and the removal are refused in turn.
Refusals() {
	for Attempt in [() => InputProbeNativeHookInstall(1234), () => InputProbeNativeHookRemove(901)] {
		try {
			Attempt.Call()
			Out("accepted")
		} catch Error as Err
			Out(Type(Err) . " " . Err.Number . " " . Err.What)
	}
}

ChildMain(Map("refusals", Refusals))
