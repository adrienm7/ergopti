; hotstrings/engine/template/datetime.ahk

; ==============================================================================
; MODULE: Hotstring Template Dates
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/datetime.lua: the
; civil-time arithmetic and formatting behind the `date`, `time`, `datetime`,
; `weekday`, `week` and related template variables. The driver supplies the
; local wall clock once (env.Now); offsets such as `+7d` or `-1m`, ISO weeks,
; weekday names and the format tokens are computed here, so the three drivers
; print the same date for the same clock.
;
; FEATURES & RATIONALE:
; 1. Offsets move the civil time, not an instant: `+1d` is the same wall clock
;    time tomorrow, a month offset clamps the day to the target month's length.
; 2. A civil time is a Map with the Lua field names (year, month, day, hour,
;    min, sec), so env.Now reads like the corpus and the Lua env.
; 3. Floored division and modulo, as Lua's // and %: AutoHotkey's Mod keeps the
;    dividend's sign, which would shift every date before 1970.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\util.ahk

; 1970-01-01 was a Thursday.
global HSTPL_EPOCH_WEEKDAY := 4





; ===================================
; ===================================
; ======= 1/ Civil arithmetic =======
; ===================================
; ===================================

_HsTplFloorDiv(Dividend, Divisor) {
	return Floor(Dividend / Divisor)
}

_HsTplFloorMod(Dividend, Divisor) {
	return Dividend - Divisor * _HsTplFloorDiv(Dividend, Divisor)
}

_HsTplIsLeap(Year) {
	return _HsTplFloorMod(Year, 4) == 0 && (_HsTplFloorMod(Year, 100) != 0 || _HsTplFloorMod(Year, 400) == 0)
}

_HsTplMonthLength(Year, Month) {
	static Lengths := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	if (Month == 2 && _HsTplIsLeap(Year))
		return 29
	return Lengths[Month]
}

; Days since 1970-01-01 of a civil date.
_HsTplDaysFromCivil(Year, Month, Day) {
	if (Month <= 2)
		Year -= 1
	Era := _HsTplFloorDiv(Year, 400)
	YearOfEra := Year - Era * 400
	Shifted := Month > 2 ? Month - 3 : Month + 9
	DayOfYear := _HsTplFloorDiv(153 * Shifted + 2, 5) + Day - 1
	DayOfEra := YearOfEra * 365 + _HsTplFloorDiv(YearOfEra, 4) - _HsTplFloorDiv(YearOfEra, 100) + DayOfYear
	return Era * 146097 + DayOfEra - 719468
}

; The civil date of a day count since 1970-01-01, as [year, month, day].
_HsTplCivilFromDays(Days) {
	Days += 719468
	Era := _HsTplFloorDiv(Days, 146097)
	DayOfEra := Days - Era * 146097
	YearOfEra := _HsTplFloorDiv(DayOfEra - _HsTplFloorDiv(DayOfEra, 1460) + _HsTplFloorDiv(DayOfEra, 36524)
		- _HsTplFloorDiv(DayOfEra, 146096), 365)
	DayOfYear := DayOfEra - (365 * YearOfEra + _HsTplFloorDiv(YearOfEra, 4) - _HsTplFloorDiv(YearOfEra, 100))
	Shifted := _HsTplFloorDiv(5 * DayOfYear + 2, 153)
	Day := DayOfYear - _HsTplFloorDiv(153 * Shifted + 2, 5) + 1
	Month := Shifted < 10 ? Shifted + 3 : Shifted - 9
	Year := YearOfEra + Era * 400
	if (Month <= 2)
		Year += 1
	return [Year, Month, Day]
}

; Weekday of a day count: 0 is Sunday.
_HsTplWeekdayOf(Days) {
	return _HsTplFloorMod(Days + HSTPL_EPOCH_WEEKDAY, 7)
}

_HsTplWeeksInYear(Year) {
	if (_HsTplWeekP(Year) == 4 || _HsTplWeekP(Year - 1) == 3)
		return 53
	return 52
}

_HsTplWeekP(Year) {
	return _HsTplFloorMod(Year + _HsTplFloorDiv(Year, 4) - _HsTplFloorDiv(Year, 100) + _HsTplFloorDiv(Year, 400), 7)
}

; A civil time Map.
_HsTplCivil(Year, Month, Day, Hour, Minute, Second) {
	return Map("year", Year, "month", Month, "day", Day, "hour", Hour, "min", Minute, "sec", Second)
}

; Adds a signed amount of one unit to a civil time.
_HsTplAdd(Now, Amount, Unit) {
	static UnitSeconds := Map("s", 1, "min", 60, "h", 3600, "d", 86400, "w", 604800)
	Year := Now["year"], Month := Now["month"], Day := Now["day"]
	if (Unit == "m" || Unit == "y") {
		Months := (Year * 12 + Month - 1) + (Unit == "y" ? Amount * 12 : Amount)
		Year := _HsTplFloorDiv(Months, 12)
		Month := _HsTplFloorMod(Months, 12) + 1
		Day := Min(Day, _HsTplMonthLength(Year, Month))
		return _HsTplCivil(Year, Month, Day, Now["hour"], Now["min"], Now["sec"])
	}
	if !UnitSeconds.Has(Unit)
		throw ValueError("template date offset unit is unknown: " . Unit)
	SecondsPerDay := UnitSeconds["d"]
	Total := _HsTplDaysFromCivil(Year, Month, Day) * SecondsPerDay + Now["hour"] * 3600 + Now["min"] * 60
		+ Now["sec"] + Amount * UnitSeconds[Unit]
	Days := _HsTplFloorDiv(Total, SecondsPerDay)
	Rest := Total - Days * SecondsPerDay
	Civil := _HsTplCivilFromDays(Days)
	return _HsTplCivil(Civil[1], Civil[2], Civil[3], _HsTplFloorDiv(Rest, 3600),
		_HsTplFloorDiv(_HsTplFloorMod(Rest, 3600), 60), _HsTplFloorMod(Rest, 60))
}





