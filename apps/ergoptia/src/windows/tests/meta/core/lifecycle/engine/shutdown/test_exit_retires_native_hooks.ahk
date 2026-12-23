; apps/ergoptia/src/windows/tests/meta/core/lifecycle/engine/shutdown/test_exit_retires_native_hooks.ahk
;
; ==============================================================================
; MODULE: Exit Retires Native Hooks Contract
; DESCRIPTION:
; A WinEvent or low-level hook outlives OnExit unless the terminal teardown
; removes it. AutoHotkey then frees every static while it still retrieves
; messages, so a late event runs its callback against released owners: the
; metrics focus hook did that and showed « This static variable has not been
; assigned a value. Specifically: Owner » at every quit (issue #114). Every
; production file that installs such a hook names the step that retires it.
; ==============================================================================

; Calls that install a native hook, the two helpers included: a helper's own
; definition is exempt, its callers are owned by the file that calls them.
global _ERNH_INSTALL_TOKENS := ['DllCall("SetWinEventHook"', 'DllCall("SetWindowsHookExW"',
	"WIInstallEventHook(", "InputProbeNativeHookInstall("]

; Each owner is recognised by the callback it creates, which no other file
; names, and retired by a step of the terminal teardown. A helper retires
; nothing itself ("").
_ERNH_Owners() {
	return [
		{ Marker: "CallbackCreate(_GestureOnForeground", Stop: "_GestureUnhook" },
		{ Marker: "CallbackCreate(_AltGrFamilyOnForeground", Stop: "AltGrFamilyStopFollowing()" },
		{ Marker: "CallbackCreate(_MF_FocusWinEvent", Stop: "MF_StopFocusRefresh()" },
		{ Marker: "CallbackCreate(KL_PasswordFocusEventCallback", Stop: "KL_Stop()" },
		{ Marker: "CallbackCreate(SFD_FocusEventCallback", Stop: "SFD_Stop()" },
		{ Marker: "CallbackCreate(_IP_HookProc", Stop: "FieldRun_Stop(" },
		{ Marker: "CallbackCreate(_TrayMenuStyle_OnPopupStart", Stop: "TrayMenuStyle_Shutdown()" },
		{ Marker: "WIInstallEventHook(Event, Callback) {", Stop: "" },
		{ Marker: "InputProbeNativeHookInstall(Callback) {", Stop: "" }
	]
}

_TestExitRetiresNativeHooks() {
	global _ERNH_INSTALL_TOKENS
	Body := _StripFullLineComments(_DriverFuncBody("Ergopti_OnShutdown"))
	Terminal := InStr(Body, "ShutdownTerminal := true")
	Assert(Terminal > 0, "the shutdown coordinator must mark its terminal teardown")
	Teardown := SubStr(Body, Terminal)
	Owners := _ERNH_Owners()
	Seen := Map()
	for Path in _DriverProductionSourceCensus().Paths {
		Source := _StripFullLineComments(FileRead(Path, "UTF-8"))
		Installs := false
		for Token in _ERNH_INSTALL_TOKENS
			Installs := Installs || InStr(Source, Token) > 0
		if !Installs
			continue
		Owner := 0
		for Candidate in Owners {
			if InStr(Source, Candidate.Marker) {
				Assert(!IsObject(Owner), "one hook owner per file: " . Path)
				Owner := Candidate
			}
		}
		Assert(IsObject(Owner), "a native hook installer has no exit teardown on record: " . Path)
		Seen[Owner.Marker] := true
		if Owner.Stop != ""
			Assert(InStr(Teardown, Owner.Stop) > 0,
				"the terminal teardown must retire the hook created by " . Owner.Marker . " through " . Owner.Stop)
	}
	; A stale entry would let a renamed owner pass unchecked.
	for Candidate in Owners
		Assert(Seen.Has(Candidate.Marker), "no production file still matches the owner " . Candidate.Marker)
}
Test("shutdown: every native hook a file installs is retired by the terminal teardown (issue-114-quit-static-owner)",
	_TestExitRetiresNativeHooks)
