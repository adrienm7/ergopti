; tests/unit/core/lifecycle/engine/steps/test_driver_start_steps.ahk

; ==============================================================================
; MODULE: A Driver That Starts
; DESCRIPTION:
; The stages of a boot timed, the process that takes over launched and owned, and the
; work handed from one driver to the next (starting_body.ahk). A line is what is given,
; then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class _DRSPiece {
	static Begun := "I<Boot timing started.> GetCurrentProcess GetProcessTimes GetSystemTimeAsFileTime I<Pre-logger initialization (including script parse + load): ~10000 ms.>"
	static Uptime := "GetCurrentProcess GetProcessTimes GetSystemTimeAsFileTime"
	static Stage := "S<Boot stage 'st'…> "
	static Done := "since(now,now) OK<Boot stage 'st' done in 7 ms.> I<Boot stage 'st' resources: "
	static Still := "wall=0.000 ms, process_cpu=0.000 ms, native_menu_wait=0.000 ms, wall_without_menu=0.000 ms.> phase(boot.stage,0.000) phase(boot.stage_cpu,0.000)"
	static First := "since(before,now) since(before,now) I<(pre-logger) s1: +7 ms (at 7 ms since process start).> I<Process CPU at first boot stamp: "
	static Second := "since(now,now) since(before,now) I<(pre-logger) s2: +7 ms (at 7 ms since process start).> I<Pre-logger phase 's2' resources: wall=2.000 ms, process_cpu="
	static Load := " I<Pre-logger initialization (including script parse + load): "
	static Bind := "if(criterion) hotkey(F1,cb,On) if()"
	static Exempt := "if(criterion) hotkey(F1,cb,On S) if()"
}

; The boot timed.
__DRS_Boot() {
	P := _DRSPiece
	return ["begin", "now now 1 | " . P.Begun,
		"begin without GetCurrentProcess1", "now now 1 | GetProcessTimes GetSystemTimeAsFileTime" . P.Load . "~10000 ms.>",
		"begin without GetProcessTimes1", "now now 1 |",
		"begin without GetSystemTimeAsFileTime1", "now now 1 |" . P.Load . "~10000 ms.>",
		"begin without GetCurrentProcess1 raising", "now now 1 |",
		"begin without GetProcessTimes1 raising", "now now 1 |",
		"begin without GetSystemTimeAsFileTime1 raising", "now now 1 |",
		"begin twice", "raised Error BootProfile_Begin() called twice — boot has a single owner. | " . P.Begun,
		"begin before the process", "now now 1 | I<Boot timing started.> " . P.Uptime . P.Load . "~0 ms.>",
		"begin at once", "now now 1 | I<Boot timing started.> " . P.Uptime . P.Load . "~0 ms.>",
		"stamps", "0 | " . P.Begun . " " . P.First . "1.000 ms.> " . P.Second . "2.500 ms.> since(now,now) since(before,now) I<(pre-logger) s3: +7 ms (at 7 ms since process start).> I<Pre-logger phase 's3' resources: wall=2.000 ms, process_cpu=0.500 ms.>",
		"stamps without the time of the process", "0 | I<Boot timing started.> GetCurrentProcess GetProcessTimes since(now,now) since(now,now) I<(pre-logger) s1: +7 ms (at 7 ms since process start).> I<Process CPU at first boot stamp: 1.000 ms.> since(now,now) since(now,now) I<(pre-logger) s2: +7 ms (at 7 ms since process start).> I<Pre-logger phase 's2' resources: wall=2.000 ms, process_cpu=1.000 ms.>",
		"stamps of an old process", "0 | I<Boot timing started.> " . P.Uptime . P.Load . "~70000 ms.> since(long ago,now) since(long ago,now) I<(pre-logger) s1: +7 ms (at 7 ms since process start).> I<Process CPU at first boot stamp: 1.000 ms.>",
		"stamps without processor", "0 | " . P.Begun . " " . P.First . "unknown ms.> " . P.Second . "unknown ms.>",
		"stamps, processor lost", "0 | " . P.Begun . " " . P.First . "1.000 ms.> " . P.Second . "unknown ms.>",
		"stamps, processor found", "0 | " . P.Begun . " " . P.First . "unknown ms.> " . P.Second . "unknown ms.>",
		"stamps at zero", "0 | " . P.Begun . " " . P.First . "0.000 ms.> " . P.Second . "0.000 ms.>",
		"stamps before a process known at zero", "told | since(now,now) since(now,now) I<(pre-logger) s: +7 ms (at 7 ms since process start).> I<Process CPU at first boot stamp: 10.250 ms.>",
		"stamps too many", "64 |",
		"stamps as many as may be", "64 |",
		"stamps none", "told |",
		"mark", "now now 0 | since(now,now) since(now,now) I<m: +7 ms (total 7 ms).>",
		"mark once begun", "now now 1 | " . P.Begun . " since(now,now) since(now,now) I<m: +7 ms (total 7 ms).>",
		"mark long after", "long ago now 0 | since(before,now) since(long ago,now) I<m: +7 ms (total 7 ms).>",
		"boot time", "10000 | " . P.Uptime,
		"boot time without GetCurrentProcess1", "10000 | GetProcessTimes GetSystemTimeAsFileTime",
		"boot time without GetProcessTimes1", "7 | since(never,now)",
		"boot time without GetSystemTimeAsFileTime1", "10000 |",
		"boot time without GetCurrentProcess1 raising", "raised Error no GetCurrentProcess1 |",
		"boot time without GetProcessTimes1 raising", "raised Error no GetProcessTimes1 |",
		"boot time without GetSystemTimeAsFileTime1 raising", "raised Error no GetSystemTimeAsFileTime1 |",
		"boot time of a process to come", "7 | " . P.Uptime . " since(never,now)",
		"boot time at once", "0 | " . P.Uptime,
		"completed", "-1 5 5 |",
		"completed at once", "0 0 |",
		"completed twice", "raised Error BootProfile_CompletedBootMs() recorded twice — boot completes once. |",
		"completed, forgotten", "-1 |"]
}

