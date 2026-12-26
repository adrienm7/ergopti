; tests/unit/core/lifecycle/engine/steps/test_waiting_steps.ahk

; ==============================================================================
; MODULE: What A Reload Waits For And Compares
; DESCRIPTION:
; A reload queued behind a write, the files a prepared driver read compared with those
; of now, the window without hotkeys and a time against its budget (waiting_body.ahk).
; A line is what is given and what is kept, then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk
#Include %A_LineFile%\..\..\..\..\..\..\unit\core\fs\scratch_folder.ahk

; Texts several lines share.
class waitingPiece {
	static Deferred := "I<Reload deferred: a configuration write is in progress; it runs when that write ends.>"
	static Unscheduled := "E<The deferred reload could not be scheduled: "
	static Callable := "raised TypeError A deferred reload needs a callable retry."
	static TooBig := "<the files to compare hold more than "
	static Clean := " refused <> stale <> folders "
	static Window := "raised Error The boot hotkey window is "
	static Code := "raised ValueError PerfBudget_Report: the measure must be a closed code, got "
	static Elapsed := "raised ValueError PerfBudget_Report: ElapsedMs must be a nonnegative number"
	static Budget := "raised ValueError PerfBudget_Report: BudgetMs must be positive"
}

; A reload queued behind a write.
_waiting_Queue() {
	P := waitingPiece
	return ["deferral at first", " armed 0 attempts 0 |",
		"queue armed 0 after 0", "1 armed 1 attempts 1 | " . P.Deferred . " arm(bound,100)",
		"queue armed 0 after 0 without arm1", "1 armed 1 attempts 1 |",
		"queue armed 0 after 0 without arm1 raising", "0 armed 0 attempts 0 | " . P.Unscheduled . "no arm1.>",
		"queue armed 0 after 1", "1 armed 1 attempts 2 | arm(bound,100)",
		"queue armed 0 after 1 without arm1", "1 armed 1 attempts 2 |",
		"queue armed 0 after 1 without arm1 raising", "0 armed 0 attempts 0 | " . P.Unscheduled . "no arm1.>",
		"queue armed 0 after 99", "1 armed 1 attempts 100 | arm(bound,100)",
		"queue armed 0 after 99 without arm1", "1 armed 1 attempts 100 |",
		"queue armed 0 after 99 without arm1 raising", "0 armed 0 attempts 0 | " . P.Unscheduled . "no arm1.>",
		"queue armed 0 after 100", "0 armed 0 attempts 0 |",
		"queue armed 0 after 101", "0 armed 0 attempts 0 |",
		"queue armed 1 after 0", "1 armed 1 attempts 0 |",
		"queue armed 1 after 100", "1 armed 1 attempts 100 |",
		"queue by its own timer", "1 armed 1 attempts 1 | " . P.Deferred . " own(100)",
		"queue without a retry", P.Callable . " |",
		"queue without a retry while armed", P.Callable . " |",
		"fire", "armed 0 attempts 1 | " . P.Deferred . " retry",
		"fire without retry1", "armed 0 attempts 1 |",
		"fire without retry1 raising", "armed 0 attempts 0 | " . P.Unscheduled . "no retry1.>",
		"fire by a timer that tells more", "armed 0 attempts 1 | " . P.Deferred . " retry",
		"settle", "armed 1 attempts 0 | arm(bound,100)"]
}

