; tests/unit/core/logger/test_logger_lines_steps.ahk

; ==============================================================================
; MODULE: Logger Lines
; DESCRIPTION:
; The start of the logger, its levels, its repeated lines and its counts, over
; stand-ins of the files and of the clock (logger_lines_body.ahk). A line is the
; answer, what waits and what was counted, then what was heard and written.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class LoggerLineStepPiece {
	static Started := " started 1 wait [] [] last none"
	static Folder := " folder(L:\logs\) make(L:\logs\)"
	static Known := " known(c.toml,known) served(c.toml) get(script.log_level,INFO)"
	static Timer := " timer(_LoggerFlush,500) on exit _LoggerOnExitFlush prepare(C:\Users\me,V:\conf,1) open(L:\logs\all_2026-01-02.log,a-w,UTF-8-RAW) write(^"
	static Opened := "~¦===== 2026-01-02 10:00:01:000 -- FORMER session opened =====¦,0) close(L:\logs\all_2026-01-02.log)"
	static Main := " prepare(C:\Users\me,V:\conf,1) open(L:\all_2026-01-02.log,a-w,UTF-8-RAW) write(^"
	static Errors := " sync(L:\all_2026-01-02.log) close(L:\all_2026-01-02.log) prepare(C:\Users\me,V:\conf,1) open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^"
	static Closed := " sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log)"
	static Settled := " wait [] [] last none"
	static First := "2026-01-02 10:00:01:000 "
	static Withheld := "Bootstrap detail withheld: log privacy policy is not initialized."
	; The former name of the product, still in the session line.
	static Former := StrReplace(SecondLaunchEntryScripts()[2], ".ahk")
}

; The start, the level and the folder.
_LoggerLineStep_Starts() {
	P := LoggerLineStepPiece
	return ["start", " level WARNING 0011 repeats 1" . P.Started . " |" . P.Folder . " purge(L:\logs\,7)" . P.Known . P.Timer . P.Opened,
		"start without folder1", " level WARNING 0011 repeats 1" . P.Started . " | make(L:\logs\) purge(L:\logs\,7)" . P.Known . P.Timer . P.Opened,
		"start without make1", " level WARNING 0011 repeats 1" . P.Started . " | purge(L:\logs\,7)" . P.Known . P.Timer . P.Opened,
		"start without known1", " level INFO 0111 repeats 1" . P.Started . " | exists(c.toml)" . P.Timer . P.Opened,
		"start without served1", 'raised PropertyError This value of type "Integer" has no property named "Cache". |',
		"start without prepare1", " level WARNING 0011 repeats 1" . P.Started . " | open(L:\logs\all_2026-01-02.log,a-w,UTF-8-RAW) write(^" . P.Opened,
		"start without open1", " level WARNING 0011 repeats 1 started 1 wait [¦===== " . P.First . "— " . P.Former . " session opened =====] [] last open |",
		"start without write1", " level WARNING 0011 repeats 1 started 1 wait [¦===== " . P.First . "— " . P.Former . " session opened =====] [] last write | cut L:\logs\all_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\logs\all_2026-01-02.log) close(L:\logs\all_2026-01-02.log)",
		"start without close1", " level WARNING 0011 repeats 1" . P.Started . " |",
		"start without folder1 raising", "raised Error no folder1 |",
		"start without make1 raising", " level WARNING 0011 repeats 1" . P.Started . " | purge(L:\logs\,7)" . P.Known . P.Timer . P.Opened,
		"start without known1 raising", "raised Error no known1 |",
		"start without served1 raising", "raised Error no served1 |",
		"start without prepare1 raising", " level WARNING 0011 repeats 1 started 1 wait [¦===== " . P.First . "— " . P.Former . " session opened =====] [] last redaction |",
		"start without open1 raising", " level WARNING 0011 repeats 1 started 1 wait [¦===== " . P.First . "— " . P.Former . " session opened =====] [] last open |",
		"start without write1 raising", " level WARNING 0011 repeats 1 started 1 wait [¦===== " . P.First . "— " . P.Former . " session opened =====] [] last write | cut L:\logs\all_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\logs\all_2026-01-02.log) close(L:\logs\all_2026-01-02.log)",
		"start without close1 raising", " level WARNING 0011 repeats 1 started 1 wait [¦===== " . P.First . "— " . P.Former . " session opened =====] [] last flush | cut L:\logs\all_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\logs\all_2026-01-02.log) close(L:\logs\all_2026-01-02.log)",
		"start twice", " level WARNING 0011 repeats 1 started 1 level WARNING 0011 repeats 1" . P.Started . " |" . P.Folder . " purge(L:\logs\,7)" . P.Known . P.Timer . P.Opened . P.Folder . " purge(L:\logs\,7)" . P.Known,
		"start without the days", " level WARNING 0011 repeats 1" . P.Started . " dropped=2 |" . P.Folder . P.Known . P.Timer . P.Opened,
		"start with one day", " level WARNING 0011 repeats 1" . P.Started . " |" . P.Folder . " purge(L:\logs\,1)" . P.Known . P.Timer . P.Opened,
		"start at a level a list", " level INFO 0111 repeats 1" . P.Started . " warn=1 |" . P.Folder . " purge(L:\logs\,7)" . P.Known . " warned" . P.Timer . P.First . "[WARNING] [Logger] ~script.log_level 'Array' is not a log level -- using INFO.¦" . P.Opened . " prepare(C:\Users\me,V:\conf,1) open(L:\logs\err_2026-01-02.log,a-w,UTF-8-RAW) write(^" . P.First . "[WARNING] [Logger] ~script.log_level 'Array' is not a log level -- using INFO.¦,0) close(L:\logs\err_2026-01-02.log)",
		"start at a level a number", " level INFO 0111 repeats 1" . P.Started . " warn=1 |" . P.Folder . " purge(L:\logs\,7)" . P.Known . " warned" . P.Timer . P.First . "[WARNING] [Logger] ~script.log_level '5' is not a log level -- using INFO.¦" . P.Opened . " prepare(C:\Users\me,V:\conf,1) open(L:\logs\err_2026-01-02.log,a-w,UTF-8-RAW) write(^" . P.First . "[WARNING] [Logger] ~script.log_level '5' is not a log level -- using INFO.¦,0) close(L:\logs\err_2026-01-02.log)",
		"start at a level lowercase", " level DEBUG 1111 repeats 1" . P.Started . " |" . P.Folder . " purge(L:\logs\,7)" . P.Known . P.Timer . P.Opened,
		"start at a level unknown", " level INFO 0111 repeats 1" . P.Started . " warn=1 |" . P.Folder . " purge(L:\logs\,7)" . P.Known . " warned" . P.Timer . P.First . "[WARNING] [Logger] ~script.log_level 'loud' is not a log level -- using INFO.¦" . P.Opened . " prepare(C:\Users\me,V:\conf,1) open(L:\logs\err_2026-01-02.log,a-w,UTF-8-RAW) write(^" . P.First . "[WARNING] [Logger] ~script.log_level 'loud' is not a log level -- using INFO.¦,0) close(L:\logs\err_2026-01-02.log)",
		"start without a level", " level INFO 0111 repeats 1" . P.Started . " |" . P.Folder . " purge(L:\logs\,7)" . P.Known . P.Timer . P.Opened,
		"start after early lines", " level WARNING 0011 repeats 1" . P.Started . " warn=1 dropped=3 | warned" . P.Folder . " purge(L:\logs\,7)" . P.Known . P.Timer . P.First . "[WARNING] [a] ~3¦~bare¦~[LOUD] [a] 4¦" . P.Opened . " prepare(C:\Users\me,V:\conf,1) open(L:\logs\err_2026-01-02.log,a-w,UTF-8-RAW) write(^" . P.First . "[WARNING] [a] ~3¦,0) close(L:\logs\err_2026-01-02.log)",
		"start after early lines, all kept", " level DEBUG 1111 repeats 1" . P.Started . " debug=1 info=1 warn=1 | warned" . P.Folder . " purge(L:\logs\,7)" . P.Known . P.Timer . P.First . "[DEBUG] [a] ~1¦" . P.First . "[INFO] [a] ~2¦" . P.First . "[WARNING] [a] ~3¦~bare¦~[LOUD] [a] 4¦" . P.Opened . " prepare(C:\Users\me,V:\conf,1) open(L:\logs\err_2026-01-02.log,a-w,UTF-8-RAW) write(^" . P.First . "[WARNING] [a] ~3¦,0) close(L:\logs\err_2026-01-02.log)",
		"start without the privacy rules", "raised Error Logger privacy policy is not initialized. |",
		"days", "3" . P.Settled . " | timing(logger.retention_days)",
		"days that are none", "raised ValueError [logger] retention_days must be at least 1 day, got 0. | timing(logger.retention_days)",
		"one day", "1" . P.Settled . " | timing(logger.retention_days)",
		"level DEBUG", "{level=DEBUG,refused=0} 1 INFO" . P.Settled . " |",
		"level trace", "{level=TRACE,refused=0} 1 INFO" . P.Settled . " |",
		"level INFO", "{level=INFO,refused=0} 0 DEBUG" . P.Settled . " |",
		"level WARNING", "{level=WARNING,refused=0} 0 DEBUG" . P.Settled . " |",
		"level loud", "{level=INFO,refused=1} 0 DEBUG" . P.Settled . " |",
		"folder", "L:\logs\ L:\logs\all_2026-01-02.log L:\logs\err_2026-01-02.log" . P.Settled . " |",
		"folder of nothing", "C:\base\app\logs\ C:\base\app\logs\all_2026-01-02.log C:\base\app\logs\err_2026-01-02.log" . P.Settled . " | env(BASE) env(BASE) env(BASE)",
		"folder of a number", "C:\base\app\logs\ C:\base\app\logs\all_2026-01-02.log C:\base\app\logs\err_2026-01-02.log" . P.Settled . " | env(BASE) env(BASE) env(BASE)",
		"folder without a base", "raised Error %BASE% is empty: the default logs folder cannot be resolved. | env(BASE)",
		"level of nobody", " level LOUD 0111 repeats 0 started 0 wait [" . P.First . "[INFO] [tag] x] [] last none info=1 | heard(" . P.First . "[INFO] [tag] x)"]
}

