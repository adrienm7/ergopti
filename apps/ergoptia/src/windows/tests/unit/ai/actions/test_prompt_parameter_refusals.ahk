; apps/ergoptia/src/windows/tests/unit/ai/actions/test_prompt_parameter_refusals.ahk

; ==============================================================================
; MODULE: Prompt Parameter Refusals (Windows)
; DESCRIPTION:
; Why ai/engine/prediction/prompt_action.ahk refuses a binding value, part by
; part (profile, count, translation target), and which value it builds.
;
; ROOT CAUSE ENCODED:
; The shared corpus says which values are refused, not for which part: a check
; that fails for the wrong reason passes there, and sends the user to correct
; the wrong part of the binding.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ The Reason =======
; =============================
; =============================

_LPPR_Reasons() {
	LongId := ""
	loop 129
		LongId .= "a"
	for Row in [
		[5, "not a string"],
		[Map(), "not a string"],
		["", "empty profile id"],
		["|3", "empty profile id"],
		[LongId, "profile id too long"],
		[LongId . "|3", "profile id too long"],
		["my prompt", "invalid profile id"],
		["a.b|3", "invalid profile id"],
		["a`n", "invalid profile id"],
		["a|", "invalid prediction count"],
		["a|x", "invalid prediction count"],
		["a|3x", "invalid prediction count"],
		["a|x3", "invalid prediction count"],
		["a|3`n", "invalid prediction count"],
		["a|0", "prediction count out of range"],
		["a|000", "prediction count out of range"],
		["a|11", "prediction count out of range"],
		["a|99", "prediction count out of range"],
		["a|100", "prediction count out of range"],
		["a|18446744073709551617", "prediction count out of range"],
		["a|1|Esperanto", "invalid translation target"],
		["Translate|1|Esperanto", "invalid translation target"],
		["translate|1|", "invalid translation target"],
		["translate|1|a{b", "invalid translation target"],
		["translate||Esperanto", "invalid prediction count"],
		["translate|11|Esperanto", "prediction count out of range"],
	] {
		Reason := "unset"
		AssertEqual(false, LLM_PromptAction_Parse(Row[1], &Reason), "case " . A_Index . ": refused")
		AssertEqual(Row[2], Reason, "case " . A_Index . ": reason")
	}
}
Test("llm_prompt: a refused value names the part at fault", _LPPR_Reasons)

_LPPR_Accepted() {
	for Row in [
		["a", "a", 0, ""], ["Z9_-", "Z9_-", 0, ""], ["a|1", "a", 1, ""], ["a|10", "a", 10, ""],
		["a|010", "a", 10, ""], ["translate|2|Esperanto", "translate", 2, "Esperanto"],
		["translate|1|x", "translate", 1, "x"],
	] {
		Reason := "unset"
		Parsed := LLM_PromptAction_Parse(Row[1], &Reason)
		AssertTrue(Parsed is Map, Row[1] . ": accepted")
		AssertEqual("", Reason, Row[1] . ": without a reason")
		AssertEqual(Row[2], Parsed["profile_id"], Row[1] . ": profile")
		AssertEqual(Row[3], Parsed.Get("num_predictions", 0), Row[1] . ": count")
		AssertEqual(Row[4], Parsed.Get("translation_target", ""), Row[1] . ": target")
		AssertEqual(1 + (Row[3] ? 1 : 0) + (Row[4] == "" ? 0 : 1), Parsed.Count, Row[1] . ": and nothing else")
		AssertEqual(true, LLM_PromptAction_IsValid(Row[1]), Row[1] . ": valid")
	}
	AssertEqual(false, LLM_PromptAction_IsValid("a|0"), "a refused value is not valid")
}
Test("llm_prompt: an accepted value holds its parts and nothing else", _LPPR_Accepted)





; ===============================
; ===============================
; ======= 2/ Building One =======
; ===============================
; ===============================

_LPPR_Format() {
	AssertEqual("rewrite", LLM_PromptAction_Format("rewrite"), "the menu's count is left out")
	AssertEqual("rewrite", LLM_PromptAction_Format("rewrite", 0), "0 is the menu's count")
	AssertEqual("rewrite|3", LLM_PromptAction_Format("rewrite", 3), "a count of its own")
	AssertEqual("translate|1|Esperanto", LLM_PromptAction_Format("translate", 1, "Esperanto"), "and a language")
	for Row in [
		[["my prompt"], "invalid profile id"],
		[["rewrite", 11], "prediction count out of range"],
		[["rewrite", 1, "Esperanto"], "invalid translation target"],
		[["translate", 0, "Esperanto"], "invalid prediction count"],
	] {
		Refusal := ""
		try
			LLM_PromptAction_Format(Row[1]*)
		catch ValueError as Err
			Refusal := Err.Message
		AssertEqual("LLM_PromptAction_Format: " . Row[2] . ".", Refusal, "case " . A_Index)
	}
}
Test("llm_prompt: a value is built only when it parses", _LPPR_Format)
