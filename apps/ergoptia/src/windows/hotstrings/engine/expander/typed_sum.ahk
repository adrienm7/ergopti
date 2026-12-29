; hotstrings/engine/expander/typed_sum.ahk

; ==============================================================================
; MODULE: Typed Sum
; DESCRIPTION:
; Types the result of a sum right after its « = » (hotstrings.typed_sums_enabled):
; « 12 + 30 = » becomes « 12 + 30 = 42 », « 12+30= » becomes « 12+30=42 ». The rule
; is a port of _shared/hotstrings/engine/matcher/typed_sum.lua, held to the same vectors,
; _shared/tests/corpus/hotstrings/typed_sum_vectors.json.
;
; FEATURES & RATIONALE:
; 1. Numbers, + − × ÷ and their look-alikes, parentheses and percents, in their
;    usual order: « 80 + 10 % » is 88, as on a pocket calculator.
; 2. What only looks like a sum gives nothing: a date, a version, « f(2) = », a
;    lone number, a division by zero, both a comma and a point.
; 3. The result is computed in doubles, then rounded to twelve significant digits
;    and written without an exponent; a result longer than twice that is not
;    written.
; 4. The text before the caret is the hotstring engine's buffer: the result is a
;    transient hotstring Spec that retypes « = » and the result through the
;    dispatcher, so the pause, hotstrings.disabled_apps, password fields and the
;    Backspace undo (which gives « = » back) apply as to any expansion.
; 5. Off costs one comparison per « = ».
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk

; More digits than anyone reads at a glance.
global TYPED_SUM_DIGITS := 12

; The languages that write a decimal comma (_shared/hotstrings/data/typed_sum.json,
; shared with macOS and Linux), read once. The language is
; hotstrings.typography.language, the one setting that already says which language
; the user writes in (magic_key_space.ahk reads it for French spacing too); the UI
; language says what the menus speak, not what the text is written in.
global _TypedSumCommaLanguages := ""

; A failure the sum gives nothing for: a sign out of place, a division by zero.
class TypedSumNoSum extends Error {
}





; ==============================
; ==============================
; ======= 1/ Characters ========
; ==============================
; ==============================

; The signs of a sum. « x » is a times sign only between numbers, which the walk
; back ensures: what follows a letter is no sum. Map keys are case-sensitive.
_TypedSum_Plus() => Map("+", true)
_TypedSum_Minus() => Map("-", true, "−", true, "–", true)
_TypedSum_Times() => Map("*", true, "×", true, "x", true)
_TypedSum_Divide() => Map("/", true, "÷", true, ":", true)

; The other characters a sum may hold.
_TypedSum_Parts() => Map(".", true, ",", true, "(", true, ")", true, "%", true)

; What opens the text before a sum: « Total : 12 + 3 = », a list's dash.
_TypedSum_Openers() => Map(":", true, ",", true, ".", true, ")", true)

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

_TypedSum_Is(Set, Char) => Char != "" && Set.Has(Char)

; The largest magnitude a number or a step of the sum may reach, Swift Decimal's
; 38 digits, as typed_sum.lua.
_TypedSum_Bounded(Value) {
	if (Abs(Value) >= 1e38)
		throw TypedSumNoSum()
	return Value
}

_TypedSum_IsDigit(Char) => StrLen(Char) == 1 && Ord(Char) >= 0x30 && Ord(Char) <= 0x39

; Whether this character belongs to the text of a sum.
_TypedSum_Belongs(Char) {
	static Plus := _TypedSum_Plus(), Minus := _TypedSum_Minus(), Times := _TypedSum_Times()
	static Divide := _TypedSum_Divide(), Parts := _TypedSum_Parts()
	return _TypedSum_IsDigit(Char) || _TypedSum_Is(Parts, Char) || _TypedSum_Is(Plus, Char)
		|| _TypedSum_Is(Minus, Char) || _TypedSum_Is(Times, Char) || _TypedSum_Is(Divide, Char)
		|| _TypedSum_Is(_TypedSum_Spaces(), Char)
}