; One line of each kind at each level.
_LoggerLineStep_Levels() {
	P := LoggerLineStepPiece
	return ["debug from DEBUG", "110 wait [" . P.First . "[DEBUG] [tag] a text] [] last none debug=1 | heard(" . P.First . "[DEBUG] [tag] a text)",
		"done from DEBUG", "110 wait [" . P.First . "[DONE] [tag] a text] [] last none debug=1 | heard(" . P.First . "[DONE] [tag] a text)",
		"error from DEBUG", "110" . P.Settled . " error=1 | heard(" . P.First . "[ERROR] [tag] a text) erred(" . P.First . "[ERROR] [tag] a text) dialog(tag,a {1},a text,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [tag] ~a text¦,0)" . P.Errors . P.First . "[ERROR] [tag] ~a text¦,0)" . P.Closed,
		"evidence from DEBUG", "110 wait [" . P.First . "[INFO] [tag] a text] [] last none info=1 | heard(" . P.First . "[INFO] [tag] a text)",
		"info from DEBUG", "110 wait [" . P.First . "[INFO] [tag] a text] [] last none info=1 | heard(" . P.First . "[INFO] [tag] a text)",
		"start from DEBUG", "110 wait [" . P.First . "[START] [tag] a text] [] last none info=1 | heard(" . P.First . "[START] [tag] a text)",
		"success from DEBUG", "110 wait [" . P.First . "[SUCCESS] [tag] a text] [] last none info=1 | heard(" . P.First . "[SUCCESS] [tag] a text)",
		"trace from DEBUG", "110 wait [" . P.First . "[TRACE] [tag] a text] [] last none debug=1 | heard(" . P.First . "[TRACE] [tag] a text)",
		"warn from DEBUG", "110 wait [" . P.First . "[WARNING] [tag] a text] [" . P.First . "[WARNING] [tag] a text] last none warn=1 | heard(" . P.First . "[WARNING] [tag] a text) warned",
		"debug from INFO", "000" . P.Settled . " dropped=1 |",
		"done from INFO", "000" . P.Settled . " dropped=1 |",
		"error from INFO", "100" . P.Settled . " error=1 | heard(" . P.First . "[ERROR] [tag] a text) erred(" . P.First . "[ERROR] [tag] a text) dialog(tag,a {1},a text,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [tag] ~a text¦,0)" . P.Errors . P.First . "[ERROR] [tag] ~a text¦,0)" . P.Closed,
		"evidence from INFO", "100 wait [" . P.First . "[INFO] [tag] a text] [] last none info=1 | heard(" . P.First . "[INFO] [tag] a text)",
		"info from INFO", "100 wait [" . P.First . "[INFO] [tag] a text] [] last none info=1 | heard(" . P.First . "[INFO] [tag] a text)",
		"start from INFO", "100 wait [" . P.First . "[START] [tag] a text] [] last none info=1 | heard(" . P.First . "[START] [tag] a text)",
		"success from INFO", "100 wait [" . P.First . "[SUCCESS] [tag] a text] [] last none info=1 | heard(" . P.First . "[SUCCESS] [tag] a text)",
		"trace from INFO", "000" . P.Settled . " dropped=1 |",
		"warn from INFO", "100 wait [" . P.First . "[WARNING] [tag] a text] [" . P.First . "[WARNING] [tag] a text] last none warn=1 | heard(" . P.First . "[WARNING] [tag] a text) warned",
		"debug from WARNING", "000" . P.Settled . " dropped=1 |",
		"done from WARNING", "000" . P.Settled . " dropped=1 |",
		"error from WARNING", "100" . P.Settled . " error=1 | heard(" . P.First . "[ERROR] [tag] a text) erred(" . P.First . "[ERROR] [tag] a text) dialog(tag,a {1},a text,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [tag] ~a text¦,0)" . P.Errors . P.First . "[ERROR] [tag] ~a text¦,0)" . P.Closed,
		"evidence from WARNING", "000" . P.Settled . " dropped=1 |",
		"info from WARNING", "000" . P.Settled . " dropped=1 |",
		"start from WARNING", "000" . P.Settled . " dropped=1 |",
		"success from WARNING", "000" . P.Settled . " dropped=1 |",
		"trace from WARNING", "000" . P.Settled . " dropped=1 |",
		"warn from WARNING", "100 wait [" . P.First . "[WARNING] [tag] a text] [" . P.First . "[WARNING] [tag] a text] last none warn=1 | heard(" . P.First . "[WARNING] [tag] a text) warned",
		"debug from ERROR", "000" . P.Settled . " dropped=1 |",
		"done from ERROR", "000" . P.Settled . " dropped=1 |",
		"error from ERROR", "100" . P.Settled . " error=1 | heard(" . P.First . "[ERROR] [tag] a text) erred(" . P.First . "[ERROR] [tag] a text) dialog(tag,a {1},a text,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [tag] ~a text¦,0)" . P.Errors . P.First . "[ERROR] [tag] ~a text¦,0)" . P.Closed,
		"evidence from ERROR", "000" . P.Settled . " dropped=1 |",
		"info from ERROR", "000" . P.Settled . " dropped=1 |",
		"start from ERROR", "000" . P.Settled . " dropped=1 |",
		"success from ERROR", "000" . P.Settled . " dropped=1 |",
		"trace from ERROR", "000" . P.Settled . " dropped=1 |",
		"warn from ERROR", "000" . P.Settled . " dropped=1 |",
		"a line of an unknown level", P.Settled . " |",
		"a broken format", "100 wait [" . P.First . "[INFO] [tag] a {1}  [!! log format failed: Parameter #2 of Format requires a String, but received an Array. — 2 arg(s) not substituted]] [] last none info=1 | heard(" . P.First . "[INFO] [tag] a {1}  [!! log format failed: Parameter #2 of Format requires a String, but received an Array. -- 2 arg(s) not substituted])",
		"a line that is a number", "100 wait [" . P.First . "[INFO] [tag] 5] [] last none info=1 | heard(" . P.First . "[INFO] [tag] 5)",
		"a sink that raises", " wait [" . P.First . "[INFO] [a] b] [] last none info=1 |",
		"a line stamped", " wait [2026-01-02 11:11:11 [INFO] [a] b] [] last none info=1 |"]
}

