; tests/unit/ai/settings/test_scope_reset_rows.ahk

; ==============================================================================
; MODULE: AI Scope Reset Rows (Windows)
; DESCRIPTION:
; Which configuration rows a reset of the AI preferences removes beyond those
; the manifest plans: the ones the AI menu owns, in its own sections only.
;
; ROOT CAUSE ENCODED:
; A row planned twice makes the whole reset refuse; a row of another owner
; would erase a setting that has nothing to do with the AI.
; ==============================================================================

#Requires AutoHotkey v2.0

; The rows of a reset under this ownership registry, "section.key" in order.
_LSRR_Rows(Registry, Declared := "", ScopeId := "llm", Mode := "clear") {
	Rows := _LAOV_With([[TomlConfigForeignOwnershipRegistry, () => Registry],
		[ManifestFindEntryByPath, (Path) => Path == Declared ? Map() : ""]], _LLM_Menu_ScopeResetOperations.Bind(ScopeId, Mode))
	Text := ""
	for Row in Rows
		Text .= (A_Index == 1 ? "" : " ") . Row.Section . "." . Row.Key . (Row.Delete == true ? "" : "?")
	return Text
}

_LSRR_Owned() {
	Registry := Map("llm", Map("a", "LLMMenu", "b", "Metrics", "c", "LLMMenu"), "llm.trigger", Map("d", "LLMMenu"), "metrics", Map("e", "Metrics"))
	for Mode in ["clear", "recommended"]
		AssertEqual("llm.a llm.c llm.trigger.d", _LSRR_Rows(Registry, , , Mode), "the AI menu's rows, " . Mode)
	AssertEqual("llm.a llm.trigger.d", _LSRR_Rows(Registry, "llm.c"), "a row the manifest plans is left to it")
	AssertEqual("", _LSRR_Rows(Map()), "nothing owned, nothing removed")
	AssertTrue(_LLM_Menu_ScopeResetOperations("llm", "clear").Length > 0, "the shipped registry holds some")
}
Test("AI scope reset: only the AI menu's own rows are removed", _LSRR_Owned)

_LSRR_Refused() {
	Foreign := "LLM persistence cannot reset another configuration scope."
	for Row in [["metrics", "clear"], ["llm", "other"], ["llm", "Clear"], ["LLM", "clear"], ["", ""]]
		AssertEqual(Foreign, _LNQF_Refusal(_LLM_Menu_ScopeResetOperations.Bind(Row[1], Row[2])), "scope " . Row[1] . " " . Row[2])
	for Section in ["llms", "metrics", "llm_x.a", "xllm.a"]
		AssertEqual("An LLM preference escaped its owned configuration namespace.",
			_LNQF_Refusal(_LSRR_Rows.Bind(Map(Section, Map("a", "LLMMenu")))), "section " . Section)
}
Test("AI scope reset: another scope or a row outside the AI sections is refused", _LSRR_Refused)
