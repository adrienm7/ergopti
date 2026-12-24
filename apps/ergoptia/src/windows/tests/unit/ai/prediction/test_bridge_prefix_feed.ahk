; tests/unit/ai/prediction/test_bridge_prefix_feed.ahk

; ==============================================================================
; MODULE: LLM Bridge Prefix Feed and Deferred Observer
; DESCRIPTION:
; The keyboard hook only mirrors a character in memory and leaves one timer
; behind; everything that reads a file, a field or an engine runs from that
; timer, if the character is still the newest one. These cases check what the
; mirror admits, what makes a pending observer stale, and what it then does.
; ==============================================================================

#Requires AutoHotkey v2.0

; Feeds one character as the prefix hook does and returns the answer.
_LBP_Feed(State, Char, FocusFn := unset, WantedFn := unset) {
	State.Scheduled := []
	return LLM_Bridge_FeedCharForPrefix(Char, (Fn, Period) => State.Scheduled.Push([Fn, Period]),
		IsSet(FocusFn) ? FocusFn : () => State.Focus.Clone(), WantedFn?)
}





; ========================================
; ========================================
; ======= 1/ Mirroring a character =======
; ========================================
; ========================================

_LBP_MirrorsPredictions() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Bridge_AgentBuffer, _LLM_Bridge_PrefixObserver, _LLM_Engine
		global _LLM_Bridge_BufferAgentSafe
		Previous := Critical("Off")
		try Message := _LBF_Raised(() => _LBP_Feed(State, "a"))
		finally Critical(Previous)
		AssertEqual("Error: Prefix character mirroring requires a serialized input transaction.", Message)
		AssertEqual("", _LLM_Bridge_Buffer)
		AssertEqual(1, _LBP_Feed(State, "a"))
		AssertEqual("a", _LLM_Bridge_Buffer), AssertEqual("", _LLM_Bridge_AgentBuffer)
		AssertEqual(6, _LLM_Bridge_ContentGeneration), AssertEqual(1, _LLM_Bridge_BufferAgentSafe)
		AssertEqual(11, _LLM_Engine["request_id"], "an older answer is refused at once")
		AssertEqual("", _LLM_Engine["active_request_signature"])
		AssertEqual("LLM_Engine_CancelTimer", _LBF_Order(State), "no agent, field or file is read in the hook")
		AssertEqual(1, State.Scheduled.Length), AssertEqual(-1, State.Scheduled[1][2], "one timer, once")
		Owner := _LLM_Bridge_PrefixObserver
		AssertTrue(State.Scheduled[1][1] == Owner.Timer)
		AssertEqual("a", Owner.Char), AssertEqual(1, Owner.Active), AssertEqual(0, Owner.CapturedSecure)
		AssertEqual(11, Owner.PhysicalGeneration), AssertEqual(3, Owner.LifecycleGeneration)
		AssertEqual(102, Owner.Source["control"]), AssertEqual(101, Owner.FocusFn.Call()["hwnd"])
		_LLM_Engine.Delete("request_id")
		AssertEqual(1, _LBP_Feed(State, "b"))
		AssertEqual("ab", _LLM_Bridge_Buffer), AssertEqual(1, _LLM_Engine["request_id"])
		AssertEqual(0, Owner.Timer, "the newer character replaces the older observer")
		AssertEqual(1, LLM_Bridge_FeedCharForPrefix("c", (*) => 0), "without a port the live focus is read")
		AssertEqual("abc", _LLM_Bridge_Buffer)
	}
}
Test("LLM bridge prefix feed: a character is mirrored in memory and reported later", _LBP_MirrorsPredictions)

_LBP_MirrorsTheAgent() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentFeeding
		global _LLM_Bridge_PrefixObserver, _LLM_Engine
		_LLM_Bridge_Active := false
		AssertEqual(1, _LBP_Feed(State, "a", , () => true))
		AssertEqual("a", _LLM_Bridge_AgentBuffer), AssertEqual("", _LLM_Bridge_Buffer), AssertEqual(1, _LLM_Bridge_AgentFeeding)
		AssertEqual(0, _LLM_Bridge_PrefixObserver.Active)
		AssertEqual("", _LBF_Order(State), "no prediction is touched"), AssertEqual(10, _LLM_Engine["request_id"])
		AssertEqual(0, _LBP_Feed(State, "b", , () => false), "an agent that does not watch is fed nothing")
		AssertEqual("", _LLM_Bridge_AgentBuffer), AssertEqual(0, _LLM_Bridge_AgentFeeding), AssertEqual(0, _LLM_Bridge_PrefixObserver)
		AssertEqual(0, State.Scheduled.Length)
		AssertEqual(0, _LBP_Feed(State, "c"), "without a port the agent's own answer decides")
		State.Answers["LLM_Agent_WatchesTyping"] := true
		AssertEqual(1, _LBP_Feed(State, "d")), AssertEqual("d", _LLM_Bridge_AgentBuffer)
		AssertEqual(2, _LBF_Count(State, "LLM_Agent_WatchesTyping"))
	}
}
Test("LLM bridge prefix feed: while predictions are off only a watching agent is fed", _LBP_MirrorsTheAgent)

