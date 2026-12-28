; tests/unit/core/logger/test_logger_files_steps.ahk

; ==============================================================================
; MODULE: Logger Files
; DESCRIPTION:
; The log appended, kept back, repaired and flushed over stand-ins of the files
; (logger_files_body.ahk), each step refused or interrupted in turn. A line is the
; answer, what waits and what is owed, then what was asked after the faulty step.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class LoggerFileStepPiece {
	static Settled := " wait [] [] last none |"
	static Ready := " prepare(C:\Users\me,V:\conf,1)"
	static OpenMain := " open(L:\all_2026-01-02.log,a-w,UTF-8-RAW) write("
	static MainText := "2026-01-02 10:00:00 [INFO] [a] ~one¦,0)"
	static SyncMain := " sync(L:\all_2026-01-02.log) close(L:\all_2026-01-02.log)"
	static CutMain := " cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\all_2026-01-02.log) close(L:\all_2026-01-02.log)"
	static WriteBad := " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log)"
	static CutX := " cut L:\x.log to 0 SetEndOfFile(h,Int) sync(L:\x.log) close(L:\x.log)"
	static OpenX := " open(L:\x.log,a-w,UTF-8-RAW) write("
	static Turn := " exists(L:\x.log) move(L:\x.log,L:\x.log.1,1)"
	static Owed := " cut owed to 3 SetEndOfFile(h,Int) sync(owed) close(owed)"
	static Unsent := "2026-01-02 10:00:00 [INFO] [a] one"
	static Rules := " read(V:\shared\diagnostics\data\redaction.json) parse(text of V:\shared\diagnostics\data\redaction.json) env(USERPROFILE)"
	static Former := StrReplace(SecondLaunchEntryScripts()[2], ".ahk")
}

; The privacy rules every line passes.
_LoggerFileStep_Rules() {
	P := LoggerFileStepPiece
	return ["privacy", "{case_insensitive=1,config_dir=V:\conf,home=C:\Users\me,user=runner}<name> V:\shared" . P.Settled . P.Rules . " redact",
		"privacy without read1", "{case_insensitive=1,config_dir=V:\conf,home=C:\Users\me,user=runner}<name> V:\shared" . P.Settled . " parse(0) env(USERPROFILE) redact",
		"privacy without parse1", 'raised PropertyError This value of type "Integer" has no property named "__Item". | env(USERPROFILE) redact',
		"privacy without env1", "{case_insensitive=1,config_dir=V:\conf,home=0,user=runner}<name> V:\shared" . P.Settled . " redact",
		"privacy without redact1", "{case_insensitive=1,config_dir=V:\conf,home=C:\Users\me,user=runner}<name> V:\shared" . P.Settled,
		"privacy without read1 raising", "raised Error no read1 |",
		"privacy without parse1 raising", "raised Error no parse1 |",
		"privacy without env1 raising", "raised Error no env1 |",
		"privacy without redact1 raising", "raised Error no redact1 |",
		"privacy twice", "{case_insensitive=1,config_dir=V:\conf,home=C:\Users\me,user=runner}<name> V:\shared" . P.Settled . P.Rules . " redact",
		"privacy of another folder", "raised Error Logger privacy source changed after admission. |" . P.Rules . " redact",
		"privacy whose folder went", "raised Error Logger privacy source changed after admission. |" . P.Rules . " redact",
		"privacy of nothing", "0" . P.Settled,
		"privacy of a number", "raised TypeError Logger privacy source is invalid. |",
		"privacy without a home", "raised Error Logger privacy identity is unavailable. |" . P.Rules,
		"mask before the rules", "raised Error Logger privacy policy is not initialized. |",
		"mask of a number", "raised TypeError The user-chosen name to mask must be a string. |",
		"privacy without a configuration folder", "{case_insensitive=1,config_dir=,home=C:\Users\me,user=runner}<name> V:\shared" . P.Settled . P.Rules . " redact"]
}

