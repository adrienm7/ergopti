; diagnostics/engine/field_run/input_probe.ahk

; ==============================================================================
; MODULE: Input Probe
; DESCRIPTION:
; Two opt-in, one-click checks of the Debug menu that settle the open questions
; of the Windows input-hook architecture with real measurements:
;   - "Measure SendEvent vs SendInput": types the shapes the driver really sends
;     (hotstring expansion burst, paste, prediction, a rival key during the
;     send) into a window the check owns, once per send primitive, and records
;     exactness, lost and interleaved keys and latency.
;   - "Record keyboard hook order": records which of two low-level keyboard
;     hooks sees a key first, before and after a SendInput, whose rehook moves
;     AutoHotkey's hook to the front of the chain.
; The driver's behaviour is unchanged: nothing here is reachable except from the
; two menu rows.
;
; FEATURES & RATIONALE:
; 1. Controlled target: every key goes into an Edit of a window the check opens,
;    owns and checks as foreground and focused before each repetition. The
;    check refuses to start while a modifier key or Caps Lock is on, or while the
;    driver is paused (a pause disarms the hotkey the hook check relies on).
; 2. Privacy: the evidence record holds counts, timings and enumerated states
;    only. The synthetic payloads are never written to the log.
; 3. Pure cores: the classification of what reached the Edit, the percentiles
;    and the hook verdict are plain functions, replayed by the unit suite.
; 4. The hook check detects the order by suppression. Its test hook is installed
;    after AutoHotkey's, so it runs first and sees the probe key; once a
;    SendInput has reinstalled AutoHotkey's hook, AutoHotkey runs first and its
;    hotkey swallows the key before the test hook can see it. When another
;    AutoHotkey keyboard hook runs, SendInput falls back to SendEvent and
;    nothing moves: the record says so ("rehook=no").
; 5. Progress: each check announces its time (input_probe_*_estimate_ms) and
;    then counts down from it in a line of its own window, « Test 3/8 — about
;    6 s left », redrawn between repetitions and only when its text changes.
;    It is a static text: the field the check types into keeps the keyboard,
;    and nothing is redrawn while a key is being sent or judged.
; 6. Skip: the window says what it does and offers « Passer ce test », a
;    static text that never takes the focus; a click stops the check at its
;    next admission with the reason "skipped" (field report 2026-12-09).
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../../../core/events/boot_clock.ahk
#Include ../../../platform/input/probe_native.ahk
#Include ../test_progress.ahk





; ======================================
; ======================================
; ======= 1/ Constants and state =======
; ======================================
; ======================================

; Logger tag of every line the checks write; the maintainer filters on it.
global INPUT_PROBE_TAG := "InputProbe"

; Repetitions of each scenario under each send primitive.
global INPUT_PROBE_REPS := 8

; How long one repetition may take to show its complete text, rival key included.
global INPUT_PROBE_SETTLE_TIMEOUT_MS := 2000

; The key a simulated rival typist sends in the middle of the burst.
global INPUT_PROBE_RIVAL_CHAR := "#"

; The two send primitives under comparison.
global INPUT_PROBE_MODES := ["Input", "Event"]

; The hook check's probe key: F24, which no layout, shortcut or tap-hold of the
; driver uses. Virtual key and scan code are both pinned because AutoHotkey's
; hook matches a key declared by scan code on the scan code alone.
global INPUT_PROBE_HOOK_VK := 0x87
global INPUT_PROBE_HOOK_KEYS := "{vk87sc076}"
global INPUT_PROBE_HOOK_HOTKEY := "*SC076"

; How long the hook check waits for the hotkey to fire after one injected key.
global INPUT_PROBE_HOOK_WAIT_MS := 500

; The hook check's injections, the steps of its progress line: before,
; during and after a SendInput, then the control.
global INPUT_PROBE_HOOK_INJECTIONS := 4

; At most one check runs at a time.
global _InputProbeBusy := false

; Counters the hook callback and the probe hotkey increment.
global _InputProbeHookSeen := 0
global _InputProbeHookFired := 0





; ============================================
; ============================================
; ======= 2/ Pure helpers (unit suite) =======
; ============================================
; ============================================

; Sorted copy of a numeric array (Array.Sort does not exist in AutoHotkey 2.0).
; @param Values {Array}
; @returns {Array}
InputProbe_SortedCopy(Values) {
	Sorted := []
	for Value in Values {
		Index := Sorted.Length
		Sorted.Push(Value)
		while (Index >= 1 && Sorted[Index] > Value) {
			Sorted[Index + 1] := Sorted[Index]
			Index -= 1
		}
		Sorted[Index + 1] := Value
	}
	return Sorted
}

; Nearest-rank percentile of a numeric array.
; @param Values {Array}
; @param Percent {Number} 0 to 100.
; @returns {Number} 0 for an empty array.
InputProbe_Percentile(Values, Percent) {
	if (Values.Length = 0)
		return 0
	Sorted := InputProbe_SortedCopy(Values)
	Rank := Ceil(Percent / 100 * Sorted.Length)
	if (Rank < 1)
		Rank := 1
	if (Rank > Sorted.Length)
		Rank := Sorted.Length
	return Sorted[Rank]
}

; Judges the text that reached the target against the text that should have.
; A rival key sent in the middle of the burst is exact when it landed after the
; whole burst and interleaved when it landed inside it.
; @param Expected {String} What the burst alone should leave.
; @param Actual {String} What the Edit holds.
; @param Rival {String} The rival key, "" when the scenario has none.
; @returns {Map} kind = ok | lost | interleaved | garbled, lost = missing count.
InputProbe_ClassifyText(Expected, Actual, Rival := "") {
	Result := Map("kind", "ok", "lost", 0)
	if (Rival == "") {
		if (Actual == Expected)
			return Result
		Cleaned := Actual
	} else {
		if (Actual == Expected . Rival)
			return Result
		Cleaned := StrReplace(Actual, Rival, "")
		if (Cleaned == Expected && InStr(Actual, Rival)) {
			Result["kind"] := "interleaved"
			return Result
		}
	}
	Missing := StrLen(Expected) - StrLen(Cleaned)
	; A rival key that never arrived is a key the user lost, unless the text is
	; also longer than it should be, which is no clean loss
	if (Missing >= 0 && Rival != "" && !InStr(Actual, Rival))
		Missing += StrLen(Rival)
	if (Missing > 0) {
		Result["kind"] := "lost"
		Result["lost"] := Missing
		return Result
	}
	Result["kind"] := "garbled"
	return Result
}

