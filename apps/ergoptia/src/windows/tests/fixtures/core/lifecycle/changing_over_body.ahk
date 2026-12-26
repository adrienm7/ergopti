; tests/fixtures/core/lifecycle/changing_over_body.ahk

; ==============================================================================
; MODULE: One Driver After Another
; DESCRIPTION:
; Keeps a pause across a reload, takes the place of a running copy, records what a
; pause or a resume could not do and asks before it quits, over stand-ins of the
; files, of the running copy and of the dialogs. Every call is refused or raises in
; turn. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

global ConfigurationFile := "C:\config.toml"
class ConfigLeaf {
	static CONFIRM_QUIT := "confirm_quit"
}
class ConfigKey {
	static SCRIPT_CONFIRM_QUIT := "script.confirm_quit"
}
class SecondLaunchText {
	static REASON_STILL_RUNNING := "still running", REASON_UNIDENTIFIED := "unidentified", REASON_DENIED := "denied"
}
SecondLaunchEntryScripts() => ["First.ahk", "Second.ahk"]
SecondLaunchProductNames() => ["Name", "Older"]
RegistryEarlyGet(Section, Key) => Section . "." . Key
PLC_NamedMutexHeld(Name) => Story.Ask("held", 1, Name)
PLC_ExitProcessNow(Code, Text) => Story.Say("exit(" . Code . "," . Text . ")")
PLC_ArmProcessDeadline(Fn, Delay) => Story.Say("deadline(" . Fn.Name . "," . Delay . ")")
ManifestFindEntryByPath(Path) => Story.Ask("declared", Map("default", 1), Path)
ConfigTomlTryReadBootValue(Cache, Section, Key, &Raw) => Section . "." . Key == ConfigKey.SCRIPT_CONFIRM_QUIT && Cache.Has("boot") ? (Raw := Cache["boot"], true) : false
IniCacheGet(Cache, Section, Key) => Cache.Get(Section . "." . Key, "_")
ConfigCommitUpdates(File, Updates, What, WriterFn, NotifyFn, Publish) {
	Saved := Story.Ask("save", 1, File . "," . Updates.Length . "," . Updates[1].Section . "." . Updates[1].Key . "=" . Updates[1].Value . "," . What . "," . WriterFn . "," . NotifyFn)
	if Saved
		Publish("extra")
	return Saved
}
RebuildTrayMenu() => Story.Ask("menu", 1)
ActivateExitApp() => Story.Ask("quit", "bye")
Ui_MsgBox(Text, Title, Options) => Story.Ask("box", "OK", Text . "," . Title . "," . Options)
StartActivitySimulation() => Story.Ask("awake", 1)
#Include ..\..\..\..\core\lifecycle\engine\reload\suspend_handoff.ahk
#Include ..\..\..\..\core\lifecycle\engine\reload\second_launch.ahk
#Include ..\..\..\..\core\lifecycle\engine\reload\single_instance_gate.ahk
#Include ..\..\..\..\core\lifecycle\engine\transition.ahk
#Include ..\..\..\..\core\lifecycle\engine\shutdown\quit_confirmation.ahk

Shown(Value) {
	if Value is Map {
		Text := ""
		for Name, Item in Value
			Text .= (A_Index > 1 ? " " : "") . Name . "=" . Shown(Item)
		return "{" . Text . "}"
	}
	return IsObject(Value) ? Type(Value) : Value == "" ? "-" : Value
}
Play(Label, Work, Said := 0, Every := false, Kinds := [0, "raise"]) {
	Before() => (Set("_LifecycleLatestTransition", 0), Set("_LifecycleTransitionsByPhase", Map()), Set("_QuitConfirmationReady", false), Set("_QuitConfirmationEnabled", false), Set("_QuitConfirmationAsking", false), Set("_LifecycleKeepAwakeAtPause", false), Shown(Work()))
	Every ? Story.Each(Label, Before, Said, , Kinds) : Story.One(Label, Before, Said)
}
Set(Name, Value) {
	global
	%Name% := Value
}
; A door given to the source: it writes its name and what it got.
Door(Name, Usual) => (Given*) => Story.Ask(Name, Usual, Listed(Given))
Listed(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index > 1 ? "," : "") . (IsObject(Item) ? Type(Item) : Item)
	return Text
}
Write := Door("write", 1), Read := Door("read", "1"), Move := Door("move", 1), Delete1 := Door("delete", 1), Exists := Door("exists", 0), There := Door("exists", 1), Toggle := Door("toggle", 1), Fail := Door("fail", 1), Before := Door("before", 1), Reload1 := Door("reload", 1), Cancel := Door("cancel", 1), Prepare := Door("prepare", 1)

