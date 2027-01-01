; hotstrings/engine/expander/quick_answers.ahk

; ==============================================================================
; MODULE: Quick Answers (AutoHotkey port)
; DESCRIPTION:
; The answer to the question a text ends with, « = » included: « 10 km en miles = »
; gives « 6,21371 mi ». A port of common/hotstrings/engine/matcher/answers/quick_answers.lua
; and its files, held to the same questions
; (common/tests/corpus/hotstrings/quick_answers.cases.json and its drawn ones).
;
; FEATURES & RATIONALE:
; 1. A question is read when every one of its words is known, in any order: its
;    meaning comes from its parts. One unknown word, and it is ordinary text.
; 2. « in » is an inch and a link, « m » a meter and a minute: every reading is tried,
;    the cheapest then the likeliest that means something is kept, and two as likely
;    give nothing.
; 3. Nothing is read, not even the data, before « = » is typed.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\quick_answers\times.ahk
#Include %A_LineFile%\..\quick_answers\dates.ahk
#Include %A_LineFile%\..\quick_answers\numbers.ahk
#Include %A_LineFile%\..\quick_answers\rates.ahk

; The bounds of an answer that is written.
global QUICK_LARGEST := 1e15
global QUICK_SMALLEST := 1e-9

; What each kind of question needs to be read in a language, « units fr », once asked for.
global _QuickPrepared := Map()

; The rates the currencies are converted at, rates.json once asked for.
global _QuickRates := 0

; The words of every language and the limits a question is read with, words.json.
_Quick_Words() {
	global _SharedDir
	static Words := JsonParse(FileRead(_SharedDir . "\hotstrings\data\quick_answers\words.json", "UTF-8"))
	return Words
}

; One of those limits, by its name.
_Quick_Rule(Name) => _Quick_Words()["rule"][Name]





; ==========================
; ==========================
; ======= 1/ Numbers =======
; ==========================
; ==========================

; Reads the digits at At, the thousands parted by a space joined, and moves At past them.
_Quick_Digits(Chars, &At) {
	Digits := ""
	; The 3 of « in3 640 cm3 » belongs to its unit.
	IsRaised := _TypedSum_IsLetter(_TypedSum_At(Chars, At - 1))
	while _TypedSum_IsDigit(_TypedSum_At(Chars, At))
		Digits .= Chars[At++]
	if (IsRaised || StrLen(Digits) > _Quick_Rule("thousands"))
		return Digits
	while _TypedSum_IsSpace(_TypedSum_At(Chars, At)) && _TypedSum_IsDigit(_TypedSum_At(Chars, At + 1)) {
		Group := ""
		while _TypedSum_IsDigit(_TypedSum_At(Chars, At + 1 + StrLen(Group)))
			Group .= Chars[At + 1 + StrLen(Group)]
		if (StrLen(Group) != _Quick_Rule("thousands"))
			break
		Digits .= Group
		At += _Quick_Rule("thousands") + 1
	}
	return Digits
}

; Whether each group of digits after the first, up to Last, holds three, and every
; mark before them is the same.
_Quick_AreThousands(Groups, Marks, Last) {
	if (StrLen(Groups[1]) > _Quick_Rule("thousands") || Groups[1] == "0")
		return false
	loop Last - 1 {
		if (StrLen(Groups[A_Index + 1]) != _Quick_Rule("thousands") || Marks[A_Index] != Marks[1])
			return false
	}
	return true
}

; What the groups of digits between commas and points are worth, "" when nothing says it.
_Quick_NumberOf(Groups, Marks, Decimal) {
	Count := Groups.Length
	if (Count == 1)
		return Float(Groups[1])
	All := ""
	for Group in Groups
		All .= Group
	if _Quick_AreThousands(Groups, Marks, Count) {
		if (Count > 2)
			return Float(All)
		; « 1,000 »: a thousand where the point parts the decimals; « 1.000 » where the
		; comma does is read in two ways.
		if (Marks[1] != Decimal)
			return Marks[1] == "," ? Float(All) : ""
	}
	; The last mark parts the decimals, and is none of those before it.
	if (Count > 2 && (Marks[Count - 1] == Marks[1] || !_Quick_AreThousands(Groups, Marks, Count - 1)))
		return ""
	Part := Groups[Count]
	return Float(SubStr(All, 1, StrLen(All) - StrLen(Part)) . "." . Part)
}

; The number at At, « 1 000,5 », « .5 », « 1/2 », and moves At past it; "" when unsure.
_Quick_Number(Chars, &At, Decimal) {
	Groups := [_TypedSum_IsMark(Chars[At]) ? "0" : _Quick_Digits(Chars, &At)], Marks := []
	while _TypedSum_IsMark(_TypedSum_At(Chars, At)) && _TypedSum_IsDigit(_TypedSum_At(Chars, At + 1)) {
		Marks.Push(Chars[At++])
		Groups.Push(_Quick_Digits(Chars, &At))
	}
	Value := _Quick_NumberOf(Groups, Marks, Decimal)
	if (Value == "" || Marks.Length > 0 || _TypedSum_At(Chars, At) != "/" || !_TypedSum_IsDigit(_TypedSum_At(Chars, At + 1)))
		return Value
	At += 1
	Bottom := Float(_Quick_Digits(Chars, &At))
	; « 25/12/2026 » is a date.
	return (_TypedSum_At(Chars, At) == "/" || Bottom == 0) ? "" : Value / Bottom
}