; Each change that can happen while the focus is being read, or before a check.
_LBP_Pause(*) {
	Suspend(true)
}
_LBP_Flip(*) {
	global _LLM_Bridge_Active := !_LLM_Bridge_Active
}
_LBP_Epoch(*) {
	global _PrefixDeferredGeneration += 1
}
_LBP_Text(*) {
	global _LLM_Bridge_ContentGeneration, _LLM_Bridge_AgentContentGeneration, _LLM_Bridge_Active
	if _LLM_Bridge_Active
		_LLM_Bridge_ContentGeneration += 1
	else
		_LLM_Bridge_AgentContentGeneration += 1
}
_LBP_Field(*) {
	global SFD_FIELD_CACHE
	SFD_FIELD_CACHE["focus_generation"] += 1
}
_LBP_Element(*) {
	global SFD_FIELD_CACHE
	SFD_FIELD_CACHE["current_element_id"] := "fixture:next"
}

_LBP_Interruptions() {
	return Map("a pause", _LBP_Pause, "a switched bridge", _LBP_Flip, "a new input epoch", _LBP_Epoch,
		"newer text", _LBP_Text, "a focus change", _LBP_Field, "another element", _LBP_Element)
}

_LBP_FocusReadRetires() {
	for Active in [true, false]
		for Label, Change in _LBP_Interruptions()
			_LBF_Run(_Body.Bind(Active, Label, Change))
	_Body(Active, Label, Change, State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer
		_LLM_Bridge_Active := Active
		Read() {
			Change.Call()
			return State.Focus.Clone()
		}
		AssertEqual(0, _LBP_Feed(State, "a", Read, () => true), Label . ", active " . Active . ": the character is dropped")
		AssertEqual("", _LLM_Bridge_Buffer . _LLM_Bridge_AgentBuffer, Label . ": from every context")
		AssertEqual(0, State.Scheduled.Length, Label . ": and nobody hears of it")
	}
}
Test("LLM bridge prefix feed: anything that changes during the focus read drops the character", _LBP_FocusReadRetires)

_LBP_PrivateCharacters() {
	Secure := Map("hwnd", 101, "control", 102, "NativeConclusive", 1, "NativeSecure", 1)
	for Row in [[true, true, false, 11], [true, "missing", false, 11], [true, false, true, 11], [false, true, false, 10], [false, false, false, 10]]
		_LBF_Run(_Body.Bind(Row*))
	_Body(Active, Filter, Kept, RequestId, State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, _LLM_Engine, _LLM_Bridge_PrefixObserver
		global _LLM_Bridge_BufferAgentSafe, _LLM_Bridge_AgentFeeding, _LLM_Bridge_ContentGeneration, _LLM_Bridge_AgentContentGeneration
		Label := "active " . Active . ", filter " . Filter
		_LLM_Bridge_Active := Active, _LLM_Bridge_AgentFeeding := !Active
		_LLM_Bridge_Buffer := Active ? "typed " : "", _LLM_Bridge_AgentBuffer := Active ? "" : "typed "
		if Filter == "missing"
			_LLM_Engine.Delete("disable_password_fields")
		else
			_LLM_Engine["disable_password_fields"] := Filter
		AssertEqual(1, _LBP_Feed(State, "s", () => Secure.Clone(), () => true), Label . ": the refusal is reported later")
		AssertEqual(Kept ? "typed s" : "", _LLM_Bridge_Buffer . _LLM_Bridge_AgentBuffer, Label . ": a private character ends its context")
		AssertEqual(1, _LLM_Bridge_PrefixObserver.CapturedSecure, Label . ": the observer knows it was private")
		AssertEqual(!Kept, _LLM_Bridge_BufferAgentSafe, Label . ": a private context kept for predictions is closed to the agent")
		AssertEqual(RequestId, _LLM_Engine["request_id"], Label)
		AssertEqual(Active ? 6 : 5, _LLM_Bridge_ContentGeneration, Label), AssertEqual(Active ? 7 : 8, _LLM_Bridge_AgentContentGeneration, Label)
		AssertEqual(0, _LBP_Feed(State, Chr(0xD83D), () => Secure.Clone(), () => true), Label . ": half a character is not reported")
		AssertEqual(0, State.Scheduled.Length, Label)
	}
}
Test("LLM bridge prefix feed: a private character never enters a protected context", _LBP_PrivateCharacters)

