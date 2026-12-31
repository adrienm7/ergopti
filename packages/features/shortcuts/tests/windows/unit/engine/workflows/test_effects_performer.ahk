; tests/unit/shortcuts/engine/workflows/test_effects_performer.ahk

; ==============================================================================
; MODULE: User Workflow Effect Performer (Windows)
; DESCRIPTION:
; Drives the WorkflowEffects performer of workflows/engine/effects.ahk over
; recording ports: each effect of the interpreter calls its port once with its
; values, every answer reaches the run as one result, a screen step goes to the
; screen port, and a pending effect can be canceled once.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Harness =========================
; ============================================
; ============================================

; A performer whose ports record their arguments without answering.
_A5E_Performer(Overrides := 0) {
	World := { Calls: [], Results: [], Canceled: [] }
	Ports := Map()
	for Name in ["send_shortcut", "type_text", "after", "open", "focus_app", "clipboard_get", "clipboard_set",
			"mouse_move", "mouse_click", "run_action", "menu_command", "notify", "shell", "app_front"]
		Ports[Name] := _A5E_Port(World, Name)
	if Overrides is Map
		for Name, Port in Overrides
			Ports[Name] := Port
	return { Effects: WorkflowEffects(Ports), World: World,
		Done: (Result) => World.Results.Push(Result) }
}

_A5E_Port(World, Name) {
	return (Args*) => (World.Calls.Push({ Name: Name, Args: Args }), _A5E_Canceller(World, Name))
}

_A5E_Canceller(World, Name) {
	return () => World.Canceled.Push(Name)
}

; A result Map as one comparable line, its keys in Map order.
_A5E_Line(Result) {
	Line := ""
	for Key, Value in Result
		Line .= Key . "=" . Value . ";"
	return Line
}

; The single call a performed effect made, checked by name and leading values.
_A5E_Expect(Effect, Name, Values*) {
	P := _A5E_Performer()
	P.Effects.Perform(Effect, P.Done)
	AssertEqual(1, P.World.Calls.Length, Effect["op"] . " makes one call")
	Call := P.World.Calls[1]
	AssertEqual(Name, Call.Name, Effect["op"] . " reaches its port")
	AssertEqual(Values.Length + 1, Call.Args.Length, Effect["op"] . " hands its values and a Done")
	for Index, Value in Values
		AssertEqual(Value, Call.Args[Index], Effect["op"] . " value " . Index)
	AssertEqual(0, P.World.Results.Length, "no result before the port answers")
	return { P: P, Answer: Call.Args[Call.Args.Length] }
}




; ============================================
; ============================================
; ======= 2/ One port per step ===============
; ============================================
; ============================================

_A5E_PlainSteps() {
	Rows := [
		[Map("op", "send_keys", "combo", "ctrl+a"), "send_shortcut", "ctrl+a"],
		[Map("op", "type_text", "text", "hi"), "type_text", "hi"],
		[Map("op", "open", "target_kind", "url", "value", "https://x.invalid"), "open", "url", "https://x.invalid"],
		[Map("op", "focus_app", "app", "Code"), "focus_app", "Code"],
		[Map("op", "clipboard_set", "text", "copy"), "clipboard_set", "copy"],
		[Map("op", "mouse_move", "x", 12, "y", 34), "mouse_move", 12, 34],
		[Map("op", "mouse_click", "x", 5, "y", 6), "mouse_click", 5, 6, "left", 1],
		[Map("op", "mouse_click", "x", 7, "y", 8, "button", "right", "count", 2), "mouse_click", 7, 8, "right", 2],
		[Map("op", "run_action", "action", "select_all"), "run_action", "select_all", ""],
		[Map("op", "run_action", "action", "wrap_selection", "parameter", "(|)"), "run_action", "wrap_selection", "(|)"],
		[Map("op", "notify", "text", "done"), "notify", "done"]]
	for Row in Rows {
		Values := []
		loop Row.Length - 2
			Values.Push(Row[A_Index + 2])
		Made := _A5E_Expect(Row[1], Row[2], Values*)
		Made.Answer.Call(true)
		AssertEqual("ok=1;", _A5E_Line(Made.P.World.Results[1]), Row[2] . " succeeded")
		Made.Answer.Call(false)
		AssertEqual("ok=0;reason=step_failed;", _A5E_Line(Made.P.World.Results[2]), Row[2] . " refused")
		Made.Answer.Call(false, "timeout")
		AssertEqual("ok=0;reason=timeout;", _A5E_Line(Made.P.World.Results[3]), Row[2] . " refused with a reason")
	}
}
Test("workflow effects: each step drives its port once with its values (a5-effects)", _A5E_PlainSteps)