; =========================
; =========================
; ======= 2/ Tokens =======
; =========================
; =========================

; The date typed in numbers at At, « 25/12/2027 », « 25.12. », « 6. 4. 2027 », and moves At
; past it: { Numbers, IsYearFirst }, the numbers in the order they are typed, 0 for none.
_Quick_TypedDate(Chars, &At) {
	static Pattern := "^(?:(\d{4})([/.\-‑])(\d{1,2})\2(\d{1,2})|(\d{1,2})([/.\-‑])(\d{1,2})\6(\d{4}|\d{1,2})"
		. "|(\d{1,2})\. (\d{1,2})\. (\d{4})|(\d{1,2})(?:/(\d{1,2})|\.(\d{1,2})\.?))(?![/.\-‑]?\d)"
	; The longest date is fourteen characters, and the one after it says that it ends.
	static Window := 16
	if !_TypedSum_IsDigit(_TypedSum_At(Chars, At))
		return 0
	Text := _TypedSum_Text(Chars, At, Min(Chars.Length, At + Window - 1))
	if !RegExMatch(Text, Pattern, &Found)
		return 0
	Numbers := []
	for Index in [1, 3, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14] {
		if (Found[Index] != "")
			Numbers.Push(Integer(Found[Index]))
	}
	At += StrLen(Found[0])
	return { Numbers: Numbers, IsYearFirst: Found[1] != "" }
}

; Cuts a text into tokens { Fold, Typed, Number, Minus, Date, Code }. Number is "" for a word.
class _QuickReader {
	static Fractions := Map("½", 1 / 2, "¼", 1 / 4, "¾", 3 / 4, "⅓", 1 / 3, "⅔", 2 / 3)
	static Raised := Map("²", "2", "³", "3")
	static Breaks := Map("-", 1, "‑", 1, "’", 1, "‘", 1, "'", 1, '"', 1, "״", 1, "׳", 1, "，", 1, "、", 1)
	; The sign of a millionth, which _TypedSum_IsLetter calls no letter.
	static Micro := "µ"
	static Arrow := "->"
	; What a question holds beside words and numbers, for most of them.
	static Plain := { Dates: false, IsPointed: false, Codes: false }

	; @param Reads {Object} { Dates, IsPointed } where « 25/12 » is a date and no fraction,
	;   { Codes }, the patterns of « 0xFF », which is one number, or false.
	__New(Fold, Chars, Decimal, From, Finish, Reads := _QuickReader.Plain) {
		this.Reads := Reads, this.FoldMap := Fold, this.Chars := Chars, this.Decimal := Decimal, this.Finish := Finish
		this.Tokens := [], this.Tight := true, this.IsUnsure := false
		At := From
		while (At <= Finish) {
			if _TypedSum_IsSpace(Chars[At]) {
				At += 1, this.Tight := false
				continue
			}
			At := this.Code(At) || this.Numbers(At) || this.Word(At) || this.Nothing(At) || this.Sign(At)
			if (this.IsUnsure || At > Finish + 1) {
				this.IsUnsure := true
				return
			}
		}
	}

	Char(At) => _TypedSum_At(this.Chars, At)

	Add(FoldText, Typed, Number := "", Minus := false, Date := 0, Code := 0) {
		this.Tokens.Push({ Fold: FoldText, Typed: Typed, Number: Number, Minus: Minus, Date: Date, Code: Code, Tight: this.Tight })
		this.Tight := true
	}

	; Whether a sign belongs to a writing without spaces, from the kana to the end of the
	; Hangul: Chinese, Japanese and Korean put none between words.
	static StandsAlone(Char) => Char != "" && Ord(Char) >= 0x3040 && Ord(Char) <= 0xD7FF

	; Whether a character continues a word.
	static IsInWord(Char) {
		return Char == _QuickReader.Micro
			|| (_TypedSum_IsLetter(Char) && !_QuickReader.Breaks.Has(Char) && !_QuickReader.StandsAlone(Char))
	}

	; Whether a word stands right before, touched.
	TouchedWord() => this.Tight && this.Tokens.Length > 0 && this.Tokens[this.Tokens.Length].Number == ""

	; Adds a number, to the one before when it is a fraction of it: « 1 1/2 », « 2½ ».
	AddNumber(Typed, Value, IsFraction) {
		Last := this.Tokens.Length
		if (IsFraction && Last > 0 && this.Tokens[Last].Number != "")
			this.Tokens[Last].Number += Value
		else
			this.Add(Typed, Typed, Value)
	}

	; A number written in another base, a color or a throw, « 0xFF », « #ff8800 », « 2d6 ».
	Code(At) {
		Before := this.Char(At - 1), After := At
		if (!this.Reads.Codes || _TypedSum_IsDigit(Before) || _TypedSum_IsLetter(Before))
			return 0
		Code := _QuickCodes.Read(this.Chars, &After, this.Finish, this.Reads.Codes)
		if !Code
			return 0
		Typed := _TypedSum_Text(this.Chars, At, After - 1)
		this.Add(Typed, Typed, , , , Code)
		return After
	}

