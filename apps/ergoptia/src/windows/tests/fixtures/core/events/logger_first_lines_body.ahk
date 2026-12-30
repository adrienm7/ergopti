; tests/fixtures/core/events/logger_first_lines_body.ahk

; ==============================================================================
; MODULE: First Lines Of The Logger
; DESCRIPTION:
; What the logger holds before anything started it, the names that could be taken
; for one another, and what a flush leaves alone, over stand-ins. Argument: the
; report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\logger_doors.ahk

Story.Tidy := (Text) => StrReplace(StrReplace(Text, Chr(0x2014), "--"), "Ergopti" . "Plus", "FORMER")
_LoggerPrivacyConfig()

; Before the start: no line, no count, no place for the errors.
Story.One("counts before anything", () => LoggerVolumeText(LoggerVolume()) . " then " . Shown(LoggerVolumeInterval()))
Story.One("state before anything", () => Shown(_LoggerShutdownRefusalSnapshot("start")))
Story.One("lines before anything", () => Joined(LoggerRingBufferSnapshot()))
Story.One("an error before the start", () => (LoggerSetTestSink((Line) => Story.Say("heard " . Told(SubStr(Line, 25)))), LoggerError("a", "mutated"), LoggerClearTestSink(), Joined(LoggerRingBufferSnapshot()) . Left()))
Story.One("counts after an error", () => LoggerVolumeText(LoggerVolume()))
Story.One("repeats closed before the start", () => (_LoggerFlushRepeats(true), _LoggerFlushRepeats(false), Left()))
; The first start arms its timer, and removes no old file: how long they stay is not known yet.
Story.One("the first start", () => (LoggerInit(), Left()))
; The bounds the logger starts with: what waits for a file, what is kept for a report.
Numbered(Count) {
	Lines := []
	loop Count
		Lines.Push("n" . A_Index)
	return Lines
}
Waiting() {
	global _LOGGER_PENDING := [], _LOGGER_DROPPED_LINES := 0
	_LoggerRequeue(Numbered(5002), [])
	return _LOGGER_PENDING.Length . " from " . _LOGGER_PENDING[1] . " dropped " . _LOGGER_DROPPED_LINES
}
Story.One("more lines than may wait", Waiting)
Reported() {
	for Line in Numbered(205)
		_LoggerPushRing(Line)
	Kept := LoggerRingBufferSnapshot()
	return Kept.Length . " from " . Kept[1] . " to " . Kept[Kept.Length]
}
Run("more lines than are kept", Reported)
Streaks() {
	_LoggerRepeatEnable()
	for Line in Numbered(65)
		LoggerInfo("t", Line)
	Held := _LOGGER_REPEAT_STREAKS.Count
	Fresh()
	return Held
}
Run("more texts than are watched for repeats", Streaks)
; A flush reads the time only for a repeat it may close: a line logged between that reading and the closing would lose its own.
Quiet(Lines*) {
	_LoggerRepeatEnable()
	for Line in Lines
		LoggerInfo("t", Line)
	global _LOGGER_CLOCK_FN := () => (Story.Say("asked the time"), Now)
	return _LoggerFlushRepeats(false)
}
Run("a flush without a repeat to close", Quiet), Run("a flush with a repeat it may close", Quiet.Bind("a"))

Say(Voice, Tag, Text) => Voice(Tag, Text)
Repeated(Work) => (_LoggerRepeatEnable(), LoggerSetTestSink((Line) => Story.Say("heard " . Told(SubStr(Line, 25)))), Work())
Closed() => _LoggerFlushRepeats(true)
Wait(Ms) {
	global Now += Ms
}
; A space ends a tag no more than it begins a text.
Run("a tag and a text cut elsewhere", () => Repeated(() => (LoggerInfo("t a", "b"), LoggerInfo("t", "a b"), LoggerInfo("t a", "b"), Closed())))
Run("a tag and a text cut elsewhere, at once", () => (LoggerInfo("t a", "b"), LoggerInfo("t", "a b")))
; The oldest streak left is not the last one by its name.
Oldest(Rest*) {
	global LOGGER_REPEAT_CAPACITY := 3
	try {
		for Text in ["a", "b", "c", "d"]
			LoggerInfo("t", Text), Wait(1000)
		return _LOGGER_REPEAT_OLDEST . " of " . _LOGGER_REPEAT_STREAKS.Count . " " . Named()
	} finally {
		global LOGGER_REPEAT_CAPACITY := 64
	}
}
Named() {
	Text := ""
	for , Streak in _LOGGER_REPEAT_STREAKS
		Text .= Streak.Text . "@" . Streak.Start . " "
	return Text
}
Run("the oldest of three left", () => Repeated(Oldest))
Run("a repeat once disabled", () => Repeated(() => (LoggerInfo("t", "a"), Wait(6000), LoggerInfo("t", "a"), _LoggerRepeatDisable(), _LOGGER_REPEAT_STREAKS.Count . " " . Told(_LOGGER_REPEAT_OLDEST))))

; Among equally short pieces of work, the first one leaves.
Equals(Count) {
	global _LOGGER_INFO_ENABLED := False
	loop Count
		LoggerStart("m" . A_Index, "x"), LoggerSuccess("m" . A_Index, ".")
	Text := ""
	for Row in _LoggerLifecycles().Closed
		Text .= Row.Tag . " "
	return Text
}
Run("work of the same length", () => Equals(_LoggerLifecycles().Kept + 1))

; A session line is known by its whole text.
Session(Before, After := "") => Before . Chr(0x2014) . " " . "Ergopti" . "Plus" . " session opened =====" . After
for Name, Line in Map("a session line", Session("===== 2026-01-02 10:00:00:001 "), "a session line after a text", Session("secret "), "a session line before a text", Session("===== 2026-01-02 10:00:00:001 ", " secret"), "the end of a session line", Session(""))
	Run("append of " . Name, _LoggerAppendComplete.Bind("L:\x.log", Line . "`r`n", false, 0, 0, 0, 0, [Line]))
; Lines written during a flush that succeeds are not counted against the cap.
Capped(Voice) {
	global LOGGER_PENDING_CAP := 1, _LOGGER_PENDING := ["one"], _LOGGER_PENDING_ERRORS := ["two"]
	Story.Said["write1"] := () => (Voice("a", "x"), Voice("a", "y"), Voice("a", "z"), 1)
	return _LoggerFlush()
}
Run("lines written during a flush at the cap", () => Capped(LoggerInfo)), Run("warnings written during a flush at the cap", () => Capped(LoggerWarn))
; An append gives its file back in one piece, whatever comes.
class Owned extends Map {
	Delete(Key) => (Story.Say("released " . Key), super.Delete(Key))
}
Owning(Rest*) {
	global _LOGGER_APPEND_OWNERS := Owned()
	return _LoggerAppendComplete("L:\X.log", "text`r`n", Rest*)
}
Run("an append releases its file", Owning), Run("an append refused releases its file", Owning, Map("open1", 0))
ExitApp(0)
