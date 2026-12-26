; tests/unit/hotstrings/engine/template/test_calculator.ahk

; ==============================================================================
; MODULE: Hotstring Template Calculator (Windows)
; DESCRIPTION:
; What {calc:…} types: the result a person expects, ten decimals at most and no
; trailing zero, or a refusal for what has no result.
; ==============================================================================

#Requires AutoHotkey v2.0

; The text a calculation types, « error » when it is refused as it runs and
; « malformed » when the template is refused as it loads.
_TCL_Result(Expression) {
	Tree := HsTplCalcParse(Expression)
	if !IsObject(Tree)
		return "malformed"
	Text := HsTplCalcRun(Tree)
	return Text == "" ? "error" : Text
}

; Checks « expression -> result » pairs.
_TCL_AssertAll(Pairs) {
	loop Pairs.Length // 2 {
		Got := _TCL_Result(Pairs[A_Index * 2 - 1])
		AssertTrue(Got == Pairs[A_Index * 2], "{calc:" . Pairs[A_Index * 2 - 1] . "} gives « " . Got
			. " » instead of « " . Pairs[A_Index * 2] . " »")
	}
}

_TCL_Precedence() {
	_TCL_AssertAll(["2+3*4", "14", "(2+3)*4", "20", "10-4-3", "3", "100/10/5", "2", "7%4", "3", "-7%4", "-3",
		"2^3^2", "512", "-2^2", "-4", "(-2)^3", "-8", "2^-1", "0.5", "--2", "2", "+-2", "-2", "+3", "3", "2*-3", "-6",
		"5-+2", "3", "6/4*2", "3", "1+2-3+4", "4", "10%4*2", "4", " 1 `t+`n2 ", "3"])
}
Test("template calculator: signs, order and spaces as on paper (template-calculator)", _TCL_Precedence)

_TCL_Functions() {
	_TCL_AssertAll(["ceil(1.2)", "2", "ceil(-1.2)", "-1", "ceil(3)", "3", "floor(1.8)", "1", "floor(-1.2)", "-2",
		"round(2.5)", "3", "round(2.4)", "2", "round(-2.5)", "-2", "abs(-3)", "3", "abs(3)", "3", "sqrt(9)", "3",
		"sqrt(0)", "0", "sqrt(-1)", "error", "min(3,1,2)", "1", "min(1,3)", "1", "min(3,1)", "1", "min(5)", "5",
		"max(1,3,2)", "3", "max(3,1)", "3", "max(1,3)", "3", "max(5)", "5", "max(min(4,2),1)", "2",
		"round(sqrt(2)*100)/100", "1.41", "min(1/0,2)", "error"])
}
Test("template calculator: each function (template-calculator)", _TCL_Functions)

_TCL_Decimals() {
	_TCL_AssertAll(["0.1+0.2", "0.3", "2/3", "0.6666666667", "-2/3", "-0.6666666667", ".5", "0.5", "10.50", "10.5",
		"100", "100", "1000000000", "1000000000", "1000000000.5", "1000000000.5", "0-0", "0", "1/10^11", "0", "-1/10^11", "0", "5/10^11",
		"0.0000000001", "10^15", "1000000000000000", "10^16+1", "10000000000000000", "2^70", "1180591620717411303424",
		"floor(2^70)", "1180591620717411303424", "ceil(-2^70)", "-1180591620717411303424",
		"floor(2^53)", "9007199254740992", "ceil(2^53)", "9007199254740992"])
}
Test("template calculator: ten decimals, no trailing zero, no exponent (template-calculator)", _TCL_Decimals)

; A number holds fifteen digits: the decimals past them are noise, never typed.
_TCL_LargeNumbers() {
	_TCL_AssertAll(["969115572+1", "969115573", "4239898525", "4239898525", "65835177612*1", "65835177612",
		"-522012540743", "-522012540743", "245368527127487", "245368527127487", "1234567890.12", "1234567890.12",
		"1234567.89", "1234567.89", "100000000.3", "100000000.3", "10^15", "1000000000000000", "123456789012345", "123456789012345", "-1234567.89", "-1234567.89", "1/2048", "0.0004882813", "12345+1/3", "12345.3333333333",
		"969115573.5", "969115573.5", "1/3*1000000", "333333.333333333", "10^14/3", "33333333333333.3",
		"10^15/3", "333333333333333", "10^15/2+0.5", "500000000000001", "10^15+0.5", "1000000000000001"])
}
Test("template calculator: large results are typed exactly (template-calculator-large)", _TCL_LargeNumbers)

; 10^400 is past what a number holds: it is infinite, and so is refused.
_TCL_NoResult() {
	_TCL_AssertAll(["1/0", "error", "1%0", "error", "0/0", "error", "0^-1", "error", "(-8)^0.5", "error",
		"-1/0", "error", "10^400", "error", "-10^400", "error", "10^400-10^400", "error", "2*(1/0)", "error",
		"(1/0)*2", "error", "abs(1/0)", "error"])
}
Test("template calculator: what has no result is refused (template-calculator)", _TCL_NoResult)

_TCL_InfinitePowers() {
	_TCL_AssertAll(["0^0", "1", "1^(10^400)", "1", "(-1)^(10^400)", "1", "0.5^(10^400)", "0", "2^-(10^400)", "0",
		"2^(10^400)", "error", "0.5^-(10^400)", "error", "(10^400)^-1", "0", "(-10^400)^-0.5", "0",
		"(-10^400)^0.5", "error", "(10^400-10^400)^0", "1", "1^(10^400-10^400)", "1", "2^(10^400-10^400)", "error",
		"(10^400-10^400)^2", "error", "(-10^400)^-1", "0", "0^2", "0", "0^(10^400)", "0"])
}
Test("template calculator: powers past what a number holds (template-calculator)", _TCL_InfinitePowers)

_TCL_Malformed() {
	for Expression in ["", "  ", "2(3)", "(2", "2)", "2+", "*2", "2..3", "2.", "1,2", "round(1,2)", "round()", "min()",
			"foo(1)", "round 1", "ROUND(2)", "round", "2+*3", "2^", "2^*3", "-", "2x", "min(1,)", "min(1;2)", "min(1", "()",
			"2*", "(1+)", "abs(+)", "1e3"]
		AssertEqual("malformed", _TCL_Result(Expression), "{calc:" . Expression . "} is refused as it loads")
}
Test("template calculator: a malformed expression is refused as the template loads (template-calculator)",
	_TCL_Malformed)
