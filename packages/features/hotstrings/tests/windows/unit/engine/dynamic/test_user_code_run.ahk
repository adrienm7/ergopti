; tests/unit/hotstrings/engine/dynamic/test_user_code_run.ahk

; ==============================================================================
; MODULE: One Run of the User's Programmable Hotstrings
; DESCRIPTION:
; What starts a run of the user's code, which window and text it may answer,
; the separate program that runs it, and what is canceled when the user types,
; pauses or changes window. A late or foreign answer never reaches the screen.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/engine/dynamic/user_code.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The window, field and engine state a run is compared with. Body receives the
; bench of _UCS_With and the desk, whose fields a test changes.
_UCR_With(Owner, Body) {
	global _UserHotstringsCapture, _UserHotstringsInputSerial, _PrefixInputContextGeneration, _PrefixDeferredGeneration
	global HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration, HSE_Buffer, ScriptInformation, _HSE_TerminalOwner, _HSE_TerminalReplayPending
	Saved := [_UserHotstringsCapture, _UserHotstringsInputSerial, _PrefixInputContextGeneration, _PrefixDeferredGeneration,
		HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration, HSE_Buffer, ScriptInformation, _HSE_TerminalOwner, _HSE_TerminalReplayPending]
	Desk := { hwnd: 70, process: 80, control: "edit", secure: 0, field: { Generation: 5, ElementId: 6 } }
	Identify(_This, Hwnd, &ProcessId) {
		ProcessId := Desk.process
		return Hwnd == Desk.hwnd ? 1 : 0
	}
	Ports := Map(UHN_ForegroundHwnd, (*) => Desk.hwnd, UHN_WindowProcessId, Identify, WIGetFocusedControlToken, (*) => Desk.control,
		SFD_FocusSnapshot, (*) => Desk.field, SFD_IsSecureField, (*) => Desk.secure)
	try {
		_UserHotstringsCapture := 0, _UserHotstringsInputSerial := 1, _PrefixInputContextGeneration := 2, _PrefixDeferredGeneration := 3
		HSE_RegistryGeneration := 4, HSE_RuntimeDecisionGeneration := 5, HSE_Buffer := "x@c★", _HSE_TerminalOwner := 0
		_HSE_TerminalReplayPending := 0, ScriptInformation := Map("MagicKey", "★")
		return _UCS_With(Owner, (Bench) => _EXP_WithPorts(Ports, () => Body.Call(Bench, Desk)))
	} finally {
		_UserHotstringsCapture := Saved[1], _UserHotstringsInputSerial := Saved[2], _PrefixInputContextGeneration := Saved[3]
		_PrefixDeferredGeneration := Saved[4], HSE_RegistryGeneration := Saved[5], HSE_RuntimeDecisionGeneration := Saved[6]
		HSE_Buffer := Saved[7], ScriptInformation := Saved[8], _HSE_TerminalOwner := Saved[9], _HSE_TerminalReplayPending := Saved[10]
	}
}

_UCR_Rule() => Map("id", "clock", "suffix", "@c", "preview", "The time")

; An owner on, ready, with one rule for « @c » and the file's source.
_UCR_Owner() {
	Owner := _UCS_Owner({ enabled: 1, ready: true })
	Owner.DefineProp("Find", { Call: (This, Text) => (This.log.Push("find " . Text), SubStr(Text, -2) == "@c" ? _UCR_Rule() : 0) })
	Owner.DefineProp("Preview", { Call: (This, Text) => SubStr(Text, -2) == "@c" ? _UCR_Rule() : 0 })
	return Owner
}

; Puts the file on disk and gives its source to the owner.
_UCR_Source(Bench, Owner) {
	_UCS_Write(Bench, "code")
	Owner.source := Map("path", Bench.path, "present", 1, "content", "code")
}





; ==========================
; ==========================
; ======= 2/ A start =======
; ==========================
; ==========================