; Whether the burst and its rival key have all reached the target, in any order.
; @param Expected {String} What the burst alone should leave.
; @param Actual {String} What the Edit holds.
; @param Rival {String} The rival key, "" when the scenario has none.
; @returns {Boolean}
InputProbe_TextIsComplete(Expected, Actual, Rival := "") {
	Kind := InputProbe_ClassifyText(Expected, Actual, Rival)["kind"]
	return Kind == "ok" || Kind == "interleaved"
}

; Folds the repetitions of one scenario under one primitive into a row.
; @param Scenario {String}
; @param Mode {String}
; @param Reps {Array} Maps { kind, lost, ret_us, settle_us } (settle_us -1 = none).
; @returns {Map}
InputProbe_SummarizeRow(Scenario, Mode, Reps) {
	Row := Map("scenario", Scenario, "mode", Mode, "n", Reps.Length, "exact", 0,
		"lost", 0, "interleaved", 0, "garbled", 0, "timeout", 0)
	Settles := []
	Returns := []
	for Rep in Reps {
		switch Rep["kind"] {
			case "ok":
				Row["exact"] += 1
			case "lost":
				Row["lost"] += Rep["lost"]
			case "interleaved":
				Row["interleaved"] += 1
			default:
				Row["garbled"] += 1
		}
		if (Rep["settle_us"] < 0)
			Row["timeout"] += 1
		else
			Settles.Push(Rep["settle_us"])
		Returns.Push(Rep["ret_us"])
	}
	Row["settle_med_us"] := InputProbe_Percentile(Settles, 50)
	Row["settle_p95_us"] := InputProbe_Percentile(Settles, 95)
	Row["settle_max_us"] := InputProbe_Percentile(Settles, 100)
	Row["ret_med_us"] := InputProbe_Percentile(Returns, 50)
	return Row
}

; Whether a row proves the primitive exact. The rival scenario is evidence, not
; a requirement: an interleaved rival key is the very thing it measures.
; @param Row {Map}
; @returns {Boolean}
InputProbe_RowPasses(Row) {
	if (Row["scenario"] == "rival")
		return true
	return Row["exact"] == Row["n"]
}

; Compact evidence line of one row. Counts and timings only.
; @param Row {Map}
; @returns {String}
InputProbe_RowRecord(Row) {
	return Format("send_compare scenario={1} mode={2} n={3} exact={4} lost={5} interleaved={6}"
		. " garbled={7} timeout={8} return_med_us={9} settle_med_us={10} settle_p95_us={11}"
		. " settle_max_us={12}", Row["scenario"], Row["mode"], Row["n"], Row["exact"],
		Row["lost"], Row["interleaved"], Row["garbled"], Row["timeout"], Row["ret_med_us"],
		Row["settle_med_us"], Row["settle_p95_us"], Row["settle_max_us"])
}

; Which hook ran first in one phase of the hook check.
; The probe hotkey must have fired, or the phase proves nothing.
; @param Seen {Integer} Times the test hook saw the key.
; @param Fired {Integer} Times AutoHotkey's hotkey fired.
; @returns {String} test_first | ahk_first | inconclusive
InputProbe_HookPhaseOrder(Seen, Fired) {
	if (Fired < 1)
		return "inconclusive"
	return Seen >= 1 ? "test_first" : "ahk_first"
}

; Verdict of the whole hook check.
; @param Before {Map} seen, fired before the SendInput.
; @param During {Map} seen, fired while the SendInput ran.
; @param After {Map} seen, fired after it.
; @param Control {Map} seen, fired after the test hook was installed again.
; @returns {Map} before, after, control, changed (yes|no|unknown), rehook
;   (yes|no), conclusive (Boolean).
InputProbe_HookVerdict(Before, During, After, Control) {
	Verdict := Map()
	Verdict["before"] := InputProbe_HookPhaseOrder(Before["seen"], Before["fired"])
	Verdict["after"] := InputProbe_HookPhaseOrder(After["seen"], After["fired"])
	Verdict["control"] := InputProbe_HookPhaseOrder(Control["seen"], Control["fired"])
	; AutoHotkey's hook is removed for the duration of a real SendInput, so its
	; hotkey cannot fire; a hotkey that fires means SendInput fell back to
	; SendEvent because another AutoHotkey keyboard hook runs.
	Verdict["rehook"] := During["fired"] < 1 ? "yes" : "no"
	if (Verdict["before"] == "test_first" && Verdict["after"] == "ahk_first")
		Verdict["changed"] := "yes"
	else if (Verdict["before"] == "test_first" && Verdict["after"] == "test_first")
		Verdict["changed"] := "no"
	else
		Verdict["changed"] := "unknown"
	Verdict["conclusive"] := Verdict["before"] == "test_first"
		&& Verdict["control"] == "test_first" && Verdict["after"] != "inconclusive"
	return Verdict
}

; Compact evidence line of the hook check. Counts and enumerated states only.
; @param Before {Map}
; @param During {Map}
; @param After {Map}
; @param Control {Map}
; @param Verdict {Map}
; @returns {String}
InputProbe_HookRecord(Before, During, After, Control, Verdict) {
	return Format("hook_order before={1}(seen={2},fired={3}) during_input(seen={4},fired={5})"
		. " after={6}(seen={7},fired={8}) control={9}(seen={10},fired={11}) changed={12}"
		. " rehook={13} conclusive={14}", Verdict["before"], Before["seen"], Before["fired"],
		During["seen"], During["fired"], Verdict["after"], After["seen"], After["fired"],
		Verdict["control"], Control["seen"], Control["fired"], Verdict["changed"],
		Verdict["rehook"], Verdict["conclusive"] ? 1 : 0)
}





; ============================================
; ============================================
; ======= 3/ Shared plumbing of the checks ===
; ============================================
; ============================================