; The pause kept across a reload.
Play("marker", () => SuspendHandoffMarkerPath("C:\d\paths.toml")), Play("marker by its name", () => SuspendHandoffMarkerPath("C:\d\paths.toml", "m")), Play("marker of nothing", () => SuspendHandoffMarkerPath("")), Play("marker of a number", () => SuspendHandoffMarkerPath(5))
Play("prepare", () => SuspendHandoffPrepare("P", Write, Read, Move, Delete1), , true, [0, "raise", "2"]), Play("prepare another word", () => SuspendHandoffPrepare("P", Write, Read, Move, Delete1, "me"), Map("read1", "me")), Play("prepare nowhere", () => SuspendHandoffPrepare("", Write, Read, Move, Delete1)), Play("prepare in a number", () => SuspendHandoffPrepare(5, Write, Read, Move, Delete1)), Play("prepare nothing", () => SuspendHandoffPrepare("P", Write, Read, Move, Delete1, "")), Play("prepare a number", () => SuspendHandoffPrepare("P", Write, Read, Move, Delete1, 1)), Play("prepare, a number read", () => SuspendHandoffPrepare("P", Write, Read, Move, Delete1), Map("read1", 1))
Play("commit", () => SuspendHandoffCommit("P", Read, Move), , true, [0, "raise", "2"]), Play("commit nowhere", () => SuspendHandoffCommit("", Read, Move)), Play("commit in a number", () => SuspendHandoffCommit(5, Read, Move)), Play("commit nothing", () => SuspendHandoffCommit("P", Read, Move, "")), Play("commit, a number read", () => SuspendHandoffCommit("P", Read, Move), Map("read1", 1))
Play("retract", () => SuspendHandoffRetract("P", "1", There, Read, Delete1), , true, [0, "raise", "2"]), Play("retract nowhere", () => SuspendHandoffRetract("", "1", There, Read, Delete1)), Play("retract in a number", () => SuspendHandoffRetract(5, "1", There, Read, Delete1)), Play("retract nothing", () => SuspendHandoffRetract("P", "", There, Read, Delete1))
Play("abort", () => SuspendHandoffAbort("P", Exists, Delete1), , true, [1, "raise"]), Play("abort what is there", () => SuspendHandoffAbort("P", There, Delete1), Map("exists2", 0, "exists4", 0), true), Play("abort what stays", () => SuspendHandoffAbort("P", There, Delete1)), Play("abort nowhere", () => SuspendHandoffAbort("", There, Delete1)), Play("abort in a number", () => SuspendHandoffAbort(5, There, Delete1))
Play("discard", () => SuspendHandoffDiscardPending("P", Exists, Delete1, Fail), , true, [1, "raise"]), Play("discard, told nobody", () => SuspendHandoffDiscardPending("P", There, Delete1)), Play("discard, told badly", () => SuspendHandoffDiscardPending("P", There, Delete1, Fail), Map("fail1", Error("no")))
for Paused in [true, false] {
	Who := Paused ? ", paused" : ""
	Play("reload" . Who, ((P) => SuspendHandoffReload(P, "P", Prepare, Reload1, Before, Fail, Cancel)).Bind(Paused), , true, [0, "raise", 2]), Play("reload refused" . Who, ((P) => SuspendHandoffReload(P, "P", Prepare, Reload1, Before, Fail, Cancel)).Bind(Paused), Map("reload1", 0), true, [0, "raise", 2]), Play("reload alone" . Who, ((P) => SuspendHandoffReload(P, "P", Prepare, Reload1)).Bind(Paused), , true), Play("reload alone refused" . Who, ((P) => SuspendHandoffReload(P, "P", Prepare, Reload1)).Bind(Paused), Map("reload1", 0)), Play("reload nowhere" . Who, ((P) => SuspendHandoffReload(P, "", Prepare, Reload1, Before, Fail, Cancel)).Bind(Paused))
	Play("consume" . Who, ((P) => SuspendHandoffConsume("P", P, Exists, Move, Delete1, Toggle, Before, Fail)).Bind(Paused), Map("exists2", 1), true), Play("consume a claim" . Who, ((P) => SuspendHandoffConsume("P", P, Exists, Move, Delete1, Toggle, Before, Fail)).Bind(Paused), Map("exists1", 1), true), Play("consume both" . Who, ((P) => SuspendHandoffConsume("P", P, There, Move, Delete1, Toggle, Before, Fail)).Bind(Paused), , true)
}
Play("consume nothing", () => SuspendHandoffConsume("P", false, Exists, Move, Delete1, Toggle)), Play("consume nowhere", () => SuspendHandoffConsume("", false, There, Move, Delete1, Toggle)), Play("consume alone", () => SuspendHandoffConsume("P", false, There, Move, Delete1, Toggle)), Play("consume, told badly", () => SuspendHandoffConsume("P", false, There, Move, Delete1, Toggle, Before, Fail), Map("delete1", 0, "fail1", Error("no")))
; A door missing, whichever it is.
for Name, Call in Map("prepare", (Doors) => SuspendHandoffPrepare("P", Doors*), "commit", (Doors) => SuspendHandoffCommit("P", Doors[1], Doors[2]), "retract", (Doors) => SuspendHandoffRetract("P", "1", Doors[1], Doors[2], Doors[3]), "abort", (Doors) => SuspendHandoffAbort("P", Doors[1], Doors[2]), "reload", (Doors) => SuspendHandoffReload(true, "P", Doors[1], Doors[2]), "consume", (Doors) => SuspendHandoffConsume("P", false, Doors*))
	Loop 4
		Play(Name . " without its door " . A_Index, Shut.Bind(Call, A_Index))