_LBP_FocusNowhere() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer
		_LLM_Bridge_Buffer := "typed"
		AssertEqual(0, _LBP_Feed(State, "a", () => Map("hwnd", 101, "control", 0)), "no control, no context")
		AssertEqual("", _LLM_Bridge_Buffer), AssertEqual(0, State.Scheduled.Length)
	}
}
Test("LLM bridge prefix feed: a character typed nowhere is dropped with the old text", _LBP_FocusNowhere)

_LBP_SurrogatePairs() {
	for Active in [true, false]
		_LBF_Run(_Body.Bind(Active))
	_Body(Active, State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, _LLM_Bridge_PrefixObserver
		_LLM_Bridge_Active := Active
		High := Chr(0xD83D), Low := Chr(0xDE00)
		Text() => Active ? _LLM_Bridge_Buffer : _LLM_Bridge_AgentBuffer
		Feed(Char) => _LBP_Feed(State, Char, , () => true)
		AssertEqual(1, Feed("a")), AssertEqual(0, Feed(High), "half a character is not reported")
		AssertEqual("a" . High, Text(), "but waits in the context"), AssertEqual(0, _LLM_Bridge_PrefixObserver, "and the older report is void")
		AssertEqual(1, _LBF_Count(State, "LLM_Agent_InvalidateTyping"))
		AssertEqual(Active ? 2 : 0, _LBF_Count(State, "LLM_Engine_CancelTimer"), "one withdrawal for each character")
		AssertEqual(1, Feed(Low)), AssertEqual("a" . High . Low, Text())
		AssertEqual(High . Low, _LLM_Bridge_PrefixObserver.Char, "the whole character is reported")
		AssertEqual(1, Feed("b")), AssertEqual("b", _LLM_Bridge_PrefixObserver.Char)
		AssertEqual(1, Feed("x" . High . Low)), AssertEqual("x" . High . Low, _LLM_Bridge_PrefixObserver.Char, "a chunk stays whole")
		AssertEqual(0, Feed(High)), AssertEqual(1, Feed("c"))
		AssertEqual("c", Text(), "an abandoned half ends its context")
		AssertEqual(1, Feed("")), AssertEqual("", _LLM_Bridge_PrefixObserver.Char, "an empty event is reported as such")
		_LLM_Bridge_Buffer := "", _LLM_Bridge_AgentBuffer := ""
		AssertEqual(1, Feed(""), "even on an empty context")
	}
}
Test("LLM bridge prefix feed: a split character is reported once, whole", _LBP_SurrogatePairs)





; =======================================
; =======================================
; ======= 2/ The pending observer =======
; =======================================
; =======================================

_LBP_Schedule() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_PrefixObserver
		Scheduled := []
		Schedule := (Fn, Period) => Scheduled.Push([Fn, Period])
		Focus := () => Map("hwnd", 7, "control", 8)
		AssertEqual(1, _LLM_Bridge_SchedulePrefixObserver("a", Schedule, Focus))
		First := _LLM_Bridge_PrefixObserver
		AssertEqual(8, First.Source["control"], "without a source the focus names it"), AssertEqual(0, First.CapturedSecure)
		Source := _LBF_Source()
		AssertEqual(1, _LLM_Bridge_SchedulePrefixObserver("b", Schedule, Focus, Source, true))
		Second := _LLM_Bridge_PrefixObserver
		AssertEqual(102, Second.Source["control"]), AssertFalse(Second.Source == Source, "a source is copied"), AssertEqual(1, Second.CapturedSecure)
		AssertEqual(0, First.Timer), AssertTrue(_LBF_Args(State, "TimerSetCallback")[1] == Scheduled[1][1], "the older timer is cancelled")
		AssertEqual(0, _LBF_Args(State, "TimerSetCallback")[2])
		Answer := {Value: -1}
		_LBF_AssertInterruptible(() => Answer.Value := LLM_Bridge_CancelPrefixObserver(), "cancelling gives the thread back")
		AssertEqual(1, Answer.Value, "a pending observer was cancelled")
		AssertEqual(0, _LLM_Bridge_PrefixObserver), AssertEqual(0, LLM_Bridge_CancelPrefixObserver(), "once")
		AssertEqual(2, _LBF_Count(State, "TimerSetCallback"))
		_LLM_Bridge_PrefixObserver := {Timer: 0}
		AssertEqual(1, LLM_Bridge_CancelPrefixObserver()), AssertEqual(2, _LBF_Count(State, "TimerSetCallback"), "a timer that ran is not cancelled")
	}
}
Test("LLM bridge observer: one pending observer at a time, cancelled by its own timer", _LBP_Schedule)

