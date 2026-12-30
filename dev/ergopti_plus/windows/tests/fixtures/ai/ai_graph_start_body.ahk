; tests/fixtures/ai/ai_graph_start_body.ahk

; ==============================================================================
; MODULE: AI Graph Start Cases
; DESCRIPTION:
; Runs the statements of the AI graph with its modules replaced by the notes
; its test wrote for them: what the graph does itself, and when.
; ==============================================================================

#Requires AutoHotkey v2.0

LLM_Defaults_Load() => _LOCH_Note("defaults loaded")
BootProfile_Stamp(Label) => _LOCH_Note("stamp " . Label)

; What the graph did as it loaded, before any case.
global _LAGB_Started := _LOCH_Take()

_LAGB_Order() {
	global _LAGB_Started
	_LOCH_Equal("defaults loaded | stamp LLM defaults loaded | the engine state | the menu state", _LAGB_Started)
	_LOCH_Equal(false, AiGraph_IsOff(), "the runtime is there")
}
_LOCH_Case("order", _LAGB_Order)
_LOCH_RunAll()
