; tests/unit/ai/prediction/test_engine_start_defaults.ahk

; ==============================================================================
; MODULE: Prediction Engine Start Defaults (Windows)
; DESCRIPTION:
; The engine takes the shared defaults as it loads, before anything initializes
; it. The suite loads the engine without them, so a private child process loads
; it once more with some.
;
; ROOT CAUSE ENCODED:
; An engine that starts on its own placeholders names no model and asks for
; another number of predictions than the shipped one.
; ==============================================================================

#Requires AutoHotkey v2.0

Test("LLM engine settings: the engine loads on the shared defaults, and signs them",
	_LOCH_Verdict.Bind("shared", "LLM_Engine_ApplySharedDefaults", "engine_start_defaults_body.ahk",
		'global LLM_Defaults := Map("llm_model", "shared-model", "llm_num_predictions", 7, "llm_streaming_multi", true)`n'))
