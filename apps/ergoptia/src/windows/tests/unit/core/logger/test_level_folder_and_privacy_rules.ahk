; tests/unit/core/logger/test_level_folder_and_privacy_rules.ahk

; ==============================================================================
; MODULE: Logger Level, Folder And Privacy Rule Tests
; DESCRIPTION:
; What the logger decides before it writes: the level a stored value means, the
; folder and the daily names of its files, its first initialization, and what
; the privacy policy masks, withholds or refuses.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_logger.ahk

; The name the session banner and the entry script's bootstrap lines carry: the
; application's third former name, which log readers already look for.
_LgRu_SessionName() => AppDirsMigrationFormerFolderNames()[3]

_LgRu_Refusal(Callback) {
	try Callback.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return "accepted"
}





; =========================
; =========================
; ======= 1/ Levels =======
; =========================
; =========================

_LgRu_Levels() {
	for Row in [["DEBUG", "DEBUG", 0], ["debug", "DEBUG", 0], ["Warning", "WARNING", 0], ["done", "DONE", 0],
		["", "INFO", 1], ["verbose", "INFO", 1], [" INFO", "INFO", 1], [20, "INFO", 1], [Map(), "INFO", 1]] {
		Resolved := LoggerResolveLevel(Row[1])
		AssertEqual(2, Resolved.Count)
		AssertEqual(Row[2], Resolved["level"], "case " . A_Index)
		AssertEqual(Row[3], Resolved["refused"], "case " . A_Index)
	}
	for Row in [["DEBUG", true, "INFO"], ["trace", true, "INFO"], ["DONE", true, "INFO"], ["INFO", false, "DEBUG"],
		["START", false, "DEBUG"], ["WARNING", false, "DEBUG"], ["ERROR", false, "DEBUG"], ["other", false, "DEBUG"]] {
		AssertEqual(Row[2], LoggerIsDetailed(Row[1]), Row[1] . " is detailed")
		AssertEqual(Row[3], LoggerDetailedToggleTarget(Row[1]), "a click from " . Row[1])
	}
}
Test("logger rules: a stored level is read without case and falls back to INFO", _LgRu_Levels)

_LgRu_Retention() {
	global _TimingsCache, LOGGER_RETENTION_DAYS
	Saved := [_TimingsCache, LOGGER_RETENTION_DAYS]
	try {
		_TimingsCache := Map("logger", Map("retention_days", 1))
		LoggerLoadTimings()
		AssertEqual(1, LOGGER_RETENTION_DAYS)
		_TimingsCache["logger"]["retention_days"] := 0
		AssertEqual("ValueError: [logger] retention_days must be at least 1 day, got 0.", _LgRu_Refusal(LoggerLoadTimings))
		AssertEqual(1, LOGGER_RETENTION_DAYS, "a refused window changes nothing")
	} finally
		_TimingsCache := Saved[1], LOGGER_RETENTION_DAYS := Saved[2]
}
Test("logger rules: the retention window is at least one day", _LgRu_Retention)





; ==========================
; ==========================
; ======= 2/ Folders =======
; ==========================
; ==========================

_LgRu_AbsoluteFolders() {
	for Row in [["C:\x", 1], ["z:/x", 1], [" D:\ ", 1], ["\\srv\share", 1], ["//srv/share", 1], ["C:", 0], ["C:x", 0],
		["\x", 0], ["x\y", 0], ["", 0], ["1:\x", 0], ["CC:\x", 0], ["%APPDATA%\x", 0]]
		AssertEqual(Row[2], LoggerIsAbsoluteFolder(Row[1]) ? 1 : 0, "<" . Row[1] . ">")
}
Test("logger rules: a logs folder is absolute on a drive or a share", _LgRu_AbsoluteFolders)