	Numbers(At) {
		Char := this.Char(At), After := At
		if (this.Reads.Dates && Date := _Quick_TypedDate(this.Chars, &After)) {
			Typed := _TypedSum_Text(this.Chars, At, After - 1)
			this.Add(Typed, Typed, 0, , Date)
			return After
		}
		if _QuickReader.Fractions.Has(Char) {
			this.AddNumber(Char, _QuickReader.Fractions[Char], true)
			return At + 1
		}
		if _QuickReader.Raised.Has(Char) {
			this.AddNumber(_QuickReader.Raised[Char], Float(_QuickReader.Raised[Char]), false)
			return At + 1
		}
		if !(_TypedSum_IsDigit(Char) || (_TypedSum_IsMark(Char) && _TypedSum_IsDigit(this.Char(At + 1))))
			return 0
		After := At
		Value := _Quick_Number(this.Chars, &After, this.Decimal)
		if (Value == "") {
			this.IsUnsure := true
			return After
		}
		Typed := _TypedSum_Text(this.Chars, At, After - 1)
		this.AddNumber(Typed, Value, InStr(Typed, "/") > 0)
		return After
	}

	Word(At) {
		First := At, Folded := ""
		if _QuickReader.StandsAlone(this.Char(At)) {
			this.Add(this.Char(At), this.Char(At))
			return At + 1
		}
		while _QuickReader.IsInWord(this.Char(At)) {
			Char := this.Char(At++)
			Folded .= Ord(Char) < 0x80 ? StrLower(Char) : this.FoldMap.Get(Char, Char)
		}
		if (At == First)
			return 0
		this.Add(Folded, _TypedSum_Text(this.Chars, First, At - 1))
		return At
	}

	; What parts two words, or ends a shortened one, and is no word: « année-lumière »,
	; « l'heure », « sq. ft », « m^2 ».
	Nothing(At) {
		Char := this.Char(At), After := this.Char(At + 1)
		if (Char == "^")
			return _TypedSum_IsDigit(After) ? At + 1 : 0
		; « à 15 h 30, quelle heure »: never between two numbers.
		if (Char == "," && this.Tight && this.Tokens.Length > 0 && _TypedSum_IsSpace(After) && !_TypedSum_IsDigit(this.Char(At + 2)))
			return At + 1
		; « December 25, 2027 », « am 25. Dezember »
		if (this.Reads.Dates && this.Tight && this.Tokens.Length > 0) {
			if (Char == "," && _TypedSum_IsSpace(After))
				return At + 1
			if (Char == "." && this.Tokens[this.Tokens.Length].Number != "")
				return At + 1
		}
		if !this.TouchedWord()
			return 0
		IsLast := _TypedSum_IsSpace(After) || At == this.Finish
		; « ל-5 »: a Hebrew letter that stands for a word joins its number.
		if (Char == "-" && _TypedSum_IsDigit(After) && this.Char(At - 1) ~= "[\x{590}-\x{5FF}]")
			return At + 1
		if _QuickReader.Breaks.Has(Char)
			; « Kazan' », « Turks- og Caicosøerne »
			return _TypedSum_IsLetter(After) || IsLast ? At + 1 : 0
		; « U.S. », « S:t Lucia »
		if ((Char == "." || Char == ":") && _TypedSum_IsLetter(After))
			return At + 1
		; « en miles, 10 km »: a comma parts two words.
		return (Char == "." || Char == ",") && IsLast ? At + 1 : 0
	}

	Sign(At) {
		Char := this.Char(At), After := this.Char(At + 1)
		if (After == ">" && (Char == "-" || Char == "=")) {
			this.Add(_QuickReader.Arrow, _QuickReader.Arrow)
			return At + 2
		}
		if ((Char == "-" || Char == "−") && _TypedSum_IsDigit(After) && (this.Tokens.Length == 0 || !this.Tight)) {
			this.Add("-", "-", , true)
			return At + 1
		}
		Written := Char == "’" ? "'" : Char
		this.Add(Written, Written)
		return At + 1
	}
}

; Whether the point at At ends a shortened word, « 3 p.m. in Paris », « 5 ft. 10 in »,
; « kl. 15 », and no sentence.
_Quick_IsShortened(Chars, At) {
	IsLetterAt(Index) => _TypedSum_IsLetter(_TypedSum_At(Chars, Index))
	if (Chars[At] != "." || !IsLetterAt(At - 1))
		return false
	return _TypedSum_At(Chars, At - 2) == "."
		|| (_TypedSum_IsDigit(_TypedSum_At(Chars, At + 2)) && !(IsLetterAt(At - 2) && IsLetterAt(At - 3)))
}

; Whether the sentence or the line before the question ends at At.
; @param IsPointed {Boolean} Whether a day of the month is written « 25. Dezember ».
_Quick_IsEnding(Chars, At, IsPointed) {
	static Endings := Map(".", 1, "!", 1, "?", 1, ":", 1, ";", 1, "…", 1)
	if (Chars[At] == "`n" || Chars[At] == "`r")
		return true
	if (IsPointed && Chars[At] == "." && _TypedSum_IsDigit(_TypedSum_At(Chars, At - 1)))
		return false
	if (!Endings.Has(Chars[At]) || !_TypedSum_IsSpace(_TypedSum_At(Chars, At + 1)))
		return false
	return !_Quick_IsShortened(Chars, At)
}