; The same line again at once.
_LoggerLineStep_Said() {
	P := LoggerLineStepPiece
	return ["error said aa", P.Settled . " error=1 suppressed=1 | heard 000 [ERROR] [t] a erred(" . P.First . "[ERROR] [t] a) dialog(t,a,a,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [t] ~a¦,0)" . P.Errors . P.First . "[ERROR] [t] ~a¦,0)" . P.Closed,
		"evidence said aa", " wait [" . P.First . "[INFO] [t] a¦" . P.First . "[INFO] [t] a] [] last none info=2 | heard 000 [INFO] [t] a heard 000 [INFO] [t] a",
		"info said aa", " wait [" . P.First . "[INFO] [t] a] [] last none info=1 suppressed=1 | heard 000 [INFO] [t] a",
		"warn said aa", " wait [" . P.First . "[WARNING] [t] a] [" . P.First . "[WARNING] [t] a] last none warn=1 suppressed=1 | heard 000 [WARNING] [t] a warned",
		"error said aaab", P.Settled . " error=3 suppressed=2 | heard 000 [ERROR] [t] a erred(" . P.First . "[ERROR] [t] a) dialog(t,a,a,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [t] ~a¦,0)" . P.Errors . P.First . "[ERROR] [t] ~a¦,0)" . P.Closed . " heard 000 [ERROR] [logger] ↑ 2 identical lines suppressed" . P.Main . P.First . "[ERROR] [logger] ~(again) 2 identical lines suppressed¦,0)" . P.Errors . P.First . "[ERROR] [logger] ~(again) 2 identical lines suppressed¦,0)" . P.Closed . " heard 000 [ERROR] [t] b erred(" . P.First . "[ERROR] [t] b) dialog(t,b,b,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [t] ~b¦,0)" . P.Errors . P.First . "[ERROR] [t] ~b¦,0)" . P.Closed,
		"evidence said aaab", " wait [" . P.First . "[INFO] [t] a¦" . P.First . "[INFO] [t] a¦" . P.First . "[INFO] [t] a¦" . P.First . "[INFO] [t] b] [] last none info=4 | heard 000 [INFO] [t] a heard 000 [INFO] [t] a heard 000 [INFO] [t] a heard 000 [INFO] [t] b",
		"info said aaab", " wait [" . P.First . "[INFO] [t] a¦" . P.First . "[INFO] [logger] (again) 2 identical lines suppressed¦" . P.First . "[INFO] [t] b] [] last none info=3 suppressed=2 | heard 000 [INFO] [t] a heard 000 [INFO] [logger] ↑ 2 identical lines suppressed heard 000 [INFO] [t] b",
		"warn said aaab", " wait [" . P.First . "[WARNING] [t] a¦" . P.First . "[WARNING] [logger] (again) 2 identical lines suppressed¦" . P.First . "[WARNING] [t] b] [" . P.First . "[WARNING] [t] a¦" . P.First . "[WARNING] [logger] (again) 2 identical lines suppressed¦" . P.First . "[WARNING] [t] b] last none warn=3 suppressed=2 | heard 000 [WARNING] [t] a warned heard 000 [WARNING] [logger] ↑ 2 identical lines suppressed heard 000 [WARNING] [t] b warned",
		"error said aba", P.Settled . " error=3 | heard 000 [ERROR] [t] a erred(" . P.First . "[ERROR] [t] a) dialog(t,a,a,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [t] ~a¦,0)" . P.Errors . P.First . "[ERROR] [t] ~a¦,0)" . P.Closed . " heard 000 [ERROR] [t] b erred(" . P.First . "[ERROR] [t] b) dialog(t,b,b,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [t] ~b¦,0)" . P.Errors . P.First . "[ERROR] [t] ~b¦,0)" . P.Closed . " heard 000 [ERROR] [t] a erred(" . P.First . "[ERROR] [t] a) dialog(t,a,a,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [t] ~a¦,0)" . P.Errors . P.First . "[ERROR] [t] ~a¦,0)" . P.Closed,
		"evidence said aba", " wait [" . P.First . "[INFO] [t] a¦" . P.First . "[INFO] [t] b¦" . P.First . "[INFO] [t] a] [] last none info=3 | heard 000 [INFO] [t] a heard 000 [INFO] [t] b heard 000 [INFO] [t] a",
		"info said aba", " wait [" . P.First . "[INFO] [t] a¦" . P.First . "[INFO] [t] b¦" . P.First . "[INFO] [t] a] [] last none info=3 | heard 000 [INFO] [t] a heard 000 [INFO] [t] b heard 000 [INFO] [t] a",
		"warn said aba", " wait [" . P.First . "[WARNING] [t] a¦" . P.First . "[WARNING] [t] b¦" . P.First . "[WARNING] [t] a] [" . P.First . "[WARNING] [t] a¦" . P.First . "[WARNING] [t] b¦" . P.First . "[WARNING] [t] a] last none warn=3 | heard 000 [WARNING] [t] a warned heard 000 [WARNING] [t] b warned heard 000 [WARNING] [t] a warned",
		"error said a9999aa9999a", P.Settled . " error=3 suppressed=2 | heard 000 [ERROR] [t] a erred(" . P.First . "[ERROR] [t] a) dialog(t,a,a,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [t] ~a¦,0)" . P.Errors . P.First . "[ERROR] [t] ~a¦,0)" . P.Closed . " heard 200 [ERROR] [logger] ↑ 2 identical lines suppressed" . P.Main . "2026-01-02 10:00:08:200 [ERROR] [logger] ~(again) 2 identical lines suppressed¦,0)" . P.Errors . "2026-01-02 10:00:08:200 [ERROR] [logger] ~(again) 2 identical lines suppressed¦,0)" . P.Closed . " heard 200 [ERROR] [t] a erred(2026-01-02 10:00:08:200 [ERROR] [t] a) dialog(t,a,a,2026-01-02 10:00:08:200)" . P.Main . "2026-01-02 10:00:08:200 [ERROR] [t] ~a¦,0)" . P.Errors . "2026-01-02 10:00:08:200 [ERROR] [t] ~a¦,0)" . P.Closed,
		"evidence said a9999aa9999a", " wait [" . P.First . "[INFO] [t] a¦2026-01-02 10:00:04:600 [INFO] [t] a¦2026-01-02 10:00:04:600 [INFO] [t] a¦2026-01-02 10:00:08:200 [INFO] [t] a] [] last none info=4 | heard 000 [INFO] [t] a heard 600 [INFO] [t] a heard 600 [INFO] [t] a heard 200 [INFO] [t] a",
		"info said a9999aa9999a", " wait [" . P.First . "[INFO] [t] a¦2026-01-02 10:00:08:200 [INFO] [logger] (again) 2 identical lines suppressed¦2026-01-02 10:00:08:200 [INFO] [t] a] [] last none info=3 suppressed=2 | heard 000 [INFO] [t] a heard 200 [INFO] [logger] ↑ 2 identical lines suppressed heard 200 [INFO] [t] a",
		"warn said a9999aa9999a", " wait [" . P.First . "[WARNING] [t] a¦2026-01-02 10:00:08:200 [WARNING] [logger] (again) 2 identical lines suppressed¦2026-01-02 10:00:08:200 [WARNING] [t] a] [" . P.First . "[WARNING] [t] a¦2026-01-02 10:00:08:200 [WARNING] [logger] (again) 2 identical lines suppressed¦2026-01-02 10:00:08:200 [WARNING] [t] a] last none warn=3 suppressed=2 | heard 000 [WARNING] [t] a warned heard 200 [WARNING] [logger] ↑ 2 identical lines suppressed heard 200 [WARNING] [t] a warned",
		"error said aA", P.Settled . " error=2 | heard 000 [ERROR] [t] a erred(" . P.First . "[ERROR] [t] a) dialog(t,a,a,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [t] ~a¦,0)" . P.Errors . P.First . "[ERROR] [t] ~a¦,0)" . P.Closed . " heard 000 [ERROR] [t] A erred(" . P.First . "[ERROR] [t] A) dialog(t,A,A,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [t] ~A¦,0)" . P.Errors . P.First . "[ERROR] [t] ~A¦,0)" . P.Closed,
		"evidence said aA", " wait [" . P.First . "[INFO] [t] a¦" . P.First . "[INFO] [t] A] [] last none info=2 | heard 000 [INFO] [t] a heard 000 [INFO] [t] A",
		"info said aA", " wait [" . P.First . "[INFO] [t] a¦" . P.First . "[INFO] [t] A] [] last none info=2 | heard 000 [INFO] [t] a heard 000 [INFO] [t] A",
		"warn said aA", " wait [" . P.First . "[WARNING] [t] a¦" . P.First . "[WARNING] [t] A] [" . P.First . "[WARNING] [t] a¦" . P.First . "[WARNING] [t] A] last none warn=2 | heard 000 [WARNING] [t] a warned heard 000 [WARNING] [t] A warned"]
}

