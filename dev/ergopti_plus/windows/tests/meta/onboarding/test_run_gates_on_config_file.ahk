; tests/meta/onboarding/test_run_gates_on_config_file.ahk

; ==============================================================================
; MODULE: First-Run Wizard Gate Meta Test
; DESCRIPTION:
; Onboarding_Run (onboarding/ui/core.ahk) opens the first-run wizard only when no
; config.toml exists: a start that finds one must return before it.
;
; SCOPE: source introspection only. A broken gate would open a WebView2 window
; and end the process, which the headless harness cannot survive.
; ==============================================================================

#Requires AutoHotkey v2.0





_ORG_OnboardingGatesOnConfigFile() {
	Body := _DriverFuncBody("Onboarding_Run")
	Assert(Body != "", "Onboarding_Run must be defined in onboarding/ui/core.ahk")

	Assert(InStr(Body, "FileExist(ConfigurationFile)") > 0,
		"Onboarding_Run must gate the first-run wizard on FileExist(ConfigurationFile): the wizard belongs to the first run only")

	IdxGate   := InStr(Body, "FileExist(ConfigurationFile)")
	IdxReturn := InStr(Body, "return", , IdxGate)
	IdxTryWeb := InStr(Body, "_Onboarding_TryWeb")
	Assert(IdxGate > 0 and IdxReturn > 0 and IdxTryWeb > 0 and IdxReturn < IdxTryWeb,
		"Onboarding_Run must return from the FileExist(ConfigurationFile) gate BEFORE reaching _Onboarding_TryWeb: with a configuration on disk nothing may open the wizard at a start")
}
Test("onboarding: Onboarding_Run gates the WebView2 wizard on FileExist(ConfigurationFile)", _ORG_OnboardingGatesOnConfigFile)
