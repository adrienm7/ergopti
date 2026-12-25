; tests/fixtures/input_probe_runs_body.ahk

; ==============================================================================
; MODULE: Input Probe Runs Cases
; DESCRIPTION:
; Cases of the child: one repetition, the hook check, the menu commands and
; the console views; then the entry that runs the named cases. Included last.
; Each case prints one PASS or FAIL line.
; ==============================================================================






; ====================================
; ====================================
; ======= 1/ One repetition ==========
; ====================================
; ====================================

_H_Target() {
	Window := _H_NewGui("", "")
	Window.AddEdit("")
	return Map("gui", Window, "edit", Window.Edit)
}

_H_Spec(Sender, Rival := "") => Map("prefill", "xx", "expected", "abc", "rival", Rival, "send", Sender)

_H_Type(Ticks, Text, Mode) {
	global _H
	_H.Clock += Ticks
	_H.Gui.Edit.Value := Text
}

_Case_rep_timing() {
	global _H
	_H.ClockStep := 0
	Target := _H_Target()
	Rep := _IP_RunRep(Target, _H_Spec(_H_Type.Bind(300, "abc")), "Input", 2000000)
	_H_Eq("ok", Rep["kind"], "kind")
	_H_Eq(150, Rep["ret_us"], "return latency in microseconds")
	_H_Eq(150, Rep["settle_us"], "settle latency in microseconds")
	_H_Eq(2, _H.Messages[1][2], "caret after the prefill")
	_H_Eq(0, _H.Timers.Length, "no rival timer without a rival")
}

_Case_rep_deadline() {
	global _H
	; The settle window is two seconds from the start of the send.
	_H.ClockStep := 0
	Target := _H_Target()
	Late := _IP_RunRep(Target, _H_Spec(_H_Type.Bind(2000000, "abc")), "Input", 1000000)
	_H_Eq("ok", Late["kind"], "the text is still judged")
	_H_Eq(-1, Late["settle_us"], "but no settle time past the deadline")
	_H_Eq(2000000, Late["ret_us"], "return time kept")
	_H.Clock := 0
	InTime := _IP_RunRep(Target, _H_Spec(_H_Type.Bind(1999999, "abc")), "Input", 1000000)
	_H_Eq(1999999, InTime["settle_us"], "the last tick of the window still settles")
	_H.Clock := 0
	_H.ClockStep := 1000
	Lost := _IP_RunRep(Target, _H_Spec(_H_Type.Bind(0, "a")), "Input", 1000000)
	_H_Eq("lost", Lost["kind"], "incomplete text after the wait")
	_H_Eq(2, Lost["lost"], "two keys lost")
	_H_Eq(-1, Lost["settle_us"], "never settled")
	_H_Ok(_H.Clock >= 2000000 && _H.Clock < 2100000, "waited the settle window, got " . _H.Clock)
}

_Case_rep_refused() {
	global _H
	Target := _H_Target()
	_H.Owns := (Index) => false
	Rep := _IP_RunRep(Target, _H_Spec(_H_Type.Bind(0, "abc")), "Input", 1000000)
	_H_Eq("foreground", Rep["kind"], "kind")
	_H_Eq(-1, Rep["settle_us"], "no settle time")
	_H_Eq(0, Rep["ret_us"], "no return time")
	_H_Eq("", Target["edit"].Value, "the field is not touched")
	_H.Owns := 0
	Suspend(true)
	_H_Eq("paused", _IP_RunRep(Target, _H_Spec(_H_Type.Bind(0, "abc")), "Input", 1000000)["kind"], "paused")
	Suspend(false)
	; Ownership lost between the reset and the send: the prefill is there, nothing is sent.
	Sent := []
	_H.OwnsCalls := 0
	_H.Owns := (Index) => Index < 2
	Rep := _IP_RunRep(Target, _H_Spec((Mode) => Sent.Push(Mode)), "Input", 1000000)
	_H_Eq("foreground", Rep["kind"], "lost after reset")
	_H_Eq("xx", Target["edit"].Value, "the reset happened")
	_H_Eq(0, Sent.Length, "nothing sent")
}

