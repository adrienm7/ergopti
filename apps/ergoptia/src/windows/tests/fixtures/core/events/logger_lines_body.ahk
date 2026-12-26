; tests/fixtures/core/events/logger_lines_body.ahk

; ==============================================================================
; MODULE: Logger Lines
; DESCRIPTION:
; Starts the logger, then writes lines at every level, repeated and interleaved,
; over stand-ins: what is written, held back and counted. Argument: the report
; file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\logger_doors.ahk

Story.Tidy := (Text) => StrReplace(StrReplace(Text, Chr(0x2014), "--"), "Ergopti" . "Plus", "FORMER")
_LoggerPrivacyConfig()

; The start: the level, the lines written before it, the timer once.
Began() => " level " . LOGGER_MIN_LEVEL . " " . _LOGGER_DEBUG_ENABLED . _LOGGER_INFO_ENABLED . _LOGGER_WARN_ENABLED . _LOGGER_ERROR_ENABLED . " repeats " . _LOGGER_REPEAT_ENABLED . " started " . _LOGGER_FLUSH_TIMER_STARTED
Start(Days := 7) {
	global LOGGER_RETENTION_DAYS := Days
	LoggerInit()
	return Began()
}
Run("start", Start, , true), Run("start twice", () => Start() . Start()), Run("start without the days", () => Start(0)), Run("start with one day", () => Start(1))
Run("start, the settings read late", Start, Map("known1", 0)), Run("start, the settings refused late", Start, Map("known1", 0, "decode1", Error("broken"))), Run("start, a file of settings", () => (Sizes["c.toml"] := 1, Start()), Map("known1", 0)), Run("start, a broken file of settings", () => (Sizes["c.toml"] := 1, Start()), Map("known1", 0, "decode1", Error("broken")))
for Name, Value in Map("lowercase", "debug", "unknown", "loud", "a number", 5, "a list", [])
	Run("start at a level " . Name, Start, Map("served1", {Cache: Map("level", Value)}))
Run("start without a level", Start, Map("served1", {Cache: Map()}))
Early() {
	LoggerDebug("a", "1"), LoggerInfo("a", "2"), LoggerWarn("a", "3"), _LOGGER_PENDING.Push("bare"), _LOGGER_PENDING.Push("[LOUD] [a] 4")
	return Start()
}
Run("start after early lines", Early), Run("start after early lines, all kept", Early, Map("served1", {Cache: Map("level", "DEBUG")}))
Unruled() {
	global _SharedDir := ""
	Kept := _LoggerPrivacyState()["config"], _LoggerPrivacyState()["config"] := 0
	try return Start()
	finally {
		global _SharedDir := "V:\shared"
		_LoggerPrivacyState()["config"] := Kept
	}
}
Run("start without the privacy rules", Unruled), Run("days", () => (LoggerLoadTimings(), LOGGER_RETENTION_DAYS)), Run("days that are none", () => (LoggerLoadTimings(), 0), Map("timing1", 0)), Run("one day", () => (LoggerLoadTimings(), LOGGER_RETENTION_DAYS), Map("timing1", 1))
for Name in ["DEBUG", "trace", "INFO", "WARNING", "loud"]
	Run("level " . Name, Asked.Bind(Name))
Asked(Name) => Shown(LoggerResolveLevel(Name)) . " " . LoggerIsDetailed(Name) . " " . LoggerDetailedToggleTarget(Name)
Folder(Dir) {
	global _LogsDir := Dir
	return LoggerLogsDir() . " " . LoggerTodayLogPath() . " " . LoggerTodayErrorsPath()
}
Run("folder", () => Folder("L:\logs\/")), Run("folder of nothing", () => Folder("")), Run("folder of a number", () => Folder(5)), Run("folder without a base", () => Folder(""), Map("env1", ""))

; The lines of one level at each threshold.
Levels := ["DEBUG", "INFO", "WARNING", "ERROR"], Voices := Map("debug", LoggerDebug, "trace", LoggerTrace, "done", LoggerDone, "info", LoggerInfo, "evidence", LoggerEvidence, "start", LoggerStart, "success", LoggerSuccess, "warn", LoggerWarn, "error", LoggerError)
Speak(Level, Voice, Rest*) {
	global LOGGER_MIN_LEVEL := Level
	_LoggerRefreshFastFlags(), LoggerSetTestSink((Line) => Story.Say("heard(" . Told(Line) . ")")), Voice("tag", Rest*), LoggerClearTestSink()
	return LoggerRingBufferSnapshot().Length . LoggerIsDebugEnabled() . _LOGGER_TEST_SINK
}
Each(Level, Name, Voice) => Run(Name . " from " . Level, Speak.Bind(Level, Voice, "a {1}", "text"))
for Level in Levels
	for Name, Voice in Voices
		Each(Level, Name, Voice)