; The next index from At, by Step, that is neither a space nor one of Signs.
_Quick_Past(Chars, At, Step, Signs := "") {
	while (Char := _TypedSum_At(Chars, At)) != "" && (_TypedSum_IsSpace(Char) || InStr(Signs, Char))
		At += Step
	return At
}

; The tokens of the question a text ends with, 0 when it ends with none.
; @param Reads {Object} As _QuickReader.
_Quick_Question(Fold, Before, Decimal, Reads) {
	Chars := _TypedSum_Chars(Before)
	Equals := _Quick_Past(Chars, Chars.Length, -1)
	if (_TypedSum_At(Chars, Equals) != "=")
		return 0
	Finish := _Quick_Past(Chars, Equals - 1, -1, "?？")
	From := Finish
	while (From > 0 && !_Quick_IsEnding(Chars, From, Reads.IsPointed)) {
		if (Finish - From > _Quick_Rule("longest"))
			return 0
		From -= 1
	}
	From := _Quick_Past(Chars, From + 1, 1, "¿")
	if (From > Finish)
		return 0
	Digits := _Quick_Words()["digits"]
	loop Finish - From + 1
		Chars[From + A_Index - 1] := Digits.Get(Chars[From + A_Index - 1], Chars[From + A_Index - 1])
	Reader := _QuickReader(Fold, Chars, Decimal, From, Finish, Reads)
	return Reader.IsUnsure ? 0 : Reader.Tokens
}





; ==========================
; ==========================
; ======= 3/ Lexicon =======
; ==========================
; ==========================

; Every way a question can be read as numbers, names and words that say nothing.
class _QuickLexicon {
	__New(Fold) {
		this.FoldMap := Fold, this.ByFirst := Map(), this.Words := Map(), this.Finders := [], this.Tried := 0
	}

	; Adds a list of names too long to be put in one by one.
	; @param Finder {Object} { Find(Tokens, At, With(Length, Entry)), HasWord(Word), EachWord(With) }.
	AddFinder(Finder) => this.Finders.Push(Finder)

	; Whether a name holds this word.
	Knows(Word) {
		if this.Words.Has(Word)
			return true
		for Finder in this.Finders {
			if Finder.HasWord(Word)
				return true
		}
		return false
	}

	; Adds words that change nothing; those of IsLink are links too.
	AddFillers(Words, IsLink := Map()) {
		for Word in Words
			this.Add(Word, { Kind: "filler", Id: "", Rank: 0, Cost: IsLink.Has(Word) ? _Quick_Rule("unused_cost") : 0 })
	}

	TokensOf(Name) {
		Chars := _TypedSum_Chars(Name)
		return _QuickReader(this.FoldMap, Chars, ",", 1, Chars.Length).Tokens
	}

	; The folded spelling of a name, its words parted by a space.
	Key(Name) {
		Text := ""
		for Token in this.TokensOf(Name)
			Text .= (A_Index > 1 ? " " : "") . Token.Fold
		return Text
	}

	; Adds one name. IsSign: its capitals say something, « Mb » is no « MB ».
	; @param Entry {Object} { Kind, Id, Rank, Cost }: Rank says which of two ids goes first.
	Add(Name, Entry, IsSign := false) {
		Tokens := this.TokensOf(Name)
		if (Tokens.Length == 0)
			throw ValueError("quick_answers: « " . Name . " » is no name")
		Phrase := { Entry: Entry, Tokens: Tokens, IsSign: IsSign }
		for Token in Tokens
			this.Words[Token.Fold] := true
		if !this.ByFirst.Has(Tokens[1].Fold)
			this.ByFirst[Tokens[1].Fold] := []
		this.ByFirst[Tokens[1].Fold].Push(Phrase)
	}

	; Adds one name of a language, alone and after each word the language glues to it.
	AddName(Name, Entry, IsSign, Glued) {
		this.Add(Name, Entry, IsSign)
		for Word in Glued
			this.Add(Word . Name, Entry, IsSign)
	}

	; Adds the words of one language that change nothing or show what is asked for.
	AddWords(Words) {
		IsLink := Map()
		for Word in Words["links"] {
			IsLink[Word] := true
			this.Add(Word, { Kind: "link", Id: "", Rank: 0, Cost: 0 })
		}
		this.AddFillers(Words["fillers"], IsLink)
		for Word in Words["ones"]
			this.Add(Word, { Kind: "one", Id: "", Rank: 0, Cost: 0, Value: 1.0 })
		for Word, Times in Words["times"]
			this.Add(Word, { Kind: "times", Id: "", Rank: 0, Cost: 0, Value: Float(Times) })
	}

	; What the phrase costs at At, -1 when it does not stand there.
	static Cost(Phrase, Tokens, At) {
		Cost := Phrase.Entry.Cost
		for Word in Phrase.Tokens {
			Index := At + A_Index - 1
			if (Index > Tokens.Length || Tokens[Index].Fold !== Word.Fold)
				return -1
			if (Phrase.IsSign && Tokens[Index].Typed !== Word.Typed)
				Cost := Max(Cost, _Quick_Rule("case_cost"))
		}
		return Cost
	}