Shut(Call, Missing) {
	Doors := [Exists, Exists, Exists, Exists], Doors[Missing] := 0
	return Call(Doors)
}

; The place of a running copy.
Token := ""
Loop 64
	Token .= Mod(A_Index, 10)
Session1(Pid := "12", Rest := "`n", Known := Token) => SecondLaunch_SessionPid('{"schema":1,"driver":"windows","pid":' . Pid . ',"token":"' . Known . '"}' . Rest)
Play("session", Session1), Play("session without its end", () => Session1(, "")), Play("session with more", () => Session1(, "`n`n")), Play("session of nobody", () => Session1("0")), Play("session of ten digits", () => Session1("1234567890")), Play("session of eleven digits", () => Session1("12345678901")), Play("session of a short token", () => Session1(, , SubStr(Token, 2))), Play("session of a number", () => SecondLaunch_SessionPid(5)), Play("session of nothing", () => SecondLaunch_SessionPid(""))
for Title in ["C:\a.ahk - AutoHotkey v2.0.19", "C:\a.ahk - AutoHotkey v2.1-alpha.3", "C:\a.exe", "", "x - AutoHotkey v2 - AutoHotkey v2.0"]
	Play("title '" . Title . "'", SecondLaunch_TitlePath.Bind(Title))
Copy(Given*) {
	Facts := Map("session", 1, "own_session", 1, "created", 5, "published", 9, "title", "C:\d\First.ahk - AutoHotkey v2.0.19", "image", "C:\p\AutoHotkey64.exe", "product", "Name")
	for Name, Value in Map(Given*)
		Facts[Name] := Value
	return SecondLaunch_OwnerRefusal(Facts)
}
Play("copy", Copy)
for Name, Given in Map("of another session", ["session", 2], "never made", ["created", 0], "made at once", ["created", 1], "as young", ["created", 9], "younger", ["created", 10], "without title", ["title", ""], "of the second script", ["title", "C:\second.AHK"], "of another script", ["title", "C:\Third.ahk"], "of another image", ["image", "C:\p\other.exe"], "of another AutoHotkey", ["image", "autohotkeyux.EXE"], "of an image that starts so", ["image", "xAutoHotkey64.exe"], "compiled", ["title", "C:\d\App.exe", "image", "C:\d\App.exe"], "compiled, older", ["title", "C:\d\App.EXE", "image", "C:\d\App.exe", "product", "Older"], "compiled, another case", ["title", "C:\d\App.exe", "image", "C:\d\App.exe", "product", "name"], "compiled, another product", ["title", "C:\d\App.exe", "image", "C:\d\App.exe", "product", "Third"], "compiled under a script", ["title", "C:\d\App.exe.ahk", "image", "C:\d\App.exe"])
	Play("copy " . Name, Copy.Bind(Given*))
