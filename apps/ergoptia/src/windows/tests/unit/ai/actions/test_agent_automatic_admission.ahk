; tests/unit/ai/actions/test_agent_automatic_admission.ahk

; ==============================================================================
; MODULE: AI Agent Automatic Mode Admission (Windows)
; DESCRIPTION:
; What a keystroke does to the automatic mode, and what stops a typing pause
; from being triaged. Time, requests, tooltips and the scheduler are the fakes
; of test_agent.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared helpers =======
; =================================
; =================================

; Twelve characters, the shortest sentence worth a triage.
global LAAA_SENTENCE := "Réunion 14h?"

; The automatic mode as the driver starts with it, read before any test runs.
global LAAA_FRESH := LLM_Menu_DeepClone(_LLM_Agent_Auto)

; Runs Body(Fx, Lines, Sent) in the automatic mode, with no tooltip on screen.
_LAAZ_Run(Body) {
	_LAG_Run(_LAG_Menu("auto", "cerebras", "cerebras"), _LTN_Screen(""), _Ready)
	_Ready(Fx, Lines, Sent) {
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		TooltipHide("AgentTest", true)
		Body.Call(Fx, Lines, Sent)
	}
}

; Lets a typing pause elapse on Buffer now, for the current flow.
_LAAZ_Pause(Buffer, Rest*) {
	global _LLM_Agent_Generation
	return _LLM_Agent_OnPause(_LLM_Agent_Generation, Buffer, Rest*)
}

; Asserts that a pause is refused, sends nothing and leaves the sentence new.
_LAAZ_Refused(Fx, Message, Buffer := "", Rest*) {
	global _LLM_Agent_Auto, LAAA_SENTENCE
	Before := Fx.Remote.Length
	_LAFC_Is(false, _LAAZ_Pause(Buffer == "" ? LAAA_SENTENCE : Buffer, Rest*), Message)
	AssertEqual(Before, Fx.Remote.Length, Message . ": nothing is sent")
	AssertEqual(0, _LLM_Agent_Auto["order"].Length, Message . ": the sentence can still be triaged")
}





; =================================
; =================================
; ======= 2/ On a keystroke =======
; =================================
; =================================

