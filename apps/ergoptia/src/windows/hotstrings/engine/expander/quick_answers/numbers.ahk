; hotstrings/engine/expander/quick_answers/numbers.ahk

; ==============================================================================
; MODULE: Questions About Numbers (AutoHotkey port)
; DESCRIPTION:
; Answers « 255 en hexa = », « XIV romain = », « de 80 à 100 en % = », « 100 HT en
; TTC = », « 84 pour 3 personnes = », « 2d6 = » and « #ff8800 en rgb = ». A port of
; common/hotstrings/engine/matcher/answers/quick_answers/numbers.lua and its files, held to
; the same questions (common/tests/corpus/hotstrings/quick_numbers.cases.json and its
; drawn ones). The words and the limits are data, number_words.json.
;
; FEATURES & RATIONALE:
; 1. Each question names all it may hold: one part too many, and it is another one or
;    ordinary text.
; 2. Where the order decides, the offer shows what was read: « 18 / 24 », « 80 → 100 ».
; 3. A draw is made when it is answered, never for a reading that is left aside.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\codes.ahk
#Include %A_LineFile%\..\number_parts.ahk

; The rule of the questions about numbers: what its items mean, and what it answers.
class _QuickNumbers {
	; A larger whole number has digits a computer does not keep.
	static Largest := 2 ** 53
	; A reading has fewer parts than this.
	static First := 1000
	; How far apart the draws of a range are at most, as the shared draws.
	static WidestDraw := 2147483646

	; @param Languages {Array} { Code, Words = those of words.json }, the user's first.
	__New(Lexicon, Languages) {
		Data := _Quick_Data("number_words.json")
		; Codes: the patterns of what is one number, « 0xFF ».
		this.Reads := { Dates: false, IsPointed: false, Codes: Data["rule"]["codes"] }
		this.Kept := Lexicon, this.Rule := Data["rule"], this.Words := Data["languages"][Languages[1].Code]
		Own := Map(), Says := Map()
		for Word in this.Words["fillers"]
			Own[Lexicon.Key(Word)] := true
		for Language in Languages {
			Words := Data["languages"][Language.Code]
			this.AddNames(Words, Language.Words.Get("glued", []), A_Index == 1 ? Map() : Own, Says)
			for Name in Language.Words["links"] {
				Says[Lexicon.Key(Name)] := true
				Lexicon.Add(Name, { Kind: "link", Id: "", Rank: 0, Cost: 0 })
			}
		}
		for Kind, Signs in this.Rule["signs"] {
			for Sign in Signs
				Lexicon.Add(Sign, { Kind: Kind, Id: "", Rank: 0, Cost: 0 })
		}
		for Name, Sign in this.Rule["money"] {
			Says[Lexicon.Key(Name)] := true
			Lexicon.AddName(Name, { Kind: "money", Id: "", Rank: 0, Cost: 0, Sign: Sign }, false, [])
		}
		for Language in Languages {
			for List in [Language.Words["fillers"], Data["languages"][Language.Code]["fillers"]]
				this.AddSilent(List, Says)
		}
		Lexicon.AddFinder({ Find: (_, Tokens, At, With) => this.Find(Tokens, At, With),
			HasWord: (_, Word) => this.CodeOf(Word) != 0, EachWord: (*) => 0 })
	}

	; Puts the words of one language into the lexicon, but those of Silent.
	AddNames(Words, Glued, Silent, Says) {
		Add(Name, Kind, Value := 0) {
			Key := this.Kept.Key(Name)
			; The Polish « to » is no English one.
			if Silent.Has(Key)
				return
			Says[Key] := true
			this.Kept.AddName(Name, { Kind: Kind, Id: "", Rank: 0, Cost: 0, Value: Value, Typed: "" }, false, Glued)
		}
		for Mark in this.Rule["marks"] {
			for Name in Words[Mark]
				Add(Name, Mark == "percent_word" ? "percent" : Mark)
		}
		for Name, Value in Words["numbers"]
			Add(Name, "number", Value)
		for Name, Base in Words["bases"]
			Add(Name, "base", Base)
	}

