; hotstrings/engine/expander/typed_sum.ahk

; ==============================================================================
; MODULE: Typed Sum
; DESCRIPTION:
; The result of a sum when « = » ends it: « 12 + 30 = » gives « 42 ».
; hotstrings.typed_sums says whether a bubble offers it until Tab types it, or
; whether it writes itself. The rule is a port of common/hotstrings/engine/matcher/answers/typed_sum.lua,
; held to the same vectors, common/tests/corpus/hotstrings/typed_sum.cases.json.
;
; FEATURES & RATIONALE:
; 1. Numbers, + − × ÷ and their look-alikes, powers, factorials, parentheses,
;    percents, functions and π, in their usual order: « 80 + 10 % » is 88, as on a
;    pocket calculator.
; 2. What only looks like a sum gives nothing: a date, a time, a version, « f(2) = »,
;    « 5 != », a lone number, a division by zero, both a comma and a point.
; 3. The text before « = » is cut into tokens, then read by descent. A letter belongs
;    to a sum only as the name of a function, a constant, an exponent, or as an « x »
;    between two numbers.
; 4. The result is computed in doubles, then rounded to twelve significant digits
;    and written without an exponent; a result longer than twice that is not
;    written.
; 5. The text before the caret is the hotstring engine's buffer: the result is a
;    transient hotstring Spec that retypes « = » and the result through the
;    dispatcher, so the pause, hotstrings.disabled_apps, password fields and the
;    Backspace undo (which gives « = » back) apply as to any expansion.
; 6. Offered, it takes the bubble and the Tab of the word completion
;    (local_offer.ahk), and the same dispatch types it.
; 7. Off costs one comparison per « = ».
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\local_offer.ahk
#Include %A_LineFile%\..\answer_modes.ahk
#Include %A_LineFile%\..\quick_answers.ahk

; The largest magnitude a number or a step of the sum may reach, Swift Decimal's 38
; digits, as typed_sum.lua.
global TYPED_SUM_LARGEST := 1e38

; Below this, a sine or a cosine is the zero its angle stands for.
global TYPED_SUM_NEAR_ZERO := 1e-14

; What typed_sum.json holds, once checked (common/hotstrings/data/typed_sum.json, shared
; with macOS and Linux): { Languages: the ones that write a decimal comma, Names: name
; of a function -> function }. The language is hotstrings.typography.language, the one
; setting that already says which language the user writes in (magic_key_space.ahk reads
; it for French spacing too); the UI language says what the menus speak.
global _TypedSumData := ""

; A failure the sum gives nothing for: a sign out of place, a division by zero.
class TypedSumNoSum extends Error {
}

_TypedSum_Fail() {
	throw TypedSumNoSum()
}





; ==============================
; ==============================
; ======= 1/ Characters ========
; ==============================
; ==============================

; What every port computes with, the « rule » of typed_sum.json: its limits, its
; constants, its signs and its superscripts. Map keys are case-sensitive.
_TypedSum_Rule(Name) {
	global _SharedDir
	static Rule := JsonParse(FileRead(_SharedDir . "\hotstrings\data\typed_sum.json", "UTF-8"))["rule"]
	return Rule[Name]
}

; The signs of a sum, each look-alike under the one the parser knows.
_TypedSum_Operators() => _TypedSum_Rule("signs")

; What follows a value at once, never on its own: « 5² ».
_TypedSum_Superscripts() => _TypedSum_Rule("superscripts")

