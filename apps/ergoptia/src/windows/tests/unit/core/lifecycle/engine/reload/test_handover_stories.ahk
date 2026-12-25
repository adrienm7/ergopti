; tests/unit/core/lifecycle/engine/reload/test_handover_stories.ahk

; ==============================================================================
; MODULE: Prepared Reload Stories
; DESCRIPTION:
; The driver that offers its keys and the one that asks for them, over stand-ins of
; the system and of the keyboard's owners (reload_handover_body.ahk): what is
; released and in which order, and which doubt ends in an ordinary reload. A line
; is the answer, then the calls after the faulty one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class HandoverStoryPiece {
	static Ordinary := " I<This reload replaces the driver without preparing the next one: "
	static Asks := " I<The prepared driver asks for the keys: ready.> process(12,100000) open(Local\AppKeysReleased-12-34) ask(34)"
	static Closed := " close(21) close(12)"
	static Stopped := " guard-stop watcher-stop dispatcher-stop answer navigation-stop(0,1) remove"
	static Taken := " keep window answer sleep(-1) answer sleep(-1) answer sleep(-1)"
	static Parsed := " parsed(SCRIPT\_generated\personal_shortcuts.ahk,555) parsed(C:\cfg\autohotkey\personal_shortcuts.ahk,555) folder(C:\cfg but C:\cfg\metrics,D:\logs)"
}

; The driver that runs: the offer and the release.
_HandoverStory_Previous() {
	P := HandoverStoryPiece
	return ["offer", "ME|Local\AppKeysReleased-PID-TICK holds 11 | settle(B) event(Local\AppKeysReleased-PID-TICK)",
		"offer without settle1", " holds 0 |" . P.Ordinary . "a configuration save could not be settled.>",
		"offer without event1", "ME|Local\AppKeysReleased-PID-TICK holds 0 |",
		"offer without settle1 raising", "raised Error no settle1 |",
		"offer without event1 raising", " holds 0 |" . P.Ordinary . "no event1.>",
		"offer again", "ME|Local\AppKeysReleased-PID-TICK holds 11 | settle(B) close(9) event(Local\AppKeysReleased-PID-TICK)",
		"offer again refused", " holds 0 | settle(B) close(9) event(Local\AppKeysReleased-PID-TICK)" . P.Ordinary . "no room.>",
		"offer while paused", " holds 0 |" . P.Ordinary . "the driver is paused.>",
		"offer not set", " holds 0 |",
		"offer unsettled", " holds 0 | settle(B)" . P.Ordinary . "a configuration save could not be settled.>",
		"offer half settled", " holds 0 | settle(B)" . P.Ordinary . "a configuration save could not be settled.>",
		"offer by the setting", "ME|Local\AppKeysReleased-PID-TICK holds 11 | settle(B) event(Local\AppKeysReleased-PID-TICK)",
		"release", "1 | guard-stop watcher-stop dispatcher-stop remove navigation-stop(0,1) signal(11) I<Keys released to the prepared driver (signaled=true).>",
		"release of nothing", "0 |",
		"release with a hook left", "1 | guard-stop watcher-stop dispatcher-stop remove navigation-stop(0,1) W<The previous driver's keyboard hook could not be removed; the first keys may wait for it.> signal(11) I<Keys released to the prepared driver (signaled=true).>",
		"release not signaled", "0 | guard-stop watcher-stop dispatcher-stop remove navigation-stop(0,1) signal(11) I<Keys released to the prepared driver (signaled=false).>"]
}

; The driver that boots: the offer it takes and the files it keeps.
_HandoverStory_Next() {
	P := HandoverStoryPiece
	return ["take", "1 <> 12,34,Local\AppKeysReleased-12-34 |" . P.Taken,
		"take nothing", "0 <> 0 |",
		"take a longest offer", "1 <> 1234567890,1234567890123456789,Local\AppKeysReleased-12-34 |" . P.Taken,
		"take 1 unfit", "0 <> 0 |",
		"take 2 unfit", "0 <> 0 |",
		"take 3 unfit", "0 <> 0 |",
		"take 4 unfit", "0 <> 0 |",
		"take 5 unfit", "0 <> 0 |",
		"take 6 unfit", "0 <> 0 |",
		"take 7 unfit", "0 <> 0 |",
		"take 8 unfit", "0 <> 0 |",
		"take 9 unfit", "0 <> 0 |",
		"keep the locator", "1 | file(C:\paths.toml)",
		"keep the locator of nothing", "0 |",
		"keep the files", "2 |" . P.Parsed,
		"keep the files of nothing", "0 |",
		"keep too many files", "1 |" . P.Parsed . " take-over(too many)"]
}

; The keys asked for, and what replaces a preparation that failed.
_HandoverStory_Asks() {
	P := HandoverStoryPiece
	return ["ask", "asked 1 <> |" . P.Asks . " wait(12,0) wait(21,0) serve(12,21,200) wait(12,0)" . P.Closed . " change change I<The previous driver released its keys after N ms.>",
		"ask, ended", "asked 1 <> |" . P.Asks . " wait(12,0) wait(21,0)" . P.Closed . " change change I<The previous driver ended after N ms.>",
		"ask, never answered", "raised the program ended <> |" . P.Asks . " (again and again) wait(12,0) wait(21,0)" . P.Closed . " change change stamp(4000) launch(0,1,1,1,1,the previous driver did not release its keys in 200 ms) exit(0)",
		"ask, no process", "asked 1 <> |" . P.Asks . " wait(12,0) close(0) close(12) change change I<The previous driver ended after N ms.>",
		"ask, first file changed", "raised the program ended <> |" . P.Asks . " wait(12,0)" . P.Closed . " change stamp(4000) launch(0,1,1,1,1,a changed) exit(0)",
		"ask, second file changed", "raised the program ended <> |" . P.Asks . " wait(12,0)" . P.Closed . " change change stamp(4000) launch(0,1,1,1,1,b changed) exit(0)",
		"ask, both changed", "raised the program ended <> |" . P.Asks . " wait(12,0)" . P.Closed . " change stamp(4000) launch(0,1,1,1,1,a changed) exit(0)",
		"ask, no file kept", "asked 1 <> |" . P.Asks . " wait(12,0)" . P.Closed . " I<The previous driver released its keys after N ms.>",
		"ask, window lost", "raised no window <> |" . P.Asks . P.Closed,
		"await the end of the time", "<> | pause",
		"await a release", "<released> | pause",
		"await an end", "<ended> | pause",
		"report", "<> | W<The prepared reload started again as an ordinary one: a reason.>",
		"report nothing", "<> |",
		"launch raised", "raised Error no launch | launch",
		"after it", "<> |"]
}

_HandoverStory_All() {
	Expected := _HandoverStory_Previous()
	Expected.Push(_HandoverStory_Next()*)
	Expected.Push(_HandoverStory_Asks()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\lifecycle\reload_handover_body.ahk"))
}
Test("prepared reload: the keys are released in order, and every doubt starts an ordinary one (reload-handover-stories)", _HandoverStory_All)
