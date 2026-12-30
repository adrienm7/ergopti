; tests/unit/keyboard/engine/altgr/test_input_hook_owner.ahk

; ==============================================================================
; MODULE: Who Holds The Keyboard
; DESCRIPTION:
; A capture that swallows the keys (a one-shot Shift, a dead key, a chord being
; typed) must have one owner until it ends: forgotten, it would eat what the
; user types next. These cases follow the register of captures from the start
; to every way it ends. The captures are plain objects, so no key is read.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ The register =======
; ===============================
; ===============================

; Runs Body over an empty register, as at the start of the driver.
_IHOW_Fresh(Body) {
	global _SIHO_Owners, _SIHO_NextToken
	Owners := _SIHO_Owners, Token := _SIHO_NextToken, Before := Critical("Off")
	_SIHO_Owners := Map(), _SIHO_NextToken := 0
	try Body.Call()
	finally {
		_SIHO_Owners := Owners, _SIHO_NextToken := Token
		Critical(Before)
	}
}

; A capture that notes its life and refuses what Refused names, once per name.
_IHOW_Hook(Refused := "") {
	Hook := { Life: "", Refused: Refused }
	Step(Name) => (This) => _IHOW_Step(This, Name)
	Hook.DefineProp("Start", { Call: Step("start") })
	Hook.DefineProp("Stop", { Call: Step("stop") })
	return Hook
}
_IHOW_Step(Hook, Name) {
	Hook.Life .= Name . " "
	Hook.Critical := A_IsCritical
	if InStr(" " . Hook.Refused . " ", " " . Name . " ") {
		Hook.Refused := Trim(StrReplace(" " . Hook.Refused . " ", " " . Name . " ", " ", , , 1))
		throw Error("no " . Name . " " . (Hook.HasOwnProp("Name") ? Hook.Name : ""))
	}
}

_IHOW_Refusals() {
	Shape := "TypeError: A suppressive InputHook owner needs Start and Stop methods.", Name := "ValueError: A suppressive InputHook owner name is required."
	OnlyStart := {}, OnlyStop := {}
	OnlyStart.DefineProp("Start", { Call: (*) => 0 }), OnlyStop.DefineProp("Stop", { Call: (*) => 0 })
	for Row in [[5, "owner", Shape], [OnlyStart, "owner", Shape], [OnlyStop, "owner", Shape],
		[_IHOW_Hook(), 5, Name], [_IHOW_Hook(), "", Name], [_IHOW_Hook(), "  ", Name]]
		AssertEqual(Row[3], _SSTA_Refusal(SIHO_StartOwned.Bind(Row[1], Row[2])), "case " . A_Index)
	AssertEqual(0, SIHO_Count(), "nothing refused is registered")
}
Test("capture owner: a capture without its two methods or its name is refused", _IHOW_Fresh.Bind(_IHOW_Refusals))

_IHOW_OneOwnerAtATime() {
	Calm := _IHOW_Hook(), Other := _IHOW_Hook(), Alone := _IHOW_Hook()
	First := SIHO_StartOwned(Calm, "calm"), Second := SIHO_StartOwned(Other, "other", false)
	AssertEqual("1 2", First . " " . Second, "each capture has its own number, from one")
	AssertTrue(Calm.Critical > 0, "no key can come between the record and the start")
	AssertEqual(0, A_IsCritical, "the caller can be interrupted again")
	AssertTrue(SIHO_StartOwned(Alone, "alone", true) == 0, "a capture that must be alone waits its turn")
	AssertEqual("", Alone.Life, "and never starts")
	AssertEqual(2, SIHO_StopAll())
	Third := SIHO_StartOwned(Alone, "alone", true)
	AssertEqual(3, Third, "a number is never given twice")
	AssertTrue(SIHO_StartOwned(_IHOW_Hook(), "calm") == 0, "nothing starts beside it")
	AssertTrue(SIHO_HookOf("alone") == Alone && SIHO_HookOf("calm") == 0, "a capture is found by its owner's name")
	AssertTrue(SIHO_StopOwned(Third, Alone))
	Fourth := SIHO_StartOwned(Calm, "calm"), SIHO_StartOwned(Other, "other")
	AssertTrue(SIHO_HookOf("other") == Other && SIHO_HookOf("calm") == Calm)
	AssertEqual(0, A_IsCritical)
}
Test("capture owner: a capture that must be alone never meets another one", _IHOW_Fresh.Bind(_IHOW_OneOwnerAtATime))

_IHOW_PausedDriver() {
	Hook := _IHOW_Hook(), Was := A_IsSuspended
	Suspend(1)
	try Token := SIHO_StartOwned(Hook, "late")
	finally Suspend(Was ? 1 : 0)
	AssertTrue(Token == 0, "a paused driver starts no capture")
	AssertEqual("0 ", SIHO_Count() . " " . Hook.Life)
}
Test("capture owner: a paused driver captures nothing", _IHOW_Fresh.Bind(_IHOW_PausedDriver))

_IHOW_FailedStart() {
	Logged := [], Hook := _IHOW_Hook("start")
	AssertEqual("Error: no start ", _SSTA_Refusal(SIHO_StartOwned.Bind(Hook, "broken")), "the caller learns why")
	AssertEqual("start stop  0", Hook.Life . " " . SIHO_Count(), "a capture that failed to start is stopped and forgotten")
	Stuck := _IHOW_Hook("start stop")
	Refusal := _HUI_With([[LoggerError, (Source, Text, Args*) => Logged.Push(_HUI_Join(Args))]],
		() => _SSTA_Refusal(SIHO_StartOwned.Bind(Stuck, "stuck")))
	AssertEqual("Error: no start |stuck|no stop ", Refusal . "|" . _HUI_Join(Logged), "the reason of the start, and the stop in the log")
	AssertEqual(1, SIHO_Count(), "a capture that may still run stays known")
	AssertEqual(1, SIHO_StopAll(), "and is stopped with the others")
	AssertEqual("0 0", SIHO_Count() . " " . A_IsCritical)
}
Test("capture owner: a capture that fails to start is never left running unknown", _IHOW_Fresh.Bind(_IHOW_FailedStart))





