; tests/unit/hotstrings/engine/template/dates/test_calendar.ahk

; ==============================================================================
; MODULE: Template Calendar
; DESCRIPTION:
; Days, weeks and offsets of a template's dates over four centuries, against
; Windows' own calendar: every leap year, every end of month, every change of
; week number, and the shortened months of « a month later ».
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================
; =======================
; ======= 1/ Days =======
; =======================
; =======================

_TCA_Stamp(Time) => Format("{:04}{:02}{:02}{:02}{:02}{:02}", Time["year"], Time["month"], Time["day"], Time["hour"], Time["min"], Time["sec"])

_TCA_Time(Stamp) {
	Part := (At, Size := 2) => Integer(SubStr(Stamp, At, Size))
	return Map("year", Part(1, 4), "month", Part(5), "day", Part(7), "hour", Part(9), "min", Part(11), "sec", Part(13))
}

; Checks both directions for one day, given its number since 1970-01-01.
_TCA_BothWays(Days) {
	Stamp := DateAdd("19700101000000", Days, "Days")
	Year := Integer(SubStr(Stamp, 1, 4)), Month := Integer(SubStr(Stamp, 5, 2)), Day := Integer(SubStr(Stamp, 7, 2))
	AssertTrue(_HsTplDaysFromCivil(Year, Month, Day) == Days, SubStr(Stamp, 1, 8) . " is day " . Days . ", not " . _HsTplDaysFromCivil(Year, Month, Day))
	Civil := _HsTplCivilFromDays(Days)
	Found := Civil[1] . "-" . Civil[2] . "-" . Civil[3]
	AssertTrue(Found == Year . "-" . Month . "-" . Day, "day " . Days . " is " . SubStr(Stamp, 1, 8) . ", not " . Found)
}

_TCA_FourCenturies() {
	; The last days of February and the first of March and January, from 1801 to 2201.
	loop 401 {
		March := DateDiff(Format("{:04}0301", 1800 + A_Index), "19700101", "Days")
		January := DateDiff(Format("{:04}0101", 1800 + A_Index), "19700101", "Days")
		for Offset in [-2, -1, 0, 1]
			_TCA_BothWays(March + Offset)
		_TCA_BothWays(January - 1)
		_TCA_BothWays(January)
	}
	; Every day of a common and of a leap year.
	First := DateDiff("20190101", "19700101", "Days")
	loop 800
		_TCA_BothWays(First + A_Index - 1)
}
Test("template calendar: each day has its number, over four centuries (template-calendar)", _TCA_FourCenturies)

_TCA_LeapYearsAndMonths() {
	Leap := ""
	for Year in [1600, 1700, 1800, 1896, 1900, 1904, 1996, 2000, 2001, 2002, 2003, 2004, 2100, 2200, 2300, 2400, 2401, 2404, 0, 4, 100, 400]
		Leap .= _HsTplIsLeap(Year) ? Year . " " : ""
	AssertExact("1600 1896 1904 1996 2000 2004 2400 2404 0 4 400 ", Leap, "the leap years")
	Lengths := (Year) => _TXP_Joined([_HsTplMonthLength(Year, 1), _HsTplMonthLength(Year, 2), _HsTplMonthLength(Year, 3), _HsTplMonthLength(Year, 4), _HsTplMonthLength(Year, 5),
		_HsTplMonthLength(Year, 6), _HsTplMonthLength(Year, 7), _HsTplMonthLength(Year, 8), _HsTplMonthLength(Year, 9), _HsTplMonthLength(Year, 10), _HsTplMonthLength(Year, 11), _HsTplMonthLength(Year, 12)])
	AssertExact("12:31¦28¦31¦30¦31¦30¦31¦31¦30¦31¦30¦31", Lengths(2025), "a common year")
	AssertExact("12:31¦29¦31¦30¦31¦30¦31¦31¦30¦31¦30¦31", Lengths(2028), "a leap year")
	_TXP_AssertAll("the quotient", _HsTplFloorDiv, [[7, 2, 3], [-7, 2, -4], [-8, 2, -4], [0, 5, 0]])
	_TXP_AssertAll("the remainder", _HsTplFloorMod, [[7, 2, 1], [-7, 4, 1], [-8, 4, 0], [3, 7, 3]])
}
Test("template calendar: leap years and the length of each month (template-calendar)", _TCA_LeapYearsAndMonths)





; ========================
; ========================
; ======= 2/ Weeks =======
; ========================
; ========================