; Why a check must not start now.
; @returns {String} "" when it may start, else busy | paused | keys_held.
_IP_Admission() {
	global _InputProbeBusy
	if _InputProbeBusy
		return "busy"
	if A_IsSuspended
		return "paused"
	for KeyName in ["Ctrl", "Alt", "Shift", "LWin", "RWin", "SC138"] {
		if KS_IsDown(KeyName)
			return "keys_held"
	}
	if KS_CapsLockToggleState()
		return "keys_held"
	return ""
}

; Admission and reservation share one short non-interruptible section. Restore
; the caller's thread mode before any window construction or diagnostic I/O.
_IP_TryAcquire(AdmissionFn := 0) {
	global _InputProbeBusy
	PreviousCritical := Critical("On")
	try {
		if _InputProbeBusy
			return "busy"
		Reason := IsObject(AdmissionFn) ? AdmissionFn.Call() : _IP_Admission()
		if Reason == ""
			_InputProbeBusy := true
		return Reason
	} finally
		Critical(PreviousCritical)
}

; Opens the window the check types into and makes it the foreground window.
; @param Refusal {String} Receives why there is none: paused | skipped | foreground.
; @returns {Map|Integer} { gui, edit, owner }, 0 when native target admission failed.
_IP_OpenTarget(&Refusal := "") {
	; Paused, no window is built at all
	if A_IsSuspended {
		Refusal := "paused"
		return 0
	}
	Window := Gui("", WindowTitle(t("input_probe.title")))
	; What happens, before anything is typed (field report 2026-12-09)
	Window.AddText("w560", t("field_check.scratch.instruction"))
	; A screen reader names an Edit by the text just before it.
	Window.AddText("w560", t("input_probe.field_label"))
	Field := Window.AddEdit("w560 r6")
	; The progress line: a static text, so redrawing it never moves the focus.
	Status := Window.AddText("w560", "")
	; « Passer ce test »: a static text with a click, so it never takes the
	; focus the typed keys need, as the macOS scratch window's button does not.
	Skip := Window.AddText("w560", t("field_check.scratch.skip"))
	Skip.SetFont("underline")
	Owner := { Active: true, Retired: false, Skipped: false, Gui: Window, Edit: Field, Hwnd: Window.Hwnd,
		CloseCallback: 0, SkipCallback: 0 }
	Target := Map("gui", Window, "edit", Field, "owner", Owner, "status", Status, "skip", Skip)
	Owner.CloseCallback := _IP_TargetClose.Bind(Owner)
	Owner.SkipCallback := _IP_TargetSkip.Bind(Owner)
	Accepted := false
	try {
		Window.OnEvent("Close", Owner.CloseCallback)
		Skip.OnEvent("Click", Owner.SkipCallback)
		if A_IsSuspended || !_IP_TargetOwnerCurrent(Owner)
			return 0
		Window.Show("w600")
		if A_IsSuspended || !_IP_TargetOwnerCurrent(Owner)
			return 0
		; The shared present step forces the foreground past the focus lock a tray
		; click leaves behind, and logs a refusal; a bare WinActivate does neither.
		WMPresentWindow(Window)
		if A_IsSuspended || !_IP_TargetOwnerCurrent(Owner)
			return 0
		if !InputProbeNativeWaitActive(Window.Hwnd, 3)
			return 0
		if A_IsSuspended || !_IP_TargetOwnerCurrent(Owner)
			return 0
		Field.Focus()
		if _IP_TargetAdmission(Target) != ""
			return 0
		Accepted := true
		return Target
	} finally {
		if !Accepted {
			; The window can be skipped before it has the keyboard, and only its owner
			; knows that it was
			Refusal := Owner.Skipped ? "skipped" : A_IsSuspended ? "paused" : "foreground"
			_IP_DestroyTarget(Target)
		}
	}
}

; Pure authority is separate from the geometric predicate, which is also used
; to prove a private destination while the driver is paused.
; @param Owner {Object} The exact factory-owned native target.
; @returns {Boolean}
_IP_TargetOwnerCurrent(Owner) {
	return Owner.Active && !Owner.Retired
}

; Preserve native Close-as-Hide while retiring its input authority first.
; @param Owner {Object}
; @param GuiObj {Gui} The actual native event owner.
_IP_TargetClose(Owner, GuiObj, *) {
	PreviousCritical := Critical("On")
	try {
		if !Owner.Active || Owner.Gui != GuiObj
			return false
		Owner.Retired := true
	} finally {
		Critical(PreviousCritical)
	}
	GuiObj.Hide()
	return true
}

; « Passer ce test »: the person skips the check, which stops at its next
; admission and reports the reason "skipped" (_IP_SkippedReason).
; @param Owner {Object}
_IP_TargetSkip(Owner, *) {
	PreviousCritical := Critical("On")
	try {
		if !Owner.Active || Owner.Retired
			return false
		Owner.Skipped := true
		Owner.Retired := true
	} finally {
		Critical(PreviousCritical)
	}
	try LoggerInfo(INPUT_PROBE_TAG, "The person skipped the input probe from its window.")
	return true
}

; The reason a check that did not finish reports: "skipped" when the person
; skipped it from its window, else the reason it stopped with.
; @param Target {Map|Integer}
; @param Result {Map} state, reason.
_IP_SkippedReason(Target, Result) {
	if IsObject(Target) && Target["owner"].Skipped && Result["state"] != "done" {
		Result["reason"] := "skipped"
		Result["pass"] := false
	}
}

; Break the event/owner cycle before disposing only the retained native target.
; @param Target {Map}
_IP_DestroyTarget(Target) {
	Owner := Target["owner"]
	Owner.Active := false
	CloseCallback := Owner.CloseCallback
	Owner.CloseCallback := 0
	SkipCallback := Owner.SkipCallback
	Owner.SkipCallback := 0
	try {
		if IsObject(CloseCallback)
			Target["gui"].OnEvent("Close", CloseCallback, 0)
		if IsObject(SkipCallback) && Target.Has("skip")
			Target["skip"].OnEvent("Click", SkipCallback, 0)
	} finally {
		Target["gui"].Destroy()
	}
}

