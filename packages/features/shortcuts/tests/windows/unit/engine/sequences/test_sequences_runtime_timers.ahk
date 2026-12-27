; tests/unit/shortcuts/engine/sequences/test_sequences_runtime_timers.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Timers and Costs (Windows)
; DESCRIPTION:
; Which timers a decision arms and after how long, how a held first chord is
; polled until its key is up, what an ordinary key costs, and the longest press
; still taken for a lone modifier tap.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Stand-ins ============
; =================================
; =================================

; Runs Body with these functions replaced, then restores them.
_SQTM_WithHooks(Hooks, Body) {
	Installed := []
	try {
		for Fn, Replacement in Hooks {
			AssertFalse(Fn.HasOwnProp("Call"), "another observer already holds " . Fn.Name)
			Fn.DefineProp("Call", { Call: _SQTM_Forward.Bind(Replacement) })
			Installed.Push(Fn)
		}
		Body.Call()
	} finally {
		for Fn in Installed
			Fn.DeleteProp("Call")
	}
}

_SQTM_Forward(Replacement, This, Args*) => Replacement.Call(Args*)





; =================================
; =================================
; ======= 2/ Armed timers =========
; =================================
; =================================

_SQTM_ActionNextTurn() {
	_SQRW_With(Map(), Map(), Body)
	Body(World) {
		Armed := []
		_SQTM_WithHooks(Map(TimerArmOneShotMs, (Fn, Ms) => Armed.Push(Ms)),
			() => _ShortcutSequencesApply(World["runtime"],
				Map("fire", Map("action", "none_such", "trigger", "double-primary_k"))))
		AssertEqual(1, Armed.Length, "the action is all that is armed")
		AssertEqual(1, Armed[1], "it runs as soon as the hotkey returns")
	}
}
Test("shortcut sequences: a fired action runs on the next turn (sequences-timers)", _SQTM_ActionNextTurn)

; Arms the runtime's timers within one clock tick and returns their delays and that tick.
_SQTM_Arm(Runtime, Offset) {
	loop 50 {
		Armed := []
		Now := A_TickCount
		Runtime["engine"].Deadline := Now + Offset
		_SQTM_WithHooks(Map(TimerArmOneShotMs, (Fn, Ms) => Armed.Push(Ms)),
			() => _ShortcutSequencesArm(Runtime))
		if A_TickCount == Now
			return Armed
	}
	throw Error("the clock moved during every attempt")
}

_SQTM_Deadline() {
	_SQRW_With(Map("seq-primary_k-s", "none_such"), Map("next_key_timeout_ms", 60000, "hint_delay_ms", 0), Body)
	Body(World) {
		Runtime := World["runtime"]
		Runtime["engine"].Press("primary_k", A_TickCount)
		Runtime["hints_shown"] := true
		Armed := _SQTM_Arm(Runtime, 5000)
		AssertEqual(1, Armed.Length, "a list already up is not armed again")
		AssertEqual(5001, Armed[1], "the timer fires just past the deadline, when it has expired")
		AssertEqual(1, _SQTM_Arm(Runtime, -100)[1], "a passed deadline is handled at once")
		Runtime["hints_shown"] := false
		Armed := _SQTM_Arm(Runtime, 5000)
		AssertEqual(2, Armed.Length)
		AssertEqual(1, Armed[2], "a list without delay is armed for the next turn")
	}
}
Test("shortcut sequences: the deadline and the list are armed for their time (sequences-timers)", _SQTM_Deadline)

