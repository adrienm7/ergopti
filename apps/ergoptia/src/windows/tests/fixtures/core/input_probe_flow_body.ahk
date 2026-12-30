; tests/fixtures/core/input_probe_flow_body.ahk

; ==============================================================================
; MODULE: Input Probe Flow Child
; DESCRIPTION:
; The whole public probe over a model of the operating system: the keyboard,
; the focus, the clipboard and the low-level hook are doubles this child owns,
; so a run is deterministic and can lose the focus at an exact point. A send
; writes into the real Edit the probe created, as a delivered key would.
; ==============================================================================

#Requires AutoHotkey v2.0

global _AHK_SendBatch := 0

_IPFL_Require(Condition, Message) {
	if !Condition
		throw Error(Message)
}

; ---------- The operating system model ----------

_IPFL_Reset() {
	global _IPFL, _InputProbeBusy
	_IPFL := {Focus: true, EditHwnd: 0, GuiHwnd: 0, WaitActive: true, Presented: 0, Sends: 0,
		DropAtSend: 0, DropOnce: 0, OwnsCalls: 0, OwnsFailAt: 0, Drop: "", Lose: 0, Paste: "",
		Timers: [], Status: "", Logs: [], Pending: false, Installs: 0, Removes: 0,
		Busy: false, SaveFails: false, Restored: [], Ended: 0, Fired: 0, Tick: 0, Step: 1000}
	_InputProbeBusy := false
}

t(Key) {
	switch Key {
		case "test_progress.step_left": return "{1}/{2}"
		default: return Key
	}
}
WindowTitle(Label := "") => Label
TimingsGet(Section, Key) {
	global _IPFL, INPUT_PROBE_HOOK_VK
	; The wait between two looks at the hotkey is when a late hotkey lands.
	if Key == "input_probe_step_ms" && _IPFL.Pending {
		_IPFL.Pending := false
		_IP_HookHotkey()
	}
	return InStr(Key, "estimate") ? 8000 : 1
}

_IPFL_Log(Level, Text, Values*) {
	global _IPFL
	_IPFL.Logs.Push({Level: Level, Text: Text, Values: Values})
	if _IPFL.Drop == Level
		_IPFL.Focus := false
}
LoggerStart(Tag, Text, Values*) => _IPFL_Log("start", Text, Values*)
LoggerSuccess(Tag, Text, Values*) => _IPFL_Log("success", Text, Values*)
LoggerEvidence(Tag, Text, Values*) => _IPFL_Log("evidence", Text, Values*)
LoggerWarn(Tag, Text, Values*) => _IPFL_Log("warn", Text, Values*)
LoggerInfo(Tag, Text, Values*) => _IPFL_Log("info", Text, Values*)
LoggerError(Tag, Text, Values*) => _IPFL_Log("error", Text, Values*)

WMPresentWindow(Window) {
	global _IPFL
	_IPFL.Presented += 1
}
InputProbeNativeWaitActive(Hwnd, Seconds) {
	global _IPFL
	_IPFL.GuiHwnd := Hwnd
	return _IPFL.WaitActive
}
InputProbeNativeOwnsKeyboard(GuiHwnd, EditHwnd) {
	global _IPFL
	_IPFL.GuiHwnd := GuiHwnd, _IPFL.EditHwnd := EditHwnd
	_IPFL.OwnsCalls += 1
	if _IPFL.OwnsCalls == _IPFL.OwnsFailAt
		return false
	if _IPFL.DropOnce {
		_IPFL.DropOnce := 0
		return false
	}
	return _IPFL.Focus
}
InputProbeNativeHotkeyOn(Key, Callback) {
	global _IPFL
	if _IPFL.Drop == "hotkey"
		_IPFL.Focus := false
}
InputProbeNativeHotkeyOff(Key) {
}
InputProbeNativeCallNext(Code, WParam, LParam) => 0
InputProbeNativeHookInstall(Callback) {
	global _IPFL
	_IPFL.Installs += 1
	return 1
}
InputProbeNativeHookRemove(Hook) {
	global _IPFL
	_IPFL.Removes += 1
}
KS_IsDown(KeyName) => false
KS_CapsLockToggleState() => false
PerfClockFrequency() => 1000000
PerfClockTicks() {
	global _IPFL
	_IPFL.Tick += _IPFL.Step
	return _IPFL.Tick
}
TimerSetCallback(Callback, Period) {
	global _IPFL
	_IPFL.Timers.Push({Callback: Callback, Period: Period})
}

