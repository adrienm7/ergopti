; packages/services/ai/tests/windows/unit/agent/test_agent_rule_type.ahk

; ==============================================================================
; MODULE: Agent Rule Type
; DESCRIPTION:
; A field rule of agent.json is read by its type, whatever else it holds: a key
; without a name beside it is not taken for the type.
; ==============================================================================

#Requires AutoHotkey v2.0

_LAGT_UnnamedKey() {
	_LLM_Agent_ValidateRule(Map("", 1, "type", "datetime"), "rule")
	AssertThrows(() => _LLM_Agent_ValidateRule(Map("", "datetime"), "rule"), "a rule without a type is refused")
}
Test("agent rules: the type is read under its own name", _LAGT_UnnamedKey)
