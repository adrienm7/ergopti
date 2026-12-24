; tests/unit/ai/actions/test_agent_automatic_admission.ahk

; ==============================================================================
; MODULE: AI Agent Automatic Mode Admission (Windows)
; DESCRIPTION:
; What a keystroke does to the automatic mode, what stops a typing pause from
; being triaged, which triage wakes System 2, which tooltips it may replace,
; what a pause or the AI switch withdraws, and the context a prompt is given.
; Time, requests, tooltips and the scheduler are the fakes of test_agent.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared helpers =======
; =================================
; =================================

; Twelve characters, the shortest sentence worth a triage.
global LAAA_SENTENCE := "Réunion 14h?"

; Runs Body(Fx, Lines, Sent) in the automatic mode, with no tooltip on screen.
_LAAA_Run(Body) {
	_LAG_Run(_LAG_Menu("auto", "cerebras", "cerebras"), _LTN_Screen(""), _Ready)
	_Ready(Fx, Lines, Sent) {
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		TooltipHide("AgentTest", true)
		Body.Call(Fx, Lines, Sent)
	}
}

; Lets a typing pause elapse on Buffer now, for the current flow.
_LAAA_Pause(Buffer, Rest*) {
	global _LLM_Agent_Generation
	return _LLM_Agent_OnPause(_LLM_Agent_Generation, Buffer, Rest*)
}

; Asserts that a pause is refused, sends nothing and leaves the sentence new.
_LAAA_Refused(Fx, Message, Buffer := "", Rest*) {
	global _LLM_Agent_Auto, LAAA_SENTENCE
	Before := Fx.Remote.Length
	_LAFC_Is(false, _LAAA_Pause(Buffer == "" ? LAAA_SENTENCE : Buffer, Rest*), Message)
	AssertEqual(Before, Fx.Remote.Length, Message . ": nothing is sent")
	AssertEqual(0, _LLM_Agent_Auto["order"].Length, Message . ": the sentence can still be triaged")
}





; =================================
; =================================
; ======= 2/ On a keystroke =======
; =================================
; =================================

_LAAA_Watches() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		_LAFC_Is(true, LLM_Agent_WatchesTyping(), "in the automatic mode")
		_LAFC_Is(false, _LAFC_Paused(LLM_Agent_WatchesTyping), "not during a pause")
		_LLM_Menu["enabled"] := false
		_LAFC_Is(false, LLM_Agent_WatchesTyping(), "not with the AI off")
		_LLM_Menu["enabled"] := true
		_LLM_Menu["agent_mode"] := "action"
		_LAFC_Is(false, LLM_Agent_WatchesTyping(), "not on action")
	}
}
Test("LLM agent typing: only the live automatic mode watches", _LAAA_Watches)

_LAAA_KeystrokeArms() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Generation, _LLM_Agent_Auto, _LLM_Menu
		Before := _LLM_Agent_Generation
		_LAFC_Is(true, LLM_Agent_OnTyping("Bonjour"), "a keystroke")
		AssertEqual(Before + 1, _LLM_Agent_Generation, "begins the next flow")
		AssertEqual(1, Fx.Scheduled.Length, "and arms one pause")
		AssertEqual(-900, Fx.Scheduled[1]["period"], "of nine tenths of a second")
		First := _LLM_Agent_Auto["timer"]
		AssertEqual(ObjPtr(First), ObjPtr(Fx.Scheduled[1]["fn"]), "which it owns")
		_LLM_Agent_Auto["offer"] := Map("app", "Word", "intent", "mail", "generation", 1)
		LLM_Agent_OnTyping("Bonjour ")
		AssertEqual(ObjPtr(First), ObjPtr(Fx.Scheduled[3]["fn"]), "the next keystroke")
		AssertEqual(0, Fx.Scheduled[3]["period"], "cancels it")
		AssertEqual(-900, Fx.Scheduled[4]["period"], "for a new one")
		AssertEqual(0.75, LLM_Agent_Threshold("Word", "mail"), "and dismisses the suggestion on screen")
		_LLM_Menu["agent_mode"] := "action"
		Before := _LLM_Agent_Generation, Count := Fx.Scheduled.Length
		_LAFC_Is(false, LLM_Agent_OnTyping("Bonjour P"), "on action")
		AssertEqual(Before + 1, _LLM_Agent_Generation, "a keystroke still retires the flow in flight")
		AssertEqual(Count + 1, Fx.Scheduled.Length, "cancels what was armed")
		AssertEqual(0, Fx.Scheduled[Count + 1]["period"], "and arms nothing")
		AssertEqual(0, _LLM_Agent_Auto["timer"], "nothing is owned any more")
	}
}
Test("LLM agent typing: a keystroke retires the flow and arms one pause", _LAAA_KeystrokeArms)