	; A word that says something is never read as saying nothing.
	AddSilent(Words, Says) {
		Silent := []
		for Word in Words {
			if !Says.Has(this.Kept.Key(Word))
				Silent.Push(Word)
		}
		this.Kept.AddFillers(Silent)
	}

	CodeOf(Word) => _QuickCodes.OfWord(Word, this.Rule["roman"], this.Rule["largest_roman"])

	; The words that write a number, « XIV », « FF ».
	Find(Tokens, At, With) {
		Token := Tokens[At]
		Code := Token.Number == "" && !Token.Code ? this.CodeOf(Token.Typed) : 0
		if Code
			With(1, { Kind: "code", Code: Code })
	}

	IsAsked(Tokens) => true
	Lexicon() => this.Kept

	; What the items ask, 0 for nothing: { Id, Rank, Cost, Answer(Decimal, Clock) }.
	Meaning(Items, Clock) {
		Asked := _QuickNumberParts(Items, this.Words["percent_first"])
		if Asked.IsUnsure
			return 0
		for Question in this.Rule["questions"] {
			Answer := this.%Question["id"]%(Asked)
			if !Answer
				continue
			; Two readings of one answer are one, and a draw has none yet.
			Said := Question.Has("is_drawn") ? "" : Answer(".", 0).Text
			; A phrase of several words is read whole before its words are.
			return { Id: A_Index . " " . Said, Rank: A_Index * _QuickNumbers.First + Items.Length, Cost: 0, Answer: Answer }
		}
		return 0
	}

	Answer(Meaning, Decimal, Clock, &Shown) {
		Answer := Meaning.Answer
		Said := Answer(Decimal, Clock)
		Shown := Said.Shown
		return Said.Text
	}





	; ==========================
	; ==========================
	; ======= 1/ Writing =======
	; ==========================
	; ==========================

	; An answer that no mark of the language changes.
	static Fixed(Text, Shown := "") => (*) => { Text: Text, Shown: Shown }