; A focus query can yield; recheck RAM authority and native pause afterwards.
; @param Target {Map}
; @returns {String} Empty when admitted, otherwise an existing abort reason.
_IP_TargetAdmission(Target) {
	if A_IsSuspended
		return "paused"
	Owner := Target["owner"]
	if !_IP_TargetOwnerCurrent(Owner) || Owner.Gui != Target["gui"] || Owner.Edit != Target["edit"]
		return "foreground"
	try Ready := Owner.Hwnd == Target["gui"].Hwnd && _IP_TargetReady(Target)
	catch Any as Failure {
		if A_IsSuspended
			return "paused"
		if !_IP_TargetOwnerCurrent(Owner)
			return "foreground"
		throw Failure
	}
	if A_IsSuspended
		return "paused"
	if !Ready || !_IP_TargetOwnerCurrent(Owner)
			|| Owner.Gui != Target["gui"] || Owner.Edit != Target["edit"]
		return "foreground"
	return ""
}

; Whether the target still owns the keyboard.
; @param Target {Map}
; @returns {Boolean}
_IP_TargetReady(Target) {
	return InputProbeNativeOwnsKeyboard(Target["gui"].Hwnd, Target["edit"].Hwnd)
}

; Replaces the Edit's text and puts the caret at its end.
; @param Target {Map}
; @param Text {String}
_IP_Reset(Target, Text) {
	Target["edit"].Value := Text
	Length := StrLen(Text)
	SendMessage(0xB1, Length, Length, Target["edit"].Hwnd)
}

; Sends Keys through the named primitive at SendLevel 0 like the driver's own
; output, optionally as the uninterruptible transaction the hotstring burst is.
; @param Keys {String}
; @param Mode {String} Input | Event (the AutoHotkey send mode)
; @param Atomic {Boolean} Hold Critical across the send.
_IP_Send(Keys, Mode, Atomic) {
	PreviousLevel := A_SendLevel
	SendLevel(0)
	PreviousCritical := Atomic ? Critical("On") : 0
	try {
		if (Mode == "Input")
			TextSender_SendBatch(Keys)
		else
			SendEvent(Keys)
	} finally {
		if Atomic
			Critical(PreviousCritical)
		SendLevel(PreviousLevel)
	}
	return true
}

; Sends Keys through the TextSender funnel with its primitive swapped for Mode:
; the path the predictions take.
; @param Keys {String}
; @param Mode {String}
_IP_SendThroughFunnel(Keys, Mode) {
	global _AHK_SendBatch
	PreviousCritical := Critical("On")
	Saved := _AHK_SendBatch
	_AHK_SendBatch := (Payload) => (Mode == "Input" ? TextSender_SendBatch(Payload) : SendEvent(Payload))
	try
		return _TextSenderSendBatch(Keys, "input probe", true)
	finally {
		_AHK_SendBatch := Saved
		Critical(PreviousCritical)
	}
}

; Sends the simulated rival key from a timer, the way another thread of the
; driver would while an interruptible burst is still being typed.
_IP_RivalFire(Work := unset) {
	global INPUT_PROBE_RIVAL_CHAR
	if !IsSet(Work)
		return false
	try {
		if _IP_RepAdmission(Work) != ""
			return false
		SendEvent("{Text}" . INPUT_PROBE_RIVAL_CHAR)
		return true
	} catch Any as Failure {
		; A timer failure is not quiet evidence: the repetition rethrows it
		; before it can classify or publish an affirmative measurement.
		if !IsObject(Work.Failure)
			Work.Failure := Failure
		return false
	}
}

; Pure local authority is rechecked after every yielding focus observation.
_IP_RepAuthority(Work) {
	if IsObject(Work.Failure)
		throw Work.Failure
	if Work.Refusal != ""
		return Work.Refusal
	Reason := ""
	if A_IsSuspended
		Reason := "paused"
	else if !Work.Active
		Reason := "foreground"
	else if Work.HasParent {
		Owner := Work.Parent
		if !IsObject(Owner) || !Owner.HasOwnProp("Active") || !Owner.HasOwnProp("Retired")
				|| !Owner.HasOwnProp("Gui") || !Owner.HasOwnProp("Edit") || !Owner.HasOwnProp("Hwnd")
			Reason := "foreground"
		else if !_IP_TargetOwnerCurrent(Owner) || Owner.Gui != Work.Target["gui"]
				|| Owner.Edit != Work.Target["edit"] || Owner.Hwnd != Work.Hwnd
			Reason := "foreground"
	}
	if Reason != ""
		Work.Refusal := Reason
	return Reason
}

_IP_RepAdmission(Work) {
	Reason := _IP_RepAuthority(Work)
	if Reason != ""
		return Reason
	Reason := Work.HasParent ? _IP_TargetAdmission(Work.Target)
		: (Work.Hwnd == Work.Target["gui"].Hwnd && Work.EditHwnd == Work.Target["edit"].Hwnd
			&& _IP_TargetReady(Work.Target) ? "" : "foreground")
	After := _IP_RepAuthority(Work)
	if After != ""
		return After
	if Reason != ""
		Work.Refusal := Reason
	return Reason
}

_IP_RepAbort(Reason) {
	return Map("kind", Reason, "lost", 0, "ret_us", 0, "settle_us", -1)
}

; Reads the performance counter for the probe's own stopwatch. Not
; _IP_Now(): that opens a hot-path profiler segment, which the profiler
; contract requires to be closed and reported, and a probe timing is neither.
; @returns {Integer} Raw QPC ticks.
_IP_Now() {
	return PerfClockTicks()
}

; Ticks to microseconds.
; @param Ticks {Integer} QPC ticks.
; @param Frequency {Integer} QPC frequency.
; @returns {Integer}
_IP_Micros(Ticks, Frequency) {
	return Ticks * 1000000 // Frequency
}

