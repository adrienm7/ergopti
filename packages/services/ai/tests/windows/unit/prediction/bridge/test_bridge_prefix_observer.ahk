; tests/unit/ai/prediction/bridge/test_bridge_prefix_observer.ahk

; ==============================================================================
; MODULE: LLM Bridge Deferred Observer
; DESCRIPTION:
; Everything a character makes the bridge read from a file, a field or an engine
; runs later, from one timer, if that character is still the newest. These cases
; check what makes a pending observer stale and what a current one does.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ The pending observer =======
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
; ======= 2/ The observer's run =======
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
