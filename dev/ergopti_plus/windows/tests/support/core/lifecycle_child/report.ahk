; tests/support/core/lifecycle_child/report.ahk

; ==============================================================================
; MODULE: Lifecycle Child Report
; DESCRIPTION:
; Runs tests/support/core/lifecycle_child/child.ahk once for the whole suite and gives
; each test the text of its scenario.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the lifecycle did in one scenario of the child.
; @param {String} Scenario The scenario's function name without its LCW_ prefix.
; @returns {Array} Its lines.
LifecycleReport(Scenario) {
	static Records := 0
	if !(Records is Map)
		Records := _LifecycleReportRun()
	if !Records.Has(Scenario)
		throw Error("The lifecycle child wrote no record for " . Scenario . ".")
	return StrSplit(Records[Scenario], "`n")
}

_LifecycleReportRun() {
	global _DriverDir, TEST_NATIVE_SETTLE_TIMEOUT_MS
	Receipt := A_Temp . "\lifecycle_report_" . ProcessExist() . "_" . A_TickCount . ".txt"
	Run('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\support\core\lifecycle_child\child.ahk" "' . Receipt . '"', , "Hide", &ChildPid)
	try {
		if ProcessWaitClose(ChildPid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
			throw Error("The lifecycle child did not end within its bound.")
		if !FileExist(Receipt)
			throw Error("The lifecycle child wrote no receipt.")
		Records := Map()
		for Record in StrSplit(RTrim(FileRead(Receipt, "UTF-8"), Chr(3)), Chr(3)) {
			Parts := StrSplit(Record, Chr(2))
			Records[Parts[1]] := Parts[2]
		}
		return Records
	} finally {
		if ProcessExist(ChildPid) == ChildPid {
			ProcessClose(ChildPid)
			ProcessWaitClose(ChildPid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
		}
		if FileExist(Receipt)
			FileDelete(Receipt)
	}
}

; Compares a scenario line by line, so a failure names the line that differs. A line
; states only what the driver promises:
; - « * » stands for any text, where the wording of a log line is free;
; - calls between « and » are a set: which ones, neither their order nor how often. An
;   order that matters is asserted apart, by AssertLifecycleOrder.
; @param {String} Scenario As LifecycleReport takes it.
; @param {Array} Expected Its lines.
AssertLifecycleReport(Scenario, Expected) {
	Actual := LifecycleReport(Scenario)
	loop Max(Expected.Length, Actual.Length) {
		Wanted := A_Index <= Expected.Length ? Expected[A_Index] : "(nothing)"
		Got := A_Index <= Actual.Length ? Actual[A_Index] : "(nothing)"
		if !_LifecycleLineMatches(Wanted, Got)
			throw Error(Scenario . " line " . A_Index . " - expected: <" . Wanted . ">, actual: <" . Got . ">")
	}
}

; Checks that calls came in the order given, each after the last call of the one before.
; @param {String} Scenario As LifecycleReport takes it.
; @param {Integer} Line The line that holds the calls.
; @param {Array} Names The calls, with their arguments when they matter.
AssertLifecycleOrder(Scenario, Line, Names*) {
	Text := LifecycleReport(Scenario)[Line]
	if !RegExMatch(Text, "«([^»]*)»", &Calls)
		throw Error(Scenario . " line " . Line . " holds no calls: <" . Text . ">")
	Previous := 0
	for Name in Names {
		First := 0, Last := 0
		for Item in StrSplit(Calls[1], " | ") {
			if Item == Name || InStr(Item, Name . "(", true) == 1
				First := First ? First : A_Index, Last := A_Index
		}
		if !First || First <= Previous
			throw Error(Scenario . " line " . Line . " - " . Name . (First ? " came too early" : " was not called") . " in <" . Calls[1] . ">")
		Previous := Last
	}
}

_LifecycleLineMatches(Wanted, Got) {
	; Every second part is what « and » hold.
	Pattern := "", Sets := []
	for Part in StrSplit(Wanted, ["«", "»"]) {
		if Mod(A_Index, 2)
			Pattern .= _LifecycleTextPattern(Part)
		else
			Pattern .= "«([^»]*)»", Sets.Push(Part)
	}
	if !RegExMatch(Got, "s)^" . Pattern . "$", &Found)
		return false
	for Calls in Sets
		if !_LifecycleCallsMatch(StrSplit(Calls, " | "), StrSplit(Found[A_Index], " | "))
			return false
	return true
}

_LifecycleTextPattern(Text) => "\Q" . StrReplace(Text, "*", "\E.*?\Q") . "\E"

; Whether each wanted call was made and each call made was wanted.
_LifecycleCallsMatch(Wanted, Got) {
	Used := Map()
	for Want in Wanted {
		Seen := false
		for Call in Got
			if RegExMatch(Call, "s)^" . _LifecycleTextPattern(Want) . "$")
				Seen := true, Used[A_Index] := 1
		if !Seen
			return false
	}
	return Used.Count == Got.Length
}
