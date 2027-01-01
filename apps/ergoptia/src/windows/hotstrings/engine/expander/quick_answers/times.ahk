; hotstrings/engine/expander/quick_answers/times.ahk

; ==============================================================================
; MODULE: Hours Of Other Places (AutoHotkey port)
; DESCRIPTION:
; Answers « heure New York = » and « 15 h Paris à New York = » from the parts the
; lexicon of quick_answers.ahk finds. A port of common/hotstrings/engine/matcher/
; answers/quick_answers/times.lua and zones.lua, held to the same questions
; (common/tests/corpus/hotstrings/quick_times.cases.json).
;
; FEATURES & RATIONALE:
; 1. An hour alone beside one place is the hour there: « 15 h à New York » gives the
;    hour here. « vers », « heure de » or « ici » say otherwise.
; 2. The rules of the zones ship with the app: Windows names its zones otherwise,
;    and an old PC keeps old rules.
; 3. The names of the places are read only once a question holds a word of the hour.
; ==============================================================================

#Requires AutoHotkey v2.0

; The words of every language and the limits a question about the hour is read with.
_QuickTimes_Data() {
	static Data := _Quick_Data("time_words.json")
	return Data
}

; One of those limits, by its name.
_QuickTimes_Rule(Name) => _QuickTimes_Data()["rule"][Name]





; =======================
; =======================
; ======= 1/ Time =======
; =======================
; =======================

; When the clocks of a year change, on the wall of the zone, in minutes since 1970.
; @param Change {Array} [month, week, weekday, minute] of places.json.
_QuickZone_ChangeIn(Year, Change) {
	static Week := 7, LastWeek := 5
	First := _HsTplDaysFromCivil(Year, Change[1], 1)
	Day := Mod(Change[3] - _HsTplWeekdayOf(First) + Week, Week) + (Change[2] - 1) * Week
	if (Change[2] == LastWeek && Day >= _HsTplMonthLength(Year, Change[1]))
		Day -= Week
	return (First + Day) * _QuickTimes_Rule("day") + Change[4]
}

; The offset of a zone at an instant, in minutes east of UTC.
; @param Zone {Map} Of places.json.
; @param Instant {Integer} Minutes since 1970 in UTC.
_QuickZone_OffsetAt(Zone, Instant) {
	Changes := Zone.Get("changes", [])
	if (Changes.Length > 0 && Instant < Changes[Changes.Length][1]) {
		Offset := Changes[1][2]
		for Change in Changes {
			if (Change[1] <= Instant)
				Offset := Change[2]
		}
		return Offset
	}
	if !Zone.Has("summer")
		return Zone["offset"]
	Year := _HsTplCivilFromDays(_HsTplFloorDiv(Instant + Zone["offset"], _QuickTimes_Rule("day")))[1]
	Starts := _QuickZone_ChangeIn(Year, Zone["from"]) - Zone["offset"]
	Ends := _QuickZone_ChangeIn(Year, Zone["to"]) - Zone["summer"]
	; South of the equator the summer holds the new year.
	IsSummer := Starts < Ends ? Instant >= Starts && Instant < Ends : Instant >= Starts || Instant < Ends
	return IsSummer ? Zone["summer"] : Zone["offset"]
}

; The clock of the computer.
class _QuickClock {
	; Minutes since 1970 in UTC.
	static Now() => DateDiff(A_NowUTC, "19700101000000", "Minutes")

	; The offset here at an instant, in minutes east of UTC.
	static OffsetAt(Instant) {
		Stamp := DateAdd("19700101000000", Instant, "Minutes")
		Utc := Buffer(16, 0)
		for Offset, Part in Map(0, SubStr(Stamp, 1, 4), 2, SubStr(Stamp, 5, 2), 6, SubStr(Stamp, 7, 2), 8, SubStr(Stamp, 9, 2), 10,
			SubStr(Stamp, 11, 2))
			NumPut("UShort", Integer(Part), Utc, Offset)
		Wall := NativeZoneLocalFromUtc(NativeDynamicTimeZone(), Utc, Stamp)
		Field(Offset) => NumGet(Wall, Offset, "UShort")
		return DateDiff(Format("{:04}{:02}{:02}{:02}{:02}00", Field(0), Field(2), Field(6), Field(8), Field(10)), Stamp, "Minutes")
	}

