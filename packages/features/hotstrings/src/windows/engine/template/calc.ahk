; hotstrings/engine/template/calc.ahk

; ==============================================================================
; MODULE: Hotstring Template Calculator
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/calc.lua: the
; `calc` template variable, a safe arithmetic evaluator parsed into a tree and
; walked, never handed to a host evaluator. Numbers, `+ - * / % ^`, unary signs,
; parentheses and the functions round, floor, ceil, abs, min, max and sqrt.
;
; FEATURES & RATIONALE:
; 1. The syntax is checked when the template loads; division by zero, a root of
;    a negative number or a non-finite result is the `calc_error` refusal when
;    it runs.
; 2. Every value is a Float, as in Lua (`tonumber(...) + 0.0`): AutoHotkey's
;    integers would wrap at 2^63, and its Floor and Ceil return integers, so
;    the rounding helpers below keep the double.
; 3. AutoHotkey's ** throws where C's pow returns NaN or infinity (a negative
;    base with a fractional exponent, zero to a negative power); _HsTplPow
;    returns what pow returns, so the final check refuses what Lua refuses.
; 4. The result is rounded to ten decimals and printed without trailing zeros,
;    with fifteen significant digits at most: past them the decimals are the
;    noise of the binary form. The same text as Lua and JavaScript.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0

; The decimals the result keeps, as a scale.
global HSTPL_CALC_DECIMALS_SCALE := 1e10
global HSTPL_CALC_DECIMALS := 10
; The digits a double holds faithfully.
global HSTPL_CALC_SIGNIFICANT_DIGITS := 15
; Doubles at or above this magnitude are integral.
global HSTPL_CALC_INTEGRAL_FLOOR := 9007199254740992.0





; ==========================
; ==========================
; ======= 1/ Numbers =======
; ==========================
; ==========================

; Positive infinity.
_HsTplInfinity() {
	static Value := 1e308 * 10.0
	return Value
}

_HsTplIsNaN(Value) {
	return Value != Value
}

_HsTplIsInfinite(Value) {
	return Value == Value && Abs(Value) == _HsTplInfinity()
}

; Lua's math.floor on a double, as a double.
_HsTplFloorF(Value) {
	if (_HsTplIsNaN(Value) || Abs(Value) >= HSTPL_CALC_INTEGRAL_FLOOR)
		return Value
	return Float(Floor(Value))
}

; Lua's math.ceil on a double, as a double.
_HsTplCeilF(Value) {
	if (_HsTplIsNaN(Value) || Abs(Value) >= HSTPL_CALC_INTEGRAL_FLOOR)
		return Value
	return Float(Ceil(Value))
}

; C's pow, where AutoHotkey's ** would throw.
_HsTplPow(Left, Right) {
	if (Right == 0)
		return 1.0
	if (Left == 1)
		return 1.0
	if (_HsTplIsNaN(Left) || _HsTplIsNaN(Right))
		return _HsTplInfinity() - _HsTplInfinity()
	if _HsTplIsInfinite(Right) {
		Magnitude := Abs(Left)
		if (Magnitude == 1)
			return 1.0
		return ((Magnitude > 1) == (Right > 0)) ? _HsTplInfinity() : 0.0
	}
	if (Left == 0 && Right < 0)
		return _HsTplInfinity()
	if (Left < 0 && _HsTplFloorF(Right) != Right) {
		if _HsTplIsInfinite(Left)
			return Right > 0 ? _HsTplInfinity() : 0.0
		return _HsTplInfinity() - _HsTplInfinity()
	}
	return Float(Left ** Right)
}





; =========================
; =========================
; ======= 2/ Parser =======
; =========================
; =========================

; The argument count of each function; 0 accepts one or more.
_HsTplCalcFunctions() {
	static Functions := Map("round", 1, "floor", 1, "ceil", 1, "abs", 1, "sqrt", 1, "min", 0, "max", 0)
	return Functions
}