	; Every place that words which say nothing lead to from From, with what they cost at
	; least: « il est » said in one name or in two words is one way.
	PastFillers(Tokens, From) {
		Costs := Map(From, 0), Index := From
		while (Index <= Tokens.Length) {
			for Phrase in Costs.Has(Index) ? this.ByFirst.Get(Tokens[Index].Fold, []) : [] {
				More := Phrase.Entry.Kind == "filler" ? _QuickLexicon.Cost(Phrase, Tokens, Index) : -1
				if (More < 0)
					continue
				After := Index + Phrase.Tokens.Length
				Costs[After] := Min(Costs.Get(After, Costs[Index] + More), Costs[Index] + More)
			}
			Index += 1
		}
		return Costs
	}

	; Calls Found(Items, Cost) for every way to read the tokens whole.
	Read(Tokens, Found) {
		this.Tried := 0
		this.Walk({ Tokens: Tokens, Items: [], Found: Found, Silent: Map() }, 1, 0)
	}

	Walk(Reading, From, Cost) {
		this.Tried += 1
		if (this.Tried > _Quick_Rule("tried"))
			return
		if !Reading.Silent.Has(From)
			Reading.Silent[From] := this.PastFillers(Reading.Tokens, From)
		for At, More in Reading.Silent[From] {
			if (At > Reading.Tokens.Length)
				Reading.Found.Call(Reading.Items, Cost + More)
			else
				this.EachItem(Reading, At, Cost + More)
		}
	}

	; Goes on with every item that stands at At.
	EachItem(Reading, At, Cost) {
		Tokens := Reading.Tokens, Token := Tokens[At]
		for Phrase in this.ByFirst.Get(Token.Fold, []) {
			More := Phrase.Entry.Kind == "filler" ? -1 : _QuickLexicon.Cost(Phrase, Tokens, At)
			if (More >= 0)
				this.Step(Reading, At + Phrase.Tokens.Length, Cost + More, Phrase.Entry)
		}
		for Finder in this.Finders
			Finder.Find(Tokens, At, (Length, Entry) => this.Step(Reading, At + Length, Cost, Entry))
		if Token.Code
			this.Step(Reading, At + 1, Cost, { Kind: "code", Code: Token.Code })
		if (Token.Number != "")
			this.Step(Reading, At + 1, Cost, { Kind: "number", Value: Token.Number, Tight: Token.Tight, Typed: Token.Typed, Date: Token.Date })
		if (Token.Minus && At < Tokens.Length)
			this.Step(Reading, At + 2, Cost, { Kind: "number", Value: -Tokens[At + 1].Number, Tight: Token.Tight, Typed: "", Date: 0 })
	}

	Step(Reading, After, Cost, Item) {
		Reading.Items.Push(Item)
		this.Walk(Reading, After, Cost)
		Reading.Items.Pop()
	}

	; Whether two words, as characters, differ by one letter added, left out, changed or swapped.
	static IsOneSlip(A, B) {
		First := 1, LastA := A.Length, LastB := B.Length
		while (First <= LastA && First <= LastB && A[First] == B[First])
			First += 1
		while (LastA >= First && LastB >= First && A[LastA] == B[LastB])
			LastA -= 1, LastB -= 1
		LeftA := LastA - First + 1, LeftB := LastB - First + 1
		if (LeftA <= 1 && LeftB <= 1)
			return LeftA + LeftB > 0
		return LeftA == 2 && LeftB == 2 && A[First] == B[LastB] && A[LastA] == B[First]
	}

	; Calls With(Tokens) for each repair of the one word no name holds.
	Repairs(Tokens, With) {
		Unknown := 0
		for Token in Tokens {
			if (Token.Number != "" || Token.Minus || Token.Code || this.Knows(Token.Fold))
				continue
			if Unknown
				return
			Unknown := A_Index
		}
		if !Unknown
			return
		Token := Tokens[Unknown], Typed := _TypedSum_Chars(Token.Fold)
		if (Typed.Length < _Quick_Rule("repaired_from"))
			return
		Tried := Map()
		Attempt(Word) {
			if (Tried.Has(Word) || StrLen(Word) < _Quick_Rule("repaired_from") || Abs(StrLen(Word) - StrLen(Token.Fold)) > 2)
				return
			Tried[Word] := true
			Letters := _TypedSum_Chars(Word)
			if (Letters.Length < _Quick_Rule("repaired_from") || !_QuickLexicon.IsOneSlip(Typed, Letters))
				return
			Tokens[Unknown] := { Fold: Word, Typed: Word, Number: "", Minus: false, Date: 0, Code: 0, Tight: Token.Tight }
			With(Tokens)
		}
		for Word in this.Words
			Attempt(Word)
		for Finder in this.Finders
			Finder.EachWord(Attempt)
		Tokens[Unknown] := Token
	}
}





; ========================
; ========================
; ======= 4/ Units =======
; ========================
; ========================

; One quantity and the unit it is asked in (quick_answers/units.lua).
class _QuickUnits {
	; « 1 h 30 »: what a number alone counts after a unit.
	static Under := Map("hour", "minute")

