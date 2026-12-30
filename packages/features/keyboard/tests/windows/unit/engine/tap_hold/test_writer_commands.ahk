; tests/unit/keyboard/engine/tap_hold/test_writer_commands.ahk

; ==============================================================================
; MODULE: Tap-Hold Writer Commands
; DESCRIPTION:
; The commands the tray calls to change a key: what each one refuses and says,
; the name it takes among the configuration owners, and what a tap-dance slot
; becomes. The doors of the tap-hold writer tests are in this file too.
;
; FEATURES & RATIONALE:
; 1. A refusal is judged by its answer (strict Integer 0) and by the whole line
;    the log keeps, under an ordinary caller and under a Critical one.
; 2. A door stands in for a real function only while a case runs.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Doors =======
; ========================
; ========================

; Runs Body while each [Function, Double] pair answers for the real function. A
; double receives the function itself first, so it can still call the real one.
_THWR_Doors(Pairs, Body) {
	Opened := []
	try {
		for Pair in Pairs {
			Opened.Push([Pair[1], Pair[1].HasOwnProp("Call") ? Pair[1].GetOwnPropDesc("Call") : 0])
			Pair[1].DefineProp("Call", { Call: Pair[2] })
		}
		return Body.Call()
	} finally {
		while Opened.Length {
			Door := Opened.Pop()
			if Door[2]
				Door[1].DefineProp("Call", Door[2])
			else
				Door[1].DeleteProp("Call")
		}
	}
}

; The real function behind an open door.
_THWR_Real(Owner, Args*) => Func.Prototype.Call.Call(Owner, Args*)

_THWR_Hear(Heard, Kind, Owner, Tag, Text, Values*) {
	if (Tag != "TapHoldWriter")
		return
	Heard.%Kind%.Push(Format(Text, Values*))
	Heard.critical += A_IsCritical ? 1 : 0
}

; What Body answered, threw and logged as the tap-hold writer. "critical" counts
; the lines written while the thread was Critical: a log line can touch a disk.
_THWR_Listen(Body, Pairs := []) {
	Heard := { errors: [], infos: [], debugs: [], critical: 0, result: "", thrown: "" }
	All := [[LoggerError, _THWR_Hear.Bind(Heard, "errors")], [LoggerInfo, _THWR_Hear.Bind(Heard, "infos")],
		[LoggerDebug, _THWR_Hear.Bind(Heard, "debugs")]]
	All.Push(Pairs*)
	try Heard.result := _THWR_Doors(All, Body)
	catch as Err
		Heard.thrown := Err.Message == "" ? "<no message>" : Err.Message
	return Heard
}

_THWR_Lines(List) {
	Text := ""
	for Line in List
		Text .= (A_Index == 1 ? "" : "`n") . Line
	return Text
}

; Body answers strict Integer Expected and logs exactly Line, whatever the
; caller's Critical state, which it leaves as it found it.
_THWR_Answers(Label, Expected, Line, Body, Pairs := []) {
	for Posture in ["Off", "On"] {
		Previous := Critical(Posture)
		try {
			Heard := _THWR_Listen(Body, Pairs)
			After := A_IsCritical ? "On" : "Off"
		} finally Critical(Previous)
		AssertEqual("", Heard.thrown, Label . " throws nothing")
		AssertEqual("Integer", Type(Heard.result), Label . " answers an Integer")
		AssertEqual(Expected, Heard.result, Label)
		AssertEqual(Line, _THWR_Lines(Heard.errors), Label . " says why")
		AssertEqual(0, Heard.critical, Label . " logs outside Critical")
		AssertEqual(Posture, After, Label . " restores its caller's Critical state")
	}
	return Heard
}

_THWR_Refuses(Label, Line, Body, Pairs := []) => _THWR_Answers(Label, 0, Line, Body, Pairs)





; ==========================
; ==========================
; ======= 2/ Fixture =======
; ==========================
; ==========================

_THWR_State(Inherit := true) {
	return Map("keys", Map("caps_lock", Map("tap_action", "escape", "hold_modifier", "ctrl")),
		"inherit_defaults", Inherit)
}

