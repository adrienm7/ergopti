; tests/unit/keyboard/engine/tap_hold/test_home_row_input_lost_release.ahk

; ==============================================================================
; MODULE: Home row releases Windows never told
; DESCRIPTION:
; The lock screen and the secure desktop keep the release of a key held as they
; come. Only the native key ledger then knows the key is up, and the watch of the
; home row asks it, for the presses that ledger held and for no other.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================================
; ===========================================
; ======= 1/ Releases nobody was told =======
; ===========================================
; ===========================================

; Runs Body(World) in the world of test_home_row.ahk, whose clock starts again each
; time: what an earlier test took or let go a moment ago must not count in it.
_THHI_With(Text, Body) {
	Forget() {
		_HomeRowState()["due"].Clear()
		_HomeRowState()["released"].Clear()
	}
	Inner(World) {
		Forget()
		Body.Call(World)
	}
	try _THR_With(Text, Inner)
	finally Forget()
}

; Runs the watch now, in place of its real timer.
_THHI_FireWatch() {
	Armed := _HomeRowState()["watch"]
	AssertTrue(Armed is Map, "a watch is armed")
	TimerCancel(Armed)
	Armed["UserCallback"].Call()
	return Armed
}

; Runs Body(World) with a key ledger: World["ledger"] is what it holds, scan code by
; scan code, and "" stands for an owner that is gone.
_THHI_WithLedger(Body) {
	global _THR_ON
	Inner(World) {
		global KS_NATIVE_KEY_REAL_DOWN
		Saved := KS_NativeKeyPressPort()
		World["ledger"] := Map()
		KS_NativeKeyPressPort((Sc) => World["ledger"] is Map
			? { flags: World["ledger"].Has(Sc) ? KS_NATIVE_KEY_REAL_DOWN : 0, sequence: 1 } : 0)
		try Body.Call(World)
		finally KS_NativeKeyPressPort(Saved)
	}
	_THHI_With(_THR_ON, Inner)
}

_THHI_LostRelease() {
	Body(World) {
		World["ledger"][0x21] := true
		AssertEqual("+LShift", _THR_Play(World, ["down", 0, "SC021"], ["tick", 250], ["click", 300]))
		First := _THHI_FireWatch()
		AssertEqual("", World["log"], "the finger is still there")
		AssertTrue(_HomeRowState()["watch"] is Map && _HomeRowState()["watch"] != First, "so it is watched on")
		World["ledger"] := ""
		_THHI_FireWatch()
		AssertEqual("", World["log"], "a ledger that is gone proves no release")
		World["ledger"] := Map()
		_THHI_FireWatch()
		AssertEqual("-LShift", World["log"], "the lock screen took the release: the modifier goes up")
		AssertEqual(0, _HomeRowState()["watch"], "and nothing is watched any more")
	}
	_THHI_WithLedger(Body)
}
Test("home row input: a release only the ledger saw lets the modifier go (home-row-release)", _THHI_LostRelease)

; The lock screen takes the release of a key held at the lock: the modifier goes up at
; once, and the next press of that key is not taken for a repeat of the lost one.
_THHI_SessionEnd() {
	Body(World) {
		HomeRowOnSessionEnd()
		AssertEqual("", World["log"], "nothing is held: nothing happens")
		World["ledger"][0x21] := true
		AssertEqual("+LShift", _THR_Play(World, ["down", 0, "SC021"], ["tick", 250], ["click", 300]))
		HomeRowOnSessionEnd()
		AssertEqual("-LShift", World["log"], "the lock lets the modifier go, the finger still there")
		World["log"] := ""
		World["ledger"] := Map()
		_THHI_FireWatch()
		AssertEqual("", World["log"], "the lost release types nothing")
		AssertEqual(0, _HomeRowState()["watch"], "and nothing is watched any more")
		AssertEqual("SC021v SC021^", _THR_Play(World, ["down", 3000, "SC021"], ["up", 3060, "SC021"]),
			"the next press is a new one")
	}
	_THHI_WithLedger(Body)
	HomeRowInstall("")
	HomeRowOnSessionEnd()
	AssertEqual(0, _HomeRowState()["watch"], "off, the home row hears no lock")
}
Test("home row input: a lock or a sleep lets go of the modifier held (home-row-session-end)", _THHI_SessionEnd)

; A press the ledger never held, a remapper's for one, cannot be found released
; there, and what the ledger held of an earlier press of that key says nothing of it.
_THHI_PressUnknownToTheLedger() {
	Body(World) {
		HoldUnknown(At) {
			World["ledger"] := Map()
			_THR_Play(World, ["down", At, "SC021"], ["tick", At + 250], ["click", At + 300])
			_THHI_FireWatch()
			AssertEqual("", World["log"], "the finger is still there: the modifier stays")
			AssertEqual("-LShift", _THR_Play(World, ["up", At + 400, "SC021"]))
		}
		HoldUnknown(0)
		World["ledger"][0x21] := true
		_THR_Play(World, ["down", 2000, "SC021"], ["up", 2050, "SC021"])
		HoldUnknown(3000)
		World["ledger"][0x21] := true
		_THR_Play(World, ["down", 6000, "SC021"], ["tick", 6250], ["click", 6300])
		World["ledger"] := Map()
		_THHI_FireWatch()
		AssertEqual("-LShift", World["log"], "the lock screen took the release")
		World["log"] := ""
		HoldUnknown(9000)
	}
	_THHI_WithLedger(Body)
}
Test("home row input: a press the ledger never saw is held until its own release (home-row-stale-ledger-press)",
	_THHI_PressUnknownToTheLedger)
