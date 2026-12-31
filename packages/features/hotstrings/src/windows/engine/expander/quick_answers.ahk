; hotstrings/engine/expander/quick_answers.ahk

; ==============================================================================
; MODULE: Quick Answers (AutoHotkey port)
; DESCRIPTION:
; The answer to the question a text ends with, « = » included: « 10 km en miles = »
; gives « 6,21371 mi ». A port of common/hotstrings/engine/matcher/quick_answers.lua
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

; A question longer than this is a text.
global QUICK_LONGEST := 120

; How many digits stand between two signs of a number.
global QUICK_THOUSANDS := 3

; What a reading costs: a sign whose capitals are not those typed.
global QUICK_COST_CASE := 1

; A word shorter than this is too close to others to be repaired.
global QUICK_REPAIRED_FROM := 5

; How many ways to cut a question are tried.
global QUICK_TRIED := 4000

; How many significant digits an answer keeps; a whole number keeps all of its own.
global QUICK_DIGITS := 6

; A name this short is a sign: its capitals say something. In UTF-8 bytes, as Lua counts.
global QUICK_SIGN_BYTES := 3

; The bounds of an answer that is written.
global QUICK_LARGEST := 1e15
global QUICK_SMALLEST := 1e-9

; What each language needs to be read, by language, once asked for.
global _QuickPrepared := Map()





; ==========================
; ==========================
; ======= 1/ Numbers =======
; ==========================
; ==========================

; Reads the digits at At, the thousands parted by a space joined, and moves At past them.
_Quick_Digits(Chars, &At) {
	global QUICK_THOUSANDS
	Digits := ""
	; The 3 of « in3 640 cm3 » belongs to its unit.
	IsRaised := _TypedSum_IsLetter(_TypedSum_At(Chars, At - 1))
	while _TypedSum_IsDigit(_TypedSum_At(Chars, At))
		Digits .= Chars[At++]
	if (IsRaised || StrLen(Digits) > QUICK_THOUSANDS)
		return Digits
	while _TypedSum_IsSpace(_TypedSum_At(Chars, At)) && _TypedSum_IsDigit(_TypedSum_At(Chars, At + 1)) {
		Group := ""
		while _TypedSum_IsDigit(_TypedSum_At(Chars, At + 1 + StrLen(Group)))
			Group .= Chars[At + 1 + StrLen(Group)]
		if (StrLen(Group) != QUICK_THOUSANDS)
			break
		Digits .= Group
		At += QUICK_THOUSANDS + 1
	}
	return Digits
}

