; tests/fixtures/input_probe_runs_send_cases.ahk

; ==============================================================================
; MODULE: Input Probe Send Cases
; DESCRIPTION:
; Cases of the child: admission, target window and the send comparison.
; ==============================================================================






; ====================================
; ====================================
; ======= 1/ Admission cases =========
; ====================================
; ====================================

_Case_admission() {
	global _H, _InputProbeBusy
	_H_Eq("", _IP_Admission(), "a quiet keyboard admits")
	for Name in ["Ctrl", "Alt", "Shift", "LWin", "RWin", "SC138"] {
		_H.Down := Map(Name, true)
		_H_Eq("keys_held", _IP_Admission(), Name . " held refuses")
	}
	_H.Down := Map("a", true)
	_H_Eq("", _IP_Admission(), "a letter held does not refuse")
	_H.Down := Map()
	_H.Caps := true
	_H_Eq("keys_held", _IP_Admission(), "Caps Lock refuses")
	Suspend(true)
	_H_Eq("paused", _IP_Admission(), "a paused driver wins over held keys")
	_InputProbeBusy := true
	_H_Eq("busy", _IP_Admission(), "a running check wins over the pause")
}

_Case_refused_runs() {
	global _H
	_H.Caps := true
	Report := InputProbe_RunSendComparison()
	Hook := InputProbe_RunHookOrder()
	_H_Eq("keys_held", Report["reason"], "send reason")
	_H_Eq("keys_held", Hook["reason"], "hook reason")
	_H_Eq("aborted", Report["state"], "send state")
	_H_Eq("aborted", Hook["state"], "hook state")
	_H_Eq(0, Report["pass"], "send does not pass")
	_H_Eq(0, Hook["pass"], "hook does not pass")
	_H_Ok(!IsObject(_H.Gui), "no window is built for a refused run")
	_H_Eq(1, _H_Logged("WARN InputProbe Send comparison not run: keys_held."), "send refusal logged")
	_H_Eq(1, _H_Logged("WARN InputProbe Hook order check not run: keys_held."), "hook refusal logged")
}





; ====================================
; ====================================
; ======= 2/ Target window ===========
; ====================================
; ====================================

_Case_open_target() {
	global _H
	Target := _IP_OpenTarget()
	_H_Ok(IsObject(Target), "an accepted window is returned")
	Window := _H.Gui
	_H_Eq("title:input_probe.title", Window.Title, "window title")
	_H_Eq("field_check.scratch.instruction", Window.Texts[1].Value, "says what happens first")
	_H_Eq("input_probe.field_label", Window.Texts[2].Value, "names the field")
	_H_Eq("", Window.Texts[3].Value, "the progress line starts empty")
	_H_Eq("field_check.scratch.skip", Window.Texts[4].Value, "offers to skip")
	_H_Eq("underline", Window.Texts[4].Font, "skip looks clickable")
	_H_Ok(Target["status"] == Window.Texts[3] && Target["skip"] == Window.Texts[4]
		&& Target["edit"] == Window.Edit && Target["gui"] == Window, "target parts")
	Owner := Target["owner"]
	_H_Ok(Owner.Active && !Owner.Retired && !Owner.Skipped, "a fresh owner holds authority")
	_H_Eq(1000, Owner.Hwnd, "owner handle")
	_H_Eq("Close", Window.Events[1].Name, "close is watched")
	_H_Eq("Click", Window.Texts[4].Events[1].Name, "skip click is watched")
	_H_Eq("w600", Window.Shown[1], "shown width")
	_H_Ok(_H.Presented[1] == Window, "presented to the foreground")
	_H_Eq(1000, _H.Waits[1][1], "waits for its own window")
	_H_Eq(3, _H.Waits[1][2], "waits three seconds")
	_H_Eq(1, Window.Edit.Focused, "the field takes the keyboard")
	_H_Eq(0, Window.Destroyed, "an accepted window stays")
}