_Case_rep_rival() {
	global _H
	Target := _H_Target()
	Rep := _IP_RunRep(Target, _H_Spec(_H_Type.Bind(0, "abc#"), "#"), "Input", 1000000)
	_H_Eq("ok", Rep["kind"], "a rival after the burst is exact")
	_H_Eq(2, _H.Timers.Length, "armed then cancelled")
	_H_Eq(-1, _H.Timers[1].Period, "armed one-shot and immediate")
	_H_Eq(0, _H.Timers[2].Period, "cancelled")
	_H_Ok(_H.Timers[1].Callback == _H.Timers[2].Callback, "the same callback")
	; A late timer of a retired repetition types nothing.
	Before := _H.Sends.Length
	_H_Eq(0, _H.Timers[1].Callback.Call(), "late rival refused")
	_H_Eq(Before, _H.Sends.Length, "no key from a retired repetition")
}

_Case_rep_parent() {
	Target := _H_Target()
	Owner := {Active: true, Retired: false, Gui: Target["gui"], Edit: Target["edit"], Hwnd: 1000}
	Target["owner"] := Owner
	Rep := _IP_RunRep(Target, _H_Spec(_H_Type.Bind(0, "abc")), "Input", 1000000, Owner)
	_H_Eq("ok", Rep["kind"], "a live owner admits")
	Owner.Retired := true
	Rep := _IP_RunRep(Target, _H_Spec(_H_Type.Bind(0, "abc")), "Input", 1000000, Owner)
	_H_Eq("foreground", Rep["kind"], "a retired owner refuses")
}





; ====================================
; ====================================
; ======= 2/ Keyboard hook ===========
; ====================================
; ====================================

_Case_hook_complete() {
	global _H, _InputProbeBusy
	SendLevel(2)
	Result := InputProbe_RunHookOrder()
	_H_Eq("done", Result["state"], "state")
	_H_Eq("", Result["reason"], "reason")
	_H_Eq(1, Result["pass"], "a conclusive run passes")
	_H_Eq("yes", Result["verdict"]["changed"], "changed")
	Record := "hook_order before=test_first(seen=1,fired=1) during_input(seen=1,fired=0) after=ahk_first(seen=0,fired=1)"
		. " control=test_first(seen=1,fired=1) changed=yes rehook=yes conclusive=1"
	_H_Eq(Record, Result["record"], "record")
	_H_Eq(1, _H_Logged("EVIDENCE InputProbe " . Record), "evidence")
	Vias := ""
	for Sent in _H.Sends {
		Vias .= Sent.Via . " "
		_H_Eq(1, Sent.Level, "the probe key goes above the hotkey's level")
		_H_Eq("{vk87sc076}", Sent.Keys, "F24")
	}
	_H_Eq("Event Input Event Event ", Vias, "only the second injection is a SendInput")
	_H_Eq(2, A_SendLevel, "send level restored")
	_H_Eq(2, _H.Installs, "installed, then again for the control")
	_H_Ok(_H.InstalledCallback != 0, "with a real callback")
	_H_Eq(2, _H.Removes.Length, "every hook removed")
	_H_Eq(501, _H.Removes[1], "the first before the control")
	_H_Eq(502, _H.Removes[2], "the second at the end")
	_H_Eq("on *SC076 _IP_HookHotkey", _H.Hotkeys[1], "hotkey on")
	_H_Eq("off *SC076", _H.Hotkeys[2], "hotkey off")
	_H_Eq(1, _H.Gui.Destroyed, "window destroyed")
	_H_Eq(0, _InputProbeBusy, "released")
	_H_Eq("step 4/4 0s", _H.Gui.Texts[3].Value, "progress")
	_H_Eq(1, _H_Logged("SUCCESS InputProbe Hook order check finished (conclusive=1)."), "logged")
}

_Case_hook_inconclusive() {
	global _H
	_H.HookModel := (Index, Via) => _H_Phase(false, Index != 2)
	Result := InputProbe_RunHookOrder()
	_H_Eq("done", Result["state"], "the run completes")
	_H_Eq(0, Result["pass"], "an inconclusive control does not pass")
}

