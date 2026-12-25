; tests/unit/ai/prediction/bridge/test_bridge_typing_source.ahk

; ==============================================================================
; MODULE: LLM Bridge Typing Source
; DESCRIPTION:
; A rolling AI context belongs to one window, one control and one field. These
; cases check who may keep feeding a context, what a focus change drops, and what
; makes a text already read stale.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Who owns a context =======
; =====================================
; =====================================

_LBF_SameSourceTable() {
	Full := Map("hwnd", 101, "control", 102)
	for Row in [
		["the same target", Full, Full.Clone(), true],
		["the smallest handles", Map("hwnd", 1, "control", 1), Map("hwnd", 1, "control", 1), true],
		["another window", Full, Map("hwnd", 100, "control", 102), false],
		["another control", Full, Map("hwnd", 101, "control", 103), false],
		["no window on either side", Map("hwnd", 0, "control", 102), Map("hwnd", 0, "control", 102), false],
		["no control on either side", Map("hwnd", 101, "control", 0), Map("hwnd", 101, "control", 0), false],
		["window unknown on both sides", Map("control", 102), Map("control", 102), false],
		["control unknown on both sides", Map("hwnd", 101), Map("hwnd", 101), false],
		["window unknown in the second", Map("hwnd", 1, "control", 102), Map("control", 102), false],
		["control unknown in the second", Map("hwnd", 101, "control", 1), Map("hwnd", 101), false],
		["no first source", 0, Full, false],
		["no second source", Full, 0, false],
		["no source at all", "", "", false]]
		AssertEqual(Row[4], _LLM_Bridge_SameTypingSource(Row[2], Row[3]) ? true : false, Row[1])
}
Test("LLM bridge source: only two known and equal targets are one source", _LBF_SameSourceTable)

_LBF_FieldTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global SFD_FIELD_CACHE
		AssertTrue(_LLM_Bridge_TypingFieldCurrent(_LBF_Source()), "the focused field is current")
		AssertFalse(_LLM_Bridge_TypingFieldCurrent(0), "no source has no field")
		AssertFalse(_LLM_Bridge_TypingFieldCurrent(_LBF_Source("input_focus_generation", 46)), "a focus change ends the field")
		AssertFalse(_LLM_Bridge_TypingFieldCurrent(_LBF_Source("input_element_id", "fixture:other")), "another element is another field")
		Bare := Map("input_focus_generation", 47)
		AssertFalse(_LLM_Bridge_TypingFieldCurrent(Bare), "an unnamed element is not the named one")
		SFD_FIELD_CACHE["current_element_id"] := ""
		AssertTrue(_LLM_Bridge_TypingFieldCurrent(Bare), "a field no reader named matches a source without a name")
		for Generation in [1, -2] {
			SFD_FIELD_CACHE["focus_generation"] := Generation
			AssertFalse(_LLM_Bridge_TypingFieldCurrent(Map()), "a source without a focus generation is never current")
		}
	}
}
Test("LLM bridge source: a field is its focus generation and its element", _LBF_FieldTable)

_LBF_BindKeepsTheOwnedContext() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Bridge_BufferSource, _LLM_Engine
		global _LLM_Bridge_Active, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentBufferSource
		global _LLM_Bridge_AgentContentGeneration
		_LLM_Bridge_Buffer := "kept"
		Owned := _LLM_Bridge_BufferSource
		AssertTrue(_LLM_Bridge_BindTypingSource(State.Focus, true) == Owned, "the same field keeps its owner")
		AssertEqual("kept", _LLM_Bridge_Buffer, "and its context")
		AssertEqual(5, _LLM_Bridge_ContentGeneration, "without a new content generation")
		AssertEqual("seed", _LLM_Engine["last_buffer"], "nor a word to the engine")
		_LLM_Bridge_AgentBuffer := "agent"
		AssertFalse(_LLM_Bridge_BindTypingSource(State.Focus, false), "the agent feed owns nothing while predictions run")
		_LLM_Bridge_Active := false
		AssertFalse(_LLM_Bridge_BindTypingSource(State.Focus, true), "a stopped bridge owns no prediction context")
		AssertEqual("kept", _LLM_Bridge_Buffer, "a refused binding edits nothing")
		AssertTrue(_LLM_Bridge_BindTypingSource(State.Focus, false) == _LLM_Bridge_AgentBufferSource, "the stopped bridge serves the agent")
		AssertEqual("agent", _LLM_Bridge_AgentBuffer, "whose context stays")
		AssertEqual(7, _LLM_Bridge_AgentContentGeneration, "at its generation")
		Suspend(true)
		AssertFalse(_LLM_Bridge_BindTypingSource(State.Focus, false), "a paused driver binds nothing")
		Suspend(false)
		_LBF_AssertInterruptible(() => _LLM_Bridge_BindTypingSource(State.Focus, false), "binding gives the thread back")
	}
}
Test("LLM bridge source: the same field keeps its context, a refused binding edits nothing", _LBF_BindKeepsTheOwnedContext)