	; Draws a whole number from 1 to Most.
	static Draw(Most) => Random(1, Most)
}





; =========================
; =========================
; ======= 2/ Places =======
; =========================
; =========================

; Finds the names of the places in a question (_QuickLexicon.AddFinder).
class _QuickPlaces {
	; @param Data {Map} places.json.
	; @param Languages {Array} { Glued, Endings, Index }, the user's first.
	__New(Data, Languages) {
		this.Data := Data, this.Languages := Languages, this.Entries := Map(), this.Words := 0
	}

	EntryOf(Key) {
		if !this.Entries.Has(Key)
			this.Entries[Key] := { Kind: "place", Id: Key, Rank: 0, Cost: 0 }
		return this.Entries[Key]
	}

	KeyOf(Name) {
		for Language in this.Languages {
			if Language.Index.Has(Name)
				return Language.Index[Name]
		}
		return ""
	}

	; The spellings a word of a question may have in a name: as typed, without the word
	; glued before it, « בטוקיו », and with the end its name has, « w Londynie ».
	SpellingsOf(Word) {
		Spellings := [Word], Size := StrLen(Word)
		for Language in this.Languages {
			for Glued in Language.Glued {
				if (Size > StrLen(Glued) && SubStr(Word, 1, StrLen(Glued)) == Glued)
					Spellings.Push(SubStr(Word, StrLen(Glued) + 1))
			}
			for Ending, NameEndings in Language.Endings {
				if (Size < StrLen(Ending) + _QuickTimes_Rule("shortest_stem") || SubStr(Word, -StrLen(Ending)) != Ending)
					continue
				for NameEnding in NameEndings
					Spellings.Push(SubStr(Word, 1, Size - StrLen(Ending)) . NameEnding)
			}
		}
		return Spellings
	}

	Find(Tokens, At, With) {
		Signed := this.Data["signs"].Get(Tokens[At].Typed, "")
		if (Signed != "")
			With(1, this.EntryOf(Signed))
		; Every spelling of the words so far.
		Names := [""]
		loop _QuickTimes_Rule("longest_name") {
			Length := A_Index
			if (At + Length - 1 > Tokens.Length || Tokens[At + Length - 1].Number != "")
				return
			Longer := [], Seen := Map()
			for Spelling in this.SpellingsOf(Tokens[At + Length - 1].Fold) {
				for Name in Names
					Longer.Push((Name == "" ? "" : Name . " ") . Spelling)
			}
			Names := Longer
			for Name in Names {
				Key := this.KeyOf(Name)
				if (Key == "" || Seen.Has(Key))
					continue
				Seen[Key] := true
				With(Length, this.EntryOf(Key))
			}
		}
	}

	; Every word of the names.
	AllWords() {
		if this.Words
			return this.Words
		this.Words := Map()
		for Language in this.Languages {
			for Name in Language.Index {
				loop parse Name, " "
					this.Words[A_LoopField] := true
			}
		}
		return this.Words
	}

	EachWord(With) {
		for Word in this.AllWords()
			With(Word)
	}

	HasWord(Word) {
		if this.Data["signs"].Has(StrUpper(Word))
			return true
		Words := this.AllWords()
		for Spelling in this.SpellingsOf(Word) {
			if Words.Has(Spelling)
				return true
		}
		return false
	}
}





; ==========================
; ==========================
; ======= 3/ Meaning =======
; ==========================
; ==========================

; Reads the hour of a question from its items; At is moved past it.
class _QuickHour {
	__New(Items, At) {
		this.Items := Items, this.At := At, this.Half := "", this.IsTold := false
	}

	Kind(At) => At <= this.Items.Length ? this.Items[At].Kind : ""

	; Moves past an item of this kind.
	Takes(Kind) {
		if (this.Kind(this.At) != Kind)
			return false
		this.At += 1
		return true
	}

	TakeHalf() {
		if (this.Half == "" && this.Takes("half"))
			this.Half := this.Items[this.At - 1].Value
	}

	TakeSign() {
		if this.Takes("hours")
			this.IsTold := true
	}

	; Whether a text is two digits, or one when Least is.
	static IsWhole(Text, Least) => IsDigit(Text) && StrLen(Text) >= Least && StrLen(Text) <= 2

