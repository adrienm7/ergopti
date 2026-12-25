; tests/fixtures/core/lifecycle/waiting_body.ahk

; ==============================================================================
; MODULE: What A Reload Waits For And Compares
; DESCRIPTION:
; Queues a reload behind a write, compares the files a prepared driver read, opens
; and closes the window without hotkeys and judges a time, over stand-ins that
; write every call down. Arguments: the report file, then an empty folder.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

global Home := A_Args[2]
TimerArmOneShotMs(Work, Delay) => Story.Ask("arm", 1, (Work is BoundFunc ? "bound" : Work.Name) . "," . Delay)
Suspend(On) => Story.Ask("suspend", 1, On)
FSStrictExists(Path) => Story.Ask("exists", InStr(Path, "gone") ? 0 : 1, Tidy(Path))
FSReadBytesStrict(Path) => Story.Ask("read", {Size: Size(Path)}, Tidy(Path))
FSHoldsBytes(Path, Bytes) => Story.Ask("holds", 1, Tidy(Path) . "," . Bytes.Size)
FSWriteFiletime(Path) => Story.Ask("written", 100, Tidy(Path))
#Include ..\..\..\..\core\lifecycle\engine\reload\deferral.ahk
#Include ..\..\..\..\core\lifecycle\engine\reload\prepared_files.ahk
#Include ..\..\..\..\core\lifecycle\engine\boot_hotkey_window.ahk
#Include ..\..\..\..\core\logger\engine\perf_budget.ahk
Tidy(Text) => StrReplace(Text, Home, "HOME")
Story.Tidy := Tidy
; « 7.txt » holds seven bytes, wherever it lies.
Size(Path) => RegExMatch(Path, "(\d+)\.\w+$", &Found) ? Integer(Found[1]) : 1

; A reload queued behind a write, asked again, given up and settled.
Deferral() => " armed " . _ReloadDeferralState()["armed"] . " attempts " . _ReloadDeferralState()["attempts"]
Queued(Armed, Attempts, Given*) {
	State := _ReloadDeferralState(), State["armed"] := Armed, State["attempts"] := Attempts
	return ReloadDeferralQueue(() => Story.Ask("retry", 1), Given*) . Deferral()
}
Story.One("deferral at first", Deferral)
for Row in [[0, 0], [0, 1], [0, 99], [0, 100], [0, 101], [1, 0], [1, 100]]
	Story.Each("queue armed " . Row[1] . " after " . Row[2], Queued.Bind(Row*))
Story.One("queue by its own timer", () => Queued(0, 0, (Work, Delay) => Story.Ask("own", 1, Delay)))
Story.One("queue without a retry", () => ReloadDeferralQueue(0))
Story.One("queue without a retry while armed", () => (_ReloadDeferralState()["armed"] := true, ReloadDeferralQueue("x")))
Fired() {
	Queued(0, 0, (Work, Delay) => Work())
	return SubStr(Deferral(), 2)
}
Story.Each("fire", Fired)
Story.One("fire by a timer that tells more", () => (Queued(0, 0, (Work, Delay) => Work(1, 2)), SubStr(Deferral(), 2)))
Story.One("settle", () => (Queued(0, 7), ReloadDeferralSettle(), SubStr(Deferral(), 2)))

; The files kept, and the first difference with them.
Bytes(Value) => IsObject(Value) ? Value.Size : Value
Seen(Files) {
	Text := "held " . Files.Held . " of " . Files.MaxBytes . " refused <" . Tidy(Files.Refusal) . "> stale <" . Tidy(Files.Stale) . "> folders " . Files.Folders.Length . " kept"
	for Path, Kept in Files.Copies
		Text .= " " . Tidy(Path) . "=" . Bytes(Kept)
	return Text
}
Prepared(Most, Work) => (Files := ReloadPreparedFiles(Most), Work(Files), Seen(Files) . " change <" . Tidy(Files.Change()) . ">")
Added(Paths*) {
	return Add
	Add(Files) {
		for Path in Paths
			Files.AddFile(Path)
	}
}
Story.One("prepared, usual size", () => Seen(ReloadPreparedFiles()))
Story.Each("file", () => Prepared(9, Added("a4.txt")))
Story.Each("file gone", () => Prepared(9, Added("gone4.txt")))
Story.One("file twice by another case", () => Prepared(20, Added("a4.txt", "A4.TXT")))
Story.One("files that fit", () => Prepared(9, Added("a4.txt", "b5.txt")))
Story.One("files too big", () => Prepared(9, Added("a4.txt", "b6.txt", "c1.txt")))
Story.One("files after one unreadable", () => Prepared(9, Added("a4.txt", "b5.txt")), Map("read1", Error("locked")))
for Name, Work in Map("file come", Added("gone1.txt"), "file kept", Added("a4.txt"))
	Story.One(Name . " since", Prepared.Bind(9, Work), Map("exists2", InStr(Name, "come") ? 1 : 0))