; Runs one repetition of a scenario under one primitive.
; @param Target {Map}
; @param Spec {Map} prefill, expected, rival, atomic, send (callable taking Mode).
; @param Mode {String}
; @param Frequency {Integer} QPC frequency.
; @param ParentOwner {Object|unset} Explicit factory authority for public calls.
; @returns {Map} kind, lost, ret_us, settle_us; paused/foreground mean abort.
_IP_RunRep(Target, Spec, Mode, Frequency, ParentOwner := unset) {
	global INPUT_PROBE_SETTLE_TIMEOUT_MS
	Work := {Active: true, HasParent: IsSet(ParentOwner), Parent: IsSet(ParentOwner) ? ParentOwner : 0,
		Target: Map("gui", Target["gui"], "edit", Target["edit"]), Hwnd: Target["gui"].Hwnd,
		EditHwnd: Target["edit"].Hwnd, Callback: 0, Refusal: "", Failure: 0}
	if Work.HasParent
		Work.Target["owner"] := ParentOwner
	try {
		if (Reason := _IP_RepAdmission(Work)) != ""
			return _IP_RepAbort(Reason)
		_IP_Reset(Work.Target, Spec["prefill"])
		if !_IP_TargetReady(Work.Target)
			return Map("kind", "foreground", "lost", 0, "ret_us", 0, "settle_us", -1)
		if (Reason := _IP_RepAdmission(Work)) != ""
			return _IP_RepAbort(Reason)
		Expected := Spec["expected"]
		Rival := Spec["rival"]
		Start := _IP_Now()
		if (Reason := _IP_RepAdmission(Work)) != ""
			return _IP_RepAbort(Reason)
		if (Rival != "") {
			Work.Callback := _IP_RivalFire.Bind(Work)
			TimerSetCallback(Work.Callback, -1)
		}
		if (Reason := _IP_RepAdmission(Work)) != ""
			return _IP_RepAbort(Reason)
		Spec["send"].Call(Mode)
		ReturnTicks := _IP_Now() - Start
		if (Reason := _IP_RepAdmission(Work)) != ""
			return _IP_RepAbort(Reason)
		SettleTicks := -1
		; A slow PC is still typing after any fixed wait: judging the text then
		; reported a garbled output that never happened.
		Deadline := Start + Frequency * INPUT_PROBE_SETTLE_TIMEOUT_MS // 1000
		while (_IP_Now() < Deadline) {
			if (Reason := _IP_RepAdmission(Work)) != ""
				return _IP_RepAbort(Reason)
			if InputProbe_TextIsComplete(Expected, Work.Target["edit"].Value, Rival) {
				SettleTicks := _IP_Now() - Start
				break
			}
			Sleep(-1)
		}
		if (Reason := _IP_RepAdmission(Work)) != ""
			return _IP_RepAbort(Reason)
		Actual := Work.Target["edit"].Value
		if (Reason := _IP_RepAdmission(Work)) != ""
			return _IP_RepAbort(Reason)
		Judged := InputProbe_ClassifyText(Expected, Actual, Rival)
		return Map("kind", Judged["kind"], "lost", Judged["lost"],
			"ret_us", _IP_Micros(ReturnTicks, Frequency),
			"settle_us", SettleTicks < 0 ? -1 : _IP_Micros(SettleTicks, Frequency))
	} finally {
		; Invalidate before cancellation can yield. A late callback sees only its
		; retired Work; it cannot act on or cancel a successor's unique callback.
		Work.Active := false
		Callback := Work.Callback
		Work.Callback := 0
		if IsObject(Callback)
			TimerSetCallback(Callback, 0)
	}
}

; Starts the progress line of a check over its announced time split into steps.
; @param Target {Map} The check's window ("status" is its progress text).
; @param EstimateMs {Integer} The announced time (its input_probe_*_estimate_ms timing).
; @param Steps {Integer} The check's steps.
; @returns {Object} The progress state.
_IP_ProgressStart(Target, EstimateMs, Steps) {
	Progress := {Target: Target, Plan: TestProgress_EvenPlan(Integer(EstimateMs), Steps),
		Done: 0, StepStart: A_TickCount, Shown: ""}
	_IP_ProgressShow(Progress)
	return Progress
}

; Redraws the progress line when its text changed.
; @param Progress {Object}
; @returns {Boolean} True when the line was redrawn.
_IP_ProgressShow(Progress) {
	Text := TestProgress_Text(Progress.Plan, Progress.Done, A_TickCount - Progress.StepStart)
	if (Text == Progress.Shown)
		return false
	Progress.Shown := Text
	Progress.Target["status"].Value := Text
	return true
}

; Counts finished steps (a skipped scenario finishes all of its own) and redraws.
; @param Progress {Object}
; @param Steps {Integer}
_IP_ProgressStep(Progress, Steps := 1) {
	Progress.Done := Min(Progress.Done + Steps, Progress.Plan.Length)
	Progress.StepStart := A_TickCount
	return _IP_ProgressShow(Progress)
}

; Whole seconds a check announces: its estimate, rounded up.
; @param EstimateMs {Integer} The announced time (its input_probe_*_estimate_ms timing).
; @returns {Integer}
_IP_AnnouncedSeconds(EstimateMs) {
	return TestProgress_SecondsLeft([Integer(EstimateMs)], 0, 0)
}

; The scenarios of the send comparison. Payloads are synthetic and mix ASCII,
; accented letters, a narrow no-break space and a euro sign so that the Unicode
; route is exercised; none of it is ever logged.
; @returns {Array} Maps { id, spec }.
_IP_Scenarios() {
	global INPUT_PROBE_RIVAL_CHAR
	Replacement := "d" . Chr(0xE9) . "j" . Chr(0xE0) . " vu" . Chr(0x202F) . "ab" . Chr(0x20AC) . "cdefghij"
	Prediction := "Bonjour, " . Chr(0xE7) . "a marche " . Chr(0xE0) . " merveille" . Chr(0x2019) . "s test."
	Pasted := "Coll" . Chr(0xE9) . " " . Chr(0x20AC) . "12 " . Chr(0x2014) . " texte de v" . Chr(0xE9) . "rification"
	Prefill := "xxxxx"
	Burst := "{Backspace 5}{Text}" . Replacement
	Scenarios := []
	Scenarios.Push(Map("id", "expansion", "spec", Map("prefill", Prefill, "expected", Replacement,
		"rival", "", "send", (Mode) => _IP_Send(Burst, Mode, true))))
	Scenarios.Push(Map("id", "paste", "spec", Map("prefill", "", "expected", Pasted,
		"rival", "", "send", (Mode) => _IP_Send("^v", Mode, true), "clipboard", Pasted)))
	Scenarios.Push(Map("id", "prediction", "spec", Map("prefill", "", "expected", Prediction,
		"rival", "", "send", (Mode) => _IP_SendThroughFunnel("{Text}" . Prediction, Mode))))
	Scenarios.Push(Map("id", "rival", "spec", Map("prefill", Prefill, "expected", Replacement,
		"rival", INPUT_PROBE_RIVAL_CHAR, "send", (Mode) => _IP_Send(Burst, Mode, false))))
	return Scenarios
}





