; tests/unit/platform/input/test_keyboard_hook_port.ahk

; ==============================================================================
; MODULE: Keyboard Hook Port Tests
; DESCRIPTION:
; What platform/input/keyboard_hook.ahk answers and delivers: its subscribers on
; the shared hook, the foreground context, the character and key events, and the
; physical position capture of the key editor. The dispatcher, the key state
; and the clock are recorded in a child process
; (fixtures/platform_child_input_hooks.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

; The three subscriptions of a start, or their removal, under the callbacks #First.. .
_KHP_Subscriptions(Lines, Verb, First) {
	Suffix := Verb == "register" ? " KeyboardHook" : ""
	for Index, Type in ["char", "down", "up"]
		Lines.Push(Verb . " " . Type . " #" . (First + Index - 1) . Suffix)
}

_KHP_StartAndStop() {
	Warned := "warn KeyboardHook no-callback"
	Lines := ["0", Warned]
	_KHP_Subscriptions(Lines, "register", 1)
	Lines.Push("1")
	_KHP_Subscriptions(Lines, "unregister", 1)
	Lines.Push("0", Warned)
	_KHP_Subscriptions(Lines, "register", 4)
	_KHP_Subscriptions(Lines, "unregister", 4)
	Lines.Push("warn KeyboardHook intercept")
	_KHP_Subscriptions(Lines, "register", 7)
	Lines.Push("1")
	_KHP_Subscriptions(Lines, "unregister", 7)
	_KHP_Subscriptions(Lines, "register", 10)
	Lines.Push("0", "5 11111")
	PlatformChildExpect("input_hooks.ahk", "lifecycle", Lines*)
}
Test("keyboard hook port: one start subscribes once, a stop removes the same subscribers", _KHP_StartAndStop)

_KHP_ForegroundContext() {
	Known := "2 <app.exeA> <TitleA>"
	PlatformChildExpect("input_hooks.ahk", "context", "2 <> <>", Known, Known, "2 <> <>")
}
Test("keyboard hook port: the context is the foreground application, a copy, empty when unreadable",
	_KHP_ForegroundContext)

_KHP_EventsNameTheKey() {
	Lines := []
	_KHP_Subscriptions(Lines, "register", 1)
	Lines.Push("---", "event appId=app.exeA char=é timestamp=12345")
	for Key in ["Backspace", "Delete", "Enter", "Tab", "Escape", "ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown",
			"Home", "End", "PageUp", "PageDown", "F1", "F6", "F12"]
		Lines.Push("event appId=app.exeA isDown=1 key=" . Key . " timestamp=12345")
	Lines.Push("event appId=app.exeA isDown=0 key=Enter timestamp=12345", "---")
	PlatformChildExpect("input_hooks.ahk", "dispatch", Lines*)
}
Test("keyboard hook port: characters and named keys are delivered with time and application", _KHP_EventsNameTheKey)

_KHP_Position(Code, Mods := "ctrl=0 alt=0 shift=0 super=0") => "position 2 " . Code . " " . Mods . " available=0"

_KHP_PositionCapture() {
	PlatformChildExpect("input_hooks.ahk", "capture", "1", "0", "0", "0", "00", "0", "guard available=0",
		"register down #1 KeyboardHookPosition", "1 0", "0", "waiting", "unregister down #1", "guard available=0",
		_KHP_Position("SC01E"), "1", "10")
}
Test("keyboard hook port: one position capture at a time takes the first non-modifier key", _KHP_PositionCapture)

_KHP_HeldModifiers() {
	Lines := []
	for Mods in ["ctrl=1 alt=0 shift=0 super=0", "ctrl=1 alt=0 shift=0 super=0", "ctrl=0 alt=1 shift=0 super=0",
			"ctrl=0 alt=0 shift=1 super=0", "ctrl=0 alt=0 shift=1 super=0", "ctrl=0 alt=0 shift=0 super=1",
			"ctrl=0 alt=0 shift=0 super=1"]
		Lines.Push("register down #1 KeyboardHookPosition", "unregister down #1", _KHP_Position("SC002", Mods))
	; AltGr held, then a key that is not physically down: neither is a position.
	loop 2
		Lines.Push("register down #1 KeyboardHookPosition", "unregister down #1")
	Lines.Push("1")
	PlatformChildExpect("input_hooks.ahk", "modifiers", Lines*)
}
Test("keyboard hook port: a captured position carries the held modifiers, AltGr and injected keys refused",
	_KHP_HeldModifiers)

_KHP_Cancellation() {
	Enrol := "register down #1 KeyboardHookPosition", Leave := "unregister down #1"
	PlatformChildExpect("input_hooks.ahk", "cancel", "00", Enrol, Leave, "10", "1", Enrol, Leave, _KHP_Position("SC002"), Enrol,
		"cancel old 1", "0", Leave, _KHP_Position("SC002"))
}
Test("keyboard hook port: a cancel retires only its own capture", _KHP_Cancellation)

_KHP_Edges() {
	Lines := ["register down #1 KeyboardHookPosition", "unregister down #1", _KHP_Position("SC001")]
	_KHP_Subscriptions(Lines, "register", 2)
	_KHP_Subscriptions(Lines, "unregister", 2)
	_KHP_Subscriptions(Lines, "register", 5)
	Lines.Push("event appId=app.exeA char=a timestamp=12345", "event appId=app.exeA isDown=1 key=Enter timestamp=12345")
	PlatformChildExpect("input_hooks.ahk", "edges", Lines*)
}
Test("keyboard hook port: Escape has a position too, and a start without callbacks keeps the ones it had",
	_KHP_Edges)

_KHP_Retried() {
	Lines := []
	_KHP_Subscriptions(Lines, "register", 1)
	Lines.Push("no log")
	_KHP_Subscriptions(Lines, "register", 1)
	_KHP_Subscriptions(Lines, "unregister", 1)
	PlatformChildExpect("input_hooks.ahk", "retried", Lines*)
}
Test("keyboard hook port: a start tried again keeps the subscribers it had", _KHP_Retried)

_KHP_GuardAndDeliveryFailures() {
	Enrol := "register down #1 KeyboardHookPosition", Leave := "unregister down #1"
	PlatformChildExpect("input_hooks.ahk", "failing", "error KeyboardHook The position capture guard failed: {1}. | page gone", "0", "1",
		Enrol, Leave, "1", Enrol, Leave,
		"error KeyboardHook The position capture could not be delivered: {1}. | page gone", "1")
}
Test("keyboard hook port: a failing or withdrawn page delivers nothing and frees the capture",
	_KHP_GuardAndDeliveryFailures)