; The files kept, and the first difference.
_waiting_Files() {
	P := waitingPiece
	return ["prepared, usual size", "held 0 of 8388608" . P.Clean . "0 kept |",
		"file", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <> | exists(a4.txt) read(a4.txt) exists(a4.txt) holds(a4.txt,4)",
		"file without exists1", "held 0 of 9" . P.Clean . "0 kept a4.txt=0 change <a changed file: a4.txt> | exists(a4.txt)",
		"file without read1", "held 0 of 9" . P.Clean . "0 kept a4.txt=0 change <a changed file: a4.txt> | exists(a4.txt)",
		"file without exists2", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <a changed file: a4.txt> |",
		"file without holds1", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <a changed file: a4.txt> |",
		"file without exists1 raising", "held 0 of 9 refused <unreadable (no exists1): a4.txt> stale <> folders 0 kept change <> |",
		"file without read1 raising", "held 0 of 9 refused <unreadable (no read1): a4.txt> stale <> folders 0 kept change <> |",
		"file without exists2 raising", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <unreadable since (no exists2): a4.txt> |",
		"file without holds1 raising", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <unreadable since (no holds1): a4.txt> |",
		"file gone", "held 0 of 9" . P.Clean . "0 kept gone4.txt=0 change <> | exists(gone4.txt) exists(gone4.txt)",
		"file gone without exists1", "held 0 of 9" . P.Clean . "0 kept gone4.txt=0 change <> | exists(gone4.txt)",
		"file gone without exists2", "held 0 of 9" . P.Clean . "0 kept gone4.txt=0 change <> |",
		"file gone without exists1 raising", "held 0 of 9 refused <unreadable (no exists1): gone4.txt> stale <> folders 0 kept change <> |",
		"file gone without exists2 raising", "held 0 of 9" . P.Clean . "0 kept gone4.txt=0 change <unreadable since (no exists2): gone4.txt> |",
		"file twice by another case", "held 8 of 20" . P.Clean . "0 kept a4.txt=4 change <> | exists(a4.txt) read(a4.txt) exists(A4.TXT) read(A4.TXT) exists(a4.txt) holds(a4.txt,4)",
		"files that fit", "held 9 of 9" . P.Clean . "0 kept a4.txt=4 b5.txt=5 change <> | exists(a4.txt) read(a4.txt) exists(b5.txt) read(b5.txt) exists(a4.txt) holds(a4.txt,4) exists(b5.txt) holds(b5.txt,5)",
		"files too big", "held 10 of 9 refused " . P.TooBig . "9 bytes> stale <> folders 0 kept a4.txt=4 change <> | exists(a4.txt) read(a4.txt) exists(b6.txt) read(b6.txt) exists(a4.txt) holds(a4.txt,4)",
		"files after one unreadable", "held 0 of 9 refused <unreadable (locked): a4.txt> stale <> folders 0 kept change <> | exists(a4.txt) read(a4.txt)",
		"file come since", "held 0 of 9" . P.Clean . "0 kept gone1.txt=0 change <a changed file: gone1.txt> | exists(gone1.txt) exists(gone1.txt)",
		"file kept since", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <a changed file: a4.txt> | exists(a4.txt) read(a4.txt) exists(a4.txt)",
		"parsed at 99", "held 4 of 9 refused <> stale <changed while this process loaded it: a4.txt> folders 0 kept a4.txt=4 change <changed while this process loaded it: a4.txt> | exists(a4.txt) read(a4.txt) written(a4.txt)",
		"parsed at 100", "held 4 of 9 refused <> stale <changed while this process loaded it: a4.txt> folders 0 kept a4.txt=4 change <changed while this process loaded it: a4.txt> | exists(a4.txt) read(a4.txt) written(a4.txt)",
		"parsed at 101", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <> | exists(a4.txt) read(a4.txt) written(a4.txt) exists(a4.txt) holds(a4.txt,4)",
		"parsed", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <> | exists(a4.txt) read(a4.txt) written(a4.txt) exists(a4.txt) holds(a4.txt,4)",
		"parsed without exists1", "held 0 of 9" . P.Clean . "0 kept a4.txt=0 change <a changed file: a4.txt> | exists(a4.txt)",
		"parsed without read1", "held 0 of 9" . P.Clean . "0 kept a4.txt=0 change <a changed file: a4.txt> | exists(a4.txt)",
		"parsed without written1", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <> | exists(a4.txt) holds(a4.txt,4)",
		"parsed without exists2", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <a changed file: a4.txt> |",
		"parsed without holds1", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <a changed file: a4.txt> |",
		"parsed without exists1 raising", "held 0 of 9 refused <unreadable (no exists1): a4.txt> stale <unreadable (no exists1): a4.txt> folders 0 kept change <unreadable (no exists1): a4.txt> |",
		"parsed without read1 raising", "held 0 of 9 refused <unreadable (no read1): a4.txt> stale <unreadable (no read1): a4.txt> folders 0 kept change <unreadable (no read1): a4.txt> |",
		"parsed without written1 raising", "raised Error no written1 |",
		"parsed without exists2 raising", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <unreadable since (no exists2): a4.txt> |",
		"parsed without holds1 raising", "held 4 of 9" . P.Clean . "0 kept a4.txt=4 change <unreadable since (no holds1): a4.txt> |",
		"parsed and gone", "held 0 of 9" . P.Clean . "0 kept gone4.txt=0 change <> | exists(gone4.txt) exists(gone4.txt)",
		"parsed and too big", "held 10 of 9 refused " . P.TooBig . "9 bytes> stale " . P.TooBig . "9 bytes> folders 0 kept change " . P.TooBig . "9 bytes> | exists(a10.txt) read(a10.txt)",
		"folder", "held 10 of 99" . P.Clean . "1 kept HOME\Kept\1.txt=1 HOME\Kept\Deep\2.txt=2 HOME\Kept\Logs2\4.txt=4 HOME\Kept\Logs\3.txt=3 change <> | exists(HOME\Kept\1.txt) read(HOME\Kept\1.txt) exists(HOME\Kept\Deep\2.txt) read(HOME\Kept\Deep\2.txt) exists(HOME\Kept\Logs2\4.txt) read(HOME\Kept\Logs2\4.txt) exists(HOME\Kept\Logs\3.txt) read(HOME\Kept\Logs\3.txt) exists(HOME\Kept\1.txt) holds(HOME\Kept\1.txt,1) exists(HOME\Kept\Deep\2.txt) holds(HOME\Kept\Deep\2.txt,2) exists(HOME\Kept\Logs2\4.txt) holds(HOME\Kept\Logs2\4.txt,4) exists(HOME\Kept\Logs\3.txt) holds(HOME\Kept\Logs\3.txt,3)",
		"folder without another", "held 7 of 99" . P.Clean . "1 kept HOME\Kept\1.txt=1 HOME\Kept\Deep\2.txt=2 HOME\Kept\Logs2\4.txt=4 change <> | exists(HOME\Kept\1.txt) read(HOME\Kept\1.txt) exists(HOME\Kept\Deep\2.txt) read(HOME\Kept\Deep\2.txt) exists(HOME\Kept\Logs2\4.txt) read(HOME\Kept\Logs2\4.txt) exists(HOME\Kept\1.txt) holds(HOME\Kept\1.txt,1) exists(HOME\Kept\Deep\2.txt) holds(HOME\Kept\Deep\2.txt,2) exists(HOME\Kept\Logs2\4.txt) holds(HOME\Kept\Logs2\4.txt,4)",
		"folder without another, spelled otherwise", "held 7 of 99" . P.Clean . "1 kept HOME\Kept\1.txt=1 HOME\Kept\Deep\2.txt=2 HOME\Kept\Logs2\4.txt=4 change <> | exists(HOME\Kept\1.txt) read(HOME\Kept\1.txt) exists(HOME\Kept\Deep\2.txt) read(HOME\Kept\Deep\2.txt) exists(HOME\Kept\Logs2\4.txt) read(HOME\Kept\Logs2\4.txt) exists(HOME\Kept\1.txt) holds(HOME\Kept\1.txt,1) exists(HOME\Kept\Deep\2.txt) holds(HOME\Kept\Deep\2.txt,2) exists(HOME\Kept\Logs2\4.txt) holds(HOME\Kept\Logs2\4.txt,4)",
		"folder that fits", "held 10 of 10" . P.Clean . "1 kept HOME\Kept\1.txt=1 HOME\Kept\Deep\2.txt=2 HOME\Kept\Logs2\4.txt=4 HOME\Kept\Logs\3.txt=3 change <> | exists(HOME\Kept\1.txt) read(HOME\Kept\1.txt) exists(HOME\Kept\Deep\2.txt) read(HOME\Kept\Deep\2.txt) exists(HOME\Kept\Logs2\4.txt) read(HOME\Kept\Logs2\4.txt) exists(HOME\Kept\Logs\3.txt) read(HOME\Kept\Logs\3.txt) exists(HOME\Kept\1.txt) holds(HOME\Kept\1.txt,1) exists(HOME\Kept\Deep\2.txt) holds(HOME\Kept\Deep\2.txt,2) exists(HOME\Kept\Logs2\4.txt) holds(HOME\Kept\Logs2\4.txt,4) exists(HOME\Kept\Logs\3.txt) holds(HOME\Kept\Logs\3.txt,3)",
		"folder too big", "held 7 of 9 refused " . P.TooBig . "9 bytes> stale <> folders 1 kept HOME\Kept\1.txt=1 HOME\Kept\Deep\2.txt=2 HOME\Kept\Logs2\4.txt=4 change <a new file: HOME\Kept\Logs\3.txt> | exists(HOME\Kept\1.txt) read(HOME\Kept\1.txt) exists(HOME\Kept\Deep\2.txt) read(HOME\Kept\Deep\2.txt) exists(HOME\Kept\Logs2\4.txt) read(HOME\Kept\Logs2\4.txt)",
		"folder too big at once", "held 0 of 0 refused " . P.TooBig . "0 bytes> stale <> folders 1 kept change <a new file: HOME\Kept\1.txt> |",
		"folder of files unreadable", "held 1 of 99 refused <unreadable (locked): HOME\Kept\Deep\2.txt> stale <> folders 1 kept HOME\Kept\1.txt=1 change <a new file: HOME\Kept\Deep\2.txt> | exists(HOME\Kept\1.txt) read(HOME\Kept\1.txt) exists(HOME\Kept\Deep\2.txt) read(HOME\Kept\Deep\2.txt)",
		"folder with a new file", "a new file: HOME\Kept\Deep\5.txt |",
		"folder with a new file skipped", " | exists(HOME\Kept\1.txt) holds(HOME\Kept\1.txt,1) exists(HOME\Kept\Deep\2.txt) holds(HOME\Kept\Deep\2.txt,2) exists(HOME\Kept\Deep\5.txt) holds(HOME\Kept\Deep\5.txt,5) exists(HOME\Kept\Logs2\4.txt) holds(HOME\Kept\Logs2\4.txt,4)"]
}