; The two queues, flushed.
_LoggerFileStep_Flushes() {
	P := LoggerFileStepPiece
	return ["flush", "1" . P.Settled . P.Ready . P.OpenMain . "^" . P.MainText . " close(L:\all_2026-01-02.log)",
		"flush without prepare1", "1" . P.Settled . P.OpenMain . "^" . P.MainText . " close(L:\all_2026-01-02.log)",
		"flush without open1", "1 wait [" . P.Unsent . "] [] last open |",
		"flush without write1", "1 wait [" . P.Unsent . "] [] last write | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain,
		"flush without close1", "1" . P.Settled,
		"flush without prepare1 raising", "1 wait [" . P.Unsent . "] [] last redaction |",
		"flush without open1 raising", "1 wait [" . P.Unsent . "] [] last open |",
		"flush without write1 raising", "1 wait [" . P.Unsent . "] [] last write | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain,
		"flush without close1 raising", "1 wait [" . P.Unsent . "] [] last flush | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain,
		"flush to the disk", "1" . P.Settled . P.Ready . P.OpenMain . P.MainText . P.SyncMain . P.Ready . P.WriteBad,
		"flush to the disk without prepare1", "1" . P.Settled . P.OpenMain . P.MainText . P.SyncMain . P.Ready . P.WriteBad,
		"flush to the disk without open1", "1 wait [" . P.Unsent . "] [] last open |" . P.Ready . P.WriteBad,
		"flush to the disk without write1", "1 wait [" . P.Unsent . "] [] last write | cut L:\all_2026-01-02.log to 5 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.WriteBad,
		"flush to the disk without sync1", "1 wait [" . P.Unsent . "] [] last flush | cut L:\all_2026-01-02.log to 5 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.WriteBad,
		"flush to the disk without close1", "1" . P.Settled . P.Ready . P.WriteBad,
		"flush to the disk without prepare2", "1" . P.Settled . P.WriteBad,
		"flush to the disk without open2", "1 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last open |",
		"flush to the disk without write2", "1 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last write | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log)",
		"flush to the disk without sync2", "1 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last flush | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log)",
		"flush to the disk without close2", "1" . P.Settled,
		"flush to the disk without prepare1 raising", "1 wait [" . P.Unsent . "] [] last redaction |" . P.Ready . P.WriteBad,
		"flush to the disk without open1 raising", "1 wait [" . P.Unsent . "] [] last open |" . P.Ready . P.WriteBad,
		"flush to the disk without write1 raising", "1 wait [" . P.Unsent . "] [] last write | cut L:\all_2026-01-02.log to 5 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.WriteBad,
		"flush to the disk without sync1 raising", "1 wait [" . P.Unsent . "] [] last flush | cut L:\all_2026-01-02.log to 5 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.WriteBad,
		"flush to the disk without close1 raising", "1 wait [" . P.Unsent . "] [] last flush | cut L:\all_2026-01-02.log to 5 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.WriteBad,
		"flush to the disk without prepare2 raising", "1 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last redaction |",
		"flush to the disk without open2 raising", "1 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last open |",
		"flush to the disk without write2 raising", "1 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last write | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log)",
		"flush to the disk without sync2 raising", "1 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last flush | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log)",
		"flush to the disk without close2 raising", "1 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last flush | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log)",
		"flush of nothing", "1" . P.Settled,
		"flush of two days", "1" . P.Settled . P.Ready . " open(L:\all_2026-01-01.log,a-w,UTF-8-RAW) write(^~¦~===== x¦2026-01-01 23:59:59 [WARNING] [b] ~three¦,0) close(L:\all_2026-01-01.log)" . P.Ready . P.OpenMain . "^~tail¦2026-01-02 10:00:00 [INFO] [a] ~one¦~end¦,0) close(L:\all_2026-01-02.log)" . P.Ready . " open(L:\err_2026-01-01.log,a-w,UTF-8-RAW) write(^2026-01-01 23:59:59 [WARNING] [b] ~three¦,0) close(L:\err_2026-01-01.log)",
		"flush of a day refused", "1 wait [2026-01-01 23:59:59 [WARNING] [b] three] [] last open |" . P.Ready . " open(L:\all_2026-01-01.log,a-w,UTF-8-RAW)" . P.Ready . P.OpenMain . "^" . P.MainText . " close(L:\all_2026-01-02.log)",
		"flush of a day that is not open", "1" . P.Settled . P.Ready . " open(L:\all_2026-01-01.log,a-w,UTF-8-RAW) write(^2026-01-01 23:59:59 [WARNING] [b] ~three¦,0) close(L:\all_2026-01-01.log)" . P.Ready . P.OpenMain . "^~tail¦,0) close(L:\all_2026-01-02.log)",
		"flush to the disk put off", "2 owed, then 0 deferred 0" . P.Settled . P.Ready . P.OpenMain . "^" . P.MainText . " close(L:\all_2026-01-02.log)" . P.Ready . " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) close(L:\err_2026-01-02.log) then sync path(L:\all_2026-01-02.log) sync path(L:\err_2026-01-02.log)",
		"flush to the disk put off without prepare1", "2 owed, then 0 deferred 0" . P.Settled . P.OpenMain . "^" . P.MainText . " close(L:\all_2026-01-02.log)" . P.Ready . " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) close(L:\err_2026-01-02.log) then sync path(L:\all_2026-01-02.log) sync path(L:\err_2026-01-02.log)",
		"flush to the disk put off without open1", "1 owed, then 0 deferred 0 wait [" . P.Unsent . "] [] last open |" . P.Ready . " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) close(L:\err_2026-01-02.log) then sync path(L:\err_2026-01-02.log)",
		"flush to the disk put off without write1", "1 owed, then 0 deferred 0 wait [" . P.Unsent . "] [] last write | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) close(L:\err_2026-01-02.log) then sync path(L:\err_2026-01-02.log)",
		"flush to the disk put off without close1", "2 owed, then 0 deferred 0" . P.Settled . P.Ready . " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) close(L:\err_2026-01-02.log) then sync path(L:\all_2026-01-02.log) sync path(L:\err_2026-01-02.log)",
		"flush to the disk put off without prepare2", "2 owed, then 0 deferred 0" . P.Settled . " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) close(L:\err_2026-01-02.log) then sync path(L:\all_2026-01-02.log) sync path(L:\err_2026-01-02.log)",
		"flush to the disk put off without open2", "1 owed, then 0 deferred 0 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last open | then sync path(L:\all_2026-01-02.log)",
		"flush to the disk put off without write2", "1 owed, then 0 deferred 0 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last write | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log) then sync path(L:\all_2026-01-02.log)",
		"flush to the disk put off without close2", "2 owed, then 0 deferred 0" . P.Settled . " then sync path(L:\all_2026-01-02.log) sync path(L:\err_2026-01-02.log)",
		"flush to the disk put off without sync path1", "2 owed, then 0 deferred 0" . P.Settled . " sync path(L:\err_2026-01-02.log)",
		"flush to the disk put off without sync path2", "2 owed, then 0 deferred 0" . P.Settled,
		"flush to the disk put off without prepare1 raising", "1 owed, then 0 deferred 0 wait [" . P.Unsent . "] [] last redaction |" . P.Ready . " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) close(L:\err_2026-01-02.log) then sync path(L:\err_2026-01-02.log)",
		"flush to the disk put off without open1 raising", "1 owed, then 0 deferred 0 wait [" . P.Unsent . "] [] last open |" . P.Ready . " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) close(L:\err_2026-01-02.log) then sync path(L:\err_2026-01-02.log)",
		"flush to the disk put off without write1 raising", "1 owed, then 0 deferred 0 wait [" . P.Unsent . "] [] last write | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) close(L:\err_2026-01-02.log) then sync path(L:\err_2026-01-02.log)",
		"flush to the disk put off without close1 raising", "1 owed, then 0 deferred 0 wait [" . P.Unsent . "] [] last flush | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) close(L:\err_2026-01-02.log) then sync path(L:\err_2026-01-02.log)",
		"flush to the disk put off without prepare2 raising", "1 owed, then 0 deferred 0 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last redaction | then sync path(L:\all_2026-01-02.log)",
		"flush to the disk put off without open2 raising", "1 owed, then 0 deferred 0 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last open | then sync path(L:\all_2026-01-02.log)",
		"flush to the disk put off without write2 raising", "1 owed, then 0 deferred 0 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last write | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log) then sync path(L:\all_2026-01-02.log)",
		"flush to the disk put off without close2 raising", "1 owed, then 0 deferred 0 wait [] [2026-01-02 10:00:00:001 [ERROR] [a] two] last flush | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log) then sync path(L:\all_2026-01-02.log)",
		"flush to the disk put off without sync path1 raising", "raised Error no sync path1 |",
		"flush to the disk put off without sync path2 raising", "raised Error no sync path2 |",
		"flush put off", "0 owed, then 0 deferred 0" . P.Settled . P.Ready . P.OpenMain . "^" . P.MainText . " close(L:\all_2026-01-02.log)" . P.Ready . " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW) write(^2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) close(L:\err_2026-01-02.log) then",
		"flush after midnight", "1 L:\logs\all_2026-01-03.log L:\logs\err_2026-01-03.log 2026-01-03" . P.Settled . " folder(L:\logs\) make(L:\logs\)" . P.Ready . " open(L:\logs\all_2026-01-02.log,a-w,UTF-8-RAW) write(^" . P.MainText . " close(L:\logs\all_2026-01-02.log)" . P.Ready . " open(L:\logs\all_2026-01-03.log,a-w,UTF-8-RAW) write(^2026-01-03 00:00:00 [INFO] [a] ~new¦,0) close(L:\logs\all_2026-01-03.log)",
		"flush after midnight, its folder there", "1 L:\logs\all_2026-01-03.log L:\logs\err_2026-01-03.log 2026-01-03" . P.Settled . " folder(L:\logs\) purge(L:\logs\,7)" . P.Ready . " open(L:\logs\all_2026-01-02.log,a-w,UTF-8-RAW) write(^" . P.MainText . " close(L:\logs\all_2026-01-02.log)" . P.Ready . " open(L:\logs\all_2026-01-03.log,a-w,UTF-8-RAW) write(^2026-01-03 00:00:00 [INFO] [a] ~new¦,0) close(L:\logs\all_2026-01-03.log)",
		"flush after midnight, no folder", "1 L:\logs\all_2026-01-03.log L:\logs\err_2026-01-03.log 2026-01-03" . P.Settled . " folder(L:\logs\) make(L:\logs\) purge(L:\logs\,1)" . P.Ready . " open(L:\logs\all_2026-01-02.log,a-w,UTF-8-RAW) write(^" . P.MainText . " close(L:\logs\all_2026-01-02.log)" . P.Ready . " open(L:\logs\all_2026-01-03.log,a-w,UTF-8-RAW) write(^2026-01-03 00:00:00 [INFO] [a] ~new¦,0) close(L:\logs\all_2026-01-03.log)",
		"flush before the first path", "11 wait [2026-01-01 23:59:59 [WARNING] [b] three] [] last none |" . P.Ready . P.OpenMain . "^2026-01-01 23:59:59 [WARNING] [b] ~three¦,0) close(L:\all_2026-01-02.log)" . P.Ready . " open(nofolder.log,a-w,UTF-8-RAW) write(^" . P.MainText . " close(nofolder.log)",
		"flush asked during a flush", "1 wait [2026-01-02 10:00:01:000 [INFO] [late] written meanwhile] [] last none info=1 |" . P.Ready . P.OpenMain . "^" . P.MainText . " close(L:\all_2026-01-02.log)",
		"flush to the disk asked during a flush", "1 wait [] [] last none info=1 |" . P.Ready . P.OpenMain . "^" . P.MainText . " close(L:\all_2026-01-02.log)" . P.Ready . P.OpenMain . "^2026-01-02 10:00:01:000 [INFO] [late] ~written meanwhile¦,0)" . P.SyncMain,
		"flush refused at the cap", "1 wait [l2¦l3] [e3¦e4] dropped 3 last open |" . P.Ready . " open(L:\all_2026-01-02.log,a-w,UTF-8-RAW)" . P.Ready . " open(L:\err_2026-01-02.log,a-w,UTF-8-RAW)",
		"flush after lines were dropped", "1 wait [2026-01-02 10:00:01:000 [WARNING] [logger] 1 pending line dropped: a queue hit the 5000-line cap while the sink was failing.] [2026-01-02 10:00:01:000 [WARNING] [logger] 1 pending line dropped: a queue hit the 5000-line cap while the sink was failing.] last none warn=1 |" . P.Ready . P.OpenMain . "^" . P.MainText . " close(L:\all_2026-01-02.log)",
		"flush after more lines were dropped", "1 wait [2026-01-02 10:00:01:000 [WARNING] [logger] 2 pending lines dropped: a queue hit the 5000-line cap while the sink was failing.] [2026-01-02 10:00:01:000 [WARNING] [logger] 2 pending lines dropped: a queue hit the 5000-line cap while the sink was failing.] last none warn=1 |" . P.Ready . P.OpenMain . "^" . P.MainText . " close(L:\all_2026-01-02.log) heard 2026-01-02 10:00:01:000 [WARNING] [logger] 2 pending lines dropped: a queue hit the 5000-line cap while the sink was failing.",
		"flush refused after lines were dropped", "1 wait [" . P.Unsent . "] [] dropped 2 last open |" . P.Ready . " open(L:\all_2026-01-02.log,a-w,UTF-8-RAW)"]
}