; Whether a character is one of a set of operators ("" never is).
_HsTplCalcIsOperator(Character, Operators) {
	return Character != "" && InStr(Operators, Character, true)
}

_HsTplCalcPeek(Parser) {
	return SubStr(Parser.Source, Parser.Index, 1)
}

_HsTplCalcAtom(Parser) {
	Character := _HsTplCalcPeek(Parser)
	if (Character == "(") {
		Parser.Index += 1
		Inner := _HsTplCalcSum(Parser)
		if (!IsObject(Inner) || _HsTplCalcPeek(Parser) != ")")
			return ""
		Parser.Index += 1
		return Inner
	}
	Literal := ""
	if RegExMatch(Parser.Source, "\G[0-9]+\.?[0-9]*", &Found, Parser.Index)
		Literal := Found[0]
	else if RegExMatch(Parser.Source, "\G\.[0-9]+", &Found, Parser.Index)
		Literal := Found[0]
	if (Literal != "" && SubStr(Literal, -1) != ".") {
		Parser.Index += StrLen(Literal)
		return { t: "number", value: Float(Literal) }
	}
	if !RegExMatch(Parser.Source, "\G[A-Za-z]+", &Found, Parser.Index)
		return ""
	Name := Found[0]
	Functions := _HsTplCalcFunctions()
	if (!Functions.Has(Name) || SubStr(Parser.Source, Parser.Index + StrLen(Name), 1) != "(")
		return ""
	Parser.Index += StrLen(Name) + 1
	Arguments := []
	Loop {
		Argument := _HsTplCalcSum(Parser)
		if !IsObject(Argument)
			return ""
		Arguments.Push(Argument)
		Separator := _HsTplCalcPeek(Parser)
		Parser.Index += 1
		if (Separator != "," && Separator != ")")
			return ""
	} until (Separator == ")")
	if (Functions[Name] > 0 && Arguments.Length != Functions[Name])
		return ""
	return { t: "call", name: Name, arguments: Arguments }
}

_HsTplCalcPower(Parser) {
	Base := _HsTplCalcAtom(Parser)
	if !IsObject(Base)
		return ""
	if (_HsTplCalcPeek(Parser) == "^") {
		Parser.Index += 1
		Exponent := _HsTplCalcUnary(Parser)
		if !IsObject(Exponent)
			return ""
		return { t: "binary", op: "^", left: Base, right: Exponent }
	}
	return Base
}

_HsTplCalcUnary(Parser) {
	Character := _HsTplCalcPeek(Parser)
	if (Character == "-" || Character == "+") {
		Parser.Index += 1
		Operand := _HsTplCalcUnary(Parser)
		if !IsObject(Operand)
			return ""
		if (Character == "+")
			return Operand
		return { t: "negate", operand: Operand }
	}
	return _HsTplCalcPower(Parser)
}

_HsTplCalcProduct(Parser) {
	Left := _HsTplCalcUnary(Parser)
	while (IsObject(Left) && _HsTplCalcIsOperator(Operator := _HsTplCalcPeek(Parser), "*/%")) {
		Parser.Index += 1
		Right := _HsTplCalcUnary(Parser)
		if !IsObject(Right)
			return ""
		Left := { t: "binary", op: Operator, left: Left, right: Right }
	}
	return Left
}

_HsTplCalcSum(Parser) {
	Left := _HsTplCalcProduct(Parser)
	while (IsObject(Left) && _HsTplCalcIsOperator(Operator := _HsTplCalcPeek(Parser), "+-")) {
		Parser.Index += 1
		Right := _HsTplCalcProduct(Parser)
		if !IsObject(Right)
			return ""
		Left := { t: "binary", op: Operator, left: Left, right: Right }
	}
	return Left
}

; Parses an expression into a tree.
; @param {String} Source
; @returns {Object|String} The tree, or "" when the expression is malformed.
HsTplCalcParse(Source) {
	Parser := { Source: RegExReplace(Source, "[ \t\n\x0B\f\r]+"), Index: 1 }
	if (Parser.Source == "")
		return ""
	Tree := _HsTplCalcSum(Parser)
	if (!IsObject(Tree) || Parser.Index <= StrLen(Parser.Source))
		return ""
	return Tree
}





