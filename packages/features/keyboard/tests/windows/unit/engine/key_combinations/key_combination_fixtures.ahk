; packages/features/keyboard/tests/windows/unit/engine/key_combinations/key_combination_fixtures.ahk

; ==============================================================================
; MODULE: Key Combination Fixtures
; DESCRIPTION:
; What the key combination tests share: a world of their own for the live state
; of the combinations, put back afterwards, and a watch that answers in the
; place of the functions the combinations call and tells each call. A test sees
; what the combinations ask of the tray, the configuration, the picker and the
; keyboard without any of them being touched.
; ==============================================================================

#Requires AutoHotkey v2.0

; The live state a combination test may change, as references.
_KCX_State() {
	global KeyCombinationTaps, KeyCombinationHolds, _KeyCombinationFirstKeys, _KeyCombinationTaken
	global _KeyCombinationHandled, _KeyCombinationPressAssignments, _KeyCombinationScanNames
	global _KeyCombinationKeysByScanName, _KeyCombinationHotkeysOn, _KeyCombinationPairMenu
	global KeyCombinationChords, KeyCombinationChordConfig, _KeyCombinationChordPolicy
	global _KeyCombinationChordFirsts, _KeyCombinationChordWaiting, _KeyCombinationChordWaitAt
	global _KeyCombinationChordTaken, _KeyCombinationChordQueue, _KeyCombinationChordBusy
	global _KeyCombinationChordReplaying, _KeyCombinationChordTimerFn, _KeyCombinationChordOwner
	global _KeyCombinationChordsEnabled, KEY_COMBINATION_NONE, KEY_COMBINATION_PAIR_SEPARATOR
	global CategoryEnabled, LayerEnabled, TapHold, ConfigurationFile, GestureActionParameters
	global _TH_LayerOwner, _TH_OwnedModifiers, _OB_ALTGR_PASSTHROUGH, _KeyCombinationChordAdmitted
	return [&KeyCombinationTaps, &KeyCombinationHolds, &_KeyCombinationFirstKeys, &_KeyCombinationTaken,
		&_KeyCombinationHandled, &_KeyCombinationPressAssignments, &_KeyCombinationScanNames,
		&_KeyCombinationKeysByScanName, &_KeyCombinationHotkeysOn, &_KeyCombinationPairMenu,
		&KeyCombinationChords, &KeyCombinationChordConfig, &_KeyCombinationChordPolicy,
		&_KeyCombinationChordFirsts, &_KeyCombinationChordWaiting, &_KeyCombinationChordWaitAt,
		&_KeyCombinationChordTaken, &_KeyCombinationChordQueue, &_KeyCombinationChordBusy,
		&_KeyCombinationChordReplaying, &_KeyCombinationChordTimerFn, &_KeyCombinationChordOwner,
		&_KeyCombinationChordsEnabled, &KEY_COMBINATION_NONE, &KEY_COMBINATION_PAIR_SEPARATOR,
		&CategoryEnabled, &LayerEnabled, &TapHold, &ConfigurationFile, &GestureActionParameters,
		&_TH_LayerOwner, &_TH_OwnedModifiers, &_OB_ALTGR_PASSTHROUGH, &_KeyCombinationChordAdmitted]
}

; Runs Body with no combination assigned, no press in flight and no tap-hold,
; and puts everything back.
KCX_World(Body) {
	global _KeyCombinationTaken, _KeyCombinationHandled, _KeyCombinationPressAssignments
	global _KeyCombinationScanNames, _KeyCombinationKeysByScanName, KeyCombinationChordConfig
	global _KeyCombinationChordPolicy, _KeyCombinationChordFirsts, _KeyCombinationChordTaken
	global _KeyCombinationChordQueue, _KeyCombinationChordsEnabled, KeyCombinationChords
	global _KeyCombinationHotkeysOn, _KeyCombinationChordOwner, _KeyCombinationChordWaiting
	global _KeyCombinationChordBusy, _KeyCombinationChordReplaying, _KeyCombinationChordAdmitted
	global CategoryEnabled, LayerEnabled, TapHold, _TH_LayerOwner, _TH_OwnedModifiers, _OB_ALTGR_PASSTHROUGH
	Refs := _KCX_State(), Saved := []
	for Ref in Refs
		Saved.Push(IsSetRef(Ref) ? { Value: %Ref% } : 0)
	try {
		KCX_Assign(Map(), Map())
		_KeyCombinationTaken := Map(), _KeyCombinationHandled := Map(), _KeyCombinationPressAssignments := Map()
		_KeyCombinationChordAdmitted := Map(), _KeyCombinationScanNames := Map(), _KeyCombinationKeysByScanName := Map(), _KeyCombinationHotkeysOn := Map()
		for Id in KeyCombinationKeyIds() {
			Scan := Format("SC{:03X}", _TapHoldScanCodeOf(Id))
			_KeyCombinationScanNames[Id] := Scan, _KeyCombinationKeysByScanName[Scan] := Id
		}
		KeyCombinationChords := Map(), KeyCombinationChordConfig := KeyCombinationChordSettings(100, 0)
		_KeyCombinationChordPolicy := 0, _KeyCombinationChordFirsts := Map(), _KeyCombinationChordTaken := Map()
		_KeyCombinationChordQueue := [], _KeyCombinationChordsEnabled := true, _KeyCombinationChordOwner := 0
		_KeyCombinationChordWaiting := "", _KeyCombinationChordBusy := false, _KeyCombinationChordReplaying := ""
		CategoryEnabled := CategoryEnabled.Clone(), CategoryEnabled["KeyCombinations"] := true
		LayerEnabled := false, _TH_LayerOwner := 0, _TH_OwnedModifiers := Map(), _OB_ALTGR_PASSTHROUGH := false
		TapHold := Map("keys", Map(), "layers", Map())
		return Body.Call()
	} finally {
		for Index, Ref in Refs
			%Ref% := IsObject(Saved[Index]) ? Saved[Index].Value : unset
	}
}