; Its stages and its menus.
__DRS_Stages() {
	P := _DRSPiece
	return ["stage", "st=7 open '' | " . P.Stage . P.Done . "wall=5.250 ms, process_cpu=1.000 ms, native_menu_wait=0.000 ms, wall_without_menu=5.250 ms.> phase(boot.stage,5.250) phase(boot.stage_cpu,1.000)",
		"stage told", "st=7 open '' | " . P.Stage . "since(now,now) OK<Boot stage 'st' done in 7 ms: 3 files.> I<Boot stage 'st' resources: " . P.Still,
		"stage never open", "- | E<Boot stage 'st' closed without being opened.>",
		"stage without processor", "st=7 open '' | " . P.Stage . P.Done . "wall=5.000 ms, process_cpu=unknown ms, native_menu_wait=0.000 ms, wall_without_menu=5.000 ms.> phase(boot.stage,5.000)",
		"stage whose processor is found", "st=7 open '' | " . P.Stage . P.Done . "wall=5.000 ms, process_cpu=unknown ms, native_menu_wait=0.000 ms, wall_without_menu=5.000 ms.> phase(boot.stage,5.000)",
		"stage at zero", "st=7 open '' | " . P.Stage . P.Done . P.Still,
		"stage beside a menu", "st=7 open '' | " . P.Stage . P.Done . "wall=6.500 ms, process_cpu=3.000 ms, native_menu_wait=3.500 ms, wall_without_menu=3.000 ms.> phase(boot.stage,6.500) phase(boot.stage_cpu,3.000)",
		"stage after a menu", "st=7 open '' | " . P.Stage . P.Done . "wall=2.000 ms, process_cpu=1.000 ms, native_menu_wait=0.000 ms, wall_without_menu=2.000 ms.> phase(boot.stage,2.000) phase(boot.stage_cpu,1.000)",
		"stage in a menu", "st=7 open '' | " . P.Stage . P.Done . "wall=2.000 ms, process_cpu=1.000 ms, native_menu_wait=2.000 ms, wall_without_menu=0.000 ms.> phase(boot.stage,2.000) phase(boot.stage_cpu,1.000)",
		"stage shorter than its menu", "st=7 open '' | " . P.Stage . P.Done . "wall=1.000 ms, process_cpu=1.000 ms, native_menu_wait=50.000 ms, wall_without_menu=0.000 ms.> phase(boot.stage,1.000) phase(boot.stage_cpu,1.000)",
		"stage whose menu is gone", "st=7 open '' | " . P.Stage . P.Done . P.Still,
		"steps", "st=7 open '' | " . P.Stage . "I<Boot stage 'st' step 'a': wall=1.000 ms, process_cpu=1.000 ms.> I<Boot stage 'st' step 'b': wall=2.000 ms, process_cpu=2.000 ms.> " . P.Done . "wall=3.000 ms, process_cpu=3.000 ms, native_menu_wait=0.000 ms, wall_without_menu=3.000 ms.> phase(boot.stage,3.000) phase(boot.stage_cpu,3.000)",
		"steps of a stage never open", "raised Error Boot stage 'st' is not open; its step 'a' cannot be timed. |",
		"steps without processor", "st=7 open '' | " . P.Stage . "I<Boot stage 'st' step 'a': wall=1.000 ms, process_cpu=unknown ms.> I<Boot stage 'st' step 'b': wall=1.000 ms, process_cpu=unknown ms.> " . P.Done . "wall=2.000 ms, process_cpu=unknown ms, native_menu_wait=0.000 ms, wall_without_menu=2.000 ms.> phase(boot.stage,2.000)",
		"steps, processor found", "st=7 open '' | " . P.Stage . "I<Boot stage 'st' step 'a': wall=1.000 ms, process_cpu=unknown ms.> I<Boot stage 'st' step 'b': wall=0.000 ms, process_cpu=unknown ms.> " . P.Done . "wall=1.000 ms, process_cpu=-8.250 ms, native_menu_wait=0.000 ms, wall_without_menu=1.000 ms.> phase(boot.stage,1.000) phase(boot.stage_cpu,-8.250)",
		"steps at zero", "st=7 open '' | " . P.Stage . "I<Boot stage 'st' step 'a': wall=0.000 ms, process_cpu=0.000 ms.> " . P.Done . P.Still,
		"steps of a stage begun again", "st=7 st=7 open '' | " . P.Stage . "I<Boot stage 'st' step 'a': wall=1.000 ms, process_cpu=1.000 ms.> " . P.Done . "wall=1.000 ms, process_cpu=1.000 ms, native_menu_wait=0.000 ms, wall_without_menu=1.000 ms.> phase(boot.stage,1.000) phase(boot.stage_cpu,1.000) " . P.Stage . "I<Boot stage 'st' step 'a': wall=1.000 ms, process_cpu=1.000 ms.> " . P.Done . "wall=1.000 ms, process_cpu=1.000 ms, native_menu_wait=0.000 ms, wall_without_menu=1.000 ms.> phase(boot.stage,1.000) phase(boot.stage_cpu,1.000)",
		"stages", "b b, c then c summary st=7 b_b=7 | " . P.Stage . P.Done . P.Still . " S<Boot stage 'b b'…> S<Boot stage 'c'…> since(now,now) OK<Boot stage 'b b' done in 7 ms.> I<Boot stage 'b b' resources: " . P.Still,
		"stages of a menu", "menu_rowx=7 Menu_row_x=7 | S<Boot stage 'menu row x'…> since(now,now) OK<Boot stage 'menu row x' done in 7 ms.> I<Boot stage 'menu row x' resources: " . P.Still . " S<Boot stage 'menu rowx'…> since(now,now) OK<Boot stage 'menu rowx' done in 7 ms.> I<Boot stage 'menu rowx' resources: " . P.Still . " S<Boot stage 'Menu row x'…> since(now,now) OK<Boot stage 'Menu row x' done in 7 ms.> I<Boot stage 'Menu row x' resources: " . P.Still . " S<Boot stage 'menu row '…> since(now,now) OK<Boot stage 'menu row ' done in 7 ms.> I<Boot stage 'menu row ' resources: " . P.Still,
		"no stage", "- |",
		"stage given up", "- | " . P.Stage . "since(now,now) W<Boot stage 'st' did not complete after 7 ms: why.>",
		"stage given up, never open", "told | since(now,now) W<Boot stage 'st' did not complete after 7 ms: why.>",
		"menu", "7.0 |",
		"menu open", "8.0 |",
		"menu twice", "raised Error Native menu wait already active |",
		"menu never open", "raised Error Native menu wait is not active |",
		"menu clock", "0000 |"]
}