; =============================================
; =============================================
; ======= 4/ Send comparison ==================
; =============================================
; =============================================

; Measures every scenario under both send primitives.
; Headless of dialogs: the menu command wraps it.
; @param Reps {Integer} Repetitions per scenario and primitive.
; @returns {Map} state = done | aborted, reason, rows, pass.
InputProbe_RunSendComparison(Reps := 0) {
	global _InputProbeBusy, INPUT_PROBE_TAG, INPUT_PROBE_REPS, INPUT_PROBE_MODES
	Result := Map("state", "aborted", "reason", "", "rows", [], "pass", false)
	if (Reps < 1)
		Reps := INPUT_PROBE_REPS
	Reason := _IP_TryAcquire()
	if (Reason != "") {
		Result["reason"] := Reason
		try LoggerWarn(INPUT_PROBE_TAG, "Send comparison not run: {1}.", Reason)
		return Result
	}
	Target := 0
	try {
		try LoggerStart(INPUT_PROBE_TAG, "Send comparison started ({1} repetition(s) per scenario).", Reps)
		Target := _IP_OpenTarget(&Refusal)
		if !Target {
			Result["reason"] := Refusal
			if (Refusal == "foreground") {
				try LoggerWarn(INPUT_PROBE_TAG, "Send comparison aborted: the check window could not take the focus.")
				return Result
			}
			try LoggerWarn(INPUT_PROBE_TAG, "Send comparison aborted: {1}.", Refusal)
			return Result
		}
		Frequency := PerfClockFrequency()
		try LoggerEvidence(INPUT_PROBE_TAG, "send_compare context ahk={1} os={2} key_delay={3} send_level={4} reps={5}",
			A_AhkVersion, A_OSVersion, A_KeyDelay, A_SendLevel, Reps)
		Scenarios := _IP_Scenarios()
		Progress := _IP_ProgressStart(Target, TimingsGet("adapters", "input_probe_send_estimate_ms"), Scenarios.Length * INPUT_PROBE_MODES.Length)
		for Scenario in Scenarios {
			Reason := _IP_TargetAdmission(Target)
			if Reason != "" {
				Result["reason"] := Reason
				return Result
			}
			Spec := Scenario["spec"]
			Held := _IP_HoldClipboard(Spec)
			if (Held is String && Held == "skipped") {
				try LoggerEvidence(INPUT_PROBE_TAG, "send_compare scenario={1} skipped=clipboard_busy", Scenario["id"])
				_IP_ProgressStep(Progress, INPUT_PROBE_MODES.Length)
				continue
			}
			try {
				for Mode in INPUT_PROBE_MODES {
					Collected := []
					; One unmeasured warm-up repetition: the first send of a primitive
					; pays one-off costs that would hide its steady-state latency.
					Warmup := _IP_RunRep(Target, Spec, Mode, Frequency, Target["owner"])
					if (Warmup["kind"] == "foreground" || Warmup["kind"] == "paused") {
						Result["reason"] := Warmup["kind"]
						return Result
					}
					Loop Reps {
						Rep := _IP_RunRep(Target, Spec, Mode, Frequency, Target["owner"])
						if (Rep["kind"] == "foreground" || Rep["kind"] == "paused") {
							Result["reason"] := Rep["kind"]
							_IP_SkippedReason(Target, Result)
							try LoggerWarn(INPUT_PROBE_TAG, "Send comparison aborted: {1}.", Result["reason"])
							return Result
						}
						Collected.Push(Rep)
						; Between repetitions, never while a key is sent or judged.
						_IP_ProgressShow(Progress)
					}
					Row := InputProbe_SummarizeRow(Scenario["id"], Mode, Collected)
					Result["rows"].Push(Row)
					try LoggerEvidence(INPUT_PROBE_TAG, "{1}", InputProbe_RowRecord(Row))
					_IP_ProgressStep(Progress)
				}
			} finally
				_IP_ReleaseClipboard(Held)
		}
		Result["state"] := "done"
		Result["pass"] := true
		for Row in Result["rows"] {
			if !InputProbe_RowPasses(Row)
				Result["pass"] := false
		}
		try LoggerSuccess(INPUT_PROBE_TAG, "Send comparison finished (pass={1}).", Result["pass"] ? 1 : 0)
		return Result
	} finally {
		_IP_SkippedReason(Target, Result)
		if IsObject(Target)
			_IP_DestroyTarget(Target)
		_InputProbeBusy := false
	}
}

; Puts a scenario's clipboard payload in place under the clipboard owner.
; @param Spec {Map}
; @returns {Object|String} "" when the scenario needs no clipboard, "skipped"
;   when it cannot have it, else the held snapshot.
_IP_HoldClipboard(Spec) {
	if !Spec.Has("clipboard")
		return ""
	if (CB_IsBusy() || CB_HasImage())
		return "skipped"
	Token := CB_TryBeginPasteTransaction("input_probe")
	if !Token
		return "skipped"
	Saved := CB_SaveAll()
	if (Type(Saved) == "String" && Saved == "__CB_SAVE_ERROR__") {
		CB_EndOwnedTransaction(Token)
		return "skipped"
	}
	Published := CB_WriteTextWithReceipt(Spec["clipboard"], &OwnedSequence)
	if !Published || !OwnedSequence {
		; Neither a failed setter nor an unauthenticated publication authorizes
		; restoring over a clipboard which may now belong to another process.
		CB_EndOwnedTransaction(Token)
		return "skipped"
	}
	return Map("token", Token, "saved", Saved, "sequence", OwnedSequence)
}

; Gives the clipboard back to the user.
; @param Held {Object|String} What _IP_HoldClipboard returned.
_IP_ReleaseClipboard(Held) {
	if !(Held is Map)
		return
	CB_RestoreOwnedAllEventually(Held["saved"], Held["sequence"], Held["token"], "input_probe")
}





