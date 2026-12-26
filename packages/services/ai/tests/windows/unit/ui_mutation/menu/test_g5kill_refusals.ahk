; tests/unit/ai/ui_mutation/menu/test_g5kill_refusals.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: menu_main refusal causes
; DESCRIPTION:
; Each refusal of ai/ui/menu/menu_main.ahk names its own cause, which is what
; the coordinator's log keeps. One refused declaration at a time, so no later
; failure answers for the guard under test.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Named causes ========
; ================================
; ================================

; The error Body throws; a Body that returns fails the test.
_G5K_Thrown(Body, Label) {
	try Body.Call()
	catch as Err
		return Err
	throw Error("expected a refusal: " . Label)
}

_G5K_WarningCause() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := _MNU_SubmenuPorts(S)
		C.Warning := false
		_LLM_Menu := Map("enabled", true, "backend", "ollama")
		Err := _G5K_Thrown(() => LLM_Menu_BuildSubmenu(), "warning")
		AssertEqual("Declared backend installation warning was refused.", Err.Message)
	}
}
Test("menu g5kill: a refused install warning names its declaration", _G5K_WarningCause)

_G5K_TargetCause() {
	_MNU_Run(Body)
	Body(S) {
		Err := _G5K_Thrown(() => _LLM_Menu_EmitRow(Map(), "llm_model", false), "target")
		AssertTrue(Err is TypeError)
		AssertEqual("An LLM settings row requires its native target.", Err.Message)
	}
}
Test("menu g5kill: a row without a native menu is a named type error", _G5K_TargetCause)

_G5K_ModelRowCauses() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := _MNU_ModelPorts(S)
		_LLM_Menu := Map("backend", "api")
		Target := Menu()
		Emit := () => _LLM_Menu_EmitRow(Target, "llm_model", false)

		; No thinking note: only the button guard can refuse this row.
		C.Thinking := false
		C.Button := false
		Err := _G5K_Thrown(Emit, "button")
		AssertEqual("Declared model selector button was refused.", Err.Message)
		AssertEqual(0, C.Refreshed, "nothing follows a refused button")

		C.Button := Map("button", 1)
		C.Thinking := true
		C.Info := false
		Err := _G5K_Thrown(Emit, "thinking note")
		AssertEqual("Declared thinking-model information was refused.", Err.Message)
	}
}
Test("menu g5kill: a refused model button or thinking note is named", _G5K_ModelRowCauses)

_G5K_ProfileWithdrawnCause() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := _MNU_ProfilePorts(S)
		_LLM_Menu := Map("profile_id", "p")
		Target := Menu()
		C.Rows := false
		Err := _G5K_Thrown(() => _LLM_Menu_EmitRow(Target, "llm_profile", false), "withdrawn frame")
		AssertEqual("Declared profile parent frame was withdrawn.", Err.Message)
	}
}
Test("menu g5kill: a withdrawn profile parent frame is named", _G5K_ProfileWithdrawnCause)