; The space characters (Java's Character.isSpaceChar): U+0020 and the no-break and
; typographic spaces a French text holds, and the tab (the phones' Swift rule).
_TypedSum_Spaces() {
	static Spaces := 0
	if !IsObject(Spaces) {
		Spaces := Map(" ", true, "`t", true, Chr(0xA0), true, Chr(0x1680), true, Chr(0x2028), true, Chr(0x2029), true,
			Chr(0x202F), true, Chr(0x205F), true, Chr(0x3000), true)
		loop 11
			Spaces[Chr(0x2000 + A_Index - 1)] := true
	}
	return Spaces
}

_TypedSum_IsSpace(Char) => _TypedSum_Spaces().Has(Char)

_TypedSum_IsMark(Char) => Char == "." || Char == ","

_TypedSum_IsDigit(Char) => StrLen(Char) == 1 && Ord(Char) >= 0x30 && Ord(Char) <= 0x39

; The parser's sign for this character, "" for none.
_TypedSum_Operator(Char) => _TypedSum_Operators().Get(Char, "")

; The character at an index, "" outside the text.
_TypedSum_At(Chars, Index) => Index >= 1 && Index <= Chars.Length ? Chars[Index] : ""

; Whether a letter: a character past ASCII is one unless it is a sign or a space.
_TypedSum_IsLetter(Char) {
	if (Char == "" || _TypedSum_IsSpace(Char) || _TypedSum_Operator(Char) != "")
		return false
	Code := Ord(Char)
	if (Code < 0x80)
		return (Code >= 0x41 && Code <= 0x5A) || (Code >= 0x61 && Code <= 0x7A)
	; U+2000 to U+2FFF and U+3000 to U+303F hold punctuation, arrows and symbols;
	; U+0080 to U+00BF the Latin-1 signs, « » ° and their kind.
	return !((Code >= 0x2000 && Code <= 0x2FFF) || (Code >= 0x3000 && Code <= 0x303F) || Code <= 0xBF)
}

; Whether this character ends a value, so that a sign may follow it at once.
_TypedSum_EndsValue(Char) {
	return _TypedSum_IsDigit(Char) || Char == ")" || Char == "π" || Char == "!" || Char == "°"
		|| _TypedSum_Superscripts().Has(Char)
}

; Whether a character is one String.trim takes away: a control or the space.
_TypedSum_IsTrimmed(Char) => Ord(Char) <= 0x20

; The characters of a text, a character outside the BMP as one.
_TypedSum_Chars(Text) {
	Chars := []
	Index := 1
	while Index <= StrLen(Text) {
		Code := Ord(SubStr(Text, Index, 1))
		Units := (Code >= 0xD800 && Code <= 0xDBFF && Index < StrLen(Text)) ? 2 : 1
		Chars.Push(SubStr(Text, Index, Units))
		Index += Units
	}
	return Chars
}

; The index of the next character that is no space, from At on, by Step.
_TypedSum_PastSpaces(Chars, At, Step) {
	while _TypedSum_IsSpace(_TypedSum_At(Chars, At))
		At += Step
	return At
}

_TypedSum_Text(Chars, First, Last) {
	Text := ""
	loop Last - First + 1
		Text .= Chars[First + A_Index - 1]
	return Text
}





; =========================
; =========================
; ======= 2/ Words ========
; =========================
; =========================

; Whether a constant written in letters ends at At: « pi x 2 ».
_TypedSum_EndsConstant(Chars, At) {
	First := At
	while _TypedSum_IsLetter(_TypedSum_At(Chars, First))
		First -= 1
	Word := _TypedSum_Text(Chars, First + 1, At)
	return Word == "e" || StrLower(Word) == "pi"
}

; Whether the « x » at At stands between two numbers.
_TypedSum_IsTimes(Chars, At) {
	Before := _TypedSum_PastSpaces(Chars, At - 1, -1)
	After := _TypedSum_At(Chars, _TypedSum_PastSpaces(Chars, At + 1, 1))
	if !(_TypedSum_EndsValue(_TypedSum_At(Chars, Before)) || _TypedSum_EndsConstant(Chars, Before))
		return false
	return _TypedSum_IsDigit(After) || _TypedSum_IsMark(After) || _TypedSum_IsLetter(After) || After == "(" || After == "√"
		|| After == "π" || _TypedSum_Operator(After) == "-"
}

; Whether the « e » at At is the exponent of the number it touches: « 1e3 », « 1,5E-3 ».
_TypedSum_IsExponent(Chars, At) {
	if !_TypedSum_IsDigit(_TypedSum_At(Chars, At - 1))
		return false
	Sign := _TypedSum_Operator(_TypedSum_At(Chars, At + 1))
	return _TypedSum_IsDigit(_TypedSum_At(Chars, Sign == "-" || Sign == "+" ? At + 2 : At + 1))
}

; The function a word names, "" for none.
_TypedSum_Function(Word, Names) => Names.Get(StrLower(Word), "")

; What the run of letters from First to Last is in a sum: Kind is "exponent", "times",
; "function" or "constant", "" for a word of the text; Name the function or constant.
_TypedSum_Word(Chars, First, Last, Names) {
	Word := _TypedSum_Text(Chars, First, Last), Lower := StrLower(Word)
	if (Lower == "e" && _TypedSum_IsExponent(Chars, First))
		return { Kind: "exponent", Name: "" }
	if (Word == "x")
		return { Kind: _TypedSum_IsTimes(Chars, First) ? "times" : "", Name: "" }
	After := _TypedSum_At(Chars, Last + 1)
	if (After == "(") {
		Name := _TypedSum_Function(Word, Names)
		return { Kind: Name == "" ? "" : "function", Name: Name }
	}
	if (!_TypedSum_IsDigit(After) && Lower == "pi")
		return { Kind: "constant", Name: "pi" }
	; « 2e » is « second » in French, and « E » is any capital.
	if (!_TypedSum_IsDigit(After) && Word == "e" && !_TypedSum_EndsValue(_TypedSum_At(Chars, First - 1)))
		return { Kind: "constant", Name: "e" }
	return { Kind: "", Name: "" }
}

; Where the sum that ends at Finish begins, 0 when a name or a number stands right
; before it.
_TypedSum_Start(Chars, Finish, Names) {
	At := Finish, Depth := 0
	while At > 0 {
		Char := Chars[At]
		if _TypedSum_IsLetter(Char) {
			First := At
			while _TypedSum_IsLetter(_TypedSum_At(Chars, First - 1))
				First -= 1
			if (_TypedSum_Word(Chars, First, At, Names).Kind == "") {
				; An « x » that multiplies nothing is an unknown: « 2x + 3 = ».
				if (First == At && Char == "x")
					return 0
				; « sin (3+4) » and « 5 min (3+4) » are no functions, and no sum either.
				if (_TypedSum_Function(_TypedSum_Text(Chars, First, At), Names) != ""
						&& _TypedSum_At(Chars, _TypedSum_PastSpaces(Chars, At + 1, 1)) == "(")
					return 0
				break
			}
			At := First
		} else if (Char == ")")
			Depth += 1
		else if (Char == "(")
			Depth -= 1
		else if (Char == ";") {
			if (Depth <= 0)
				break
		} else if (_TypedSum_Superscripts().Has(Char) || Char == "!" || Char == "°") {
			if !_TypedSum_EndsValue(_TypedSum_At(Chars, At - 1))
				break
		} else if !(_TypedSum_IsDigit(Char) || _TypedSum_IsSpace(Char) || _TypedSum_IsMark(Char)
				|| _TypedSum_Operator(Char) != "")
			break
		At -= 1
	}
	From := At + 1
	; What opens the text before a sum: « Total : 12 + 3 = », the dash of a list. A comma
	; or a point at once before a digit is that number's: « .5 + 1 = ».
	while From <= Finish {
		Char := Chars[From]
		Apart := From < Finish && _TypedSum_IsSpace(Chars[From + 1])
		if !(_TypedSum_IsSpace(Char) || Char == ":" || Char == ")"
				|| (Apart && (_TypedSum_IsMark(Char) || _TypedSum_Operator(Char) == "-")))
			break
		From += 1
	}
	Before := _TypedSum_At(Chars, From - 1)
	if (Before == "_" || _TypedSum_IsDigit(Before) || _TypedSum_IsLetter(Before) || _TypedSum_Superscripts().Has(Before))
		return 0
	; A lone « e » after a word is a letter of the text, not 2.718…
	if (_TypedSum_At(Chars, From) == "e" && _TypedSum_IsLetter(_TypedSum_At(Chars, _TypedSum_PastSpaces(Chars, From - 1, -1))))
		return 0
	return From
}





; ==========================
; ==========================
; ======= 3/ Tokens ========
; ==========================
; ==========================

; Cuts the text of a sum into Tokens, { Kind, Value or Name, Digits: the digits of a
; whole number, Colon, Tight: no space before }. HasComma and HasPoint: the decimal
; marks it holds.
class _TypedSumLexer {
	__New(Chars, From, Finish, DecimalComma, Names) {
		this.Chars := Chars
		this.At := From
		this.Finish := Finish
		this.DecimalComma := DecimalComma
		this.Names := Names
		this.Tokens := []
		this.HasComma := false
		this.HasPoint := false
		; For each open parenthesis, whether it is one of min, max or round.
		this.Calls := []
		this.Semicolon := false
		loop Finish - From + 1 {
			if (Chars[From + A_Index - 1] == ";")
				this.Semicolon := true
		}
		this.Read()
	}

	Char(Step := 0) => _TypedSum_At(this.Chars, this.At + Step)

	; Inside min, max and round a comma parts the arguments when a space follows it or
	; where the language writes a point; with a semicolon it never does.
	IsPart() {
		return this.Char() == "," && this.Calls.Length > 0 && this.Calls[this.Calls.Length] && !this.Semicolon
			&& (!this.DecimalComma || _TypedSum_IsSpace(this.Char(1)))
	}

	Read() {
		Tight := true
		while this.At <= this.Finish {
			if _TypedSum_IsSpace(this.Char()) {
				this.At += 1, Tight := false
				continue
			}
			Token := this.Next()
			if (Token.Kind == "(") {
				Before := this.Tokens.Length ? this.Tokens[this.Tokens.Length] : { Kind: "" }
				this.Calls.Push(Before.Kind == "function" && (Before.Name == "min" || Before.Name == "max" || Before.Name == "round"))
			} else if (Token.Kind == ")" && this.Calls.Length > 0)
				this.Calls.Pop()
			Token.Tight := Tight, Tight := true
			this.Tokens.Push(Token)
		}
	}

	Next() {
		Char := this.Char()
		if _TypedSum_IsDigit(Char) || (_TypedSum_IsMark(Char) && _TypedSum_IsDigit(this.Char(1)) && !this.IsPart())
			return this.Number()
		if _TypedSum_Superscripts().Has(Char)
			return this.Superscript()
		if _TypedSum_IsLetter(Char)
			return this.Word()
		if (Char == ";" || this.IsPart())
			Kind := ";"
		else if (Char == "*" && this.Char(1) == "*")
			Kind := "^", this.At += 1
		else if (Char == "!" || Char == "°") {
			; « 5 != » compares, in every programming language.
			if (Char == "!" && this.At == this.Finish)
				_TypedSum_Fail()
			Kind := Char
		} else
			Kind := _TypedSum_Operator(Char)
		if (Kind == "")
			_TypedSum_Fail()
		this.At += 1
		return { Kind: Kind, Colon: Char == ":" }
	}

	; Reads a run of digits, with the thousands a space parts: a group after a space
	; holds three digits, the ones before it three at most.
	Digits() {
		Digits := "", Group := 0
		loop {
			if _TypedSum_IsDigit(this.Char()) {
				Digits .= this.Char()
				Group += 1, this.At += 1
			} else if (_TypedSum_IsSpace(this.Char()) && Group > 0 && Group <= 3 && _TypedSum_IsDigit(this.Char(1))
					&& _TypedSum_IsDigit(this.Char(2)) && _TypedSum_IsDigit(this.Char(3)) && !_TypedSum_IsDigit(this.Char(4)))
				Group := 0, this.At += 1
			else
				return Digits
		}
	}

	Mark() {
		if (this.Char() == ",")
			this.HasComma := true
		else
			this.HasPoint := true
		this.At += 1
	}

	Number() {
		global TYPED_SUM_LARGEST
		Text := this.Digits(), Whole := StrLen(Text)
		if (_TypedSum_IsMark(this.Char()) && !this.IsPart()) {
			if _TypedSum_IsDigit(this.Char(1)) {
				this.Mark()
				Text := (Text == "" ? "0" : Text) . "." . this.Digits(), Whole := 0
			} else if !_TypedSum_IsSpace(this.Char(1)) {
				this.Mark()
				Whole := 0
			}
		}
		if (StrLower(this.Char()) == "e" && _TypedSum_IsExponent(this.Chars, this.At)) {
			this.At += 1, Whole := 0
			Exponent := "", First := this.At
			if !_TypedSum_IsDigit(this.Char())
				Exponent := _TypedSum_Operator(this.Char()), this.At += 1
			while _TypedSum_IsDigit(this.Char())
				Exponent .= this.Char(), this.At += 1
			; Longer, it is past TYPED_SUM_LARGEST: its sign is one character more.
			if (this.At - First > 1 + _TypedSum_Rule("exponent_digits"))
				_TypedSum_Fail()
			; An exponent is read by the conversion only after a decimal point.
			Text .= (InStr(Text, ".") ? "" : ".0") . "e" . Exponent
		}
		Value := Float(Text)
		; « 1e-400 » is too small for a double, and no zero.
		if (Value >= TYPED_SUM_LARGEST || (Value == 0 && Trim(StrSplit(Text, "e")[1], "0.") != ""))
			_TypedSum_Fail()
		return { Kind: "number", Value: Value, Digits: Whole }
	}

	; Several superscripts are one exponent.
	Superscript() {
		Text := ""
		while _TypedSum_Superscripts().Has(this.Char())
			Text .= _TypedSum_Superscripts()[this.Char()], this.At += 1
		if !IsInteger(Text)
			_TypedSum_Fail()
		return { Kind: "superscript", Value: Float(Text) }
	}

	Word() {
		Last := this.At
		while _TypedSum_IsLetter(_TypedSum_At(this.Chars, Last + 1))
			Last += 1
		Word := _TypedSum_Word(this.Chars, this.At, Last, this.Names)
		if (Word.Kind != "times" && Word.Kind != "function" && Word.Kind != "constant")
			_TypedSum_Fail()
		this.At := Last + 1
		return Word.Kind == "times" ? { Kind: "*", Colon: false } : Word
	}
}

; Whether a date or a time begins at this token: « 31/12/2026 », « 2026-12-31 »,
; « 12:30 ». Three numbers parted by dashes are one only when one is a year.
_TypedSum_IsMoment(Tokens, At) {
	Digits(Index) => Index <= Tokens.Length && Tokens[Index].Kind == "number" ? Tokens[Index].Digits : 0
	IsTight(Count) {
		loop Count - 1 {
			if (At + A_Index > Tokens.Length || !Tokens[At + A_Index].Tight)
				return false
		}
		return true
	}
	First := Digits(At), Second := Digits(At + 2)
	if (First == 0 || Second == 0 || !IsTight(3))
		return false
	Sign := Tokens[At + 1]
	if (Sign.Kind != "/" && Sign.Kind != "-")
		return false
	if Sign.Colon
		return First <= 2 && Second == 2
	Third := Digits(At + 4)
	if (Third == 0 || Tokens[At + 3].Kind != Sign.Kind || !IsTight(5) || Second > 2)
		return false
	return (First == 4 && Third <= 2) || (First <= 2 && Third == 4) || (Sign.Kind == "/" && First <= 2 && Third == 2)
}





; =============================
; =============================
; ======= 4/ Functions ========
; =============================
; =============================

_TypedSum_Bounded(Value) {
	global TYPED_SUM_LARGEST
	if !(Abs(Value) < TYPED_SUM_LARGEST)
		_TypedSum_Fail()
	return Value
}

; The sum of two terms, without what is left past the precision of the larger one:
; « 0.1 + 0.2 - 0.3 » is 0 and « 1000000.1 - 1000000 » is 0.1.
_TypedSum_Settled(Value, Other) {
	Total := Value + Other, Largest := Max(Abs(Value), Abs(Other))
	if (Largest == 0)
		return Total
	Decimals := _TypedSum_Rule("certain_digits") - 1 - Floor(Log(Largest))
	if (Decimals <= 0)
		return Total
	return Float(Format("{:." . Min(Decimals, 2 * _TypedSum_Rule("digits") + _TypedSum_Rule("certain_digits")) . "f}", Total))
}

_TypedSum_Power(Base, Exponent) {
	; 0^0 has no value, a root of a negative number none here.
	if (Base == 0 && Exponent <= 0) || (Base < 0 && Exponent != Floor(Exponent))
		_TypedSum_Fail()
	Value := _TypedSum_Bounded(Base ** Exponent)
	; Too small for a double.
	if (Value == 0 && Base != 0)
		_TypedSum_Fail()
	return Value
}

_TypedSum_Factorial(Value) {
	if (Value < 0 || Value != Floor(Value) || Value > _TypedSum_Rule("most_factorial"))
		_TypedSum_Fail()
	Product := 1.0
	loop Integer(Value)
		Product *= A_Index
	return _TypedSum_Bounded(Product)
}

; A sine or a cosine, its zeros exact.
_TypedSum_Wave(Value) {
	global TYPED_SUM_NEAR_ZERO
	return Abs(Value) < TYPED_SUM_NEAR_ZERO ? 0.0 : Value
}

_TypedSum_Tangent(Angle) {
	Cosine := _TypedSum_Wave(Cos(Angle))
	if (Cosine == 0)
		_TypedSum_Fail()
	return _TypedSum_Wave(Sin(Angle)) / Cosine
}

; The value rounded to Places decimals, a half away from zero.
_TypedSum_Rounded(Value, Places) {
	if (Places < 0 || Places > _TypedSum_Rule("digits") || Places != Floor(Places))
		_TypedSum_Fail()
	Scale := 10.0 ** Places
	Certain := Float(Format("{:." . (_TypedSum_Rule("certain_digits") - 1) . "e}", Abs(Value) * Scale))
	; Floor answers an integer, which wraps around past 2^63: such a value is whole.
	Size := Certain < 1e15 ? Floor(Certain + 0.5) / Scale : Certain / Scale
	return Value < 0 ? -Size : Size
}

; What each function computes from its arguments.
_TypedSum_Functions() {
	static Functions := Map(
		"exp", (A) => A[1] < 100 ? Exp(A[1]) : _TypedSum_Fail(),
		"ln", (A) => A[1] > 0 ? Ln(A[1]) : _TypedSum_Fail(),
		"log", (A) => A[1] > 0 ? Log(A[1]) : _TypedSum_Fail(),
		"sqrt", (A) => A[1] >= 0 ? Sqrt(A[1]) : _TypedSum_Fail(),
		"sin", (A) => _TypedSum_Wave(Sin(A[1])),
		"cos", (A) => _TypedSum_Wave(Cos(A[1])),
		"tan", (A) => _TypedSum_Tangent(A[1]),
		"abs", (A) => Abs(A[1]),
		"round", (A) => _TypedSum_Rounded(A[1], A.Length > 1 ? A[2] : 0),
		"min", (A) => Min(A*),
		"max", (A) => Max(A*))
	return Functions
}

; The value of a function for its arguments. min and max take two at least:
; « 5 min(3) » is no minimum.
_TypedSum_Call(Name, A) {
	Count := A.Length
	if (Name == "min" || Name == "max" ? Count < 2 : Name == "round" ? Count > 2 : Count != 1)
		_TypedSum_Fail()
	if !_TypedSum_Functions().Has(Name)
		throw ValueError("typed_sum: no function is called " . Name)
	return _TypedSum_Functions()[Name](A)
}

; The functions of an angle, in radians unless « ° » is written.
_TypedSum_IsAngled(Name) => Name == "sin" || Name == "cos" || Name == "tan"





; =========================
; =========================
; ======= 5/ Parse ========
; =========================
; =========================

class _TypedSumParser {
	__New(Tokens) {
		this.Tokens := Tokens
		this.At := 1
		this.Angles := 0
		this.Worked := false
	}

	; The kind of the next token, "" after the last one.
	Kind() => this.At <= this.Tokens.Length ? this.Tokens[this.At].Kind : ""

	; Goes past the next token when it is of this kind.
	Take(Kind) {
		if (this.Kind() != Kind)
			return false
		this.At += 1
		return true
	}

	Call(Name) {
		this.Worked := true
		if !this.Take("(")
			_TypedSum_Fail()
		this.Angles += _TypedSum_IsAngled(Name)
		Arguments := [this.Terms()]
		while this.Take(";")
			Arguments.Push(this.Terms())
		if !this.Take(")")
			_TypedSum_Fail()
		this.Angles -= _TypedSum_IsAngled(Name)
		return _TypedSum_Bounded(_TypedSum_Call(Name, Arguments))
	}

	One() {
		Kind := this.Kind()
		if (Kind == "")
			_TypedSum_Fail()
		Token := this.Tokens[this.At]
		this.At += 1
		if (Kind == "number")
			return Token.Value
		if (Kind == "π")
			return Float(_TypedSum_Rule("pi"))
		if (Kind == "constant")
			return Float(_TypedSum_Rule(Token.Name))
		if (Kind == "function")
			return this.Call(Token.Name)
		if (Kind == "√") {
			this.Worked := true
			Value := this.One()
			; « √9! » is read in two ways.
			if (Value < 0 || this.Kind() == "!")
				_TypedSum_Fail()
			return Sqrt(Value)
		}
		if (Kind != "(")
			_TypedSum_Fail()
		Value := this.Terms()
		if !this.Take(")")
			_TypedSum_Fail()
		return Value
	}

	; One value and what touches it: « 5² », « 5! », « 30° ».
	Raised() {
		Value := this.One()
		if this.Take("superscript")
			this.Worked := true, Value := _TypedSum_Power(Value, this.Tokens[this.At - 1].Value)
		else if this.Take("!")
			this.Worked := true, Value := _TypedSum_Factorial(Value)
		else if this.Take("°") {
			; Outside a sine, « 20° » is a temperature.
			if (this.Angles == 0)
				_TypedSum_Fail()
			Value := Value * Float(_TypedSum_Rule("pi")) / 180
		}
		if !this.Take("^")
			return Value
		this.Worked := true
		return _TypedSum_Power(Value, this.Signed())
	}

	Signed() => this.Take("-") ? -this.Signed() : this.Raised()

	; Of: what a percent alone is taken from, "" for none: « 80 + 10 % » is 88.
	Percent(Value, Of) {
		if !this.Take("%")
			return Value
		this.Worked := true
		Part := Value / 100
		return Of == "" ? Part : _TypedSum_Bounded(Of * Part)
	}

	; Whether a product without its sign comes next: « 2(3+4) », « 2π ».
	IsImplicit(Divided) {
		switch this.Kind() {
			case "(", "π", "√", "constant", "function":
			default: return false
		}
		; « 6/2(1+2) » is 9 for some and 1 for others.
		if (!this.Tokens[this.At].Tight || Divided || this.Tokens[this.At - 1].Kind == "%")
			_TypedSum_Fail()
		return true
	}

	Factors(Of) {
		Value := this.Signed(), Alone := true, Divided := false
		loop {
			if this.Take("*")
				Value := _TypedSum_Bounded(Value * this.Percent(this.Signed(), ""))
			else if this.Take("/") {
				Divided := true
				Other := this.Percent(this.Signed(), "")
				if (Other == 0)
					_TypedSum_Fail()
				Value := _TypedSum_Bounded(Value / Other)
			} else if this.IsImplicit(Divided)
				Value := _TypedSum_Bounded(Value * this.Raised())
			else
				break
			this.Worked := true, Alone := false
		}
		return this.Percent(Value, Alone ? Of : "")
	}

	Terms() {
		Value := this.Factors("")
		while (this.Kind() == "+" || this.Kind() == "-") {
			IsPlus := this.Kind() == "+"
			this.At += 1
			this.Worked := true
			Other := this.Factors(Value)
			Value := _TypedSum_Bounded(_TypedSum_Settled(Value, IsPlus ? Other : -Other))
		}
		return Value
	}
}





; ==========================
; ==========================
; ======= 6/ Result ========
; ==========================
; ==========================

_TypedSum_Zeros(Count) {
	Zeros := ""
	loop Count
		Zeros .= "0"
	return Zeros
}

; The value rounded to the significant digits of the rule, written without an
; exponent and without trailing zeros, as Java's BigDecimal.toPlainString.
_TypedSum_Plain(Value) {
	if (Value == 0)
		return "0"
	Negative := Value < 0
	Formatted := Format("{:." . (_TypedSum_Rule("digits") - 1) . "e}", Abs(Value))
	if !RegExMatch(Formatted, "i)^(\d)\.?(\d*)e([-+]\d+)$", &Match)
		throw ValueError("typed_sum: unexpected exponent form " . Formatted)
	Digits := Match[1] . Match[2]
	Point := Integer(Match[3]) + 1
	if (Point <= 0)
		Text := "0." . _TypedSum_Zeros(-Point) . Digits
	else if (Point >= StrLen(Digits))
		Text := Digits . _TypedSum_Zeros(Point - StrLen(Digits))
	else
		Text := SubStr(Digits, 1, Point) . "." . SubStr(Digits, Point + 1)
	if InStr(Text, ".")
		Text := RTrim(RTrim(Text, "0"), ".")
	return (Negative ? "-" : "") . Text
}

; The value of a sum and its decimal marks; throws TypedSumNoSum when it is none.
_TypedSum_Evaluate(Chars, From, Finish, DecimalComma, Names, &HasComma, &HasPoint) {
	Lexer := _TypedSumLexer(Chars, From, Finish, DecimalComma, Names)
	HasComma := Lexer.HasComma, HasPoint := Lexer.HasPoint
	; Both: one of them parts the thousands, and nothing says which.
	if (HasComma && HasPoint)
		_TypedSum_Fail()
	loop Lexer.Tokens.Length {
		if _TypedSum_IsMoment(Lexer.Tokens, A_Index)
			_TypedSum_Fail()
	}
	Parser := _TypedSumParser(Lexer.Tokens)
	Value := Parser.Terms()
	if (Parser.At <= Lexer.Tokens.Length || !Parser.Worked)
		_TypedSum_Fail()
	return Value
}

/**
 * The result of the sum this text ends with, « = » included.
 * @param {String} Before The text up to the caret.
 * @param {Boolean} DecimalComma Whether the user's language parts decimals with a
 *   comma, used when the sum holds neither a comma nor a point.
 * @param {Map} Names Name of a function in lower case -> function, TypedSum_Data().Names.
 * @returns {String} The result, "" when the text ends with no sum.
 */
TypedSum_Of(Before, DecimalComma, Names) {
	if !(Before is String)
		throw TypeError("typed_sum: the text must be a string")
	if !(DecimalComma is Integer) || (DecimalComma != 0 && DecimalComma != 1)
		throw TypeError("typed_sum: DecimalComma must be a boolean")
	if !(Names is Map)
		throw TypeError("typed_sum: the names of the functions are missing")
	Chars := _TypedSum_Chars(Before)
	while Chars.Length > 0 && _TypedSum_IsTrimmed(Chars[Chars.Length])
		Chars.Pop()
	while Chars.Length > 0 && _TypedSum_IsTrimmed(Chars[1])
		Chars.RemoveAt(1)
	Finish := Chars.Length - 1
	if (Finish < 0 || Chars[Finish + 1] != "=")
		return ""
	From := _TypedSum_Start(Chars, Finish, Names)
	if (From == 0)
		return ""
	try Value := _TypedSum_Evaluate(Chars, From, Finish, DecimalComma, Names, &HasComma, &HasPoint)
	catch TypedSumNoSum
		return ""
	Result := _TypedSum_Plain(Value)
	if (StrLen(Result) > 2 * _TypedSum_Rule("digits"))
		return ""
	if (HasComma || (!HasPoint && DecimalComma))
		Result := StrReplace(Result, ".", ",")
	return Result
}

/**
 * What a computer types right after « = »: the result, after the same space as
 * stands before « = », so « 12 + 30 = » reads « 12 + 30 = 42 » and « 12+30= »
 * reads « 12+30=42 ».
 * @param {String} Before The text up to the caret, « = » included.
 * @param {Boolean} DecimalComma As in TypedSum_Of.
 * @param {Map} Names As in TypedSum_Of.
 * @returns {String} "" when the text ends with no sum.
 */
TypedSum_Written(Before, DecimalComma, Names) {
	Result := TypedSum_Of(Before, DecimalComma, Names)
	if (Result == "")
		return ""
	return _TypedSum_SpaceBefore(Before) . Result
}

; The space right before the last « = » of a text, "" for none.
_TypedSum_SpaceBefore(Before) {
	Chars := _TypedSum_Chars(Before)
	Equals := Chars.Length
	while Equals > 0 && Chars[Equals] != "="
		Equals -= 1
	Space := Equals > 1 ? Chars[Equals - 1] : ""
	return _TypedSum_IsSpace(Space) ? Space : ""
}





; ===============================
; ===============================
; ======= 7/ While typing =======
; ===============================
; ===============================

/**
 * The checked content of typed_sum.json.
 * @param {Object} Data Parsed common/hotstrings/data/typed_sum.json.
 * @returns {Object} { Languages: language code -> true, Names: name -> function }.
 */
TypedSum_NewData(Data) {
	if !(Data is Map) || Data.Get("schema_version", 0) != 1 || !(Data.Get("decimal_comma_languages", 0) is Array)
		throw ValueError("typed_sum: decimal_comma_languages is missing")
	Languages := Map(), Names := Map()
	for Language in Data["decimal_comma_languages"] {
		if !(Language is String) || Language = ""
			throw ValueError("typed_sum: a language must be a code")
		Languages[Language] := true
	}
	if !(Data.Get("functions", 0) is Map)
		throw ValueError("typed_sum: functions is missing")
	for Name in _TypedSum_Functions() {
		if !Data["functions"].Has(Name)
			throw ValueError("typed_sum: the function " . Name . " has no name")
	}
	if (Data["functions"].Count != _TypedSum_Functions().Count)
		throw ValueError("typed_sum: functions holds one this driver does not know")
	for Name, ByLanguage in Data["functions"] {
		for , Spellings in ByLanguage {
			for Spelling in Spellings {
				if (Names.Get(StrLower(Spelling), Name) != Name)
					throw ValueError("typed_sum: " . Spelling . " names two functions")
				Names[StrLower(Spelling)] := Name
			}
		}
	}
	return { Languages: Languages, Names: Names }
}

/**
 * The shipped languages and names, read once.
 * @returns {Object} As TypedSum_NewData.
 */
TypedSum_Data() {
	global _TypedSumData, _SharedDir
	if !_TypedSumData
		_TypedSumData := TypedSum_NewData(JsonParse(FileRead(_SharedDir . "\hotstrings\data\typed_sum.json", "UTF-8")))
	return _TypedSumData
}

/**
 * Whether the typography language parts decimals with a comma.
 * @returns {Boolean}
 */
TypedSum_DecimalComma() {
	return TypedSum_Data().Languages.Has(_TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE))
}

/**
 * The edit of the « = » just fed to the engine, as a transient hotstring Spec for
 * HSE_DispatchMatch: « = » is erased and typed again with the result after it, so
 * the Backspace undo gives back « = ». Where the result is only offered, the Spec is
 * kept for the bubble (section 8) and nothing is typed.
 * @param {String} Char The character typed, the end of HSE_Buffer.
 * @returns {Object|String} "" when nothing is typed now.
 */
TypedSum_Spec(Char) {
	global _TypedSumOffer
	; Any other character lets the result go.
	_TypedSumOffer.Asked := 0
	if (Char != "=")
		return ""
	Mode := "off"
	Spec := _TypedSum_SpecOf(Char, &Mode)
	if (Spec == "" || Mode == "write")
		return Spec
	_TypedSumOffer.Asked := { Spec: Spec, Buffer: HSE_Buffer }
	return ""
}

/**
 * What to write after the « = » a text ends with, as answers.lua: the answerers are
 * asked in their order, and the first that answers wins.
 * @param {String} Before The text up to the caret, « = » included.
 * @param {VarRef} Mode Set to the choice of the answerer that answers.
 * @param {VarRef} Variant Set to whose unit it read (quick_answers.ahk).
 * @returns {String} "" when nothing answers.
 */
Answers_After(Before, &Mode, &Variant) {
	static Answerers := Map(
		ConfigLeaf.TYPED_SUMS, (Text, *) => TypedSum_Written(Text, TypedSum_DecimalComma(), TypedSum_Data().Names),
		ConfigLeaf.QUICK_UNITS, Converted.Bind("units"),
		ConfigLeaf.QUICK_CURRENCIES, Converted.Bind("currencies"),
		ConfigLeaf.QUICK_TIMES, Converted.Bind("times"),
		ConfigLeaf.QUICK_DATES, Converted.Bind("dates"),
		ConfigLeaf.QUICK_NUMBERS, Converted.Bind("numbers"))
	Converted(Kind, Text, &Whose) {
		Language := _TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE)
		return QuickAnswers_Written(Text, TypedSum_DecimalComma(), QuickAnswers_Prepared(Language, Kind), &Whose)
	}
	Variant := ""
	Keys := HSE_AnswerModeKeys()
	; « 25/12/2027 - 01/03/2027 » is a sum to a calculator and two days to anyone.
	if QuickAnswers_HoldsDate(Before)
		Keys.InsertAt(1, ConfigLeaf.QUICK_DATES)
	for Key in Keys {
		Mode := HSE_AnswerModeCurrent(Key)
		if (Mode == "off")
			continue
		Written := Answerers[Key].Call(Before, &Variant)
		if (Written != "")
			return Written
	}
	return ""
}

