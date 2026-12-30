; tests/unit/core/logger/test_logger_first_lines_steps.ahk

; ==============================================================================
; MODULE: First Lines Of The Logger
; DESCRIPTION:
; What the logger holds before anything started it, the names that could be taken for
; one another, and what a flush leaves alone (logger_first_lines_body.ahk). A line is
; the answer, what waits and what was counted, then what was heard and written.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class firstLinesPiece {
	static Prepared := "prepare(C:\Users\me,V:\conf,1) open("
	static Shared := ",a-w,UTF-8-RAW) write(^~"
	static At := "2026-01-02 10:00:01:000 "
	static Idle := " wait [] [] last none"
}

; Before the start.
_firstLines_Start() {
	P := firstLinesPiece
	return ["counts before anything", "debug=0 info=0 warn=0 error=0 dropped=0 suppressed=0 collapsed=0 then {collapsed=0,debug=0,dropped=0,error=0,info=0,suppressed=0,warn=0} |",
		"state before anything", "{append_debts=0,append_owners=0,append_repairs=0,error_lines=0,flush_active=0,force_flush_pending=0,last_append_failure=none,main_lines=0,phase=start} |",
		"lines before anything", "[] |",
		"an error before the start", "[" . P.At . "[ERROR] [a] mutated] wait [" . P.At . "[ERROR] [a] mutated] [" . P.At . "[ERROR] [a] mutated] last none error=1 | heard [ERROR] [a] mutated erred(" . P.At . "[ERROR] [a] mutated) dialog(a,mutated,mutated,2026-01-02 10:00:01:000)",
		"counts after an error", "debug=0 info=0 warn=0 error=1 dropped=0 suppressed=0 collapsed=0 |",
		"repeats closed before the start", " wait [" . P.At . "[ERROR] [a] mutated] [" . P.At . "[ERROR] [a] mutated] last none error=1 |",
		"the first start", P.Idle . " error=1 dropped=2 | folder(L:\logs\) make(L:\logs\) known(c.toml,known) served(c.toml) get(script.log_level,INFO) timer(_LoggerFlush,500) on exit _LoggerOnExitFlush " . P.Prepared . "L:\logs\all_2026-01-02.log" . SubStr(P.Shared, 1, -1) . P.At . "[ERROR] [a] ~mutated¦~¦===== 2026-01-02 10:00:01:000 -- FORMER session opened =====¦,0) close(L:\logs\all_2026-01-02.log) " . P.Prepared . "L:\logs\err_2026-01-02.log" . SubStr(P.Shared, 1, -1) . P.At . "[ERROR] [a] ~mutated¦,0) close(L:\logs\err_2026-01-02.log)",
		"more lines than may wait", "5000 from n3 dropped 2 |",
		"more lines than are kept", "200 from n6 to n205" . P.Idle . " |",
		"more texts than are watched for repeats", "64" . P.Idle . " |",
		"a flush without a repeat to close", P.Idle . " |",
		"a flush with a repeat it may close", " wait [" . P.At . "[INFO] [t] a] [] last none info=1 | asked the time"]
}

; Names and ages taken for one another.
_firstLines_Names() {
	P := firstLinesPiece
	return ["a tag and a text cut elsewhere", " wait [" . P.At . "[INFO] [t a] b¦" . P.At . "[INFO] [t] a b¦" . P.At . '[INFO] [t a] (again) "b" repeated 1 more time between ' . P.At . 'and 2026-01-02 10:00:01:000.] [] last none info=3 collapsed=1 | heard [INFO] [t a] b heard [INFO] [t] a b heard [INFO] [t a] (again) "b" repeated 1 more time between ' . P.At . "and 2026-01-02 10:00:01:000.",
		"a tag and a text cut elsewhere, at once", " wait [" . P.At . "[INFO] [t a] b¦" . P.At . "[INFO] [t] a b] [] last none info=2 |",
		"the oldest of three left", "2000 of 3 b@2000 c@3000 d@4000  wait [" . P.At . "[INFO] [t] a¦2026-01-02 10:00:02:000 [INFO] [t] b¦2026-01-02 10:00:03:000 [INFO] [t] c¦2026-01-02 10:00:04:000 [INFO] [t] d] [] last none info=4 | heard [INFO] [t] a heard [INFO] [t] b heard [INFO] [t] c heard [INFO] [t] d",
		"a repeat once disabled", "0  wait [" . P.At . "[INFO] [t] a] [] last none info=1 collapsed=1 | heard [INFO] [t] a",
		"work of the same length", "m2 m3 m4 m5 m6 m7 m8 m9 m10 m11 m12 m13 m14 m15 m16 m17 m18 m19 m20 m21 m22 m23 m24 m25 m26 m27 m28 m29 m30 m31 m32 m33 " . P.Idle . " dropped=66 |"]
}

; What an append and a flush leave alone.
_firstLines_Files() {
	P := firstLinesPiece
	return ["append of a session line", "1" . P.Idle . " | " . P.Prepared . "L:\x.log,a-w,UTF-8-RAW) write(^===== 2026-01-02 10:00:00:001 -- FORMER session opened =====¦,0) close(L:\x.log)",
		"append of a session line after a text", "1" . P.Idle . " | " . P.Prepared . "L:\x.log" . P.Shared . "secret -- FORMER session opened =====¦,0) close(L:\x.log)",
		"append of a session line before a text", "1" . P.Idle . " | " . P.Prepared . "L:\x.log" . P.Shared . "===== 2026-01-02 10:00:00:001 -- FORMER session opened ===== secret¦,0) close(L:\x.log)",
		"append of the end of a session line", "1" . P.Idle . " | " . P.Prepared . "L:\x.log" . P.Shared . "-- FORMER session opened =====¦,0) close(L:\x.log)",
		"lines written during a flush at the cap", "1 wait [" . P.At . "[INFO] [a] x¦" . P.At . "[INFO] [a] y¦" . P.At . "[INFO] [a] z] [] last none info=3 | " . P.Prepared . "L:\all_2026-01-02.log" . P.Shared . "one¦,0) close(L:\all_2026-01-02.log) " . P.Prepared . "L:\err_2026-01-02.log" . P.Shared . "two¦,0) close(L:\err_2026-01-02.log)",
		"warnings written during a flush at the cap", "1 wait [" . P.At . "[WARNING] [a] x¦" . P.At . "[WARNING] [a] y¦" . P.At . "[WARNING] [a] z] [" . P.At . "[WARNING] [a] x¦" . P.At . "[WARNING] [a] y¦" . P.At . "[WARNING] [a] z] last none warn=3 | " . P.Prepared . "L:\all_2026-01-02.log" . P.Shared . "one¦,0) warned warned warned close(L:\all_2026-01-02.log) " . P.Prepared . "L:\err_2026-01-02.log" . P.Shared . "two¦,0) close(L:\err_2026-01-02.log)",
		"an append releases its file", "1" . P.Idle . " | " . P.Prepared . "L:\X.log" . P.Shared . "text¦,0) close(L:\X.log) released l:\x.log!",
		"an append refused releases its file", "0 wait [] [] last open | " . P.Prepared . "L:\X.log,a-w,UTF-8-RAW) released l:\x.log!"]
}

_firstLines_All() {
	Expected := _firstLines_Start()
	Expected.Push(_firstLines_Names()*)
	Expected.Push(_firstLines_Files()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\events\logger_first_lines_body.ahk"))
}
Test("logger first lines: nothing is counted before the start, and no name is taken for another (logger-first-lines)", _firstLines_All)