; ===========================================
; ===========================================
; ======= 5/ Keyboard hook order ============
; ===========================================
; ===========================================

; Low-level keyboard hook of the test: counts the probe key, passes everything on.
_IP_HookProc(Code, WParam, LParam) {
	global _InputProbeHookSeen, INPUT_PROBE_HOOK_VK
	if (Code >= 0 && (WParam == 0x100 || WParam == 0x104)
			&& NumGet(LParam, 0, "UInt") == INPUT_PROBE_HOOK_VK)
		_InputProbeHookSeen += 1
	return InputProbeNativeCallNext(Code, WParam, LParam)
}

; The probe hotkey. It has no other effect: its job is to swallow the key.
_IP_HookHotkey(*) {
	global _InputProbeHookFired
	_InputProbeHookFired += 1
}

; Injects the probe key once and reports what each side saw.
; @param Target {Map} The exact factory-owned target.
; @param Mode {String} Event | Input (the AutoHotkey send mode)
; @returns {Map} seen, fired, reason (empty when completed).
_IP_HookInject(Target, Mode) {
	global _InputProbeHookSeen, _InputProbeHookFired
	global INPUT_PROBE_HOOK_KEYS, INPUT_PROBE_HOOK_WAIT_MS
	_InputProbeHookSeen := 0
	_InputProbeHookFired := 0
	Reason := _IP_TargetAdmission(Target)
	if Reason != ""
		return Map("seen", 0, "fired", 0, "reason", Reason)
	PreviousLevel := A_SendLevel
	; Level 1 is above the probe hotkey's level 0, so the hotkey may fire on it.
	SendLevel(1)
	try {
		Reason := _IP_TargetAdmission(Target)
		if Reason != ""
			return Map("seen", _InputProbeHookSeen, "fired", _InputProbeHookFired, "reason", Reason)
		if (Mode == "Input")
			TextSender_SendBatch(INPUT_PROBE_HOOK_KEYS)
		else
			SendEvent(INPUT_PROBE_HOOK_KEYS)
	} finally
		SendLevel(PreviousLevel)
	Deadline := _IP_Now() + PerfClockFrequency() * INPUT_PROBE_HOOK_WAIT_MS // 1000
	while (_InputProbeHookFired < 1 && _IP_Now() < Deadline) {
		Reason := _IP_TargetAdmission(Target)
		if Reason != ""
			return Map("seen", _InputProbeHookSeen, "fired", _InputProbeHookFired, "reason", Reason)
		Sleep(TimingsGet("adapters", "input_probe_step_ms"))
	}
	Reason := _IP_TargetAdmission(Target)
	if Reason != ""
		return Map("seen", _InputProbeHookSeen, "fired", _InputProbeHookFired, "reason", Reason)
	; A key that AutoHotkey let through reaches the test hook within the same
	; send; the extra pause only lets a late callback land.
	Sleep(TimingsGet("adapters", "input_probe_settle_ms"))
	Reason := _IP_TargetAdmission(Target)
	return Map("seen", _InputProbeHookSeen, "fired", _InputProbeHookFired, "reason", Reason)
}

; Clear ownership only after the native hook is actually removed.
_IP_RemoveOwnedHook(&Hook, RemoveFn := 0) {
	if !Hook
		return
	if IsObject(RemoveFn)
		RemoveFn.Call(Hook)
	else
		InputProbeNativeHookRemove(Hook)
	Hook := 0
}

; A live hook must never retain a pointer to a freed callback. A refused native
; removal leaves both resources alive; the process owns them until it exits.
_IP_ReleaseHookResources(&Hook, &Callback, RemoveFn := 0, FreeFn := 0) {
	try _IP_RemoveOwnedHook(&Hook, RemoveFn)
	catch as Err {
		try LoggerError("InputProbe", "Hook removal failed; retaining its callback: {1}.", Err.Message)
		return false
	}
	if Callback {
		if IsObject(FreeFn)
			FreeFn.Call(Callback)
		else
			CallbackFree(Callback)
		Callback := 0
	}
	return true
}