_Case_open_target_refused() {
	global _H
	_H.WaitActive := 0
	_H_Eq(0, _IP_OpenTarget(), "a window that never activates is refused")
	_H_Eq(1, _H.Gui.Destroyed, "and destroyed")
	_H_Eq(0, _H.Gui.Edit.Focused, "without taking the focus")
	_H_Reset()
	_H.Owns := (Index) => false
	_H_Eq(0, _IP_OpenTarget(), "a window that does not own the keyboard is refused")
	_H_Eq(1, _H.Gui.Destroyed, "and destroyed")
	_H_Reset()
	Suspend(true)
	_H_Eq(0, _IP_OpenTarget(), "a paused driver opens nothing")
	_H_Ok(!IsObject(_H.Gui), "no window is built while paused")
}





; ====================================
; ====================================
; ======= 3/ Send comparison =========
; ====================================
; ====================================

_H_Count(Via, Prefix) {
	global _H
	Count := 0
	for Sent in _H.Sends {
		if (Sent.Via == Via && SubStr(Sent.Keys, 1, StrLen(Prefix)) == Prefix)
			Count += 1
	}
	return Count
}

_Case_send_complete() {
	global _H, _InputProbeBusy
	SendLevel(2)
	Result := InputProbe_RunSendComparison(2)
	_H_Eq("done", Result["state"], "state")
	_H_Eq("", Result["reason"], "no reason")
	_H_Eq(1, Result["pass"], "an exact target passes")
	_H_Eq(8, Result["rows"].Length, "four scenarios under two primitives")
	Order := ""
	for Row in Result["rows"] {
		Order .= Row["scenario"] . ":" . Row["mode"] . " "
		_H_Eq(2, Row["n"], "repetitions measured, warm-up excluded")
		_H_Eq(Row["scenario"] == "rival" ? 0 : 2, Row["exact"], Row["scenario"] . " exact")
		_H_Eq(Row["scenario"] == "rival" ? 2 : 0, Row["interleaved"], Row["scenario"] . " interleaved")
		_H_Eq(0, Row["timeout"], Row["scenario"] . " settles")
	}
	_H_Eq("expansion:Input expansion:Event paste:Input paste:Event prediction:Input prediction:Event rival:Input rival:Event ",
		Order, "row order")
	; Per primitive: expansion and rival bursts, the paste and the prediction, each warm-up + 2.
	_H_Eq(6, _H_Count("Input", "{Backspace 5}{Text}"), "bursts through SendInput")
	_H_Eq(6, _H_Count("Event", "{Backspace 5}{Text}"), "bursts through SendEvent")
	_H_Eq(3, _H_Count("Input", "^v"), "pastes through SendInput")
	_H_Eq(3, _H_Count("Event", "^v"), "pastes through SendEvent")
	_H_Eq(3, _H_Count("Input", "{Text}Bonjour, "), "predictions through SendInput")
	_H_Eq(3, _H_Count("Event", "{Text}Bonjour, "), "predictions through SendEvent")
	_H_Eq(6, _H_Count("Event", "{Text}#"), "one rival key per rival repetition, both primitives")
	_H_Eq("input probe", _H.FunnelOperation, "predictions take the text-sender funnel")
	_H_Ok(_H.Sends[1].Critical > 0, "the expansion burst is uninterruptible")
	Bursts := 0
	for Sent in _H.Sends {
		if (SubStr(Sent.Keys, 1, 12) != "{Backspace 5")
			continue
		Bursts += 1
		; The last six bursts are the rival scenario, which must stay interruptible.
		_H_Eq(Bursts <= 6, Sent.Critical > 0, "burst " . Bursts . " atomicity")
		_H_Eq(0, Sent.Level, "bursts go at send level 0")
	}
	_H_Eq(2, A_SendLevel, "the caller's send level comes back")
	_H_Eq(1, _H.Messages.Length > 0, "the caret is placed")
	_H_Eq(0xB1, _H.Messages[1][1], "EM_SETSEL")
	_H_Eq(5, _H.Messages[1][2], "caret after the prefill")
	_H_Eq(5, _H.Messages[1][3], "empty selection")
	_H_Eq(2000, _H.Messages[1][4], "sent to the field")
	_H_Eq(1, _H.Gui.Destroyed, "the window is destroyed")
	_H_Eq(0, _InputProbeBusy, "the reservation is released")
	_H_Eq(1, _H_Logged("START InputProbe Send comparison started (2 repetition(s) per scenario)."), "start logged")
	_H_Eq(1, _H_Logged("send_compare context ahk=" . A_AhkVersion . " os=" . A_OSVersion . " key_delay=" . A_KeyDelay . " send_level=2 reps=2"), "context logged")
	_H_Eq(1, _H_Logged("EVIDENCE InputProbe send_compare scenario=paste mode=Event n=2 exact=2"), "row evidence")
	_H_Eq(1, _H_Logged("SUCCESS InputProbe Send comparison finished (pass=1)."), "end logged")
	_H_Eq("step 8/8 0s", _H.Gui.Texts[3].Value, "the progress line stops on the last step")
	_H_Eq("begin input_probe", _H.Clip[1], "the clipboard is held")
	_H_Eq("write", _H.Clip[2], "the payload is published")
	_H_Eq("restore snapshot 41 9 input_probe", _H.Clip[3], "and given back")
	_H_Eq(3, _H.Clip.Length, "once")
}