_LAAA_KeystrokeAiOff() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Generation, _LLM_Agent_Auto, _LLM_Menu
		LLM_Agent_OnTyping("Bonjour")
		_LLM_Menu["enabled"] := false
		Before := _LLM_Agent_Generation
		_LAFC_Is(false, LLM_Agent_OnTyping("Bonjour "), "with the AI off")
		AssertEqual(Before + 1, _LLM_Agent_Generation, "a keystroke withdraws the flow in flight")
		AssertEqual(2, Fx.Scheduled.Length, "touches the scheduler once")
		AssertEqual(0, Fx.Scheduled[2]["period"], "to cancel the pause")
		AssertEqual(0, _LLM_Agent_Auto["timer"], "which is gone")
	}
}
Test("LLM agent typing: with the AI off a keystroke only withdraws", _LAAA_KeystrokeAiOff)

_LAAA_KeystrokeGuard() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Generation, _LLM_Agent_Auto
		Offer := Map("app", "Word", "intent", "mail", "generation", 1)
		_LLM_Agent_Auto["offer"] := Offer
		Before := _LLM_Agent_Generation
		_LAFC_Is(false, LLM_Agent_OnTyping("Bonjour", (*) => false), "a keystroke already withdrawn")
		AssertEqual(ObjPtr(Offer), ObjPtr(_LLM_Agent_Auto["offer"]), "dismisses nothing")
		Asked := 0
		_LAFC_Is(false, LLM_Agent_OnTyping("Bonjour", (*) => (Asked += 1) == 1), "one withdrawn meanwhile")
		AssertEqual(2, Asked, "is asked again before the pause is armed")
		AssertEqual(Before, _LLM_Agent_Generation, "and neither begins a flow")
		AssertEqual(0, _LLM_Agent_Auto["timer"], "nor arms one")
	}
}
Test("LLM agent typing: a withdrawn keystroke changes nothing", _LAAA_KeystrokeGuard)

_LAAA_KeystrokeIsWhole() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_ScheduleFn
		Seen := []
		_LLM_Agent_ScheduleFn := (*) => Seen.Push(A_IsCritical != 0)
		Previous := Critical("Off")
		try {
			LLM_Agent_OnTyping("Bonjour")
			AssertEqual(0, A_IsCritical, "a keystroke gives the thread back")
			LLM_Agent_InvalidateTyping()
			AssertEqual(0, A_IsCritical, "so does a withdrawal")
		} finally {
			Critical(Previous)
		}
		AssertEqual("", _LVS_DeepEqual([1, 1], Seen), "no other thread sees a pause half armed or half cancelled")
	}
}
Test("LLM agent typing: arming and cancelling a pause cannot be interrupted", _LAAA_KeystrokeIsWhole)