_A5E_ShellStep() {
	P := _A5E_Performer()
	P.Effects.Perform(Map("op", "shell", "command", "ver", "environment", Map("who", 7, "n", "x"),
		"deadline_ms", 30), P.Done)
	Args := P.World.Calls[1].Args
	AssertEqual("ver", Args[1], "the command is handed unchanged")
	AssertEqual(30, Args[3], "with its deadline")
	AssertEqual(2, Args[2].Count, "one variable each")
	AssertEqual("7", Args[2]["ERGOPTI_VAR_who"], "as text, under its prefixed name")
	AssertEqual("x", Args[2]["ERGOPTI_VAR_n"])
	Args[4].Call(true, "out")
	AssertEqual("ok=1;value=out;", _A5E_Line(P.World.Results[1]), "the output is the step's value")
}
Test("workflow effects: a shell step gets its command, variables and deadline (a5-effects)", _A5E_ShellStep)

_A5E_ClipboardAnswers() {
	Made := _A5E_Expect(Map("op", "clipboard_get"), "clipboard_get")
	Made.Answer.Call(true, "text")
	Made.Answer.Call(true)
	Made.Answer.Call(false)
	Made.Answer.Call(false, "timeout")
	R := Made.P.World.Results
	AssertEqual("ok=1;value=text;", _A5E_Line(R[1]), "the clipboard's text is the step's value")
	AssertEqual("ok=1;value=;", _A5E_Line(R[2]), "an empty clipboard is an empty value")
	AssertEqual("ok=0;reason=step_failed;", _A5E_Line(R[3]))
	AssertEqual("ok=0;reason=timeout;", _A5E_Line(R[4]))
}
Test("workflow effects: reading the clipboard answers its text (a5-effects)", _A5E_ClipboardAnswers)

_A5E_MenuStep() {
	Rows := [
		[Map("op", "menu_command", "item", "a/b"), "a/b"],
		[Map("op", "menu_command", "item", "a/b", "switch", "off"), "a/b:off"],
		[Map("op", "menu_command", "item", "a/b", "value", "wide"), "a/b=wide"]]
	for Row in Rows {
		Made := _A5E_Expect(Row[1], "menu_command", Row[2])
		Made.Answer.Call(true)
		Made.Answer.Call(false)
		AssertEqual("ok=1;", _A5E_Line(Made.P.World.Results[1]), Row[2])
		AssertEqual("ok=0;reason=menu_item_refused;", _A5E_Line(Made.P.World.Results[2]), Row[2])
	}
}
Test("workflow effects: a menu step names its row, switch or choice (a5-effects)", _A5E_MenuStep)




; ============================================
; ============================================
; ======= 3/ Probes ==========================
; ============================================
; ============================================

_A5E_AppFrontProbe() {
	Made := _A5E_Expect(Map("op", "probe", "condition", Map("type", "app_front", "app", "Code")), "app_front", "Code")
	Made.Answer.Call(true, "yes")
	Made.Answer.Call(true)
	Made.Answer.Call(false, true)
	R := Made.P.World.Results
	AssertEqual("ok=1;value=1;", _A5E_Line(R[1]), "a front window answers a boolean")
	AssertEqual("ok=1;value=0;", _A5E_Line(R[2]), "no answer is not in front")
	AssertEqual("ok=0;reason=step_failed;", _A5E_Line(R[3]))
}
Test("workflow effects: the front-application condition answers a boolean (a5-effects)", _A5E_AppFrontProbe)

