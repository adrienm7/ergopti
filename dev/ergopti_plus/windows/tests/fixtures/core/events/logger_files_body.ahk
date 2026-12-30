; tests/fixtures/core/events/logger_files_body.ahk

; ==============================================================================
; MODULE: Logger Files
; DESCRIPTION:
; Appends, keeps back, repairs and flushes the log over stand-ins, with each step
; refused or interrupted in turn. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\logger_doors.ahk

; The privacy rules every line passes, read once.
Privacy(Root := "V:\shared", Again := "") {
	global _SharedDir := Root
	State := _LoggerPrivacyState(), State["config"] := 0, State["root"] := ""
	Config := _LoggerPrivacyConfig(), Answer := Config is Map ? StrReplace(Shown(Config["context"]), "user=" . A_UserName, "user=runner") . LoggerMaskUserName("me") : Told(Config)
	if Again != ""
		_SharedDir := Again, Config := _LoggerPrivacyConfig()
	return Answer . (IsObject(Config) ? " " . State["root"] : "")
}
Masked(Name) => (_LoggerPrivacyState()["config"] := 0, LoggerMaskUserName(Name))
Nobody() {
	global _SharedDir := ""
	return Masked("me")
}
Story.Tidy := (Text) => StrReplace(StrReplace(Text, "user=" . A_UserName, "user=ME"), Chr(0x2014), "--")
Run("privacy", Privacy, , true), Run("privacy twice", () => Privacy(, "V:\shared")), Run("privacy of another folder", () => Privacy(, "V:\Shared")), Run("privacy whose folder went", () => Privacy(, " ")), Run("privacy of nothing", () => Privacy("")), Run("privacy of a number", () => Privacy(5)), Run("privacy without a home", Privacy, Map("env1", "")), Run("mask before the rules", Nobody), Run("mask of a number", () => LoggerMaskUserName(5))
_SharedDir := "V:\shared", _LoggerPrivacyState()["config"] := 0, _ConfigDir := 5, Run("privacy without a configuration folder", Privacy), _ConfigDir := "V:\conf", Privacy()