; The edit that types the result after this « = », or "" where none belongs.
; @param Mode {VarRef} Set to the choice of the answerer that answers.
_TypedSum_SpecOf(Char, &Mode) {
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_PersonalOnly
	if (A_IsSuspended || QuietTyping_IsOn())
		return ""
	; hotstrings.personal_only_apps: only the user's own hotstrings run there.
	if (IsSet(HSE_PersonalOnly) && HSE_PersonalOnly)
		return ""
	; A buffer that starts inside unknown text may start inside a number: a letter
	; before it refuses a sum that would reach its first character.
	Before := (HSE_StartIsWordBoundary ? "" : "a") . HSE_Buffer
	Written := Answers_After(Before, &Mode, &Variant)
	if (Written == "")
		return ""
	LoggerDebug("HSE", "A typed sum gets its result ({1} characters).", StrLen(Written))
	return {
		Trigger: Char,
		Length: StrLen(Char),
		Star: true,
		InWord: true,
		CaseSensitive: true,
		TransientKind: MenuCommand.TYPED_SUMS,
		Replacement: Char . Written,
		OnlyText: true,
		FinalResult: false,
		KeepsUndo: true,
		IsPrivate: false,
		Category: MenuCommand.TYPED_SUMS,
		Section: "",
		Variant: Variant
	}
}





