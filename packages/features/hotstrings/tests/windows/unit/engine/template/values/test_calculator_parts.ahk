; tests/unit/hotstrings/engine/template/values/test_calculator_parts.ahk

; ==============================================================================
; MODULE: Template Calculator: Its Parts
; DESCRIPTION:
; The numbers no calculation may type (infinite, or not a number) and how each
; step of the calculator carries them, then the expressions it does not read.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Unusual numbers =======
; ==================================
; ==================================

_TCP_Number(Name) {
	Infinity := _HsTplInfinity()
	return Name = "inf" ? Infinity : Name = "-inf" ? -Infinity : Name = "nan" ? Infinity - Infinity : Float(Name)
}

_TCP_Name(Value) {
	if !(Value is Float)
		return Type(Value) . " " . Value
	return Value != Value ? "nan" : Value == _HsTplInfinity() ? "inf" : Value == -_HsTplInfinity() ? "-inf" : String(Value)
}

_TCP_UnusualNumbers() {
	Seen := ""
	for Name in ["inf", "-inf", "nan", "0", "1e308", "-3.5"]
		Seen .= Name . ":" . (_HsTplIsInfinite(_TCP_Number(Name)) ? "infinite" : "") . (_HsTplIsNaN(_TCP_Number(Name)) ? "none" : "") . " "
	AssertExact("inf:infinite -inf:infinite nan:none 0: 1e308: -3.5: ", Seen, "what is no ordinary number")
	Round(Name) => _TCP_Name(_HsTplFloorF(_TCP_Number(Name))) . " " . _TCP_Name(_HsTplCeilF(_TCP_Number(Name)))
	_TXP_AssertAll("rounding", Round, [["1.5", "1.0 2.0"], ["-1.5", "-2.0 -1.0"], ["3", "3.0 3.0"], ["nan", "nan nan"], ["inf", "inf inf"], ["-inf", "-inf -inf"], ["1e300", String(1e300) . " " . String(1e300)],
		["9007199254740992", "9007199254740992.0 9007199254740992.0"], ["4503599627370495.5", "4503599627370495.0 4503599627370496.0"]])
}
Test("template calculator: infinite, and not a number (template-calculator-parts)", _TCP_UnusualNumbers)

_TCP_Powers() {
	Power(Left, Right) => _TCP_Name(_HsTplPow(_TCP_Number(Left), _TCP_Number(Right)))
	_TXP_AssertAll("the power", Power, [["2", "10", "1024.0"], ["2", "-1", "0.5"], ["-2", "3", "-8.0"], ["-2", "2", "4.0"], ["0", "2", "0.0"], ["0", "0", "1.0"], ["nan", "0", "1.0"], ["inf", "0", "1.0"], ["1", "nan", "1.0"], ["1", "inf", "1.0"],
		["nan", "2", "nan"], ["2", "nan", "nan"], ["nan", "nan", "nan"], ["-1", "inf", "1.0"], ["-1", "-inf", "1.0"], ["2", "inf", "inf"], ["2", "-inf", "0.0"], ["-2", "inf", "inf"], ["0.5", "inf", "0.0"], ["0.5", "-inf", "inf"], ["0", "inf", "0.0"], ["0", "-inf", "inf"],
		["0", "-1", "inf"], ["0", "-0.5", "inf"], ["-8", "0.5", "nan"], ["-8", "-0.5", "nan"], ["-inf", "0.5", "inf"], ["-inf", "-0.5", "0.0"], ["inf", "2", "inf"], ["inf", "-1", "0.0"], ["4", "0.5", "2.0"], ["0", "0.5", "0.0"], ["0.25", "0.5", "0.5"], ["10", "400", "inf"], ["1", "5", "1.0"]])
}
Test("template calculator: powers, down to the infinite ones (template-calculator-parts)", _TCP_Powers)





; =======================================
; =======================================
; ======= 2/ Results and refusals =======
; =======================================
; =======================================

_TCP_NoNumber() {
	for Expression in ["1/0", "1%0", "sqrt(-1)", "-(1/0)", "floor(1/0)", "round(1/0)", "abs(sqrt(-1))", "max(1/0,2)", "max(2,1/0)", "1/0+1", "1+1/0", "1/0*0", "2^(1/0)", "(1/0)^0"] {
		Tree := HsTplCalcParse(Expression)
		AssertExact("", _HsTplCalcEvaluate(Tree), Expression . " has no value")
		AssertExact("", HsTplCalcRun(Tree), Expression . " types nothing")
	}
	for Expression in ["10^400", "-10^400", "10^400-10^400"] {
		Tree := HsTplCalcParse(Expression)
		AssertTrue(_HsTplCalcEvaluate(Tree) is Float, Expression . " is past every number")
		AssertExact("", HsTplCalcRun(Tree), Expression . " types nothing")
	}
	_TCL_AssertAll(["-(2)", "-2", "0%5", "0", "0/5", "0", "0*5", "0", "0^5", "0", "5.5%2", "1.5", "min(2,3,1,4)", "1", "max(2,3,1,4)", "4", "min(-1,0)", "-1", "max(-1,0)", "0", "sqrt(2)", "1.4142135624", "2*3^2", "18", "1-1-1", "-1", "8/2/2", "2", "2-3*2", "-4", "1+2*3-4/2", "5", "3-(2-1)", "2", "12345678901234", "12345678901234"])
}
Test("template calculator: an error stops the whole calculation (template-calculator-parts)", _TCP_NoNumber)

_TCP_Unread() {
	for Expression in ["", " `t`n", "abs(1,2)", "sqrt(1,2)", "ceil(1,2)", "floor(1,2)", "abs()", "max()", "abs(1", "abs(1,", "abs(1)2", "(1)(2)", "((1)", "(1))", "1 2+", "+", "2-", "2/", "2%", "1..", "..1", "1.2.3", ".", "a", "abs", "abs1", "absx(1)", "Abs(1)", "min(1 2 3;4)",
		"^2", "2^", "-", "--", "2+(", "2&3", "2,3", ",", ")", "é"]
		AssertExact("", HsTplCalcParse(Expression), "« " . Expression . " »")
	; Each step answers nothing when what it needs is not there.
	for Step in [_HsTplCalcAtom, _HsTplCalcPower, _HsTplCalcUnary, _HsTplCalcProduct, _HsTplCalcSum]
		for Source in ["", ")", "(", "(1", "(+)", "x(1)", "abs(+)", "abs(1", "abs(1;", "abs(1,2)", "*"]
			AssertExact("", Step.Call({ Source: Source, Index: 1 }), Step.Name . " of « " . Source . " »")
	for Row in [[_HsTplCalcPower, "1^"], [_HsTplCalcUnary, "-"], [_HsTplCalcUnary, "+)"], [_HsTplCalcProduct, "1*"], [_HsTplCalcSum, "1+"], [_HsTplCalcSum, "1-*"]]
		AssertExact("", Row[1].Call({ Source: Row[2], Index: 1 }), Row[1].Name . " of « " . Row[2] . " »")
	Parser := { Source: "1.5+2", Index: 1 }
	AssertExact("1.5", String(_HsTplCalcAtom(Parser).value))
	AssertExact(4, Parser.Index, "the reading stops after the number")
	AssertFalse(_HsTplCalcIsOperator("", "+-"), "the end of the text is no sign")
}
Test("template calculator: what it does not read (template-calculator-parts)", _TCP_Unread)