; ===========================
; ===========================
; ======= 2/ The ends =======
; ===========================
; ===========================

; Every wrong way to name a capture that runs under number Token.
_IHOW_WrongNames(Token) => ["1", "none", 0, -1, Token + 1]

_IHOW_ExactOwner() {
	Hook := _IHOW_Hook(), Token := SIHO_StartOwned(Hook, "mine"), Other := _IHOW_Hook()
	AssertEqual(1, Token)
	for Wrong in _IHOW_WrongNames(Token) {
		AssertTrue(SIHO_IsOwned(Wrong, Hook) == false, "number " . A_Index)
		AssertTrue(SIHO_StopOwned(Wrong, Hook) == false, "number " . A_Index)
		AssertTrue(SIHO_Unregister(Wrong, Hook) == false, "number " . A_Index)
	}
	AssertTrue(SIHO_IsOwned(Token, Other) == false && SIHO_StopOwned(Token, Other) == false
		&& SIHO_Unregister(Token, Other) == false, "another capture under that number")
	AssertEqual("start |", Hook.Life . "|" . Other.Life, "none of them touched either")
	AssertTrue(SIHO_IsOwned(Token, Hook) == true)
	AssertEqual(0, A_IsCritical, "a question leaves the caller as it was")
	AssertTrue(SIHO_Unregister(Token, Hook) == true, "its own number and object end it")
	AssertEqual("0 0", SIHO_Count() . " " . A_IsCritical)
	AssertTrue(SIHO_IsOwned(Token, Hook) == false)
}
Test("capture owner: only its own number and object can end a capture", _IHOW_Fresh.Bind(_IHOW_ExactOwner))

_IHOW_Stop() {
	Logged := [], Hook := _IHOW_Hook("stop"), Token := SIHO_StartOwned(Hook, "mine")
	Stop() => _HUI_With([[LoggerError, (Source, Text, Args*) => Logged.Push(_HUI_Join(Args))]], () => SIHO_StopOwned(Token, Hook))
	AssertTrue(Stop() == false, "Windows refused to stop it")
	AssertEqual("mine|no stop ", _HUI_Join(Logged), "the log names the owner and the reason")
	AssertTrue(SIHO_IsOwned(Token, Hook), "it is kept for the next try")
	AssertTrue(Stop() == true)
	AssertEqual("0 0 0", SIHO_Count() . " " . Hook.Critical . " " . A_IsCritical, "the stop itself can be interrupted")
	AssertTrue(Stop() == false, "a second stop has nothing to end")
	AssertEqual("start stop stop ", Hook.Life)
}
Test("capture owner: a capture Windows does not stop stays known until it does", _IHOW_Fresh.Bind(_IHOW_Stop))

_IHOW_StopAll() {
	AssertTrue(SIHO_StopAll() == 0, "nothing to stop")
	Hooks := [_IHOW_Hook(), _IHOW_Hook("stop"), _IHOW_Hook("stop"), _IHOW_Hook()]
	for Hook in Hooks {
		Hook.Name := "hook " . A_Index
		SIHO_StartOwned(Hook, "owner " . A_Index)
	}
	AssertEqual("Error: no stop hook 2", _SSTA_Refusal(SIHO_StopAll), "the first refusal is told")
	for Hook in Hooks
		AssertEqual("start stop ", Hook.Life, "each one was asked to stop")
	AssertEqual(2, SIHO_Count(), "those that refused are kept")
	AssertTrue(SIHO_HookOf("owner 2") == Hooks[2] && SIHO_HookOf("owner 3") == Hooks[3])
	AssertEqual("2 0 0", SIHO_StopAll() . " " . SIHO_Count() . " " . A_IsCritical, "the next try ends them")
}
Test("capture owner: stopping everything asks each capture and keeps those that refuse", _IHOW_Fresh.Bind(_IHOW_StopAll))

; A remapped key can be pressed while the driver still loads this module.
_IHOW_BeforeTheRegister() {
	global _SIHO_Owners
	AssertTrue(SIHO_HasActive() == false && SIHO_Count() == 0, "an empty register")
	SIHO_StartOwned(_IHOW_Hook(), "one")
	AssertTrue(SIHO_HasActive() == true && SIHO_Count() == 1, "one capture is enough")
	AssertEqual(0, A_IsCritical)
	_SIHO_Owners := unset
	AssertTrue(SIHO_Count() == 0 && SIHO_HasActive() == false, "no register yet: no capture can run")
	; 0 is the number of a capture that never started: it is refused with no look at the register.
	Hook := _IHOW_Hook()
	AssertTrue(SIHO_IsOwned(0, Hook) == false && SIHO_StopOwned(0, Hook) == false
		&& SIHO_Unregister(0, Hook) == false, "a capture that never started")
	AssertEqual("|0", Hook.Life . "|" . A_IsCritical, "the refusals leave the capture and the caller as they were")
}
Test("capture owner: before the register exists nothing is captured", _IHOW_Fresh.Bind(_IHOW_BeforeTheRegister))
