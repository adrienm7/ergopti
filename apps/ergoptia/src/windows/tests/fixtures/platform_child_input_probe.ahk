; tests/fixtures/platform_child_input_probe.ahk

; ==============================================================================
; MODULE: Input Probe Fixture
; DESCRIPTION:
; Loads the input probe over stand-ins for the window it types into, the keyboard,
; the clipboard, the hook and the clock. Each stand-in is a step: a scenario can
; pause the driver, take the focus away or close the window at any of them, and the
; fixture reports what the check still does afterwards.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\diagnostics\engine\field_run\input_probe.ahk

global Acts := [], Steps := 0, StopAt := 0, StopName := "", Stop := 0, Clock := 0, Focused := true, Current := 0
global Watched := false, Told := [], Seconds := 0, Order := "test", HookOn := false, Hot := 0, Tick := 10, Held := false
global Clipboard := "mine", Lands := true, _AHK_SendBatch := (Keys) => 0, Refused := "", Answers := []

; One act of the check; the act numbered StopAt stops it.
Step(Name) {
	global Steps, StopName
	Steps += 1
	if Watched
		Acts.Push(Name)
	if Steps == StopAt {
		StopName := Name
		Stop.Call()
	}
}
Noted(Name, Args*) {
	Line := ""
	for Arg in Args
		Line .= " " . (IsSet(Arg) ? (IsObject(Arg) ? "obj" : Arg) : "-")
	Step(Name . Line)
}

NewGui(Self, Options, Title) {
	global Current
	Step("gui " . Title)
	if Refused == "gui"
		throw Error("no window left")
	return Current := FakeWindow()
}
Gui.DefineProp("Call", {Call: NewGui})
class FakeWindow {
	Hwnd := 5, Handlers := Map()
	AddText(Options, Text) => (Step("text " . Options . " [" . Text . "]"), FakeText(this))
	AddEdit(Options) => (Step("edit " . Options), this.Field := FakeField())
	OnEvent(Name, Callback, Mode := 1) => (this.Handlers[Name] := Callback, Step("on " . Name . " " . Mode))
	Show(Options) => Step("show " . Options)
	Hide() => Step("hide")
	Destroy() => Step("destroy")
}
class FakeText {
	Hwnd := 7
	__New(Window) => this.Window := Window
	SetFont(Options) => Step("font " . Options)
	OnEvent(Name, Callback, Mode := 1) => (this.Window.Handlers[Name] := Callback, Step("on " . Name . " " . Mode))
	Value {
		set => Step("status")
	}
}
class FakeField {
	Hwnd := 6, Text := ""
	Focus() => Step("focus")
	Value {
		get => (Step("read"), this.Text)
		set => (this.Text := Value, Step("write"))
	}
}

t(Key) => Key
WindowTitle(Text) => "<" . Text . ">"
KS_IsDown(Key) => Key == Refused
KS_CapsLockToggleState() => Refused == "caps"
WMPresentWindow(Window) => Step("present")
TimingsGet(Section, Key) => (Told.Push(Section . "." . Key), 1000)
TimerSetCallback(Callback, Period) {
	global Hot
	Hot := Period ? Callback : 0
	Step("timer " . Period)
}
Logged(Level, Tag, Text, Args*) => Step(Level . " " . Tag . " " . Format(Text, Args*))
LoggerStart(Args*) => Logged("start", Args*)
LoggerSuccess(Args*) => Logged("success", Args*)
LoggerWarn(Args*) => Logged("warn", Args*)
LoggerInfo(Args*) => Logged("info", Args*)
LoggerError(Args*) => Logged("error", Args*)
; The versions of the host are left out.
LoggerEvidence(Tag, Text, Args*) => Logged("evidence", Tag, RegExReplace(Text, " context \K.*(?= key_delay)"), Args*)
Sleep(Ms) {
	global Clock
	Clock += 100
	if Refused == "late" && !_InputProbeHookFired
		_IP_HookHotkey()
	Step("sleep " . Ms)
}
SendLevel(Level) {
	global Seconds := Level
	Step("level " . Level)
}
SendMessage(Message, WParam, LParam, Hwnd) => Step("caret " . WParam . " " . LParam)
CallbackCreate(Fn, Options, Count) => (Step("callback " . Fn.Name . " " . Options . " " . Count), 40)
CallbackFree(Address) => Step("free " . Address)
CB_IsBusy() => Refused == "clipboard"
CB_HasImage() => false
CB_TryBeginPasteTransaction(Owner) => (Step("clipboard take"), 3)
CB_SaveAll() => "mine"
CB_WriteTextWithReceipt(Text, &Sequence) {
	global Clipboard := Text
	Sequence := 9
	Step("clipboard write")
	return true
}
CB_EndOwnedTransaction(Token) => Step("clipboard end")
CB_RestoreOwnedAllEventually(Saved, Args*) {
	global Clipboard := Saved
	Step("clipboard restore")
}
Ui_MsgBox(Text, Title, Options) => (Out("box " . StrReplace(Text, "`n", "/") . " | " . Title . " | " . Options), Answers.Length ? Answers.RemoveAt(1) : "OK")