_Case_send_default_reps() {
	Result := InputProbe_RunSendComparison()
	_H_Eq(8, Result["rows"][1]["n"], "eight repetitions by default")
}

_Case_send_fail() {
	global _H
	_H.Drop := "j"
	Result := InputProbe_RunSendComparison(1)
	_H_Eq("done", Result["state"], "a lossy run still finishes")
	_H_Eq(0, Result["pass"], "a dropped key fails the run")
	_H_Eq("expansion", Result["rows"][1]["scenario"], "first row")
	_H_Eq(1, Result["rows"][1]["lost"], "one key lost")
	_H_Eq(1, Result["rows"][1]["timeout"], "and never settled")
	_H_Eq(1, _H_Logged("SUCCESS InputProbe Send comparison finished (pass=0)."), "verdict logged")
}

_Case_send_clipboard_refused() {
	global _H
	for Refusal in ["busy", "image", "token", "save", "publish", "sequence"] {
		_H_Reset()
		_H.ClipBusy := Refusal == "busy"
		_H.ClipImage := Refusal == "image"
		if (Refusal == "token")
			_H.Token := 0
		if (Refusal == "save")
			_H.Saved := "__CB_SAVE_ERROR__"
		_H.Published := Refusal != "publish"
		if (Refusal == "sequence")
			_H.Sequence := 0
		Result := InputProbe_RunSendComparison(1)
		_H_Eq("done", Result["state"], Refusal . " keeps the run going")
		_H_Eq(6, Result["rows"].Length, Refusal . " skips only the paste")
		_H_Eq("prediction", Result["rows"][3]["scenario"], Refusal . " goes on with the prediction")
		_H_Eq(1, _H_Logged("send_compare scenario=paste skipped=clipboard_busy"), Refusal . " is recorded")
		_H_Eq("step 8/8 0s", _H.Gui.Texts[3].Value, Refusal . " still counts the skipped steps")
		Trace := ""
		for Entry in _H.Clip
			Trace .= Entry . ";"
		Expected := Refusal == "busy" || Refusal == "image" ? ""
			: Refusal == "token" ? "begin input_probe;"
			: Refusal == "save" ? "begin input_probe;end 9;"
			: "begin input_probe;write;end 9;"
		_H_Eq(Expected, Trace, Refusal . " releases exactly what it took and never restores")
	}
}

_Case_send_no_window() {
	global _H, _InputProbeBusy
	_H.WaitActive := 0
	Result := InputProbe_RunSendComparison(1)
	_H_Eq("aborted", Result["state"], "state")
	_H_Eq("foreground", Result["reason"], "reason")
	_H_Eq(0, _H.Sends.Length, "nothing is typed")
	_H_Eq(0, _InputProbeBusy, "released")
	_H_Eq(1, _H_Logged("the check window could not take the focus"), "logged")
}

