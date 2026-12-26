; tests/unit/shortcuts/ui/test_action_picker_messages.ahk

; ==============================================================================
; MODULE: Action Picker Page Message Tests
; DESCRIPTION:
; Each message of the page does what it names, one timer turn later; the page
; gets its data when it asks or has loaded; a message of a closed session, or
; one the host cannot read, does nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAPM_Args(Text) {
	Read(Self) {
		if Text == "<not a string>"
			throw Error("The message is not a string.")
		return Text
	}
	Args := {}
	Args.DefineProp("TryGetWebMessageAsString", {Call: Read})
	return Args
}

; Sends one page message through the handler the host subscribed.
_TAPM_Send(F, Text) {
	F.Browser.MessageHandler.Call(F.Browser, _TAPM_Args(Text))
}

_TAPM_Ready(F) {
	global _ActPickWeb_InitJs
	AssertTrue(F.Open(Map("title", "Ready title")))
	_TAPM_Send(F, '{"action":"ready"}')
	AssertEqual(0, F.Browser.Scripts.Length, "nothing runs inside the browser's own callback")
	TAPW_Drain()
	AssertEqual(1, F.Browser.Scripts.Length)
	AssertEqual(_ActPickWeb_InitJs, F.Browser.Scripts[1])
	AssertEqual("Ready title", TAPW_InitData(F.Browser.Scripts[1])["title"])
}
Test("action picker messages: ready sends the page its data (action-picker-ui-messages)",
	(*) => TAPW_With(TAPW_Host(), _TAPM_Ready))

_TAPM_Loaded(F) {
	global _ActPickWeb_InitJs
	AssertTrue(F.Open())
	F.Browser.NavigationHandler.Call(F.Browser, {})
	AssertEqual(0, F.Browser.Scripts.Length)
	TAPW_Drain()
	AssertEqual(1, F.Browser.Scripts.Length, "a loaded page receives its data")
	AssertEqual(_ActPickWeb_InitJs, F.Browser.Scripts[1])
	Old := F.Browser.NavigationHandler
	AssertTrue(F.Open())
	Old.Call(F.Browser, {})
	TAPW_Drain()
	AssertEqual(1, F.Browser.Scripts.Length, "a replaced session's page is not fed")
}
Test("action picker messages: the page receives its data once loaded (action-picker-ui-messages)",
	(*) => TAPW_With(TAPW_Host(), _TAPM_Loaded))

_TAPM_Cancel(F) {
	global _ActPickWeb_Gui
	Calls := []
	AssertTrue(F.Open(Map("confirm", (Id) => Calls.Push(Id))))
	_TAPM_Send(F, '{"action":"cancel"}')
	AssertTrue(IsObject(_ActPickWeb_Gui))
	TAPW_Drain()
	AssertEqual(0, _ActPickWeb_Gui)
	AssertEqual(0, Calls.Length, "canceling assigns nothing")
}
Test("action picker messages: cancel closes without assigning (action-picker-ui-messages)",
	(*) => TAPW_With(TAPW_Host(), _TAPM_Cancel))

_TAPM_Ignored(F) {
	global _ActPickWeb_Gui, _ActPickWeb_SessionEpoch
	Calls := []
	AssertTrue(F.Open(Map("confirm", (Id) => Calls.Push(Id))))
	Epoch := _ActPickWeb_SessionEpoch
	for Text in ["<not a string>", "not json {", "[1,2]", '"cancel"', "{}", '{"action":""}',
			'{"action":"nope","id":"none"}', '{"id":"none"}', '{"action":"confirm"}', '{"action":"confirm","id":""}',
			'{"action":"confirm","id":5}']
		_TAPM_Send(F, Text)
	TAPW_Drain()
	AssertTrue(IsObject(_ActPickWeb_Gui), "the picker stays open")
	AssertEqual(Epoch, _ActPickWeb_SessionEpoch)
	AssertEqual(0, Calls.Length)
	AssertEqual(0, F.Browser.Scripts.Length)
	AssertTrue(F.Logged("WARNING", "Refused a confirmation that names no action") > 0, "a page defect is logged")
}
Test("action picker messages: unreadable and unknown messages do nothing (action-picker-ui-messages)",
	(*) => TAPW_With(TAPW_Host(), _TAPM_Ignored))