Run("level of nobody", () => (Speak("LOUD", LoggerInfo, "x"), Began())), Run("a line of an unknown level", () => _LoggerEmit("LOUD", "a", "b")), Run("a broken format", () => Speak("INFO", LoggerInfo, "a {1}", [], "y")), Run("a line that is a number", () => Speak("INFO", LoggerInfo, 5)), Run("a sink that raises", () => (LoggerSetTestSink((*) => [][1]), LoggerInfo("a", "b")))
Stamped() {
	global _LOGGER_STAMP_FN := () => "2026-01-02 11:11:11"
	LoggerInfo("a", "b")
}
Run("a line stamped", Stamped)

; The same line again, at once, then within the longer window.
Wait(Ms) {
	global Now += Ms
}
Say(Text, Voice := LoggerInfo) {
	loop parse Text
		(A_LoopField ~= "\d") ? Wait(100 * A_LoopField) : Voice("t", A_LoopField)
}
Loud(Text, Voice := LoggerInfo) => (LoggerSetTestSink((Line) => Story.Say("heard " . SubStr(Line, 21))), Say(Text, Voice))
for Text in ["aa", "aaab", "aba", "a9999aa9999a", "aA"]
	for Name, Voice in Map("info", LoggerInfo, "warn", LoggerWarn, "error", LoggerError, "evidence", LoggerEvidence)
		Same(Text, Name, Voice)
Same(Text, Name, Voice) => Run(Name . " said " . Text, () => Loud(Text, Voice))
Again(Label, Work) => Run("repeats, " . Label, () => (_LoggerRepeatEnable(), LoggerSetTestSink((Line) => Story.Say("heard " . SubStr(Line, 12))), Work()))
Templates(Voice, Names*) {
	for Name in Names
		Voice("t", "of {1}", Name), Wait(6000)
}
Closed() => _LoggerFlushRepeats(true)
Again("one template", () => (Templates(LoggerInfo, "x", "y", "z"), Closed())), Again("one template once more", () => (Templates(LoggerInfo, "x", "y"), Closed())), Again("the same text", () => (Say("a"), Wait(6000), Say("a"), Closed()))
Again("warnings by their text", () => (Templates(LoggerWarn, "x", "y", "x"), Closed())), Again("errors", () => (Templates(LoggerError, "x", "x"), Closed())), Again("evidence", () => (Templates(LoggerEvidence, "x", "y"), Closed())), Again("three texts", () => (Say("a"), Wait(6000), Say("b"), Wait(6000), Say("c"), Wait(6000), Say("cba"), Closed()))
Again("the window over", () => (Say("a"), Wait(6000), Say("a"), Wait(594000), Say("b"))), Again("the window not over", () => (Say("a"), Wait(6000), Say("a"), Wait(593999), Say("b"))), Again("the window over at a flush", () => (Say("a"), Wait(6000), Say("a"), Wait(594000), _LoggerFlushRepeats(false))), Again("a flush with nothing kept", () => _LoggerFlushRepeats(false)), Again("the older of two", () => (Say("a"), Wait(6000), Say("ab"), Wait(6000), Say("b"), Wait(588000), Say("c"), Wait(6000), Say("d")))
Again("midnight", () => (Say("a"), Wait(6000), Say("a"), Later(), Say("b"))), Again("midnight without a repeat", () => (Say("a"), Later(), Say("ab")))
Later() {
	global Today := "2026-01-03"
}
Again("the clock turned", () => (Set(0xFFFFFFFF), Say("a"), Set(6000), Say("a"), Set(599998), Say("b"), Set(599999), Say("c")))
Set(Value) {
	global Now := Value
}
Again("held and repeated", () => (Say("aa"), Wait(6000), Say("a"), Say("bb"), Closed())), Again("another tag", () => (LoggerInfo("t", "a"), LoggerInfo("u", "a"), LoggerInfo("t", "a"), Closed())), Again("another level", () => (LoggerInfo("t", "a"), LoggerWarn("t", "a"), LoggerInfo("t", "a"), Closed()))
Full(Rest*) {
	global LOGGER_REPEAT_CAPACITY := 2
	try {
		Say("a"), Wait(6000), Say("a"), Say("b"), Wait(6000)
		for Text in Rest
			Say(Text)
		return " " . Told(_LOGGER_REPEAT_OLDEST) . " " . _LOGGER_REPEAT_STREAKS.Count
	} finally {
		global LOGGER_REPEAT_CAPACITY := 64
	}
}
Again("one too many", () => Full("c")), Again("one too many, the first used", () => Full("a", "c")), Again("two too many", () => Full("c", "d")), Again("enabled twice", _LoggerRepeatEnable), Again("forgotten", () => (Say("a"), _LoggerRepeatDisable(), Wait(6000), Say("a"), _LOGGER_REPEAT_ENABLED)), Run("repeats, off", () => Loud("aa9999b"))