; The window without hotkeys.
_waiting_Windows() {
	P := waitingPiece
	return ["window idle 0", " idle 0 open 0 holds 0 |",
		"window opened from idle 0", "1 open 1 open 1 holds 1 | suspend(1)",
		"window opened while paused from idle 0", "0 open 0 open 1 holds 0 |",
		"window closed from idle 0", P.Window . "idle, not open. |",
		"window idle 1", " idle 1 open 0 holds 0 |",
		"window opened from idle 1", "1 open 1 open 1 holds 1 | suspend(1)",
		"window opened while paused from idle 1", "0 open 0 open 1 holds 0 |",
		"window closed from idle 1", P.Window . "idle, not open. |",
		"window open 0", " open 0 open 1 holds 0 |",
		"window opened from open 0", P.Window . "open, not idle. |",
		"window opened while paused from open 0", P.Window . "open, not idle. |",
		"window closed from open 0", "0 closed 0 open 0 holds 0 |",
		"window open 1", " open 1 open 1 holds 1 |",
		"window opened from open 1", P.Window . "open, not idle. |",
		"window opened while paused from open 1", P.Window . "open, not idle. |",
		"window closed from open 1", "1 closed 1 open 0 holds 0 | suspend(0)",
		"window closed 0", " closed 0 open 0 holds 0 |",
		"window opened from closed 0", P.Window . "closed, not idle. |",
		"window opened while paused from closed 0", P.Window . "closed, not idle. |",
		"window closed from closed 0", P.Window . "closed, not open. |",
		"window closed 1", " closed 1 open 0 holds 0 |",
		"window opened from closed 1", P.Window . "closed, not idle. |",
		"window opened while paused from closed 1", P.Window . "closed, not idle. |",
		"window closed from closed 1", P.Window . "closed, not open. |",
		"window of the driver", "01110 | suspend(1) suspend(0)",
		"window whose opening is refused", "no idle 0 open 0 holds 0 | suspend(1)",
		"window whose closing is refused", "no closed 1 open 0 holds 0 | suspend(0)"]
}