; What the keys leave in the field: a rival timer fires between two of them.
Keyed(Primitive, Keys) {
	global Hot
	Field := Current.Field
	if Keys == INPUT_PROBE_HOOK_KEYS
		return Inject(Primitive)
	Step("type " . Primitive . (A_IsCritical ? " held" : ""))
	if !Lands
		return
	if (Position := InStr(Keys, "{Backspace 5}"))
		Field.Text := SubStr(Field.Text, 1, -5)
	Field.Text .= Keys == "^v" ? Clipboard : RegExReplace(Keys, "^.*\{Text\}")
	if Hot {
		Rival := Hot, Hot := 0
		Answers.Push(Rival.Call())
	}
}
TextSender_SendBatch(Keys) => Keyed("Input", Keys)
SendEvent(Keys) => Keyed("Event", Keys)
_TextSenderSendBatch(Keys, Label, LogFailure) => (Step("funnel " . Label . " " . LogFailure), _AHK_SendBatch.Call(Keys), true)

; SendInput takes AutoHotkey's hook away and puts it back in front of the test's.
Inject(Primitive) {
	global Order
	Step("inject " . Primitive . " at " . Seconds)
	if Primitive == "Input"
		return Order := "driver"
	if Order == "test"
		Seen()
	if Refused != "late" && Refused != "silent"
		_IP_HookHotkey()
}
Seen() {
	Data := Buffer(32, 0)
	NumPut("UInt", 0x87, Data)
	if HookOn
		_IP_HookProc(0, 0x100, Data.Ptr)
}
HookInstall(*) {
	global HookOn := true, Order := "test"
	Step("hook on")
	return 50
}
HookRemove(Self, Hook) {
	global HookOn := false
	Step("hook off " . Hook)
	if Refused == "removal"
		throw Error("still in use")
}
Ticks(*) {
	global Clock
	Step("clock")
	return Clock += Tick
}
for Pair in [[InputProbeNativeOwnsKeyboard, (*) => (Step("focus?"), Focused)],
		[InputProbeNativeWaitActive, (Self, Hwnd, Limit) => (Step("wait " . Limit), Refused != "focus")],
		[InputProbeNativeHotkeyOn, (*) => Step("hotkey on")], [InputProbeNativeHotkeyOff, (*) => Step("hotkey off")],
		[InputProbeNativeHookInstall, HookInstall], [InputProbeNativeHookRemove, HookRemove],
		[InputProbeNativeCallNext, (*) => 70], [PerfClockTicks, Ticks], [PerfClockFrequency, (*) => 1000],
		[TestProgress_EvenPlan, (Self, Total, Count) => (Step("plan " . Total . "/" . Count), [Count])],
		[TestProgress_Text, (*) => "step " . Steps]]
	Pair[1].DefineProp("Call", {Call: Pair[2]})

; ---- The ways a check stops ----

Pause() => Suspend(true)
Unfocus() {
	global Focused := false
}
Close() {
	if Current && Current.Handlers.Has("Close") && Current.Handlers["Close"]
		Current.Handlers["Close"].Call(Current)
}
Skip() {
	if Current && Current.Handlers.Has("Click") && Current.Handlers["Click"]
		Current.Handlers["Click"].Call()
}
Fresh() {
	global
	Suspend(false)
	Acts := [], Steps := 0, StopName := "", Clock := 0, Focused := true, Current := 0, Order := "test", HookOn := false
	Hot := 0, Clipboard := "mine", Watched := true, Seconds := 0, Answers := [], Told := []
}
Outcome(Result) => IsObject(Result) ? Result["state"] . ":" . Result["reason"] . ":" . Result["pass"] : "[" . Result . "]"

; Runs Check once as it is, writing each act once in a row.
Plain(Check) {
	Fresh()
	Result := Check.Call()
	Last := "", Times := 0
	for Act in Acts {
		if Act == Last {
			Times += 1
			continue
		}
		if Last != ""
			Out(Last . (Times > 1 ? " x" . Times : ""))
		Last := Act, Times := 1
	}
	Out(Last . (Times > 1 ? " x" . Times : ""))
	return Result
}

