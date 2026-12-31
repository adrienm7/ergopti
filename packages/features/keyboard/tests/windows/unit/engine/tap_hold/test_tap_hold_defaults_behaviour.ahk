; tests/unit/keyboard/engine/tap_hold/test_tap_hold_defaults_behaviour.ahk

; ==============================================================================
; MODULE: Tap-Hold Default Ports Behavior Tests
; DESCRIPTION:
; What the tap-hold engine really sends, reads and asks when no test port stands
; in for it: the keys sent again after a roll, the home row's keys, the dance's
; clock, and what the menu rows do once chosen. The built-in or the shipped
; function each one ends in is watched in its place.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Keys sent =======
; ============================
; ============================

_THDB_Rolls() {
	_LMDB_Watching(Map("SendEvent", (*) => 0), Body)
	Body(Log) {
		global TAPHOLD_ROLL_REPLAY_SEND_LEVEL
		Released := false
		; A letter struck while the key was undecided waits for the key's own tap.
		Strike(*) {
			if !Released
				_TapHoldRollState()["queue"].Push(0x01E)
			Released := true
			return true
		}
		Answer := TapHoldOwnRoll("space", "SC039", 0.2, () => Log.Push("tap"), () => true, (Pressed) => 0,
			Map("wait_release", Strike, "tick", () => 1000))
		AssertEqual("tap", Answer["decision"], "PRECONDITION: a key released in time taps")
		AssertEqual("tap|SendEvent:{Blind}{SC01E}", _LMDB_Take(Log), "the letter follows the tap it was struck after")
		TapHoldRollOtherKey("*SC01F", Map("modifiers", () => 0))
		AssertEqual("SendEvent:{Blind}{SC01F}", _LMDB_Take(Log), "a letter that waits for nothing is itself")
	}
}
Test("tap-hold defaults: the letters of a roll are sent to the system, after the tap", _THDB_Rolls)

_THDB_HomeRowSends() {
	global _HomeRowSendSink
	_LMDB_Watching(Map("SendEvent", (*) => 0), (Log) => (
		_HomeRowSendSink.Call("{Blind}{SC01E down}"),
		AssertEqual("SendEvent:{Blind}{SC01E down}", _LMDB_Take(Log))))
}
Test("tap-hold defaults: a home row key reaches the system", _THDB_HomeRowSends)

_THDB_DanceReads() {
	global _TapDanceTickNow, _TapDanceKeyIsUp
	Before := A_TickCount, Now := _TapDanceTickNow.Call()
	AssertTrue(Now >= Before && Now <= A_TickCount, "a dance counts on the system's clock")
	_LMDB_Watching(Map("KS_IsUp", (Key) => Key == "SC03A"), (Log) => (
		AssertTrue(_TapDanceKeyIsUp.Call("SC03A")),
		AssertFalse(_TapDanceKeyIsUp.Call("SC038"), "and on the key's own state")))
}
Test("tap-hold defaults: a tap dance reads the clock and the keys", _THDB_DanceReads)





; ===========================
; ===========================
; ======= 2/ Settings =======
; ===========================
; ===========================

_THDB_MenuRows() {
	_LMDB_Watching(Map("_TH_PromptOneShotDelay", (*) => 0, "_TH_CommitLoneTapMaxMs", (*) => 0), Body)
	Body(Log) {
		; The native menu gives every row its name, its place and itself.
		_TH_OneShotDelayRows()[1]["action"].Call("row", 1, "menu")
		AssertEqual("_TH_PromptOneShotDelay:", _LMDB_Take(Log), "the row asks for the delay and passes nothing else")
		Choices := _TH_LoneTapRows(0)[1]["items"], Offered := _TH_LoneTapChoicesMs()
		AssertTrue(Offered.Length > 1 && Choices.Length == Offered.Length)
		for Index, Ms in Offered {
			Choices[Index]["action"].Call("row", Index, "menu")
			AssertEqual("_TH_CommitLoneTapMaxMs:" . Ms, _LMDB_Take(Log), "each choice stores its own delay only")
		}
	}
}
Test("tap-hold defaults: a menu row stores the value it shows", _THDB_MenuRows)

_THDB_UnreadableSettings() {
	Good := _THRW_World(""), Damaged := _THRW_World("home_row = 5`n")
	AssertEqual("home_row", _THDB_Refused("home_row = 5`n"), "PRECONDITION: the value is one the settings refuse")
	AssertEqual(Good.First["settings"]["hold_ms"], Damaged.First["settings"]["hold_ms"],
		"the window opens on the shipped settings when the file's are damaged")
}
_THDB_Refused(Text) {
	Refused := ""
	HomeRowReadSettings(HomeRowSections(TOML_ParseDocument(Text)), ParseTomlFile(_HomeRowWindowBoardPath()), "windows",
		(Path, Detail) => Refused .= Path)
	return Refused
}
Test("tap-hold defaults: the home row window opens over a damaged file", _THDB_UnreadableSettings)