; One append, a debt before it, and a file kept within a size.
_LoggerFileStep_Appends() {
	P := LoggerFileStepPiece
	return ["append of a file in use", "1 wait [] [] last owner |" . P.Ready . P.OpenMain . "^" . P.MainText . " close(L:\all_2026-01-02.log)",
		"append", "1" . P.Settled . P.Ready . P.OpenX . "^~text¦,0) close(L:\x.log)",
		"append without prepare1", "1" . P.Settled . P.OpenX . "^~text¦,0) close(L:\x.log)",
		"append without open1", "0 wait [] [] last open |",
		"append without write1", "0 wait [] [] last write |" . P.CutX,
		"append without close1", "1" . P.Settled,
		"append without prepare1 raising", "0 wait [] [] last redaction |",
		"append without open1 raising", "0 wait [] [] last open |",
		"append without write1 raising", "0 wait [] [] last write |" . P.CutX,
		"append without close1 raising", "0 wait [] [] last flush |" . P.CutX,
		"append to the disk", "1" . P.Settled . P.Ready . P.OpenX . "^~text¦,0) sync(L:\x.log) close(L:\x.log)",
		"append to the disk without prepare1", "1" . P.Settled . P.OpenX . "^~text¦,0) sync(L:\x.log) close(L:\x.log)",
		"append to the disk without open1", "0 wait [] [] last open |",
		"append to the disk without write1", "0 wait [] [] last write |" . P.CutX,
		"append to the disk without sync1", "0 wait [] [] last flush |" . P.CutX,
		"append to the disk without close1", "1" . P.Settled,
		"append to the disk without prepare1 raising", "0 wait [] [] last redaction |",
		"append to the disk without open1 raising", "0 wait [] [] last open |",
		"append to the disk without write1 raising", "0 wait [] [] last write |" . P.CutX,
		"append to the disk without sync1 raising", "0 wait [] [] last flush |" . P.CutX,
		"append to the disk without close1 raising", "0 wait [] [] last flush |" . P.CutX,
		"append by its own doors", "1" . P.Settled . P.Ready . " own open(L:\x.log) write(^~text¦,own) own sync close(L:\x.log)",
		"append by its own doors without prepare1", "1" . P.Settled . " own open(L:\x.log) write(^~text¦,own) own sync close(L:\x.log)",
		"append by its own doors without own open1", "0 wait [] [] last open |",
		"append by its own doors without write1", "0 wait [] [] last write | own cut(0) close(L:\x.log)",
		"append by its own doors without own sync1", "0 wait [] [] last flush | own cut(0) close(L:\x.log)",
		"append by its own doors without close1", "1" . P.Settled,
		"append by its own doors without prepare1 raising", "0 wait [] [] last redaction |",
		"append by its own doors without own open1 raising", "0 wait [] [] last open |",
		"append by its own doors without write1 raising", "0 wait [] [] last write | own cut(0) close(L:\x.log)",
		"append by its own doors without own sync1 raising", "0 wait [] [] last flush | own cut(0) close(L:\x.log)",
		"append by its own doors without close1 raising", "0 wait [] [] last flush | own cut(0) close(L:\x.log)",
		"append of records", "1" . P.Settled . P.Ready . P.OpenX . "^~a¦2026-01-02 10:00:00:001 [ERROR] [a] ~two¦,0) close(L:\x.log)",
		"append of other records", "0 wait [] [] last redaction |" . P.Ready,
		"append of a record that is no text", "0 wait [] [] last redaction |" . P.Ready,
		"append of a level unknown", "1" . P.Settled . P.Ready . P.OpenX . "^~2026-01-02 10:00:00 [LOUD] [a] t¦,0) close(L:\x.log)",
		"append of a line before", "1" . P.Settled . P.Ready . P.OpenX . "^~x2026-01-02 10:00:00 [INFO] [a] t¦,0) close(L:\x.log)",
		"append of a session", "1" . P.Settled . P.Ready . P.OpenX . "^===== 2026-01-02 10:00:00:001 -- " . P.Former . " session opened =====¦,0) close(L:\x.log)",
		"append of a session of another", "1" . P.Settled . P.Ready . P.OpenX . "^~===== 2026-01-02 10:00:00:001 -- X session opened =====¦,0) close(L:\x.log)",
		"append of a tag", "1" . P.Settled . P.Ready . P.OpenX . "^2026-01-02 10:00:00 [DONE] [a b] ~t\nu¦,0) close(L:\x.log)",
		"append of an empty tag", "1" . P.Settled . P.Ready . P.OpenX . "^~2026-01-02 10:00:00 [INFO] [] t¦,0) close(L:\x.log)",
		"append to no path", "000" . P.Settled,
		"append after a debt", "01" . P.Settled . P.Ready . P.Owed . P.OpenX . "^~text¦,0) sync(L:\x.log) close(L:\x.log)",
		"append after a debt without prepare1", "01" . P.Settled . P.Owed . P.OpenX . "^~text¦,0) sync(L:\x.log) close(L:\x.log)",
		"append after a debt without SetEndOfFile1", "00 wait [] [] debts 1 last debt_repair |",
		"append after a debt without sync1", "00 wait [] [] debts 1 last debt_repair |",
		"append after a debt without close1", "01" . P.Settled . P.OpenX . "^~text¦,0) sync(L:\x.log) close(L:\x.log)",
		"append after a debt without open1", "00 wait [] [] last open |",
		"append after a debt without write1", "00 wait [] [] last write |" . P.CutX,
		"append after a debt without sync2", "00 wait [] [] last flush |" . P.CutX,
		"append after a debt without close2", "01" . P.Settled,
		"append after a debt without prepare1 raising", "00 wait [] [] debts 1 last redaction |",
		"append after a debt without SetEndOfFile1 raising", "00 wait [] [] debts 1 last debt_repair |",
		"append after a debt without sync1 raising", "00 wait [] [] debts 1 last debt_repair |",
		"append after a debt without close1 raising", "00 wait [] [] debts 1 last debt_repair |",
		"append after a debt without open1 raising", "00 wait [] [] last open |",
		"append after a debt without write1 raising", "00 wait [] [] last write |" . P.CutX,
		"append after a debt without sync2 raising", "00 wait [] [] last flush |" . P.CutX,
		"append after a debt without close2 raising", "00 wait [] [] last flush |" . P.CutX,
		"append beside a debt", "01 wait [] [] debts 1 last none |" . P.Ready . P.OpenX . "^~text¦,0) close(L:\x.log)",
		"debt already there", "01 wait [] [] debts 1 last none |",
		"append during a repair", "1 wait [] [] last owner |" . P.Ready . P.Owed . P.OpenX . "^~text¦,0) close(L:\x.log)"]
}