; The same line again later.
_LoggerLineStep_Repeats() {
	P := LoggerLineStepPiece
	return ["repeats, one template", " wait [" . P.First . '[INFO] [t] of x¦2026-01-02 10:00:19:000 [INFO] [t] (again) "of {1}" repeated 2 more times between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:13:000 (last: of z).] [] last none info=2 collapsed=2 | heard 10:00:01:000 [INFO] [t] of x heard 10:00:19:000 [INFO] [t] ↑ "of {1}" repeated 2 more times between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:13:000 (last: of z).',
		"repeats, one template once more", " wait [" . P.First . '[INFO] [t] of x¦2026-01-02 10:00:13:000 [INFO] [t] (again) "of {1}" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000 (last: of y).] [] last none info=2 collapsed=1 | heard 10:00:01:000 [INFO] [t] of x heard 10:00:13:000 [INFO] [t] ↑ "of {1}" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000 (last: of y).',
		"repeats, the same text", " wait [" . P.First . '[INFO] [t] a¦2026-01-02 10:00:07:000 [INFO] [t] (again) "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.] [] last none info=2 collapsed=1 | heard 10:00:01:000 [INFO] [t] a heard 10:00:07:000 [INFO] [t] ↑ "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.',
		"repeats, warnings by their text", " wait [" . P.First . '[WARNING] [t] of x¦2026-01-02 10:00:07:000 [WARNING] [t] of y¦2026-01-02 10:00:19:000 [WARNING] [t] (again) "of x" repeated 1 more time between 2026-01-02 10:00:13:000 and 2026-01-02 10:00:13:000.] [' . P.First . '[WARNING] [t] of x¦2026-01-02 10:00:07:000 [WARNING] [t] of y¦2026-01-02 10:00:19:000 [WARNING] [t] (again) "of x" repeated 1 more time between 2026-01-02 10:00:13:000 and 2026-01-02 10:00:13:000.] last none warn=3 collapsed=1 | heard 10:00:01:000 [WARNING] [t] of x warned heard 10:00:07:000 [WARNING] [t] of y warned heard 10:00:19:000 [WARNING] [t] ↑ "of x" repeated 1 more time between 2026-01-02 10:00:13:000 and 2026-01-02 10:00:13:000.',
		"repeats, errors", P.Settled . " error=2 collapsed=1 | heard 10:00:01:000 [ERROR] [t] of x erred(" . P.First . "[ERROR] [t] of x) dialog(t,of {1},of x,2026-01-02 10:00:01:000)" . P.Main . P.First . "[ERROR] [t] ~of x¦,0)" . P.Errors . P.First . "[ERROR] [t] ~of x¦,0)" . P.Closed . ' heard 10:00:13:000 [ERROR] [t] ↑ "of x" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.' . P.Main . '2026-01-02 10:00:13:000 [ERROR] [t] ~(again) "of x" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.¦,0)' . P.Errors . '2026-01-02 10:00:13:000 [ERROR] [t] ~(again) "of x" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.¦,0)' . P.Closed,
		"repeats, evidence", " wait [" . P.First . "[INFO] [t] of x¦2026-01-02 10:00:07:000 [INFO] [t] of y] [] last none info=2 | heard 10:00:01:000 [INFO] [t] of x heard 10:00:07:000 [INFO] [t] of y",
		"repeats, three texts", " wait [" . P.First . '[INFO] [t] a¦2026-01-02 10:00:07:000 [INFO] [t] b¦2026-01-02 10:00:13:000 [INFO] [t] c¦2026-01-02 10:00:19:000 [INFO] [t] (again) "a" repeated 1 more time between 2026-01-02 10:00:19:000 and 2026-01-02 10:00:19:000.¦2026-01-02 10:00:19:000 [INFO] [t] (again) "b" repeated 1 more time between 2026-01-02 10:00:19:000 and 2026-01-02 10:00:19:000.¦2026-01-02 10:00:19:000 [INFO] [t] (again) "c" repeated 1 more time between 2026-01-02 10:00:19:000 and 2026-01-02 10:00:19:000.] [] last none info=6 collapsed=3 | heard 10:00:01:000 [INFO] [t] a heard 10:00:07:000 [INFO] [t] b heard 10:00:13:000 [INFO] [t] c heard 10:00:19:000 [INFO] [t] ↑ "a" repeated 1 more time between 2026-01-02 10:00:19:000 and 2026-01-02 10:00:19:000. heard 10:00:19:000 [INFO] [t] ↑ "b" repeated 1 more time between 2026-01-02 10:00:19:000 and 2026-01-02 10:00:19:000. heard 10:00:19:000 [INFO] [t] ↑ "c" repeated 1 more time between 2026-01-02 10:00:19:000 and 2026-01-02 10:00:19:000.',
		"repeats, the window over", " wait [" . P.First . '[INFO] [t] a¦2026-01-02 10:10:01:000 [INFO] [t] (again) "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.¦2026-01-02 10:10:01:000 [INFO] [t] b] [] last none info=3 collapsed=1 | heard 10:00:01:000 [INFO] [t] a heard 10:10:01:000 [INFO] [t] ↑ "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000. heard 10:10:01:000 [INFO] [t] b',
		"repeats, the window not over", " wait [" . P.First . "[INFO] [t] a¦2026-01-02 10:10:00:999 [INFO] [t] b] [] last none info=2 collapsed=1 | heard 10:00:01:000 [INFO] [t] a heard 10:10:00:999 [INFO] [t] b",
		"repeats, the window over at a flush", " wait [" . P.First . '[INFO] [t] a¦2026-01-02 10:10:01:000 [INFO] [t] (again) "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.] [] last none info=2 collapsed=1 | heard 10:00:01:000 [INFO] [t] a heard 10:10:01:000 [INFO] [t] ↑ "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.',
		"repeats, a flush with nothing kept", P.Settled . " |",
		"repeats, the older of two", " wait [" . P.First . '[INFO] [t] a¦2026-01-02 10:00:07:000 [INFO] [t] b¦2026-01-02 10:10:01:000 [INFO] [t] (again) "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.¦2026-01-02 10:10:01:000 [INFO] [t] c¦2026-01-02 10:10:07:000 [INFO] [t] (again) "b" repeated 1 more time between 2026-01-02 10:00:13:000 and 2026-01-02 10:00:13:000.¦2026-01-02 10:10:07:000 [INFO] [t] d] [] last none info=6 collapsed=2 | heard 10:00:01:000 [INFO] [t] a heard 10:00:07:000 [INFO] [t] b heard 10:10:01:000 [INFO] [t] ↑ "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000. heard 10:10:01:000 [INFO] [t] c heard 10:10:07:000 [INFO] [t] ↑ "b" repeated 1 more time between 2026-01-02 10:00:13:000 and 2026-01-02 10:00:13:000. heard 10:10:07:000 [INFO] [t] d',
		"repeats, midnight", " wait [" . P.First . '[INFO] [t] a¦2026-01-03 10:00:07:000 [INFO] [t] (again) "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.¦2026-01-03 10:00:07:000 [INFO] [t] b] [] last none info=3 collapsed=1 | heard 10:00:01:000 [INFO] [t] a heard 10:00:07:000 [INFO] [t] ↑ "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000. heard 10:00:07:000 [INFO] [t] b',
		"repeats, midnight without a repeat", " wait [" . P.First . "[INFO] [t] a¦2026-01-03 10:00:01:000 [INFO] [logger] (again) 1 identical line suppressed¦2026-01-03 10:00:01:000 [INFO] [t] b] [] last none info=3 suppressed=1 | heard 10:00:01:000 [INFO] [t] a heard 10:00:01:000 [INFO] [logger] ↑ 1 identical line suppressed heard 10:00:01:000 [INFO] [t] b",
		"repeats, the clock turned", " wait [2026-01-02 10:02:47:295 [INFO] [t] a¦2026-01-02 10:09:59:998 [INFO] [logger] (again) 1 identical line suppressed¦2026-01-02 10:09:59:998 [INFO] [t] b¦2026-01-02 10:09:59:999 [INFO] [t] c] [] last none info=4 suppressed=1 | heard 10:02:47:295 [INFO] [t] a heard 10:09:59:998 [INFO] [logger] ↑ 1 identical line suppressed heard 10:09:59:998 [INFO] [t] b heard 10:09:59:999 [INFO] [t] c",
		"repeats, held and repeated", " wait [" . P.First . '[INFO] [t] a¦2026-01-02 10:00:07:000 [INFO] [logger] (again) 1 identical line suppressed¦2026-01-02 10:00:07:000 [INFO] [t] b¦2026-01-02 10:00:07:000 [INFO] [logger] (again) 1 identical line suppressed¦2026-01-02 10:00:07:000 [INFO] [t] (again) "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.] [] last none info=5 suppressed=2 collapsed=1 | heard 10:00:01:000 [INFO] [t] a heard 10:00:07:000 [INFO] [logger] ↑ 1 identical line suppressed heard 10:00:07:000 [INFO] [t] b heard 10:00:07:000 [INFO] [logger] ↑ 1 identical line suppressed heard 10:00:07:000 [INFO] [t] ↑ "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.',
		"repeats, another tag", " wait [" . P.First . "[INFO] [t] a¦" . P.First . "[INFO] [u] a¦" . P.First . '[INFO] [t] (again) "a" repeated 1 more time between ' . P.First . 'and 2026-01-02 10:00:01:000.] [] last none info=3 collapsed=1 | heard 10:00:01:000 [INFO] [t] a heard 10:00:01:000 [INFO] [u] a heard 10:00:01:000 [INFO] [t] ↑ "a" repeated 1 more time between ' . P.First . "and 2026-01-02 10:00:01:000.",
		"repeats, another level", " wait [" . P.First . "[INFO] [t] a¦" . P.First . "[WARNING] [t] a¦" . P.First . '[INFO] [t] (again) "a" repeated 1 more time between ' . P.First . "and 2026-01-02 10:00:01:000.] [" . P.First . '[WARNING] [t] a] last none info=2 warn=1 collapsed=1 | heard 10:00:01:000 [INFO] [t] a heard 10:00:01:000 [WARNING] [t] a warned heard 10:00:01:000 [INFO] [t] ↑ "a" repeated 1 more time between ' . P.First . "and 2026-01-02 10:00:01:000.",
		"repeats, one too many", " 7000 2 wait [" . P.First . '[INFO] [t] a¦2026-01-02 10:00:07:000 [INFO] [t] b¦2026-01-02 10:00:13:000 [INFO] [t] (again) "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.¦2026-01-02 10:00:13:000 [INFO] [t] c] [] last none info=4 collapsed=1 | heard 10:00:01:000 [INFO] [t] a heard 10:00:07:000 [INFO] [t] b heard 10:00:13:000 [INFO] [t] ↑ "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000. heard 10:00:13:000 [INFO] [t] c',
		"repeats, one too many, the first used", " 1000 2 wait [" . P.First . "[INFO] [t] a¦2026-01-02 10:00:07:000 [INFO] [t] b¦2026-01-02 10:00:13:000 [INFO] [t] c] [] last none info=3 collapsed=2 | heard 10:00:01:000 [INFO] [t] a heard 10:00:07:000 [INFO] [t] b heard 10:00:13:000 [INFO] [t] c",
		"repeats, two too many", " 13000 2 wait [" . P.First . '[INFO] [t] a¦2026-01-02 10:00:07:000 [INFO] [t] b¦2026-01-02 10:00:13:000 [INFO] [t] (again) "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000.¦2026-01-02 10:00:13:000 [INFO] [t] c¦2026-01-02 10:00:13:000 [INFO] [t] d] [] last none info=5 collapsed=1 | heard 10:00:01:000 [INFO] [t] a heard 10:00:07:000 [INFO] [t] b heard 10:00:13:000 [INFO] [t] ↑ "a" repeated 1 more time between 2026-01-02 10:00:07:000 and 2026-01-02 10:00:07:000. heard 10:00:13:000 [INFO] [t] c heard 10:00:13:000 [INFO] [t] d',
		"repeats, enabled twice", "raised Error logger: repeat collapsing is already enabled |",
		"repeats, forgotten", "0 wait [" . P.First . "[INFO] [t] a¦2026-01-02 10:00:07:000 [INFO] [t] a] [] last none info=2 | heard 10:00:01:000 [INFO] [t] a heard 10:00:07:000 [INFO] [t] a",
		"repeats, off", " wait [" . P.First . "[INFO] [t] a¦2026-01-02 10:00:04:600 [INFO] [logger] (again) 1 identical line suppressed¦2026-01-02 10:00:04:600 [INFO] [t] b] [] last none info=3 suppressed=1 | heard 000 [INFO] [t] a heard 600 [INFO] [logger] ↑ 1 identical line suppressed heard 600 [INFO] [t] b"]
}