; Each way a context can stop belonging to the live field.
_LBF_Departures() {
	return Map(
		"another window", (State) => State.Focus["hwnd"] := 100,
		"another control", (State) => State.Focus["control"] := 103,
		"a new input epoch", (State) => _LBF_Write("_PrefixDeferredGeneration", {Known: true, Value: 4}),
		"a focus change", (State) => _LBF_Read("SFD_FIELD_CACHE").Value["focus_generation"] := 48,
		"another element", (State) => _LBF_Read("SFD_FIELD_CACHE").Value["current_element_id"] := "fixture:next")
}

_LBF_BindDropsTheOldContext() {
	for Label, Leave in _LBF_Departures()
		for Active in [true, false]
			_LBF_Run(_Body.Bind(Label, Leave, Active))
	_Body(Label, Leave, Active, State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Bridge_BufferSource, _LLM_Engine
		global _LLM_Bridge_Active, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentBufferSource
		global _LLM_Bridge_AgentContentGeneration, _PrefixDeferredGeneration, SFD_FIELD_CACHE
		_LLM_Bridge_Active := Active
		_LLM_Bridge_Buffer := "secret", _LLM_Bridge_AgentBuffer := "secret"
		OldPrediction := _LLM_Bridge_BufferSource, OldAgent := _LLM_Bridge_AgentBufferSource
		Leave.Call(State)
		Bound := _LLM_Bridge_BindTypingSource(State.Focus, Active)
		AssertEqual(Active ? "" : "secret", _LLM_Bridge_Buffer, Label . ": prediction context")
		AssertEqual(Active ? "secret" : "", _LLM_Bridge_AgentBuffer, Label . ": agent context")
		AssertEqual(Active ? 6 : 5, _LLM_Bridge_ContentGeneration, Label . ": prediction generation")
		AssertEqual(Active ? 7 : 8, _LLM_Bridge_AgentContentGeneration, Label . ": agent generation")
		AssertEqual(Active ? "" : "seed", _LLM_Engine["last_buffer"], Label . ": the engine forgets the old text")
		AssertTrue(Bound == (Active ? _LLM_Bridge_BufferSource : _LLM_Bridge_AgentBufferSource), Label . ": the new owner is published")
		AssertTrue((Active ? OldAgent : OldPrediction) == (Active ? _LLM_Bridge_AgentBufferSource : _LLM_Bridge_BufferSource), Label . ": the other context keeps its owner")
		AssertEqual(State.Focus["hwnd"], Bound["hwnd"], Label), AssertEqual(State.Focus["control"], Bound["control"], Label)
		AssertEqual(_PrefixDeferredGeneration, Bound["typing_epoch"], Label . ": the owner carries the epoch")
		AssertEqual(SFD_FIELD_CACHE["focus_generation"], Bound["input_focus_generation"], Label . ": and the focus generation")
		AssertEqual(SFD_FIELD_CACHE["current_element_id"], Bound["input_element_id"], Label . ": and the element")
		AssertEqual(2, State.Focus.Count, Label . ": the caller's receipt is left alone")
	}
}
Test("LLM bridge source: leaving the field starts an empty context under a new owner", _LBF_BindDropsTheOldContext)

_LBF_BindRefusesAnUnknownTarget() {
	for Active in [true, false]
		_LBF_Run(_Body.Bind(Active))
	_Body(Active, State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentBufferSource
		global _LLM_Bridge_BufferSource, _LLM_Bridge_AgentContentGeneration, _PrefixDeferredGeneration
		_LLM_Bridge_Active := Active
		_LLM_Bridge_Buffer := "secret", _LLM_Bridge_AgentBuffer := "secret"
		AssertEqual(0, _LLM_Bridge_BindTypingSource(Map("hwnd", 101, "control", 0), Active), "no control, no owner")
		AssertEqual("", Active ? _LLM_Bridge_Buffer : _LLM_Bridge_AgentBuffer, "the context left behind is dropped all the same")
		if !Active {
			AssertEqual(0, _LLM_Bridge_AgentBufferSource, "the agent context has no owner any more")
			AssertEqual(8, _LLM_Bridge_AgentContentGeneration, "and its readers are retired")
		}
		; A context whose owner carries no epoch was never bound: it is not reused.
		for Epoch in [1, -2] {
			Orphan := _LBF_Source()
			Orphan.Delete("typing_epoch")
			_LLM_Bridge_BufferSource := Orphan, _LLM_Bridge_AgentBufferSource := Orphan
			_PrefixDeferredGeneration := Epoch
			Bound := _LLM_Bridge_BindTypingSource(State.Focus, Active)
			AssertFalse(Bound == Orphan, "an owner without an epoch is replaced")
			AssertEqual(Epoch, Bound["typing_epoch"])
		}
	}
}
Test("LLM bridge source: an unknown target owns nothing and still drops the old text", _LBF_BindRefusesAnUnknownTarget)