_TAPM_Stale(F) {
	global _ActPickWeb_Gui
	Calls := []
	AssertTrue(F.Open(Map("confirm", (Id) => Calls.Push("old " . Id))))
	Old := F.Browser.MessageHandler
	AssertTrue(F.Open(Map("confirm", (Id) => Calls.Push("new " . Id))))
	for Text in ['{"action":"cancel"}', '{"action":"confirm","id":"none"}', '{"action":"ready"}']
		Old.Call(F.Browser, _TAPM_Args(Text))
	TAPW_Drain()
	AssertTrue(IsObject(_ActPickWeb_Gui), "the replaced page cannot close its successor")
	AssertEqual(0, Calls.Length)
	AssertEqual(0, F.Browser.Scripts.Length)
	Old.Call(F.Browser, _TAPM_Args('{"action":"confirm"}'))
	AssertEqual(0, F.Logged("WARNING", "Refused a confirmation"), "a stale message is not even read")
	; A message queued before the replacement is dropped too.
	_TAPM_Send(F, '{"action":"confirm","id":"none"}')
	_ActPickWeb_Close()
	TAPW_Drain()
	AssertEqual(0, Calls.Length)
}
Test("action picker messages: a closed session's messages are dropped (action-picker-ui-messages)",
	(*) => TAPW_With(TAPW_Host(), _TAPM_Stale))

_TAPM_Confirm(F) {
	global _ActPickWeb_Gui, _GesturePickedParameter
	Calls := []
	Take(Id) {
		global _GesturePickedParameter
		Calls.Push({Id: Id, Parameter: _GesturePickedParameter})
	}
	for Message in ['{"action":"confirm","id":"send_text","parameter":"héllo \"x\""}',
			'{"action":"confirm","id":"send_text","parameter":7}', '{"action":"confirm","id":"__native__"}',
			'{"action":"confirm","id":"send_key","parameter":""}'] {
		AssertTrue(F.Open(Map("confirm", Take)))
		_TAPM_Send(F, Message)
		AssertEqual(A_Index - 1, Calls.Length, "the assignment waits for the next timer turn")
		TAPW_Drain()
		AssertEqual(0, _ActPickWeb_Gui, "an accepted pick closes")
	}
	AssertEqual("send_text", Calls[1].Id)
	AssertEqual("send_text", Calls[1].Parameter["action"])
	AssertEqual('héllo "x"', Calls[1].Parameter["value"])
	AssertEqual("", Calls[2].Parameter, "a value that is no text is not offered")
	AssertEqual("", Calls[3].Id, "the native pick maps back to no action")
	AssertEqual("", Calls[4].Parameter["value"], "an empty text is still the editor's value")
	AssertEqual("", _GesturePickedParameter, "the value is withdrawn afterwards")
}
Test("action picker messages: confirm assigns the pick and its value (action-picker-ui-messages)",
	(*) => TAPW_With(TAPW_Host(), _TAPM_Confirm))

; A pause stops typing, not configuration.
_TAPM_Paused(F) {
	Calls := []
	AssertTrue(F.Open(Map("confirm", (Id) => Calls.Push(Id))))
	Was := A_IsSuspended
	Suspend(true)
	try {
		_TAPM_Send(F, '{"action":"confirm","id":"none"}')
		TAPW_Drain()
	} finally Suspend(Was)
	AssertEqual(1, Calls.Length, "a paused driver still saves the picked action")
	AssertEqual("none", Calls[1])
}
Test("action picker messages: a pick is saved while the driver is paused (action-picker-ui-messages)",
	(*) => TAPW_With(TAPW_Host(), _TAPM_Paused))

_TAPM_Provider(F) {
	Resolved := [], Calls := []
	Take(Id) {
		global _GesturePickedParameter
		Calls.Push({Id: Id, Parameter: _GesturePickedParameter})
	}
	ProgramProviderSession.Prototype.DefineProp("Resolve",
		{Call: (Self, Key, Arguments) => (Resolved.Push({Key: Key, Arguments: Arguments}), "resolved value")})
	AssertTrue(F.Open(Map("confirm", Take)))
	_TAPM_Send(F, '{"action":"confirm","id":"run_program","providerKey":"3:4","programArguments":["a b",""]}')
	TAPW_Drain()
	AssertEqual(1, Resolved.Length)
	AssertEqual("3:4", Resolved[1].Key)
	AssertEqual(2, Resolved[1].Arguments.Length)
	AssertEqual("a b", Resolved[1].Arguments[1])
	AssertEqual(1, Calls.Length)
	AssertEqual("resolved value", Calls[1].Parameter["value"])
	; A foreign key never reaches the resolver.
	AssertTrue(F.Open(Map("confirm", Take)))
	_TAPM_Send(F, '{"action":"confirm","id":"run_program","providerKey":"../x","programArguments":[]}')
	TAPW_Drain()
	AssertEqual(1, Resolved.Length)
	AssertEqual(1, Calls.Length)
}
_TAPM_WithResolve(Body) {
	Saved := ProgramProviderSession.Prototype.GetOwnPropDesc("Resolve")
	try TAPW_With(TAPW_Host(), Body)
	finally ProgramProviderSession.Prototype.DefineProp("Resolve", Saved)
}
Test("action picker messages: a provider choice is resolved before it is assigned (action-picker-ui-messages)",
	(*) => _TAPM_WithResolve(_TAPM_Provider))