	; Puts the units of units.json and their names into the lexicon.
	; @param Languages {Array} { Code, Glued, Names = the units of languages/<code>.json }.
	__New(Lexicon, Data, Languages) {
		this.ById := Map()
		for Language in Languages
			Language.Owners := _QuickUnits.Owners(Lexicon, Data, Language.Code)
		for Unit in Data["units"] {
			Id := Unit["id"], Entry := { Kind: "unit", Id: Id, Rank: A_Index, Cost: 0 }
			this.ById[Id] := { Id: Id, Dimension: Unit["dimension"], Factor: Unit["factor"], Offset: Unit.Get("offset", 0),
				Variant: Unit.Get("variant", ""), Digits: Unit.Get("digits", ""), Sign: Unit["sign"], SignIn: Unit.Get("sign_in", Map()) }
			for Sign in Unit.Get("signs", [])
				Lexicon.Add(Sign, Entry, true)
			for Language in Languages {
				for Name in Unit.Get("names", Map()).Get(Language.Code, [])
					Lexicon.AddName(Name, Entry, _QuickUnits.IsSign(Name), Language.Glued)
				for Name in Language.Names.Get(Id, []) {
					; CLDR calls the American cup « tasse », and a French one holds 25 cL.
					if (Language.Owners.Get(Lexicon.Key(Name), Id) == Id)
						Lexicon.AddName(Name, Entry, _QuickUnits.IsSign(Name), Language.Glued)
				}
			}
		}
	}

	static IsSign(Name) {
		return StrPut(Name, "UTF-8") - 1 <= _Quick_Rule("sign_bytes")
	}

	; Which unit the data itself gives each name to, in one language. « Po » is a
	; petabyte, and « po » stays an inch: a sign gives nothing up.
	static Owners(Lexicon, Data, Code) {
		Owners := Map()
		for Unit in Data["units"] {
			for Name in Unit.Get("names", Map()).Get(Code, []) {
				if !_QuickUnits.IsSign(Name)
					Owners[Lexicon.Key(Name)] := Unit["id"]
			}
		}
		return Owners
	}

	; The unit of a part, 0 when it is none.
	UnitAt(Parts, At) => At >= 1 && At <= Parts.Length && Parts[At].Kind == "unit" ? this.ById[Parts[At].Id] : 0

	static BaseOf(Value, Unit) => Value * Unit.Factor + Unit.Offset

	; The unit of the quantity that follows another, « 10 in » after « 5 ft », « 30 » after
	; « 1 h », and how many parts it holds; 0 when it does not follow it.
	NextUnit(Parts, At, Before, &Length) {
		Unit := this.UnitAt(Parts, At + 1), Length := 2
		if (!Unit || Unit.Dimension != Before.Dimension || Unit.Factor >= Before.Factor) {
			Unit := _QuickUnits.Under.Has(Before.Id) ? this.ById[_QuickUnits.Under[Before.Id]] : 0
			Length := 1
		}
		; « 1 h 90 » is no duration.
		return (!Unit || Unit.Offset || Parts[At].Value * Unit.Factor >= Before.Factor) ? 0 : Unit
	}

	; Reads the quantities that follow each other from At, 0 when there is none.
	; @returns {Object} { Amount, Unit, First, Last, Rank }.
	Quantity(Parts, At) {
		Unit := this.UnitAt(Parts, At + 1)
		First := this.UnitAt(Parts, At - 1)
		; « $ 25 », « km 10 en miles », « $25 yen »: the unit written first.
		if (!Unit || (First && Parts[At].Tight)) {
			Unit := First
			return !Unit ? 0 : { Amount: _QuickUnits.BaseOf(Parts[At].Value, Unit), Unit: Unit, First: At - 1, Last: At,
				Rank: Parts[At - 1].Rank }
		}
		Sum := { Amount: _QuickUnits.BaseOf(Parts[At].Value, Unit), Unit: Unit, First: At, Last: At + 1, Rank: Parts[At + 1].Rank }
		Previous := Unit
		while (Sum.Last < Parts.Length && Parts[Sum.Last + 1].Kind == "number") {
			More := Parts[Sum.Last + 1].Value
			Under := this.NextUnit(Parts, Sum.Last + 1, Previous, &Length)
			; Two temperatures that follow each other are not added.
			if (!Under || Previous.Dimension == "temperature")
				return 0
			Sum.Amount += More * Under.Factor, Sum.Last += Length, Previous := Under
		}
		return Sum
	}

	; The items, an article that stands for 1 (« a mile in feet ») and a number multiplied
	; (« 2 millions », « 10k ») read as one number; First is that of the first.
	static PartsOf(Items, &First) {
		Parts := [], First := 0
		for Item in Items {
			Last := Parts.Length ? Parts[Parts.Length] : 0
			if (Item.Kind == "times" && Last && Last.Kind == "number") {
				Parts[Parts.Length] := { Kind: "number", Value: Last.Value * Item.Value, Tight: Last.Tight }
				continue
			}
			Parts.Push(Item.Kind == "one" || Item.Kind == "times" ? { Kind: "number", Value: Item.Value, Tight: false } : Item)
			if (!First && Parts[Parts.Length].Kind == "number")
				First := Parts.Length
		}
		return Parts
	}