	; Writes a number, with two decimals at most; IsMoney: the two once there is one.
	static Written(Value, Decimal, IsMoney := false) {
		Cents := Floor(Abs(Value) * 100 + 0.5)
		Text := Format("{:d}", Cents // 100), Rest := Mod(Cents, 100)
		if (Rest > 0) {
			Digits := Format("{:02d}", Rest)
			Text .= Decimal . (IsMoney ? Digits : RTrim(Digits, "0"))
		}
		return (Value < 0 && Cents > 0 ? "−" : "") . Text
	}

	Percent(Value, Decimal) => StrReplace(this.Words["percent"], "{0}", _QuickNumbers.Written(Value, Decimal))

	; Writes an amount with the money it was typed with.
	static Amount(Number, Value, Decimal) {
		Text := this.Written(Value, Decimal, true)
		if (Number.Sign == "")
			return Text
		return Number.IsSignFirst ? Number.Sign . Text : Text . " " . Number.Sign
	}





	; ============================
	; ============================
	; ======= 2/ Spellings =======
	; ============================
	; ============================

	static IsWhole(Value) => Value != "" && Value >= 0 && Value <= this.Largest && Value == Floor(Value)

	; The base a number is typed in and the one it is asked in, where two are named.
	static TwoBases(Asked, Source, &To) {
		One := Asked.Bases[1], Other := Asked.Bases[2]
		IsOneAsked := One.Before == "link", IsOtherAsked := Other.Before == "link"
		if (IsOneAsked == IsOtherAsked) {
			; « convert binary 1010 decimal »: the one that touches the number is its own.
			IsOneAsked := Abs(One.At - Source.At) > 1, IsOtherAsked := Abs(Other.At - Source.At) > 1
			if (IsOneAsked == IsOtherAsked)
				IsOneAsked := false
		}
		To := IsOneAsked ? One.Value : Other.Value
		return IsOneAsked ? Other.Value : One.Value
	}

	; The base digits are typed in, 0 when nothing says it, and To the one they are asked in.
	static BasesOf(Asked, Source, Digits, &To) {
		HasLetters := Digits ~= "[a-f]"
		To := 0
		if (Asked.Bases.Length == 2)
			return this.TwoBases(Asked, Source, &To)
		Named := Asked.Bases.Length ? Asked.Bases[1] : 0
		if Asked.Has("roman")
			return Named ? Named.Value : HasLetters ? 16 : 10
		if !Named
			return 0
		if HasLetters {
			To := Named.Value == 16 ? 10 : Named.Value
			return 16
		}
		; « 1010 binaire »: the number is binary; « 255 hexa »: it is asked in base sixteen.
		if (Named.Value == 2 && Named.Before != "link" && Named.After != "link" && !(Digits ~= "[^01]")) {
			To := 10
			return 2
		}
		To := Named.Value
		return 10
	}

	; The number of a question about the way it is written, 0 for none: { Value, From, To, Digits }.
	static SourceOf(Asked) {
		Source := Asked.Numbers.Length ? Asked.Numbers[1] : Asked.Codes[1]
		Code := Source.Code, Count := Asked.Bases.Length
		if (Code && Code.Value != "") {
			if (Count > 1)
				return 0
			Digits := this.IsWhole(Code.Value) ? _QuickCodes.ToBase(Code.Value, Code.Radix) : ""
			return { Value: Code.Value, From: Code.Radix, To: Count ? Asked.Bases[1].Value : 10, Digits: Digits }
		}
		Digits := StrLower(Code ? Code.Digits : Source.Typed)
		if (Code && Code.Roman && (Asked.Has("roman") || Code.Digits == ""))
			return 0
		; « DC en décimal » is 600 and 220.
		if ((Code && Code.Roman && Count < 2) || !(Digits ~= "^[0-9a-f]+$"))
			return 0
		From := this.BasesOf(Asked, Source, Digits, &To)
		return From ? { Value: _QuickCodes.ValueOf(Digits, From), From: From, To: To, Digits: StrUpper(Digits) } : 0
	}

	; « 255 en hexa », « 0xFF », « 2027 en chiffres romains ».
	Spelling(Asked) {
		static Subscripts := Map(2, "₂", 8, "₈", 16, "₁₆")
		if (Asked.Percent || Asked.Bases.Length > 2 || !(Asked.HoldsOnly(1, 0, "roman", "of") || Asked.HoldsOnly(0, 1, "roman", "of")))
			return 0
		Source := _QuickNumbers.SourceOf(Asked)
		if (!Source || !_QuickNumbers.IsWhole(Source.Value) || Source.From == Source.To)
			return 0
		Shown := Source.From == 10 ? "" : Source.Digits . Subscripts[Source.From]
		if Asked.Has("roman") {
			if (Source.Value == 0 || Source.Value > this.Rule["largest_roman"])
				return 0
			return _QuickNumbers.Fixed(_QuickCodes.ToRoman(Source.Value, this.Rule["roman"]), Shown)
		}
		return _QuickNumbers.Fixed(this.Rule["prefixes"].Get(String(Source.To), "") . _QuickCodes.ToBase(Source.Value, Source.To), Shown)
	}

	; « XIV romain en chiffres », « MMXXVII en nombre ».
	Roman(Asked) {
		if (Asked.Percent || !Asked.HoldsOnly(0, 1, "roman") || Asked.Bases.Length > 1)
			return 0
		Code := Asked.Codes[1].Code, Named := Asked.Bases.Length ? Asked.Bases[1].Value : 0
		if (!Code.Roman || (Named && Named != 10) || !(Named || Asked.Has("roman")))
			return 0
		return !Asked.Has("roman") && Code.Digits != "" ? 0 : _QuickNumbers.Fixed(String(Code.Roman))
	}

	; The hue, the saturation and the lightness of a color, as they are written.
	static HslOf(Levels) {
		Red := Levels[1] / 255, Green := Levels[2] / 255, Blue := Levels[3] / 255
		Most := Max(Red, Green, Blue), Least := Min(Red, Green, Blue), Light := (Most + Least) / 2, Range := Most - Least
		Hue := 0, Saturation := 0
		if (Range != 0) {
			Hue := Most == Red ? (Green - Blue) / Range + (Green < Blue ? 6 : 0) : Most == Green ? (Blue - Red) / Range + 2
				: (Red - Green) / Range + 4
			Saturation := Range / (1 - Abs(2 * Light - 1))
		}
		return Format("hsl({:.0f}, {:.0f}%, {:.0f}%)", Hue * 60, Saturation * 100, Light * 100)
	}

	; « #ff8800 en rgb », « rgb(255, 136, 0) en hexa ».
	Color(Asked) {
		if (Asked.Percent || !Asked.HoldsOnly(0, 1, "rgb", "hsl", "of", "from", "to") || Asked.Bases.Length > 1)
			return 0
		Code := Asked.Codes[1].Code, IsNamed := Asked.Bases.Length > 0
		if (!Code.Color || (IsNamed && Asked.Bases[1].Value != 16))
			return 0
		if Asked.Has("hsl")
			return _QuickNumbers.Fixed(_QuickNumbers.HslOf(Code.Color))
		; « couleur de fond : #F5F5F5 » asks for nothing.
		if (!IsNamed && !Asked.Has("rgb"))
			return 0
		if Code.IsLevels
			return _QuickNumbers.Fixed(Format("#{:02X}{:02X}{:02X}", Code.Color*))
		return IsNamed ? 0 : _QuickNumbers.Fixed(Format("rgb({:d}, {:d}, {:d})", Code.Color*))
	}





	; ==============================
	; ==============================
	; ======= 3/ Percentages =======
	; ==============================
	; ==============================

	; « de 80 à 100 en % », « augmentation 80 → 100 ».
	Change(Asked) {
		if (Asked.Percent || Asked.Bases.Length || !Asked.HoldsOnly(2, 0, "change", "share", "from", "to"))
			return 0
		if !(Asked.Has("change") || (Asked.Has("share") && Asked.Has("to")))
			return 0
		First := Asked.InOrder("to", &Second)
		if (First <= 0 || Second < 0)
			return 0
		Value := (Second - First) / First * 100
		return (Decimal, *) => { Text: (Value > 0 ? "+" : "") . this.Percent(Value, Decimal),
			Shown: _QuickNumbers.Written(First, Decimal) . " → " . _QuickNumbers.Written(Second, Decimal) }
	}

	; « 18 sur 24 en % », « quel % de 24 est 18 », « 18/24 en % ».
	Share(Asked) {
		if (!(Asked.Has("share") || Asked.Has("ratio")) || Asked.Percent || Asked.Bases.Length)
			return 0
		if Asked.HoldsOnly(1, 0, "share") {
			One := Asked.Numbers[1]
			if !(InStr(One.Typed, "/") || One.Value != Floor(One.Value))
				return 0
			return (Decimal, *) => { Text: this.Percent(One.Value * 100, Decimal), Shown: "" }
		}
		if !Asked.HoldsOnly(2, 0, "share", "ratio", "of", "among", Asked.Has("ratio") ? "to" : "")
			return 0
		Part := Asked.InOrder("of", &Whole)
		; « 80の20は何% »: the whole is said before the word.
		if (Asked.Numbers[1].After == "among")
			Part := Asked.Numbers[2].Value, Whole := Asked.Numbers[1].Value
		if (Whole == 0)
			return 0
		return (Decimal, *) => { Text: this.Percent(Part / Whole * 100, Decimal),
			Shown: _QuickNumbers.Written(Part, Decimal) . " / " . _QuickNumbers.Written(Whole, Decimal) }
	}

	; What is taken off an amount, in percent, 0 for nothing, and the amount.
	static TakenOff(Asked, &Amount) {
		if Asked.Percent {
			if (!Asked.Has("discount") || !Asked.HoldsOnly(1, 0, "discount", "of", "among", "from", "to"))
				return 0
			Amount := Asked.Numbers[1]
			; « solde -40 % »
			return Abs(Asked.Percent.Value)
		}
		IsPaid := Asked.Has("paid_tenths")
		if (!(IsPaid || Asked.Has("tenth")) || !Asked.HoldsOnly(2, 0, "paid_tenths", "tenth", "discount", "of", "among"))
			return 0
		IsFirst := Asked.Numbers[1].After == "tenth" || Asked.Numbers[1].After == "paid_tenths"
		Amount := Asked.Numbers[IsFirst ? 2 : 1], Tenths := Asked.Numbers[IsFirst ? 1 : 2].Value
		; « 3割 » are thirty percent, and « 85折 » eighty-five.
		if (Tenths < 10)
			Tenths *= 10
		return IsPaid ? 100 - Tenths : Tenths
	}

	; « 15 % de remise sur 80 », « 299打8折 ».
	Discount(Asked) {
		if Asked.Bases.Length
			return 0
		Percent := _QuickNumbers.TakenOff(Asked, &Amount)
		if (Percent <= 0 || Percent > 100)
			return 0
		return (Decimal, *) => { Text: _QuickNumbers.Amount(Amount, Amount.Value * (1 - Percent / 100), Decimal),
			Shown: _QuickNumbers.Written(Amount.Value, Decimal) . " − " . this.Percent(Percent, Decimal) }
	}





	; ==========================
	; ==========================
	; ======= 4/ Amounts =======
	; ==========================
	; ==========================

	; What the amount of a question about a tax is multiplied by, 0 when nothing says it.
	; @param IsAskedLast {Boolean} Whether what is asked ends the question, as in Chinese.
	static TaxFactor(Asked, Rate, IsAskedLast) {
		At := Asked.Numbers[1].At, HasNet := Asked.Has("net"), HasGross := Asked.Has("gross")
		if (Asked.Has("added") || (Asked.Has("plus") && Asked.Has("vat")))
			return 1 + Rate
		if Asked.Has("removed")
			return 1 / (1 + Rate)
		if !(HasNet || HasGross)
			return Rate
		if (HasNet && HasGross) {
			Net := Asked.MarkAt("net", &IsNetAsked), Gross := Asked.MarkAt("gross", &IsGrossAsked)
			if (IsNetAsked == IsGrossAsked)
				IsNetAsked := Abs(Net - At) > 1, IsGrossAsked := Abs(Gross - At) > 1
			; « 不含税5000元含税多少 »
			if (IsNetAsked == IsGrossAsked && IsAskedLast)
				IsGrossAsked := Gross > Net, IsNetAsked := !IsGrossAsked
			return IsNetAsked == IsGrossAsked ? 0 : IsGrossAsked ? 1 + Rate : 1 / (1 + Rate)
		}
		; « combien de TVA sur 340 HT »
		Vat := Asked.MarkAt("vat", &_)
		if (Vat && Vat < At)
			return HasNet ? Rate : Rate / (1 + Rate)
		; « 100 HT, TVA 5,5 % »: the other one is asked for.
		Asked.MarkAt(HasNet ? "net" : "gross", &IsAsked)
		return HasNet == IsAsked ? 1 / (1 + Rate) : 1 + Rate
	}

	; « 100 HT en TTC », « TVA de 100 », « 120 TTC en HT à 5,5 % ».
	Tax(Asked) {
		Percent := Asked.Percent, Usual := this.Words.Get("vat_rate", 0), Count := 1
		if (!Percent && Asked.Numbers.Length == 2 && Asked.Numbers[2].Before == "vat")
			; « 96 TTC en HT, TVA 5,5 »
			Percent := Asked.Numbers[2], Count := 2
		HasNet := Asked.Has("net"), HasGross := Asked.Has("gross")
		IsTax := Asked.Has("vat") || Asked.Has("added") || Asked.Has("removed") || (HasNet && HasGross) || ((HasNet || HasGross) && Percent)
		if (!IsTax || Asked.Bases.Length || !(Percent || Usual)
			|| !Asked.HoldsOnly(Count, 0, "vat", "added", "removed", "net", "gross", "of", "to", "from", "plus"))
			return 0
		Rate := Percent ? Percent.Value : Usual["percent"]
		Factor := _QuickNumbers.TaxFactor(Asked, Rate / 100, this.Words["asked_last"])
		if !Factor
			return 0
		Amount := Asked.Numbers[1]
		return (Decimal, *) => { Text: _QuickNumbers.Amount(Amount, Amount.Value * Factor, Decimal),
			Shown: this.Percent(Rate, Decimal) . (Percent ? "" : ", " . Usual["country"]) }
	}

	; What is shared, and how many people share it.
	static SharesOf(Asked, &Count) {
		Amount := Asked.Numbers[1]
		if (Asked.Numbers.Length == 1) {
			Count := 1
			return Amount
		}
		People := Asked.Numbers[2]
		if ((Amount.After == "people" && People.After != "people") || (Asked.Has("people") && People.Sign != "" && Amount.Sign == ""))
			Amount := People, People := Asked.Numbers[1]
		Count := People.Value
		return Amount
	}

	; « 84 pour 3 personnes », « addition 84 à 3 avec 10 % de pourboire ».
	Bill(Asked) {
		HasPeople := Asked.Has("people")
		if (!(HasPeople || Asked.Has("split")) || (Asked.Percent ? 1 : 0) != (Asked.Has("tip") ? 1 : 0) || Asked.Bases.Length)
			return 0
		if !(Asked.HoldsOnly(2, 0, "people", "split", "tip", "of", "to", "plus")
			|| (HasPeople && Asked.HoldsOnly(1, 0, "people", "split") && InStr(Asked.Numbers[1].Typed, "/")))
			return 0
		Amount := _QuickNumbers.SharesOf(Asked, &Count)
		if (Count != Floor(Count) || Count < 1 || Count > this.Rule["most_people"])
			return 0
		Total := Amount.Value * (1 + (Asked.Percent ? Asked.Percent.Value : 0) / 100), Shares := Integer(Count)
		return (Decimal, *) => { Text: _QuickNumbers.Amount(Amount, Total / Shares, Decimal),
			Shown: Shares > 1 ? _QuickNumbers.Written(Total, Decimal, true) . " / " . Shares : "" }
	}





	; ========================
	; ========================
	; ======= 5/ Draws =======
	; ========================
	; ========================

	; « 2d6 », « dé », « lancer 2 dés ».
	Dice(Asked) {
		Count := 1, Sides := this.Rule["default_sides"]
		if (Asked.Bases.Length || Asked.Percent)
			return 0
		if (Asked.HoldsOnly(0, 1, "dice") && Asked.Codes[1].Code.Dice)
			Count := Asked.Codes[1].Code.Dice[1], Sides := Asked.Codes[1].Code.Dice[2]
		else if (Asked.Has("dice") && Asked.HoldsOnly(1, 0, "dice"))
			Count := Asked.Numbers[1].Value
		else if !(Asked.Has("dice") && Asked.HoldsOnly(0, 0, "dice"))
			return 0
		if (Count != Floor(Count) || Count < 1 || Count > this.Rule["most_dice"] || Sides < 2 || Sides > this.Rule["most_sides"])
			return 0
		return (Decimal, Clock) => _QuickNumbers.Thrown(Integer(Count), Sides, Clock)
	}

	static Thrown(Count, Sides, Clock) {
		Sum := 0, Thrown := ""
		loop Count {
			One := Clock.Draw(Sides)
			Sum += One, Thrown .= (A_Index > 1 ? " + " : "") . One
		}
		return { Text: String(Sum), Shown: Count > 1 ? Thrown : "" }
	}

	; « pile ou face ».
	Coin(Asked) {
		if (!Asked.Has("coin") || !Asked.HoldsOnly(0, 0, "coin") || Asked.Bases.Length || Asked.Percent)
			return 0
		Sides := this.Words["sides"]
		return (Decimal, Clock) => { Text: Sides[Clock.Draw(Sides.Length)], Shown: "" }
	}

	; « nombre au hasard entre 1 et 10 ».
	Random(Asked) {
		Numbers := Asked.Numbers, Count := Numbers.Length
		if (!Asked.Has("random") || Asked.Percent || Count > 2 || !Asked.HoldsOnly(Count, 0, "random", "from", "to", "of"))
			return 0
		for Named in Asked.Bases {
			; « nombre » is also how a number is written.
			if (Named.Value != 10)
				return 0
		}
		First := Count == 2 ? Numbers[1].Value : 1, Last := Count == 0 ? this.Rule["default_draw"] : Numbers[Count].Value
		Low := Min(First, Last), High := Max(First, Last)
		if (Low != Floor(Low) || High != Floor(High) || Low == High || High - Low >= _QuickNumbers.WidestDraw)
			return 0
		return (Decimal, Clock) => { Text: Format("{:.0f}", Low + Clock.Draw(Integer(High - Low + 1)) - 1),
			Shown: Format("{:.0f} → {:.0f}", Low, High) }
	}
}