; An observer of the fixture's own field, published as the pending one.
_LBP_Owner(State, Active := true, Changes := unset) {
	global _LLM_Bridge_PrefixObserver
	State.FocusReads := 0
	Owner := {Active: Active, Char: "a", Source: _LBF_Source(), CapturedSecure: false,
		FocusFn: (*) => (State.FocusReads += 1, State.Focus.Clone()),
		PhysicalGeneration: 11, LifecycleGeneration: 3, Timer: () => 0}
	if IsSet(Changes)
		for Name, Value in Changes.OwnProps()
			Owner.%Name% := Value
	_LLM_Bridge_PrefixObserver := Owner
	return Owner
}

_LBP_NonePending(*) {
	global _LLM_Bridge_PrefixObserver := 0
}
_LBP_OtherPending(*) {
	global _LLM_Bridge_PrefixObserver := {Timer: 0}
}
_LBP_NewerKey(*) {
	global _KS_PhysicalInputGeneration += 1
}

_LBP_CurrentTable() {
	Changes := Map("a pause", _LBP_Pause, "nothing pending", _LBP_NonePending, "another observer pending", _LBP_OtherPending,
		"a focus change", _LBP_Field, "a switched bridge", _LBP_Flip, "a new input epoch", _LBP_Epoch, "a newer key", _LBP_NewerKey)
	for Active in [true, false]
		for Label, Change in Changes
			for Early in [true, false]
				_LBF_Run(_Body.Bind(Active, Label, Change, Early))
	_Body(Active, Label, Change, Early, State) {
		global _LLM_Bridge_Active
		_LLM_Bridge_Active := Active
		Owner := _LBP_Owner(State, Active)
		AssertTrue(_LLM_Bridge_PrefixObserverStillCurrent(Owner), "the pending observer is current")
		State.FocusReads := 0
		if Early {
			Change.Call()
			AssertFalse(_LLM_Bridge_PrefixObserverStillCurrent(Owner), Label . " before the focus read")
			AssertEqual(0, State.FocusReads, Label . ": no focus is read for a retired observer")
			return
		}
		Owner.FocusFn := (*) => (Change.Call(), State.FocusReads += 1, State.Focus.Clone())
		AssertFalse(_LLM_Bridge_PrefixObserverStillCurrent(Owner), Label . " during the focus read")
		AssertEqual(1, State.FocusReads)
	}
}
Test("LLM bridge observer: whatever changed, before or during the focus read, retires it", _LBP_CurrentTable)

_LBP_CurrentText() {
	for Active in [true, false]
		_LBF_Run(_Body.Bind(Active))
	_Body(Active, State) {
		global _LLM_Bridge_Active, _LLM_Bridge_ContentGeneration
		_LLM_Bridge_Active := Active
		Owner := _LBP_Owner(State, Active)
		AssertTrue(_LLM_Bridge_PrefixObserverStillCurrent(Owner, 5), "its own text")
		State.FocusReads := 0
		AssertEqual(!Active, _LLM_Bridge_PrefixObserverStillCurrent(Owner, 4) ? true : false, "newer text retires a prediction, an agent reads its own")
		AssertEqual(Active ? 0 : 1, State.FocusReads, "a prediction's older text needs no focus read")
		Owner.FocusFn := (*) => (_LLM_Bridge_ContentGeneration := 6, State.Focus.Clone())
		AssertEqual(!Active, _LLM_Bridge_PrefixObserverStillCurrent(Owner, 5) ? true : false, "text typed during the focus read")
		AssertTrue(_LLM_Bridge_PrefixObserverStillCurrent(Owner), "an observer without a text of its own reads the newest")
	}
}
Test("LLM bridge observer: a prediction's observer belongs to one text", _LBP_CurrentText)