_Case_hook_abort_each_phase() {
	global _H, _InputProbeBusy
	Loop 4 {
		Phase := A_Index
		_H_Reset()
		_H.Owns := _H_OwnsUntil.Bind(Phase)
		Result := InputProbe_RunHookOrder()
		_H_Eq("aborted", Result["state"], "phase " . Phase . " state")
		_H_Eq("foreground", Result["reason"], "phase " . Phase . " reason")
		_H_Eq("", Result["record"], "phase " . Phase . " no record")
		_H_Eq(0, Result["pass"], "phase " . Phase . " no pass")
		_H_Eq(Phase, _H.Sends.Length, "phase " . Phase . " nothing typed after the loss")
		_H_Eq("off *SC076", _H.Hotkeys[2], "phase " . Phase . " hotkey off")
		_H_Eq(_H.Installs, _H.Removes.Length, "phase " . Phase . " no hook left")
		_H_Eq(1, _H.Gui.Destroyed, "phase " . Phase . " window destroyed")
		_H_Eq(0, _InputProbeBusy, "phase " . Phase . " released")
	}
}
_H_OwnsUntil(Phase, Index) => _H.Sends.Length < Phase

_Case_hook_no_window() {
	global _H, _InputProbeBusy
	_H.WaitActive := 0
	Result := InputProbe_RunHookOrder()
	_H_Eq("foreground", Result["reason"], "reason")
	_H_Eq(0, _H.Installs, "no hook")
	_H_Eq(0, _H.Hotkeys.Length, "no hotkey")
	_H_Eq(0, _InputProbeBusy, "released")
}

_Case_hook_removal_refused() {
	global _H, _InputProbeBusy
	_H.RemoveFails := true
	Thrown := ""
	try InputProbe_RunHookOrder()
	catch Error as Failure
		Thrown := Failure.Message
	_H_Ok(InStr(Thrown, "refused") || InStr(Thrown, "retained"), "a live hook is never reported clean: " . Thrown)
	_H_Eq(0, _InputProbeBusy, "released")
	_H_Eq(1, _H.Gui.Destroyed, "window destroyed")
}

_Case_hook_proc() {
	global _H, _InputProbeHookSeen
	Info := Buffer(32, 0)
	NumPut("UInt", 0x87, Info)
	_H_Eq(77, _IP_HookProc(0, 0x100, Info.Ptr), "the chain's result is returned")
	_H_Eq(1, _InputProbeHookSeen, "key down counted")
	_IP_HookProc(0, 0x104, Info.Ptr)
	_H_Eq(2, _InputProbeHookSeen, "system key down counted")
	_IP_HookProc(0, 0x101, Info.Ptr)
	_IP_HookProc(-1, 0x100, Info.Ptr)
	NumPut("UInt", 0x41, Info)
	_IP_HookProc(0, 0x100, Info.Ptr)
	_H_Eq(2, _InputProbeHookSeen, "key up, negative code and other keys ignored")
	_H_Eq(5, _H.NextCalls.Length, "everything is passed on")
	_H_Eq(-1, _H.NextCalls[4][1], "code passed on")
}

_Case_hook_inject() {
	global _H
	Target := _H_Target()
	Target["owner"] := {Active: true, Retired: false, Gui: Target["gui"], Edit: Target["edit"], Hwnd: 1000}
	_H.HookModel := (Index, Via) => 0
	Started := A_TickCount
	Silent := _IP_HookInject(Target, "Event")
	Elapsed := A_TickCount - Started
	_H_Ok(Elapsed >= 400 && Elapsed < 3000, "a silent hotkey is waited for half a second, got " . Elapsed)
	_H_Eq(0, Silent["seen"], "seen")
	_H_Eq(0, Silent["fired"], "fired")
	_H_Eq("", Silent["reason"], "completed")
	_H.HookModel := (Index, Via) => _H_Phase(true, true)
	Twice := _IP_HookInject(Target, "Input")
	_H_Eq(1, Twice["seen"], "counters restart at zero")
	_H_Eq(1, Twice["fired"], "fired once")
	_H.Owns := (Index) => false
	Count := _H.Sends.Length
	Refused := _IP_HookInject(Target, "Event")
	_H_Eq("foreground", Refused["reason"], "refused")
	_H_Eq(Count, _H.Sends.Length, "nothing typed")
}