; A file kept within a size.
_LoggerFileStep_Bounded() {
	P := LoggerFileStepPiece
	return ["bounded, a file just full", "1" . P.Settled . P.Ready . " exists(L:\x.log.1) exists(L:\x.log) size(L:\x.log) exists(L:\x.log.1)" . P.Turn . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded, a file too big", "1" . P.Settled . P.Ready . " exists(L:\x.log.1) size(L:\x.log.1) exists(L:\x.log) size(L:\x.log) exists(L:\x.log.1) delete(L:\x.log.1) delete(L:\x.log)" . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded, a file with room", "1" . P.Settled . P.Ready . " exists(L:\x.log.1) exists(L:\x.log) size(L:\x.log)" . P.OpenX . "~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded, a full file", "1" . P.Settled . P.Ready . " exists(L:\x.log.1) exists(L:\x.log) size(L:\x.log) exists(L:\x.log.1)" . P.Turn . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded, a full file and its archive", "1" . P.Settled . P.Ready . " exists(L:\x.log.1) size(L:\x.log.1) exists(L:\x.log) size(L:\x.log) exists(L:\x.log.1) delete(L:\x.log.1)" . P.Turn . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded, a line too long", "0 wait [] [] last debt_repair |" . P.Ready,
		"bounded, a new file", "1" . P.Settled . P.Ready . " exists(L:\x.log.1) exists(L:\x.log)" . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded, a new file at the limit", "1" . P.Settled . P.Ready . " exists(L:\x.log.1) exists(L:\x.log)" . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded, an archive just right", "1" . P.Settled . P.Ready . " exists(L:\x.log.1) size(L:\x.log.1) exists(L:\x.log) size(L:\x.log)" . P.OpenX . "~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded, an archive too big", "1" . P.Settled . P.Ready . " exists(L:\x.log.1) size(L:\x.log.1) delete(L:\x.log.1) exists(L:\x.log) size(L:\x.log)" . P.OpenX . "~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded step by step", "1" . P.Settled . P.Ready . P.Owed . " exists(L:\x.log.1) size(L:\x.log.1) exists(L:\x.log) size(L:\x.log) exists(L:\x.log.1) delete(L:\x.log.1)" . P.Turn . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded step by step without prepare1", "1" . P.Settled . P.Owed . " exists(L:\x.log.1) size(L:\x.log.1) exists(L:\x.log) size(L:\x.log) exists(L:\x.log.1) delete(L:\x.log.1)" . P.Turn . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded step by step without SetEndOfFile1", "0 wait [] [] debts 1 last debt_repair |",
		"bounded step by step without sync1", "0 wait [] [] debts 1 last debt_repair |",
		"bounded step by step without close1", "1" . P.Settled . " exists(L:\x.log.1) size(L:\x.log.1) exists(L:\x.log) size(L:\x.log) exists(L:\x.log.1) delete(L:\x.log.1)" . P.Turn . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded step by step without exists1", "1" . P.Settled . " exists(L:\x.log) size(L:\x.log) exists(L:\x.log.1) delete(L:\x.log.1)" . P.Turn . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded step by step without size1", "1" . P.Settled . " exists(L:\x.log) size(L:\x.log) exists(L:\x.log.1) delete(L:\x.log.1)" . P.Turn . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded step by step without exists2", "1" . P.Settled . P.OpenX . "~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded step by step without size2", "1" . P.Settled . P.OpenX . "~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded step by step without exists3", "1" . P.Settled . P.Turn . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded step by step without delete1", "1" . P.Settled . P.Turn . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded step by step without exists4", "1" . P.Settled . P.OpenX . "~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded step by step without move1", "1" . P.Settled . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded step by step without open1", "0 wait [] [] last open |",
		"bounded step by step without write1", "0 wait [] [] last write |" . P.CutX,
		"bounded step by step without close2", "1" . P.Settled . " size(L:\x.log)",
		"bounded step by step without size3", "1" . P.Settled,
		"bounded step by step without prepare1 raising", "0 wait [] [] debts 1 last redaction |",
		"bounded step by step without SetEndOfFile1 raising", "0 wait [] [] debts 1 last debt_repair |",
		"bounded step by step without sync1 raising", "0 wait [] [] debts 1 last debt_repair |",
		"bounded step by step without close1 raising", "0 wait [] [] debts 1 last debt_repair |",
		"bounded step by step without exists1 raising", "0 wait [] [] last debt_repair |",
		"bounded step by step without size1 raising", "0 wait [] [] last debt_repair |",
		"bounded step by step without exists2 raising", "0 wait [] [] last debt_repair |",
		"bounded step by step without size2 raising", "0 wait [] [] last debt_repair |",
		"bounded step by step without exists3 raising", "0 wait [] [] last debt_repair |",
		"bounded step by step without delete1 raising", "0 wait [] [] last debt_repair |",
		"bounded step by step without exists4 raising", "0 wait [] [] last debt_repair |",
		"bounded step by step without move1 raising", "0 wait [] [] last debt_repair |",
		"bounded step by step without open1 raising", "0 wait [] [] last open |",
		"bounded step by step without write1 raising", "0 wait [] [] last write |" . P.CutX,
		"bounded step by step without close2 raising", "0 wait [] [] last flush |" . P.CutX,
		"bounded step by step without size3 raising", "0 wait [] [] last flush |",
		"bounded by the usual size", "1" . P.Settled . P.Ready . " exists(L:\x.log.1) exists(L:\x.log) size(L:\x.log) exists(L:\x.log.1)" . P.Turn . P.OpenX . "^~12345¦,0) close(L:\x.log) size(L:\x.log)",
		"bounded by wrong sizes", "0000" . P.Settled,
		"bounded by 5 bytes", "0 wait [] [] last debt_repair |" . P.Ready,
		"bounded by 4 bytes", "0 wait [] [] last debt_repair |" . P.Ready,
		"bounded, not detailed", "0" . P.Settled]
}