; The last lines kept, the counts, and the longest piece of work.
Kept(Size, Count) {
	global LOGGER_RING_BUFFER_SIZE := Size
	loop Count
		_LoggerPushRing("l" . A_Index)
	Answer := Joined(LoggerRingBufferSnapshot())
	global LOGGER_RING_BUFFER_SIZE := 200
	return Answer
}
for Count in [0, 2, 3, 4, 7]
	Run("ring of 3 after " . Count, Kept.Bind(3, Count))
Run("counts", () => (Say("ab"), Interval := Shown(LoggerVolumeInterval()), Say("c"), LoggerVolumeText(LoggerVolume()) . " then " . Interval . " then " . Shown(LoggerVolumeInterval()))), Run("counts of nothing", () => LoggerVolumeText(Map("info", 2)))
Longest(Work, NowMs, Window, Rest*) => (Work(), Best := LoggerTakeLongestLifecycle(NowMs, Window, Rest*), (IsObject(Best) ? Best.Tag . "," . Best.Msg . "," . Best.Ms . "," . Best.Running : Best) . " left " . _LoggerLifecycles().Closed.Length . _LoggerLifecycles().Open.Count)
Two() => (LoggerStart("a", "first"), Wait(50), LoggerStart("b", "second"), LoggerSuccess("a", "."), Wait(80), LoggerError("b", "."), LoggerSuccess("c", "never started"))
Run("longest", () => Longest(Two, 2000, 10)), Run("longest within 60", () => Longest(Two, 2000, 10, 60)), Run("longest within 80", () => Longest(Two, 2000, 10, 80)), Run("longest within nothing", () => Longest(Two, 2000, 10, 10))
Open() => (Two(), LoggerStart("d", "open"), LoggerStart("e", "open later"))
Run("longest still open", () => Longest(Open, 1230, 100)), Run("longest still open but too old", () => Longest(Open, 1231, 100)), Run("longest still open but too long", () => Longest(Open, 1230, 100, 90)), Run("longest of equals", () => Longest(() => (Two(), LoggerStart("d", "open")), 1210, 100)), Run("longest of none", () => Longest(() => 0, 1, 1))
Many() {
	global _LOGGER_INFO_ENABLED := False
	loop 40
		LoggerStart("m" . A_Index, "x"), Wait(A_Index == 5 ? 1 : 50 - A_Index), LoggerSuccess("m" . A_Index, ".")
	Text := ""
	for Row in _LoggerLifecycles().Closed
		Text .= Row.Tag . " "
	return Text
}
Run("work kept", Many)

; The one line of a launch that ends before the logger.
Bootstrap(Severity, Source, Message, Ruled := false) {
	global _SharedDir := Ruled ? "V:\shared" : ""
	State := _LoggerPrivacyState(), Known := State["config"], State["config"] := Ruled ? Known : 0
	try return _LoggerBootstrapMessage(Severity, Source, Message)
	finally {
		global _SharedDir := "V:\shared"
		State["config"] := Known
	}
}
for Index, Text in ["Another instance owns the former single-owner mutex after 12 ms; terminating without registering any hook.", "Another instance owns the single-owner mutex after 12 ms; terminating without registering any hook.", "Single-owner mutex acquisition failed (wait=0x0000001F, error=5); terminating without registering any hook.", "Another copy runs (pid 12); asked it to quit so this launch restarts the application.", "The running copy (pid 12) refused the close request.", "The running copy (pid 12) could not receive the close request.", "The running copy was not identified (still_running).", "The running copy released the single-owner mutex; this launch takes over.",
		"The files of this build could not be installed (stage=copy, error=-5); terminating without registering any hook.", "x The running copy (pid 12) refused the close request.", "The running copy (pid 12) refused the close request. C:\Users\me", "C:\Users\me"]
	Run("bootstrap " . Index, Bootstrap.Bind("INFO", "SecondLaunch", Text))
Known := "The running copy (pid 12) refused the close request."
for Name, Row in Map("of a transition", ["WARNING", "ConfigTransition", Known], "of the bundle", ["ERROR", "Bundle", Known], "of the product", ["INFO", "Ergopti" . "Plus", Known], "of another", ["INFO", "Other", Known], "at another level", ["DEBUG", "Bundle", Known], "with the rules", ["INFO", "Bundle", "C:\Users\me", true])
	Run("bootstrap " . Name, Bootstrap.Bind(Row*))