; Records which hook runs first before and after a SendInput.
; @returns {Map} state = done | aborted, reason, verdict, record, pass.
InputProbe_RunHookOrder() {
	global _InputProbeBusy, INPUT_PROBE_TAG, INPUT_PROBE_HOOK_HOTKEY
	Result := Map("state", "aborted", "reason", "", "verdict", Map(), "record", "", "pass", false)
	Reason := _IP_TryAcquire()
	if (Reason != "") {
		Result["reason"] := Reason
		try LoggerWarn(INPUT_PROBE_TAG, "Hook order check not run: {1}.", Reason)
		return Result
	}
	Target := 0
	Callback := 0
	Hook := 0
	HotkeyOn := false
	try {
		try LoggerStart(INPUT_PROBE_TAG, "Hook order check started.")
		if A_IsSuspended {
			Result["reason"] := "paused"
			return Result
		}
		Target := _IP_OpenTarget(&Refusal)
		if !Target {
			Result["reason"] := Refusal
			if (Refusal == "foreground") {
				try LoggerWarn(INPUT_PROBE_TAG, "Hook order check aborted: the check window could not take the focus.")
				return Result
			}
			try LoggerWarn(INPUT_PROBE_TAG, "Hook order check aborted: {1}.", Refusal)
			return Result
		}
		; The adapter owns an always-true variant, so probing never replaces
		; an existing callback or changes its enabled state.
		InputProbeNativeHotkeyOn(INPUT_PROBE_HOOK_HOTKEY, _IP_HookHotkey)
		HotkeyOn := true
		Callback := CallbackCreate(_IP_HookProc, "Fast", 3)
		Reason := _IP_TargetAdmission(Target)
		if Reason != "" {
			Result["reason"] := Reason
			return Result
		}
		Hook := InputProbeNativeHookInstall(Callback)
		Progress := _IP_ProgressStart(Target, TimingsGet("adapters", "input_probe_hook_estimate_ms"), INPUT_PROBE_HOOK_INJECTIONS)
		Before := _IP_HookInject(Target, "Event")
		if Before["reason"] != "" {
			Result["reason"] := Before["reason"]
			return Result
		}
		_IP_ProgressStep(Progress)
		; Real SendInput: AutoHotkey removes its hook for the send and installs it
		; again, newest, afterwards. The hotkey cannot fire during it.
		During := _IP_HookInject(Target, "Input")
		if During["reason"] != "" {
			Result["reason"] := During["reason"]
			return Result
		}
		_IP_ProgressStep(Progress)
		After := _IP_HookInject(Target, "Event")
		if After["reason"] != "" {
			Result["reason"] := After["reason"]
			return Result
		}
		_IP_ProgressStep(Progress)
		; Control: the test hook installed again is the newest and must run first,
		; or the whole method (suppression seen from a newer hook) is unsound.
		_IP_RemoveOwnedHook(&Hook)
		Reason := _IP_TargetAdmission(Target)
		if Reason != "" {
			Result["reason"] := Reason
			return Result
		}
		Hook := InputProbeNativeHookInstall(Callback)
		Control := _IP_HookInject(Target, "Event")
		if Control["reason"] != "" {
			Result["reason"] := Control["reason"]
			return Result
		}
		_IP_ProgressStep(Progress)
		Verdict := InputProbe_HookVerdict(Before, During, After, Control)
		Result["verdict"] := Verdict
		Result["record"] := InputProbe_HookRecord(Before, During, After, Control, Verdict)
		try LoggerEvidence(INPUT_PROBE_TAG, "{1}", Result["record"])
		Reason := _IP_TargetAdmission(Target)
		if Reason != "" {
			Result["reason"] := Reason
			return Result
		}
		Result["state"] := "done"
		Result["pass"] := Verdict["conclusive"]
		try LoggerSuccess(INPUT_PROBE_TAG, "Hook order check finished (conclusive={1}).", Verdict["conclusive"] ? 1 : 0)
		Reason := _IP_TargetAdmission(Target)
		if Reason != "" {
			Result["state"] := "aborted"
			Result["reason"] := Reason
			Result["pass"] := false
		}
		return Result
	} finally {
		ReleaseOk := _IP_ReleaseHookResources(&Hook, &Callback)
		if HotkeyOn {
			InputProbeNativeHotkeyOff(INPUT_PROBE_HOOK_HOTKEY)
		}
		_IP_SkippedReason(Target, Result)
		if IsObject(Target)
			_IP_DestroyTarget(Target)
		_InputProbeBusy := false
		if !ReleaseOk
			throw Error("Input probe hook removal failed; callback retained")
	}
}





; ==========================================
; ==========================================
; ======= 6/ Menu commands =================
; ==========================================
; ==========================================

; Text of the dialog for a run that did not start.
; @param Reason {String} busy | paused | foreground | keys_held
; @returns {String}
_IP_AbortText(Reason) {
	return Format(t("input_probe.aborted"), t("input_probe.reason." . Reason))
}

; Milliseconds with one decimal.
; @param Micros {Integer}
; @returns {String}
_IP_Millis(Micros) {
	return Format("{:.1f}", Micros / 1000)
}

; Dialog text of a finished send comparison: one line per scenario and primitive.
; @param Result {Map}
; @returns {String}
InputProbe_SendComparisonText(Result) {
	Lines := t(Result["pass"] ? "input_probe.pass" : "input_probe.fail")
	for Row in Result["rows"] {
		Lines .= "`n" . Format(t("input_probe.send_line"), t("input_probe.scenario." . Row["scenario"]),
			Row["mode"], Row["exact"], Row["n"], Row["lost"], Row["interleaved"],
			_IP_Millis(Row["settle_med_us"]), _IP_Millis(Row["settle_max_us"]))
	}
	return Lines . "`n`n" . t("input_probe.evidence")
}

; Dialog text of a finished hook check.
; @param Result {Map}
; @returns {String}
InputProbe_HookOrderText(Result) {
	Verdict := Result["verdict"]
	Lines := t(Result["pass"] ? "input_probe.pass" : "input_probe.fail")
	Lines .= "`n" . Format(t("input_probe.hook_line"), t("input_probe.hook_phase_before"),
		t("input_probe.hook_" . Verdict["before"]))
	Lines .= "`n" . Format(t("input_probe.hook_line"), t("input_probe.hook_phase_after"),
		t("input_probe.hook_" . Verdict["after"]))
	if (Verdict["rehook"] == "no")
		Lines .= "`n" . t("input_probe.hook_rehook_no")
	else if (Verdict["changed"] != "unknown")
		Lines .= "`n" . t("input_probe.hook_changed_" . Verdict["changed"])
	return Lines . "`n`n" . t("input_probe.evidence")
}

; Debug menu: "Measure SendEvent vs SendInput".
InputProbe_SendComparisonCommand(*) {
	if (Ui_MsgBox(Format(t("input_probe.confirm"), _IP_AnnouncedSeconds(TimingsGet("adapters", "input_probe_send_estimate_ms"))), t("input_probe.title"), "YesNo Icon?") != "Yes")
		return
	Result := InputProbe_RunSendComparison()
	; A check the person skipped from its window needs no word
	if (Result["state"] != "done" && Result["reason"] == "skipped")
		return
	if (Result["state"] != "done") {
		Ui_MsgBox(_IP_AbortText(Result["reason"]), t("input_probe.title"), "Icon!")
		return
	}
	Ui_MsgBox(InputProbe_SendComparisonText(Result), t("input_probe.title"), Result["pass"] ? "Iconi" : "Icon!")
}

; Debug menu: "Record keyboard hook order".
InputProbe_HookOrderCommand(*) {
	if (Ui_MsgBox(Format(t("input_probe.confirm"), _IP_AnnouncedSeconds(TimingsGet("adapters", "input_probe_hook_estimate_ms"))), t("input_probe.title"), "YesNo Icon?") != "Yes")
		return
	Result := InputProbe_RunHookOrder()
	if (Result["state"] != "done" && Result["reason"] == "skipped")
		return
	if (Result["state"] != "done") {
		Ui_MsgBox(_IP_AbortText(Result["reason"]), t("input_probe.title"), "Icon!")
		return
	}
	Ui_MsgBox(InputProbe_HookOrderText(Result), t("input_probe.title"), Result["pass"] ? "Iconi" : "Icon!")
}