_LBP_CurrentTarget() {
	_LBF_Run(_Body)
	_Body(State) {
		Check(Expected, Label, Source, Focus) {
			State.Focus := Focus
			Target := _LBF_Source()
			for Key in ["hwnd", "control"] {
				if Source.Has(Key)
					Target[Key] := Source[Key]
				else
					Target.Delete(Key)
			}
			AssertEqual(Expected, _LLM_Bridge_PrefixObserverStillCurrent(_LBP_Owner(State, true, {Source: Target})) ? true : false, Label)
		}
		Check(true, "the smallest handles", Map("hwnd", 1, "control", 1), Map("hwnd", 1, "control", 1))
		Check(false, "another window", Map("hwnd", 101, "control", 102), Map("hwnd", 100, "control", 102))
		Check(false, "another control", Map("hwnd", 101, "control", 102), Map("hwnd", 101, "control", 103))
		Check(false, "no window", Map("hwnd", 0, "control", 102), Map("hwnd", 0, "control", 102))
		Check(false, "no control", Map("hwnd", 101, "control", 0), Map("hwnd", 101, "control", 0))
		Check(false, "an unknown window", Map("control", 102), Map("hwnd", 101, "control", 102))
		Check(false, "an unknown control", Map("hwnd", 101), Map("hwnd", 101, "control", 102))
		Check(false, "a focus without a window", Map("hwnd", 1, "control", 102), Map("control", 102))
		Check(false, "a focus without a control", Map("hwnd", 101, "control", 1), Map("hwnd", 101))
	}
}
Test("LLM bridge observer: it belongs to one known window and control", _LBP_CurrentTarget)





; =====================================
; =====================================
; ======= 3/ The observer's run =======
; =====================================
; =====================================

; Runs Body(State) with what the observer calls replaced.
_LBP_Running(Body) {
	_LBF_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "_LLM_Bridge_NotifyChar", "_LLM_Bridge_ReadTypingPrivacy", "_LLM_Bridge_RejectPrivateTyping",
			"_LLM_Bridge_AgentFeedIsWanted", "HotPath_Now", "HotPath_LogIfSlow")
		State.Answers["HotPath_Now"] := 1234, State.Answers["_LLM_Bridge_AgentFeedIsWanted"] := true
		State.Answers["_LLM_Bridge_ReadTypingPrivacy"] := (*) => _LBF_Receipt()
		Body.Call(State)
	}
}

_LBP_RunPrediction() {
	_LBP_Running(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Bridge_PrefixObserver
		_LLM_Bridge_Buffer := "expanded"
		Owner := _LBP_Owner(State)
		Answer := {Value: -1}
		_LBF_AssertInterruptible(() => Answer.Value := _LLM_Bridge_RunPrefixObserver(Owner), "the timer's thread is given back")
		AssertEqual(1, Answer.Value)
		AssertEqual("HotPath_Now,LLM_Engine_CancelInflight,LLM_Agent_WatchesTyping,_LLM_Bridge_ReadTypingPrivacy,_LLM_Bridge_NotifyChar,HotPath_LogIfSlow",
			_LBF_Order(State), "the older request ends, privacy is read, then the engine hears of it")
		Args := _LBF_Args(State, "_LLM_Bridge_NotifyChar")
		AssertEqual("a", Args[1]), AssertEqual("expanded", Args[2], "the text as it is now, not as typed")
		AssertTrue(Args[4] == Owner.Source), AssertEqual(0, Args[5]["source_secure"])
		AssertEqual(0, _LBF_Args(State, "_LLM_Bridge_ReadTypingPrivacy")[2], "no agent, no reading for it")
		AssertEqual(0, _LLM_Bridge_PrefixObserver, "a finished observer is no longer pending"), AssertEqual(0, Owner.Timer)
		Timing := _LBF_Args(State, "HotPath_LogIfSlow")
		AssertEqual("LLM.PrefixObservers", Timing[1]), AssertEqual(1234, Timing[2])
		_LLM_Bridge_PrefixObserver := Owner
		AssertTrue(Args[3].Call() && _LBF_Args(State, "LLM_Engine_CancelInflight")[1].Call(), "its guard is the observer itself")
		_LLM_Bridge_ContentGeneration := 6
		AssertFalse(Args[3].Call(), "with the text it reported")
		State.Answers["LLM_Agent_WatchesTyping"] := true, State.Calls := []
		_LLM_Bridge_RunPrefixObserver(_LBP_Owner(State))
		AssertEqual(1, _LBF_Args(State, "_LLM_Bridge_ReadTypingPrivacy")[2], "a watching agent has its own filter read")
	}
}
Test("LLM bridge observer: it ends the older request, reads privacy, then reports", _LBP_RunPrediction)

