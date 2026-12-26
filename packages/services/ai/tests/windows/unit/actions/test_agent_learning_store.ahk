; tests/unit/ai/actions/test_agent_learning_store.ahk

; ==============================================================================
; MODULE: AI Agent Learned Thresholds (Windows)
; DESCRIPTION:
; The per-application thresholds the automatic mode learns: what is read back
; from the local store and what is left out of it, what one outcome changes,
; how many applications are remembered, and when the store is written. The
; store and the scheduler are the fake ones of test_agent.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared helpers =======
; =================================
; =================================

; Runs Body(Fx, Lines, Sent) in the automatic mode, with an empty store.
_LALS_Run(Body) {
	_LAG_Run(_LAG_Menu("auto", "cerebras", "cerebras"), _LTN_Screen(""), Body)
}

; Reads the store again, as after a restart.
_LALS_Reload(Fx, Stored) {
	global _LLM_Agent_Learning, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	Fx.Stored := Stored
	_LLM_Agent_Learning := ""
	return _LLM_Agent_LearningState()
}

; One stored application, used at a rank, with one learned intent.
_LALS_Entry(Used, Milli := 600) {
	return Map("used", Used, "intents", Map("mail", Milli))
}





; ==================================
; ==================================
; ======= 2/ Reading it back =======
; ==================================
; ==================================

_LALS_KeepsWhatIsWellFormed() {
	_LALS_Run(_Body)
	_Body(Fx, Lines, Sent) {
		State := _LALS_Reload(Fx, Map(
			"App1.EXE", Map("used", 9, "intents", Map("mail", 500, "calendar", 950, "reminder", 499,
				"shortcut", 951, "weather", 700, "none", 600.5)),
			"app2", Map("used", 5, "intents", Map("mail", "600", "none", 700)),
			"bad1", 5,
			"bad2", Map("intents", Map("mail", 600)),
			"bad3", Map("used", "3", "intents", Map("mail", 600)),
			"bad4", Map("used", 99),
			"bad5", Map("used", 99, "intents", [600])))
		AssertEqual("", _LVS_DeepEqual(Map("clock", 9, "apps", Map(
			"app1.exe", Map("used", 9, "intents", Map("mail", 500, "calendar", 950)),
			"app2", Map("used", 5, "intents", Map("none", 700)))), State),
			"only thresholds of known intents within the learning bounds, by lower-case application")
		AssertTrue(_LPP_LinesWith(Lines, "ERROR", "a malformed learned entry was left out") > 0, "an entry is told")
		AssertTrue(_LPP_LinesWith(Lines, "ERROR", "a malformed learned threshold was left out") > 0,
			"a threshold too")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "learned thresholds of 2 application(s) loaded"),
			"and what was kept is counted")
		AssertEqual(0.5, LLM_Agent_Threshold("APP1.exe", "mail"), "the lowest threshold")
		AssertEqual(0.95, LLM_Agent_Threshold("app1.exe", "calendar"), "the highest one")
		AssertEqual(0.7, LLM_Agent_Threshold("app1.exe", "reminder"), "an intent never learned there")
		AssertEqual(0.7, LLM_Agent_Threshold("app3", "mail"), "an application never seen")
	}
}
Test("LLM agent learning: only well-formed thresholds are read back", _LALS_KeepsWhatIsWellFormed)

_LALS_UnreadableStore() {
	_LALS_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_StateReader, _LLM_Agent_Learning
		Fresh := Map("clock", 0, "apps", Map())
		Reads := []
		_LLM_Agent_StateReader := (Key, Default) => (Reads.Push(Key), Default)
		AssertEqual("", _LVS_DeepEqual(Fresh, _LALS_Reload(Fx, "")), "nothing was stored yet")
		LLM_Agent_Threshold("app", "mail")
		_LLM_Agent_LearningState()
		AssertEqual("", _LVS_DeepEqual(["llm_agent_thresholds"], Reads), "its own key, read once")
		AssertEqual(0, _LPP_LinesWith(Lines, "ERROR", "learned thresholds"), "which is no error")
		_LLM_Agent_StateReader := Refuse
		AssertEqual("", _LVS_DeepEqual(Fresh, _LALS_Reload(Fx, "")), "a store that fails starts afresh")
		AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", "could not be read: locked"), "with its reason")
		AssertEqual(0, _LPP_LinesWith(Lines, "ERROR", "are not a map"), "and no other")
		_LLM_Agent_StateReader := (Key, Default) => "{}"
		AssertEqual("", _LVS_DeepEqual(Fresh, _LALS_Reload(Fx, "")), "a text is no store")
		AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", "are not a map"), "and is told")
		Refuse(*) {
			throw Error("locked")
		}
	}
}
Test("LLM agent learning: an absent, failing or malformed store starts afresh", _LALS_UnreadableStore)





; ======================================
; ======================================
; ======= 3/ Learning an outcome =======
; ======================================
; ======================================

_LALS_OneOutcome() {
	_LALS_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Learning
		AssertEqual(0.65, LLM_Agent_LearnOutcome("Slack", "mail", true), "an acceptance")
		AssertEqual("", _LVS_DeepEqual(Map("clock", 1, "apps", Map(
			"slack", Map("used", 1, "intents", Map("mail", 650)))), _LLM_Agent_Learning), "the first use")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "(accepted)"), "is logged as one")
		AssertEqual(0.75, LLM_Agent_LearnOutcome("Word", "calendar", false), "a dismissal elsewhere")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "(dismissed)"), "is logged as one")
		LLM_Agent_LearnOutcome("SLACK", "none", false)
		AssertEqual("", _LVS_DeepEqual(Map("clock", 3, "apps", Map(
			"slack", Map("used", 3, "intents", Map("mail", 650, "none", 750)),
			"word", Map("used", 2, "intents", Map("calendar", 750)))), _LLM_Agent_Learning),
			"each outcome dates its application and leaves the others")
		AssertEqual(3, Fx.Scheduled.Length, "each one schedules the write")
		for Entry in Fx.Scheduled
			AssertEqual(-2000, Entry["period"], "once, two seconds later")
	}
}
Test("LLM agent learning: an outcome moves one intent of one application", _LALS_OneOutcome)

