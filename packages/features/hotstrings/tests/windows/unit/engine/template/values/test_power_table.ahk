; tests/unit/hotstrings/engine/template/values/test_power_table.ahk

; ==============================================================================
; MODULE: Template Calculator: The Table Of Powers
; DESCRIPTION:
; Every special number raised to every other one: no number, the infinite ones, both
; zeros, 1, -1 and negative bases with a fraction. The table is what the shared Lua
; calculator of macOS and Linux answers.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Special powers =======
; =================================
; =================================

; The number a name of the table stands for.
_TPT_Number(Name) {
	return Name == "-0" ? -0.0 : _TCP_Number(Name)
}

; A result as the table writes it: six digits, and the sign of a zero.
_TPT_Name(Value) {
	Name := _TCP_Name(Value)
	return Name ~= "^-?(inf|nan)$" ? Name : Format("{:.6g}", Value)
}

_TPT_Table() {
	Names := StrSplit("nan inf -inf 0 -0 1 -1 2 -2 0.5 -0.5 3 -3 -1.5", " ")
	for Row in [["nan", "nan nan nan 1 1 nan nan nan nan nan nan nan nan nan"],
		["inf", "nan inf 0 1 1 inf 0 inf 0 inf 0 inf 0 0"],
		["-inf", "nan inf 0 1 1 -inf -0 inf 0 inf 0 -inf -0 0"],
		["0", "nan 0 inf 1 1 0 inf 0 inf 0 inf 0 inf inf"],
		["-0", "nan 0 inf 1 1 -0 -inf 0 inf 0 inf -0 -inf inf"],
		["1", "1 1 1 1 1 1 1 1 1 1 1 1 1 1"],
		["-1", "nan 1 1 1 1 -1 -1 1 1 nan nan -1 -1 nan"],
		["2", "nan inf 0 1 1 2 0.5 4 0.25 1.41421 0.707107 8 0.125 0.353553"],
		["-2", "nan inf 0 1 1 -2 -0.5 4 0.25 nan nan -8 -0.125 nan"],
		["0.5", "nan 0 inf 1 1 0.5 2 0.25 4 0.707107 1.41421 0.125 8 2.82843"],
		["-0.5", "nan 0 inf 1 1 -0.5 -2 0.25 4 nan nan -0.125 -8 nan"],
		["3", "nan inf 0 1 1 3 0.333333 9 0.111111 1.73205 0.57735 27 0.037037 0.19245"],
		["-3", "nan inf 0 1 1 -3 -0.333333 9 0.111111 nan nan -27 -0.037037 nan"],
		["-1.5", "nan inf 0 1 1 -1.5 -0.666667 2.25 0.444444 nan nan -3.375 -0.296296 nan"]] {
		Answers := ""
		for Exponent in Names
			Answers .= (A_Index > 1 ? " " : "") . _TPT_Name(_HsTplPow(_TPT_Number(Row[1]), _TPT_Number(Exponent)))
		AssertExact(Row[2], Answers, Row[1] . " to the power of " . _JoinParts(Names))
	}
}
Test("template calculator: every special number to every other one (template-power-table)", _TPT_Table)

; What a person sees of it.
_TPT_Typed() {
	None := "(10^999-10^999)"
	_TCL_AssertAll([None . "^(10^999)", "error", None . "^-(10^999)", "error", "(-10^999)^" . None, "error", "5+" . None . "^(10^999)", "error",
		None . "^0", "1", "1^" . None, "1", "max(7,(-0)^-1)", "7", "max(7,(-0)^-3)", "7", "min(7,(-0)^-2)", "7", "min(7,0^-1)", "7", "(-0)^-1", "error"])
}
Test("template calculator: a power of no number is refused, never typed as 0 (template-power-table)", _TPT_Typed)