_UCR_Starts() {
	Owner := _UCR_Owner(), Captures := []
	Request(This, Text) {
		This.log.Push("request " . Text), Captures.Push(_UserHotstringsCaptureRule(0))
		return "started"
	}
	Owner.DefineProp("Request", { Call: Request })
	_UCR_With(Owner, Body)
	Body(Bench, Desk) {
		global _UserHotstringsOwner, _UserHotstringsCapture, ScriptInformation
		Specs := [], Allowed := true
		Type_(Text) => _EXP_WithPorts(Map(_HSE_PrepareDispatchDecision,
			(_This, Spec, Given, EndChar) => (Specs.Push(Spec, Given, EndChar), Allowed ? {} : "")), () => UserHotstringsOnChar(Text))
		AssertEqual("started", Type_("x@c★"))
		AssertEqual("find x@c, request x@c", _UCS_Told(Owner), "the rule is found without the magic key")
		Spec := Specs[1]
		AssertEqual("The time @c★ 3 0.5 c 1 x@c★ ", Spec.Replacement . " " . Spec.Trigger . " " . Spec.Length . " " . Spec.TimeActivationSeconds
			. " " . Spec.PrevCharKey . " " . Spec.OnlyText . " " . Specs[2] . " " . Specs[3], "the usual delay rule judges it")
		Seen := Captures[1]
		AssertEqual("1 70 80 edit 6 x@c★ @c★ 2 3 4 5 11", Seen["input"] . " " . Seen["hwnd"] . " " . Seen["process"] . " " . Seen["control"]
			. " " . Seen["field"].ElementId . " " . Seen["buffer"] . " " . Seen["trigger"] . " " . Seen["context"] . " " . Seen["deferred"]
			. " " . Seen["registry"] . " " . Seen["decision"] . " " . Seen.Count)
		AssertEqual(0, _UserHotstringsCapture, "the picture of the window serves one start")
		Allowed := false
		AssertEqual("0 find x@c", Type_("x@c★") . " " . _UCS_Told(Owner), "typed too slowly")
		Allowed := true
		AssertEqual("0 find x", Type_("x★") . " " . _UCS_Told(Owner))
		AssertEqual("0 ", Type_("x@c") . " " . _UCS_Told(Owner), "without the magic key nothing is looked for")
		Bench.option["time_activation_seconds"] := "soon"
		AssertEqual("0 find x@c", Type_("x@c★") . " " . _UCS_Told(Owner))
		AssertContains(_UCS_Told(Bench), "ERROR Programmable expansion declined: ", "a wrong delay is reported")
		Bench.option["time_activation_seconds"] := 0
		AssertEqual("started", Type_("x@c★"), "no limit is a delay")
		ScriptInformation["MagicKey"] := "", _UCS_Told(Owner)
		AssertEqual("0 ", Type_("x@c") . " " . _UCS_Told(Owner))
		_UserHotstringsOwner := 0, ScriptInformation["MagicKey"] := "★"
		AssertEqual(0, Type_("x@c★"))
	}
}
Test("user code run: the trigger and the magic key start a run (user-code-run)", _UCR_Starts)

_UCR_Previews() {
	Owner := _UCR_Owner()
	_UCR_With(Owner, Body)
	Body(Bench, Desk) {
		global _UserHotstringsOwner
		Spec := UserHotstringsPreviewSpec("x@c", "★")
		AssertEqual("The time @c★ 3 1 1 dynamichotstrings 0.5 c 4 user_code", Spec.Replacement . " " . Spec.Trigger . " " . Spec.Length . " "
			. Spec.OnlyText . " " . Spec.IsPrivate . " " . Spec.Category . " " . Spec.TimeActivationSeconds . " " . Spec.PrevCharKey
			. " " . Spec.UserCodeGeneration . " " . Spec.TransientKind)
		AssertEqual("", UserHotstringsPreviewSpec("x", "★"))
		AssertEqual("", UserHotstringsPreviewSpec("x@c", " "), "only the magic key completes it")
		AssertEqual(1, UserHotstringsPreviewStillCurrent(Spec))
		for Field, Value in Map("enabled", 0, "ready", 0, "stopped", 1, "generation", 5) {
			Before := Owner.%Field%, Owner.%Field% := Value
			AssertEqual(0, UserHotstringsPreviewStillCurrent(Spec), "the preview is stale: " . Field)
			Owner.%Field% := Before
		}
		Bench.option["time_activation_seconds"] := -1
		AssertEqual("", UserHotstringsPreviewSpec("x@c", "★"))
		_UserHotstringsOwner := 0
		AssertEqual("", UserHotstringsPreviewSpec("x@c", "★"))
		AssertEqual(0, UserHotstringsPreviewStillCurrent(Spec))
	}
}
Test("user code run: the preview shows the rule's own text (user-code-run)", _UCR_Previews)





; =================================
; =================================
; ======= 3/ Same place yet =======
; =================================
; =================================

_UCR_Capture(Desk, Changes*) {
	Capture := Map("input", 1, "hwnd", 70, "process", 80, "control", "edit", "field", { Generation: 5, ElementId: 6 }, "buffer", "x@c★",
		"trigger", "@c★", "context", 2, "deferred", 3, "registry", 4, "decision", 5)
	if Changes.Length
		Capture.Set(Changes*)
	return Capture
}