_LALS_Settle() {
	_LALS_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Auto
		AssertTrue(_LLM_Agent_SettleOffer(true) == false, "no suggestion is on screen")
		AssertEqual(0, Fx.Scheduled.Length, "nothing is learned")
		_LLM_Agent_Auto["offer"] := Map("app", "Word", "intent", "reminder", "generation", 4)
		AssertTrue(_LLM_Agent_SettleOffer(false) == true, "a suggestion is settled")
		AssertEqual(0.75, LLM_Agent_Threshold("Word", "reminder"), "for its own intent and application")
		AssertEqual("", _LLM_Agent_Auto["offer"], "it is gone")
		AssertTrue(_LLM_Agent_SettleOffer(false) == false, "so it is settled once")
		AssertEqual(0.75, LLM_Agent_Threshold("Word", "reminder"), "and learned once")
	}
}
Test("LLM agent learning: a suggestion is settled once", _LALS_Settle)

_LALS_Bound() {
	_LALS_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Stored := Map()
		loop 200
			Stored["app" . A_Index] := _LALS_Entry(A_Index + 10)
		Stored["app70"]["used"] := 3
		AssertEqual(200, _LALS_Reload(Fx, Stored)["apps"].Count, "two hundred applications are remembered")
		LLM_Agent_LearnOutcome("new", "mail", true)
		Apps := _LLM_Agent_LearningState()["apps"]
		AssertEqual(200, Apps.Count, "never one more")
		AssertTrue(Apps.Has("new"), "the newest stays")
		AssertFalse(Apps.Has("app70"), "the least recently used leaves")
		Stored["extra1"] := _LALS_Entry(2)
		Stored["extra2"] := _LALS_Entry(1)
		Stored["extra3"] := _LALS_Entry(3)
		Apps := _LALS_Reload(Fx, Stored)["apps"]
		AssertEqual(200, Apps.Count, "a store past the bound is cut when read")
		AssertFalse(Apps.Has("extra1") || Apps.Has("extra2"), "of the least recently used")
		AssertFalse(Apps.Has("app70"), "and of the first by name among equals")
		AssertTrue(Apps.Has("extra3"), "one at a time")
	}
}
Test("LLM agent learning: the two hundred most recent applications are remembered", _LALS_Bound)





; =================================
; =================================
; ======= 4/ Writing it out =======
; =================================
; =================================

_LALS_Save() {
	_LALS_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_StateWriter, _LLM_Agent_Learning
		AssertTrue(_LLM_Agent_SaveLearning() == false, "nothing was learned")
		AssertEqual(0, Fx.Written.Length, "nothing is written")
		LLM_Agent_LearnOutcome("Word", "mail", true)
		AssertTrue(Fx.Scheduled[1]["fn"].Call() == true, "the scheduled write is durable")
		AssertEqual("", _LVS_DeepEqual([Map("key", "llm_agent_thresholds", "value",
			Map("word", Map("used", 1, "intents", Map("mail", 650))))], Fx.Written), "the applications, by key")
		AssertEqual(0, _LPP_LinesWith(Lines, "ERROR", "learned thresholds"), "without an error")
		_LLM_Agent_StateWriter := (Key, Value) => false
		AssertTrue(_LLM_Agent_SaveLearning() == false, "a refused write is no success")
		AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", "were not written"), "and is told")
		_LLM_Agent_StateWriter := Refuse
		AssertTrue(_LLM_Agent_SaveLearning() == false, "nor is a failing one")
		AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", "could not be written: full"), "which gives its reason")
		Refuse(*) {
			throw Error("full")
		}
	}
}
Test("LLM agent learning: the write succeeds only when the store took it", _LALS_Save)

_LALS_Timers() {
	_LALS_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_ScheduleFn
		Tick := (*) => 0
		for Period in [1, 250, "-5", -0.5, ""] {
			Refusal := "none"
			try _LLM_Agent_Schedule(Tick, Period)
			catch ValueError as Refused
				Refusal := Refused.Message
			AssertEqual("_LLM_Agent_Schedule: a one-shot period is negative, a cancel 0, got " . Period . ".",
				Refusal, "a period that repeats or is no integer")
		}
		_LLM_Agent_Schedule(Tick, 0)
		_LLM_Agent_Schedule(Tick, -1)
		AssertEqual("", _LVS_DeepEqual([0, -1], [Fx.Scheduled[1]["period"], Fx.Scheduled[2]["period"]]),
			"a cancel and the shortest one-shot pass")
		AssertEqual(ObjPtr(Tick), ObjPtr(Fx.Scheduled[2]["fn"]), "with their callback")
		_LLM_Agent_ScheduleFn := 0
		Native := []
		_AAG_WithFn(SetTimer, (Self, Fn, Period) => Native.Push(ObjPtr(Fn) == ObjPtr(Tick) ? Period : "other"), Arm)
		AssertEqual("", _LVS_DeepEqual([-7, 0], Native), "the system's timers get the same periods")
		Arm() {
			_LLM_Agent_Schedule(Tick, -7)
			_LLM_Agent_Schedule(Tick, 0)
		}
	}
}
Test("LLM agent timers: one-shots and cancels only, native ones included", _LALS_Timers)