; ====================================
; ====================================
; ======= 3/ Menu commands ===========
; ====================================
; ====================================

_Case_command_declined() {
	global _H
	_H.Answers := ["No"]
	InputProbe_SendComparisonCommand()
	_H_Eq("confirm 10", _H.Boxes[1].Text, "announces ten seconds")
	_H_Eq("input_probe.title", _H.Boxes[1].Title, "title")
	_H_Eq("YesNo Icon?", _H.Boxes[1].Options, "a question")
	_H.Answers := ["No"]
	InputProbe_HookOrderCommand()
	_H_Eq("confirm 5", _H.Boxes[2].Text, "announces five seconds")
	_H_Eq(2, _H.Boxes.Length, "no further dialog")
	_H_Ok(!IsObject(_H.Gui), "no window")
}

_Case_command_aborted() {
	global _H
	for Command in [InputProbe_SendComparisonCommand, InputProbe_HookOrderCommand] {
		_H_Reset()
		_H.Answers := ["Yes"]
		_H.WaitActive := 0
		Command.Call()
		_H_Eq(2, _H.Boxes.Length, "the abort is told")
		_H_Eq("aborted:input_probe.reason.foreground", _H.Boxes[2].Text, "text")
		_H_Eq("Icon!", _H.Boxes[2].Options, "warning icon")
	}
}

_Case_command_skipped() {
	global _H
	_H.Answers := ["Yes"]
	_H.OnSend := _H_Skip
	InputProbe_SendComparisonCommand()
	_H_Eq(1, _H.Boxes.Length, "a skipped send check says nothing")
	_H_Reset()
	_H.Answers := ["Yes"]
	_H.HookModel := (Index, Via) => _H_Skip("")
	InputProbe_HookOrderCommand()
	_H_Eq(1, _H.Boxes.Length, "a skipped hook check says nothing")
}

_Case_command_results() {
	global _H
	_H.Answers := ["Yes"]
	InputProbe_SendComparisonCommand()
	_H_Eq("Iconi", _H.Boxes[2].Options, "a passing comparison informs")
	_H_Ok(InStr(_H.Boxes[2].Text, "input_probe.pass`nline input_probe.scenario.expansion Input 8/8 lost=0 int=0 med=") == 1,
		"comparison report: " . _H.Boxes[2].Text)
	_H_Reset()
	_H.Answers := ["Yes"]
	_H.Drop := "j"
	InputProbe_SendComparisonCommand()
	_H_Eq("Icon!", _H.Boxes[2].Options, "a failing comparison warns")
	_H_Reset()
	_H.Answers := ["Yes"]
	InputProbe_HookOrderCommand()
	_H_Eq("Iconi", _H.Boxes[2].Options, "a conclusive hook check informs")
	_H_Ok(InStr(_H.Boxes[2].Text, "input_probe.pass`n") == 1, "hook report")
	_H_Reset()
	_H.Answers := ["Yes"]
	_H.HookModel := (Index, Via) => _H_Phase(false, Index != 2)
	InputProbe_HookOrderCommand()
	_H_Eq("Icon!", _H.Boxes[2].Options, "an inconclusive hook check warns")
}





; ====================================
; ====================================
; ======= 4/ Console views ===========
; ====================================
; ====================================

_Case_console_open() {
	global _H
	_H_Eq(1, ConsoleWindowNative.Open("list_vars"), "accepted")
	_H_Eq(1, ConsoleWindowNative.Open("key_history"), "accepted")
	_H_Eq(2, _H.Views.Length, "one view per call")
	_H_Eq("list_vars", _H.Views[1], "variables view")
	_H_Eq("key_history", _H.Views[2], "key history view")
}





_H_Main() {
	for Name in StrSplit(A_Args[1], ",") {
		try {
			_H_Reset()
			_Case_%Name%()
			FileAppend("PASS " . Name . "`n", "*", "UTF-8")
		} catch as Failure {
			FileAppend("FAIL " . Name . " :: " . Failure.Message . " [line " . Failure.Line . "]`n", "*", "UTF-8")
		} finally {
			Suspend(false)
			SendLevel(0)
			Critical("Off")
		}
	}
	ExitApp(0)
}

_H_Main()