_LAAA_KeystrokePasses() {
	; Whether a guard and a probe are given, then whether the pause triages
	for Row in [["", "", true], [true, "", true], ["", true, true], [true, true, true], ["", false, false],
		[true, false, false]]
		_LAAA_Run(_Body.Bind(Row))
	_Body(Row, Fx, Lines, Sent) {
		Asked := []
		Guard := (*) => (Asked.Push("guard"), true)
		Probe := (*) => (Asked.Push("probe"), Row[2])
		LLM_Agent_OnTyping(LAAA_SENTENCE, Row[1] == "" ? unset : Guard, Row[2] == "" ? unset : Probe)
		Asked := []
		_LAFC_Is(Row[3], Fx.Scheduled[1]["fn"].Call(), "the armed pause")
		AssertEqual(Row[3] ? 1 : 0, Fx.Remote.Length, "triages only when its origin is confirmed")
		Told := Map()
		for Who in Asked
			Told[Who] := true
		AssertEqual(Row[1] != "", Told.Has("guard"), "the given guard is asked again")
		AssertEqual(Row[2] != "", Told.Has("probe"), "and the given probe")
	}
}
Test("LLM agent typing: the pause keeps the guard and the probe of its keystroke", _LAAA_KeystrokePasses)





; ===============================
; ===============================
; ======= 3/ On the pause =======
; ===============================
; ===============================

_LAAA_PauseCustody() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Generation, _LLM_Agent_Auto, _LLM_Menu
		Timer := (*) => 0
		_LLM_Agent_Auto["timer"] := Timer
		_LAFC_Is(false, _LLM_Agent_OnPause(_LLM_Agent_Generation - 1, LAAA_SENTENCE), "an older pause")
		AssertEqual(ObjPtr(Timer), ObjPtr(_LLM_Agent_Auto["timer"]), "leaves the newer one armed")
		_LAAA_Refused(Fx, "a withdrawn keystroke", , (*) => false)
		AssertEqual(0, _LLM_Agent_Auto["timer"], "an elapsed pause is no longer armed")
		_LAFC_Paused(() => _LAAA_Refused(Fx, "during a pause"))
		_LLM_Menu["enabled"] := false
		_LAAA_Refused(Fx, "with the AI off")
		_LLM_Menu["enabled"] := true
		_LLM_Menu["agent_mode"] := "action"
		_LAAA_Refused(Fx, "on action")
		_LLM_Menu["agent_mode"] := "auto"
		_LAAA_Refused(Fx, "from another origin", , (*) => true, (*) => false)
		_LAAA_Refused(Fx, "with a newer flow during that check", , (*) => true, _LAFC_Supersede)
		Previous := Critical("Off")
		try {
			_LAAA_Refused(Fx, "refused with the thread free", , (*) => false)
			AssertEqual(0, A_IsCritical, "the thread stays free")
		} finally {
			Critical(Previous)
		}
		_LAFC_Is(true, _LAAA_Pause(LAAA_SENTENCE), "none of these spent the sentence")
	}
}
Test("LLM agent typing: a pause that is no longer the user's is not triaged", _LAAA_PauseCustody)

_LAAA_PauseGates() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, _LLM_Engine, _LLM_Live, _Stub_LlmTooltipVisible, _TooltipActiveSurface
		Live := _LLM_Live["active"]
		_LLM_Live["active"] := true
		try _LAAA_Refused(Fx, "in live mode")
		finally _LLM_Live["active"] := Live
		_Stub_LlmTooltipVisible := true
		_LAAA_Refused(Fx, "under another AI tooltip")
		_Stub_LlmTooltipVisible := false
		_TooltipActiveSurface := {}
		try _LAAA_Refused(Fx, "under a hotstring tooltip")
		finally _TooltipActiveSurface := 0
		for Key in ["agent_system1", "agent_system2"] {
			_LLM_Menu[Key] := ""
			_LAAA_Refused(Fx, "without " . Key)
			_LLM_Menu[Key] := "cerebras"
		}
		Fx.Secure := true
		_LAAA_Refused(Fx, "in a secure field")
		Fx.Secure := false
		_LLM_Menu["agent_disabled_apps"] := ["mail"]
		_LAAA_Refused(Fx, "in an application the agent leaves alone")
		_LLM_Menu["agent_disabled_apps"] := []
		; An unreadable exclusion list excludes every application
		_LLM_Engine["disabled_apps"] := [""]
		_LAAA_Refused(Fx, "in an application the AI leaves alone")
		_LLM_Engine["disabled_apps"] := []
		_LAFC_Is(true, _LAAA_Pause(LAAA_SENTENCE), "and nothing else holds it")
	}
}
Test("LLM agent typing: each gate holds a pause back by itself", _LAAA_PauseGates)