; Whether each group of digits after the first, up to Last, holds three, and every
; mark before them is the same.
_Quick_AreThousands(Groups, Marks, Last) {
	global QUICK_THOUSANDS
	if (StrLen(Groups[1]) > QUICK_THOUSANDS || Groups[1] == "0")
		return false
	loop Last - 1 {
		if (StrLen(Groups[A_Index + 1]) != QUICK_THOUSANDS || Marks[A_Index] != Marks[1])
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

; Cuts a text into tokens { Fold, Typed, Number, Minus }. Number is "" for a word.
class _QuickReader {
	static Fractions := Map("½", 1 / 2, "¼", 1 / 4, "¾", 3 / 4, "⅓", 1 / 3, "⅔", 2 / 3)
	static Raised := Map("²", "2", "³", "3")
	static Breaks := Map("-", 1, "‑", 1, "’", 1, "'", 1, '"', 1, "״", 1, "׳", 1)
	; The sign of a millionth, which _TypedSum_IsLetter calls no letter.
	static Micro := "µ"
	static Arrow := "->"

	__New(Fold, Chars, Decimal, From, Finish) {
		this.FoldMap := Fold, this.Chars := Chars, this.Decimal := Decimal, this.Finish := Finish
		this.Tokens := [], this.Tight := true, this.IsUnsure := false
		At := From
		while (At <= Finish) {
			if _TypedSum_IsSpace(Chars[At]) {
				At += 1, this.Tight := false
				continue
			}
			At := this.Numbers(At) || this.Word(At) || this.Nothing(At) || this.Sign(At)
			if (this.IsUnsure || At > Finish + 1) {
				this.IsUnsure := true
				return
			}
		}
	}

	Char(At) => _TypedSum_At(this.Chars, At)

	Add(FoldText, Typed, Number := "", Minus := false) {
		this.Tokens.Push({ Fold: FoldText, Typed: Typed, Number: Number, Minus: Minus })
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

	Numbers(At) {
		Char := this.Char(At)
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
		if !this.TouchedWord()
			return 0
		if _QuickReader.Breaks.Has(Char)
			return _TypedSum_IsLetter(After) ? At + 1 : 0
		return Char == "." && (_TypedSum_IsSpace(After) || At == this.Finish) ? At + 1 : 0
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

; Whether the sentence or the line before the question ends at At.
_Quick_IsEnding(Chars, At) {
	static Endings := Map(".", 1, "!", 1, "?", 1, ":", 1, ";", 1, "…", 1)
	return Chars[At] == "`n" || Chars[At] == "`r" || (Endings.Has(Chars[At]) && _TypedSum_IsSpace(_TypedSum_At(Chars, At + 1)))
}

; The next index from At, by Step, that is neither a space nor one of Signs.
_Quick_Past(Chars, At, Step, Signs := "") {
	while (Char := _TypedSum_At(Chars, At)) != "" && (_TypedSum_IsSpace(Char) || InStr(Signs, Char))
		At += Step
	return At
}

; The tokens of the question a text ends with, 0 when it ends with none.
_Quick_Question(Fold, Before, Decimal) {
	global QUICK_LONGEST
	if !RegExMatch(Before, "=\s*$")
		return 0
	Chars := _TypedSum_Chars(Before)
	Finish := _Quick_Past(Chars, _Quick_Past(Chars, Chars.Length, -1) - 1, -1, "?？")
	From := Finish
	while (From > 0 && !_Quick_IsEnding(Chars, From)) {
		if (Finish - From > QUICK_LONGEST)
			return 0
		From -= 1
	}
	From := _Quick_Past(Chars, From + 1, 1, "¿")
	if (From > Finish)
		return 0
	Reader := _QuickReader(Fold, Chars, Decimal, From, Finish)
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
		this.FoldMap := Fold, this.ByFirst := Map(), this.Words := Map(), this.Tried := 0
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
	; @param Entry {Object} { Kind, Id, Rank }: Rank says which of two ids goes first.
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
		for List, Kind in Map("links", "link", "fillers", "filler", "ones", "one") {
			for Word in Words[List]
				this.Add(Word, { Kind: Kind, Id: "", Rank: 0 })
		}
	}

	; What the phrase costs at At, -1 when it does not stand there.
	static Cost(Phrase, Tokens, At) {
		global QUICK_COST_CASE
		Cost := 0
		for Word in Phrase.Tokens {
			Index := At + A_Index - 1
			if (Index > Tokens.Length || Tokens[Index].Fold !== Word.Fold)
				return -1
			if (Phrase.IsSign && Tokens[Index].Typed !== Word.Typed)
				Cost := QUICK_COST_CASE
		}
		return Cost
	}

	; Calls Found(Items, Cost) for every way to read the tokens whole.
	Read(Tokens, Found) {
		this.Tried := 0
		this.Walk(Tokens, 1, 0, [], Found)
	}

	Walk(Tokens, At, Cost, Items, Found) {
		global QUICK_TRIED
		this.Tried += 1
		if (this.Tried > QUICK_TRIED)
			return
		if (At > Tokens.Length) {
			Found(Items, Cost)
			return
		}
		Token := Tokens[At]
		for Phrase in this.ByFirst.Get(Token.Fold, []) {
			More := _QuickLexicon.Cost(Phrase, Tokens, At)
			if (More < 0)
				continue
			IsKept := Phrase.Entry.Kind != "filler"
			if IsKept
				Items.Push(Phrase.Entry)
			this.Walk(Tokens, At + Phrase.Tokens.Length, Cost + More, Items, Found)
			if IsKept
				Items.Pop()
		}
		if (Token.Number != "")
			this.WalkNumber(Tokens, At + 1, Cost, Items, Found, Token.Number)
		if (Token.Minus && At < Tokens.Length)
			this.WalkNumber(Tokens, At + 2, Cost, Items, Found, -Tokens[At + 1].Number)
	}

	WalkNumber(Tokens, After, Cost, Items, Found, Value) {
		Items.Push({ Kind: "number", Value: Value })
		this.Walk(Tokens, After, Cost, Items, Found)
		Items.Pop()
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
		global QUICK_REPAIRED_FROM
		Unknown := 0
		for Token in Tokens {
			if (Token.Number != "" || Token.Minus || this.Words.Has(Token.Fold))
				continue
			if Unknown
				return
			Unknown := A_Index
		}
		if !Unknown
			return
		Token := Tokens[Unknown], Typed := _TypedSum_Chars(Token.Fold)
		if (Typed.Length < QUICK_REPAIRED_FROM)
			return
		for Word in this.Words {
			if (StrLen(Word) < QUICK_REPAIRED_FROM || Abs(StrLen(Word) - StrLen(Token.Fold)) > 2)
				continue
			Letters := _TypedSum_Chars(Word)
			if (Letters.Length < QUICK_REPAIRED_FROM || !_QuickLexicon.IsOneSlip(Typed, Letters))
				continue
			Tokens[Unknown] := { Fold: Word, Typed: Word, Number: "", Minus: false }
			With(Tokens)
		}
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
		global QUICK_SIGN_BYTES
		this.ById := Map()
		for Language in Languages
			Language.Owners := _QuickUnits.Owners(Lexicon, Data, Language.Code)
		for Unit in Data["units"] {
			Id := Unit["id"], Entry := { Kind: "unit", Id: Id, Rank: A_Index }
			this.ById[Id] := { Id: Id, Dimension: Unit["dimension"], Factor: Unit["factor"], Offset: Unit.Get("offset", 0),
				Variant: Unit.Get("variant", ""), Sign: Unit["sign"], SignIn: Unit.Get("sign_in", Map()) }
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
		global QUICK_SIGN_BYTES
		return StrPut(Name, "UTF-8") - 1 <= QUICK_SIGN_BYTES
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
		if !Unit {
			; « $ 25 », « km 10 en miles »: the unit written first.
			Unit := this.UnitAt(Parts, At - 1)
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

	; What the items ask, 0 for nothing: { Amount, From, To, Rank }.
	Meaning(Items) {
		Parts := [], First := 0
		for Item in Items {
			; The article that stands for 1: « a mile in feet ».
			Parts.Push(Item.Kind == "one" ? { Kind: "number", Value: 1.0 } : Item)
			if (!First && Parts[A_Index].Kind == "number")
				First := A_Index
		}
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
		return { Amount: Quantity.Amount, From: Quantity.Unit, To: Unit, Rank: Quantity.Rank + Target.Rank }
	}
}





; =========================
; =========================
; ======= 5/ Answer =======
; =========================
; =========================

; Keeps the best of the readings: { Id, Cost, Meaning, IsTied }.
_Quick_Weigh(Best, Meaning, Cost) {
	Id := Meaning.Amount . " " . Meaning.From.Id . " " . Meaning.To.Id
	if (Best.Id == Id) {
		Best.Cost := Min(Best.Cost, Cost)
		return
	}
	if (Best.Id == "" || Cost < Best.Cost || (Cost == Best.Cost && Meaning.Rank < Best.Meaning.Rank))
		Best.Id := Id, Best.Cost := Cost, Best.Meaning := Meaning, Best.IsTied := false
	else if (Cost == Best.Cost && Meaning.Rank == Best.Meaning.Rank)
		Best.IsTied := true
}

; The best reading of the tokens; its Id is "" when none means anything.
_Quick_Best(Prepared, Tokens) {
	Best := { Id: "", Cost: 0, Meaning: 0, IsTied: false }
	Found(Items, Cost) {
		Meaning := Prepared.Units.Meaning(Items)
		if Meaning
			_Quick_Weigh(Best, Meaning, Cost)
	}
	Prepared.Lexicon.Read(Tokens, Found)
	return Best
}

; The one reading that a single repaired slip gives. One slip that two words would
; explain is no slip anyone can be sure of.
_Quick_Repaired(Prepared, Tokens) {
	Seen := Map()
	With(Question) {
		Best := _Quick_Best(Prepared, Question)
		if (Best.Id != "")
			Seen[Best.Id] := Best
	}
	Prepared.Lexicon.Repairs(Tokens, With)
	if (Seen.Count != 1)
		return { Id: "", IsTied: false }
	for , Best in Seen
		return Best
}

; Writes the value asked for, rounded, with the decimal mark of the language; "" past the bounds.
_Quick_Value(Meaning, Decimal) {
	global QUICK_DIGITS, QUICK_LARGEST, QUICK_SMALLEST
	Value := (Meaning.Amount - Meaning.To.Offset) / Meaning.To.Factor
	if (Value == 0)
		return "0"
	if (Abs(Value) >= QUICK_LARGEST || Abs(Value) < QUICK_SMALLEST)
		return ""
	Places := Max(0, QUICK_DIGITS - (Floor(Ln(Abs(Value)) / Ln(10)) + 1))
	Text := Format("{:." . Places . "f}", Value)
	if (Places > 0)
		Text := RegExReplace(RegExReplace(Text, "0+$"), "\.$")
	return StrReplace(Text == "-0" ? "0" : Text, ".", Decimal)
}

/**
 * What a language needs to be read, from the shipped data, once per language.
 * @param {String} Language The language the user writes in; English is read too.
 * @returns {Object} For QuickAnswers_Of.
 */
QuickAnswers_Prepared(Language) {
	global _QuickPrepared, _SharedDir
	static English := "en"
	if _QuickPrepared.Has(Language)
		return _QuickPrepared[Language]
	Folder := _SharedDir . "\hotstrings\data\quick_answers\"
	Read(Path) => JsonParse(FileRead(Path, "UTF-8"))
	Words := Read(Folder . "words.json")["languages"]
	Codes := (Language == English || !Words.Has(Language)) ? [English] : [Language, English]
	Lexicon := _QuickLexicon(TextTargetFold())
	Languages := []
	for Code in Codes {
		Lexicon.AddWords(Words[Code])
		Languages.Push({ Code: Code, Glued: Words[Code].Get("glued", []), Names: Read(Folder . "languages\" . Code . ".json")["units"] })
	}
	return _QuickPrepared[Language] := { Language: Codes[1], Lexicon: Lexicon,
		Units: _QuickUnits(Lexicon, Read(Folder . "units.json"), Languages) }
}

/**
 * The answer to the question this text ends with, « = » included.
 * @param {String} Before The text up to the caret.
 * @param {Boolean} DecimalComma Whether the user's language parts decimals with a comma.
 * @param {Object} Prepared Of QuickAnswers_Prepared.
 * @param {VarRef} Variant Set to whose unit was read, « US », where another country gives
 *   its name to another size.
 * @returns {String} "" when the text ends with no question.
 */
QuickAnswers_Of(Before, DecimalComma, Prepared, &Variant := "") {
	Variant := ""
	Decimal := DecimalComma ? "," : "."
	Tokens := _Quick_Question(Prepared.Lexicon.FoldMap, Before, Decimal)
	if !Tokens
		return ""
	Best := _Quick_Best(Prepared, Tokens)
	if (Best.Id == "")
		Best := _Quick_Repaired(Prepared, Tokens)
	if (Best.Id == "" || Best.IsTied)
		return ""
	Value := _Quick_Value(Best.Meaning, Decimal)
	Unit := Best.Meaning.To
	Variant := Best.Meaning.From.Variant || Unit.Variant
	return Value == "" ? "" : Value . " " . Unit.SignIn.Get(Prepared.Language, Unit.Sign)
}

/**
 * The answer after the same space as stands before « = », as TypedSum_Written.
 * @param {VarRef} Variant As QuickAnswers_Of.
 * @returns {String} "" when the text ends with no question.
 */
QuickAnswers_Written(Before, DecimalComma, Prepared, &Variant := "") {
	Answer := QuickAnswers_Of(Before, DecimalComma, Prepared, &Variant)
	return Answer == "" ? "" : _TypedSum_SpaceBefore(Before) . Answer
}
