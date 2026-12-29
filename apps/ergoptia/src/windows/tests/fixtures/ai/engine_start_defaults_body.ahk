; tests/fixtures/ai/engine_start_defaults_body.ahk

; ==============================================================================
; MODULE: Engine Start Defaults Cases
; DESCRIPTION:
; What the prediction engine holds once loaded, when the shared defaults were
; read before it: a private child loads the module after the few defaults its
; test wrote, and nothing initializes it.
; ==============================================================================

#Requires AutoHotkey v2.0

_LESB_Shared() {
	global _LLM_Engine
	_LOCH_Equal("shared-model", _LLM_Engine["model"], "the shared model")
	_LOCH_Equal(7, _LLM_Engine["n_predictions"], "the shared number of predictions")
	_LOCH_Equal(false, _LLM_Engine["show_all_at_once"], "a progressive display does not wait for every answer")
	_LOCH_Equal("basic", _LLM_Engine["profile_id"], "a default the file lacks keeps the engine's own value")
	_LOCH_Equal(_LLM_Engine_BuildSemanticConfigSignature(), _LLM_Engine["semantic_config_signature"],
		"the signature is that of the shared values")
}
_LOCH_Case("shared", _LESB_Shared)

_LOCH_RunAll()