_LAAA_Sentences() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Auto
		_LAAA_Refused(Fx, "eleven characters", "Réunion 14h")
		_LAAA_Refused(Fx, "eleven characters and spaces", "Réunion 14h   ")
		_LAAA_Refused(Fx, "eleven characters on twelve units", "Réunion 14" . Chr(0x1F642))
		_LAFC_Is(true, _LAAA_Pause("Merci. " . LAAA_SENTENCE . " `t`r`n"), "twelve characters")
		AssertEqual(LAAA_SENTENCE, _LAG_Request(Fx.Remote[1])["user"], "the sentence alone is asked about")
		AssertEqual(24, _LAG_Request(Fx.Remote[1])["max_tokens"], "for a two-line answer")
		AssertEqual("", _LVS_DeepEqual([LAAA_SENTENCE], _LLM_Agent_Auto["order"]), "and remembered")
		_LAFC_Is(false, _LAAA_Pause(LAAA_SENTENCE), "it is asked about once")
		AssertEqual(1, Fx.Remote.Length)
	}
}
Test("LLM agent typing: a sentence of twelve characters is triaged once, trimmed", _LAAA_Sentences)

_LAAA_TriagedMemory() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Auto
		loop 64
			_LLM_Agent_RememberTriaged("phrase " . A_Index)
		AssertEqual(64, _LLM_Agent_Auto["triaged"].Count, "64 sentences are remembered")
		_LLM_Agent_RememberTriaged("phrase 65")
		AssertEqual(64, _LLM_Agent_Auto["triaged"].Count, "never one more")
		AssertEqual(64, _LLM_Agent_Auto["order"].Length, "in either list")
		AssertFalse(_LLM_Agent_Auto["triaged"].Has("phrase 1"), "the oldest is forgotten")
		AssertTrue(_LLM_Agent_Auto["triaged"].Has("phrase 2") && _LLM_Agent_Auto["triaged"].Has("phrase 65"),
			"the others stay")
	}
}
Test("LLM agent typing: the last 64 sentences are remembered", _LAAA_TriagedMemory)

_LAAA_System1Lost() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		_AAG_WithFn(_LLM_Vision_ResolveTarget, (*) => "",
			() => _LAFC_Is(false, _LAAA_Pause(LAAA_SENTENCE), "a System 1 that went away"))
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "System 1 'cerebras' has no API entry with a key"), "is logged")
		AssertEqual("", _LPP_PendingNotice(), "without a notice: the user asked nothing")
	}
}
Test("LLM agent typing: a lost System 1 is only logged", _LAAA_System1Lost)

_LAAA_ExcludedApps() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		for Row in [[["slack.exe"], "Slack", true], [["slack.exe"], "Word", false], [["a", "word"], "Word", true],
			[[], "", false], ["slack", "Slack", false], [[], "Slack", false]] {
			_LLM_Menu["agent_disabled_apps"] := Row[1]
			_LAFC_Is(Row[3], _LLM_Agent_AppIsExcluded(Row[2]), "row " . A_Index)
		}
	}
}
Test("LLM agent typing: only listed applications are excluded", _LAAA_ExcludedApps)





; ================================
; ================================
; ======= 4/ On the triage =======
; ================================
; ================================

; A flow that waits for its triage.
_LAAA_Triaged() {
	Flow := _LAFC_Flow(true, "typing")
	Flow["context"] := _LAFC_Context()
	Flow["sentence"] := LAAA_SENTENCE
	return Flow
}

