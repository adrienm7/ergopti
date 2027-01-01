; tests/unit/metrics/engine/system/test_presence.ahk

; ==============================================================================
; TEST MODULE: Presence
; DESCRIPTION:
; Drives the real tick over the clock, the silences and the screen of the shared
; cases, then reads the two choices.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Helpers ========
; ===========================
; ===========================

; Runs a body with an unused owner, and gives everything back.
_KPR_With(Minutes, BodyFn) {
	Kept := [KLPresence.idle_minutes, KLPresence.state, KLHook.passive, KLHook.suspend_tick, KLHook.app_entered_at, KLHook.prev_app]
	KLPresence.idle_minutes := Minutes, KLPresence.state := Presence_Here(1000)
	KLHook.passive := Map(), KLHook.suspend_tick := 0, KLHook.app_entered_at := 0, KLHook.prev_app := ""
	try BodyFn.Call()
	finally KLPresence.idle_minutes := Kept[1], KLPresence.state := Kept[2], KLHook.passive := Kept[3],
		KLHook.suspend_tick := Kept[4], KLHook.app_entered_at := Kept[5], KLHook.prev_app := Kept[6]
}

; Ticks at an instant, nobody having touched anything since another; tells whether the time stands still.
_KPR_At(Now, LastInput, Asked, Shown) {
	KL_Presence_Tick(Now, Now - LastInput, () => (Asked.Push(Now), Shown))
	return KLHook.passive.Has("pause")
}





; ===========================
; ===========================
; ======= 2/ Cases ==========
; ===========================
; ===========================

_KPR_Story(Story) {
	_KPR_With(0, Body)
	Body() {
		KLPresence.state := Presence_Here(Story["start"])
		for Step in Story["steps"] {
			Asked := []
			KLPresence.idle_minutes := Step.Get("pause_minutes", Story["pause_minutes"])
			Away := _KPR_At(Step["now"], Step["input"], Asked, Step["shown"])
			AssertEqual((Step["asked"] ? 1 : 0) . " " . (Step["away"] ? 1 : 0), Asked.Length . " " . Away, Story["name"] . " at " . Step["now"])
		}
	}
}

_KPR_Cases() {
	Stories := JsonParse(FileRead(_SharedDir . "\tests\corpus\keystats\presence_vectors.json", "UTF-8"))["cases"]
	AssertTrue(Stories.Length > 4)
	for Story in Stories
		_KPR_Story(Story)
}
Test("presence: the shared cases", _KPR_Cases)

_KPR_Choices() {
	Kept := [KLPresence.idle_minutes, KLPresence.goal_minutes]
	try {
		KL_Presence_LoadConfig(Map())
		AssertEqual("5 120", KLPresence.idle_minutes . " " . KLPresence.goal_minutes, "the shipped choices")
		KL_Presence_LoadConfig(Map("metrics", Map("idle_minutes", 0, "goal_minutes", 45)))
		AssertEqual("0 45", KLPresence.idle_minutes . " " . KLPresence.goal_minutes, "the stored choices")
		KL_Presence_LoadConfig(Map("metrics", Map("idle_minutes", -1, "goal_minutes", "much")))
		AssertEqual("5 120", KLPresence.idle_minutes . " " . KLPresence.goal_minutes, "what is no choice")
		AssertFalse(KL_Presence_Store(ConfigKey.METRICS_GOAL_MINUTES, 0), "a goal of nothing is refused before the file")
	} finally KLPresence.idle_minutes := Kept[1], KLPresence.goal_minutes := Kept[2]
}
Test("presence: the two choices are read from [metrics]", _KPR_Choices)

_KPR_Saves() {
	global ConfigurationFile
	SavedPath := ConfigurationFile, Kept := KLPresence.goal_minutes
	Fixture := _ScopeOwnerFixture()
	Asked := [], Answer := false
	Writer(Path, Updates) {
		Asked.Push(Updates[1].Section . "." . Updates[1].Key . "=" . Updates[1].Value)
		return Answer
	}
	Save(Minutes) => KL_Presence_Store(ConfigKey.METRICS_GOAL_MINUTES, Minutes, Writer, (*) => 0)
	try {
		ConfigurationFile := Fixture.path
		KLPresence.goal_minutes := 120
		AssertFalse(Save(90))
		AssertEqual("metrics.goal_minutes=90 live 120", Asked[1] . " live " . KLPresence.goal_minutes,
			"a refused write publishes nothing")
		Answer := true
		AssertTrue(Save(45))
		AssertEqual(45, KLPresence.goal_minutes, "a written choice is the live one")
	} finally {
		ConfigurationFile := SavedPath
		KLPresence.goal_minutes := Kept
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("presence: a choice is live once the file holds it", _KPR_Saves)

_KPR_Native() {
	Answer := KL_DisplayIsHeld()
	AssertTrue(Answer = true || Answer = false, "Windows says whether the screen is kept on")
}
Test("presence: Windows is asked for the screen", _KPR_Native)