; Runs Body(TargetPath) on a private configuration folder that exists, with the
; master gates not yet initialized, as before the boot has read them.
_THWR_In(Body) {
	global _ConfigDir, _AhkSubDir, ConfigurationFile, TapHold
	static Sequence := 0
	Saved := [_ConfigDir, _AhkSubDir, ConfigurationFile, TapHold]
	Gate := MasterGateState(), SavedGate := Gate.Clone()
	Folder := A_Temp . "\ergopti_thwr_" . A_ScriptHwnd . "_" . (++Sequence)
	_ConfigDir := Folder . "\", _AhkSubDir := ""
	ConfigurationFile := Folder . "\config.toml"
	Target := _ConfigDir . "tap_hold.toml", Master := ConfigurationFile
	TapHold := _THWR_State()
	Gate["initialized"] := false
	DirCreate(Folder)
	try return Body.Call(Target)
	finally {
		for Path in [Target, Master] {
			Owner := _ConfigWriteLeaseCurrent(Path)
			if Owner is Object
				_ConfigWriteLeaseRelease(Owner)
		}
		_ConfigDir := Saved[1], _AhkSubDir := Saved[2], ConfigurationFile := Saved[3], TapHold := Saved[4]
		for Key, Value in SavedGate
			Gate[Key] := Value
		_TOML_InvalidateParseCache(Target)
		DirDelete(Folder, true)
	}
}

; Four ports that accept, recording the stage and the owners seen while staging.
_THWR_Ports(Seen, Target) {
	global ConfigurationFile
	Master := ConfigurationFile
	Write(Path, Content) {
		Seen.stage := Path, Seen.content := Content, Seen.critical := A_IsCritical
		Owner := _ConfigWriteLeaseCurrent(Target), MasterOwner := _ConfigWriteLeaseCurrent(Master)
		Seen.owner := (Owner is Object) ? Owner.kind : "", Seen.master := (MasterOwner is Object) ? MasterOwner.kind : ""
		return 1
	}
	return [Write, (*) => 1, (*) => 1, (*) => 1]
}

; Every command that changes a key, with valid arguments, by the name its owner takes.
_THWR_Commands() {
	return [
		{ name: "tap", run: (P*) => WriteTapHoldTap("caps_lock", "enter", P*) },
		{ name: "tap-dance", run: (P*) => WriteTapDanceSlot("caps_lock", "tap_action_2", "enter", P*) },
		{ name: "duration", run: (P*) => WriteTapHoldDuration("caps_lock", 0.375, P*) },
		{ name: "global-duration", run: (P*) => WriteTapHoldGlobalDuration(0.375, P*) },
		{ name: "duration-reset", run: (P*) => WriteTapHoldDurationReset("caps_lock", P*) },
		{ name: "hold", run: (P*) => WriteTapHoldHold("caps_lock", Map("kind", "modifier", "id", "alt"), P*) },
		{ name: "native", run: (P*) => WriteTapHoldNative("caps_lock", P*) },
		{ name: "disable-all", run: (P*) => _TH_WriteTapHoldDisabled(P*) }]
}





; ================================
; ================================
; ======= 3/ Every command =======
; ================================
; ================================

_THWR_CommandsOwnBothFiles(Target) {
	global TapHold
	for Command in _THWR_Commands() {
		Info := Command.name == "disable-all" ? "All tap-hold mappings disabled and persisted." : ""
		for Posture in ["Off", "On"] {
			TapHold := _THWR_State()
			Seen := {}
			Ports := _THWR_Ports(Seen, Target)
			Previous := Critical(Posture)
			try {
				Heard := _THWR_Listen(Command.run.Bind(Ports*))
				After := A_IsCritical ? "On" : "Off"
			} finally Critical(Previous)
			AssertEqual("", Heard.thrown . _THWR_Lines(Heard.errors), Command.name . " reports no error")
			AssertEqual("Integer", Type(Heard.result))
			AssertEqual(1, Heard.result, Command.name . " is written")
			AssertEqual("tap-hold-" . Command.name, Seen.owner, "the file's owner is named after the command")
			AssertEqual("tap-hold-master", Seen.master, "config.toml is owned for the whole change")
			AssertEqual(0, Seen.critical, Command.name . " stages outside Critical")
			AssertEqual(Info, _THWR_Lines(Heard.infos))
			AssertEqual(0, Heard.critical, Command.name . " logs outside Critical")
			AssertEqual(Posture, After, Command.name . " restores its caller's Critical state")
			for Path in [Target, ConfigurationFile]
				AssertEqual(0, _ConfigWriteLeaseCurrent(Path), Command.name . " releases what it owned")
		}
	}
}
Test("tap-hold writer: each command owns both files under its own name and answers 1",
	() => _THWR_In(_THWR_CommandsOwnBothFiles))