_LBP_RunRetired() {
	_LBP_Running(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Bridge_PrefixObserver
		Run(Label, Changes := unset) {
			State.Calls := []
			Owner := _LBP_Owner(State, true, Changes?)
			AssertEqual(0, _LLM_Bridge_RunPrefixObserver(Owner), Label)
			AssertEqual(0, _LBF_Count(State, "_LLM_Bridge_NotifyChar"), Label . ": nothing is reported")
			AssertEqual(0, Owner.Timer, Label . ": its timer is spent"), AssertEqual(1, _LBF_Count(State, "HotPath_LogIfSlow"), Label)
			return _LBF_Order(State, "LLM_Engine_CancelInflight", "_LLM_Bridge_ReadTypingPrivacy")
		}
		_LLM_Bridge_Buffer := "ab"
		AssertEqual("", Run("a newer key", {PhysicalGeneration: 10}))
		_LLM_Bridge_Buffer := "ab" . Chr(0xD83D)
		AssertEqual("", Run("half a character")), _LLM_Bridge_Buffer := "ab"
		State.Answers["LLM_Engine_CancelInflight"] := (*) => _LLM_Bridge_ContentGeneration += 1
		AssertEqual("LLM_Engine_CancelInflight", Run("text typed while the request ended"))
		State.Answers["LLM_Engine_CancelInflight"] := ""
		State.Answers["_LLM_Bridge_ReadTypingPrivacy"] := (*) => (_LLM_Bridge_ContentGeneration += 1, _LBF_Receipt())
		AssertEqual("LLM_Engine_CancelInflight,_LLM_Bridge_ReadTypingPrivacy", Run("text typed while privacy was read"))
		State.Answers["_LLM_Bridge_ReadTypingPrivacy"] := (*) => _LBF_Throw("probe down")
		Run("a failed probe")
		AssertEqual("Deferred prefix observer failed: probe down.", _LBF_Line(State, "LoggerError"))
		AssertEqual(0, _LLM_Bridge_PrefixObserver)
		State.Answers["_LLM_Bridge_ReadTypingPrivacy"] := (*) => _LBF_Receipt()
		Older := _LBP_Owner(State), Newer := _LBP_Owner(State)
		AssertEqual(0, _LLM_Bridge_RunPrefixObserver(Older))
		AssertTrue(_LLM_Bridge_PrefixObserver == Newer && IsObject(Newer.Timer), "an older observer leaves its successor pending")
	}
}
Test("LLM bridge observer: a retired observer reports nothing and never its successor", _LBP_RunRetired)

_LBP_RunPrivate() {
	_LBP_Running(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Engine
		_LLM_Bridge_Buffer := "ab"
		for Filter in [true, "missing", false] {
			State.Calls := []
			if Filter == "missing"
				_LLM_Engine.Delete("disable_password_fields")
			else
				_LLM_Engine["disable_password_fields"] := Filter
			Owner := _LBP_Owner(State, true, {CapturedSecure: true})
			AssertEqual(Filter ? 0 : 1, _LLM_Bridge_RunPrefixObserver(Owner), "filter " . Filter)
			AssertEqual(Filter ? 0 : 1, _LBF_Count(State, "_LLM_Bridge_NotifyChar"))
			AssertEqual(Filter ? 1 : 0, _LBF_Count(State, "_LLM_Bridge_RejectPrivateTyping"))
			if !Filter {
				AssertEqual(1, _LBF_Args(State, "_LLM_Bridge_NotifyChar")[5]["source_secure"], "typed in private stays private")
				continue
			}
			Args := _LBF_Args(State, "_LLM_Bridge_RejectPrivateTyping")
			AssertEqual(1, Args[1]), AssertTrue(Args[2] == Owner.Source), AssertEqual(5, Args[3])
		}
	}
}
Test("LLM bridge observer: a character typed in private stays private", _LBP_RunPrivate)