; Whether a letter or a digit: what stands before a sum makes it a name, « f(2) ».
; A character past ASCII counts as a letter unless it is a sign or a space.
_TypedSum_IsLetterOrDigit(Char) {
	static Minus := _TypedSum_Minus(), Times := _TypedSum_Times(), Divide := _TypedSum_Divide()
	Code := Ord(Char)
	if Code < 0x80
		return (Code >= 0x30 && Code <= 0x39) || (Code >= 0x41 && Code <= 0x5A) || (Code >= 0x61 && Code <= 0x7A)
	if _TypedSum_Is(_TypedSum_Spaces(), Char) || _TypedSum_Is(Minus, Char) || _TypedSum_Is(Times, Char)
			|| _TypedSum_Is(Divide, Char)
		return false
	; U+2000 to U+2FFF and U+3000 to U+303F hold punctuation, arrows and symbols;
	; U+0080 to U+00BF the Latin-1 signs, « » ° and their kind.
	if (Code >= 0x2000 && Code <= 0x2FFF) || (Code >= 0x3000 && Code <= 0x303F) || Code <= 0xBF
		return false
	return true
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





; =========================
; =========================
; ======= 2/ Parse ========
; =========================
; =========================

class _TypedSumParser {
	__New(Signs) {
		this.S := Signs
		this.At := 1
		this.Worked := false
	}

	Sign() => this.At <= this.S.Length ? this.S[this.At] : ""

	One() {
		static Minus := _TypedSum_Minus()
		Sign := this.Sign()
		if _TypedSum_Is(Minus, Sign) {
			this.At += 1
			return -this.One()
		}
		if (Sign == "(") {
			this.At += 1
			Value := this.Terms()
			if (this.Sign() != ")")
				throw TypedSumNoSum()
			this.At += 1
			return Value
		}
		Digits := "", Points := 0, HasDigit := false
		while _TypedSum_IsDigit(this.Sign()) || this.Sign() == "." {
			if (this.Sign() == ".")
				Points += 1
			else
				HasDigit := true
			Digits .= this.Sign()
			this.At += 1
		}
		if (Points > 1 || !HasDigit)
			throw TypedSumNoSum()
		; « .5 » and « 5. » read as Lua's tonumber reads them.
		if (SubStr(Digits, 1, 1) == ".")
			Digits := "0" . Digits
		if (SubStr(Digits, -1) == ".")
			Digits .= "0"
		return _TypedSum_Bounded(Float(Digits))
	}

	; Of: what a percent alone is taken from, "" for none: « 80 + 10 % » is 88.
	Percent(Value, Of) {
		if (this.Sign() != "%")
			return Value
		this.At += 1
		this.Worked := true
		Part := Value / 100
		return Of == "" ? Part : _TypedSum_Bounded(Of * Part)
	}

	Factors(Of) {
		static Times := _TypedSum_Times(), Divide := _TypedSum_Divide()
		Value := this.One()
		Alone := true
		Sign := this.Sign()
		while _TypedSum_Is(Times, Sign) || _TypedSum_Is(Divide, Sign) {
			this.At += 1
			this.Worked := true
			Alone := false
			Other := this.Percent(this.One(), "")
			if _TypedSum_Is(Divide, Sign) {
				if (Other == 0)
					throw TypedSumNoSum()
				Value := _TypedSum_Bounded(Value / Other)
			} else
				Value := _TypedSum_Bounded(Value * Other)
			Sign := this.Sign()
		}
		return this.Percent(Value, Alone ? Of : "")
	}

	Terms() {
		static Plus := _TypedSum_Plus(), Minus := _TypedSum_Minus()
		Value := this.Factors("")
		Sign := this.Sign()
		while _TypedSum_Is(Plus, Sign) || _TypedSum_Is(Minus, Sign) {
			this.At += 1
			this.Worked := true
			Other := this.Factors(Value)
			Value := _TypedSum_Bounded(_TypedSum_Is(Plus, Sign) ? Value + Other : Value - Other)
			Sign := this.Sign()
		}
		return Value
	}
}





; ==========================
; ==========================
; ======= 3/ Result ========
; ==========================
; ==========================

_TypedSum_Zeros(Count) {
	Zeros := ""
	loop Count
		Zeros .= "0"
	return Zeros
}

; The value rounded to TYPED_SUM_DIGITS significant digits, written without an
; exponent and without trailing zeros, as Java's BigDecimal.toPlainString.
_TypedSum_Plain(Value) {
	global TYPED_SUM_DIGITS
	if (Value == 0)
		return "0"
	Negative := Value < 0
	Formatted := Format("{:." . (TYPED_SUM_DIGITS - 1) . "e}", Abs(Value))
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
		Text := RegExReplace(RegExReplace(Text, "0+$"), "\.$")
	return (Negative ? "-" : "") . Text
}

/**
 * The result of the sum this text ends with, « = » included.
 * @param {String} Before The text up to the caret.
 * @param {Boolean} DecimalComma Whether the user's language parts decimals with a
 *   comma, used when the sum holds neither a comma nor a point.
 * @returns {String} The result, "" when the text ends with no sum.
 */
TypedSum_Of(Before, DecimalComma) {
	global TYPED_SUM_DIGITS
	static Minus := _TypedSum_Minus(), Openers := _TypedSum_Openers()
	if !(Before is String)
		throw TypeError("typed_sum: the text must be a string")
	if !(DecimalComma is Integer) || (DecimalComma != 0 && DecimalComma != 1)
		throw TypeError("typed_sum: DecimalComma must be a boolean")
	Spaces := _TypedSum_Spaces()
	Chars := _TypedSum_Chars(Before)
	First := 1, Last := Chars.Length
	while First <= Last && _TypedSum_IsTrimmed(Chars[First])
		First += 1
	while Last >= First && _TypedSum_IsTrimmed(Chars[Last])
		Last -= 1
	if (Last < First || Chars[Last] != "=")
		return ""
	Finish := Last - 1
	From := Finish + 1
	while From > First && _TypedSum_Belongs(Chars[From - 1])
		From -= 1
	; « Total : 12 + 3 = », or a list whose lines begin with a dash.
	while From <= Finish {
		Char := Chars[From]
		Apart := From + 1 <= Finish && _TypedSum_Is(Spaces, Chars[From + 1])
		if !(_TypedSum_Is(Spaces, Char) || _TypedSum_Is(Openers, Char) || (_TypedSum_Is(Minus, Char) && Apart))
			break
		From += 1
	}
	if (From > First && _TypedSum_IsLetterOrDigit(Chars[From - 1]))
		return ""
	Signs := [], Comma := false, Point := false
	Index := From
	while Index <= Finish {
		Char := Chars[Index]
		Index += 1
		if _TypedSum_Is(Spaces, Char)
			continue
		if (Char == ",")
			Comma := true, Char := "."
		else if (Char == ".")
			Point := true
		Signs.Push(Char)
	}
	; Both: one of them parts the thousands, and nothing says which.
	if (Comma && Point)
		return ""
	Parser := _TypedSumParser(Signs)
	try Value := Parser.Terms()
	catch TypedSumNoSum
		return ""
	if (Parser.At <= Signs.Length || !Parser.Worked)
		return ""
	; Infinity, and the NaN only an infinity can bring.
	if (Value != Value || Abs(Value) > 1.7976931348623157e308)
		return ""
	Result := _TypedSum_Plain(Value)
	if (StrLen(Result) > 2 * TYPED_SUM_DIGITS)
		return ""
	if (Comma || (!Point && DecimalComma))
		Result := StrReplace(Result, ".", ",")
	return Result
}

/**
 * What a computer types right after « = »: the result, after the same space as
 * stands before « = », so « 12 + 30 = » reads « 12 + 30 = 42 » and « 12+30= »
 * reads « 12+30=42 ».
 * @param {String} Before The text up to the caret, « = » included.
 * @param {Boolean} DecimalComma As in TypedSum_Of.
 * @returns {String} "" when the text ends with no sum.
 */
TypedSum_Written(Before, DecimalComma) {
	Result := TypedSum_Of(Before, DecimalComma)
	if (Result == "")
		return ""
	Chars := _TypedSum_Chars(Before)
	Equals := Chars.Length
	while Equals > 0 && Chars[Equals] != "="
		Equals -= 1
	Space := Equals > 1 ? Chars[Equals - 1] : ""
	return (_TypedSum_Is(_TypedSum_Spaces(), Space) ? Space : "") . Result
}





; ===============================
; ===============================
; ======= 4/ While typing =======
; ===============================
; ===============================

/**
 * Whether the setting is on: the published value, or the manifest default before
 * the loader ran.
 * @returns {Boolean}
 */
HSE_TypedSumsEnabledCurrent() {
	global HSE_TypedSumsEnabled
	Value := HSE_TypedSumsEnabled == ""
		? ManifestDefaultFor(ConfigKey.HOTSTRINGS_TYPED_SUMS_ENABLED)
		: HSE_TypedSumsEnabled
	return Value ? true : false
}

/**
 * The languages that write a decimal comma, from the parsed typed_sum.json.
 * @param {Object} Data Parsed _shared/hotstrings/data/typed_sum.json.
 * @returns {Map} Language code -> true.
 */
TypedSum_NewCommaLanguages(Data) {
	if !IsObject(Data) || Data.Get("schema_version", 0) != 1 || !Data.Has("decimal_comma_languages")
		|| !(Data["decimal_comma_languages"] is Array)
		throw ValueError("typed_sum: decimal_comma_languages is missing")
	Languages := Map()
	for Language in Data["decimal_comma_languages"] {
		if !(Language is String) || Language = ""
			throw ValueError("typed_sum: a language must be a code")
		Languages[Language] := true
	}
	return Languages
}

/**
 * The shipped languages that write a decimal comma, read once.
 * @returns {Map}
 */
TypedSum_CommaLanguages() {
	global _TypedSumCommaLanguages, _SharedDir
	if !_TypedSumCommaLanguages
		_TypedSumCommaLanguages := TypedSum_NewCommaLanguages(
			JsonParse(FileRead(_SharedDir . "\hotstrings\data\typed_sum.json", "UTF-8")))
	return _TypedSumCommaLanguages
}

/**
 * Whether the typography language parts decimals with a comma.
 * @returns {Boolean}
 */
TypedSum_DecimalComma() {
	return TypedSum_CommaLanguages().Has(_TypographyLayer_Setting(ConfigKey.HOTSTRINGS_TYPOGRAPHY_LANGUAGE))
}

/**
 * The edit of the « = » just fed to the engine, as a transient hotstring Spec for
 * HSE_DispatchMatch: « = » is erased and typed again with the result after it, so
 * the Backspace undo gives back « = ». "" when the setting is off or the buffer
 * ends with no sum.
 * @param {String} Char The character typed, the end of HSE_Buffer.
 * @returns {Object|String}
 */
TypedSum_Spec(Char) {
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_PersonalOnly
	if (Char != "=" || A_IsSuspended || !HSE_TypedSumsEnabledCurrent() || QuietTyping_IsOn())
		return ""
	; hotstrings.personal_only_apps: only the user's own hotstrings run there.
	if (IsSet(HSE_PersonalOnly) && HSE_PersonalOnly)
		return ""
	; A buffer that starts inside unknown text may start inside a number: a letter
	; before it refuses a sum that would reach its first character.
	Before := (HSE_StartIsWordBoundary ? "" : "a") . HSE_Buffer
	Written := TypedSum_Written(Before, TypedSum_DecimalComma())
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
		Section: ""
	}
}