_THWR_CommandsYieldToAnotherOwner(Target) {
	global TapHold, ConfigurationFile
	Cases := [[Target, "Cannot persist tap-hold change '{1}': another configuration transaction is in progress."],
		[ConfigurationFile, "Cannot edit tap-holds during another configuration transaction."]]
	for Row in Cases {
		Owner := _ConfigWriteLeaseTryAcquire(Row[1], "another-window")
		Assert(Owner is Object)
		try {
			for Command in _THWR_Commands() {
				Before := TapHold
				Heard := _THWR_Refuses(Command.name . " during another change", Format(Row[2], Command.name), Command.run)
				AssertEqual("", _THWR_Lines(Heard.infos), "nothing is announced as done")
				Assert(TapHold == Before, Command.name . " publishes nothing")
				Assert(!FileExist(Target), Command.name . " writes nothing")
			}
		} finally _ConfigWriteLeaseRelease(Owner)
		AssertEqual(0, _ConfigWriteLeaseCurrent(ConfigurationFile), "a refused command keeps no owner")
	}
}
Test("tap-hold writer: each command names itself when another change owns a file",
	() => _THWR_In(_THWR_CommandsYieldToAnotherOwner))

_THWR_InvalidArguments(Target) {
	Tap := "Refusing an invalid tap-hold tap update.", Dance := "Refusing an invalid tap-dance slot update."
	Hold := "Refusing an invalid tap-hold hold update.", Unknown := "Refusing unknown hold option kind='{1}', id='{2}'."
	Delay := "Refusing an invalid tap-hold duration update.", Native := "Refusing an invalid native tap-hold update."
	Reset := "Refusing to reset the delay of an unknown physical key."
	Good := Map("kind", "layer", "id", "nav")
	Cases := [
		[Tap, () => WriteTapHoldTap(5, "enter")], [Tap, () => WriteTapHoldTap("", "enter")],
		[Tap, () => WriteTapHoldTap("caps_lock", 5)],
		["Refusing unknown tap-hold action 'nope' for key 'caps_lock'.", () => WriteTapHoldTap("caps_lock", "nope")],
		[Dance, () => WriteTapDanceSlot(5, "tap_action_2", "enter")], [Dance, () => WriteTapDanceSlot("", "tap_action_2", "enter")],
		[Dance, () => WriteTapDanceSlot("caps_lock", "tap_action_2", 5)],
		[Dance, () => WriteTapDanceSlot("caps_lock", "tap_action", "enter")],
		[Dance, () => WriteTapDanceSlot("caps_lock", "hold_after_taps_99", "ctrl")],
		[Hold, () => WriteTapHoldHold(5, Good)], [Hold, () => WriteTapHoldHold("", Good)],
		[Hold, () => WriteTapHoldHold("caps_lock", "nav")], [Hold, () => WriteTapHoldHold("caps_lock", Map("id", "nav"))],
		[Hold, () => WriteTapHoldHold("caps_lock", Map("kind", "layer"))],
		[Hold, () => WriteTapHoldHold("caps_lock", Map("kind", 5, "id", "nav"))],
		[Hold, () => WriteTapHoldHold("caps_lock", Map("kind", "layer", "id", 5))],
		[Format(Unknown, "chord", "nav"), () => WriteTapHoldHold("caps_lock", Map("kind", "chord", "id", "nav"))],
		[Format(Unknown, "none", "nav"), () => WriteTapHoldHold("caps_lock", Map("kind", "none", "id", "nav"))],
		[Delay, () => WriteTapHoldDuration(5, 0.2)], [Delay, () => WriteTapHoldDuration("caps_lock", 0)],
		["Refusing duration for unknown physical key 'nope'.", () => WriteTapHoldDuration("nope", 0.2)],
		["Refusing an invalid global tap-hold delay.", () => WriteTapHoldGlobalDuration(-1)],
		[Reset, () => WriteTapHoldDurationReset(5)], [Reset, () => WriteTapHoldDurationReset("nope")],
		[Native, () => WriteTapHoldNative(5)], [Native, () => WriteTapHoldNative("")]]
	for Row in Cases {
		_THWR_Refuses("argument case " . A_Index, Row[1], Row[2])
		Assert(!FileExist(Target), "a refused change writes no file")
	}
}
Test("tap-hold writer: each command refuses an invalid argument and says which update it refused",
	() => _THWR_In(_THWR_InvalidArguments))

