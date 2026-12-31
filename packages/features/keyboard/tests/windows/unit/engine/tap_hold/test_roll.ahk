; tests/unit/keyboard/engine/tap_hold/test_roll.ahk

; ==============================================================================
; MODULE: A typing key rolled over the next one is a tap
; DESCRIPTION:
; With Shift as the hold of Space, fast typing turned « word, Space, letter »
; into the letter in capitals followed by the space: the hold was pressed as
; soon as Space went down, so a letter struck before Space came up was typed
; under it (« fonctionnerA ussi », 2026-10-01). A typing key that keeps its own
; key on a tap is now decided by the order of the releases
; (tap_hold/engine/roll.ahk). The owner and the thread of the key
; struck during its wait are driven here in the order AutoHotkey runs them:
; the key's thread runs inside the owner's wait, which is where it interrupts.
; ==============================================================================

#Requires AutoHotkey v2.0

; One scenario's world: what is physically down, the clock, and what happened.
class _THR_World {
	Down := Map()
	Now := 1000
	Events := []
	Script := []
	; The modifier bits held when a key is struck (TapHoldRollHeldModifiers).
	Modifiers := 0

	Log(Text) => this.Events.Push(Text)

	Joined() {
		Text := ""
		for Event in this.Events
			Text .= (Text == "" ? "" : " ") . Event
		return Text
	}

	; The ports of the thread of a key struck during the wait. Each look at the
	; physical keys plays the next step of the scenario, as time passing does.
	KeyPorts() {
		World := this
		Step(*) {
			if (World.Script.Length > 0) {
				Action := World.Script.RemoveAt(1)
				Action.Call(World)
			}
		}
		return Map(
			"is_down", (Sc) => World.Down.Has(Sc),
			"tick", () => World.Now,
			"sleep", Step,
			"modifiers", () => World.Modifiers,
			"replay", (ScanCodes) => World.Log("replay:" . _THR_Join(ScanCodes)))
	}
}

_THR_Join(ScanCodes) {
	Text := ""
	for Sc in ScanCodes
		Text .= (Text == "" ? "" : "+") . Format("{:X}", Sc)
	return Text
}

; Runs the owner of Space over one scenario. Inside is what happens during the
; owner's wait; Released is what the wait then reports.
_THR_Run(World, Inside, Released) {
	Waits := Map("count", 0)
	Wait(KeyName, Seconds) {
		; A later wait is the one for a key whose tap is typed to come up.
		Waits["count"] += 1
		if (Waits["count"] > 1)
			return true
		if IsObject(Inside)
			Inside.Call(World)
		return Released
	}
	Ports := Map("wait_release", Wait, "tick", () => World.Now)
	World.Down[0x39] := true
	return TapHoldOwnRoll("space", "SC039", 0.2, () => World.Log("tap"),
		() => (World.Log("press"), true), (Pressed) => World.Log("own:" . (Pressed ? "pressed" : "fresh")), Ports)
}

_THR_AloneTapAndHold() {
	World := _THR_World()
	Result := _THR_Run(World, 0, true)
	AssertEqual("tap", World.Joined(), "a lone quick press types its tap, once")
	AssertEqual("tap", Result["decision"])
	AssertFalse(Result["tap"], "the owner typed the tap itself: the caller must not type it again")
	AssertFalse(TapHoldRollUndecided(), "nothing is left undecided")

	World := _THR_World()
	Result := _THR_Run(World, 0, false)
	AssertEqual("press own:pressed", World.Joined(),
		"past its threshold the key is its hold: pressed once, then owned until the release")
	AssertTrue(Result["activated"])
	AssertFalse(TapHoldRollUndecided())
}
Test("tap-hold roll: a lone press is a tap before its threshold and its hold after (tap-hold-roll-is-a-tap-2026-10-01)",
	_THR_AloneTapAndHold)