CB_IsBusy() => _IPFL.Busy
CB_HasImage() => false
CB_TryBeginPasteTransaction(Owner) => 41
CB_SaveAll() => _IPFL.SaveFails ? "__CB_SAVE_ERROR__" : "saved-clipboard"
CB_EndOwnedTransaction(Token) {
	global _IPFL
	_IPFL.Ended += 1
}
CB_WriteTextWithReceipt(Text, &Sequence) {
	global _IPFL
	_IPFL.Paste := Text
	Sequence := 7
	return true
}
CB_RestoreOwnedAllEventually(Saved, Sequence, Token, Owner) {
	global _IPFL
	_IPFL.Restored.Push(Saved . "|" . Sequence . "|" . Token)
}
TextSender_SendBatch(Keys) => _IPES_SendInput(Keys)
_TextSenderSendBatch(Keys, Label, Atomic) {
	global _AHK_SendBatch
	return _AHK_SendBatch.Call(Keys)
}

_IPES_SendInput(Keys) => _IPFL_Send("Input", Keys)
_IPES_SendEvent(Keys) => _IPFL_Send("Event", Keys)

; A delivered key: the text lands in the Edit that owns the keyboard.
_IPFL_Send(Mode, Keys) {
	global _IPFL, INPUT_PROBE_HOOK_KEYS, INPUT_PROBE_RIVAL_CHAR, _InputProbeHookSeen
	_IPFL.Sends += 1
	if _IPFL.Sends == _IPFL.DropAtSend
		_IPFL.DropOnce := 1
	if Keys == INPUT_PROBE_HOOK_KEYS {
		_IPFL_InjectHookKey(Mode)
		return
	}
	Field := GuiCtrlFromHwnd(_IPFL.EditHwnd)
	_IPFL.Status := _IPFL_StatusText(Field.Gui)
	if RegExMatch(Keys, "^\{Backspace (\d+)\}(.*)$", &Match) {
		Field.Value := SubStr(Field.Value, 1, StrLen(Field.Value) - Integer(Match[1]))
		Keys := Match[2]
	}
	if Keys == "^v"
		Keys := _IPFL.Paste
	Text := StrReplace(Keys, "{Text}", "")
	if _IPFL.Lose && Text != INPUT_PROBE_RIVAL_CHAR
		Text := SubStr(Text, 1, StrLen(Text) - 1)
	Field.Value .= Text
	; The rival's timer runs once the burst has been typed.
	if Text != INPUT_PROBE_RIVAL_CHAR && _IPFL.Timers.Length && _IPFL.Timers[-1].Period == -1 {
		Rival := _IPFL.Timers.Pop()
		Rival.Callback.Call()
	}
}

; The test hook is newer than AutoHotkey's until a SendInput reinstalls it: then
; the hotkey swallows the key before the test hook. A real SendInput removes
; AutoHotkey's hook, so its hotkey cannot fire during it.
_IPFL_InjectHookKey(Mode) {
	global _IPFL, INPUT_PROBE_HOOK_VK
	static Data := Buffer(32, 0)
	_IPFL.Fired += 1
	Injection := _IPFL.Fired
	if Injection != 3 {
		NumPut("UInt", INPUT_PROBE_HOOK_VK, Data)
		_IP_HookProc(0, 0x100, Data.Ptr)
	}
	_IPFL.Pending := Mode != "Input"
}

_IPFL_StatusText(Window) {
	for Control in Window {
		if Control.Type == "Text" && InStr(Control.Value, "/")
			return Control.Value
	}
	return ""
}

_IPFL_WindowsLeft() {
	DetectHiddenWindows(true)
	Count := WinGetList("input_probe.title ahk_pid " . ProcessExist()).Length
	DetectHiddenWindows(false)
	return Count
}

_IPFL_Levels(Level) {
	global _IPFL
	Found := []
	for Entry in _IPFL.Logs
		if Entry.Level == Level
			Found.Push(Entry)
	return Found
}

; ---------- Scenarios ----------