; The last lines, the counts, the longest work and the launch without a logger.
_LoggerLineStep_Others() {
	P := LoggerLineStepPiece
	return ["start, the settings read late", " level INFO 0111 repeats 1" . P.Started . " |" . P.Folder . " purge(L:\logs\,7) known(c.toml,known) exists(c.toml)" . P.Timer . P.Opened,
		"start, the settings refused late", " level INFO 0111 repeats 1" . P.Started . " |" . P.Folder . " purge(L:\logs\,7) known(c.toml,known) exists(c.toml)" . P.Timer . P.Opened,
		"start, a file of settings", " level ERROR 0001 repeats 1" . P.Started . " |" . P.Folder . " purge(L:\logs\,7) known(c.toml,known) exists(c.toml) read(c.toml) decode(text of c.toml) get(script.log_level,INFO)" . P.Timer . P.Opened,
		"start, a broken file of settings", " level INFO 0111 repeats 1" . P.Started . " |" . P.Folder . " purge(L:\logs\,7) known(c.toml,known) exists(c.toml) read(c.toml) decode(text of c.toml)" . P.Timer . P.Opened,
		"ring of 3 after 0", "[]" . P.Settled . " |",
		"ring of 3 after 2", "[l1¦l2]" . P.Settled . " |",
		"ring of 3 after 3", "[l1¦l2¦l3]" . P.Settled . " |",
		"ring of 3 after 4", "[l2¦l3¦l4]" . P.Settled . " |",
		"ring of 3 after 7", "[l5¦l6¦l7]" . P.Settled . " |",
		"counts", "debug=0 info=3 warn=0 error=0 dropped=0 suppressed=0 collapsed=0 then {collapsed=0,debug=0,dropped=0,error=0,info=2,suppressed=0,warn=0} then {collapsed=0,debug=0,dropped=0,error=0,info=1,suppressed=0,warn=0} wait [" . P.First . "[INFO] [t] a¦" . P.First . "[INFO] [t] b¦" . P.First . "[INFO] [t] c] [] last none info=3 |",
		"counts of nothing", "debug=0 info=2 warn=0 error=0 dropped=0 suppressed=0 collapsed=0" . P.Settled . " |",
		"longest", "b,second,80.0,0 left 00 wait [2026-01-02 10:00:01:130 [SUCCESS] [c] never started] [] last none info=4 error=1 | erred(2026-01-02 10:00:01:130 [ERROR] [b] .) dialog(b,.,.,2026-01-02 10:00:01:130)" . P.Main . P.First . "[START] [a] ~first¦2026-01-02 10:00:01:050 [START] [b] ~second¦2026-01-02 10:00:01:050 [SUCCESS] [a] ~.¦2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Errors . "2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Closed,
		"longest within 60", "a,first,50.0,0 left 00 wait [2026-01-02 10:00:01:130 [SUCCESS] [c] never started] [] last none info=4 error=1 | erred(2026-01-02 10:00:01:130 [ERROR] [b] .) dialog(b,.,.,2026-01-02 10:00:01:130)" . P.Main . P.First . "[START] [a] ~first¦2026-01-02 10:00:01:050 [START] [b] ~second¦2026-01-02 10:00:01:050 [SUCCESS] [a] ~.¦2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Errors . "2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Closed,
		"longest within 80", "b,second,80.0,0 left 00 wait [2026-01-02 10:00:01:130 [SUCCESS] [c] never started] [] last none info=4 error=1 | erred(2026-01-02 10:00:01:130 [ERROR] [b] .) dialog(b,.,.,2026-01-02 10:00:01:130)" . P.Main . P.First . "[START] [a] ~first¦2026-01-02 10:00:01:050 [START] [b] ~second¦2026-01-02 10:00:01:050 [SUCCESS] [a] ~.¦2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Errors . "2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Closed,
		"longest within nothing", "0 left 00 wait [2026-01-02 10:00:01:130 [SUCCESS] [c] never started] [] last none info=4 error=1 | erred(2026-01-02 10:00:01:130 [ERROR] [b] .) dialog(b,.,.,2026-01-02 10:00:01:130)" . P.Main . P.First . "[START] [a] ~first¦2026-01-02 10:00:01:050 [START] [b] ~second¦2026-01-02 10:00:01:050 [SUCCESS] [a] ~.¦2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Errors . "2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Closed,
		"longest still open", "d,open,100.0,1 left 02 wait [2026-01-02 10:00:01:130 [SUCCESS] [c] never started¦2026-01-02 10:00:01:130 [START] [d] open¦2026-01-02 10:00:01:130 [START] [e] open later] [] last none info=6 error=1 | erred(2026-01-02 10:00:01:130 [ERROR] [b] .) dialog(b,.,.,2026-01-02 10:00:01:130)" . P.Main . P.First . "[START] [a] ~first¦2026-01-02 10:00:01:050 [START] [b] ~second¦2026-01-02 10:00:01:050 [SUCCESS] [a] ~.¦2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Errors . "2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Closed,
		"longest still open but too old", "b,second,80.0,0 left 02 wait [2026-01-02 10:00:01:130 [SUCCESS] [c] never started¦2026-01-02 10:00:01:130 [START] [d] open¦2026-01-02 10:00:01:130 [START] [e] open later] [] last none info=6 error=1 | erred(2026-01-02 10:00:01:130 [ERROR] [b] .) dialog(b,.,.,2026-01-02 10:00:01:130)" . P.Main . P.First . "[START] [a] ~first¦2026-01-02 10:00:01:050 [START] [b] ~second¦2026-01-02 10:00:01:050 [SUCCESS] [a] ~.¦2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Errors . "2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Closed,
		"longest still open but too long", "b,second,80.0,0 left 02 wait [2026-01-02 10:00:01:130 [SUCCESS] [c] never started¦2026-01-02 10:00:01:130 [START] [d] open¦2026-01-02 10:00:01:130 [START] [e] open later] [] last none info=6 error=1 | erred(2026-01-02 10:00:01:130 [ERROR] [b] .) dialog(b,.,.,2026-01-02 10:00:01:130)" . P.Main . P.First . "[START] [a] ~first¦2026-01-02 10:00:01:050 [START] [b] ~second¦2026-01-02 10:00:01:050 [SUCCESS] [a] ~.¦2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Errors . "2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Closed,
		"longest of equals", "b,second,80.0,0 left 01 wait [2026-01-02 10:00:01:130 [SUCCESS] [c] never started¦2026-01-02 10:00:01:130 [START] [d] open] [] last none info=5 error=1 | erred(2026-01-02 10:00:01:130 [ERROR] [b] .) dialog(b,.,.,2026-01-02 10:00:01:130)" . P.Main . P.First . "[START] [a] ~first¦2026-01-02 10:00:01:050 [START] [b] ~second¦2026-01-02 10:00:01:050 [SUCCESS] [a] ~.¦2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Errors . "2026-01-02 10:00:01:130 [ERROR] [b] ~.¦,0)" . P.Closed,
		"longest of none", "0 left 00" . P.Settled . " |",
		"work kept", "m1 m2 m3 m4 m6 m7 m8 m9 m10 m11 m12 m13 m14 m15 m16 m17 m18 m19 m20 m21 m22 m23 m24 m25 m26 m27 m28 m29 m30 m31 m32 m33 " . P.Settled . " dropped=80 |",
		"bootstrap 1", "Another instance owns the former single-owner mutex after 12 ms; terminating without registering any hook." . P.Settled . " |",
		"bootstrap 2", "Another instance owns the single-owner mutex after 12 ms; terminating without registering any hook." . P.Settled . " |",
		"bootstrap 3", "Single-owner mutex acquisition failed (wait=0x0000001F, error=5); terminating without registering any hook." . P.Settled . " |",
		"bootstrap 4", "Another copy runs (pid 12); asked it to quit so this launch restarts the application." . P.Settled . " |",
		"bootstrap 5", "The running copy (pid 12) refused the close request." . P.Settled . " |",
		"bootstrap 6", "The running copy (pid 12) could not receive the close request." . P.Settled . " |",
		"bootstrap 7", "The running copy was not identified (still_running)." . P.Settled . " |",
		"bootstrap 8", "The running copy released the single-owner mutex; this launch takes over." . P.Settled . " |",
		"bootstrap 9", "The files of this build could not be installed (stage=copy, error=-5); terminating without registering any hook." . P.Settled . " |",
		"bootstrap 10", P.Withheld . P.Settled . " |",
		"bootstrap 11", P.Withheld . P.Settled . " |",
		"bootstrap 12", P.Withheld . P.Settled . " |",
		"bootstrap at another level", "raised ValueError Bootstrap metadata is outside its closed owner set. |",
		"bootstrap of a transition", P.Withheld . P.Settled . " |",
		"bootstrap of another", "raised ValueError Bootstrap metadata is outside its closed owner set. |",
		"bootstrap of the bundle", "The running copy (pid 12) refused the close request." . P.Settled . " |",
		"bootstrap of the product", "The running copy (pid 12) refused the close request." . P.Settled . " |",
		"bootstrap with the rules", "~C:\Users\me" . P.Settled . " | redact(C:\Users\me)"]
}

_LoggerLineStep_All() {
	Expected := _LoggerLineStep_Starts()
	Expected.Push(_LoggerLineStep_Levels()*)
	Expected.Push(_LoggerLineStep_Said()*)
	Expected.Push(_LoggerLineStep_Repeats()*)
	Expected.Push(_LoggerLineStep_Others()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\events\logger_lines_body.ahk"))
}
Test("logger lines: each line is written once, or counted where it was held back (logger-lines-steps)", _LoggerLineStep_All)