; A time against its budget.
_waiting_Budgets() {
	P := waitingPiece
	return ["budget of <boot> 9 in 10", "0 |",
		"budget of <boot> 10 in 10", "0 |",
		"budget of <boot> 10.5 in 10.25", "1 | W<Over budget: boot took 11 ms (budget 10 ms).>",
		"budget of <boot> 11.75 in 10.75", "1 | W<Over budget: boot took 12 ms (budget 10 ms).>",
		"budget of <llm.remote-a_b> 11 in 10", "1 | W<Over budget: llm.remote-a_b took 11 ms (budget 10 ms).>",
		"budget of <a/b> 11 in 10", "1 | W<Over budget: a:b took 11 ms (budget 10 ms).>",
		"budget of <> 11 in 10", P.Code . " |",
		"budget of <a b> 11 in 10", P.Code . "a b |",
		"budget of <boot > 11 in 10", P.Code . "boot  |",
		"budget of <é> 11 in 10", P.Code . "é |",
		"budget of <boot> -1 in 10", P.Elapsed . " |",
		"budget of <boot> 0 in 10", "0 |",
		"budget of <boot> -0.5 in 10", P.Elapsed . " |",
		"budget of <boot> x in 10", P.Elapsed . " |",
		"budget of <boot> 5 in 0", P.Budget . " |",
		"budget of <boot> 5 in -1", P.Budget . " |",
		"budget of <boot> 5 in x", P.Budget . " |",
		"budget of <boot> 1 in 0.5", "1 | W<Over budget: boot took 1 ms (budget 0 ms).>"]
}

_waiting_In(Folder) {
	Expected := _waiting_Queue()
	Expected.Push(_waiting_Files()*)
	Expected.Push(_waiting_Windows()*)
	Expected.Push(_waiting_Budgets()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\lifecycle\waiting_body.ahk", '"' . Folder . '"'))
}
_waiting_All() => CoreScratchFolder(_waiting_In)
Test("waiting: a reload waits, compares and opens its window once, whatever is refused (reload-waiting)", _waiting_All)