_LAAA_Wakes() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		At := (Intent, Probability) => Map("intent", Intent, "probability", Probability)
		Late := _LAAA_Triaged()
		_LAFC_Supersede()
		_LLM_Agent_OnTriage(Late, At("mail", 0.9))
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "triage ignored, the user kept typing"), "a late triage")
		_LAFC_Paused(() => _LLM_Agent_OnTriage(_LAAA_Triaged(), At("mail", 0.9)))
		_LLM_Menu["enabled"] := false
		_LLM_Agent_OnTriage(_LAAA_Triaged(), At("mail", 0.9))
		_LLM_Menu["enabled"] := true
		_LLM_Agent_OnTriage(_LAAA_Triaged(), "")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "the triage is unreadable"), "an unreadable one")
		_LLM_Agent_OnTriage(_LAAA_Triaged(), At("mail", 0.69))
		_LLM_Agent_OnTriage(_LAAA_Triaged(), At("none", 0.99))
		AssertEqual(2, _LPP_LinesWith(Lines, "INFO", "nothing suggested"), "one under its threshold, one of nothing")
		AssertEqual(0, Fx.Remote.Length, "none of them wakes System 2")
		Flow := _LAAA_Triaged()
		_LLM_Agent_OnTriage(Flow, At("mail", 0.7))
		AssertEqual(1, Fx.Remote.Length, "one at its threshold does")
		AssertEqual("mail", Flow["intent"], "for its intent")
		AssertEqual("SOURCE:`n" . LAAA_SENTENCE, _LAG_Request(Fx.Remote[1])["user"], "about the sentence")
		LLM_Agent_LearnOutcome("Word", "mail", false)
		_LLM_Agent_OnTriage(_LAAA_Triaged(), At("mail", 0.7))
		AssertEqual(1, Fx.Remote.Length, "a threshold learned in that application holds it back")
		_LLM_Agent_OnTriage(_LAAA_Triaged(), At("calendar", 0.7))
		AssertEqual(2, Fx.Remote.Length, "for that intent only")
	}
}
Test("LLM agent typing: a current triage at its threshold wakes System 2", _LAAA_Wakes)





; ==========================================
; ==========================================
; ======= 5/ Tooltips and withdrawal =======
; ==========================================
; ==========================================

_LAAA_AutomaticPredictions() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Engine, _Stub_LlmTooltipVisible, _Stub_LlmPresentedRecord
		At := (OfferId) => { Lifecycle: { OfferId: OfferId } }
		_LLM_Engine["explicit_request_id"] := 5
		_LLM_Engine["request_prompt_override"] := Map("request_id", 6, "live", true)
		for Row in [[0, false], ["", false], [{}, false], [{ Lifecycle: 5 }, false], [At("agent_4"), false],
			[At(0), false], [At(-1), false], [At(1.5), false], [At(5), false], [At(6), false], [At(7), true]]
			_LAFC_Is(Row[2], _LLM_Agent_IsAutoPrediction(Row[1]), "record " . A_Index)
		_LLM_Engine.Delete("explicit_request_id")
		_LAFC_Is(true, _LLM_Agent_IsAutoPrediction(At(1)), "the first request is one, when none was asked for")
		_Stub_LlmPresentedRecord := At("vision_3")
		_LAFC_Is(false, _LLM_Agent_SurfaceIsHeld(), "a tooltip no longer visible holds nothing")
		_Stub_LlmTooltipVisible := true
		_LAFC_Is(true, _LLM_Agent_SurfaceIsHeld(), "another AI tooltip holds the surface")
		_Stub_LlmPresentedRecord := At(7)
		_LAFC_Is(false, _LLM_Agent_SurfaceIsHeld(), "an automatic prediction does not")
	}
}
Test("LLM agent typing: only an automatic prediction's tooltip can be replaced", _LAAA_AutomaticPredictions)

