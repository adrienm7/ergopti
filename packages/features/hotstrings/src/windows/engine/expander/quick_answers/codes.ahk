; hotstrings/engine/expander/quick_answers/codes.ahk

; ==============================================================================
; MODULE: Typed Codes (AutoHotkey port)
; DESCRIPTION:
; What a number in another base, a color, a throw of dice and a Roman numeral are, as
; they are typed: « 0xFF », « #ff8800 », « rgb(255, 136, 0) », « 2d6 », « XIV ». A port of
; common/hotstrings/engine/matcher/answers/quick_answers/codes.lua.
; ==============================================================================

#Requires AutoHotkey v2.0

; Each code is an object with Value and Radix, its base, Color and IsLevels, Dice and Digits, Digits
; alone, or Roman and Digits; what it does not hold is "" or 0.
class _QuickCodes {
	; The longest one, « rgb(255, 255, 255) », and the character after it.
	static Longest := 24
	static LargestLevel := 255
	static Of(Value := "", Base := 0, Color := 0, Dice := 0, Digits := "", Roman := 0, IsLevels := false) {
		return { Value: Value, Radix: Base, Color: Color, Dice: Dice, Digits: Digits, Roman: Roman, IsLevels: IsLevels }
	}

	; What digits are worth in a base, "" when one is none of its digits.
	static ValueOf(Digits, Base) {
		Value := 0.0
		loop parse Digits {
			Digit := InStr("0123456789abcdef", A_LoopField) - 1
			if (Digit < 0 || Digit >= Base)
				return ""
			Value := Value * Base + Digit
		}
		return Value
	}

	; The color of three levels, 0 when one is too large.
	static ColorOf(Red, Green, Blue, IsLevels := false) {
		if (Max(Red, Green, Blue) > this.LargestLevel)
			return 0
		return this.Of(, , [Integer(Red), Integer(Green), Integer(Blue)], , , , IsLevels)
	}

	; « ff8800 », « f80 ».
	static HexColor(Digits) {
		if (StrLen(Digits) == 3) {
			Short := Digits, Digits := ""
			loop parse Short
				Digits .= A_LoopField . A_LoopField
		}
		if (StrLen(Digits) != 6)
			return 0
		return this.ColorOf(Integer("0x" . SubStr(Digits, 1, 2)), Integer("0x" . SubStr(Digits, 3, 2)), Integer("0x" . SubStr(Digits, 5, 2)))
	}

	; What Patterns finds at the start of a text, 0 for none: one code with nothing touching it.
	static Found(Text, Patterns, Name) {
		return RegExMatch(Text, (Name is Integer ? Patterns["bases"][String(Name)] : Patterns[Name]) . Patterns["end"], &Found) ? Found : 0
	}

	; The code a text starts with, 0 for none, and how many characters it takes.
	static Match(Text, Patterns, &Length) {
		for Base in Patterns["bases"] {
			if Found := this.Found(Text, Patterns, Integer(Base)) {
				Length := StrLen(Found[0])
				return this.Of(this.ValueOf(Found[1], Integer(Base)), Integer(Base))
			}
		}
		Code := 0
		if Found := this.Found(Text, Patterns, "hex_color")
			Code := this.HexColor(Found[1])
		else if Found := this.Found(Text, Patterns, "levels")
			Code := this.ColorOf(Found[1], Found[2], Found[3], true)
		else if Found := this.Found(Text, Patterns, "dice")
			Code := this.Of(, , , [Found[1] == "" ? 1 : Integer(Found[1]), Integer(Found[2])], Found[1] == "" ? "" : Found[0])
		else if Found := this.Found(Text, Patterns, "digits")
			Code := this.Of(, , , , Found[0])
		Length := Code ? StrLen(Found[0]) : 0
		return Code
	}

	; The code typed at At, 0 for none; moves At past it.
	; @param Patterns {Map} The codes of the rule in number_words.json.
	static Read(Chars, &At, Finish, Patterns) {
		Text := "", Length := 0
		loop Min(Finish, At + this.Longest) - At + 1 {
			Char := Chars[At + A_Index - 1]
			Text .= Ord(Char) < 0x80 ? StrLower(Char) : "?"
		}
		Code := this.Match(Text, Patterns, &Length)
		At += Length
		return Code
	}

	; Writes a number in Roman numerals, the largest first.
	static ToRoman(Number, Numerals) {
		Written := ""
		for One in Numerals {
			while (Number >= One[2])
				Written .= One[1], Number -= One[2]
		}
		return Written
	}

	; The number a word writes in Roman numerals, 0 when it writes none.
	static FromRoman(Word, Numerals, Largest) {
		Word := StrUpper(Word), Number := 0, At := 1
		for One in Numerals {
			while (SubStr(Word, At, StrLen(One[1])) == One[1])
				Number += One[2], At += StrLen(One[1])
		}
		return At <= StrLen(Word) || Number > Largest || this.ToRoman(Number, Numerals) !== Word ? 0 : Number
	}

	; What a word without a digit may be: a Roman numeral, a number of base sixteen, or both.
	static OfWord(Word, Numerals, Largest) {
		if (StrUpper(Word) !== Word && StrLower(Word) !== Word)
			return 0
		Roman := this.FromRoman(Word, Numerals, Largest), Digits := this.ValueOf(StrLower(Word), 16) != "" ? StrLower(Word) : ""
		return Roman || Digits != "" ? this.Of(, , , , Digits, Roman) : 0
	}

	; Writes a whole number in a base.
	static ToBase(Number, Base) {
		Digits := "", Number := Integer(Number)
		loop {
			Digits := SubStr("0123456789ABCDEF", Mod(Number, Base) + 1, 1) . Digits
			Number := Number // Base
		} until (Number == 0)
		return Digits
	}
}