	; The number typed at At as whole digits, « 9 », « 09 », never « 9,5 »; "" past Limit.
	; @param Digits {Integer} How many digits it has at least.
	Whole(At, Limit, Digits) {
		if (this.Kind(At) != "number" || !_QuickHour.IsWhole(this.Items[At].Typed, Digits) || this.Items[At].Value >= Limit)
			return ""
		return Integer(this.Items[At].Value)
	}

	; Reads « 15:30 », « 15.30 », « 15 h 30 min » and says whether it is one.
	TakeDigits(&Hours, &Minutes) {
		Minutes := 0
		Parts := StrSplit(this.Items[this.At].Typed, ".")
		if (Parts.Length == 2 && _QuickHour.IsWhole(Parts[1], 1) && _QuickHour.IsWhole(Parts[2], 2)) {
			Hours := Integer(Parts[1]), Minutes := Integer(Parts[2]), this.At += 1
			return true
		}
		Hours := this.Whole(this.At, 24, 1)
		if (Hours == "")
			return false
		Sign := this.Kind(this.At + 1), this.At += 1
		if (Sign != "colon" && Sign != "hours")
			return true
		this.At += 1, this.IsTold := true
		Minutes := this.Whole(this.At, _QuickTimes_Rule("hour"), 2)
		if (Minutes == "") {
			Minutes := 0
			return Sign == "hours"
		}
		this.At += 1
		this.Takes("minutes")
		return true
	}

	; The hour { Minute, IsHalved }, 0 when none stands here.
	Read() {
		; « 下午3点 », « kl 15 »
		this.TakeHalf(), this.TakeSign(), this.TakeHalf()
		if (this.Half == "" && !this.IsTold && this.Takes("named"))
			return { Minute: this.Items[this.At - 1].Value * _QuickTimes_Rule("hour"), IsHalved: false }
		if (this.Kind(this.At) != "number" || !this.TakeDigits(&Hours, &Minutes) || Minutes >= _QuickTimes_Rule("hour"))
			return 0
		this.TakeSign()
		; « 15 h et demie », « 3時半 »
		if (Minutes == 0 && this.Takes("past"))
			this.IsTold := true, Minutes := this.Items[this.At - 1].Value
		this.TakeHalf()
		if (this.Half != "") {
			if (Hours > _QuickTimes_Rule("noon") || Hours == 0)
				return 0
			Hours := Mod(Hours, _QuickTimes_Rule("noon")) + this.Half
		} else if (!this.IsTold || Hours >= 24)
			return 0
		return { Minute: Hours * _QuickTimes_Rule("hour") + Minutes, IsHalved: this.Half != "" }
	}
}

; The places and the hour of a question, 0 when it is none:
; { Hour, HourAt, HourEnd, Asks, Places = [{ Id, IsHere, Link, At, IsAsked }] }.
_QuickTimes_Parts(Items) {
	Parts := { Hour: 0, HourAt: 0, HourEnd: 0, Asks: false, Places: [] }
	At := 1, Link := "", IsAsked := false
	while (At <= Items.Length) {
		Kind := Items[At].Kind
		if (Kind == "to" || Kind == "at") {
			; « à l'heure de » says more than the « à » before it.
			Link := Link == "to" ? Link : Kind, At += 1
		} else if (Kind == "place" || Kind == "here") {
			Parts.Places.Push({ Id: Items[At].Id, IsHere: Kind == "here", Link: Link, At: At, IsAsked: IsAsked })
			Link := "", At += 1, IsAsked := false
		} else if (Kind == "clock") {
			; « 15 h, heure de Paris » says whose hour it is, and « 15 h à Paris, quelle heure à
			; New York » asks for one.
			IsAsked := At != Parts.HourEnd || Parts.Places.Length > 0
			Parts.Asks := true, Link := "", At += 1
		} else {
			Reader := _QuickHour(Items, At)
			Hour := Reader.Read()
			if (!Hour || Parts.Hour)
				return 0
			Parts.Hour := Hour, Parts.HourAt := At, Parts.HourEnd := Reader.At
			At := Reader.At, Link := "", IsAsked := false
		}
	}
	return Parts
}