_UCR_StillThere() {
	Owner := _UCR_Owner()
	_UCR_With(Owner, Body)
	Body(Bench, Desk) {
		_UCR_Source(Bench, Owner)
		Current(Changes*) => _UserHotstringsCurrent(_UCR_Capture(Desk, Changes*), Owner.source)
		AssertEqual(1, Current())
		for Change in [["input", 9], ["context", 9], ["deferred", 9], ["registry", 9], ["decision", 9], ["buffer", "X@c★"], ["hwnd", 71],
			["process", 81], ["process", 0], ["control", "EDIT"], ["field", { Generation: 9, ElementId: 6 }], ["field", { Generation: 5, ElementId: 9 }]]
			AssertEqual(0, Current(Change*), "changed " . Change[1] . " " . A_Index)
		Desk.process := 0
		AssertEqual(0, Current("process", 0), "a program that cannot be named is no answer")
		Desk.process := 80
		Desk.secure := 1
		AssertEqual(0, Current(), "never into a password field")
		Desk.secure := 0, Bench.gate := 0
		AssertEqual(0, Current())
		Bench.gate := 1
		Suspend(true)
		try AssertEqual(0, Current(), "never while paused")
		finally Suspend(false)
		_UCS_Write(Bench, "changed")
		AssertEqual(0, Current(), "never from an old file")
		_UCS_Write(Bench, "code")
		AssertEqual(1, Current())
		AssertEqual("80 0 0", _UserHotstringsWindowProcess(70) . " " . _UserHotstringsWindowProcess(71) . " " . _UserHotstringsWindowProcess(0))
		Desk.hwnd := 0
		AssertEqual(0, _UserHotstringsWindowProcess(0), "no window, no process")
	}
}
Test("user code run: an answer returns only to the text it was asked for (user-code-run)", _UCR_StillThere)

_UCR_Publication() {
	Owner := _UCR_Owner()
	_UCR_With(Owner, Body)
	Body(Bench, Desk) {
		global _UserHotstringsOwner
		_UCR_Source(Bench, Owner)
		During := 0
		Current(Generation := 4, Which := Owner) => _EXP_WithPorts(Map(_UserHotstringsCurrent, (*) => (During ? During.Call() : 0, Here)),
			() => _UserHotstringsPublicationCurrent(Which, "capture", "source", Generation))
		Here := true
		AssertEqual(1, Current())
		AssertEqual(0, Current(5), "the rules changed")
		AssertEqual(0, Current(4, _UCR_Owner()), "another owner")
		Here := false
		AssertEqual(0, Current())
		Here := true
		for Field, Value in Map("enabled", 0, "ready", 0, "stopped", 1, "generation", 9) {
			Before := Owner.%Field%, Owner.%Field% := Value
			AssertEqual(0, Current(), "before: " . Field)
			Owner.%Field% := Before
			Change(Name, To) => () => Owner.%Name% := To
			During := Change(Field, Value)
			AssertEqual(0, Current(), "during: " . Field)
			During := 0, Owner.%Field% := Before
		}
		During := () => _UserHotstringsOwner := 0
		AssertEqual(0, Current(), "the owner left while the window was read")
		During := 0
		AssertEqual(0, Current())
	}
}
Test("user code run: a change while the window is read stops the answer (user-code-run)", _UCR_Publication)

; The window and source reads can yield, so a publication whose owner is already
; stale answers no without making them.
_UCR_StalePublicationReadsNothing() {
	Owner := _UCR_Owner()
	_UCR_With(Owner, Body)
	Body(Bench, Desk) {
		_UCR_Source(Bench, Owner)
		Reads := 0
		Current(Generation := 4, Which := Owner) => _EXP_WithPorts(Map(_UserHotstringsCurrent, (*) => (Reads += 1, true)),
			() => _UserHotstringsPublicationCurrent(Which, "capture", "source", Generation))
		AssertEqual(0, Current(4, _UCR_Owner()), "another owner")
		AssertEqual(0, Current(5), "the rules changed")
		Owner.enabled := 0
		AssertEqual(0, Current(), "a disabled owner")
		Owner.enabled := 1
		AssertExact(0, Reads, "a stale owner reads neither the window nor the source")
		AssertEqual(1, Current())
		AssertExact(1, Reads, "control: a current owner reads them once")
	}
}
Test("user code run: a stale publication reads neither the window nor the source (user-code-run)",
	_UCR_StalePublicationReadsNothing)