; Stops Check at each of its acts in turn. Writes each different end once, as
; "outcome: what was still done < the acts it was stopped at", and what was left
; behind if anything was.
Everywhere(Check, How) {
	global StopAt, Stop := How
	Fresh()
	StopAt := 0
	Check.Call()
	Total := Steps, Seen := Map(), Ends := []
	Loop Total {
		Fresh()
		StopAt := A_Index
		Result := Check.Call()
		After := "", Last := ""
		for Position, Act in Acts
			if Position > StopAt && Plainly(Act) != Last && !InStr(Outcome(Result), "done")
				Last := Plainly(Act), After .= (After == "" ? "" : ", ") . Last
		After := StrReplace(After, "on Close 0, on Click 0, destroy", "closed")
		Line := Outcome(Result) . ": " . After
		if Clipboard != "mine" || _InputProbeBusy || Seconds || HookOn
			Line .= " LEFT BEHIND"
		if !Seen.Has(Line)
			Seen[Line] := "", Ends.Push(Line)
		if !InStr(Seen[Line] . ",", " " . Plainly(StopName) . ",")
			Seen[Line] .= (Seen[Line] == "" ? " " : ", ") . Plainly(StopName)
	}
	for Line in Ends
		Out(Line . " <" . Seen[Line])
	StopAt := 0
	Suspend(false)
}
; An act without the detail Plain gives once, nor the figures that change from one run to the next.
Plainly(Act) => RegExReplace(RegExReplace(RegExReplace(Act, "^(gui|text|edit|font|on \w+ 1$).*", "build"), "^(evidence|start|success|warn|info) .*", "log"), "^level .*", "level")

One() => InputProbe_RunSendComparison(1)
; The two scenarios that hold something: the clipboard, then the rival's timer.
Narrow(More := 0) {
	global INPUT_PROBE_MODES := ["Input"]
	All := _IP_Scenarios(), Kept := [All[2], All[4]]
	if More
		Kept.Push(All[3])
	_IP_Scenarios.DefineProp("Call", {Call: (*) => Kept})
}
SendPlain() {
	Narrow(1)
	Result := Plain(One)
	Out(Outcome(Result) . " rows " . Result["rows"].Length . " of " . Result["rows"][1]["n"] . ", rival sent " . Answers[1])
	for Name in Told
		Out(Name)
}
; By a clock that only the waits move, so the wait for the hotkey ends on its limit.
HookPlain() {
	global Tick := 0
	Result := Plain(InputProbe_RunHookOrder)
	Out(Outcome(Result) . " " . (Result["record"] == "" ? "unrecorded" : "recorded"))
	for Name in Told
		Out(Name)
}
SendEach(How) => (Narrow(), Everywhere(One, How))
; The probe key's hotkey fires while the check waits for it, not at once.
HookEach(How) {
	global Refused := "late", INPUT_PROBE_HOOK_WAIT_MS := 60000
	Everywhere(InputProbe_RunHookOrder, How)
}
OpenEach(How) => Everywhere(() => (Target := _IP_OpenTarget(), IsObject(Target) ? (_IP_DestroyTarget(Target), "open") : Target), How)

; Both checks with one thing refused: how each ends and its last acts.
Refusal(What, Shown := 6) {
	global Refused := What, INPUT_PROBE_HOOK_WAIT_MS := 0
	for Check in [One, InputProbe_RunHookOrder] {
		Fresh()
		try Result := Outcome(Check.Call())
		catch as Err
			Result := Err.Message
		Line := ""
		for Position, Act in Acts
			if Position > Acts.Length - Shown
				Line .= (Line == "" ? "" : ", ") . Act
		Out((What == "" ? "busy" : What) . ": " . Result . (_InputProbeBusy ? " still busy" : "") . ": " . Line)
	}
}
Busy() {
	global _InputProbeBusy := true
	Refusal("")
	Result := InputProbe_RunHookOrder()
	Out(Type(Result["verdict"]) . " [" . Result["record"] . "]")
}
Keys() {
	for Key in ["Ctrl", "Alt", "Shift", "LWin", "RWin", "SC138", "caps"]
		Refusal(Key, 1)
}
; A burst that never lands, then one that lands at once by a clock that stands still.
Settling() {
	global Lands := false, Tick := 10
	Narrow()
	Fresh()
	Out(InputProbe_RowRecord(One()["rows"][1]))
	Waits := Map()
	for Act in Acts
		if InStr(Act, "sleep ")
			Waits[Act] := true
	for Wait in Waits
		Out(Wait)
	Fresh()
	Lands := true, Tick := 0
	Out(InputProbe_RowRecord(One()["rows"][1]))
}
Commands() {
	global Answers, Refused, INPUT_PROBE_HOOK_WAIT_MS := 0
	Narrow()
	for Command in [InputProbe_SendComparisonCommand, InputProbe_HookOrderCommand] {
		for Way in ["No", "Yes", "focus"] {
			Fresh()
			Out(Way)
			Refused := Way == "focus" ? Way : "", Answers := [Way == "No" ? "No" : "Yes"]
			Command.Call()
		}
	}
}

ChildMain(Map("send", SendPlain, "hook", HookPlain, "send_pause", SendEach.Bind(Pause), "hook_pause", HookEach.Bind(Pause),
	"open_pause", OpenEach.Bind(Pause), "open_unfocus", OpenEach.Bind(Unfocus), "open_close", OpenEach.Bind(Close),
	"send_skip", SendEach.Bind(Skip), "hook_skip", HookEach.Bind(Skip),
	"no_window", Refusal.Bind("gui"), "no_focus", Refusal.Bind("focus"), "removal", Refusal.Bind("removal"), "silent", Refusal.Bind("silent", 9),
	"busy", Busy, "keys", Keys, "settling", Settling, "commands", Commands))
