; tests/meta/hotstrings/engine/engine/test_hse_physical_input_provenance.ahk
#Requires AutoHotkey v2.0

; What a key typed while the driver sends becomes is run by the tests of the
; matching engine. The hook option that tells such a key from the driver's own
; output lives in Windows, where no test can reach it.
Test_HSE_HookLeavesOutTheDriversOwnOutput() {
	Assert(InStr(_DriverFuncBody("_StartInputHook"), 'InputHook("V L0 I1")') > 0,
		"prefix watcher must use InputHook I1 to distinguish low-level synthetic output")
}
Test("HSE: the hook leaves out what the driver types", Test_HSE_HookLeavesOutTheDriversOwnOutput)

; A space tapped just after an expansion never crosses the InputHook: _SpaceTap
; feeds it, and without the physical flag the engine dropped it as its own output.
_HSPIP_SpaceTapDeclaresItsKey() {
	Assert(InStr(_DriverFuncBody("_SpaceTap"), 'HSE_FeedChar(" ", true)') > 0,
		"_SpaceTap must feed its space as PHYSICAL (IsPhysical=true) so it survives the post-expansion suppress window")
}
Test("HSE: a tapped space declares itself typed by the user", _HSPIP_SpaceTapDeclaresItsKey)

; AHK-001 / A1-01 (audit 2026-08-26): AutoHotkey permanently stops invoking an
; InputHook callback after an exception escapes it. The prefix hook used to bind
; its large worker functions directly, leaving their setup calls outside the
; workers' narrower try regions. Keep the registration pointed at one guarded
; boundary per callback so every present and future sibling call is contained.
_AHK001_PrefixInputHookCallbacksAreContained() {
	StartHook := _DriverFuncBody("_StartInputHook")
	CharBoundary := _DriverFuncBody("_OnPrefixCharGuarded")
	KeyBoundary := _DriverFuncBody("_OnPrefixKeyDownGuarded")
	Assert(StartHook != "", "_StartInputHook must exist")
	Assert(CharBoundary != "", "the OnChar InputHook boundary must exist")
	Assert(KeyBoundary != "", "the OnKeyDown InputHook boundary must exist")
	Assert(InStr(StartHook, "Hook.OnChar    := _OnPrefixCharGuarded") > 0,
		"the InputHook must bind OnChar through its exception boundary")
	Assert(InStr(StartHook, "Hook.OnKeyDown := _OnPrefixKeyDownGuarded") > 0,
		"the InputHook must bind OnKeyDown through its exception boundary")
	Assert(InStr(CharBoundary, "try _OnPrefixCharProfiled(IH, Char)") > 0
		and InStr(CharBoundary, "catch as Err") > 0,
		"the OnChar boundary must contain profiling and every worker failure")
	Assert(InStr(KeyBoundary, "try _OnPrefixKeyDown(IH, VK, SC)") > 0
		and InStr(KeyBoundary, "catch as Err") > 0,
		"the OnKeyDown boundary must contain every worker failure")
}
Test("AHK-001: prefix InputHook callbacks contain every exception",
	_AHK001_PrefixInputHookCallbacksAreContained)