_LgRu_OverrideBody(Probe) {
	Default := "D:\def\"
	App := AppDirsFolderName()
	for Row in [["", Default], ["  ", Default], ["d:/DEF", Default], ["D:\def\", Default],
		["X:\other", "X:\other\" . App . "\"], ["X:/other//", "X:\other\" . App . "\"], ["X:\" . App, "X:\" . App . "\"],
		["X:\" . StrUpper(App) . "\", "X:\" . StrUpper(App) . "\"], ["X:\" . App . "2", "X:\" . App . "2\" . App . "\"],
		["\\srv\s", "\\srv\s\" . App . "\"]]
		AssertEqual(Row[2], LoggerResolveLogsDir(Row[1], Default), "<" . Row[1] . ">")
	Formers := AppDirsMigrationFormerFolderNames()
	Assert(Formers.Length >= 2, "the application has former names")
	for Former in Formers
		for Spelling in [Former, StrUpper(Former)]
			AssertEqual("X:\" . Spelling . "\", LoggerResolveLogsDir("X:\" . Spelling, Default), "a former name is used as it is")
	AssertEqual(0, Probe.Lines.Length)
	AssertEqual(Default, LoggerResolveLogsDir("logs/here", Default))
	_LogIso_Lines(["[ERROR] [Logger] LogsDirPath 'logs/here' is not an absolute folder; logs stay in 'D:\def\'."],
		Probe.Lines, "a refused folder is reported")
	for Bad in [[5, Default], ["", 5], ["", ""]]
		AssertEqual("TypeError: LoggerResolveLogsDir needs a String override and a default folder.",
			_LgRu_Refusal(LoggerResolveLogsDir.Bind(Bad*)))
}
Test("logger rules: an override folder gains the application's own subfolder", () => _LogIso_Run(_LgRu_OverrideBody))

_LgRu_Locations(Probe) {
	global _LogsDir, LOGGER_LOG_PATH, LOGGER_ERRORS_LOG_PATH, _LOGGER_PATH_DATE
	SavedDir := _LogsDir, SavedEnv := EnvGet("LOCALAPPDATA")
	Root := _LgQs_Folder()
	try {
		EnvSet("LOCALAPPDATA", "C:\Local\/")
		AssertEqual("C:\Local\" . AppDirsFolderName() . "\logs\", LoggerDefaultLogsDir())
		_LogsDir := ""
		AssertEqual("C:\Local\" . AppDirsFolderName() . "\logs\", LoggerLogsDir(), "before boot resolved a folder")
		EnvSet("LOCALAPPDATA", "")
		AssertEqual("Error: %LOCALAPPDATA% is empty: the default logs folder cannot be resolved.", _LgRu_Refusal(LoggerDefaultLogsDir))
		_LogsDir := "C:\logs/\"
		AssertEqual("C:\logs\", LoggerLogsDir())
		AssertEqual("C:\logs\crash_reports\", LoggerCrashReportsDir())
		Today := FormatTime(, "yyyy-MM-dd")
		AssertEqual("C:\logs\" . AppDirsLogUnifiedPrefix() . Today . ".log", LoggerTodayLogPath())
		AssertEqual("C:\logs\" . AppDirsLogUnifiedPrefix() . "errors_" . Today . ".log", LoggerTodayErrorsPath())
		_LogsDir := Root . "new"
		AssertEqual(Root . "new\", _LoggerResolveDatedPaths())
		AssertTrue(DirExist(Root . "new") != "", "the folder is created")
		AssertEqual(Root . "new\" . AppDirsLogUnifiedPrefix() . Today . ".log", LOGGER_LOG_PATH)
		AssertEqual(Root . "new\" . AppDirsLogUnifiedPrefix() . "errors_" . Today . ".log", LOGGER_ERRORS_LOG_PATH)
		AssertEqual(Today, _LOGGER_PATH_DATE)
	} finally {
		_LogsDir := SavedDir
		EnvSet("LOCALAPPDATA", SavedEnv)
		DirDelete(Root, true)
	}
}
Test("logger rules: every log path follows the resolved folder and the day", () => _LogIso_Run(_LgRu_Locations))





; =================================
; =================================
; ======= 3/ Initialization =======
; =================================
; =================================

_LgRu_Init(Probe) {
	global _LogsDir, ConfigurationFile, _LOGGER_FLUSH_TIMER_STARTED, LOGGER_MIN_LEVEL, LOGGER_LOG_PATH
	global _LOGGER_REPEAT_ENABLED, _LOGGER_DEBUG_ENABLED, _LOGGER_PENDING, LOGGER_RETENTION_DAYS
	Saved := [_LogsDir, ConfigurationFile, _LOGGER_FLUSH_TIMER_STARTED]
	Root := _LgQs_Folder()
	Old := AppDirsLogUnifiedPrefix() . "2020-01-01.log"
	try {
		_LogsDir := Root, ConfigurationFile := Root . "config.toml", _LOGGER_FLUSH_TIMER_STARTED := false
		LOGGER_RETENTION_DAYS := 14
		FileAppend('[script]`nlog_level = "warning"`n', ConfigurationFile, "UTF-8-RAW")
		FileAppend("old", Root . Old, "UTF-8-RAW")
		; A line goes to the file of its own day: the one opened here is today's.
		Probe.Stamp := FormatTime(, "yyyy-MM-dd") . " 10:00:00:000"
		LoggerInfo("T", "early info"), LoggerWarn("T", "early warning")
		LoggerInit()
		AssertEqual("WARNING", LOGGER_MIN_LEVEL)
		AssertFalse(_LOGGER_DEBUG_ENABLED)
		AssertTrue(_LOGGER_FLUSH_TIMER_STARTED)
		AssertTrue(_LOGGER_REPEAT_ENABLED)
		AssertEqual("", FileExist(Root . Old), "an expired log is purged")
		AssertEqual(0, _LOGGER_PENDING.Length)
		Text := FileRead(LOGGER_LOG_PATH, "UTF-8")
		AssertTrue(RegExMatch(Text, "^" . Probe.Stamp . " \[WARNING\] \[T\] early warning\r\n\r\n"
			. "===== \d{4}-\d\d-\d\d \d\d:\d\d:\d\d:\d{3} — " . _LgRu_SessionName() . " session opened =====\r\n$"),
			"the pre-init queue at the stored level, then the session banner: " . Text)
		; A second initialization only reads the level again.
		FileDelete(ConfigurationFile)
		FileAppend('[script]`nlog_level = "loud"`n', ConfigurationFile, "UTF-8-RAW")
		LOGGER_RETENTION_DAYS := 0
		FileAppend("old", Root . Old, "UTF-8-RAW")
		_LOGGER_DEBUG_ENABLED := true, Probe.Lines := []
		LoggerInit()
		AssertEqual("INFO", LOGGER_MIN_LEVEL)
		AssertTrue(FileExist(Root . Old) != "", "no window yet, no purge")
		AssertEqual("[DEBUG] [Logger] Log retention is not loaded yet; the purge waits for the next rollover.", SubStr(Probe.Lines[1], 25))
		AssertEqual("[WARNING] [Logger] script.log_level 'loud' is not a log level — using INFO.",
			SubStr(Probe.Lines[Probe.Lines.Length], 25))
		StrReplace(FileRead(LOGGER_LOG_PATH, "UTF-8"), "session opened", "", true, &Banners)
		AssertEqual(1, Banners, "one banner per session")
		FileDelete(ConfigurationFile)
		LoggerInit()
		AssertEqual("INFO", LOGGER_MIN_LEVEL, "no configuration, the default level")
	} finally {
		SetTimer(_LoggerFlush, 0)
		OnExit(_LoggerOnExitFlush, 0)
		_LogsDir := Saved[1], ConfigurationFile := Saved[2], _LOGGER_FLUSH_TIMER_STARTED := Saved[3]
		DirDelete(Root, true)
	}
}
Test("logger rules: initialization applies the stored level, purges and opens one session", () => _LogIso_Run(_LgRu_Init))





; ==========================
; ==========================
; ======= 4/ Privacy =======
; ==========================
; ==========================

; Runs Body with the policy as if it had never been admitted.
_LgRu_Unadmitted(Body) {
	global _SharedDir, _ConfigDir
	State := _LoggerPrivacyState()
	Saved := [State["config"], State["root"], _SharedDir, _ConfigDir, EnvGet("USERPROFILE")]
	try {
		State["config"] := 0, State["root"] := ""
		Body.Call(State, Saved[3])
	} finally {
		State["config"] := Saved[1], State["root"] := Saved[2]
		_SharedDir := Saved[3], _ConfigDir := Saved[4]
		EnvSet("USERPROFILE", Saved[5])
	}
}

_LgRu_Admission(State, Shared) {
	global _SharedDir, _ConfigDir
	_SharedDir := ""
	AssertEqual(0, _LoggerPrivacyConfig(), "nothing to admit before the shared folder is known")
	AssertEqual("Error: Logger privacy policy is not initialized.", _LgRu_Refusal(LoggerUserNamePlaceholder))
	_SharedDir := 5
	AssertEqual("TypeError: Logger privacy source is invalid.", _LgRu_Refusal(_LoggerPrivacyConfig))
	_SharedDir := Shared
	EnvSet("USERPROFILE", "")
	AssertEqual("Error: Logger privacy identity is unavailable.", _LgRu_Refusal(_LoggerPrivacyConfig))
	AssertEqual(0, State["config"], "a refused policy is not kept")
	EnvSet("USERPROFILE", "C:\Users\someone")
	_ConfigDir := "C:\cfg\"
	Config := _LoggerPrivacyConfig()
	AssertEqual("C:\Users\someone", Config["context"]["home"])
	AssertEqual(A_UserName, Config["context"]["user"])
	AssertEqual(1, Config["context"]["case_insensitive"])
	AssertEqual("C:\cfg\", Config["context"]["config_dir"])
	AssertEqual("<name>", LoggerUserNamePlaceholder())
	AssertEqual(Shared, State["root"])
	_ConfigDir := "D:\moved\"
	AssertEqual(Config, _LoggerPrivacyConfig(), "the policy is admitted once")
	AssertEqual("D:\moved\", Config["context"]["config_dir"], "and follows the live configuration folder")
	_ConfigDir := 5
	AssertEqual("", _LoggerPrivacyConfig()["context"]["config_dir"])
	_SharedDir := Shared . "\other"
	AssertEqual("Error: Logger privacy source changed after admission.", _LgRu_Refusal(_LoggerPrivacyConfig))
	_SharedDir := ""
	AssertEqual("Error: Logger privacy source disappeared after admission.", _LgRu_Refusal(_LoggerPrivacyConfig))
}
Test("logger privacy: one policy is admitted for the process and its source cannot change",
	() => _LgRu_Unadmitted(_LgRu_Admission))

_LgRu_Bootstrap(State, Shared) {
	global _SharedDir
	_SharedDir := ""
	Withheld := "Bootstrap detail withheld: log privacy policy is not initialized."
	End := "; terminating without registering any hook."
	Known := ["Another instance owns the single-owner mutex after 12 ms" . End,
		"Another instance owns the former single-owner mutex after 0 ms" . End,
		"Single-owner mutex acquisition failed (wait=0x0000010F, error=5)" . End,
		"Another copy runs (pid 12); asked it to quit so this launch restarts the application.",
		"The running copy (pid 12) refused the close request.", "The running copy (pid 12) could not receive the close request.",
		"The running copy was not identified (no_window).",
		"The running copy released the single-owner mutex; this launch takes over.",
		"The files of this build could not be installed (stage=copy, error=-2)" . End]
	for Message in Known {
		for Source in [_LgRu_SessionName(), "SecondLaunch", "Bundle"]
			AssertEqual(Message, _LoggerBootstrapMessage("INFO", Source, Message))
		AssertEqual(Withheld, _LoggerBootstrapMessage("WARNING", "ConfigTransition", Message))
		AssertEqual(Withheld, _LoggerBootstrapMessage("ERROR", "Bundle", Message . " C:\Users\x"))
		AssertEqual(Withheld, _LoggerBootstrapMessage("ERROR", "Bundle", "x" . Message))
		AssertEqual(Withheld, _LoggerBootstrapMessage("ERROR", "Bundle", Message . "`n"))
	}
	AssertEqual(Withheld, _LoggerBootstrapMessage("ERROR", "Bundle", "The running copy was not identified (C:\x)."))
	for Bad in [["DEBUG", "Bundle"], ["info", "Bundle"], ["INFO", "bundle"], ["INFO", "Other"]]
		AssertEqual("ValueError: Bootstrap metadata is outside its closed owner set.",
			_LgRu_Refusal(_LoggerBootstrapMessage.Bind(Bad[1], Bad[2], "x")))
	_SharedDir := Shared
	EnvSet("USERPROFILE", "C:\Users\someone")
	AssertEqual("moved to ~\x", _LoggerBootstrapMessage("INFO", "ConfigTransition", "moved to C:\Users\someone\x"),
		"an admitted policy redacts instead of withholding")
}
Test("logger privacy: a bootstrap line is one of the closed texts until the policy is admitted",
	() => _LgRu_Unadmitted(_LgRu_Bootstrap))

_LgRu_BootstrapFile() {
	global _DefaultLogsDir
	Saved := _DefaultLogsDir
	Root := _LgQs_Folder()
	try {
		_DefaultLogsDir := Root . "deep\logs\"
		Path := LoggerAppendBootstrapLine("INFO", "Bundle", "first")
		AssertEqual(Root . "deep\logs\bootstrap.log", Path)
		LoggerAppendBootstrapLine("ERROR", "SecondLaunch", "second")
		AssertTrue(RegExMatch(FileRead(Path, "UTF-8"), "^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d \[INFO\] \[Bundle\] first\r\n"
			. "\d{4}-\d\d-\d\d \d\d:\d\d:\d\d \[ERROR\] \[SecondLaunch\] second\r\n$"))
		Bytes := FileRead(Path, "RAW")
		AssertEqual("EFBBBF", Format("{:X}{:X}{:X}", NumGet(Bytes, 0, "UChar"), NumGet(Bytes, 1, "UChar"), NumGet(Bytes, 2, "UChar")), "the file says that it is UTF-8")
	} finally {
		_DefaultLogsDir := Saved
		DirDelete(Root, true)
	}
}
Test("logger privacy: bootstrap lines are appended to their own file", _LgRu_BootstrapFile)

_LgRu_Records() {
	Config := _LoggerPrivacyConfig()
	Mail := "a.b@example.com"
	Tagged := "2026-12-24 10:00:00:000 [INFO] [" . Mail . "] to "
	Seconds := "2026-12-24 10:00:00 [ERROR] [T] to "
	Banner := "===== 2026-12-24 10:00:00:000 — " . _LgRu_SessionName() . " session opened ====="
	Records := [Tagged . Mail, Seconds . Mail . "`n" . Mail, Banner, "to " . Mail, Tagged]
	Blob := ""
	for Record in Records
		Blob .= Record . "`r`n"
	AssertEqual(Tagged . "<email>`r`n" . Seconds . "<email>`n<email>`r`n" . Banner . "`r`nto <email>`r`n" . Tagged . "`r`n",
		_LoggerPrivacyBlob(Blob, Config, Records), "only the logger's own prefix escapes redaction")
	AssertEqual("to <email>", _LoggerPrivacyBlob("to " . Mail, Config))
	Unknown := "2026-12-24 10:00:00:000 [NOTICE] [" . Mail . "] x"
	AssertEqual("2026-12-24 10:00:00:000 [NOTICE] [<email>] x`r`n", _LoggerPrivacyBlob(Unknown . "`r`n", Config, [Unknown]))
	AssertEqual("TypeError: Logger source record is invalid.", _LgRu_Refusal(() => _LoggerPrivacyBlob("5`r`n", Config, [5])))
	AssertEqual("Error: Logger batch differs from its source-owned entries.",
		_LgRu_Refusal(() => _LoggerPrivacyBlob("A`r`n", Config, ["a"])))
	AssertEqual("<name>", LoggerMaskUserName("My pack"))
	AssertEqual("TypeError: The user-chosen name to mask must be a string.", _LgRu_Refusal(() => LoggerMaskUserName(5)))
}
Test("logger privacy: a line's body is redacted and its own prefix kept", _LgRu_Records)