; ===========================
; ===========================
; ======= 8/ On Offer =======
; ===========================
; ===========================

; The result on offer (local_offer.ahk), and what the last « = » asked for:
; { Spec, Buffer = the text it ended }, 0 once anything else was typed.
global _TypedSumOffer := LocalOffer_NewHolder()
_TypedSumOffer.Asked := 0

/**
 * The preview row that offers the result of the sum just typed, or "". A hotstring
 * preview and an AI prediction on screen outrank it; the completion of a word never
 * meets it, no word ending with « = ».
 * @param {Integer} ContentGeneration The watcher's content generation the render read.
 * @param {Integer} InputGeneration The input-context generation it read.
 * @returns {Array|String} The rows for TooltipShow.
 */
TypedSumOffer_Items(ContentGeneration, InputGeneration) {
	global _TypedSumOffer, HSE_Buffer, HSE_PrivateAncestry
	Asked := _TypedSumOffer.Asked
	if (!IsObject(Asked) || Asked.Buffer !== HSE_Buffer || A_IsSuspended || HSE_PrivateAncestry != "")
		return ""
	if (IsSet(LLM_TooltipOwnsSurface) && LLM_TooltipOwnsSurface())
		return ""
	; The space the sum is written with is typed, not shown.
	Result := SubStr(Asked.Spec.Replacement, StrLen(Asked.Spec.Trigger) + 1)
	if _TypedSum_IsSpace(SubStr(Result, 1, 1))
		Result := SubStr(Result, 2)
	if (Asked.Spec.Variant != "")
		Result .= " (" . Asked.Spec.Variant . ")"
	return LocalOffer_Row(_TypedSumOffer, { Spec: Asked.Spec }, { Text: Result, Trigger: Asked.Spec.Trigger,
		Category: Asked.Spec.Category }, ContentGeneration, InputGeneration)
}

/**
 * Whether the result is on screen and still follows the text: Tab types it. Read by
 * a #HotIf, so it answers before the engine exists.
 * @returns {Boolean}
 */
TypedSumOffer_Visible() {
	global _TypedSumOffer
	return IsSet(_TypedSumOffer) && LocalOffer_IsVisible(_TypedSumOffer)
}

/**
 * Types the result on screen for the Tab press.
 * @returns {Boolean} True when the press is consumed.
 */
TypedSumOffer_TryAccept() {
	global _TypedSumOffer
	if !TypedSumOffer_Visible()
		return false
	Offer := LocalOffer_BeginAccept(_TypedSumOffer)
	_TypedSumOffer.Asked := 0
	return LocalOffer_Type(_TypedSumOffer, Offer.Spec, "SumAccept",
		() => LoggerDebug("HSE", "The result of a sum was taken ({1} characters).", StrLen(Offer.Spec.Replacement) - 1))
}