_LBP_RunAgent() {
	_LBP_Running(_Body)
	_Body(State) {
		global _LLM_Bridge_Active, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentContentGeneration, _LLM_Bridge_PrefixObserver, _LLM_Menu
		_LLM_Bridge_Active := false, _LLM_Bridge_AgentBuffer := "sentence"
		Run(Changes := unset) {
			State.Calls := [], State.Owner := _LBP_Owner(State, false, Changes?)
			return _LLM_Bridge_RunPrefixObserver(State.Owner)
		}
		AssertEqual(1, Run())
		AssertEqual("HotPath_Now,_LLM_Bridge_AgentFeedIsWanted,_LLM_Bridge_ReadTypingPrivacy,LLM_Agent_OnTyping,HotPath_LogIfSlow", _LBF_Order(State), "no prediction runs")
		AssertEqual(1, _LBF_Args(State, "_LLM_Bridge_ReadTypingPrivacy")[2], "the agent's filter is read")
		Args := _LBF_Args(State, "LLM_Agent_OnTyping")
		AssertEqual("sentence", Args[1]), AssertTrue(Args[2].Call(), "its guard"), AssertTrue(Args[3].Call(), "and its probe hold")
		State.Focus["control"] := 103
		AssertTrue(Args[2].Call(), "the guard reads no focus"), AssertFalse(Args[3].Call(), "the probe does"), State.Focus["control"] := 102
		_LLM_Bridge_AgentContentGeneration := 8
		AssertFalse(Args[2].Call() || Args[3].Call(), "newer text retires both"), _LLM_Bridge_AgentContentGeneration := 7
		_LLM_Menu := Map("agent_disabled_apps", ["fixture"])
		AssertFalse(Args[2].Call(), "an exclusion added meanwhile applies"), _LLM_Menu := Map()
		State.Answers["_LLM_Bridge_ReadTypingPrivacy"] := (*) => _LBF_Receipt("agent_apps", ["fixture"])
		for Changes in [{CapturedSecure: false}, {CapturedSecure: true}] {
			AssertEqual(0, Run(Changes)), AssertEqual(0, _LBF_Count(State, "LLM_Agent_OnTyping"), "a private source is not read")
			Args := _LBF_Args(State, "_LLM_Bridge_RejectPrivateTyping")
			AssertEqual(0, Args[1]), AssertTrue(Args[2] == State.Owner.Source), AssertEqual(7, Args[3])
			State.Answers["_LLM_Bridge_ReadTypingPrivacy"] := (*) => _LBF_Receipt()
		}
		State.Answers["_LLM_Bridge_ReadTypingPrivacy"] := (*) => (_LLM_Bridge_PrefixObserver := 0, _LBF_Receipt())
		AssertEqual(0, Run()), AssertEqual(0, _LBF_Count(State, "LLM_Agent_OnTyping") + _LBF_Count(State, "_LLM_Bridge_RejectPrivateTyping"))
		State.Answers["_LLM_Bridge_AgentFeedIsWanted"] := false
		AssertEqual(1, Run()), AssertEqual(0, _LBF_Count(State, "_LLM_Bridge_ReadTypingPrivacy"), "an agent that stopped watching reads nothing")
		_LLM_Bridge_AgentBuffer := Chr(0xD83D), State.Answers["_LLM_Bridge_AgentFeedIsWanted"] := true
		AssertEqual(0, Run()), AssertEqual(0, _LBF_Count(State, "_LLM_Bridge_ReadTypingPrivacy"), "nor half a character")
	}
}
Test("LLM bridge observer: the agent alone is fed while predictions are off", _LBP_RunAgent)





; ===============================
; ===============================
; ======= 4/ Editing keys =======
; ===============================
; ===============================

_LBP_CharacterRouting() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Active
		_LBF_Stub(State, "LLM_Bridge_OnChar", "_LLM_Bridge_ObserveAgentTyping")
		LLM_Bridge_FeedCharIfActive("a")
		AssertEqual("LLM_Bridge_OnChar", _LBF_Order(State)), AssertEqual("a", _LBF_Args(State, "LLM_Bridge_OnChar")[1])
		_LLM_Bridge_Active := false
		LLM_Bridge_FeedCharIfActive("b")
		Args := _LBF_Args(State, "_LLM_Bridge_ObserveAgentTyping")
		AssertEqual(0, Args[1]), AssertEqual("b", Args[2], "a stopped bridge feeds the agent")
		Suspend(true)
		AssertEqual(0, LLM_Bridge_FeedCharIfActive("c"))
		Suspend(false)
		AssertEqual(2, State.Calls.Length, "a paused driver feeds nobody")
	}
}
Test("LLM bridge keys: a character goes to the predictions or to the agent", _LBP_CharacterRouting)