; =============================
; =============================
; ======= 3/ Evaluation =======
; =============================
; =============================

; Evaluates a tree to a Float; "" on an arithmetic error.
_HsTplCalcEvaluate(Node) {
	Kind := Node.t
	if (Kind == "number")
		return Node.value
	if (Kind == "negate") {
		Value := _HsTplCalcEvaluate(Node.operand)
		return Value is Float ? -Value : ""
	}
	if (Kind == "call") {
		Values := []
		for Argument in Node.arguments {
			Value := _HsTplCalcEvaluate(Argument)
			if !(Value is Float)
				return ""
			Values.Push(Value)
		}
		Name := Node.name
		if (Name == "round")
			return _HsTplFloorF(Values[1] + 0.5)
		if (Name == "floor")
			return _HsTplFloorF(Values[1])
		if (Name == "ceil")
			return _HsTplCeilF(Values[1])
		if (Name == "abs")
			return Abs(Values[1])
		if (Name == "sqrt")
			return Values[1] >= 0 ? Sqrt(Values[1]) : ""
		Best := Values[1]
		Index := 2
		while (Index <= Values.Length) {
			if (Name == "min" && Values[Index] < Best)
				Best := Values[Index]
			if (Name == "max" && Values[Index] > Best)
				Best := Values[Index]
			Index += 1
		}
		return Best
	}
	Left := _HsTplCalcEvaluate(Node.left)
	Right := _HsTplCalcEvaluate(Node.right)
	if !(Left is Float && Right is Float)
		return ""
	Operator := Node.op
	if (Operator == "+")
		return Left + Right
	if (Operator == "-")
		return Left - Right
	if (Operator == "*")
		return Left * Right
	if (Operator == "^")
		return _HsTplPow(Left, Right)
	if (Right == 0)
		return ""
	if (Operator == "/")
		return Left / Right
	return Mod(Left, Right)
}

; Prints a number: ten decimals and fifteen significant digits at most, no
; trailing zeros, no exponent. Below
; IntegerMax (the registry's limits.calc_integer_max) an integral result prints
; without decimals.
_HsTplCalcFormat(Value, IntegerMax) {
	; A double that large holds no decimals, and rounding them would only blur it.
	Rounded := Value
	if (Abs(Value) < HSTPL_CALC_INTEGRAL_FLOOR)
		Rounded := _HsTplFloorF(Value * HSTPL_CALC_DECIMALS_SCALE + 0.5) / HSTPL_CALC_DECIMALS_SCALE
	if (Rounded == 0)
		return "0"
	if (Rounded == _HsTplFloorF(Rounded) && Abs(Rounded) < IntegerMax)
		return Format("{:.0f}", Rounded)
	IntegerDigits := StrLen(Format("{:.0f}", _HsTplFloorF(Abs(Rounded))))
	Decimals := Max(0, Min(HSTPL_CALC_DECIMALS, HSTPL_CALC_SIGNIFICANT_DIGITS - IntegerDigits))
	Text := Format("{:." . Decimals . "f}", Rounded)
	if (Decimals == 0)
		return Text
	return RegExReplace(RegExReplace(Text, "0+\z"), "\.\z")
}

; Evaluates a parsed expression to its printed result.
; @param {Object} Tree From HsTplCalcParse.
; @param {Number} IntegerMax The registry's limits.calc_integer_max.
; @returns {String} The result, or "" on an arithmetic error or a non-finite result.
HsTplCalcRun(Tree, IntegerMax) {
	Value := _HsTplCalcEvaluate(Tree)
	if (!(Value is Float) || _HsTplIsNaN(Value) || _HsTplIsInfinite(Value))
		return ""
	return _HsTplCalcFormat(Value, IntegerMax)
}