; The clock goes on by 10 each time it is asked.
Doors(Owner := Map("pid", 7)) => Map("now", () => Clock(), "wait", Door("wait", 0x102), "log", (Text) => Story.Say("log<" . Text . ">"), "owner", Door("owner", Owner), "ask", Door("ask", "asked"), "close", Door("close", 1))
Clock() {
	static Now := 0
	if Story.Counts.Count == 0
		Now := 0
	return Now += 10
}
Take(Budget := 40, Rest*) => SecondLaunch_TakeOver(Doors(Rest*), Budget)
Play("take", Take, Map("wait3", 0), true), Play("take at once", Take, Map("wait1", 0)), Play("take what was left", Take, Map("wait1", 0x80)), Play("take in vain", Take), Play("take in no time", () => Take(10)), Play("take just in time", () => Take(20), Map("wait2", 0)), Play("take, denied", Take, Map("ask1", "denied")), Play("take, not reached", Take, Map("ask1", "lost")), Play("take, unidentified", () => Take(, Map("pid", 7, "refusal", "no_main_window"))), Play("take, identified later", Take, Map("owner1", Map("pid", 7, "refusal", "young"))), Play("take, another copy after", Take, Map("owner2", Map("pid", 8)))
Await(Budget := 30) => SecondLaunch_AwaitExit(Doors(), Budget)
Play("await", Await, Map("wait2", 0), true), Play("await in vain", Await), Play("await in no time", () => Await(10))
Play("yield line", () => SecondLaunch_YieldLine(false, 5)), Play("yield line, former", () => SecondLaunch_YieldLine(true, 5)), Play("lock line", () => SecondLaunch_LockFailureLine(258, 5))
for Row in [[0], [0, 0], [5], [5, 0], [5, 0x80], [5, 0x102], [5, 0xFFFFFFFF], [5, 1], [5, 0x101], [5, 0x81]]
	Play("mutex " . Row[1] . " wait " . (Row.Length > 1 ? Row[2] : "none"), DriverMutex_Decide.Bind(Row*))
Play("wait failed", () => DriverMutex_WaitFailed(0xFFFFFFFF) . DriverMutex_WaitFailed(0xFFFFFFFE) . DriverMutex_WaitFailed(0))
Loop 8
	Play("trial input " . (A_Index - 1), DriverSmokeInput_Decide.Bind((A_Index - 1) & 1, (A_Index - 1) >> 1 & 1, (A_Index - 1) >> 2))
Play("resident", () => DriverMutex_ResidentLives("m"), , true), Play("trial end", () => (StartupSmokeDeadlineExit(), "told")), Play("trial armed", () => (StartupSmokeArmDeadline(), "told"))