_THWR_RequestedTapIsLogged(Target) {
	for Action, Shown in Map("enter", "enter", "", "<native>") {
		Ports := _THWR_Ports({}, Target)
		Heard := _THWR_Listen(WriteTapHoldTap.Bind("caps_lock", Action, Ports*))
		AssertEqual(1, Heard.result)
		AssertEqual("WriteTapHoldTap requested: key='caps_lock', action='" . Shown . "'.`n"
			. "Persisting tap-hold config to '" . Target . "' (keys=1, inherit_defaults=true).`n"
			. "tap_hold.toml rewritten (1 key(s)).", _THWR_Lines(Heard.debugs))
	}
	Layer := Map("kind", "layer", "id", "nav")
	Heard := _THWR_Listen(WriteTapHoldHold.Bind("caps_lock", Layer, _THWR_Ports({}, Target)*))
	AssertEqual("WriteTapHoldHold requested: key='caps_lock', kind='layer', id='nav'.", Heard.debugs[1])
}
Test("tap-hold writer: a tap or hold change leaves its request, its target and its result in the log",
	() => _THWR_In(_THWR_RequestedTapIsLogged))





; ==================================
; ==================================
; ======= 4/ Tap-dance slots =======
; ==================================
; ==================================

_THWR_DanceSlotsAreWritten(Target) {
	global TapHold
	for Row in [["tap_action_2", "enter"], ["tap_action_5", "copy"], ["hold_after_taps_1", "ctrl"],
			["hold_after_taps_4", "ctrl+shift"], ["hold_after_taps_1", "nav"], ["hold_after_taps_2", "enter"]] {
		for Inherit in [true, false] {
			TapHold := _THWR_State(Inherit)
			TapHold["keys"]["caps_lock"]["enabled"] := false
			Seen := {}, Label := Row[1] . "=" . Row[2]
			_THWR_Answers(Label, 1, "", WriteTapDanceSlot.Bind("caps_lock", Row[1], Row[2], _THWR_Ports(Seen, Target)*))
			Live := TapHold["keys"]["caps_lock"]
			AssertEqual(Row[2], Live[Row[1]], Label . " is what the key now does")
			AssertEqual("escape", Live["tap_action"], "the single tap is untouched")
			Assert(!Live.Has("enabled"), "a key another driver switched off is on again once the user sets it here")
			AssertEqual(Row[2], TOML_ParseDocument(Seen.content)["tap_hold"]["keys"]["caps_lock"][Row[1]], "and what the file says")
		}
	}
}
Test("tap-hold writer: a tap-dance slot takes an action, and after taps a hold or the layer too",
	() => _THWR_In(_THWR_DanceSlotsAreWritten))

_THWR_DanceSlotsRefuseUnknownValues(Target) {
	global TapHold
	Before := TapHold
	; A hold belongs after taps only: as a tap, it is no action. "mutated" is one
	; more name no catalogue has.
	for Row in [["tap_action_2", "ctrl"], ["tap_action_2", "nav"], ["tap_action_2", "nope"], ["tap_action_3", "mutated"],
			["hold_after_taps_1", "nope"], ["hold_after_taps_1", "ctrl+nope"]]
		_THWR_Refuses(Row[1] . "=" . Row[2],
			"Refusing unknown tap-dance action '" . Row[2] . "' for key 'caps_lock'.",
			WriteTapDanceSlot.Bind("caps_lock", Row[1], Row[2]))
	Assert(TapHold == Before && !FileExist(Target), "a refused slot changes nothing")
}
Test("tap-hold writer: a tap-dance slot refuses a value that names no action and no hold",
	() => _THWR_In(_THWR_DanceSlotsRefuseUnknownValues))

_THWR_DanceSlotsAreEmptied(Target) {
	global TapHold
	for Field in ["tap_action_2", "hold_after_taps_1"] {
		for Row in [["inherited", true, true], ["own", false, false], ["unsaid", "", false]] {
			TapHold := _THWR_State(Row[2])
			if (Row[2] == "")
				TapHold.Delete("inherit_defaults")
			TapHold["keys"]["caps_lock"][Field] := "enter"
			; Twice: emptying a slot that is already empty is no failure.
			_THWR_Answers(Row[1] . " " . Field, 1, "",
				WriteTapDanceSlot.Bind("caps_lock", Field, "", _THWR_Ports({}, Target)*))
			Live := TapHold["keys"]["caps_lock"]
			AssertEqual(Row[3], Live.Has(Field) ? true : false,
				"an emptied slot stays in the file only to hide the shipped one (" . Row[1] . ")")
			AssertEqual("", Live.Get(Field, ""), "an emptied slot does nothing")
		}
	}
}
Test("tap-hold writer: an emptied tap-dance slot hides the shipped one, and leaves the file otherwise",
	() => _THWR_In(_THWR_DanceSlotsAreEmptied))