; The process that takes over.
__DRS_Heir() {
	return ["command, compiled", '"s.exe" /restart /ErrorStdOut |',
		"command, compiled beside", '"s.exe" /force /ErrorStdOut |',
		"command, source", '"a.exe" /restart /ErrorStdOut "s.ahk" |',
		"command, source beside", '"a.exe" /force /ErrorStdOut "s.ahk" |',
		"launch", "{handle=h pid=55} | run(t,d,o) open(55,1052673)",
		"launch without run1", "raised Error The reload successor started without a process id. |",
		"launch without open1", "raised OSError " . OSError(5).Message . " at OpenProcess [The reload successor pid 55 could not be owned] | kill(55)",
		"launch without run1 raising", "raised Error no run1 |",
		"launch without open1 raising", "raised Error no open1 |",
		"launch plain", "{handle=h pid=55} | run(t,d,) open(55,1052673)",
		"launch of a word", "raised Error The reload successor started without a process id. | run(t,d,)",
		"launch of one", "{handle=h pid=1} | run(t,d,) open(1,1052673)",
		"launch below nothing", "raised Error The reload successor started without a process id. | run(t,d,)",
		"port", "{alive=ReloadSuccessorAlive arm=TimerArmOneShotMs close=ReloadSuccessorClose now=_ReloadSuccessorNow terminate=ReloadSuccessorTerminate} |",
		"clock", "now |",
		"alive", "1 | wait(h,0)",
		"alive without wait1", "0 | code(h)",
		"alive without wait1 raising", "raised Error no wait1 |",
		"alive, wait broken", "raised OSError " . OSError(6).Message . " at WaitForSingleObject [The reload successor handle could not be waited on] | wait(h,0)",
		"alive no more", "0{exit_code=3 handle=h}0 | wait(h,0) code(h) wait(h,0)",
		"alive once closed", "0 |",
		"alive once badly closed", "raised Error The reload successor handle close remains unacknowledged. |",
		"alive once closed, refused", "raised Error The reload successor handle close remains unacknowledged. |",
		"end", "1 | end(h)",
		"end without end1", "0 |",
		"end without end1 raising", "raised Error no end1 |",
		"end once closed", "raised Error A reload successor handle cannot be used after native close was attempted. |",
		"close", "1 {close_acknowledged=1 close_attempted=1 handle=0} | close(h)",
		"close without close1", "0 {close_acknowledged=0 close_attempted=1 handle=h} |",
		"close without close1 raising", "raised Error no close1 |",
		"close without close1 answering Integer 2", "0 {close_acknowledged=0 close_attempted=1 handle=h} |",
		"close without close1 answering String 1", "0 {close_acknowledged=0 close_attempted=1 handle=h} |",
		"close twice", "11 | close(h)",
		"close again, refused", "0 {close_attempted=1 handle=h} |",
		"close again, granted", "1 {close_acknowledged=1 close_attempted=1 handle=h} |"]
}