; What a pause or a resume owes.
Debts(Phase*) {
	Text := ""
	for Row in LifecycleTransitionDebtSnapshot(Phase*)
		Text .= " " . Row.owner . ":" . Row.message
	return "owes" . Text
}
Step1(T, Owner := "tray-root", Action := () => Story.Ask("act", 1), Rest*) => _LifecycleRunRequiredStep(T, Owner, Action, Rest*)
Play("no phase", () => LifecycleTransitionBegin("nap")), Play("no debt", () => Debts() . Debts("suspend") . LifecycleTransitionNeedsCompensation("suspend"))
Through(Work, Start := true, End := true) => (T := LifecycleTransitionBegin("suspend"), Start ? LifecycleTransitionMarkStarted(T) : 0, Answer := Work(T), Done := End ? LifecycleTransitionFinish(T) : "-", Answer . " " . Done . " " . T.started . T.finished . " " . LifecycleTransitionNeedsCompensation("suspend") . " " . Debts() . " " . Debts("suspend") . " " . Debts("resume"))
Play("step", () => Through(Step1), , true, [0, "raise", 2]), Play("step that must be true", () => Through((T) => Step1(T, , , true)), , true, [0, "raise", 2, "1"]), Play("step of nothing", () => Through((T) => Step1(T, , 0))), Play("step of a stranger", () => Through((T) => Step1(T, "stranger"))), Play("step of another phase", () => Through((T) => Step1(T, "prefix-buffer"))), Play("step never started", () => Through((T) => Step1(T, , 0), false)), Play("step never finished", () => Through((T) => Step1(T, , 0), , false)), Play("step once finished", () => (T := LifecycleTransitionBegin("quit"), LifecycleTransitionFinish(T), Step1(T, "keyboard-layout"))), Play("start once finished", () => (T := LifecycleTransitionBegin("quit"), LifecycleTransitionFinish(T), LifecycleTransitionMarkStarted(T))), Play("step of an older one", () => (T := LifecycleTransitionBegin("quit"), LifecycleTransitionBegin("quit"), Step1(T, "keyboard-layout"))), Play("step beside another phase", () => (T := LifecycleTransitionBegin("quit"), LifecycleTransitionBegin("resume"), Step1(T, "keyboard-layout", 0) . Debts() . " " . Debts("quit")))
Play("start of a word", () => LifecycleTransitionMarkStarted("x")), Play("start of a phase unknown", () => LifecycleTransitionMarkStarted({phase: "nap", debt: [], started: false, finished: false}))
for Name in ["phase", "debt", "started", "finished"]
	Play("start without " . Name, ((Lost) => (T := {phase: "quit", debt: [], started: false, finished: false}, T.DeleteProp(Lost), LifecycleTransitionMarkStarted(T))).Bind(Name))
for Phase, Owners in LIFECYCLE_REQUIRED_OWNERS
	Play("owners of " . Phase, Listed.Bind(Owners))
Awake(Rest*) => (Set("_LifecycleKeepAwakeAtPause", true), _LifecycleRestoreKeepAwake(Rest*) . _LifecycleKeepAwakeAtPause)
Play("awake again", Awake, , true, [0, "raise", 2]), Play("awake again, given", () => Awake(Door("mine", 1)), , true), Play("awake never", () => _LifecycleRestoreKeepAwake())

; The question before it quits.
Began(Given*) => (QuitConfirmation_Init(Map(Given*)), QuitConfirmation_IsEnabled())
Play("quit setting", Began, , true), Play("quit setting off by default", Began, Map("declared1", Map("default", 0))), Play("quit setting without default", Began, Map("declared1", Map())), Play("quit setting unread", QuitConfirmation_IsEnabled), Play("quit setting unread, off", QuitConfirmation_IsEnabled, Map("declared1", Map("default", 0)))
for Value in [0, 1, 2, "1", "_", 1.0]
	Play("quit setting " . Type(Value) . " " . Value, Began.Bind("boot", Value)), Play("quit setting kept " . Type(Value) . " " . Value, Began.Bind("script.confirm_quit", Value))
Turn(Enabled) => (QuitConfirmation_SetEnabled(Enabled, "w", "n") . QuitConfirmation_IsEnabled())
Play("quit setting on", () => Turn(1), , true), Play("quit setting off", () => Turn(0), , true), Play("quit setting on, given", () => QuitConfirmation_SetEnabled("yes", , , Door("mine", 1)))
Play("quit", () => (Set("_QuitConfirmationReady", true), Set("_QuitConfirmationEnabled", true), QuitConfirmation_FromTray() . _QuitConfirmationAsking), , true), Play("quit unasked", () => (Set("_QuitConfirmationReady", true), QuitConfirmation_FromTray())), Play("quit, no", () => QuitConfirmation_FromTray(), Map("box1", "Cancel")), Play("quit twice", () => QuitConfirmation_FromTray(), Map("box1", () => (Story.Say("again " . QuitConfirmation_FromTray()), "OK"))), Play("quit after a question that failed", () => (Try1(QuitConfirmation_FromTray), QuitConfirmation_FromTray()), Map("box1", Error("no box")))
Try1(Work) {
	try Work()
}
ExitApp(0)
