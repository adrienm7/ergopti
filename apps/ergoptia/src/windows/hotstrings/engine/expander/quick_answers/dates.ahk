; hotstrings/engine/expander/quick_answers/dates.ahk

; ==============================================================================
; MODULE: Questions About Days (AutoHotkey port)
; DESCRIPTION:
; Answers « dans 3 semaines = », « 25/12 - aujourd'hui = » and « lundi prochain = »
; from the parts the lexicon of quick_answers.ahk finds. A port of common/hotstrings/
; engine/matcher/answers/quick_answers/dates.lua, date_parts.lua and date_days.lua,
; held to the same questions (common/tests/corpus/hotstrings/quick_dates.cases.json).
;
; FEATURES & RATIONALE:
; 1. A day is written in full with its name, and a number of days with the two days it
;    was counted between: a wrong reading shows at once.
; 2. « 25 décembre » alone asks for nothing, and gives nothing.
; 3. The arithmetic of the calendar is that of the templates (datetime.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

; The words of every language and the limits a question about a day is read with.
_QuickDates_Data() {
	static Data := _Quick_Data("date_words.json")
	return Data
}

; One of those limits, by its name.
_QuickDates_Rule(Name) => _QuickDates_Data()["rule"][Name]

; The year, the month and the day of a day counted from 1970.
_QuickDates_Civil(Day, &Year, &Month, &OfMonth) {
	Parts := _HsTplCivilFromDays(Day)
	Year := Parts[1], Month := Parts[2], OfMonth := Parts[3]
}

_QuickDates_Modulo(Value, Divisor) => Value - _HsTplFloorDiv(Value, Divisor) * Divisor





; =======================
; =======================
; ======= 1/ Days =======
; =======================
; =======================

; Which day a part of a question is, as a number of days since 1970. A date is
; { Relative } | { Weekday, Shift, IsInWeek } | { Year, Month, Day, Shift }, "" where it
; says nothing.
class _QuickDay {
	static Week := 7
	static Months := 12
	static Century := 100

	static Make(Parts) {
		Date := { Relative: "", Weekday: "", Shift: "", IsInWeek: false, Year: "", Month: "", Day: "", Said: "" }
		for Name, Value in Parts.OwnProps()
			Date.%Name% := Value
		return Date
	}

	; The day of a date in a year, "" when it does not exist.
	static InYear(Date, Year) {
		if (Date.Month < 1 || Date.Month > _QuickDay.Months || Date.Day < 1 || Date.Day > _HsTplMonthLength(Year, Date.Month))
			return ""
		return _HsTplDaysFromCivil(Year, Date.Month, Date.Day)
	}

	; The year « 90 » or « 2026 » is.
	static FullYear(Typed, ThisYear) {
		if (Typed >= _QuickDay.Century)
			return Typed
		Year := ThisYear - Mod(ThisYear, _QuickDay.Century) + Typed
		return Year > ThisYear + _QuickDates_Rule("coming_years") ? Year - _QuickDay.Century : Year
	}

	; The first time a date of every year or a day of the week comes, From included.
	; @param Step {Integer} 1 for the next one, -1 for the last one.
	static Nearest(Date, From, Step) {
		if (Date.Weekday != "")
			return From + Step * _QuickDates_Modulo(Step * (Date.Weekday - _HsTplWeekdayOf(From)), _QuickDay.Week)
		_QuickDates_Civil(From, &Year, &Month, &OfMonth)
		loop _QuickDates_Rule("years_tried") + 1 {
			Day := _QuickDay.InYear(Date, Year + Step * (A_Index - 1))
			if (Day != "" && (Day - From) * Step >= 0)
				return Day
		}
		return ""
	}

	; The day of a week, this one or another, « 下周一 ».
	static InWeek(Today, Weekday, Weeks) {
		Monday := Today - _QuickDates_Modulo(_HsTplWeekdayOf(Today) - 1, _QuickDay.Week)
		return Monday + _QuickDates_Modulo(Weekday - 1, _QuickDay.Week) + Weeks * _QuickDay.Week
	}

	; The day a date is, "" when it does not exist.
	; @param From {Integer|String} The day one without a year is counted from, today when "".
	; @param Step {Integer} 1 when it is still to come, -1 when it has passed.
	static Resolve(Date, Today, From := "", Step := 1) {
		if (Date.Relative != "")
			return Today + Date.Relative
		if (Date.Year != "")
			return _QuickDay.InYear(Date, Date.Year)
		if Date.IsInWeek
			return _QuickDay.InWeek(Today, Date.Weekday, Date.Shift)
		if (Date.Shift == 1 || Date.Shift == -1)
			Step := Date.Shift
		; « lundi » said on a Monday is another one, « ce lundi » is today.
		IsOther := Date.Weekday != "" && From == "" && Date.Shift !== 0
		return _QuickDay.Nearest(Date, (From == "" ? Today : From) + (IsOther ? Step : 0), Step)
	}

	; A day and a length of time later, or sooner when Count is below zero.
	static Moved(Day, Count, Unit) {
		if (Unit == "day" || Unit == "week")
			return Day + Count * (Unit == "week" ? _QuickDay.Week : 1)
		_QuickDates_Civil(Day, &Year, &Month, &OfMonth)
		Months := Year * _QuickDay.Months + Month - 1 + Count * (Unit == "year" ? _QuickDay.Months : 1)
		Year := _HsTplFloorDiv(Months, _QuickDay.Months), Month := _QuickDates_Modulo(Months, _QuickDay.Months) + 1
		return _HsTplDaysFromCivil(Year, Month, Min(OfMonth, _HsTplMonthLength(Year, Month)))
	}

	; How many whole units stand between two days.
	static CountOf(From, Last, Unit) {
		if (Unit == "day" || Unit == "week")
			return (Last - From) // (Unit == "week" ? _QuickDay.Week : 1)
		_QuickDates_Civil(From, &Year, &Month, &OfMonth), _QuickDates_Civil(Last, &LastYear, &LastMonth, &OfMonth)
		Count := Unit == "year" ? LastYear - Year : (LastYear - Year) * _QuickDay.Months + LastMonth - Month
		return _QuickDay.Moved(From, Count, Unit) > Last ? Count - 1 : Count
	}

	; How much time there is between two days, the sooner first: [{ Count, Unit }] in the
	; unit asked for and what is left of it, the zeros left out.
	static Between(First, Last, Unit) {
		Parts := [], From := First
		for One in _QuickDates_Rule("spent")[Unit] {
			Count := _QuickDay.CountOf(From, Last, One)
			From := _QuickDay.Moved(From, Count, One)
			if Count
				Parts.Push({ Count: Count, Unit: One })
		}
		return Parts.Length ? Parts : [{ Count: 0, Unit: Unit }]
	}
}





; ========================
; ========================
; ======= 2/ Parts =======
; ========================
; ========================

; Joins the items of a question into days, lengths of time and words that say what is
; asked: « 25 », « décembre » and « 2027 » are one day.
class _QuickDateReader {
	static LongestMonth := 31
	static Anything := 99999999

	; IsRead is false when a part is no part of a question.
	__New(Items, Today, IsDayFirst) {
		this.Items := Items, this.At := 1, this.IsDayFirst := IsDayFirst, this.Sign := "", this.Last := 0
		this.Days := [], this.Spans := [], this.Marks := Map(), this.Asked := "", this.Weeks := ""
		_QuickDates_Civil(Today, &Year, &Month, &OfMonth), this.ThisYear := Year
		this.IsRead := true
		while (this.IsRead && this.At <= Items.Length) {
			Kind := Items[this.At].Kind
			; What is no mark has its own way to be read, « ReadMonth ».
			if HasMethod(this, "Read" . Kind) {
				this.IsRead := this.%"Read" . Kind%()
				if (Kind != "span" && Kind != "number")
					this.Sign := ""
			} else
				this.Mark(Kind)
		}
	}

	Kind(Ahead := 0) => this.At + Ahead <= this.Items.Length ? this.Items[this.At + Ahead].Kind : ""
	Item(Ahead := 0) => this.Items[this.At + Ahead]

	Mark(Kind) {
		if (Kind == "plus" || Kind == "minus")
			this.Sign := Kind
		this.Marks[Kind] := true, this.At += 1, this.Last := 0
		; « numéro de la semaine prochaine »
		if (Kind == "week" && this.Kind() == "shift")
			this.WholeWeek(this.Item().Value, 1)
	}

	; The whole number at a place, "" when it is none or is larger than Most.
	Whole(Ahead, Most) {
		if (this.Kind(Ahead) != "number")
			return ""
		Item := this.Item(Ahead), Value := Item.Value
		if (Item.Date || Value != Floor(Value) || Value < 0 || Value > Most)
			return ""
		return Integer(Value)
	}

	; The year at the cursor, moved past it: « 2027 », never « 27 ».
	TakeYear() {
		Year := this.Whole(0, 10 * _QuickDates_Rule("shortest_year") - 1)
		if (Year == "" || Year < _QuickDates_Rule("shortest_year"))
			return ""
		this.At += this.Kind(1) == "year_signs" ? 2 : 1
		return Year
	}

	; Keeps a day, and moves past Length items.
	KeepDay(Parts, Length) {
		this.At += Length
		this.Last := _QuickDay.Make(Parts)
		this.Days.Push(this.Last)
		return true
	}

	; « 25/12/2027 »: the day first where the language puts it so, or where it can only be.
	TypedDate() {
		Numbers := this.Item().Date.Numbers
		if this.Item().Date.IsYearFirst
			return this.KeepDay({ Year: Numbers[1], Month: Numbers[2], Day: Numbers[3] }, 1)
		IsDayFirst := this.IsDayFirst
		if (Numbers[IsDayFirst ? 2 : 1] > _QuickDay.Months)
			IsDayFirst := !IsDayFirst
		return this.KeepDay({ Year: Numbers.Length == 3 ? _QuickDay.FullYear(Numbers[3], this.ThisYear) : "",
			Month: Numbers[IsDayFirst ? 2 : 1], Day: Numbers[IsDayFirst ? 1 : 2] }, 1)
	}

	; « 2027年12月25日 », « 12月25日 ».
	SignedDate() {
		Ahead := this.Kind(1) == "year_signs" ? 2 : 0
		Year := Ahead ? this.Whole(0, _QuickDateReader.Anything) : ""
		Month := this.Whole(Ahead, _QuickDay.Months), Day := this.Whole(Ahead + 2, _QuickDateReader.LongestMonth)
		if (Month == "" || Day == "" || this.Kind(Ahead + 1) != "month_signs")
			return false
		return this.KeepDay({ Year: Year, Month: Month, Day: Day }, Ahead + (this.Kind(Ahead + 3) == "day_signs" ? 4 : 3))
	}

	; « 25 décembre 2027 », « December 25 », « 25 December ».
	NamedMonth() {
		IsMonthFirst := this.Kind() == "month"
		Day := this.Whole(IsMonthFirst ? 1 : 0, _QuickDateReader.LongestMonth)
		if (Day == "" || this.Kind(IsMonthFirst ? 0 : 1) != "month")
			return false
		Month := this.Item(IsMonthFirst ? 0 : 1).Value
		this.At += 2
		return this.KeepDay({ Month: Month, Day: Day, Year: this.TakeYear() }, 0)
	}

	; Keeps a length of time with the sign before it.
	KeepSpan(Count, Unit, Length) {
		this.At += Length
		this.Spans.Push({ Count: Count, Unit: Unit, Sign: this.Sign }), this.Sign := ""
		return true
	}

	ReadNumber() {
		if this.Item().Date
			return this.TypedDate()
		if (this.SignedDate() || this.NamedMonth())
			return true
		Count := this.Kind(1) == "unit" ? this.Whole(0, _QuickDates_Rule("most")) : ""
		return Count != "" && this.KeepSpan(Count, this.Item(1).Value, 2)
	}

	ReadMonth() => this.NamedMonth()
	ReadRelative() => this.KeepDay({ Relative: this.Item().Value }, 1)
	ReadSpan() => this.KeepSpan(this.Item().Count, this.Item().Value, 1)

	; « lundi », « lundi prochain », « Monday December 25 », « 12月25日 土曜日 ».
	ReadWeekday() {
		Item := this.Item(), Shift := Item.Shift, Length := 1
		if (Shift == "" && this.Kind(1) == "shift")
			Shift := this.Item(1).Value, Length := 2
		if (Shift == "" && this.Last && this.Last.Month != "" && this.Last.Said == "") {
			this.Last.Said := Item.Value, this.At += 1
			return true
		}
		this.At += Length
		if (Shift == "" && (this.Kind() == "number" || this.Kind() == "month")) {
			IsDate := this.Kind() == "number" && this.Item().Date ? this.TypedDate() : this.SignedDate() || this.NamedMonth()
			if IsDate {
				this.Last.Said := Item.Value
				return true
			}
		}
		return this.KeepDay({ Weekday: Item.Value, Shift: Shift, IsInWeek: Item.IsInWeek }, 0)
	}

	; « prochain » before what it is about.
	ReadShift() {
		Shift := this.Item().Value, Next := this.Kind(1)
		if (Next == "weekday" && this.Item(1).Shift == "")
			return this.KeepDay({ Weekday: this.Item(1).Value, Shift: Shift }, 2)
		if (Next == "named")
			return this.KeepDay({ Month: this.Item(1).Month, Day: this.Item(1).Day, Shift: Shift }, 2)
		return Next == "unit" && this.Item(1).Value == "week" && this.WholeWeek(Shift, 2)
	}

	; « la semaine prochaine »: no day, but a week that has a number.
	WholeWeek(Shift, Length) {
		this.Weeks := Shift, this.At += Length
		return true
	}

	ReadUnit() {
		Unit := this.Item().Value
		if (Unit == "week" && this.Kind(1) == "shift")
			return this.WholeWeek(this.Item(1).Value, 2)
		if (this.Asked != "" && this.Asked != Unit)
			return false
		this.Asked := Unit, this.At += 1
		return true
	}

	ReadNamed() {
		Item := this.Item(), Shift := "", this.At += 1
		if (this.Kind() == "shift")
			Shift := this.Item().Value, this.At += 1
		return this.KeepDay({ Month: Item.Month, Day: Item.Day, Shift: Shift, Year: Shift == "" ? this.TakeYear() : "" }, 0)
	}

	; Whether one of these words was said.
	Says(Names*) {
		for Name in Names {
			if this.Marks.Has(Name)
				return true
		}
		return false
	}
}





; =========================
; =========================
; ======= 3/ Answer =======
; =========================
; =========================

; The rule of the questions about days, as _QuickConversion.
class _QuickDates {
	; The form a number takes repeats every hundred, from a hundred on.
	static Hundred := 100

	; @param Languages {Array} { Code, Words = those of words.json }, the user's first.
	__New(Lexicon, Languages) {
		this.Kept := Lexicon, Data := _QuickDates_Data(), this.Seen := Map(), this.Seen.CaseSense := "On"
		Says := Map()
		for Language in Languages {
			Language.Fillers := Language.Words["fillers"], Language.Glued := Language.Words.Get("glued", [])
			Language.Ones := Language.Words["ones"]
			Language.Words := Data["languages"][Language.Code], Language.Names := _Quick_Data("dates\" . Language.Code . ".json")
			Language.Typed := Map(), this.AddNames(Language, Says)
		}
		for Mark, Signs in Data["rule"]["signs"] {
			for Sign in Signs
				Lexicon.Add(Sign, _QuickDates.Entry(Mark))
		}
		; A word that says something is never read as saying nothing, but « är », which is
		; said like « år », a year, once its accent is gone, or the Polish « w ».
		for Language in Languages {
			Silent := []
			for Word in Language.Fillers {
				if !Says.Has(Lexicon.Key(Word))
					Silent.Push(Word)
			}
			for Word in Language.Words["fillers"] {
				if !Language.Typed.Has(Word)
					Silent.Push(Word)
			}
			Lexicon.AddFillers(Silent)
		}
		this.Words := Languages[1].Words, this.Names := Languages[1].Names
		this.Reads := { Dates: true, IsPointed: this.Words["point"], Codes: false }
	}

	static Entry(Kind, Value := "") {
		return { Kind: Kind, Id: "", Rank: 0, Cost: 0, Value: Value, Shift: "", IsInWeek: false, Count: 0, Month: "", Day: "", Date: 0, Typed: "" }
	}

	; Puts the names of one language into the lexicon.
	; @param Says {Map} Given the key of each.
	AddNames(Language, Says) {
		Words := Language.Words, Names := Language.Names
		; The same word may be said by two lists, and is one reading.
		Add(Name, Entry) {
			Key := this.Kept.Key(Name)
			Says[Key] := true, Language.Typed[Name] := true
			Id := Key . "|" . Entry.Kind . "|" . Entry.Value . "|" . Entry.Shift . "|" . Entry.Month
			if this.Seen.Has(Id)
				return
			this.Seen[Id] := true
			this.Kept.AddName(Name, Entry, false, Language.Glued)
		}
		for Mark in _QuickDates_Rule("marks") {
			for Name in Words[Mark]
				Add(Name, _QuickDates.Entry(Mark))
		}
		for List, Shift in Map("next", 1, "last", -1, "this", 0) {
			for Name in Words[List]
				Add(Name, _QuickDates.Entry("shift", Shift))
		}
		for From in [Words, Names] {
			for List, Kind in _QuickDates_Rule("lists") {
				for Name, Value in From.Get(List, Map())
					Add(Name, _QuickDates.Entry(Kind, Value))
			}
			for Name, Span in From["spans"] {
				Entry := _QuickDates.Entry("span", Span[2]), Entry.Count := Span[1]
				Add(Name, Entry)
			}
		}
		for From in [Words, Names] {
			for Name, Phrase in From["weekday_phrases"] {
				Entry := _QuickDates.Entry("weekday", Phrase[1]), Entry.Shift := Phrase[2], Entry.IsInWeek := Names["phrases_name_the_week"]
				Add(Name, Entry)
			}
		}
		for Name, Text in Words["named"] {
			Entry := _QuickDates.Entry("named"), Entry.Month := Integer(SubStr(Text, 1, 2)), Entry.Day := Integer(SubStr(Text, 4))
			Add(Name, Entry)
		}
		for Name in Language.Ones
			Add(Name, _QuickDates.Entry("number", 1))
	}

	IsAsked(Tokens) => true
	Lexicon() => this.Kept

	; Writes a day as the language does, « full » with the day of the week or « long ».
	WrittenDay(Day, Pattern) {
		Shown := this.Names["shown"]
		_QuickDates_Civil(Day, &Year, &Month, &OfMonth)
		Text := ""
		for Part in Shown[Pattern] {
			switch Part, true {
				case "EEEE": Text .= Shown["weekdays"][_HsTplWeekdayOf(Day) + 1]
				case "MMMM": Text .= Shown["months"][Month]
				case "M": Text .= Month
				case "d": Text .= OfMonth == 1 ? this.Words.Get("first", 1) : OfMonth
				case "y": Text .= Year
				default: Text .= Part
			}
		}
		return Text
	}

	; Writes a length of time, « 50 semaines 6 jours ».
	WrittenSpan(Parts) {
		Counts := this.Names["counts"], Text := ""
		for Part in Parts {
			At := Part.Count < _QuickDates.Hundred ? Part.Count : _QuickDates.Hundred + Mod(Part.Count, _QuickDates.Hundred)
			Form := Counts[Part.Unit][Integer(SubStr(Counts["plural"], At + 1, 1)) + 1]
			Text .= (A_Index > 1 ? " " : "") . StrReplace(Form, "{0}", Part.Count)
		}
		return Text
	}

	WrittenPair(First, Last) => this.WrittenDay(First, "long") . " → " . this.WrittenDay(Last, "long")

	; What is counted between two days, as { Answer, Shown }.
	Counted(First, Second, Unit) {
		if (First == "" || Second == "")
			return 0
		Sooner := Min(First, Second), Later := Max(First, Second)
		return { Answer: this.WrittenSpan(_QuickDay.Between(Sooner, Later, Unit || "day")), Shown: this.WrittenPair(Sooner, Later) }
	}

	; The ISO 8601 number of a week, with its Monday and its Sunday.
	WeekNumber(Day) {
		Monday := _QuickDay.InWeek(Day, 1, 0), Thursday := Monday + 3
		_QuickDates_Civil(Thursday, &Year, &Month, &OfMonth)
		Number := (Thursday - _HsTplDaysFromCivil(Year, 1, 1)) // _QuickDay.Week + 1
		return { Answer: String(Number), Shown: this.WrittenPair(Monday, Monday + _QuickDay.Week - 1) }
	}

	; The days of two dates, each without a year found from the other.
	BothDays(Parts, Today, &First, &Second) {
		One := Parts.Days[1], Other := Parts.Days[2]
		; « 25/12 - aujourd'hui »: the second is the sooner one.
		if Parts.Says("minus")
			One := Parts.Days[2], Other := Parts.Days[1]
		if (One.Relative == "" && One.Year == "" && One.Shift == "" && (Other.Relative != "" || Other.Year != "")) {
			Second := _QuickDay.Resolve(Other, Today)
			First := Second == "" ? "" : _QuickDay.Resolve(One, Today, Second, -1)
			return
		}
		First := _QuickDay.Resolve(One, Today)
		Second := First == "" ? "" : _QuickDay.Resolve(Other, Today, Other.Shift == "" ? First : "")
	}

	; An age, « 36 ans », in months and days before the first birthday.
	Age(Parts, Today) {
		if (Parts.Days.Length != 1 || Parts.Spans.Length > 0 || Parts.Days[1].Year == "")
			return 0
		Day := _QuickDay.Resolve(Parts.Days[1], Today)
		if (Day == "" || Day > Today)
			return 0
		Spent := _QuickDay.Between(Day, Today, "year")
		return { Answer: this.WrittenSpan(Spent[1].Unit == "year" ? [Spent[1]] : Spent), Shown: this.WrittenDay(Day, "long") }
	}

	; Where a length of time goes from a day: 1, -1, or 0 when nothing says it or two words
	; say otherwise.
	static Direction(Parts, Date) {
		Ahead := Parts.Says("after"), Ago := Parts.Says("before")
		; « 3 semaines plus tard » says from no day.
		if (!Date || (Date.Relative != "" && !Ahead && !Ago))
			Ahead := Parts.Says("ahead"), Ago := Parts.Says("ago")
		return Ahead - Ago
	}

	; The day a length of time away, "" when the question is none.
	static MovedDay(Parts, Today) {
		if (Parts.Days.Length > 1 || Parts.Asked != "" || Parts.Says("count", "age"))
			return ""
		Date := Parts.Days.Length ? Parts.Days[1] : 0
		Said := _QuickDates.Direction(Parts, Date), Day := Date ? _QuickDay.Resolve(Date, Today) : Today
		for Span in Parts.Spans {
			Sign := Span.Sign == "plus" ? 1 : Span.Sign == "minus" ? -1 : Said
			if (Day == "" || !Sign)
				return ""
			Day := _QuickDay.Moved(Day, Sign * Span.Count, Span.Unit)
		}
		return Day
	}

	; Whether the day of the week said with a date is its own.
	static AreSaidRight(Parts) {
		for Date in Parts.Days {
			if (Date.Said == "" || Date.Year == "")
				continue
			Day := _QuickDay.Resolve(Date, 0)
			if (Day == "" || _HsTplWeekdayOf(Day) != Date.Said)
				return false
		}
		return true
	}

	; What a question about one day and no length of time asks.
	OneDay(Parts, Today) {
		Date := Parts.Days[1], Unit := Parts.Asked
		Day := _QuickDay.Resolve(Date, Today, , Parts.Says("since", "ago", "after") ? -1 : 1)
		if (Day == "")
			return 0
		IsBounded := Parts.Says("until", "since"), HasAsked := Parts.Says("count") || Unit != ""
		if (Parts.Says("week") || (Unit == "week" && !IsBounded && !Parts.Says("count", "before", "ago", "ahead")))
			return this.WeekNumber(Day)
		; « jusqu'à lundi » is said in any sentence, « jusqu'au 25 décembre » asks.
		if (((IsBounded || Parts.Says("count")) && Date.Month != "") || (Parts.Says("count") && Unit != "")
			|| (HasAsked && (IsBounded || Parts.Says("before", "to", "ago", "ahead"))))
			return Date.Relative == 0 || Parts.Says("between") ? 0 : this.Counted(Today, Day, Unit)
		if (!(Parts.Says("which") || Date.Relative != "" || Date.Shift != "") || (Unit != "" && Unit != "day"))
			return 0
		return { Answer: this.WrittenDay(Day, "full"), Shown: "" }
	}

	; The day a length of time leads to, and the one it was counted from.
	Away(Parts, Today) {
		Day := _QuickDates.MovedDay(Parts, Today)
		if (Day == "")
			return 0
		if Parts.Says("week")
			return this.WeekNumber(Day)
		Date := Parts.Days.Length ? Parts.Days[1] : 0
		return { Answer: this.WrittenDay(Day, "full"),
			Shown: Date && Date.Relative == "" ? this.WrittenDay(_QuickDay.Resolve(Date, Today), "long") : "" }
	}

	; What a question asks, as { Answer, Shown }, 0 for nothing.
	AnswerOf(Parts, Today) {
		Days := Parts.Days.Length, Spans := Parts.Spans.Length, Unit := Parts.Asked
		if !_QuickDates.AreSaidRight(Parts)
			return 0
		if Parts.Says("age")
			return this.Age(Parts, Today)
		if (Parts.Weeks != "") {
			if (Days + Spans > 0 || !(Parts.Says("week") || Unit == "week"))
				return 0
			return this.WeekNumber(Today + Parts.Weeks * _QuickDay.Week)
		}
		if (Spans > 0)
			return this.Away(Parts, Today)
		if (Days == 2) {
			IsCounted := Unit != "" || Parts.Says("minus", "between") || Parts.Says("until", "since", "to", "count")
			if (!IsCounted || Parts.Says("week", "plus"))
				return 0
			this.BothDays(Parts, Today, &First, &Second)
			return this.Counted(First, Second, Unit)
		}
		if (Days == 1)
			return this.OneDay(Parts, Today)
		if (Days > 2 || Unit != "")
			return 0
		if Parts.Says("week")
			return this.WeekNumber(Today)
		return Parts.Says("which") ? { Answer: this.WrittenDay(Today, "full"), Shown: "" } : 0
	}

	; What the items ask, already answered: two readings that give one answer are one.
	Meaning(Items, Clock) {
		Instant := Clock.Now()
		Today := _HsTplFloorDiv(Instant + Clock.OffsetAt(Instant), _QuickTimes_Rule("day"))
		Parts := _QuickDateReader(Items, Today, this.Names["day_first"])
		Found := Parts.IsRead ? this.AnswerOf(Parts, Today) : 0
		; « après-demain » is one word before it is « après » and « demain ».
		return Found ? { Id: Found.Answer . "|" . Found.Shown, Rank: Items.Length, Cost: 0, Answer: Found.Answer, Shown: Found.Shown } : 0
	}

	Answer(Meaning, Decimal, Clock, &Shown) {
		Shown := Meaning.Shown
		return Meaning.Answer
	}
}