_A5E_ClipboardProbe() {
	Condition := Map("type", "matches", "source", "clipboard", "op", "contains", "value", "needle")
	Made := _A5E_Expect(Map("op", "probe", "condition", Condition), "clipboard_get")
	Made.Answer.Call(true, "a needle here")
	Made.Answer.Call(true, "nothing")
	Made.Answer.Call(true)
	Made.Answer.Call(false)
	Made.Answer.Call(false, "timeout")
	R := Made.P.World.Results
	AssertEqual("ok=1;value=" . WorkflowMatches("a needle here", Condition) . ";", _A5E_Line(R[1]))
	AssertTrue(R[1]["value"], "a matching clipboard is true")
	AssertFalse(R[2]["value"], "another text is false")
	AssertFalse(R[3]["value"], "an empty clipboard holds nothing")
	AssertEqual("ok=0;reason=step_failed;", _A5E_Line(R[4]))
	AssertEqual("ok=0;reason=timeout;", _A5E_Line(R[5]))
}
Test("workflow effects: the clipboard condition reads the clipboard (a5-effects)", _A5E_ClipboardProbe)

_A5E_UnknownEffects() {
	P := _A5E_Performer()
	for Effect in [Map("op", "teleport"), Map("op", "SEND_KEYS", "combo", "a"),
			Map("op", "probe", "condition", Map("type", "moon")),
			Map("op", "probe", "condition", Map("type", "matches", "source", "variable"))] {
		Message := ""
		try P.Effects.Perform(Effect, P.Done)
		catch ValueError as Err
			Message := Err.Message
		AssertContains(Message, "No workflow p", Effect["op"] . " is refused by name")
		AssertContains(Message, Effect["op"] == "probe" ? Effect["condition"]["type"] : Effect["op"])
	}
	AssertEqual(0, P.World.Calls.Length, "an unknown effect reaches no port")
	AssertEqual(0, P.World.Results.Length)
}
Test("workflow effects: an unknown effect or condition is refused (a5-effects)", _A5E_UnknownEffects)




; ============================================
; ============================================
; ======= 4/ Screen steps ====================
; ============================================
; ============================================

; A screen port that records and answers only when told.
class _A5E_Screen {
	__New() {
		this.Calls := []
		this.Canceled := []
	}
	Take(Name, Effect, Done, Workflow) {
		this.Calls.Push({ Name: Name, Effect: Effect, Done: Done, Workflow: Workflow })
		Canceled := this.Canceled
		return () => Canceled.Push(Name)
	}
	wait_for(Effect, Done, Workflow) => this.Take("wait_for", Effect, Done, Workflow)
	capture(Effect, Done, Workflow) => this.Take("capture", Effect, Done, Workflow)
	ocr(Effect, Done, Workflow) => this.Take("ocr", Effect, Done, Workflow)
	click_target(Effect, Done, Workflow) => this.Take("click_target", Effect, Done, Workflow)
	visible(Effect, Done, Workflow) => this.Take("visible", Effect, Done, Workflow)
}

_A5E_ScreenSteps() {
	Screen := _A5E_Screen()
	P := _A5E_Performer(Map("screen", Screen))
	Workflow := Map("id", "wf")
	Effects := []
	for Op in ["wait_for", "capture", "ocr", "click_target"]
		Effects.Push([Op, Map("op", Op)])
	Effects.Push(["visible", Map("op", "probe", "condition", Map("type", "visible"))])
	for Index, Pair in Effects {
		P.Effects.Perform(Pair[2], P.Done, Workflow)
		Call := Screen.Calls[Index]
		AssertEqual(Pair[1], Call.Name, "the screen port's method")
		AssertTrue(Call.Effect == Pair[2] && Call.Workflow == Workflow, Pair[1] . " gets the step and its workflow")
		Answer := Map("ok", true, "value", Pair[1])
		Call.Done.Call(Answer)
		AssertTrue(P.World.Results[Index] == Answer, Pair[1] . " answers what the screen answered")
		P.Effects.Cancel(Pair[2])
	}
	AssertEqual(0, Screen.Canceled.Length, "an answered scan is not canceled")
	P.Effects.Perform(Effects[1][2], P.Done, Workflow)
	P.Effects.Cancel(Effects[1][2])
	P.Effects.Cancel(Effects[1][2])
	AssertEqual(1, Screen.Canceled.Length, "a pending scan is canceled, once")
	AssertEqual(0, P.World.Calls.Length, "no other port runs a screen step")
}
Test("workflow effects: screen steps go to the screen port and can be canceled (a5-effects)", _A5E_ScreenSteps)