_LBP_KeysWhileActive() {
	_LBF_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "LLM_Bridge_OnBackspace", "LLM_Bridge_OnFlush", "LLM_Bridge_ResetPredictions", "LLM_Tooltip_TryAcceptTab",
			"_LLM_Bridge_ObserveAgentTyping", "LLM_Bridge_MirrorAgentEdit")
		State.Answers["LLM_Tooltip_TryAcceptTab"] := false
		for Row in [[0x08, "LLM_Bridge_OnBackspace"], [0x09, "LLM_Tooltip_TryAcceptTab,LLM_Bridge_OnFlush"], [0x0D, "LLM_Bridge_OnFlush"],
			[0x1B, "LLM_Bridge_OnFlush"], [0x25, "LLM_Bridge_ResetPredictions"], [0x2E, "LLM_Bridge_ResetPredictions"], [0x20, ""], [0x41, ""]] {
			State.Calls := []
			LLM_Bridge_FeedKeyDownIfActive(Row[1])
			AssertEqual(Row[2], _LBF_Order(State), Format("key 0x{:02X}", Row[1]))
		}
		State.Calls := []
		LLM_Bridge_FeedKeyDownIfActive(0x09)
		AssertEqual(0, _LBF_Args(State, "LLM_Tooltip_TryAcceptTab")[1], "an unproved Tab is not the physical one")
		State.Calls := [], State.Answers["LLM_Tooltip_TryAcceptTab"] := true
		LLM_Bridge_FeedKeyDownIfActive(0x09, true)
		AssertEqual(1, _LBF_Args(State, "LLM_Tooltip_TryAcceptTab")[1]), AssertEqual(0, _LBF_Args(State, "LLM_Tooltip_TryAcceptTab")[2].Length)
		AssertEqual("LLM_Tooltip_TryAcceptTab,LLM_Engine_CancelTimer", _LBF_Order(State), "an accepted Tab ends the pending request and keeps the text")
	}
}
Test("LLM bridge keys: each editing key has one effect on the context", _LBP_KeysWhileActive)

_LBP_KeysWhileInactive() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Active, _LLM_Bridge_AgentBuffer
		_LBF_Stub(State, "LLM_Bridge_OnBackspace", "LLM_Bridge_OnFlush", "LLM_Bridge_ResetPredictions", "LLM_Tooltip_TryAcceptTab",
			"_LLM_Bridge_ObserveAgentTyping", "LLM_Bridge_MirrorAgentEdit")
		_LLM_Bridge_Active := false
		for Row in [["ab", 1], ["", 0], ["a" . Chr(0x1F600), 2]] {
			_LLM_Bridge_AgentBuffer := Row[1], State.Calls := []
			LLM_Bridge_FeedKeyDownIfActive(0x08)
			AssertEqual("_LLM_Bridge_ObserveAgentTyping", _LBF_Order(State))
			AssertEqual(Row[2], _LBF_Args(State, "_LLM_Bridge_ObserveAgentTyping")[1], "Backspace takes one whole character")
			AssertEqual("", _LBF_Args(State, "_LLM_Bridge_ObserveAgentTyping")[2])
		}
		for Vk in [0x09, 0x0D, 0x1B, 0x25] {
			State.Calls := []
			LLM_Bridge_FeedKeyDownIfActive(Vk, true)
			AssertEqual("LLM_Bridge_MirrorAgentEdit", _LBF_Order(State), Format("key 0x{:02X}", Vk))
			Args := _LBF_Args(State, "LLM_Bridge_MirrorAgentEdit")
			AssertEqual(0, Args[1]), AssertEqual("", Args[2]), AssertEqual(1, Args[3], "the agent's context starts again")
		}
		State.Calls := []
		LLM_Bridge_FeedKeyDownIfActive(0x20), LLM_Bridge_FeedKeyDownIfActive(0x41)
		AssertEqual("", _LBF_Order(State), "a key that types is a character, not an edit")
	}
}
Test("LLM bridge keys: while predictions are off the keys edit the agent's context", _LBP_KeysWhileInactive)