_UCR_Commits() {
	Owner := _UCR_Owner()
	_UCR_With(Owner, Body)
	Body(Bench, Desk) {
		global _UserHotstringsInputSerial
		_UCR_Source(Bench, Owner)
		Sent := [], Verdict := 1, Kept := []
		Send(_This, Spec, EndChar, &Effect) {
			Sent.Push(Spec, EndChar, A_IsCritical), Effect := "the effect"
			return Verdict
		}
		Commit(Result, Changes*) => _EXP_WithPorts(Map(HSE_DispatchMatch, Send, _PrefixCommitPostFireEffect, (_This, Effect) => Kept.Push(Effect)),
			() => _UserHotstringsCommit(Result, _UCR_Capture(Desk, Changes*), _UCR_Rule()))
		AssertEqual("1 1 0", Commit(0) . " " . Commit(1) . " " . Sent.Length, "an action types nothing")
		AssertEqual(1, Commit("12:34"))
		Spec := Sent[1]
		AssertEqual("12:34 @c★ 3 1 1 dynamichotstrings 0 4 ", Spec.Replacement . " " . Spec.Trigger . " " . Spec.Length . " " . Spec.OnlyText . " "
			. Spec.IsPrivate . " " . Spec.Category . " " . Spec.TimeActivationSeconds . " " . Spec.UserCodeGeneration . " " . Sent[2])
		AssertTrue(Sent[3] != 0, "no key slips in while it is typed")
		AssertEqual(0, A_IsCritical, "and the thread is free again")
		AssertEqual(1, Spec.PublicationCurrent.Call(), "the sender can ask again")
		Owner.generation := 5
		AssertEqual(0, Spec.PublicationCurrent.Call())
		AssertEqual("the effect", _JoinParts(Kept))
		Verdict := 0
		AssertEqual("0 1", Commit("a") . " " . Kept.Length)
		Verdict := Map("Pending", 1)
		AssertEqual("1 1", Commit("a") . " " . Kept.Length, "a deferred sending is accepted")
		Verdict := Map()
		AssertEqual(0, Commit("a"))
		Count := Sent.Length
		AssertEqual(0, Commit("a", "hwnd", 71))
		AssertEqual(0, _EXP_WithPorts(Map(_UserHotstringsSourceCurrent, (*) => (_UserHotstringsInputSerial += 1, true)), () => Commit("a")),
			"a key typed while the file was read")
		AssertEqual(Count, Sent.Length, "neither is typed")
	}
}
Test("user code run: a text answer is typed once, an action is not (user-code-run)", _UCR_Commits)





; ================================
; ================================
; ======= 4/ Cancellations =======
; ================================
; ================================

_UCR_StaleRuns() {
	Owner := _UCR_Owner(), Cancelled := []
	Owner.DefineProp("Current", { Call: (This, Ticket) => Ticket["current"] })
	Owner.DefineProp("Cancel", { Call: (This, Operation) => (Cancelled.Push(Operation), Operation != "stuck") })
	_UCR_With(Owner, Body)
	Body(Bench, Desk) {
		global _UserHotstringsOwner, _UserHotstringsInputSerial, _UserHotstringsJobs
		UserHotstringsObserveInput()
		AssertEqual("2 0", _UserHotstringsInputSerial . " " . Bench.timers.Length, "a key typed is only counted")
		for Ticket in [Map("current", 1, "operation", "kept"), Map("current", 0, "operation", "old"), Map("current", 0, "operation", "stuck"), Map("current", 0)]
			Owner.active[Ticket] := Ticket
		UserHotstringsObserveInput()
		AssertTrue(Bench.timers.Length == 2 && Bench.timers[1] == _UserHotstringsCancelStale && Bench.timers[2] == -1,
			"with a run in progress, it is looked at after the key")
		AssertEqual(0, _UserHotstringsCancelStale())
		AssertEqual(1, Owner.active.Count)
		AssertEqual(2, Cancelled.Length, "each outdated run is canceled")
		AssertEqual("stuck", _JoinParts(Owner.debt))
		Owner.debt := []
		AssertEqual(1, _UserHotstringsCancelStale())
		AssertEqual(2, Cancelled.Length)
		; The poll retries what would not end and gives each worker what it owes.
		Log := []
		Job(Name, Stopped, Pending, Source) {
			Worker := { cancelled: Stopped, pending: Pending, source: Source }
			Worker.DefineProp("cancel", { Call: (*) => (Log.Push("cancel " . Name), true) })
			Worker.DefineProp("Finish", { Call: (_This, Args*) => Log.Push("finish " . Name . " " . _JoinParts(Args)) })
			_UserHotstringsJobs[Worker] := Worker
		}
		_UCR_Source(Bench, Owner)
		Old := Owner.source.Clone(), Old["content"] := "old"
		Job("stopped", true, [1], Owner.source), Job("owed", false, [0, "out", "err"], Old), Job("old", false, 0, Old), Job("running", false, 0, Owner.source)
		_UCS_Told(Owner)
		_UserHotstringsPoll()
		Text := " " . _JoinParts(Log) . " "
		AssertEqual(3, Log.Length, "the running one is left alone:" . Text)
		for Expected in ["cancel stopped", "finish owed 0 out err", "cancel old"]
			AssertContains(Text, " " . Expected . " ")
		AssertEqual("", _UCS_Told(Owner))
		Owner.debt := ["stuck"]
		_UserHotstringsPoll()
		AssertEqual("invalidate cancellation-retry", _UCS_Told(Owner))
		Owner.debt := [], Late := Map("current", 0, "operation", "late"), Owner.active[Late] := Late
		_UserHotstringsPoll()
		AssertEqual("late", Cancelled[Cancelled.Length], "a run is also found outdated without a key")
		_UserHotstringsOwner := 0
		AssertEqual(1, _UserHotstringsCancelStale())
		UserHotstringsObserveInput()
		AssertEqual(4, _UserHotstringsInputSerial)
	}
}
Test("user code run: a run overtaken by the user's typing is canceled (user-code-run)", _UCR_StaleRuns)