; Puts these slots in force, as the reading of the configuration does.
KCX_Assign(Taps, Holds) {
	global KeyCombinationTaps := Taps, KeyCombinationHolds := Holds
	global _KeyCombinationFirstKeys := _KeyCombinationIndexFirstKeys(Taps, Holds)
}

; Answers in the place of some functions while Body runs, and tells each call.
; @param Answers {Map} Function name -> its answer, or a function that gives it.
; @param Body {Func} Takes the calls, an Array filled as they come.
; @returns {Array} The calls, « name(arguments) ».
KCX_Watch(Answers, Body) {
	Calls := [], Watched := []
	try {
		for Name, Answer in Answers {
			Fn := %Name%
			Fn.DefineProp("Call", { Call: _KCX_Answer.Bind(Calls, Name, Answer) })
			Watched.Push(Fn)
		}
		Body.Call(Calls)
	} finally {
		for Fn in Watched
			Fn.DeleteProp("Call")
	}
	return Calls
}

; What Work answers under KCX_Watch, then the calls it made, on one line.
KCX_Play(Answers, Work) {
	Answer := "", Text := ""
	Calls := KCX_Watch(Answers, (*) => Answer := Work.Call())
	for Call in Calls
		Text .= " " . Call
	return KCX_Told(Answer) . " |" . Text
}

_KCX_Answer(Calls, Name, Answer, Self, Args*) {
	Calls.Push(Name . "(" . _KCX_Items(Args) . ")")
	return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
}

; The four log levels, silent, for KCX_Watch.
KCX_Logs(Others := 0) {
	Answers := Map("LoggerDebug", 0, "LoggerInfo", 0, "LoggerWarn", 0, "LoggerError", 0)
	for Name, Answer in (Others is Map ? Others : Map())
		Answers[Name] := Answer
	return Answers
}

; One readable text for a value a function was given.
KCX_Told(Value) {
	if Value is String
		return "'" . Value . "'"
	if !IsObject(Value)
		return String(Value)
	if Value is Array
		return "[" . _KCX_Items(Value) . "]"
	if HasMethod(Value, "Call")
		return (Value is Func && Value.Name != "") ? "<" . Value.Name . ">" : "<function>"
	Text := ""
	if Value is Map || Type(Value) == "Object" {
		for Name, Item in (Value is Map ? Value : Value.OwnProps())
			Text .= (Text == "" ? "" : ", ") . Name . ": " . KCX_Told(Item)
		return "{" . Text . "}"
	}
	return "<" . Type(Value) . ">"
}

_KCX_Items(Values) {
	Text := ""
	loop Values.Length
		Text .= (A_Index > 1 ? ", " : "") . (Values.Has(A_Index) ? KCX_Told(Values[A_Index]) : "")
	return Text
}

; Compares the calls with those expected, one by one.
KCX_AssertCalls(Expected, Calls, Context) {
	for Index, Line in Expected
		AssertEqual(Line, Calls.Has(Index) ? Calls[Index] : "(no such call)", Context . ", call " . Index)
	AssertEqual(Expected.Length, Calls.Length, Context . ": no other call than " . KCX_Told(Calls))
}

; What a call raises: its type, the function that refuses, its message and the
; value refused, or "" when it returns.
KCX_Raised(Fn, Args*) {
	try Fn.Call(Args*)
	catch as Err
		return Type(Err) . " of " . Err.What . ": " . Err.Message . (Err.Extra == "" ? "" : " [" . Err.Extra . "]")
	return ""
}