; Space down, a down, Space up, a up: the maintainer's « fonctionnerA ussi ».
_THR_RollIsATap() {
	World := _THR_World()
	Inside(W) {
		W.Down[0x10] := true
		W.Script := [(X) => X.Down.Delete(0x39)]
		TapHoldRollOtherKey("*SC010", W.KeyPorts())
	}
	Result := _THR_Run(World, Inside, true)
	AssertEqual("tap replay:10", World.Joined(), "the space is typed first, then the letter, and no hold is pressed")
	AssertEqual("tap", Result["decision"])
	AssertFalse(Result["activated"])
}
Test("tap-hold roll: a key rolled over the next one types its tap, then the next key (tap-hold-roll-is-a-tap-2026-10-01)",
	_THR_RollIsATap)

; The tap is typed when the key comes up, and its text may be gated on time
; (a hotstring's delay): the tap must be able to read when the key went down.
_THR_TapReadsItsPressTick() {
	World := _THR_World()
	Seen := []
	World.Down[0x39] := true
	Wait(KeyName, Seconds) {
		World.Now += 120
		return true
	}
	Ports := Map("wait_release", Wait, "tick", () => World.Now)
	TapHoldOwnRoll("space", "SC039", 0.2, () => Seen.Push(TapHoldRollTapDownTick()),
		() => true, (Pressed) => 0, Ports)
	AssertEqual(1, Seen.Length)
	AssertEqual(1000, Seen[1], "the tap reads the tick of the press, not of the release")
	AssertEqual(0, TapHoldRollTapDownTick(), "outside a tap there is no press tick")
}
Test("tap-hold roll: the tap reads the tick its key went down (space-tap-gate-at-press)",
	_THR_TapReadsItsPressTick)

; Space down, a down, a up, Space up: a quick chord stays a chord.
_THR_NestedIsAHold() {
	World := _THR_World()
	Inside(W) {
		W.Down[0x10] := true
		W.Script := [(X) => X.Down.Delete(0x10)]
		TapHoldRollOtherKey("*SC010", W.KeyPorts())
	}
	Result := _THR_Run(World, Inside, true)
	AssertEqual("press replay:10 own:pressed", World.Joined(),
		"the hold is pressed before the letter is sent again, and its owner lifts it without pressing it twice")
	AssertEqual("hold", Result["decision"])
}
Test("tap-hold roll: a key struck and let go under it is typed under its hold (tap-hold-roll-is-a-tap-2026-10-01)",
	_THR_NestedIsAHold)

; A keyboard macro's Ctrl+V struck under Space held as Shift: Ctrl down, V down
; and up, Ctrl up, all within a few milliseconds, before Space decides. The V
; is sent again after its Ctrl came up, so the replay must carry the Ctrl it
; was struck under, or it types « V » instead of Ctrl+Shift+V (tester report,
; 2026-12-08).
_THR_MacroCtrlSurvivesTheReplay() {
	World := _THR_World()
	Sent := []
	Inside(W) {
		W.Modifiers := TapHoldRollHeldModifiers((Name) => Name == "Ctrl")
		W.Down[0x2F] := true
		W.Script := [(X) => (X.Down.Delete(0x2F), X.Modifiers := 0)]
		Ports := W.KeyPorts()
		Ports["replay"] := (Keys) => _TapHoldRollReplay(Keys, (Text) => Sent.Push(Text))
		TapHoldRollOtherKey("*SC02F", Ports)
	}
	_THR_Run(World, Inside, true)
	AssertEqual(1, Sent.Length, "the V is sent again once")
	AssertEqual("{Blind}^{SC02F}", Sent[1],
		"the V is sent again under the Ctrl it was struck with, even though that Ctrl came up before the replay")
	AssertEqual("{Blind}{SC010}", TapHoldRollReplayKeys(0x10), "a key struck with no modifier is sent bare")
	AssertEqual("{Blind}^+{SC02F}", TapHoldRollReplayKeys(0x2F | TapHoldRollHeldModifiers((Name) => Name == "Ctrl" || Name == "Shift")),
		"every modifier held at the strike is carried")
}
Test("tap-hold roll: a key struck under a modifier is sent again under it after that modifier came up (roll-replay-keeps-strike-modifiers)",
	_THR_MacroCtrlSurvivesTheReplay)

; The same macro when its thread runs only after the macro's Ctrl came up: the
; live read sees nothing, but the hook chose the roll's exact Ctrl variant at
; key-down, and its name carries the Ctrl (macro-ctrl-shift-v).
_THR_MacroCtrlReadFromTheHotkey() {
	World := _THR_World()
	Sent := []
	Inside(W) {
		W.Modifiers := 0
		W.Down[0x23] := true
		W.Script := [(X) => X.Down.Delete(0x23)]
		Ports := W.KeyPorts()
		Ports["replay"] := (Keys) => _TapHoldRollReplay(Keys, (Text) => Sent.Push(Text))
		TapHoldRollOtherKey("^SC023", Ports)
	}
	_THR_Run(World, Inside, true)
	AssertEqual(1, Sent.Length, "the V is sent again once")
	AssertEqual("{Blind}^{SC023}", Sent[1],
		"the V is sent again under the Ctrl its hotkey was chosen with, though no Ctrl was down when its thread ran")
	AssertEqual(TapHoldRollHeldModifiers((Name) => Name == "Ctrl" || Name == "Shift"),
		TapHoldRollHotkeyModifiers("^+SC023"), "Ctrl+Shift from the name")
	AssertEqual(0, TapHoldRollHotkeyModifiers("*SC023"), "the wildcard names no modifier")
	AssertEqual(0, TapHoldRollHotkeyModifiers("SC023"), "nor the bare key")
	AssertEqual(TapHoldRollHeldModifiers((Name) => Name == "Shift"), TapHoldRollHotkeyModifiers("+SC023"))
}
Test("tap-hold roll: a key queued by its Ctrl variant keeps the Ctrl its hotkey was chosen with (macro-ctrl-shift-v)",
	_THR_MacroCtrlReadFromTheHotkey)

_THR_ThresholdIsAHold() {
	World := _THR_World()
	Inside(W) {
		W.Down[0x10] := true
		W.Script := [(X) => X.Now += 100, (X) => X.Now += 150]
		TapHoldRollOtherKey("*SC010", W.KeyPorts())
	}
	_THR_Run(World, Inside, false)
	AssertEqual("press replay:10 own:pressed", World.Joined(), "both keys still down at the threshold: the hold")
}
Test("tap-hold roll: both keys still down at the threshold are the hold (tap-hold-roll-is-a-tap-2026-10-01)",
	_THR_ThresholdIsAHold)

_THR_ThresholdAcrossTickWrap() {
	World := _THR_World()
	World.Now := 0xFFFFFFF0
	Inside(W) {
		W.Down[0x10] := true
		W.Script := [(X) => X.Now := 0xF0, _THR_WrapThresholdMissed]
		TapHoldRollOtherKey("*SC010", W.KeyPorts())
	}
	Result := _THR_Run(World, Inside, false)
	AssertEqual("press replay:10 own:pressed", World.Joined(),
		"256 elapsed milliseconds across wrap must press the hold and replay exactly once")
	AssertEqual("hold", Result["decision"])
	AssertTrue(Result["activated"])
	AssertFalse(TapHoldRollUndecided(), "a wrapped clock must not leave a key waiting")
}

_THR_WrapThresholdMissed(*) {
	throw Error("the roll threshold must resolve before another poll after tick rollover")
}
Test("tap-hold roll: hold threshold survives unsigned tick rollover (tap-hold-roll-tick-wrap)",
	_THR_ThresholdAcrossTickWrap)

; Space down, a down, b down: a second key before either came up is typing.
_THR_SecondKeyIsTyping() {
	World := _THR_World()
	Inside(W) {
		W.Down[0x10] := true
		W.Script := [(X) => (X.Down[0x11] := true, TapHoldRollOtherKey("SC011", X.KeyPorts()))]
		TapHoldRollOtherKey("*SC010", W.KeyPorts())
	}
	_THR_Run(World, Inside, true)
	AssertEqual("tap replay:10+11", World.Joined(), "the space, then both letters in the order they were struck, once")
}
Test("tap-hold roll: a second key struck before either came up is typing (tap-hold-roll-is-a-tap-2026-10-01)",
	_THR_SecondKeyIsTyping)

_THR_OwnRepeatAndLateKey() {
	World := _THR_World()
	Inside(W) {
		TapHoldRollOtherKey("*SC039", W.KeyPorts())
		AssertEqual(0, _TapHoldRollState()["queue"].Length, "the key's own auto-repeat waits for nothing")
	}
	_THR_Run(World, Inside, true)
	AssertEqual("tap", World.Joined(), "and decides nothing")

	World := _THR_World()
	TapHoldRollOtherKey("+SC010", World.KeyPorts())
	; Under its Shift: the hook chose the +SC010 variant with Shift down.
	AssertEqual("replay:" . Format("{:X}", 0x10 | TapHoldRollHotkeyModifiers("+SC010")), World.Joined(),
		"a key whose hotkey fired after the decision is sent again at once, under the Shift its variant names")
	AssertThrows(() => TapHoldRollOtherKey("a", World.KeyPorts()), "a roll hotkey is named by its scan code")
}
Test("tap-hold roll: the key's own repeat and a key that arrives after the decision (tap-hold-roll-is-a-tap-2026-10-01)",
	_THR_OwnRepeatAndLateKey)

; « asa », Space up, then the next « a » while the tap is typed: with another
; AutoHotkey hook, SendInput falls back to SendEvent and that « a » landed
; between the Backspaces of the ASA burst, which then erased it with the space
; (« aASAASA » for « ASA ASA », 2026-11-17). The key waits for the tap's output.
; @param ResolvedByKey {Boolean} true: a key struck under Space decides the tap
;        in its own thread; false: the owner decides it when Space comes up.
_THR_KeyDuringTheTapWaits(ResolvedByKey) {
	World := _THR_World()
	Seen := Map("undecided", "")
	TapFn() {
		World.Log("space")
		Seen["undecided"] := TapHoldRollUndecided()
		; The next key's hotkey thread runs inside the tap, between its two sends.
		World.Down[0x1E] := true
		TapHoldRollOtherKey("*SC01E", World.KeyPorts())
		World.Log("burst")
	}
	Wait(KeyName, Seconds) {
		if ResolvedByKey {
			World.Down[0x10] := true
			World.Script := [(X) => X.Down.Delete(0x39)]
			TapHoldRollOtherKey("*SC010", World.KeyPorts())
		}
		return true
	}
	World.Down[0x39] := true
	Ports := Map("wait_release", Wait, "tick", () => World.Now,
		"replay", (ScanCodes) => World.Log("replay:" . _THR_Join(ScanCodes)))
	TapHoldOwnRoll("space", "SC039", 0.2, TapFn, () => (World.Log("press"), true), (Pressed) => 0, Ports)
	AssertTrue(Seen["undecided"], "a key struck while the tap is typed must be held by the roll block")
	AssertEqual(ResolvedByKey ? "space burst replay:10+1E" : "space burst replay:1E", World.Joined(),
		"the key struck during the tap must be sent again after the whole output, after the keys struck before it")
	AssertFalse(TapHoldRollUndecided(), "once the tap is out, typing is free again")
	World := _THR_World()
	TapHoldRollOtherKey("*SC01E", World.KeyPorts())
	AssertEqual("replay:1E", World.Joined(), "a key after the tap is sent again at once")
}
Test("tap-hold roll: a key struck while the owner types the tap waits for its output (asa-space-tap-interleave)",
	_THR_KeyDuringTheTapWaits.Bind(false))
Test("tap-hold roll: a key struck while a rolled key types the tap waits for its output (asa-space-tap-interleave)",
	_THR_KeyDuringTheTapWaits.Bind(true))

; Which keys follow the rule: a typing key of the shared list whose tap is itself.
_THR_Scope() {
	global TapHold, TAPHOLD_ROLL_KEYS
	Saved := TapHold
	try {
		Listed := ""
		for KeyId in ["backspace", "delete", "enter", "escape", "space", "tab"] {
			Assert(TAPHOLD_ROLL_KEYS.Has(KeyId), KeyId . " is a typing key of the shared list")
			Listed .= KeyId
		}
		AssertEqual(6, TAPHOLD_ROLL_KEYS.Count, "and no other key is")
		TapHold := Map("keys", Map(
			"space", Map("hold_modifier", "shift"),
			"enter", Map("tap_action", "enter", "hold_modifier", "ctrl"),
			"tab", Map("tap_action", "alt_tab_monitor", "hold_modifier", "alt"),
			"caps_lock", Map("tap_action", "enter", "hold_modifier", "ctrl")), "inherit_defaults", false)
		AssertTrue(TapHoldKeyRolls("space"), "Space that is itself on a tap")
		AssertTrue(TapHoldKeyRolls("enter"), "Enter tapping Enter")
		AssertFalse(TapHoldKeyRolls("tab"), "Tab tapping an action is not typed text: its hold stays immediate")
		AssertFalse(TapHoldKeyRolls("caps_lock"), "CapsLock is not a typing key")
	} finally TapHold := Saved
}
Test("tap-hold roll: only a typing key that is itself on a tap follows the order of the releases (tap-hold-roll-is-a-tap-2026-10-01)",
	_THR_Scope)

; The keys struck around a roll tap are typing: they do not cancel it, as they
; cancel the tap of a key held as a modifier. The wheel still does.
_THR_KeyboardActivityDoesNotCancelARollTap() {
	global _TH_TapHoldTrackState, TAPHOLD_CANCEL_BY_OTHER_KEY
	State := _TapHoldRollState()
	Saved := _TH_TapHoldTrackState.Has("space") ? _TH_TapHoldTrackState["space"] : 0
	Typed := Map("count", 0)
	Track(Reason) {
		_TH_TapHoldTrackState["space"] := Map("down", false, "down_at", A_TickCount, "canceled_by_activity", true,
			"canceled_by_scroll", false, "cancel_reason", Reason, "last_vk", 0, "last_sc", 0, "last_seen", 0)
	}
	try {
		Track(TAPHOLD_CANCEL_BY_OTHER_KEY)
		AssertFalse(TapHoldDispatchTap("space", () => Typed["count"] += 1), "another key cancels the tap of a key held as a modifier")
		Track(TAPHOLD_CANCEL_BY_OTHER_KEY)
		State["tapping"] := "space"
		AssertTrue(TapHoldDispatchTap("space", () => Typed["count"] += 1), "and does not cancel the tap of a typing key")
		AssertEqual(1, Typed["count"])
		Track("wheel/trackpad during hold")
		AssertFalse(TapHoldDispatchTap("space", () => Typed["count"] += 1), "the wheel makes the press something else than typing")
	} finally {
		State["tapping"] := ""
		if Saved is Map
			_TH_TapHoldTrackState["space"] := Saved
		else if _TH_TapHoldTrackState.Has("space")
			_TH_TapHoldTrackState.Delete("space")
	}
}
Test("tap-hold roll: the keys struck around a roll tap do not cancel it (tap-hold-roll-is-a-tap-2026-10-01)",
	_THR_KeyboardActivityDoesNotCancelARollTap)

; The call sites and the block of hotkeys, held by source.
_THR_Wiring() {
	Keys := A_ScriptDir . "\..\keyboard\engine\keys\"
	for KeyId, Dispatch in Map("space", "_SpaceTapOrDispatch", "enter", "_EnterDispatch", "tab", "_TabDispatch",
			"backspace", "_BackspaceDispatch", "delete", "_DeleteDispatch", "escape", "_EscapeDispatch") {
		Source := FSReadStrict(Keys . KeyId . ".ahk")
		Assert(RegExMatch(Source, 'TapHoldOwnHoldModifier\("' . KeyId . '",[^`n]*`n?[^`n]*' . Dispatch . "\)"),
			KeyId . ".ahk must own its modifier hold through TapHoldOwnHoldModifier with its tap dispatch")
		Assert(RegExMatch(Source, 'TapHoldOwnHoldLayer\("' . KeyId . '",[^`n]*' . Dispatch . "\)"),
			KeyId . ".ahk must own its layer hold through TapHoldOwnHoldLayer with its tap dispatch")
		Assert(!InStr(Source, "TapHoldOwnImmediate"), KeyId . ".ahk must not take its hold at key-down by itself")
	}
	; Space's layer hold records « Space » as the last key once the layer was
	; held; a press typed as a tap recorded its own space and must keep it.
	SpaceLayer := _DriverFuncBody("SpaceTapHoldLayer")
	TapReturnAt := InStr(SpaceLayer, 'Result.Get("decision", "") == "tap"')
	Assert(TapReturnAt > 0 and TapReturnAt < InStr(SpaceLayer, 'UpdateLastSentCharacter("Space")'),
		"a Space the roll owner typed as a tap must not be recorded as a held layer key")
	Remap := FSReadStrict(A_ScriptDir . "\..\keyboard\adapters\remap.ahk")
	RollAt := RegExMatch(Remap, "m)^#Include \S*/tap_hold/engine/roll_keys\.ahk$")
	Assert(RollAt > 0 and RollAt < RegExMatch(Remap, "m)^#Include \S*/capslock\.ahk$"),
		"the roll hotkeys must be created before every key file's own: the earliest-created eligible variant fires")
	Roll := _DriverHotkeysAsDeclared(FSReadStrict(A_ScriptDir . "\..\tap_hold\engine\roll_keys.ahk"))
	Assert(InStr(Roll, "#HotIf TapHoldRollUndecided() and not LayerEnabled`n") > 0,
		"the character keys wait only while a key is undecided, and stand down under the layer")
	NativeAt := InStr(Roll, "#HotIf TapHoldRollUndecided() and not LayerEnabled and not TapHoldKanaAltGrHeld()`n")
	Assert(NativeAt > 0, "the six native keys also stand down under the Kana AltGr")
	; The Ctrl chords too: the emulation declares them exact, and an exact chord
	; beats the wildcard (macro-ctrl-shift-v).
	for Sc in ["SC010", "SC002", "SC023", "SC035", "SC056"] {
		for Prefix in ["*", "", "+", "^", "^+"] {
			At := InStr(Roll, "`n" . Prefix . Sc . "::`n")
			Assert(At > 0 and At < NativeAt, Prefix . Sc . " must wait for the decision")
		}
	}
	; Under a held modifier the six keys are the key itself, at once (Ctrl+Tab).
	for Sc in ["SC039", "SC01C", "SC00E", "SC00F", "SC001", "SC153"] {
		for Prefix in ["", "+"]
			Assert(InStr(Roll, "`n" . Prefix . Sc . "::`n") > NativeAt, Prefix . Sc . " must wait for the decision")
		Assert(!InStr(Roll, "*" . Sc . "::"), Sc . " must stay native under a held modifier")
	}
	for Sc in ["SC148", "SC150", "SC14B", "SC14D", "SC02A", "SC01D", "SC038"]
		Assert(!InStr(Roll, Sc . "::"), Sc . " is bound by name elsewhere or is a modifier: no scan-code hotkey may shadow it")
}
Test("tap-hold roll: the six typing keys own their hold through the roll owner (tap-hold-roll-is-a-tap-2026-10-01)",
	_THR_Wiring)

; The hold itself is still the shared immediate owner's, whichever way the key
; is decided: it guards suspension, bounds every wait for the release and
; lifts what it pressed in a finally. The roll owner adds the decision and
; nothing that captures or waits unbounded.
_THR_HoldStaysTheSharedOwners() {
	Modifier := _DriverFuncBody("TapHoldOwnHoldModifier")
	Assert(InStr(Modifier, "return TapHoldOwnImmediateModifier(KeyId, KeyName, ModKey, TapThresholdSec,") > 0,
		"a key that is not a typing key takes its modifier at key-down through the shared owner")
	Assert(InStr(_DriverFuncBody("_TapHoldRollOwnModifier"), "TapHoldOwnImmediateModifier(KeyId, KeyName, ModKey, TapThresholdSec,") > 0,
		"a decided typing key hands its modifier to the same shared owner")
	Layer := _DriverFuncBody("TapHoldOwnHoldLayer")
	Assert(InStr(Layer, "return TapHoldOwnImmediateLayer(KeyId, KeyName, TapThresholdSec,") > 0,
		"a key that is not a typing key enters the layer at key-down through the shared owner")
	Assert(InStr(_DriverFuncBody("_TapHoldRollOwnLayer"), "TapHoldOwnImmediateLayer(KeyId, KeyName, TapThresholdSec,") > 0,
		"a decided typing key hands the layer to the same shared owner")
	for Name in ["TapHoldOwnRoll", "TapHoldRollOtherKey", "_TapHoldRollResolve", "TapHoldOwnHoldModifier", "TapHoldOwnHoldLayer"] {
		Body := _DriverFuncBody(Name)
		Assert(!InStr(Body, "InputHook(") and !InStr(Body, "KeyWait("),
			Name . " must neither capture input nor wait on a key by itself")
	}
	Assert(InStr(_DriverFuncBody("_TapHoldRollWaitUp"), "STUCK_MODIFIER_RELEASE_TIMEOUT_SEC") > 0,
		"the wait for a key whose tap is typed is bounded like every release wait")
}
Test("tap-hold roll: the hold of a typing key is still the shared owner's (tap-hold-roll-is-a-tap-2026-10-01)",
	_THR_HoldStaysTheSharedOwners)

; The pause lands while the owner waits for the release: whichever way the key
; resolves, the user who paused sees nothing typed and nothing held.
_THR_DecisionUnderAPause(Released) {
	World := _THR_World()
	try
		_THR_Run(World, (*) => Suspend(true), Released)
	finally
		Suspend(false)
	Text := World.Joined()
	Assert(!InStr(Text, "tap") && !InStr(Text, "press"), "a paused decision did: " . Text)
}
Test("tap-hold roll: a tap decided under a pause types nothing (tap-hold-roll-is-a-tap-2026-10-01)",
	_THR_DecisionUnderAPause.Bind(true))
Test("tap-hold roll: a hold decided under a pause presses nothing (tap-hold-roll-is-a-tap-2026-10-01)",
	_THR_DecisionUnderAPause.Bind(false))

; Suspend disarms new hotkeys, but threads already waiting inside a roll keep
; running. Their withheld physical keys must not escape as synthetic output.
_THR_PausedLateKeyDoesNotReplay() {
	WasSuspended := A_IsSuspended
	World := _THR_World()
	try {
		Suspend(true)
		TapHoldRollOtherKey("*SC010", World.KeyPorts())
		AssertEqual("", World.Joined(), "a late hotkey thread must not replay after pause")
		AssertFalse(TapHoldRollUndecided())
	} finally Suspend(WasSuspended)
}
Test("tap-hold roll: a late key respects pause (tap-hold-roll-pause)",
	_THR_PausedLateKeyDoesNotReplay)

_THR_PauseCancelsQueuedKey() {
	WasSuspended := A_IsSuspended
	World := _THR_World()
	Inside(W) {
		W.Down[0x10] := true
		W.Script := [(X) => Suspend(true), (X) => X.Down.Delete(0x10)]
		TapHoldRollOtherKey("*SC010", W.KeyPorts())
	}
	try {
		Result := _THR_Run(World, Inside, true)
		AssertEqual("", World.Joined(), "pause must emit neither the tap, the hold nor a withheld key")
		AssertEqual("", Result["decision"], "the paused press has no typing decision")
		AssertEqual(1, World.Script.Length, "pause must end the waiting thread before another poll")
		AssertFalse(TapHoldRollUndecided(), "the canceled press must release its undecided state")
		AssertFalse(TapHoldPressIsOwned("space"), "the canceled owner must release its press claim")
	} finally Suspend(WasSuspended)
}
Test("tap-hold roll: pausing cancels queued keys immediately (tap-hold-roll-pause)",
	_THR_PauseCancelsQueuedKey)

_THR_PauseDuringTapDoesNotReplay() {
	WasSuspended := A_IsSuspended
	World := _THR_World()
	Wait(KeyName, Seconds) {
		World.Down[0x10] := true
		World.Script := [(X) => X.Down.Delete(0x39)]
		TapHoldRollOtherKey("*SC010", World.KeyPorts())
		return true
	}
	try {
		World.Down[0x39] := true
		TapHoldOwnRoll("space", "SC039", 0.2,
			() => (World.Log("tap"), Suspend(true)),
			() => (World.Log("press"), true), (Pressed) => World.Log("own"),
			Map("wait_release", Wait, "tick", () => World.Now))
		AssertEqual("tap", World.Joined(), "a pause entered by the tap must stop the following replay")
		AssertFalse(TapHoldRollUndecided())
	} finally Suspend(WasSuspended)
}
Test("tap-hold roll: a tap which pauses prevents queued replay (tap-hold-roll-pause)",
	_THR_PauseDuringTapDoesNotReplay)

_THR_PauseBetweenReplayedKeys() {
	WasSuspended := A_IsSuspended
	PreviousLevel := A_SendLevel
	Sent := []
	Emit(Stroke) {
		Sent.Push(Stroke)
		Suspend(true)
	}
	try {
		_TapHoldRollReplay([0x10, 0x11], Emit)
		AssertEqual(1, Sent.Length, "a pause during the first send must stop the second queued key")
		AssertEqual("{Blind}{SC010}", Sent[1], "only the first admitted key is emitted")
		AssertEqual(PreviousLevel, A_SendLevel, "canceled replay must still restore its caller's SendLevel")
	} finally Suspend(WasSuspended)
}
Test("tap-hold roll: pause during replay cancels the remaining keys (tap-hold-roll-pause)",
	_THR_PauseBetweenReplayedKeys)

_THR_RetiredDecisionEmitsNothing() {
	_TSUH_Begin(Map(), Map())
	Paused := A_IsSuspended
	Replace(W) {
		Suspend(true)
		try AssertTrue(TapHoldReleaseSyntheticKeys())
		finally Suspend(false)
	}
	try {
		Suspend(false)
		World := _THR_World()
		Result := _THR_Run(World, Replace, false)
		AssertEqual("", World.Joined(), "A revoked undecided gesture must neither tap, acquire nor replay after resume")
		AssertFalse(Result["activated"])
		AssertFalse(Result["tap"])
		AssertFalse(TapHoldRollUndecided(), "A revoked criterion must never intercept fresh typing")
		AssertFalse(TapHoldPressIsOwned("space"))
	} finally {
		Suspend(Paused)
		_TSUH_End()
	}
}
Test("tap-hold roll: teardown during the wait cannot acquire after resume (synthetic-owner-roll)", _THR_RetiredDecisionEmitsNothing)

_THR_ReplayRetiresAcrossPauseResume() {
	_TSUH_Begin(Map(), Map())
	Paused := A_IsSuspended, Sent := []
	Send(Payload) {
		Sent.Push(Payload)
		Suspend(true)
		try AssertTrue(TapHoldReleaseSyntheticKeys())
		finally Suspend(false)
	}
	try {
		Suspend(false)
		_TapHoldRollReplay([0x10, 0x11], Send)
		AssertEqual(1, Sent.Length, "The admitted first key must not authorize another replay key after teardown and resume")
		AssertContains(Sent[1], "SC010")
	} finally {
		Suspend(Paused)
		_TSUH_End()
	}
}
Test("tap-hold roll: a replay callout cannot continue after pause and resume (synthetic-owner-roll)", _THR_ReplayRetiresAcrossPauseResume)

_THR_ExpiredModifierCannotAdoptSuccessor() {
	global _TH_SyntheticHeldKeys, _TH_OwnedModifiers
	_TSUH_Begin(Map(), Map())
	Paused := A_IsSuspended
	try {
		Suspend(false)
		A := TapHoldNewOwner(), A.KeyId := "space"
		Suspend(true)
		try AssertTrue(TapHoldReleaseSyntheticKeys())
		finally Suspend(false)
		B := TapHoldNewOwner()
		AssertTrue(TapHoldSyntheticKeyDown("LCtrl", B))
		AssertFalse(_TapHoldRollPressModifier("space", "LCtrl", A), "The roll must retain its pre-wait authority instead of adopting B's generation")
		AssertEqual(1, _TH_SyntheticHeldKeys["LCtrl"])
		AssertFalse(_TH_OwnedModifiers.Has("space"))
		AssertEqual(1, _TSUH_Count("{LCtrl Down}"))
		AssertTrue(TapHoldSyntheticKeyUp("LCtrl", B))
	} finally {
		Suspend(Paused)
		_TSUH_End()
	}
}
Test("tap-hold roll: a revoked modifier press cannot adopt a fresh acquisition (synthetic-owner-roll)", _THR_ExpiredModifierCannotAdoptSuccessor)
