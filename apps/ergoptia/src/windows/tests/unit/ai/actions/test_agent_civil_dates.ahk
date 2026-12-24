; tests/unit/ai/actions/test_agent_civil_dates.ahk

; ==============================================================================
; MODULE: AI Agent Civil Dates (Windows)
; DESCRIPTION:
; The agent's own calendar arithmetic against day counts written out from the
; Gregorian calendar: every month boundary of a common year, the leap days, the
; century and four-century rules, and the years before the epoch.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Dates and counts =======
; ===================================
; ===================================

; Civil date, then its days since 1970-01-01 in the proleptic Gregorian calendar
global LACD_DAYS := [
	["0000-01-01", -719528], ["0000-02-29", -719469], ["0000-03-01", -719468], ["0000-12-31", -719163],
	["0001-01-01", -719162], ["1600-02-29", -135081], ["1600-03-01", -135080], ["1900-02-28", -25509],
	["1900-03-01", -25508], ["1969-12-31", -1], ["1970-01-01", 0], ["1970-01-02", 1],
	["2000-02-29", 11016], ["2000-03-01", 11017],
	["2027-01-01", 20819], ["2027-01-31", 20849], ["2027-02-28", 20877], ["2027-03-01", 20878],
	["2027-03-31", 20908], ["2027-04-01", 20909], ["2027-04-30", 20938], ["2027-05-01", 20939],
	["2027-05-31", 20969], ["2027-06-01", 20970], ["2027-06-30", 20999], ["2027-07-01", 21000],
	["2027-07-31", 21030], ["2027-08-01", 21031], ["2027-08-31", 21061], ["2027-09-01", 21062],
	["2027-09-30", 21091], ["2027-10-01", 21092], ["2027-10-31", 21122], ["2027-11-01", 21123],
	["2027-11-30", 21152], ["2027-12-01", 21153], ["2027-12-31", 21183],
	["2028-02-29", 21243], ["2028-03-01", 21244], ["2100-02-28", 47540], ["2100-03-01", 47541],
	["2400-02-29", 157113], ["2400-03-01", 157114], ["9999-12-31", 2932896]
]

_LACD_DaysBothWays() {
	global LACD_DAYS
	for Row in LACD_DAYS {
		Midnight := Row[2] * 1440
		AssertEqual(Midnight, LLM_Agent_ParseDatetime(Row[1] . "T00:00"), Row[1] . " as minutes")
		AssertEqual(Row[1] . "T00:00", LLM_Agent_FormatDatetime(Midnight), Row[1] . " written back")
	}
}
Test("LLM agent dates: month ends, leap days and centuries match their day counts", _LACD_DaysBothWays)

_LACD_MinutesOfTheDay() {
	for Row in [["1970-01-01T00:01", 1], ["1970-01-01T00:59", 59], ["1970-01-01T01:00", 60],
		["1970-01-01T12:34", 754], ["1970-01-01T23:59", 1439], ["1969-12-31T23:59", -1],
		["1969-12-31T00:01", -1439], ["1969-12-30T22:30", -1530]] {
		AssertEqual(Row[2], LLM_Agent_ParseDatetime(Row[1]), Row[1] . " as minutes")
		AssertEqual(Row[1], LLM_Agent_FormatDatetime(Row[2]), Row[1] . " written back")
	}
}
Test("LLM agent dates: hours and minutes count on both sides of the epoch", _LACD_MinutesOfTheDay)

_LACD_Refusals() {
	; The first day past each month of a common year
	for Text in ["2027-01-32", "2027-02-29", "2027-03-32", "2027-04-31", "2027-05-32", "2027-06-31",
		"2027-07-32", "2027-08-32", "2027-09-31", "2027-10-32", "2027-11-31", "2027-12-32",
		"1900-02-29", "2000-02-30", "2028-02-30", "2100-02-29",
		"2027-00-10", "2027-13-01", "2027-13-10", "2027-99-10", "2027-01-00", "2027-12-00"]
		AssertEqual("", LLM_Agent_ParseDatetime(Text . "T10:20"), Text . " is no day")
	for Text in ["T24:00", "T24:59", "T99:00", "T00:60", "T23:60", "T00:99"]
		AssertEqual("", LLM_Agent_ParseDatetime("2027-01-10" . Text), Text . " is no time")
	for Text in ["", "2027-01-10", " 2027-01-10T10:20", "2027-01-10T10:20 ", "2027-01-10T10:20`n",
		"2027-1-10T10:20", "2027-01-10t10:20", "2027/01/10T10:20", "12027-01-10T10:20"]
		AssertEqual("", LLM_Agent_ParseDatetime(Text), "<" . Text . "> is not written as a local time")
	AssertEqual("", LLM_Agent_ParseDatetime(202701101020), "a number is no local time")
	AssertEqual("", LLM_Agent_ParseDatetime(["2027-01-10T10:20"]), "nor is a list")
}
Test("LLM agent dates: a day, an hour or a spelling the calendar lacks is refused", _LACD_Refusals)





; ===================================
; ===================================
; ======= 2/ Automation dates =======
; ===================================
; ===================================

_LACD_OleDates() {
	; Day 2 of the automation epoch is 1900-01-01, and a quarter of a day is 6 hours
	for Row in [["1900-01-01T06:00", 2.25], ["1970-01-02T18:00", 25570.75], ["2000-01-01T00:00", 36526],
		["1899-12-29T12:00", -0.5]]
		AssertEqual(Row[2], LLM_Agent_OleDate(Row[1]), Row[1])
	Refusal := "none"
	try LLM_Agent_OleDate("tomorrow")
	catch ValueError as Refused
		Refusal := Refused.Message
	AssertEqual("LLM_Agent_OleDate: not a local time.", Refusal, "no date is made up from a text")
}
Test("LLM agent dates: automation dates count days and fractions from 1899-12-30", _LACD_OleDates)
