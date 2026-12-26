; tests/fixtures/core/events/logger_late_moments_body.ahk

; ==============================================================================
; MODULE: Logger Late Moments
; DESCRIPTION:
; What the logger keeps when two of its own rules meet, over stand-ins of the files
; and of the clock: a repair during a repair, writes put off twice, a line of more
; bytes than letters, a new day after midnight. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\logger_doors.ahk

_LoggerPrivacyConfig()
global Heard := ""

Tell(Label, Work) {
	Fresh(), Story.Reset()
	try Answer := Work.Call()
	catch as Err
		Answer := "raised " . Err.Message
	FileAppend(Label . ": " . Answer . "`n", A_Args[1], "UTF-8-RAW")
}
; The lines heard, without their stamp, while repeats are collapsed.
Repeats(Label, Work) => Tell(Label, () => (_LoggerRepeatEnable(), LoggerSetTestSink(Hear), Work()))
Hear(Line) {
	global Heard .= (Heard == "" ? "" : ", ") . StrReplace(RegExReplace(SubStr(Line, 25), " between .*"), Chr(0x2191), "again")
}
AllHeard() {
	global Heard
	Text := Heard, Heard := ""
	return Text
}
Wait(Ms) {
	global Now += Ms
}
Say(Text) => LoggerInfo("t", Text)

Unnamed() {
	global ConfigurationFile := unset
	try return (LoggerInit(), LOGGER_MIN_LEVEL)
	finally ConfigurationFile := "c.toml"
}
Tell("level without a settings file", Unnamed)

Repaired() {
	File := LogFile("owed"), _LoggerRememberAppendDebt("L:\x.log", 3, &File), _LOGGER_APPEND_DEBT_REPAIRS["l:\x.log"] := true
	return _LoggerRepairAppendDebt("L:\x.log", (*) => 1, (*) => 1) . " repairs " . _LOGGER_APPEND_DEBT_REPAIRS.Count . " debts " . _LOGGER_APPEND_DEBTS.Count
}
Tell("repair during a repair", Repaired)

PutOff(Work) {
	LoggerDeferStableFlush(true), _LOGGER_UNSTABLE_PATHS["p"] := true, Work()
	return "owed " . _LOGGER_UNSTABLE_PATHS.Count . " deferred " . _LOGGER_STABLE_DEFERRED . Story.Trace
}
Tell("writes put off twice", () => PutOff(() => LoggerDeferStableFlush(true)))
Tell("leave with writes put off", () => PutOff(() => _LoggerOnExitFlush("Exit", 0)))

; The stand-in of the privacy rules puts one more letter before the line.
Bounded(Line, Max, Size := 0) {
	Size ? Sizes["L:\x.log"] := Size : 0
	return LoggerAppendBoundedDebug("L:\x.log", Line, Max) . (InStr(Story.Trace, " move(") ? " moved" : "")
}
Tell("accented line one byte too long", () => Bounded("éé345", 12))
Tell("accented line just short enough", () => Bounded("éé345", 13))
Tell("line after one byte", () => Bounded("12345", 11, 1))

Equal() {
	_LoggerLifecycles().Closed := [{Tag: "first", Msg: "m", Ms: 80, Running: false}, {Tag: "second", Msg: "m", Ms: 80, Running: false}]
	return LoggerTakeLongestLifecycle(2000, 10).Tag
}
Tell("longest of two equal works", Equal)

NextDay() {
	Say("a"), Wait(6000)
	global Today := "2026-01-03"
	Say("b"), Wait(6000), Say("b")
	return AllHeard()
}
Repeats("a line repeated after midnight", NextDay)
Repeats("the oldest once an older one is closed", () => (Say("a"), Wait(6000), Say("b"), Wait(594000), _LoggerFlushRepeats(false), AllHeard(), _LOGGER_REPEAT_OLDEST))
Crowded() {
	global LOGGER_REPEAT_CAPACITY := 2
	try return (Say("a"), Wait(6000), Say("b"), Wait(1), Say("c"), AllHeard(), _LOGGER_REPEAT_OLDEST)
	finally LOGGER_REPEAT_CAPACITY := 64
}
Repeats("the oldest is one millisecond old", Crowded)
; The lines held back at once are told before the older repeat that ends, and once.
Repeats("a repeat that ends while a line is held", () => (Say("a"), Wait(6000), Say("a"), Wait(590000), Say("b"), Say("b"), Wait(4000), _LoggerFlushRepeats(false), _LoggerFlushRepeats(true), AllHeard()))

; A summary that is due goes with the next flush, with no other line to call it.
Repeats("a repeat that ends in silence", () => (Say("a"), Wait(6000), Say("a"), Wait(594000), _LoggerFlush(), AllHeard()))

; A start whose settings cannot be read keeps the usual level, not the one before.
Failed() {
	Story.Said := Map("known1", Error("unreadable"))
	try LoggerInit()
	return LOGGER_MIN_LEVEL
}
Tell("level of a start that failed", Failed)

Tell("append of no record", () => _LoggerAppendComplete("L:\x.log", "", false, 0, 0, 0, 0, []))
Unruled() {
	global _SharedDir := ""
	State := _LoggerPrivacyState(), Kept := State["config"], State["config"] := 0
	try return Told(_LoggerAppendComplete("L:\x.log", "text")) . " " . _LOGGER_LAST_APPEND_FAILURE
	finally {
		global _SharedDir := "V:\shared"
		State["config"] := Kept
	}
}
Tell("append before the privacy rules", Unruled)
; The write is refused, then what should cut it back raises: the file is still owed.
Owed() {
	Story.Said := Map("write1", 0)
	return _LoggerAppendComplete("L:\x.log", "text", false, 0, 0, (*) => [][1]) . " debts " . _LOGGER_APPEND_DEBTS.Count
}
Tell("append whose repair raises", Owed)
Tell("usual size, just full", () => Bounded("12345", 0, 1048568))
Tell("usual size, one byte too many", () => Bounded("12345", 0, 1048569))

Silenced() {
	global _LOGGER_ERROR_ENABLED := false
	LoggerSetTestSink(Hear), LoggerError("t", "unheard")
	Text := AllHeard() . "dropped " . _LOGGER_VOLUME["dropped"]
	_LoggerRefreshFastFlags()
	return Text . ", then errors " . _LOGGER_ERROR_ENABLED
}
Tell("errors turned off", Silenced)
Tell("a text without values", () => (LoggerSetTestSink(Hear), Say("a {1} b"), AllHeard()))
ExitApp(0)