_Case_send_focus_lost() {
	global _H, _InputProbeBusy
	; The focus goes away once the second repetition has been sent.
	_H.Owns := (Index) => _H.Sends.Length < 3
	Result := InputProbe_RunSendComparison(2)
	_H_Eq("aborted", Result["state"], "state")
	_H_Eq("foreground", Result["reason"], "reason")
	_H_Eq(0, Result["pass"], "no pass")
	_H_Eq(0, Result["rows"].Length, "no row from a partial series")
	_H_Eq(3, _H.Sends.Length, "nothing is typed after the loss")
	_H_Eq(1, _H.Gui.Destroyed, "destroyed")
	_H_Eq(0, _InputProbeBusy, "released")
	_H_Eq(1, _H_Logged("WARN InputProbe Send comparison aborted: foreground."), "logged")
}

_Case_send_lost_in_warmup() {
	global _H
	_H.Owns := (Index) => _H.Sends.Length < 1
	Result := InputProbe_RunSendComparison(2)
	_H_Eq("foreground", Result["reason"], "reason")
	_H_Eq(1, _H.Sends.Length, "only the warm-up was typed")
}

_H_Skip(Keys) {
	global _H
	_H.Gui.Texts[4].Events[1].Callback.Call()
}

_Case_send_skipped() {
	global _H, _InputProbeBusy
	_H.OnSend := _H_Skip
	Result := InputProbe_RunSendComparison(2)
	_H_Eq("aborted", Result["state"], "state")
	_H_Eq("skipped", Result["reason"], "the person's skip is the reason")
	_H_Eq(1, _H.Sends.Length, "stops at the next admission")
	_H_Eq(0, _InputProbeBusy, "released")
	; Past the warm-up, the log says why the comparison stopped
	_H_Reset()
	_H.OnSend := (Keys) => _H.Sends.Length == 2 ? _H_Skip(Keys) : 0
	_H_Eq("skipped", InputProbe_RunSendComparison(2)["reason"], "skipped in a measured repetition")
	_H_Eq(1, _H_Logged("WARN InputProbe Send comparison aborted: skipped."), "the log says it was skipped")
}

; The window can be clicked before it has the keyboard.
_Case_skipped_while_opening() {
	global _H, _InputProbeBusy
	for Check in [InputProbe_RunSendComparison.Bind(1), InputProbe_RunHookOrder] {
		_H_Reset()
		_H.OnWait := () => _H_Skip("")
		Result := Check.Call()
		_H_Eq("aborted:skipped:0", Result["state"] . ":" . Result["reason"] . ":" . Result["pass"], "check " . A_Index)
		_H_Eq(1, _H_Logged("aborted: skipped."), "the log says it was skipped")
		_H_Eq(0, _H_Logged("focus"), "and no lost focus")
		_H_Eq(0, _H.Sends.Length, "nothing is typed")
		_H_Eq(1, _H.Gui.Destroyed, "the window goes")
		_H_Eq(0, _InputProbeBusy, "released")
	}
	; A skip wins over a pause that comes with it, as it does later in a check
	_H_Reset()
	_H.OnWait := () => (_H_Skip(""), Suspend(true))
	_H_Eq("skipped", InputProbe_RunHookOrder()["reason"], "the person's answer is told first")
	; The menu command says nothing of a check the person skipped
	_H_Reset()
	_H.Answers := ["Yes"], _H.OnWait := () => _H_Skip("")
	InputProbe_SendComparisonCommand()
	_H_Eq(1, _H.Boxes.Length, "only the question before the check")
}

_Case_send_paused() {
	global _H
	_H.OnSend := (Keys) => Suspend(true)
	Result := InputProbe_RunSendComparison(2)
	_H_Eq("aborted", Result["state"], "state")
	_H_Eq("paused", Result["reason"], "reason")
	_H_Eq(1, _H.Sends.Length, "nothing more is typed once paused")
}