_SQTM_HeldChord() {
	_SQRW_With(Map("double-primary_k", "none_such"), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Held := Map("up", false)
		Polls := [], Delays := []
		Arm := (Fn, Ms) => (Polls.Push(Fn), Delays.Push(Ms))
		_SQTM_WithHooks(Map(TimerArmOneShotMs, Arm, KS_IsUp, (Name) => Held["up"]), Play)
		Play() {
			Log := UpdaterLog_Of(() => (_SQRD_Press(World, "Ctrl+K"), _SQRD_Press(World, "Ctrl+K")))
			AssertEqual(0, _SQRW_Fired(Log, "none_such"), "a chord still held only repeats")
			AssertEqual(1, Delays.Length, "one poll watches the held key, however often it repeats")
			AssertEqual(30, Delays[1], "it looks again after the registry's poll delay")
			Polls[1].Call()
			AssertTrue(World["runtime"]["held_steps"].Has("primary_k"), "still down, still held")
			AssertEqual(2, Delays.Length, "and watched again")
			AssertEqual(30, Delays[2])
			Held["up"] := true
			Polls[2].Call()
			AssertFalse(World["runtime"]["held_steps"].Has("primary_k"), "released")
			AssertEqual(2, Delays.Length, "a released key is no longer polled")
		}
	}
}
Test("shortcut sequences: a held first chord is polled until its key is up (sequences-timers)", _SQTM_HeldChord)

; A step Windows has no key for has nothing to poll.
_SQTM_Nameless() {
	_SQRW_With(Map(), Map(), Body)
	Body(World) {
		Runtime := World["runtime"]
		Asked := [], Delays := []
		Runtime["held_steps"]["secondary_k"] := true
		_SQTM_WithHooks(Map(TimerArmOneShotMs, (Fn, Ms) => Delays.Push(Ms),
			KS_IsUp, (Name) => (Asked.Push(Name), false)), () => _ShortcutSequencesWatchRelease("secondary_k"))
		AssertFalse(Runtime["held_steps"].Has("secondary_k"))
		AssertEqual(0, Asked.Length, "the keyboard is never asked about a key with no name")
		AssertEqual(0, Delays.Length)
	}
}
Test("shortcut sequences: a step without a key is not polled (sequences-timers)", _SQTM_Nameless)





; =======================================
; =======================================
; ======= 3/ Keys and modifiers =========
; =======================================
; =======================================

_SQTM_OrdinaryKeys() {
	global TapHold
	_SQRW_With(Map("double-shift", "none_such"), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Decisions := []
		TapHold := Map("enabled", true, "keys",
			Map("left_shift", Map("enabled", true, "tap_action", "copy")))
		_SQTM_WithHooks(Map(_ShortcutSequencesApply, (Runtime, Decision) => Decisions.Push(Decision)),
			() => (_SQRW_Down("T"), _SQRW_Up("T"), _SQRW_Tap("LShift")))
		AssertEqual(0, Decisions.Length, "with no run of taps, a key and a claimed tap decide nothing")
	}
}
Test("shortcut sequences: with no run pending, ordinary keys cost no decision (sequences-timers)", _SQTM_OrdinaryKeys)

; Releases a left Shift pressed Ago milliseconds ago, within one clock tick.
_SQTM_ReleaseAfter(Runtime, Ago) {
	loop 50 {
		Runtime["engine"].Counter.Reset()
		_SQRW_Down("LShift")
		Now := A_TickCount
		Runtime["modifier_at"] := Now - Ago
		_SQRW_Up("LShift")
		if A_TickCount == Now
			return Runtime["engine"].Counter.Count
	}
	throw Error("the clock moved during every attempt")
}

_SQTM_LongestTap() {
	_SQRW_With(Map("double-shift", "none_such"), Map("double_tap_window_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		Runtime["options"]["modifier_tap_max_ms"] := 100
		AssertEqual(1, _SQTM_ReleaseAfter(Runtime, 100), "held exactly the longest tap, it is a tap")
		AssertEqual(0, _SQTM_ReleaseAfter(Runtime, 101), "one millisecond more, it is a hold")
	}
}
Test("shortcut sequences: the longest lone tap still counts (sequences-timers)", _SQTM_LongestTap)

_SQTM_HideNamesItself() {
	_SQRW_With(Map(), Map(), Body)
	Body(World) {
		Tags := []
		World["runtime"]["hints_shown"] := true
		_SQTM_WithHooks(Map(TooltipHide, (Tag, *) => Tags.Push(Tag)),
			() => _ShortcutSequencesHideHints(World["runtime"]))
		AssertEqual(1, Tags.Length)
		AssertEqual("shortcut_sequences", Tags[1], "the tooltip's trace names who hid it")
	}
}
Test("shortcut sequences: hiding the list says who hides (sequences-timers)", _SQTM_HideNamesItself)