	; What the items ask, 0 for nothing: { Id, Amount, From, To, Rank, Cost }.
	Meaning(Items) {
		Parts := _QuickUnits.PartsOf(Items, &First)
		Quantity := First ? this.Quantity(Parts, First) : 0
		if !Quantity
			return 0
		Target := 0
		for Part in Parts {
			if (A_Index >= Quantity.First && A_Index <= Quantity.Last)
				continue
			if (Part.Kind == "unit" && !Target)
				Target := Part
			else if (Part.Kind != "link")
				return 0
		}
		if !Target
			return 0
		Unit := this.ById[Target.Id]
		if (Unit.Dimension != Quantity.Unit.Dimension || Unit.Id == Quantity.Unit.Id)
			return 0
		return { Id: Quantity.Amount . " " . Quantity.Unit.Id . " " . Unit.Id, Amount: Quantity.Amount, From: Quantity.Unit,
			To: Unit, Rank: Quantity.Rank + Target.Rank, Cost: 0 }
	}
}





; =========================
; =========================
; ======= 5/ Answer =======
; =========================
; =========================

; Keeps the best of the readings: { Id, Cost, Meaning, IsTied }.
_Quick_Weigh(Best, Meaning, Cost) {
	Id := Meaning.Id
	IsBetter := Best.Id == "" || Cost < Best.Cost || (Cost == Best.Cost && Meaning.Rank < Best.Meaning.Rank)
	if (Best.Id == Id && !IsBetter)
		return
	if IsBetter
		Best.Id := Id, Best.Cost := Cost, Best.Meaning := Meaning, Best.IsTied := false
	else if (Cost == Best.Cost && Meaning.Rank == Best.Meaning.Rank)
		Best.IsTied := true
}

; The best reading of the tokens; its Id is "" when none means anything.
_Quick_Best(Prepared, Tokens, Clock) {
	Best := { Id: "", Cost: 0, Meaning: 0, IsTied: false }
	Found(Items, Cost) {
		Meaning := Prepared.Rule.Meaning(Items, Clock)
		if Meaning
			_Quick_Weigh(Best, Meaning, Cost + Meaning.Cost)
	}
	Prepared.Rule.Lexicon().Read(Tokens, Found)
	return Best
}

; The one reading that a single repaired slip gives. One slip that two words would
; explain is no slip anyone can be sure of.
_Quick_Repaired(Prepared, Tokens, Clock) {
	Seen := Map()
	With(Question) {
		Best := _Quick_Best(Prepared, Question, Clock)
		if (Best.Id != "")
			Seen[Best.Id] := Best
	}
	Prepared.Rule.Lexicon().Repairs(Tokens, With)
	if (Seen.Count != 1)
		return { Id: "", IsTied: false }
	for , Best in Seen
		return Best
}

/**
 * The currencies as units of money, at the rates of one day.
 * @param {Map} Data currencies.json.
 * @param {Map} Rates rates.json: one euro is worth so many of each.
 * @returns {Map} As units.json; a currency without a rate is left out.
 */
_Quick_Priced(Data, Rates) {
	Units := []
	for Currency in Data["units"] {
		Rate := Rates["rates"].Get(Currency["id"], 0)
		if !Rate
			continue
		Currency["dimension"] := "money", Currency["factor"] := 1 / Rate
		Currency["variant"] := Currency["id"] . ", " . Rates["source"] . " " . Rates["day"]
		Units.Push(Currency)
	}
	return Map("units", Units)
}

; How many decimals a value is written with; Digits those of a currency, "" for a unit.
_Quick_Places(Value, Digits) {
	Magnitude := Floor(Ln(Abs(Value)) / Ln(10)) + 1
	if (Digits == "")
		return Max(0, _Quick_Rule("digits") - Magnitude)
	return Magnitude > 0 ? Digits : Max(Digits, _Quick_Rule("small_digits") - Magnitude)
}

; Writes the value asked for, rounded, with the decimal mark of the language; "" past the bounds.
_Quick_Value(Meaning, Decimal) {
	global QUICK_LARGEST, QUICK_SMALLEST
	Digits := Meaning.To.Digits
	Value := (Meaning.Amount - Meaning.To.Offset) / Meaning.To.Factor
	if (Value == 0)
		return StrReplace(Format("{:." . (Digits || 0) . "f}", 0), ".", Decimal)
	if (Abs(Value) >= QUICK_LARGEST || Abs(Value) < QUICK_SMALLEST)
		return ""
	Places := _Quick_Places(Value, Digits)
	Text := Format("{:." . Places . "f}", Value)
	; An amount of money keeps its zeros.
	if (Places > 0 && Digits == "")
		Text := RTrim(RTrim(Text, "0"), ".")
	return StrReplace(Text == "-0" ? "0" : Text, ".", Decimal)
}

