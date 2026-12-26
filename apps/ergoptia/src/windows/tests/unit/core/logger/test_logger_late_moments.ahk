; tests/unit/core/logger/test_logger_late_moments.ahk

; ==============================================================================
; MODULE: Logger Late Moments
; DESCRIPTION:
; What the logger keeps when two of its own rules meet (logger_late_moments_body.ahk),
; how a script without the typing statistics ends (logger_alone_body.ahk), and the
; daily names the retention sweep must read to their end.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\report_child.ahk

_LogLate_Moments() {
	AssertChildReport([
		"level without a settings file", "INFO",
		"repair during a repair", "0 repairs 1 debts 1",
		"writes put off twice", "owed 1 deferred 1",
		"leave with writes put off", "owed 0 deferred 0 statistics stopped sync path(p)",
		"accented line one byte too long", "0",
		"accented line just short enough", "1",
		"line after one byte", "1",
		"longest of two equal works", "first",
		"a line repeated after midnight", "[INFO] [t] a, [INFO] [t] b",
		"the oldest once an older one is closed", "7000",
		"the oldest is one millisecond old", "7000",
		"a repeat that ends while a line is held", '[INFO] [t] a, [INFO] [t] b, [INFO] [logger] again 1 identical line suppressed, [INFO] [t] again "a" repeated 1 more time'
	], TestReportOfChild("fixtures\core\events\logger_late_moments_body.ahk"))
}
Test("logger late moments: a second rule never undoes the first (logger-late-moments)", _LogLate_Moments)

_LogLate_Alone() {
	AssertChildReport(["leave without the statistics", "0"], TestReportOfChild("fixtures\core\events\logger_alone_body.ahk"))
}
Test("logger late moments: a script without the typing statistics ends its log (logger-late-moments)", _LogLate_Alone)

_LogLate_NamesReadToTheirEnd() {
	Folder := A_Temp . "\logger_names_" . ProcessExist() . "_" . A_TickCount . "\"
	DirCreate(Folder)
	try {
		for Prefix in [AppDirsLogUnifiedPrefix(), AppDirsRetiredLogPrefixes()[2]] {
			FileAppend("x", Folder . Prefix . "2020-01-01.log.log", "UTF-8-RAW")
			FileAppend("x", Folder . Prefix . "2020-01-01.log", "UTF-8-RAW")
		}
		_LoggerPurgeOldLogs(Folder, 3)
		for Prefix in [AppDirsLogUnifiedPrefix(), AppDirsRetiredLogPrefixes()[2]] {
			AssertTrue(FileExist(Folder . Prefix . "2020-01-01.log.log") != "", Prefix . " a longer name is another file")
			AssertEqual("", FileExist(Folder . Prefix . "2020-01-01.log"), Prefix . " the exact name is swept")
		}
	} finally
		DirDelete(Folder, true)
}
Test("logger late moments: the sweep keeps a file whose name goes on after a daily one (logger-late-moments)", _LogLate_NamesReadToTheirEnd)