; Which of two places the hour is of: [from, to], 0 when nothing says it.
_QuickTimes_Ends(Parts, IsPlaceFirst) {
	First := Parts.Places[1], Second := Parts.Places[2]
	Straight := [First, Second], Swapped := [Second, First]
	if ((First.Link == "to") != (Second.Link == "to"))
		return First.Link == "to" ? Swapped : Straight
	if (First.IsAsked != Second.IsAsked)
		return First.IsAsked ? Swapped : Straight
	; « Paris 15 h New York »: nothing says whose hour it is, but « à » before one of them.
	if (First.At < Parts.HourAt && Second.At > Parts.HourAt) {
		; « Seattle à 18 h d'ici » may be either.
		if (First.Link == "" && Second.Link != "")
			return Second.IsHere ? 0 : Straight
		if (First.Link != "" && Second.Link == "")
			return Swapped
		if IsPlaceFirst
			return Straight
		return Parts.Asks && First.Link != "" ? Swapped : 0
	}
	; « à New York Paris 15 h »: the hour touches its place.
	return Second.At < Parts.HourAt && First.Link != "" && Second.Link == "" ? Swapped : Straight
}





; =========================
; =========================
; ======= 4/ Answer =======
; =========================
; =========================

; The rule of the questions about the hour, as _QuickConversion.
class _QuickTimes {
	; @param Languages {Array} { Code, Words = those of words.json }, the user's first.
	__New(Lexicon, Languages) {
		this.Kept := Lexicon, this.Languages := Languages, this.Data := 0, this.Telling := Map(":", true)
		Words := _QuickTimes_Data()["languages"]
		for Language in Languages {
			Language.Glued := Language.Words.Get("glued", []), Language.Fillers := Language.Words["fillers"]
			Language.Words := Words[Language.Code]
			Names := _Quick_Data("locales\" . Language.Code . ".json")
			Language.Names := Names["names"], Language.Index := Names["index"], Language.Hours := Names["hours"]
			this.AddWords(Language, Map(0, [Language.Hours["am"], Language.Words["am"]], _QuickTimes_Rule("noon"), [Language.Hours["pm"], Language.Words["pm"]]))
			; The names are looked up as they are folded, « київ » as « киів ».
			Language.Endings := Map()
			for Ending, NameEndings in Language.Words["endings"] {
				Folded := []
				for NameEnding in NameEndings
					Folded.Push(Lexicon.Key(NameEnding))
				Language.Endings[Lexicon.Key(Ending)] := Folded
			}
		}
		Lexicon.Add(":", { Kind: "colon", Id: "", Rank: 0, Cost: 0 })
	}

	; Puts the words of the hour of one language into the lexicon.
	AddWords(Language, Halves) {
		Named := Map("noon", _QuickTimes_Rule("noon"), "midnight", 0), Telling := Map()
		for List in _QuickTimes_Rule("telling")
			Telling[List] := true
		Lexicon := this.Kept, Words := Language.Words, Says := Map()
		Entry(Kind, Value := 0) => { Kind: Kind, Id: "", Rank: 0, Cost: 0, Value: Value }
		for Kind in _QuickTimes_Rule("kinds") {
			for Word in Words[Kind] {
				Says[Word] := true
				Lexicon.Add(Word, Entry(Kind))
				if Telling.Has(Kind)
					this.Tell(Word)
			}
		}
		; A word that says something is never read as saying nothing.
		for Fillers in [Language.Fillers, Words["fillers"]] {
			Silent := []
			for Word in Fillers {
				if !Says.Has(Word)
					Silent.Push(Word)
			}
			Lexicon.AddFillers(Silent)
		}
		for Word, Minutes in Words["past"]
			Lexicon.Add(Word, Entry("past", Minutes))
		for List, Hour in Named {
			for Word in Words[List]
				Lexicon.Add(Word, Entry("named", Hour)), this.Tell(Word)
		}
		for Hour, Lists in Halves {
			for List in Lists {
				for Word in List
					Lexicon.Add(Word, Entry("half", Hour)), this.Tell(Word)
			}
		}
	}

	; Keeps the first word of a name that tells a question about the hour.
	Tell(Word) {
		this.Telling[StrSplit(this.Kept.Key(Word), " ")[1]] := true
	}

	IsAsked(Tokens) {
		for Token in Tokens {
			if this.Telling.Has(Token.Fold)
				return true
		}
		return false
	}

	; The lexicon with the places in it, read the first time it is asked.
	Lexicon() {
		if !this.Data {
			this.Data := _Quick_Data("places.json")
			this.Kept.AddFinder(_QuickPlaces(this.Data, this.Languages))
		}
		return this.Kept
	}

	; What the items ask, 0 for nothing: { Id, Rank, Cost, Hour, From, To }. "" is here.
	Meaning(Items, Clock) {
		Parts := _QuickTimes_Parts(Items)
		Count := Parts ? Parts.Places.Length : 0
		if (Count == 0 || Count > 2)
			return 0
		Here := { Id: "", IsHere: true }, From := Here, To := Here, Place := Parts.Places[1]
		if (Count == 2) {
			Ends := Parts.Hour ? _QuickTimes_Ends(Parts, this.Languages[1].Words["place_first"]) : 0
			if (!Ends || Ends[1].Id == Ends[2].Id)
				return 0
			From := Ends[1], To := Ends[2]
		} else if (Place.IsHere || !(Parts.Hour || Parts.Asks))
			return 0
		else if (!Parts.Hour || Place.Link == "to")
			To := Place
		else
			From := Place
		return { Id: (Parts.Hour ? Parts.Hour.Minute : "now") . " " . (From.Id || "here") . " " . (To.Id || "here"), Rank: 0,
			Cost: Parts.Hour && Parts.Asks && Count == 1 ? _QuickTimes_Rule("asked_cost") : 0, Hour: Parts.Hour, From: From.Id, To: To.Id }
	}

	; The offset of a place at an instant, "" being here.
	OffsetAt(Key, Clock, Instant) {
		return Key == "" ? Clock.OffsetAt(Instant) : _QuickZone_OffsetAt(this.Data["zones"][this.Data["places"][Key][1]], Instant)
	}

	; Writes an hour as the language does.
	Written(Minute, IsHalved) {
		Hours := this.Languages[1].Hours
		Hour := Minute // _QuickTimes_Rule("hour"), Minutes := Mod(Minute, _QuickTimes_Rule("hour")), Twelve := Mod(Hour, _QuickTimes_Rule("noon"))
		Signs := Map("HH", Format("{:02}", Hour), "H", Hour, "h", Twelve || _QuickTimes_Rule("noon"), "K", Twelve, "mm", Format("{:02}", Minutes),
			"a", Hours["shown"][Hour < _QuickTimes_Rule("noon") ? "am" : "pm"])
		Text := ""
		for Part in Hours[IsHalved ? "half_pattern" : "pattern"]
			Text .= Signs.Get(Part, Part)
		return Text
	}

	; How the offer names a place: « New York, États-Unis ».
	NameOf(Key) {
		if (Key == "")
			return this.Languages[1].Words["here"][1]
		Named(Id) {
			for Language in this.Languages {
				if Language.Names.Has(Id)
					return Language.Names[Id]
			}
			return Id
		}
		Place := this.Data["places"][Key]
		return Named(Key) . (Place.Length > 1 ? ", " . Named(Place[2]) : "")
	}

	; The hour asked for, « 09:00 », « 01:00 (demain) »; Shown is set to the places read.
	Answer(Meaning, Decimal, Clock, &Shown) {
		Instant := Clock.Now()
		Today := _HsTplFloorDiv(Instant + this.OffsetAt(Meaning.From, Clock, Instant), _QuickTimes_Rule("day"))
		if Meaning.Hour {
			; The instant at which a clock there shows the hour.
			Wall := Today * _QuickTimes_Rule("day") + Meaning.Hour.Minute
			Instant := Wall - this.OffsetAt(Meaning.From, Clock, Wall)
			Instant := Wall - this.OffsetAt(Meaning.From, Clock, Instant)
		}
		Wall := Instant + this.OffsetAt(Meaning.To, Clock, Instant)
		Day := _HsTplFloorDiv(Wall, _QuickTimes_Rule("day"))
		Text := this.Written(Wall - Day * _QuickTimes_Rule("day"), Meaning.Hour && Meaning.Hour.IsHalved)
		if (Day != Today)
			Text .= " (" . this.Languages[1].Hours["days"][String(Day - Today)] . ")"
		Shown := (Meaning.Hour ? this.NameOf(Meaning.From) . " → " : "") . this.NameOf(Meaning.To)
		return Text
	}
}