; The rule of a conversion: what its items mean, and what it answers.
class _QuickConversion {
	; @param Languages {Array} { Code, Words = those of words.json }, the user's first.
	__New(Kind, Lexicon, Languages) {
		global _QuickRates, _SharedDir
		this.Kept := Lexicon, this.Language := Languages[1].Code
		for Language in Languages {
			Lexicon.AddWords(Language.Words)
			Language.Glued := Language.Words.Get("glued", [])
			Language.Names := _Quick_Read(_SharedDir . "\hotstrings\data\locales\" . Language.Code . ".json")[Kind]
		}
		Data := _Quick_Data(Kind . ".json")
		if (Kind == "currencies") {
			if !_QuickRates
				_QuickRates := _Quick_Data("rates.json")
			Data := _Quick_Priced(Data, QuickRates_Latest(_QuickRates))
		}
		this.Units := _QuickUnits(Lexicon, Data, Languages)
	}

	IsAsked(Tokens) => true
	Lexicon() => this.Kept
	Meaning(Items, Clock) => this.Units.Meaning(Items)

	Answer(Meaning, Decimal, Clock, &Shown) {
		Value := _Quick_Value(Meaning, Decimal)
		Shown := Meaning.From.Variant || Meaning.To.Variant
		return Value == "" ? "" : Value . " " . Meaning.To.SignIn.Get(this.Language, Meaning.To.Sign)
	}
}

_Quick_Read(Path) => JsonParse(FileRead(Path, "UTF-8"))

; A file of the data of the quick answers.
_Quick_Data(Name) {
	global _SharedDir
	return _Quick_Read(_SharedDir . "\hotstrings\data\quick_answers\" . Name)
}

/**
 * What a kind of question needs to be read in a language, from the shipped data, once.
 * @param {String} Language The language the user writes in; English is read too.
 * @param {String} Kind "units", "currencies", "times", "dates" or "numbers".
 * @returns {Object} For QuickAnswers_Of.
 */
QuickAnswers_Prepared(Language, Kind := "units") {
	global _QuickPrepared
	static English := "en"
	Asked := Kind . " " . Language
	if _QuickPrepared.Has(Asked)
		return _QuickPrepared[Asked]
	Words := _Quick_Words()["languages"]
	; « fr-CA » asks as « fr » does.
	if !Words.Has(Language)
		Language := StrSplit(Language, "-")[1]
	Codes := (Language == English || !Words.Has(Language)) ? [English] : [Language, English]
	Languages := []
	for Code in Codes
		Languages.Push({ Code: Code, Words: Words[Code] })
	Lexicon := _QuickLexicon(TextTargetFold())
	return _QuickPrepared[Asked] := { Fold: Lexicon.FoldMap,
		Rule: Kind == "times" ? _QuickTimes(Lexicon, Languages) : Kind == "dates" ? _QuickDates(Lexicon, Languages)
			: Kind == "numbers" ? _QuickNumbers(Lexicon, Languages)
			: _QuickConversion(Kind, Lexicon, Languages) }
}

; Prepares a kind of question again the next time it is asked, its data having changed.
QuickAnswers_Forget(Kind) {
	global _QuickPrepared
	Left := Map()
	for Asked, Prepared in _QuickPrepared {
		if (StrSplit(Asked, " ")[1] != Kind)
			Left[Asked] := Prepared
	}
	_QuickPrepared := Left
}

/**
 * The answer to the question this text ends with, « = » included.
 * @param {String} Before The text up to the caret.
 * @param {Boolean} DecimalComma Whether the user's language parts decimals with a comma.
 * @param {Object} Prepared Of QuickAnswers_Prepared.
 * @param {VarRef} Variant Set to whose unit was read, « US », where another country gives
 *   its name to another size; to the currency and the day of its rate; to the places whose
 *   hour was read.
 * @param {Object} Clock What the hours are read on, _QuickClock when left out.
 * @returns {String} "" when the text ends with no question.
 */
QuickAnswers_Of(Before, DecimalComma, Prepared, &Variant := "", Clock := _QuickClock) {
	Variant := ""
	Decimal := DecimalComma ? "," : "."
	Tokens := _Quick_Question(Prepared.Fold, Before, Decimal, Prepared.Rule.HasOwnProp("Reads") ? Prepared.Rule.Reads : _QuickReader.Plain)
	if (!Tokens || !Prepared.Rule.IsAsked(Tokens))
		return ""
	Best := _Quick_Best(Prepared, Tokens, Clock)
	if (Best.Id == "")
		Best := _Quick_Repaired(Prepared, Tokens, Clock)
	return Best.Id == "" || Best.IsTied ? "" : Prepared.Rule.Answer(Best.Meaning, Decimal, Clock, &Variant)
}

/**
 * The answer after the same space as stands before « = », as TypedSum_Written.
 * @param {VarRef} Variant As QuickAnswers_Of; so is Clock.
 * @returns {String} "" when the text ends with no question.
 */
QuickAnswers_Written(Before, DecimalComma, Prepared, &Variant := "", Clock := _QuickClock) {
	Answer := QuickAnswers_Of(Before, DecimalComma, Prepared, &Variant, Clock)
	return Answer == "" ? "" : _TypedSum_SpaceBefore(Before) . Answer
}

; Whether a text holds a date typed in numbers with its year, « 25/12/2027 ».
QuickAnswers_HoldsDate(Before) => Before ~= "\d{1,2}[/.]\d{1,2}[/.]\d{4}|\d{4}-\d{1,2}-\d{1,2}"