_IPFL_Compare() {
	global _IPFL, _InputProbeBusy
	Result := InputProbe_RunSendComparison(2)
	_IPFL_Require(Result["state"] == "done" && Result["reason"] == "" && Result["pass"],
		"A faithful keyboard must pass: " . Result["state"] . "/" . Result["reason"])
	_IPFL_Require(Result["rows"].Length == 8, "Four scenarios under two primitives.")
	for Row in Result["rows"]
		_IPFL_Require(Row["n"] == 2 && Row["exact"] == 2, "Every repetition is exact: " . Row["scenario"])
	_IPFL_Require(_IPFL.Status == "8/8", "The last row types as step 8 of 8, not " . _IPFL.Status)
	_IPFL_Require(_IPFL.Restored.Length == 1 && _IPFL.Restored[1] == "saved-clipboard|7|41",
		"The user's clipboard is given back with its own receipt.")
	_IPFL_Require(_IPFL_Levels("success")[1].Values[1] == 1, "The log says the run passed.")
	_IPFL_Require(!_IPFL_WindowsLeft() && !_InputProbeBusy, "The check window is gone and the probe free.")
}

_IPFL_CompareLossy() {
	global _IPFL
	; Every repetition then waits for its whole deadline, which a clock of one
	; millisecond per look made two thousand looks at the window long.
	_IPFL.Lose := 1, _IPFL.Step := 100000
	Result := InputProbe_RunSendComparison(1)
	_IPFL_Require(Result["state"] == "done" && !Result["pass"], "A lost key fails the run.")
	_IPFL_Require(_IPFL_Levels("success")[1].Values[1] == 0, "The log says the run did not pass.")
}

_IPFL_CompareLostFocus(Send) {
	global _IPFL
	_IPFL.DropAtSend := Send
	Result := InputProbe_RunSendComparison(2)
	_IPFL_Require(Result["state"] == "aborted" && Result["reason"] == "foreground" && !Result["rows"].Length,
		"A focus lost once aborts the comparison: " . Result["state"] . "/" . Result["reason"])
}

_IPFL_Clipboard() {
	global _IPFL
	Spec := Map("clipboard", "text")
	_IPFL.Busy := true
	_IPFL_Require(_IP_HoldClipboard(Spec) == "skipped", "A busy clipboard skips the scenario.")
	_IPFL.Busy := false, _IPFL.SaveFails := true
	_IPFL_Require(_IP_HoldClipboard(Spec) == "skipped" && _IPFL.Ended == 1 && _IPFL.Paste == "",
		"A clipboard that cannot be saved is left alone and its transaction ended.")
}

_IPFL_Open() {
	global _IPFL
	Target := _IP_OpenTarget()
	_IPFL_Require(IsObject(Target) && Target["status"].Value == "", "A new window shows no progress yet.")
	_IP_DestroyTarget(Target)
	_IPFL.WaitActive := 0
	Refused := _IP_OpenTarget()
	_IPFL_Require(Refused is Integer && Refused == 0, "A window that never becomes active is refused with 0.")
	_IPFL_Require(!_IPFL_WindowsLeft(), "A refused window is disposed of.")
}

_IPFL_PauseOnShow(*) {
	Suspend(true)
}

_IPFL_OpenPausedWhileShown() {
	global _IPFL
	OnMessage(0x18, _IPFL_PauseOnShow)
	Refused := _IP_OpenTarget()
	OnMessage(0x18, _IPFL_PauseOnShow, 0)
	_IPFL_Require(A_IsSuspended, "The pause must have landed while the window was shown.")
	Suspend(false)
	_IPFL_Require(Refused == 0 && !_IPFL.Presented, "A window shown into a pause is never presented.")
}

; The focus is refused once, between the field's reset and the send.
_IPFL_ResetRefused() {
	global _IPFL
	Target := _IP_OpenTarget()
	Typed := []
	_IPFL.OwnsFailAt := _IPFL.OwnsCalls + 2
	Rep := _IP_RunRep(Target, Map("prefill", "p", "expected", "x", "rival", "",
		"send", (Mode) => Typed.Push(Mode)), "Input", 1000000, Target["owner"])
	_IPFL_Require(Rep["kind"] == "foreground" && Rep["settle_us"] == -1 && !Typed.Length,
		"A target lost after its reset gets no key.")
	_IP_DestroyTarget(Target)
}