_LAAZ_Watches() {
	_LAAZ_Run(_Body)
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
Test("LLM agent typing: only the live automatic mode watches", _LAAZ_Watches)

_LAAZ_StartsIdle() {
	global LAAA_FRESH
	AssertEqual("", _LVS_DeepEqual(Map("timer", 0, "offer", "", "triaged", Map(), "order", []), LAAA_FRESH),
		"no pause, no suggestion and no sentence")
}
Test("LLM agent typing: the driver starts with nothing armed or remembered", _LAAZ_StartsIdle)

_LAAZ_KeystrokeArms() {
	_LAAZ_Run(_Body)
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
Test("LLM agent typing: a keystroke retires the flow and arms one pause", _LAAZ_KeystrokeArms)

_LAAZ_KeystrokeAiOff() {
	_LAAZ_Run(_Body)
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
Test("LLM agent typing: with the AI off a keystroke only withdraws", _LAAZ_KeystrokeAiOff)

_LAAZ_KeystrokeGuard() {
	_LAAZ_Run(_Body)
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
Test("LLM agent typing: a withdrawn keystroke changes nothing", _LAAZ_KeystrokeGuard)

_LAAZ_KeystrokeIsWhole() {
	_LAAZ_Run(_Body)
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
Test("LLM agent typing: arming and cancelling a pause cannot be interrupted", _LAAZ_KeystrokeIsWhole)

_LAAZ_KeystrokePasses() {
	; Whether a guard and a probe are given, then whether the pause triages
	for Row in [["", "", true], [true, "", true], ["", true, true], [true, true, true], ["", false, false],
		[true, false, false]]
		_LAAZ_Run(_Body.Bind(Row))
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
Test("LLM agent typing: the pause keeps the guard and the probe of its keystroke", _LAAZ_KeystrokePasses)





; ===============================
; ===============================
; ======= 3/ On the pause =======
; ===============================
; ===============================

_LAAZ_PauseCustody() {
	_LAAZ_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Generation, _LLM_Agent_Auto, _LLM_Menu
		Timer := (*) => 0
		_LLM_Agent_Auto["timer"] := Timer
		_LAFC_Is(false, _LLM_Agent_OnPause(_LLM_Agent_Generation - 1, LAAA_SENTENCE), "an older pause")
		AssertEqual(ObjPtr(Timer), ObjPtr(_LLM_Agent_Auto["timer"]), "leaves the newer one armed")
		_LAAZ_Refused(Fx, "a withdrawn keystroke", , (*) => false)
		AssertEqual(0, _LLM_Agent_Auto["timer"], "an elapsed pause is no longer armed")
		_LAFC_Paused(() => _LAAZ_Refused(Fx, "during a pause"))
		_LLM_Menu["enabled"] := false
		_LAAZ_Refused(Fx, "with the AI off")
		_LLM_Menu["enabled"] := true
		_LLM_Menu["agent_mode"] := "action"
		_LAAZ_Refused(Fx, "on action")
		_LLM_Menu["agent_mode"] := "auto"
		_LAAZ_Refused(Fx, "from another origin", , (*) => true, (*) => false)
		_LAAZ_Refused(Fx, "with a newer flow during that check", , (*) => true, _LAFC_Supersede)
		Previous := Critical("Off")
		try {
			_LAAZ_Refused(Fx, "refused with the thread free", , (*) => false)
			AssertEqual(0, A_IsCritical, "the thread stays free")
		} finally {
			Critical(Previous)
		}
		_LAFC_Is(true, _LAAZ_Pause(LAAA_SENTENCE), "none of these spent the sentence")
	}
}
Test("LLM agent typing: a pause that is no longer the user's is not triaged", _LAAZ_PauseCustody)

_LAAZ_PauseGates() {
	_LAAZ_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, _LLM_Engine, _LLM_Live, _Stub_LlmTooltipVisible, _TooltipActiveSurface
		Live := _LLM_Live["active"]
		_LLM_Live["active"] := true
		try _LAAZ_Refused(Fx, "in live mode")
		finally _LLM_Live["active"] := Live
		_Stub_LlmTooltipVisible := true
		_LAAZ_Refused(Fx, "under another AI tooltip")
		_Stub_LlmTooltipVisible := false
		_TooltipActiveSurface := {}
		try _LAAZ_Refused(Fx, "under a hotstring tooltip")
		finally _TooltipActiveSurface := 0
		for Key in ["agent_system1", "agent_system2"] {
			_LLM_Menu[Key] := ""
			_LAAZ_Refused(Fx, "without " . Key)
			_LLM_Menu[Key] := "cerebras"
		}
		Fx.Secure := true
		_LAAZ_Refused(Fx, "in a secure field")
		Fx.Secure := false
		_LLM_Menu["agent_disabled_apps"] := ["mail"]
		_LAAZ_Refused(Fx, "in an application the agent leaves alone")
		_LLM_Menu["agent_disabled_apps"] := []
		; An unreadable exclusion list excludes every application
		_LLM_Engine["disabled_apps"] := [""]
		_LAAZ_Refused(Fx, "in an application the AI leaves alone")
		_LLM_Engine["disabled_apps"] := []
		_LAFC_Is(true, _LAAZ_Pause(LAAA_SENTENCE), "and nothing else holds it")
	}
}
Test("LLM agent typing: each gate holds a pause back by itself", _LAAZ_PauseGates)

_LAAZ_Sentences() {
	_LAAZ_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Auto
		_LAAZ_Refused(Fx, "eleven characters", "Réunion 14h")
		_LAAZ_Refused(Fx, "eleven characters and spaces", "Réunion 14h   ")
		_LAAZ_Refused(Fx, "eleven characters on twelve units", "Réunion 14" . Chr(0x1F642))
		_LAFC_Is(true, _LAAZ_Pause("Merci. " . LAAA_SENTENCE . " `t`r`n"), "twelve characters")
		AssertEqual(LAAA_SENTENCE, _LAG_Request(Fx.Remote[1])["user"], "the sentence alone is asked about")
		AssertEqual(24, _LAG_Request(Fx.Remote[1])["max_tokens"], "for a two-line answer")
		AssertEqual("", _LVS_DeepEqual([LAAA_SENTENCE], _LLM_Agent_Auto["order"]), "and remembered")
		_LAFC_Is(false, _LAAZ_Pause(LAAA_SENTENCE), "it is asked about once")
		AssertEqual(1, Fx.Remote.Length)
	}
}
Test("LLM agent typing: a sentence of twelve characters is triaged once, trimmed", _LAAZ_Sentences)

_LAAZ_TriagedMemory() {
	_LAAZ_Run(_Body)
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
Test("LLM agent typing: the last 64 sentences are remembered", _LAAZ_TriagedMemory)

_LAAZ_System1Lost() {
	_LAAZ_Run(_Body)
	_Body(Fx, Lines, Sent) {
		_AAG_WithFn(_LLM_Vision_ResolveTarget, (*) => "",
			() => _LAFC_Is(false, _LAAZ_Pause(LAAA_SENTENCE), "a System 1 that went away"))
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "System 1 'cerebras' has no API entry with a key"), "is logged")
		AssertEqual("", _LPP_PendingNotice(), "without a notice: the user asked nothing")
	}
}
Test("LLM agent typing: a lost System 1 is only logged", _LAAZ_System1Lost)

_LAAZ_ExcludedApps() {
	_LAAZ_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		for Row in [[["slack.exe"], "Slack", true], [["slack.exe"], "Word", false], [["a", "word"], "Word", true],
			[[], "", false], ["slack", "Slack", false], [[], "Slack", false]] {
			_LLM_Menu["agent_disabled_apps"] := Row[1]
			_LAFC_Is(Row[3], _LLM_Agent_AppIsExcluded(Row[2]), "row " . A_Index)
		}
	}
}
Test("LLM agent typing: only listed applications are excluded", _LAAZ_ExcludedApps)