_LAAA_RetiresPrediction() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Engine, _Stub_LlmPresentedRecord
		_LLM_Engine["explicit_request_id"] := 0
		Flow := _LAFC_Flow(true)
		for Row in [[7, false, 1], ["vision_3", true, 1]] {
			Record := { Lifecycle: { OfferId: Row[1] } }
			_Stub_LlmPresentedRecord := Record
			_LLM_Engine["timer_active"] := true
			Request := _LLM_Engine.Get("request_id", 0)
			_LLM_Agent_RetirePrediction(Flow)
			AssertFalse(_LLM_Engine["timer_active"], "the pending prediction is cancelled")
			AssertEqual(Request + 1, _LLM_Engine["request_id"], "the one in flight too")
			AssertEqual(Row[2], IsObject(_Stub_LlmPresentedRecord), "only its own tooltip goes")
			AssertEqual(Row[3], _LPP_LinesWith(Lines, "INFO", "replace the prediction tooltip"), "which is logged")
		}
	}
}
Test("LLM agent typing: the actions retire the prediction and its tooltip, no other", _LAAA_RetiresPrediction)

_LAAA_Withdrawals() {
	for Row in [["paused", "Ergopti+ was paused"], ["off", "the AI was switched off"]]
		_LAAA_Run(_Body.Bind(Row))
	_Body(Row, Fx, Lines, Sent) {
		global _LLM_Agent_Generation, _LLM_Agent_Auto
		LLM_Agent_OnTyping("Bonjour")
		_LLM_Agent_Auto["offer"] := Map("app", "Word", "intent", "mail", "generation", 1)
		Before := _LLM_Agent_Generation
		Resets := []
		_AAG_WithFn(LLM_Bridge_ResetAgentFeed, (Self, Why) => Resets.Push(Why), _Withdraw)
		AssertEqual(Before + 1, _LLM_Agent_Generation, "the flow in flight is retired")
		AssertEqual(0, Fx.Scheduled[2]["period"], "the pause is cancelled")
		AssertEqual(2, Fx.Scheduled.Length, "and nothing is learned from the suggestion")
		AssertEqual("", _LLM_Agent_Auto["offer"], "which is dropped")
		AssertEqual("", _LVS_DeepEqual([Row[2]], Resets), "the typing feed stops")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "flow in flight retired (" . Row[2] . ")"), "for a logged reason")
		_Withdraw() {
			if (Row[1] == "paused")
				_LAFC_Is(true, LLM_Agent_OnSuspend(), "the pause step succeeds")
			else
				LLM_Agent_OnAiSwitchedOff()
		}
	}
}
Test("LLM agent typing: a pause and the AI switch withdraw everything, unlearned", _LAAA_Withdrawals)

_LAAA_SwitchedOffTooltip() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _Stub_LlmPresentedRecord
		At := (OfferId) => { Lifecycle: { OfferId: OfferId } }
		for Row in [[0, 0], [{}, 0], [{ Lifecycle: 5 }, 0], [At(7), 0], [At("vision_3"), 0], [At("agent"), 0],
			[At("xagent_4"), 0], [At("agent_4"), 1]] {
			_Stub_LlmPresentedRecord := Row[1]
			Hidden := []
			_AAG_WithFn(LLM_Tooltip_HideExact, (Self, Record) => Hidden.Push(Record), LLM_Agent_OnAiSwitchedOff)
			AssertEqual(Row[2], Hidden.Length, "record " . A_Index)
			if Row[2]
				AssertEqual(ObjPtr(Row[1]), ObjPtr(Hidden[1]), "the agent's own")
		}
	}
}
Test("LLM agent typing: the AI switch hides the agent's tooltip and no other", _LAAA_SwitchedOffTooltip)





; ==============================
; ==============================
; ======= 6/ The context =======
; ==============================
; ==============================

_LAAA_Context() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_AgentConnector_ListFn, _LLM_AgentConnector_Tools
		_LLM_AgentConnector_Tools := ""
		_LLM_AgentConnector_ListFn := (Dir) => ["C:\t\Mode focus.cmd"]
		AssertEqual("", _LVS_DeepEqual(Map("app", "Mail", "window", "Re: devis", "now", "2026-09-29T14:05",
			"weekday", "Tuesday", "timezone", "Europe/Paris", "language", "fr", "tools", ["Mode focus"]),
			_LLM_Agent_Context(LLM_Agent_Config())), "the screen, the time, the language and the user's tools")
	}
}
Test("LLM agent context: everything the System 2 prompt names", _LAAA_Context)