; A flush, and each of its steps refused.
Queue(Lines, Errors := []) {
	global _LOGGER_PENDING := Lines, _LOGGER_PENDING_ERRORS := Errors
}
Main := "2026-01-02 10:00:00 [INFO] [a] one", Bad := "2026-01-02 10:00:00:001 [ERROR] [a] two", Old := "2026-01-01 23:59:59 [WARNING] [b] three"
Run("flush", () => (Queue([Main]), _LoggerFlush()), , true), Run("flush to the disk", () => (Queue([Main], [Bad]), Sizes["L:\all_2026-01-02.log"] := 5, _LoggerFlush(true)), , true)
Run("flush of nothing", () => _LoggerFlush()), Run("flush of two days", () => (Queue(["", "===== x", Old, "tail", Main, "end"], [Old]), _LoggerFlush())), Run("flush of a day refused", () => (Queue([Old, Main]), _LoggerFlush()), Map("open1", 0)), Run("flush of a day that is not open", () => (Queue([Old, "tail"]), _LoggerFlush()))
PutOff(Force) {
	LoggerDeferStableFlush(true), Queue([Main], [Bad]), _LoggerFlush(Force), Owed := _LOGGER_UNSTABLE_PATHS.Count, Story.Say("then")
	LoggerDeferStableFlush(false)
	return Owed . " owed, then " . _LOGGER_UNSTABLE_PATHS.Count . " deferred " . _LOGGER_STABLE_DEFERRED
}
Run("flush to the disk put off", () => PutOff(true), , true), Run("flush put off", () => PutOff(false))
Rolled(Days) {
	global Today := "2026-01-03", LOGGER_RETENTION_DAYS := Days
	Queue([Main, "2026-01-03 00:00:00 [INFO] [a] new"])
	return _LoggerFlush() . " " . LOGGER_LOG_PATH . " " . LOGGER_ERRORS_LOG_PATH . " " . _LOGGER_PATH_DATE
}
Run("flush after midnight", () => Rolled(0)), Run("flush after midnight, its folder there", () => (Folders["L:\logs\"] := 1, Rolled(7))), Run("flush after midnight, no folder", () => Rolled(1), Map("make1", Error("no")))
Undated() {
	global _LOGGER_PATH_DATE := ""
	Queue([Old]), Kept := _LoggerFlush()
	global _LOGGER_PATH_DATE := "2026-01-02", LOGGER_LOG_PATH := "nofolder.log"
	Queue([Old, Main])
	return Kept . _LoggerFlush()
}
Run("flush before the first path", Undated)
Again(Force) => (_LoggerFlush(Force), LoggerInfo("late", "written meanwhile"), 1)
Run("flush asked during a flush", () => (Queue([Main]), _LoggerFlush()), Map("write1", () => Again(false))), Run("flush to the disk asked during a flush", () => (Queue([Main]), _LoggerFlush()), Map("write1", () => Again(true))), Run("append of a file in use", () => (Queue([Main]), _LoggerFlush()), Map("write1", () => (_LoggerAppendComplete("l:\ALL_2026-01-02.log", "x"), 1)))
Capped() {
	global LOGGER_PENDING_CAP := 2
	Queue(["l1", "l2", "l3"], ["e1", "e2", "e3", "e4"])
	return _LoggerFlush()
}
Run("flush refused at the cap", Capped, Map("open1", 0, "open2", 0)), Run("flush after lines were dropped", () => (Queue([Main]), Lost(1), _LoggerFlush())), Run("flush after more lines were dropped", () => (Queue([Main]), Lost(2), LoggerSetTestSink((Line) => Story.Say("heard " . Line)), _LoggerFlush())), Run("flush refused after lines were dropped", () => (Queue([Main]), Lost(2), _LoggerFlush()), Map("open1", 0))
Lost(Count) {
	global _LOGGER_DROPPED_LINES := Count
}

; One append by its own doors, with a debt before it.
Append(Rest*) => _LoggerAppendComplete("L:\x.log", "text`r`n", Rest*)
Run("append", () => Append(), , true), Run("append to the disk", () => Append(true), , true), Run("append by its own doors", () => Append(true, (Path, Rest*) => Story.Ask("own open", LogFile(Path), Path), (File) => Story.Ask("own sync", 1), (Rest*) => Story.Ask("own cut", 1, Rest[2]), (Rest*) => 1), , true)
Run("append of records", () => _LoggerAppendComplete("L:\x.log", "a`r`n" . Bad . "`r`n", false, 0, 0, 0, 0, ["a", Bad])), Run("append of other records", () => Append(false, 0, 0, 0, 0, ["other"])), Run("append of a record that is no text", () => Append(false, 0, 0, 0, 0, [5]))
for Name, Line in Map("a tag", "2026-01-02 10:00:00 [DONE] [a b] t`nu", "a level unknown", "2026-01-02 10:00:00 [LOUD] [a] t", "an empty tag", "2026-01-02 10:00:00 [INFO] [] t", "a session", "===== 2026-01-02 10:00:00:001 " . Chr(0x2014) . " " . FormerName() . " session opened =====", "a session of another", "===== 2026-01-02 10:00:00:001 " . Chr(0x2014) . " X session opened =====", "a line before", "x2026-01-02 10:00:00 [INFO] [a] t")
	Run("append of " . Name, _LoggerAppendComplete.Bind("L:\x.log", Line . "`r`n", false, 0, 0, 0, 0, [Line]))
FormerName() => "Ergopti" . "Plus"
Run("append to no path", () => _LoggerAppendComplete("", "x") . _LoggerAppendComplete(5, "x") . _LoggerAppendComplete("L:\x.log", 5))
Owe(Path := "l:\X.log") => (File := LogFile("owed"), _LoggerRememberAppendDebt(Path, 3, &File), IsObject(File))
Run("append after a debt", () => Owe() . Append(true), , true), Run("append beside a debt", () => Owe("L:\y.log") . Append()), Run("debt already there", () => Owe() . Owe()), Run("append during a repair", () => (Owe(), Append()), Map("SetEndOfFile1", () => (Append(), 1)))
Bounded(Size, Archive, Max) => (Size ? Sizes["L:\x.log"] := Size : 0, Archive ? Sizes["L:\x.log.1"] := Archive : 0, LoggerAppendBoundedDebug("L:\x.log", "12345", Max))
for Name, Row in Map("a new file", [0, 0, 20], "a file with room", [12, 0, 20], "a full file", [13, 0, 20], "a full file and its archive", [13, 5, 20], "a file too big", [21, 5, 20], "an archive too big", [1, 21, 20], "an archive just right", [1, 20, 20], "a new file at the limit", [0, 0, 11], "a line too long", [0, 0, 10], "a file just full", [20, 0, 20])
	Run("bounded, " . Name, Bounded.Bind(Row*))
Run("bounded step by step", () => (Owe("L:\x.log.1"), Bounded(13, 5, 20)), , true), Run("bounded by the usual size", () => (Sizes["L:\x.log"] := 1048570, LoggerAppendBoundedDebug("L:\x.log", "12345"))), Run("bounded by wrong sizes", () => LoggerAppendBoundedDebug("L:\x.log", "", 3) . LoggerAppendBoundedDebug("L:\x.log", "", 4.5) . LoggerAppendBoundedDebug("", "x", 50) . LoggerAppendBoundedDebug("L:\x.log", 5, 50)), Run("bounded by 5 bytes", () => LoggerAppendBoundedDebug("L:\x.log", "", 5)), Run("bounded by 4 bytes", () => LoggerAppendBoundedDebug("L:\x.log", "", 4))
Level(Name) {
	global LOGGER_MIN_LEVEL := Name
	_LoggerRefreshFastFlags()
}
Run("bounded, not detailed", () => (Level("INFO"), Bounded(0, 0, 50)))

; The end of the program, and a reader who needs the last lines.
Ended() => (Answer := LoggerPrepareShutdown(&Refusal), Answer . " " . Shown(Refusal) . " settles " . Told(LoggerShutdownRefusalSettles(Refusal)))
Run("end", () => (Queue([Main], [Bad]), Owe(), Ended()), , true), Run("end with nothing", Ended), Run("end during a flush", () => (Flushing(), Ended())), Run("end during an append", () => (_LOGGER_APPEND_OWNERS["x"] := 1, Ended())), Run("end during a repair", () => (_LOGGER_APPEND_DEBT_REPAIRS["x"] := 1, Ended()))
Run("end with a late line", () => (Queue([Main]), Ended()), Map("write1", () => (LoggerInfo("a", "late"), 1))), Run("end with lines without end", () => (Queue([Main]), LoggerPrepareShutdown(&Refusal, (Force) => (Story.Say("own flush " . Force), 1)) . Shown(Refusal))), Run("end, its second flush refused", () => (Queue([Main]), Second := 0, LoggerPrepareShutdown(&Refusal, (Force) => ++Second < 2) . Shown(Refusal)))
Flushing() {
	global _LOGGER_FLUSH_ACTIVE := true
}
Run("read", () => (Queue([Main]), LoggerFlushForRead()), , true), Run("read with a late line", () => (Queue([Main]), LoggerFlushForRead()), Map("write1", () => (LoggerInfo("a", "late"), 1))), Run("read without end", () => (Queue([Main]), Times := 0, LoggerFlushForRead((Force) => (Times += Force, 1)) . Times)), Run("read, its second flush refused", () => (Queue([Main]), Second := 0, LoggerFlushForRead((Force) => ++Second < 2) . Second)), Run("read during a flush", () => (Flushing(), LoggerFlushForRead((*) => 1))), Run("settled", LoggerFlushSettled)
Reading(Ports, Attempt := 1) => LoggerReadAfterFlush(() => "text", () => "refused", Ports, Attempt)
Run("reader", () => Reading(0)), Run("reader refused", () => (Queue([Main]), Reading(0)), Map("open1", 0)), Run("reader who waits", () => (Flushing(), Reading(0))), Run("reader who waited", () => (Flushing(), Reading(0, 2))), Run("reader who waited too much", () => (Flushing(), Reading(0, 3))), Run("reader without callbacks", () => LoggerReadAfterFlush(5, () => 1)), Run("reader without a refusal", () => LoggerReadAfterFlush(() => 1, 5))
Run("reader by its ports", () => Reading(Map("flush", (*) => 0, "settled", () => 0, "attempts", 2, "retry_ms", 40, "schedule", (Next, Ms) => Story.Say("later " . Ms . " " . Shown(Next()))))), Run("reader settled by its ports", () => Reading(Map("flush", (*) => 0, "settled", () => 1)))
Run("leave", () => (Queue([Main]), _LoggerRepeatEnable(), LoggerInfo("a", "x"), LoggerInfo("a", "x"), LoggerDebug("a", "y"), LoggerDebug("a", "z"), LoggerDebug("a", "y"), _LoggerOnExitFlush("Exit", 0)))
for Name, Row in Map("nothing", 0, "a flush", Map("flush_active", 1, "append_owners", 0, "append_repairs", 0), "an owner", Map("flush_active", 0, "append_owners", 1, "append_repairs", 0), "a repair", Map("flush_active", 0, "append_owners", 0, "append_repairs", 1), "none of them", Map("flush_active", 0, "append_owners", 0, "append_repairs", 0))
	Run("settles " . Name, LoggerShutdownRefusalSettles.Bind(Row))