Parsed(At, Path := "a4.txt", Most := 9) => Prepared(Most, (Files) => Files.AddParsed(Path, At))
for At in [99, 100, 101]
	Story.One("parsed at " . At, Parsed.Bind(At))
Story.Each("parsed", Parsed.Bind(101)), Story.One("parsed and gone", Parsed.Bind(0, "gone4.txt")), Story.One("parsed and too big", Parsed.Bind(101, "a10.txt"))
DirCreate(Home . "\Kept\Deep"), DirCreate(Home . "\Kept\Logs"), DirCreate(Home . "\Kept\Logs2")
for Path in ["1.txt", "Deep\2.txt", "Logs\3.txt", "Logs2\4.txt"]
	FileAppend(Format("{:0" . Size(Path) . "}", 0), Home . "\Kept\" . Path, "UTF-8-RAW")
Below(Excluded := unset, Most := 99) => Prepared(Most, (Files) => IsSet(Excluded) ? Files.AddFolder(Home . "\Kept", Excluded) : Files.AddFolder(Home . "\Kept"))
Story.One("folder", Below), Story.One("folder without another", () => Below([Home . "\Kept\Logs"])), Story.One("folder without another, spelled otherwise", () => Below([Home . "\kept\logs/\", Home . "\none"]))
Story.One("folder that fits", () => Below([], 10)), Story.One("folder too big", () => Below([], 9)), Story.One("folder too big at once", () => Below([], 0)), Story.One("folder of files unreadable", Below, Map("read2", Error("locked")))
Later(Work) => (Files := ReloadPreparedFiles(99), Files.AddFolder(Home . "\Kept", [Home . "\Kept\Logs"]), Story.Trace := "", Work(), Tidy(Files.Change()))
Story.One("folder with a new file", () => Later(() => FileAppend("x", Home . "\Kept\Deep\5.txt"))), Story.One("folder with a new file skipped", () => Later(() => FileAppend("x", Home . "\Kept\Logs\6.txt")))

; The window without hotkeys.
Window(Stage, Took) => (State := BootHotkeyWindowNew(), State["stage"] := Stage, State["took_suspend"] := Took, State)
Told(State) => " " . State["stage"] . " " . State["took_suspend"] . " open " . BootHotkeyWindowIsOpen(State) . " holds " . BootHotkeyWindowHoldsSuspend(State)
for Stage in ["idle", "open", "closed"]
	for Took in [0, 1]
		Doors(Stage, Took)
Doors(Stage, Took) {
	Name := Stage . " " . Took
	Story.One("window " . Name, () => Told(Window(Stage, Took)))
	Story.One("window opened from " . Name, () => (State := Window(Stage, Took), BootHotkeyWindowOpen(State) . Told(State)))
	Story.One("window opened while paused from " . Name, () => (State := Window(Stage, Took), BootHotkeyWindowOpen(State, , () => 1) . Told(State)))
	Story.One("window closed from " . Name, () => (State := Window(Stage, Took), BootHotkeyWindowClose(State) . Told(State)))
}
Story.One("window of the driver", () => (BootHotkeyWindowIsOpen() . BootHotkeyWindowOpen() . BootHotkeyWindowHoldsSuspend() . BootHotkeyWindowClose() . BootHotkeyWindowIsOpen()))
Refused(Work, State) {
	try return Work(State)
	catch as Err
		return Err.Message . Told(State)
}
Story.One("window whose opening is refused", () => Refused(BootHotkeyWindowOpen, Window("idle", 0)), Map("suspend1", Error("no")))
Story.One("window whose closing is refused", () => Refused(BootHotkeyWindowClose, Window("open", 1)), Map("suspend1", Error("no")))

; A time against its budget.
for Row in [["boot", 9, 10], ["boot", 10, 10], ["boot", 10.5, 10.25], ["boot", 11.75, 10.75], ["llm.remote-a_b", 11, 10], ["a:b", 11, 10], ["", 11, 10], ["a b", 11, 10], ["boot ", 11, 10], ["é", 11, 10], ["boot", -1, 10], ["boot", 0, 10], ["boot", -0.5, 10], ["boot", "x", 10], ["boot", 5, 0], ["boot", 5, -1], ["boot", 5, "x"], ["boot", 1, 0.5]]
	Story.One("budget of <" . StrReplace(Row[1], ":", "/") . "> " . Row[2] . " in " . Row[3], PerfBudget_Report.Bind("Tag", Row*))
ExitApp(0)