_UCR_Invalidates() {
	Owner := _UCR_Owner()
	_UCR_With(Owner, Body)
	Body(Bench, Desk) {
		global _UserHotstringsOwner, _UserHotstringsLoader, _UserHotstringsLoadEpoch, _UserHotstringsJobs, _HSE_TerminalOwner, _HSE_TerminalReplayPending
		Log := [], Replayed := 1, Finishes := true
		Ports := Map(_HSE_RunOwnedTerminalTransaction, (_This, Given) => (Log.Push("terminal"), Given["Pending"] := !Finishes),
			_HSE_RetryTerminalReplay, (*) => (Log.Push("replay"), Replayed))
		Ask(Reason := unset) {
			Log := []
			Ready := _EXP_WithPorts(Ports, () => IsSet(Reason) ? UserHotstringsInvalidate(Reason) : UserHotstringsInvalidate())
			return Ready . " " . _JoinParts(Log)
		}
		Item(Name, Answer) {
			Made := {}
			Made.DefineProp("cancel", { Call: (*) => (Log.Push(Name), Answer) })
			return Made
		}
		AssertEqual("1 ", Ask("typed"))
		AssertEqual("invalidate typed 11", _UCS_Told(Owner) . " " . _UserHotstringsLoadEpoch, "an older load is refused by its number")
		Ask()
		AssertEqual("invalidate lifecycle", _UCS_Told(Owner))
		_UserHotstringsLoader := Item("loader", true)
		AssertEqual("1 loader", Ask())
		_UserHotstringsLoader := Item("loader", false)
		AssertEqual("0 loader", Ask())
		_UserHotstringsLoader := 0, First := Item("job", false), Second := Item("job", true)
		_UserHotstringsJobs[First] := First, _UserHotstringsJobs[Second] := Second
		AssertEqual("0 job job", Ask(), "every program is canceled, whatever the first answers")
		_UserHotstringsJobs := Map()
		_HSE_TerminalOwner := Map("Pending", true)
		AssertEqual("1 ", Ask(), "another hotstring's sending is not touched")
		_HSE_TerminalOwner := Map("Pending", true, "UserCodeOwned", true)
		AssertEqual("1 terminal", Ask())
		Finishes := false
		AssertEqual("0 terminal", Ask())
		_HSE_TerminalOwner := Map("Pending", true, "UserCodeOwned", true, "NativeLiteral", true)
		AssertEqual("0 ", Ask(), "a text already being typed ends by itself")
		_HSE_TerminalOwner := 0, _HSE_TerminalReplayPending := Map()
		AssertEqual("1 ", Ask())
		_HSE_TerminalReplayPending := Map("UserCodeOwned", true)
		AssertEqual("1 replay", Ask())
		Replayed := 0
		AssertEqual("0 replay", Ask())
		_HSE_TerminalReplayPending := 0, _UCS_Told(Owner)
		AssertEqual("1 invalidate shutdown, stop", UserHotstringsStop() . " " . _UCS_Told(Owner))
		Owner.switches := false
		AssertEqual("0 invalidate shutdown", UserHotstringsStop() . " " . _UCS_Told(Owner), "the driver waits for the run to end")
		_UserHotstringsOwner := 0
		AssertEqual("1 1", UserHotstringsInvalidate() . " " . UserHotstringsStop())
	}
}
Test("user code run: a change cancels every program and pending text (user-code-run)", _UCR_Invalidates)