; Windows counts the weeks by the same rule: a week belongs to the year of its Thursday.
_TCA_Weeks() {
	loop 401 {
		NewYear := Format("{:04}0101000000", 1900 + A_Index)
		for Offset in [-4, -3, -2, -1, 0, 1, 2, 3, 6, 180] {
			Stamp := DateAdd(NewYear, Offset, "Days")
			AssertTrue(HsTplDateWeek(_TCA_Time(Stamp)) == Integer(SubStr(FormatTime(Stamp, "YWeek"), 5)),
				SubStr(Stamp, 1, 8) . " is in week " . HsTplDateWeek(_TCA_Time(Stamp)))
		}
		AssertTrue(HsTplDateWeekday(_TCA_Time(NewYear)) == Integer(FormatTime(NewYear, "WDay")) - 1, NewYear . " and its day of the week")
	}
	loop 8 {
		Stamp := DateAdd("20260101000000", A_Index - 1, "Days")
		AssertExact(Integer(FormatTime(Stamp, "WDay")) - 1, HsTplDateWeekday(_TCA_Time(Stamp)), Stamp)
	}
}
Test("template calendar: the number of the week, at each change of year (template-calendar)", _TCA_Weeks)





; ==========================
; ==========================
; ======= 3/ Offsets =======
; ==========================
; ==========================

; What « Start » becomes after « amount unit » pairs; +1 mon is the next Monday.
_TCA_Shifted(Start, Steps*) {
	Days := Map("sun", 0, "mon", 1, "tue", 2, "wed", 3, "thu", 4, "fri", 5, "sat", 6)
	Offsets := []
	for Step in Steps {
		Part := StrSplit(Step, " ")
		Offsets.Push(Days.Has(Part[2]) ? { amount: Integer(Part[1]), unit: "", weekday: Days[Part[2]] } : { amount: Integer(Part[1]), unit: Part[2], weekday: "" })
	}
	return _TCA_Stamp(HsTplDateShift(_TCA_Time(Start), Offsets))
}

_TCA_Offsets() {
	_TXP_AssertAll("the shift", _TCA_Shifted, [["20261201090507", "20261201090507"], ["20261201090507", "1 s", "20261201090508"], ["20261231235959", "1 s", "20270101000000"], ["20270101000000", "-1 s", "20261231235959"],
		["20261201090507", "1 min", "20261201090607"], ["20261201090507", "-6 min", "20261201085907"], ["20261201090507", "1 h", "20261201100507"], ["20261201090507", "-10 h", "20261130230507"],
		["20261201090507", "1 d", "20261202090507"], ["20261201090507", "-1 d", "20261130090507"], ["20261201090507", "1 w", "20261208090507"], ["20240228120000", "1 d", "20240229120000"], ["20250228120000", "1 d", "20250301120000"],
		["20261201090507", "1 m", "20270101090507"], ["20261101090507", "1 m", "20261201090507"], ["20260101090507", "-1 m", "20251201090507"], ["20260131090507", "1 m", "20260228090507"], ["20240131090507", "1 m", "20240229090507"], ["20260331090507", "-1 m", "20260228090507"],
		["20260515090507", "1 m", "20260615090507"], ["20261201090507", "12 m", "20271201090507"], ["20261201090507", "-25 m", "20241101090507"], ["20240229090507", "1 y", "20250228090507"], ["20240229090507", "4 y", "20280229090507"], ["20261201090507", "-2 y", "20241201090507"],
		["20260131090507", "1 m", "1 d", "20260301090507"], ["20260131090507", "1 d", "1 m", "20260301090507"], ["20261201000000", "100000 s", "20261202034640"], ["20261201235959", "0 d", "20261201235959"]])
	; 1 December 2026 is a Tuesday.
	_TXP_AssertAll("the weekday", _TCA_Shifted, [["20261201090507", "1 mon", "20261207090507"], ["20261201090507", "1 tue", "20261208090507"], ["20261201090507", "1 wed", "20261202090507"], ["20261201090507", "1 sun", "20261206090507"],
		["20261201090507", "-1 mon", "20261130090507"], ["20261201090507", "-1 tue", "20261124090507"], ["20261201090507", "-1 wed", "20261125090507"], ["20261201090507", "-1 sat", "20261128090507"], ["20261201090507", "1 mon", "1 mon", "20261214090507"]])
}
Test("template calendar: offsets, and the last day of a shorter month (template-calendar)", _TCA_Offsets)

_TCA_UnknownUnit() {
	Message := ""
	try _TCA_Shifted("20261201090507", "1 q")
	catch ValueError as Err
		Message := Err.Message
	AssertExact("template date offset unit is unknown: q", Message, "a unit nobody defined")
	Start := _TCA_Time("20261201090507")
	HsTplDateShift(Start, [{ amount: 1, unit: "d", weekday: "" }])
	AssertExact("20261201090507", _TCA_Stamp(Start), "the clock that was read stays as it was")
}
Test("template calendar: an unknown unit is a fault of the program (template-calendar)", _TCA_UnknownUnit)