_A5E_NoScreen() {
	for Screen in [0, {}, "none"] {
		P := _A5E_Performer(Map("screen", Screen))
		P.Effects.Perform(Map("op", "capture"), P.Done)
		P.Effects.Perform(Map("op", "probe", "condition", Map("type", "visible")), P.Done)
		for Result in P.World.Results
			AssertEqual("ok=0;reason=screen_service_missing;", _A5E_Line(Result))
		AssertEqual(2, P.World.Results.Length)
	}
}
Test("workflow effects: without a screen port the missing service is named (a5-effects)", _A5E_NoScreen)




; ============================================
; ============================================
; ======= 5/ Waits and cancels ===============
; ============================================
; ============================================

_A5E_WaitAndCancel() {
	Timers := []
	After := (Ms, Fn) => (Timers.Push({ Ms: Ms, Fn: Fn, Cancels: 0 }), _A5E_CancelTimer(Timers[Timers.Length]))
	P := _A5E_Performer(Map("after", After))
	Wait := Map("op", "wait", "duration_ms", 250)
	P.Effects.Perform(Wait, P.Done)
	AssertEqual(250, Timers[1].Ms, "the wait lasts its duration")
	AssertEqual(0, P.World.Results.Length, "and ends only then")
	Timers[1].Fn.Call()
	AssertEqual("ok=1;", _A5E_Line(P.World.Results[1]))
	P.Effects.Cancel(Wait)
	AssertEqual(0, Timers[1].Cancels, "an ended wait has nothing to cancel")
	P.Effects.Perform(Wait, P.Done)
	P.Effects.Cancel(Map("op", "wait", "duration_ms", 250))
	AssertEqual(0, Timers[2].Cancels, "another step's cancel leaves this wait alone")
	P.Effects.Cancel(Wait)
	P.Effects.Cancel(Wait)
	AssertEqual(1, Timers[2].Cancels, "a pending wait is canceled once")
}
_A5E_CancelTimer(Timer) {
	return () => Timer.Cancels += 1
}
Test("workflow effects: a wait answers when its timer fires and can be canceled (a5-effects)", _A5E_WaitAndCancel)

_A5E_ShellCancel() {
	P := _A5E_Performer()
	Shell := Map("op", "shell", "command", "c", "environment", Map(), "deadline_ms", 1)
	P.Effects.Perform(Shell, P.Done)
	P.Effects.Cancel(Shell)
	P.Effects.Cancel(Shell)
	AssertEqual(1, P.World.Canceled.Length, "a running command is canceled once")
	AssertEqual("shell", P.World.Canceled[1])
	; A port with nothing to cancel returns no callable.
	P := _A5E_Performer(Map("shell", (Args*) => 0))
	P.Effects.Perform(Shell, P.Done)
	AssertEqual(0, P.Effects.Cancels.Count, "nothing is kept for it")
	P.Effects.Cancel(Shell)
}
Test("workflow effects: a running command is canceled once (a5-effects)", _A5E_ShellCancel)

_A5E_PortsRequired() {
	Message := ""
	try WorkflowEffects(Map())
	catch ValueError as Err
		Message := Err.Message
	AssertContains(Message, "Workflow effects", "the missing port names its owner")
	AssertContains(Message, "send_shortcut")
	for Name in ["send_shortcut", "type_text", "after", "open", "focus_app", "clipboard_get", "clipboard_set",
			"mouse_move", "mouse_click", "run_action", "menu_command", "notify", "shell", "app_front"] {
		Ports := Map()
		for Other in WORKFLOW_REQUIRED_EFFECT_PORTS
			Ports[Other] := (*) => 0
		Ports.Delete(Name)
		AssertThrows(_A5E_Construct.Bind(Ports), "a performer needs the port " . Name)
	}
}
_A5E_Construct(Ports) {
	WorkflowEffects(Ports)
}
Test("workflow effects: every driver port is required (a5-effects)", _A5E_PortsRequired)

; The value rules of a step's action, on the answers an action can give.
_A5E_StepAnswers() {
	Run := (Answer) => WorkflowStepRunAction("select_all", "", (*) => Answer)
	AssertTrue(Run(false), "an action without a value may answer the state it switched to")
	AssertTrue(Run(""))
	Valued := (Answer) => WorkflowStepRunAction("send_shortcut", "ctrl+b", (*) => Answer)
	AssertTrue(Valued(true))
	AssertTrue(Valued(""), "no answer is no refusal")
	AssertTrue(Valued(2))
	AssertFalse(Valued(0))
}
Test("workflow effects: only a valued action's false is a failed step (a5-effects)", _A5E_StepAnswers)