; The work handed over.
__DRS_Hand() {
	P := _DRSPiece
	return ["hand over nothing", "preparing '' owners 0 done 0 keys 0 |",
		"hand over", "- - - - 1 done 'write' owners 0 done 1 keys 0 | asked(write) start work start keys start more",
		"hand over without asked1", "- - - - 1 done 'write' owners 0 done 1 keys 0 | start work start keys start more",
		"hand over without start work1", "- - - - 1 done 'write' owners 0 done 1 keys 0 | start keys start more",
		"hand over without start keys1", "- - - - 1 done 'write' owners 0 done 1 keys 0 | start more",
		"hand over without start more1", "- - - - 1 done 'write' owners 0 done 1 keys 0 |",
		"hand over without asked1 raising", "raised Error no asked1 |",
		"hand over without start work1 raising", "raised Error no start work1 |",
		"hand over without start keys1 raising", "raised Error no start keys1 |",
		"hand over without start more1 raising", "raised Error no start more1 |",
		"hand over the keys", "- - - - 1 keys 'typed' owners 2 done 0 keys 1 | asked(typed) start keys",
		"hand over the keys without asked1", "- - - - 1 keys 'typed' owners 2 done 0 keys 1 | start keys",
		"hand over the keys without start keys1", "- - - - 1 keys 'typed' owners 2 done 0 keys 1 |",
		"hand over the keys without asked1 raising", "raised Error no asked1 |",
		"hand over the keys without start keys1 raising", "raised Error no start keys1 |",
		"hand over the keys then the rest", "- - - - 1 1 done 'typed' owners 0 done 1 keys 0 | asked(typed) start keys start work start more",
		"hand over twice", "- - 1 0 0 done 'write' owners 0 done 1 keys 0 | asked(write) start work",
		"hand over the keys twice", "- - 1 0 keys 'typed' owners 0 done 0 keys 1 | asked(typed) start keys",
		"hand over unprepared", "- 1 done 'write' owners 0 done 1 keys 0 | start work",
		"prepare too late", "raised Error The boot has already taken over: it cannot be prepared. |",
		"prepare after the keys", "raised Error The boot has already taken over: it cannot be prepared. |",
		"own once done", "1 - - done 'write' owners 0 done 1 keys 0 | start work start keys",
		"own after the keys", "1 - - keys 'typed' owners 1 done 0 keys 1 | start keys",
		"own while handed over", "- - 1 done 'write' owners 0 done 1 keys 0 | asked(write) nested start work",
		"take over while asked", "- 1 done 'write' owners 0 done 1 keys 0 | asked 00",
		"take over while the keys are asked", "- 1 keys 'typed' owners 0 done 0 keys 1 | asked 00",
		"bind", "- preparing '' owners 1 done 0 keys 0 | " . P.Bind,
		"bind without hotkey1", "- preparing '' owners 1 done 0 keys 0 | if()",
		"bind without hotkey1 raising", "raised Error no hotkey1 | if()",
		"bind, then the keys", "- 1 keys 'typed' owners 0 done 0 keys 1 | " . P.Bind . " " . P.Exempt,
		"bind, then the keys without hotkey1", "- 1 keys 'typed' owners 0 done 0 keys 1 | if() " . P.Exempt,
		"bind, then the keys without hotkey2", "- 1 keys 'typed' owners 0 done 0 keys 1 | if()",
		"bind, then the keys without hotkey1 raising", "raised Error no hotkey1 | if()",
		"bind, then the keys without hotkey2 raising", "raised Error no hotkey2 | if()",
		"bind, then all", "- 1 done 'write' owners 0 done 1 keys 0 | " . P.Bind . " " . P.Exempt,
		"bind once done", "1 - done 'write' owners 0 done 1 keys 0 | " . P.Exempt,
		"bind after the keys", "1 - keys 'typed' owners 0 done 0 keys 1 | " . P.Exempt,
		"this boot", "10 | asked(a write to C:\f) start work"]
}

__DRS_All() {
	Expected := __DRS_Boot()
	Expected.Push(__DRS_Stages()*)
	Expected.Push(__DRS_Heir()*)
	Expected.Push(__DRS_Hand()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\lifecycle\starting_body.ahk"))
}
Test("driver start: each stage is timed once, the next process has one owner and the work changes hands once (driver-start)", __DRS_All)