; ==========================================
; ==========================================
; ======= 2/ Is a typed text current =======
; ==========================================
; ==========================================

_LBF_StateCurrentTable() {
	for Active in [true, false] {
		_LBF_Run(_Current.Bind(Active, "untouched", (*) => 0, true))
		_LBF_Run(_Current.Bind(Active, "paused", (*) => Suspend(true), false))
		_LBF_Run(_Current.Bind(Active, "bridge switched", _Switch, false))
		_LBF_Run(_Current.Bind(Active, "context taken by another control", _Reown, false))
		_LBF_Run(_Current.Bind(Active, "text edited", _Edit, false))
		for Label, Leave in _LBF_Departures()
			_LBF_Run(_Current.Bind(Active, Label, Leave, Label == "another window" || Label == "another control"))
	}
	_Switch(State) {
		global _LLM_Bridge_Active := !_LLM_Bridge_Active
	}
	_Edit(State) {
		global _LLM_Bridge_ContentGeneration, _LLM_Bridge_AgentContentGeneration, _LLM_Bridge_Active
		if _LLM_Bridge_Active
			_LLM_Bridge_ContentGeneration += 1
		else
			_LLM_Bridge_AgentContentGeneration += 1
	}
	_Reown(State) {
		global _LLM_Bridge_BufferSource, _LLM_Bridge_AgentBufferSource
		_LLM_Bridge_BufferSource := _LBF_Source("control", 103), _LLM_Bridge_AgentBufferSource := _LBF_Source("control", 103)
	}
	_Current(Active, Label, Change, Expected, State) {
		global _LLM_Bridge_Active, _PrefixDeferredGeneration
		_LLM_Bridge_Active := Active
		Generation := Active ? 5 : 7
		Change.Call(State)
		AssertEqual(Expected, _LLM_Bridge_TypingStateCurrent(_LBF_Source(), Active, Generation) ? true : false,
			Label . ", active " . Active . ": the RAM state")
		if Label != "untouched"
			return
		AssertFalse(_LLM_Bridge_TypingStateCurrent(_LBF_Source(), Active, Generation + 1), "a newer text is not this one")
		Bare := _LBF_Source()
		Bare.Delete("typing_epoch")
		for Epoch in [1, -2] {
			_PrefixDeferredGeneration := Epoch
			AssertFalse(_LLM_Bridge_TypingStateCurrent(Bare, Active, Generation), "a source without an epoch is never current")
		}
	}
}
Test("LLM bridge source: every owner change retires the text already read", _LBF_StateCurrentTable)

_LBF_SourceCurrentReadsFocusOnce() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_ReadLiveFocus, _LLM_Bridge_ContentGeneration
		Probe := {Focus: 0, Guard: 0}
		_LLM_Bridge_ReadLiveFocus := () => (Probe.Focus += 1, State.Focus.Clone())
		Current := (Fn := unset) => _LLM_Bridge_TypingSourceCurrent(_LBF_Source(), true, 5, Fn?)
		AssertTrue(Current.Call(), "the focused field is current without a guard")
		AssertTrue(Current.Call(() => (Probe.Guard += 1, true)), "and with a guard that agrees")
		AssertEqual(2, Probe.Guard, "the guard is asked before and after the native read")
		AssertEqual(2, Probe.Focus, "one native read each")
		AssertFalse(Current.Call(() => false), "a refused guard refuses")
		AssertEqual(2, Probe.Focus, "without a native read")
		AssertFalse(Current.Call(() => (Probe.Guard += 1) == 3), "a guard retired during the read refuses")
		AssertFalse(Current.Call(() => (Probe.Guard += 1, _LLM_Bridge_ContentGeneration := Probe.Guard == 6 ? 6 : 5, true)),
			"a guard that lets a newer text in refuses the older one")
		_LLM_Bridge_ContentGeneration := 5
		State.Focus["control"] := 103
		AssertFalse(Current.Call(), "the focus moved to another control")
		State.Focus["control"] := 102
		_LLM_Bridge_ReadLiveFocus := () => (_LLM_Bridge_ContentGeneration := 6, State.Focus.Clone())
		AssertFalse(Current.Call(), "text typed during the native read retires the older one")
		_LLM_Bridge_ContentGeneration := 5, Probe.Guard := 0
		AssertFalse(Current.Call(() => (Probe.Guard += 1, true))), AssertEqual(1, Probe.Guard, "whose guard is not asked again")
	}
}
Test("LLM bridge source: the native focus is read once, between two checks", _LBF_SourceCurrentReadsFocusOnce)