; The end of the program, and a reader of the last lines.
_LoggerFileStep_Ends() {
	P := LoggerFileStepPiece
	return ["end", "1 0 settles 0" . P.Settled . P.Owed . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain . P.Ready . P.WriteBad,
		"end without SetEndOfFile1", "0 {append_debts=1,append_owners=0,append_repairs=0,error_lines=1,flush_active=0,force_flush_pending=0,last_append_failure=none,main_lines=1,phase=repair} settles 0 wait [" . P.Unsent . "] [2026-01-02 10:00:00:001 [ERROR] [a] two] debts 1 last none |",
		"end without sync1", "0 {append_debts=1,append_owners=0,append_repairs=0,error_lines=1,flush_active=0,force_flush_pending=0,last_append_failure=none,main_lines=1,phase=repair} settles 0 wait [" . P.Unsent . "] [2026-01-02 10:00:00:001 [ERROR] [a] two] debts 1 last none |",
		"end without close1", "1 0 settles 0" . P.Settled . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain . P.Ready . P.WriteBad,
		"end without prepare1", "1 0 settles 0" . P.Settled . P.OpenMain . "^" . P.MainText . P.SyncMain . P.Ready . P.WriteBad,
		"end without open1", "1 0 settles 0 wait [] [] last open |" . P.Ready . P.WriteBad . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"end without write1", "1 0 settles 0 wait [] [] last write | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.WriteBad . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"end without sync2", "1 0 settles 0 wait [] [] last flush | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.WriteBad . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"end without close2", "1 0 settles 0" . P.Settled . P.Ready . P.WriteBad,
		"end without prepare2", "1 0 settles 0" . P.Settled . P.WriteBad,
		"end without open2", "1 0 settles 0 wait [] [] last open |" . P.Ready . P.WriteBad,
		"end without write2", "1 0 settles 0 wait [] [] last write | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log)" . P.Ready . P.WriteBad,
		"end without sync3", "1 0 settles 0 wait [] [] last flush | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log)" . P.Ready . P.WriteBad,
		"end without close3", "1 0 settles 0" . P.Settled,
		"end without SetEndOfFile1 raising", "0 {append_debts=1,append_owners=0,append_repairs=0,error_lines=1,flush_active=0,force_flush_pending=0,last_append_failure=none,main_lines=1,phase=repair} settles 0 wait [" . P.Unsent . "] [2026-01-02 10:00:00:001 [ERROR] [a] two] debts 1 last none |",
		"end without sync1 raising", "0 {append_debts=1,append_owners=0,append_repairs=0,error_lines=1,flush_active=0,force_flush_pending=0,last_append_failure=none,main_lines=1,phase=repair} settles 0 wait [" . P.Unsent . "] [2026-01-02 10:00:00:001 [ERROR] [a] two] debts 1 last none |",
		"end without close1 raising", "0 {append_debts=1,append_owners=0,append_repairs=0,error_lines=1,flush_active=0,force_flush_pending=0,last_append_failure=none,main_lines=1,phase=repair} settles 0 wait [" . P.Unsent . "] [2026-01-02 10:00:00:001 [ERROR] [a] two] debts 1 last none |",
		"end without prepare1 raising", "1 0 settles 0 wait [] [] last redaction |" . P.Ready . P.WriteBad . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"end without open1 raising", "1 0 settles 0 wait [] [] last open |" . P.Ready . P.WriteBad . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"end without write1 raising", "1 0 settles 0 wait [] [] last write | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.WriteBad . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"end without sync2 raising", "1 0 settles 0 wait [] [] last flush | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.WriteBad . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"end without close2 raising", "1 0 settles 0 wait [] [] last flush | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.WriteBad . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"end without prepare2 raising", "1 0 settles 0 wait [] [] last redaction |" . P.Ready . P.WriteBad,
		"end without open2 raising", "1 0 settles 0 wait [] [] last open |" . P.Ready . P.WriteBad,
		"end without write2 raising", "1 0 settles 0 wait [] [] last write | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log)" . P.Ready . P.WriteBad,
		"end without sync3 raising", "1 0 settles 0 wait [] [] last flush | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log)" . P.Ready . P.WriteBad,
		"end without close3 raising", "1 0 settles 0 wait [] [] last flush | cut L:\err_2026-01-02.log to 0 SetEndOfFile(h,Int) sync(L:\err_2026-01-02.log) close(L:\err_2026-01-02.log)" . P.Ready . P.WriteBad,
		"end with nothing", "1 0 settles 0" . P.Settled,
		"end during a flush", "0 {append_debts=0,append_owners=0,append_repairs=0,error_lines=0,flush_active=1,force_flush_pending=1,last_append_failure=none,main_lines=0,phase=repair} settles 1 wait [] [] flushing to force last none |",
		"end during an append", "0 {append_debts=0,append_owners=1,append_repairs=0,error_lines=0,flush_active=0,force_flush_pending=0,last_append_failure=none,main_lines=0,phase=repair} settles 1 wait [] [] owners 1 last none |",
		"end during a repair", "0 {append_debts=0,append_owners=0,append_repairs=1,error_lines=0,flush_active=0,force_flush_pending=0,last_append_failure=none,main_lines=0,phase=repair} settles 1 wait [] [] repairs 1 last none |",
		"end with a late line", "1 0 settles 0 wait [] [] last none info=1 |" . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain . P.Ready . P.OpenMain . "^2026-01-02 10:00:01:000 [INFO] [a] ~late¦,0)" . P.SyncMain,
		"end with lines without end", "0{append_debts=0,append_owners=0,append_repairs=0,error_lines=0,flush_active=0,force_flush_pending=0,last_append_failure=none,main_lines=1,phase=pending_debt} wait [" . P.Unsent . "] [] last none | own flush 1 own flush 1 own flush 1 own flush 1 own flush 1 own flush 1 own flush 1 own flush 1 own flush 1",
		"end, its second flush refused", "0{append_debts=0,append_owners=0,append_repairs=0,error_lines=0,flush_active=0,force_flush_pending=0,last_append_failure=none,main_lines=1,phase=successor_flush} wait [" . P.Unsent . "] [] last none |",
		"read", "1" . P.Settled . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"read without prepare1", "1" . P.Settled . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"read without open1", "1 wait [] [] last open |" . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"read without write1", "1 wait [] [] last write | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"read without sync1", "1 wait [] [] last flush | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"read without close1", "1" . P.Settled,
		"read without prepare1 raising", "1 wait [] [] last redaction |" . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"read without open1 raising", "1 wait [] [] last open |" . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"read without write1 raising", "1 wait [] [] last write | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"read without sync1 raising", "1 wait [] [] last flush | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"read without close1 raising", "1 wait [] [] last flush | cut L:\all_2026-01-02.log to 0 SetEndOfFile(h,Int)" . P.SyncMain . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"read with a late line", "1 wait [] [] last none info=1 |" . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain . P.Ready . P.OpenMain . "^2026-01-02 10:00:01:000 [INFO] [a] ~late¦,0)" . P.SyncMain,
		"read without end", "09 wait [" . P.Unsent . "] [] last none |",
		"read, its second flush refused", "02 wait [" . P.Unsent . "] [] last none |",
		"read during a flush", "0 wait [] [] flushing last none |",
		"settled", "1" . P.Settled,
		"reader", "text" . P.Settled,
		"reader refused", "text wait [] [] last open |" . P.Ready . " open(L:\all_2026-01-02.log,a-w,UTF-8-RAW)" . P.Ready . P.OpenMain . "^" . P.MainText . P.SyncMain,
		"reader who waits", "1 wait [2026-01-02 10:00:01:000 [DEBUG] [Logger] A log read waits for the flush an interrupted thread owns: attempt 2 of 3 in 3 ms.] [] flushing to force last none debug=1 | timing(logger.flush_for_read_attempts) timing(logger.flush_for_read_retry_ms) timer(bound,-3)",
		"reader who waited", "1 wait [2026-01-02 10:00:01:000 [DEBUG] [Logger] A log read waits for the flush an interrupted thread owns: attempt 3 of 3 in 3 ms.] [] flushing to force last none debug=1 | timing(logger.flush_for_read_attempts) timing(logger.flush_for_read_retry_ms) timer(bound,-3)",
		"reader who waited too much", "refused wait [] [] flushing to force last none | timing(logger.flush_for_read_attempts)",
		"reader without callbacks", "raised TypeError A log read needs its read and refusal callbacks. |",
		"reader without a refusal", "raised TypeError A log read needs its read and refusal callbacks. |",
		"reader by its ports", "1 wait [2026-01-02 10:00:01:000 [DEBUG] [Logger] A log read waits for the flush an interrupted thread owns: attempt 2 of 2 in 40 ms.] [] last none debug=1 | later 40 refused",
		"reader settled by its ports", "refused" . P.Settled,
		"leave", "0 wait [] [] last none debug=3 info=2 suppressed=1 collapsed=1 | statistics stopped" . P.Ready . P.OpenMain . '^2026-01-02 10:00:00 [INFO] [a] ~one¦2026-01-02 10:00:01:000 [INFO] [a] ~x¦2026-01-02 10:00:01:000 [INFO] [logger] ~(again) 1 identical line suppressed¦2026-01-02 10:00:01:000 [DEBUG] [a] ~y¦2026-01-02 10:00:01:000 [DEBUG] [a] ~z¦2026-01-02 10:00:01:000 [DEBUG] [a] ~(again) "y" repeated 1 more time between 2026-01-02 10:00:01:000 and 2026-01-02 10:00:01:000.¦,0)' . P.SyncMain,
		"settles a flush", "1" . P.Settled,
		"settles a repair", "1" . P.Settled,
		"settles an owner", "1" . P.Settled,
		"settles none of them", "0" . P.Settled,
		"settles nothing", "0" . P.Settled]
}

_LoggerFileStep_All() {
	Expected := _LoggerFileStep_Rules()
	Expected.Push(_LoggerFileStep_Flushes()*)
	Expected.Push(_LoggerFileStep_Appends()*)
	Expected.Push(_LoggerFileStep_Bounded()*)
	Expected.Push(_LoggerFileStep_Ends()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\events\logger_files_body.ahk"))
}
Test("logger files: a refused step loses no line and leaves no half of one (logger-files-steps)", _LoggerFileStep_All)