_LAAA_SystemContext() {
	global LLM_AGENT_WEEKDAYS
	Days := ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
	AssertEqual("", _LVS_DeepEqual(Days, LLM_AGENT_WEEKDAYS), "English days, Sunday first")
	Probe := _LAAA_Clock(60)
	for Row in [[Map("appId", "Slack.EXE", "windowTitle", "Équipe"), "Slack", "Équipe"],
		[Map("appId", "notes.exe.bak", "windowTitle", ""), "notes.exe.bak", ""], [Map(), "", ""]] {
		Context := 0
		Before := A_Now
		_AAG_WithFn(WIGetFocused, _LAAA_Answer.Bind(Row[1]), _Read)
		After := A_Now
		AssertEqual(Row[2], Context["app"], "the application without its extension")
		AssertEqual(Row[3], Context["window"], "its window")
		Written := [_LAAA_Written(Before), _LAAA_Written(After)]
		AssertTrue(Context["now"] == Written[1] || Context["now"] == Written[2], "the local time to the minute")
		AssertTrue(Context["weekday"] == Days[A_WDay], "and its day")
		AssertEqual("UTC+01:00", Context["timezone"], "in its time zone")
	}
	_Read() {
		Context := _LLM_Agent_SystemContext(Probe, "HKCU\Software\ErgoptiNoSuchKey")
	}
}
; A window reader that answers what it is given to answer.
_LAAA_Answer(Answer, Self) {
	return Answer
}
; A YYYYMMDDHH24MISS stamp as the prompt writes a local time.
_LAAA_Written(Stamp) {
	return SubStr(Stamp, 1, 4) . "-" . SubStr(Stamp, 5, 2) . "-" . SubStr(Stamp, 7, 2) . "T" . SubStr(Stamp, 9, 2)
		. ":" . SubStr(Stamp, 11, 2)
}
; A clock that only knows its offset from UTC, "" when it cannot tell.
class _LAAA_Clock {
	__New(Minutes) {
		this.Minutes := Minutes
	}
	OffsetMinutesEast() {
		return this.Minutes
	}
}
Test("LLM agent context: the focused application, its window and the local time", _LAAA_SystemContext)

_LAAA_TimeZones() {
	Read := []
	; What the registry answers and holds, the offset, then the time zone written
	for Row in [[true, "Romance Standard Time", 0, "Romance Standard Time"], [true, "", 60, "UTC+01:00"],
		[true, 5, 60, "UTC+01:00"], [false, "Romance Standard Time", 60, "UTC+01:00"], [false, "", 0, "UTC+00:00"],
		[false, "", 1, "UTC+00:01"], [false, "", -1, "UTC-00:01"], [false, "", 59, "UTC+00:59"],
		[false, "", 330, "UTC+05:30"], [false, "", -210, "UTC-03:30"], [false, "", 840, "UTC+14:00"],
		[false, "", "", ""], [false, "", 60.0, ""]]
		AssertEqual(Row[4], _LAAA_ZoneOf(Row, Read), "zone " . A_Index)
	AssertEqual("HKLM\SYSTEM\CurrentControlSet\Control\TimeZoneInformation|TimeZoneKeyName", Read[1],
		"Windows' own zone is asked first")
}
; The time zone the agent writes when the registry and the clock answer Row.
_LAAA_ZoneOf(Row, Read) {
	Zone := 0
	_AAG_WithFn(Reg_TryRead, Registry, _Ask)
	return Zone
	Registry(Self, Key, Name, &Value) {
		Read.Push(Key . "|" . Name)
		Value := Row[2]
		return Row[1]
	}
	_Ask() {
		Zone := _LLM_Agent_TimeZone(_LAAA_Clock(Row[3]))
	}
}
Test("LLM agent context: the Windows time zone, else the offset from UTC", _LAAA_TimeZones)