; =============================
; =============================
; ======= 2/ Public API =======
; =============================
; =============================

; Applies a list of offsets to a civil time, left to right.
; @param {Map} Now year, month, day, hour, min, sec.
; @param {Array} Offsets Objects { amount, unit }; may be empty.
; @returns {Map} The shifted civil time.
HsTplDateShift(Now, Offsets) {
	Current := Now
	for Offset in Offsets
		Current := _HsTplAdd(Current, Offset.amount, Offset.unit)
	return Current
}

; The weekday of a civil time: 0 is Sunday.
; @param {Map} Time
; @returns {Integer}
HsTplDateWeekday(Time) {
	return _HsTplWeekdayOf(_HsTplDaysFromCivil(Time["year"], Time["month"], Time["day"]))
}

; The ISO 8601 week number of a civil time.
; @param {Map} Time
; @returns {Integer}
HsTplDateWeek(Time) {
	Year := Time["year"]
	Days := _HsTplDaysFromCivil(Year, Time["month"], Time["day"])
	IsoWeekday := _HsTplFloorMod(_HsTplWeekdayOf(Days) + 6, 7) + 1
	DayOfYear := Days - _HsTplDaysFromCivil(Year, 1, 1) + 1
	Week := _HsTplFloorDiv(DayOfYear - IsoWeekday + 10, 7)
	if (Week < 1)
		return _HsTplWeeksInYear(Year - 1)
	if (Week > _HsTplWeeksInYear(Year))
		return 1
	return Week
}

; A short name: the driver's own when it gives one, else the first ShortChars
; characters (the registry's limits.short_name_chars).
_HsTplShortName(Names, ShortKey, FullKey, Index, ShortChars) {
	if Names.Has(ShortKey) && Index <= Names[ShortKey].Length
		return Names[ShortKey][Index]
	return HsTplJoin(HsTplChars(Names[FullKey][Index]), 1, ShortChars)
}

; Formats a civil time with the tokens of HsTplDateParseFormat.
; @param {Map} Time
; @param {Array} Tokens
; @param {Map} Names months, weekdays, and optionally months_short, weekdays_short.
; @param {Integer} ShortChars The registry's limits.short_name_chars.
; @returns {String}
HsTplDateFormat(Time, Tokens, Names, ShortChars) {
	Out := ""
	for Token in Tokens {
		if (Token.kind == "literal") {
			Out .= Token.text
			continue
		}
		Name := Token.text
		if (Name == "YYYY")
			Out .= Format("{:04d}", Time["year"])
		else if (Name == "YY")
			Out .= Format("{:02d}", _HsTplFloorMod(Time["year"], 100))
		else if (Name == "MM")
			Out .= Format("{:02d}", Time["month"])
		else if (Name == "DD")
			Out .= Format("{:02d}", Time["day"])
		else if (Name == "HH")
			Out .= Format("{:02d}", Time["hour"])
		else if (Name == "mm")
			Out .= Format("{:02d}", Time["min"])
		else if (Name == "ss")
			Out .= Format("{:02d}", Time["sec"])
		else if (Name == "dddd")
			Out .= Names["weekdays"][HsTplDateWeekday(Time) + 1]
		else if (Name == "ddd")
			Out .= _HsTplShortName(Names, "weekdays_short", "weekdays", HsTplDateWeekday(Time) + 1, ShortChars)
		else if (Name == "MMMM")
			Out .= Names["months"][Time["month"]]
		else
			Out .= _HsTplShortName(Names, "months_short", "months", Time["month"], ShortChars)
	}
	return Out
}

; Splits a format into tokens and literals; `[text]` is a literal.
; @param {String} Pattern
; @param {Array} TokenList The registry's date_tokens, longest first.
; @returns {Array} Objects { kind: "token" | "literal", text }.
HsTplDateParseFormat(Pattern, TokenList) {
	Characters := HsTplChars(Pattern)
	Tokens := []
	Index := 1
	while (Index <= Characters.Length) {
		Character := Characters[Index]
		Closing := 0
		if (Character == "[") {
			Scan := Index + 1
			while (Scan <= Characters.Length) {
				if (Characters[Scan] == "]") {
					Closing := Scan
					break
				}
				Scan += 1
			}
		}
		if Closing {
			_HsTplDateLiteral(Tokens, HsTplJoin(Characters, Index + 1, Closing - 1))
			Index := Closing + 1
			continue
		}
		Rest := HsTplJoin(Characters, Index, Min(Characters.Length, Index + 3))
		Matched := ""
		for Candidate in TokenList {
			if (SubStr(Rest, 1, StrLen(Candidate)) == Candidate) {
				Matched := Candidate
				break
			}
		}
		if (Matched != "") {
			Tokens.Push({ kind: "token", text: Matched })
			Index += StrLen(Matched)
		} else {
			_HsTplDateLiteral(Tokens, Character)
			Index += 1
		}
	}
	return Tokens
}

; Appends literal text, merged with a literal just before it.
_HsTplDateLiteral(Tokens, Piece) {
	if (Tokens.Length > 0 && Tokens[Tokens.Length].kind == "literal")
		Tokens[Tokens.Length].text .= Piece
	else
		Tokens.Push({ kind: "literal", text: Piece })
}