_IPFL_LateRival() {
	global _IPFL
	Target := _IP_OpenTarget()
	Sent := []
	; The rival's timer has not run when the repetition ends.
	Rep := _IP_RunRep(Target, Map("prefill", "", "expected", "", "rival", "#",
		"send", (Mode) => 0), "Input", 1000000, Target["owner"])
	_IPFL_Require(_IPFL.Timers.Length == 2 && _IPFL.Timers[2].Period == 0, "The rival timer is cancelled.")
	Sends := _IPFL.Sends
	_IPFL_Require(!_IPFL.Timers[1].Callback.Call() && _IPFL.Sends == Sends,
		"A timer of a finished repetition types nothing.")
	_IP_DestroyTarget(Target)
}

_IPFL_Hook() {
	global _IPFL, _InputProbeBusy
	Result := InputProbe_RunHookOrder()
	_IPFL_Require(Result["state"] == "done" && Result["reason"] == "" && Result["pass"],
		"The hook check finishes: " . Result["state"] . "/" . Result["reason"])
	Verdict := Result["verdict"]
	_IPFL_Require(Verdict["changed"] == "yes" && Verdict["rehook"] == "yes" && Verdict["conclusive"],
		"A rehook that moved AutoHotkey first is reported: " . Result["record"])
	_IPFL_Require(!_IPFL_WindowsLeft() && !_InputProbeBusy, "The check window is gone and the probe free.")
	_IPFL_Require(_IPFL.Installs == 2 && _IPFL.Removes == 2, "Each installed hook is removed.")
}

_IPFL_HookRefused() {
	global _IPFL
	_IPFL.WaitActive := 0
	Result := InputProbe_RunHookOrder()
	_IPFL_Require(Result["state"] == "aborted" && Result["reason"] == "foreground" && !_IPFL.Installs,
		"A check without its window installs nothing.")
}

; The focus goes at one point of the hook check; Expected = "installs" seen.
_IPFL_HookLost(Drop, Send, Installs) {
	global _IPFL
	_IPFL.Drop := Drop, _IPFL.DropAtSend := Send
	Result := InputProbe_RunHookOrder()
	_IPFL_Require(Result is Map, "A check always answers with its result.")
	_IPFL_Require(Result["state"] == "aborted" && Result["reason"] == "foreground" && !Result["pass"],
		"The lost focus is reported (" . Drop . Send . "): " . Result["state"] . "/" . Result["reason"])
	_IPFL_Require(_IPFL.Installs == Installs, "Hooks installed: " . _IPFL.Installs)
}

_IPFL_Main() {
	if A_Args.Length != 3
		ExitApp(2)
	Persistent(true)
	Mode := A_Args[1]
	_IPFL_Reset()
	try {
		switch Mode {
			case "compare": _IPFL_Compare()
			case "lossy": _IPFL_CompareLossy()
			case "warmup-focus": _IPFL_CompareLostFocus(1)
			case "repetition-focus": _IPFL_CompareLostFocus(2)
			case "clipboard": _IPFL_Clipboard()
			case "open": _IPFL_Open()
			case "open-paused": _IPFL_OpenPausedWhileShown()
			case "reset-refused": _IPFL_ResetRefused()
			case "late-rival": _IPFL_LateRival()
			case "hook": _IPFL_Hook()
			case "hook-no-window": _IPFL_HookRefused()
			case "hook-lost-before-install": _IPFL_HookLost("hotkey", 0, 0)
			case "hook-lost-first": _IPFL_HookLost("", 1, 1)
			case "hook-lost-during": _IPFL_HookLost("", 2, 1)
			case "hook-lost-control": _IPFL_HookLost("", 4, 2)
			case "hook-lost-evidence": _IPFL_HookLost("evidence", 0, 2)
			case "hook-lost-success": _IPFL_HookLost("success", 0, 2)
			default: throw Error("Unknown flow scenario " . Mode)
		}
	} catch as Failure {
		FileAppend("FAIL " . Failure.Message . " [" . Failure.File . ":" . Failure.Line . "]`n", "*", "UTF-8")
		ExitApp(1)
	}
	FileAppend("PASS input-probe-entry " . Mode . "`n", "*", "UTF-8")
	ExitApp(0)
}

_IPFL_Main()
