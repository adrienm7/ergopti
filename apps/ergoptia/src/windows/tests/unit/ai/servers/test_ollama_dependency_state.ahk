; tests/unit/ai/servers/test_ollama_dependency_state.ahk

; ==============================================================================
; MODULE: Ollama Dependency State
; DESCRIPTION:
; The dependency check from its timer to its outcome: which check owns the
; state, who answers ready, and what a cancellation or a late failure may
; still change. A private child records the timer, probe and priority.
; ==============================================================================

#Requires AutoHotkey v2.0

for _LODP_Row in [["read", "reads its state as it stands"], ["checked", "runs one check, off the caller's thread"],
	["answered", "believes only the owned server"], ["cancelled", "returns to pending once cancelled"],
	["failed", "publishes a failure for its own check only"]]
	Test("Ollama dependency state: " . _LODP_Row[2] . " (ollama-dependency-state)",
		_LOCH_Verdict.Bind(_LODP_Row[1], "LLM_Deps_CheckAndInstall", "ollama_dependency_state_body.ahk"))
