; tap_hold/engine/tap_dance.ahk

; ==============================================================================
; MODULE: Tap-Holds — Tap Dance
; DESCRIPTION:
; A key that does one thing tapped once, others tapped several times, and other
; holds after some taps, up to TapDanceMaxCount() taps (loader.ahk, the shared
; [tap_dance] max_tap_count). The decision machine is the port of _shared/tap_hold/engine/tap_dance.lua, which the Linux engine runs; both
; replay _shared/tests/corpus/tap_dance/vectors.json
; (tests/meta/keyboard/tap_hold/test_corpus_tap_dance.ahk).
;
; FEATURES & RATIONALE:
; 1. The earliest unambiguous moment: a release waits for another tap only
;    while a later count has an action. A key without a tap-dance slot is never
;    eligible here (TapDanceKeyEligible), so its own hotkeys run as before, with
;    no wait.
; 2. One term, the key's tap-hold threshold (TapHoldDuration): a longer press
;    is that count's hold, a longer gap ends the dance.
; 3. Another key never waits, and is held back only when something must be typed
;    before it (TapDanceHoldsKeysBack): the taps counted before a key struck in
;    the gap, the tap of a typing key struck under. The static block of
;    roll_keys.ahk takes that key, runs TapDanceInterrupt and sends it again.
;    A chord under a Shift or a Ctrl already down goes straight through, and
;    the activity tracker tells the dance of it (TapDanceOnActivity), as of a
;    click, the wheel, a modifier and any key the block does not name.
; 4. A Shift or Ctrl key whose every hold is itself stays physical: its press
;    reaches the system (the pass-through hotkeys) and the dance only counts, so
;    Shift+key is what it was before and AltGr keeps its fake LCtrl.
; 5. What a dance presses belongs to the tap-hold ledger (TapHoldNewOwner):
;    suspend, reload and exit release it with every other synthetic key, and
;    TapDanceReleaseAll forgets the dances then. A dance whose key is down stays
;    eligible until that key comes up, whatever changed meanwhile, so its
;    release is never missed.
; 6. One event at a time (_TapDanceStep): an event that interrupts the action
;    of the previous one waits for it, so no press is judged on a half-run state.
; 7. The tap-dance hotkeys (keyboard/adapters/tap_dance_keys.ahk) are created before every key
;    file's own, so the earliest-created eligible variant is this one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\keyboard\engine\multi_tap.ahk





; =======================================
; =======================================
; ======= 1/ The tap-dance fields =======
; =======================================
; =======================================

; The fields are the loader's (TapDanceTapFields, TapDanceHoldFields in
; loader.ahk), read at run time so their include order does not matter. A
; tap dance cannot be set on AltGr, the fake LCtrl and RAlt pair on Windows,
; nor on Copilot, a Win+Shift+F23 chord: neither is one key a hotkey pair can
; count (tap_dance_keys.ahk lists the keys it can).

; Whether KeyId has a tap-dance slot in the configuration in force.
; @returns {Boolean}
TapDanceHas(TapHold, KeyId) {
	return TapHoldIsActive(TapHold, KeyId) && TapDanceEntryHasSlot(TapHold["keys"][KeyId])
}

; Whether a tap dance can be set on KeyId here (tap_dance_keys.ahk).
; @returns {Boolean}
TapDanceSupports(KeyId) => _TapDanceKeyNames().Has(KeyId)





; =======================================
; =======================================
; ======= 2/ The decision machine =======
; =======================================
; =======================================

; The pure machine of one key, ported method by method from tap_dance.lua (its
; header holds the rules). Taps and Holds map a count to its action, any
; non-empty value; a later hold equal to count 1's is the key's ordinary hold
; again. Interrupt is "hold" or "tap". Every method returns an Array of
; decisions, each Map("kind", "tap"|"hold"|"release", "count", N).
; MaxCount is the most taps a dance counts, TapDanceMaxCount() in the driver;
; AtOnce runs each tap when it is made and Early, a set of counts, those counts'
; tap at their release; LoneTapMs and TapMinMs are the longest
; press alone and the shortest press that tap.
class TapDanceMachine {
	__New(Taps, Holds, TermMs, Interrupt, MaxCount, AtOnce := false, LoneTapMs := 0, TapMinMs := 0,
			Early := Map()) {
		for Name, Value in Map("term", TermMs, "lone tap", LoneTapMs, "shortest tap", TapMinMs)
			if !(Value is Integer) || Value < 0
				throw ValueError("A tap dance needs its " . Name . " in whole ms.", -1, Value)
		if (Interrupt != "hold" && Interrupt != "tap")
			throw ValueError("A tap dance's interrupt is 'hold' or 'tap'.", -1, Interrupt)
		if !(MaxCount is Integer) || MaxCount < 2
			throw ValueError("A tap dance needs the shared maximum of taps.", -1, MaxCount)
		this.Taps := Map(), this.Holds := Map(), this.Last := 1
		for Name, Source in Map("taps", Taps, "holds", Holds) {
			for Count, Action in Source {
				if !(Count is Integer) || Count < 1 || Count > MaxCount
					throw ValueError("A tap dance counts 1 to " . MaxCount . " taps.", -1, Count)
				if !Action
					continue
				if (Name == "taps")
					this.Taps[Count] := Action
				else
					this.Holds[Count] := Action
				this.Last := Max(this.Last, Count)
			}
		}
		this.TermMs := TermMs, this.Interrupt := Interrupt, this.AtOnce := !!AtOnce
		this.LoneTapMs := LoneTapMs, this.TapMinMs := TapMinMs, this.Early := Early
		; Stage: idle, down, fired, holding, gap or spent. Alone: no other key
		; since the last key-down, DownAt.
		this.Stage := "idle", this.Count := 0, this.AtMs := 0, this.DownAt := 0, this.Alone := false
		; One counter for every run of taps of the driver (multi_tap.ahk). A term of
		; 0 ms still counts a tap made in the same millisecond.
		this.Counter := MultiTapCounter(Max(1, TermMs), MaxCount)
	}

	; Whether the shape deserves a machine: anything past the single tap and hold.
	IsDance() => this.Last > 1

	; The slot and the repetitions of a tap decision's count: a count without a
	; tap of its own types the single tap that many times, once on an at-once key.
	TapPlan(Count) => (Count > 1 && this.Taps.Has(Count)) ? [Count, 1] : [1, this.AtOnce ? 1 : Count]

	_MoreAfter(Count) {
		Later := Count + 1
		while (Later <= this.Last) {
			if this.Taps.Has(Later) || this.Holds.Has(Later)
				return true
			Later += 1
		}
		return false
	}

	_Decide(Out, Kind, Count) {
		Out.Push(Map("kind", Kind, "count", Count))
		return Out
	}

	_Rest() {
		this.Stage := "idle", this.Count := 0, this.AtMs := 0
		this.Counter.Interrupt()
	}

	; The key came up within a dance that may go on.
	_OpenGap(NowMs) {
		if this._MoreAfter(this.Count) {
			this.Stage := "gap", this.AtMs := NowMs
			this.Counter.Released(NowMs)
		} else
			this._Rest()
	}

	_FinishTap(Out, StillDown) {
		this._Decide(Out, "tap", this.Count)
		if StillDown
			this.Stage := "spent", this.AtMs := 0
		else
			this._Rest()
		return Out
	}

	; The gap ends the dance: with the taps counted, unless they already ran.
	_EndGap(Out) {
		if !this.AtOnce && !this.Early.Has(this.Count)
			return this._FinishTap(Out, false)
		this._Rest()
		return Out
	}

	; Whether the hold of the current count is the key's ordinary hold.
	_IsOrdinaryHold() => this.Holds.Has(1) && this.Holds.Has(this.Count) && this.Holds[this.Count] == this.Holds[1]

	_StartHold(Out) {
		if (this.Count > 1 && this._IsOrdinaryHold() && !this.AtOnce && !this.Early.Has(this.Count - 1))
			this._Decide(Out, "tap", this.Count - 1)
		this._Decide(Out, "hold", this.Count)
		this.Stage := "holding", this.AtMs := 0
		return Out
	}

	Down(NowMs) {
		Out := []
		if (this.Stage == "fired") {
			this.Alone := false
			return this._Decide(Out, "tap", this.Count)
		}
		if (this.Stage == "down" || this.Stage == "holding" || this.Stage == "spent")
			return Out
		; The host ticks before each event; a late press still never joins an old run.
		if (this.Stage == "gap" && NowMs >= this.Deadline())
			this._EndGap(Out)
		this.Count := this.Counter.Tap("key", NowMs)
		this.Stage := "down", this.AtMs := NowMs, this.DownAt := NowMs, this.Alone := true
		if (this.AtOnce && !this.Holds.Has(this.Count)) {
			this.Stage := "fired", this.AtMs := 0
			return this._Decide(Out, "tap", this.Count)
		}
		if (this.Count >= this.Last && !this.Holds.Has(this.Count))
			return this._FinishTap(Out, true)
		return Out
	}

	Up(NowMs) {
		Out := []
		if (this.Stage == "holding") {
			this._Decide(Out, "release", this.Count)
			if (this.Alone && this._IsOrdinaryHold() && NowMs - this.DownAt <= this.LoneTapMs)
				this._Decide(Out, "tap", 1)
			this._Rest()
			return Out
		}
		if (this.Stage == "fired" && this.Alone) {
			this._OpenGap(NowMs)
			return Out
		}
		if (this.Stage == "spent" || this.Stage == "fired") {
			this._Rest()
			return Out
		}
		if (this.Stage != "down")
			return Out
		if (this.Count == 1 && this.Holds.Has(1) && NowMs - this.DownAt < this.TapMinMs) {
			this._Rest()
			return Out
		}
		if this.AtOnce || this.Early.Has(this.Count) {
			this._Decide(Out, "tap", this.Count)
			this._OpenGap(NowMs)
			return Out
		}
		if !this._MoreAfter(this.Count)
			return this._FinishTap(Out, false)
		this._OpenGap(NowMs)
		return Out
	}

	OtherDown(NowMs) {
		Out := []
		this.Alone := false
		if (this.Stage == "gap")
			return this._EndGap(Out)
		if (this.Stage != "down")
			return Out
		if (this.Holds.Has(this.Count) && this.Interrupt == "hold")
			return this._StartHold(Out)
		return this._FinishTap(Out, true)
	}

	; The next instant Tick can decide something, or "" for none.
	Deadline() {
		if (this.Stage == "down" && this.Holds.Has(this.Count)) || this.Stage == "gap"
			return this.AtMs + this.TermMs + 1
		return ""
	}

	Tick(NowMs) {
		Out := []
		Due := this.Deadline()
		if (Due == "" || NowMs < Due)
			return Out
		if (this.Stage == "down")
			return this._StartHold(Out)
		return this._EndGap(Out)
	}

	Busy() => this.Stage != "idle"

	KeyDown() => this.Stage != "idle" && this.Stage != "gap"

	Cancel() {
		Out := []
		if (this.Stage == "holding")
			this._Decide(Out, "release", this.Count)
		this._Rest()
		return Out
	}
}





; =====================================
; =====================================
; ======= 3/ The key runtime ==========
; =====================================
; =====================================

; The dance of each key, the key whose dance is under way, the one timer, and
; the events waiting for the one being run. Reached through this accessor only.
_TapDanceState() {
	static State := Map("dances", Map(), "active", "", "timer", 0, "queue", [], "running", false)
	return State
}

; Test seams, globals holding a function so tests can stand in for the clock,
; the key state and what a dance sends: a tap's action, a hold and its end.
global _TapDanceTickNow := () => A_TickCount
global _TapDanceKeyIsUp := (Key) => KS_IsUp(Key)
; Whether a key is pressed under the one it is bound with (runtime.ahk).
global _TapDanceUnderPartner := (KeyId) => ShortcutSequencesUnderPartner(KeyId, _TapDanceKeyIsUp)
global _TapDancePressKeys := (Keys, Owner) => TapHoldSyntheticKeyDown(Keys, Owner)
global _TapDanceReleaseKeys := (Keys, Owner) => _TapHoldReleaseOwnedModifier(Keys, Owner)
global _TapDanceTapSink := _TapDanceSendTap
global _TapDancePressTouched := _TapDanceReadPressTouched

; The AHK key name each key's own tap types: the keys a dance can be set on.
_TapDanceKeyNames() {
	static Names := Map("escape", "Escape", "tab", "Tab", "caps_lock", "CapsLock", "left_shift", "LShift",
		"left_ctrl", "LCtrl", "win", "LWin", "left_alt", "LAlt", "space", "Space", "right_ctrl", "RCtrl",
		"context_menu", "AppsKey", "right_shift", "RShift", "enter", "Enter", "backspace", "BackSpace",
		"delete", "Delete")
	return Names
}

TapDanceNativeKeyName(KeyId) => _TapDanceKeyNames()[KeyId]

; Whether KeyId is itself a modifier: held with nothing configured, it still is.
_TapDanceIsModifierKey(KeyId) {
	static Modifiers := Map("left_shift", true, "right_shift", true, "left_ctrl", true, "right_ctrl", true,
		"left_alt", true, "win", true)
	return Modifiers.Has(KeyId)
}

; Whether the physical press of KeyId may reach the system: a Shift or a Ctrl,
; whose lone release opens nothing (a lone Alt or Win opens a menu).
_TapDanceMayPassThrough(KeyId) {
	static Keys := Map("left_shift", true, "right_shift", true, "left_ctrl", true, "right_ctrl", true)
	return Keys.Has(KeyId)
}

; The configuration fingerprint a key's machine was built from.
_TapDanceFingerprint(TapHold, KeyId) {
	Entry := TapHold["keys"][KeyId]
	Text := TapHoldDuration(TapHold, KeyId) . "|" . TapHoldTapMaxMs(KeyId, TapHoldDuration(TapHold, KeyId))
		. "|" . TapMinDurationMs() . "|" . TapHoldTapAction(TapHold, KeyId)
		. "|" . TapHoldHoldModifier(TapHold, KeyId) . "|" . TapHoldHoldLayer(TapHold, KeyId)
	for Fields in [TapDanceTapFields(), TapDanceHoldFields()]
		for Field in Fields
			Text .= "|" . (TapDanceSlotValue(Entry, Field))
	return Text
}

; What a hold holds: Map("mods", [AHK key names]), Map("layer", id) or
; Map("action", id), with "id", what two equal holds share.
_TapDanceHoldSpec(KeyId, Value) {
	Value := Trim(Value)
	if (Value == "nav")
		return Map("layer", Value, "id", "layer:" . Value)
	Parts := _TapHoldHoldModifierParts(Value, &Invalid)
	if (Invalid.Length == 0 && Parts.Length > 0) {
		Resolved := ResolveHoldModifierKey(Value, KeyId)
		return _TapDanceModifierSpec(Resolved is Array ? Resolved : [Resolved])
	}
	return Map("action", Value, "id", "action:" . Value)
}

_TapDanceModifierSpec(Keys) {
	Sorted := ""
	for Key in Keys
		Sorted .= (Sorted == "" ? "" : "`n") . Key
	return Map("mods", Keys, "id", "mods:" . Sort(Sorted))
}

; The key's ordinary hold, count 1's, or "": what its configuration holds, or
; the modifier it is when nothing is configured.
_TapDanceOrdinaryHold(TapHold, KeyId) {
	if (TapHoldHoldLayer(TapHold, KeyId) != "")
		return Map("layer", TapHoldHoldLayer(TapHold, KeyId), "id", "layer:" . TapHoldHoldLayer(TapHold, KeyId))
	if (TapHoldHoldModifier(TapHold, KeyId) != "")
		return _TapDanceHoldSpec(KeyId, TapHoldHoldModifier(TapHold, KeyId))
	return _TapDanceIsModifierKey(KeyId) ? _TapDanceModifierSpec([TapDanceNativeKeyName(KeyId)]) : ""
}

; Whether every hold of a dance is the key itself, so its press can stay
; physical (4. of the header).
_TapDanceHoldsOnlyItself(KeyId, HoldSlots) {
	if !_TapDanceMayPassThrough(KeyId)
		return false
	Itself := _TapDanceModifierSpec([TapDanceNativeKeyName(KeyId)])["id"]
	for , Spec in HoldSlots
		if (Spec["id"] != Itself)
			return false
	return HoldSlots.Has(1)
}

; What each count's hold does, the key's ordinary hold at 1.
_TapDanceHoldSlots(TapHold, KeyId) {
	Entry := TapHold["keys"][KeyId]
	HoldSlots := Map()
	for Index, Field in TapDanceHoldFields() {
		if (TapDanceSlotValue(Entry, Field) != "")
			HoldSlots[Index + 1] := _TapDanceHoldSpec(KeyId, TapDanceSlotValue(Entry, Field))
	}
	if IsObject(Ordinary := _TapDanceOrdinaryHold(TapHold, KeyId))
		HoldSlots[1] := Ordinary
	return HoldSlots
}

; Whether the dance of KeyId lets its physical press through. The #HotIf
; criteria ask it, so it builds no dance: that reads settings a key pressed
; while the driver starts would find missing.
_TapDancePassesThrough(TapHold, KeyId) {
	Dances := _TapDanceState()["dances"]
	return Dances.Has(KeyId) && _TapDanceIsUnderWay(Dances[KeyId]) ? Dances[KeyId]["passthrough"]
		: _TapDanceHoldsOnlyItself(KeyId, _TapDanceHoldSlots(TapHold, KeyId))
}

; The dance of KeyId for the configuration in force, built on first use. A
; dance under way is finished as it began: its key-up belongs to it.
_TapDanceFor(TapHold, KeyId) {
	Dances := _TapDanceState()["dances"]
	if Dances.Has(KeyId) && _TapDanceIsUnderWay(Dances[KeyId])
		return Dances[KeyId]
	Print := _TapDanceFingerprint(TapHold, KeyId)
	if Dances.Has(KeyId) && Dances[KeyId]["print"] == Print
		return Dances[KeyId]
	Entry := TapHold["keys"][KeyId]
	Taps := Map(1, true), Holds := Map(), TapSlots := Map(), HoldSlots := _TapDanceHoldSlots(TapHold, KeyId)
	for Index, Field in TapDanceTapFields() {
		if (TapDanceSlotValue(Entry, Field) != "")
			Taps[Index + 1] := true, TapSlots[Index + 1] := TapDanceSlotValue(Entry, Field)
	}
	for Count, Spec in HoldSlots
		Holds[Count] := Spec["id"]
	Interrupt := _TapDanceIsTypingKey(KeyId) ? "tap" : "hold"
	HeldAsModifier := Interrupt == "hold" && HoldSlots.Has(1) && HoldSlots[1].Has("mods")
	Duration := TapHoldDuration(TapHold, KeyId)
	Dance := Map("print", Print, "key", KeyId, "taps", TapSlots, "holds", HoldSlots,
		"machine", TapDanceMachine(Taps, Holds, Round(Duration * 1000), Interrupt, TapDanceMaxCount(),
			TapDanceIsAtOnce(KeyId), HeldAsModifier ? Round(TapHoldTapMaxMs(KeyId, Duration)) : 0,
			HeldAsModifier ? TapMinDurationMs() : 0,
			TapDanceEarlyTaps(_TapDanceTapActions(TapHold, KeyId, TapSlots), Holds)),
		; A modifier hold that takes the other key's press is pressed at key-down,
		; whatever its count, as the key's ordinary hold is.
		"eager", Interrupt == "hold", "passthrough", _TapDanceHoldsOnlyItself(KeyId, HoldSlots),
		"eager_down", false, "held", "", "touched", false, "lent", 0)
	Dances[KeyId] := Dance
	return Dance
}

; Whether KeyId is a typing key of the shared list. A #HotIf criterion asks, and
; one can run before the list is read.
_TapDanceIsTypingKey(KeyId) {
	global TAPHOLD_ROLL_KEYS
	return IsSet(TAPHOLD_ROLL_KEYS) && TAPHOLD_ROLL_KEYS.Has(KeyId)
}

; The action of each count's tap, the single one's at 1.
_TapDanceTapActions(TapHold, KeyId, TapSlots) {
	Actions := TapSlots.Clone()
	Actions[1] := TapHoldTapAction(TapHold, KeyId)
	return Actions
}

; Whether the key of a dance is down, or has lent its press to AltGr.
_TapDanceIsUnderWay(Dance) => Dance["machine"].KeyDown() || Dance["lent"]

; Whether the tap-dance hotkey of KeyId takes this event. A press under way is
; the dance's to the end. A new one is when the key has a slot, no layer holds
; the keyboard and, for a typing key, no modifier is held (Alt+Tab,
; Ctrl+Backspace are the key itself, as for a tap-hold key).
; @param PassThrough {Boolean} Which of the two hotkeys asks: the one that lets
;        the physical press through, or the one that takes it.
; @returns {Boolean}
TapDanceKeyEligible(KeyId, PassThrough := false) {
	global TapHold, LayerEnabled, TAPHOLD_ROLL_KEYS
	if A_IsSuspended || !IsSet(TAPHOLD_ROLL_KEYS)
		return false
	Dances := _TapDanceState()["dances"]
	if !(Dances.Has(KeyId) && _TapDanceIsUnderWay(Dances[KeyId])) {
		if LayerEnabled || !TapDanceHas(TapHold, KeyId)
			return false
		if _TapDanceIsTypingKey(KeyId) && (TapHoldRollHeldModifiers() || TapHoldKanaAltGrHeld())
			return false
	}
	return _TapDancePassesThrough(TapHold, KeyId) == PassThrough
}

; Whether the next key must wait for what the dance under way types first. A
; chord under a modifier already held, and the keys after a decided press, go
; straight through.
; @returns {Boolean}
TapDanceHoldsKeysBack() {
	Dance := _TapDanceState()["active"]
	if (Dance == "")
		return false
	Machine := Dance["machine"]
	if (Machine.Stage == "gap")
		return !Machine.AtOnce
	return Machine.Stage == "down" && !(Dance["eager_down"] && Machine.Count == 1)
}

; Runs one event: "down", "up", "other" or "tick". Events are queued and run in
; order by the first thread that posts one, so one that interrupts an action
; under way waits for it.
_TapDanceStep(Dance, Op) {
	State := _TapDanceState()
	PreviousCritical := Critical("On")
	State["queue"].Push([Dance, Op, _TapDanceTickNow.Call()])
	First := !State["running"]
	State["running"] := true
	Critical(PreviousCritical)
	if !First
		return
	Finished := false
	try {
		loop {
			PreviousCritical := Critical("On")
			if (State["queue"].Length == 0) {
				State["running"] := false
				Finished := true
			} else {
				Event := State["queue"].RemoveAt(1)
			}
			Critical(PreviousCritical)
			if Finished
				break
			_TapDanceRunEvent(Event*)
		}
	} finally {
		; An action that threw must not leave every later key unheard.
		if !Finished
			State["queue"] := [], State["running"] := false
	}
}

_TapDanceRunEvent(Dance, Op, At) {
	State := _TapDanceState()
	Machine := Dance["machine"]
	if A_IsSuspended
		return
	if (Dance["touched"] && Op != "other")
		_TapDanceRunEvent(Dance, "other", At)
	switch Op {
		case "down":
			if (State["active"] != "" && State["active"] != Dance)
				_TapDanceRunEvent(State["active"], "other", At)
			IsPress := !Machine.KeyDown()
			State["active"] := Dance
			; A press heard before the late timer types the tap that waited first, or
			; that tap would let go of the modifier this press takes.
			_TapDanceRun(Dance, Machine.Down(At))
			if (IsPress && Machine.Stage == "down" && Dance["eager"] && Dance["holds"].Has(Machine.Count)
					&& Dance["holds"][Machine.Count].Has("mods")) {
				_TapDancePressHold(Dance, Dance["holds"][Machine.Count])
				Dance["eager_down"] := true
			}
			; LCtrl struck under CapsLock or LAlt is part of their chord, and a key
			; struck under the one it is released with is part of that shortcut.
			if IsPress && (_TapDanceUnderPartner.Call(Dance["key"]) || Dance["key"] == "left_ctrl"
					&& !(_TapDanceKeyIsUp.Call("SC03A") && _TapDanceKeyIsUp.Call("SC038")))
				_TapDanceRunEvent(Dance, "other", At)
		case "up":
			if (Machine.KeyDown() && Machine.Interrupt == "hold" && _TapDancePressTouched.Call(Dance))
				_TapDanceRunEvent(Dance, "other", At)
			Decisions := Machine.Up(At)
			; Released with a later count waiting, or a brush: the modifier goes up.
			if (Decisions.Length == 0)
				_TapDanceReleaseEagerHold(Dance)
			_TapDanceRun(Dance, Decisions)
		case "other":
			Dance["touched"] := false
			_TapDanceRun(Dance, Machine.OtherDown(At))
		case "tick":
			_TapDanceRun(Dance, Machine.Tick(At))
		default:
			throw ValueError("Unknown tap-dance event.", -1, Op)
	}
	_TapDanceArmTimer()
}

; Whether another key, a click or the wheel was used during the press ending
; now: the activity tracker, then AutoHotkey's key history, which also sees the
; keys a hotkey of the driver took (TapHoldShouldCancelHeldTap).
_TapDanceReadPressTouched(Dance) {
	Machine := Dance["machine"]
	HoldKeys := Dance["holds"].Has(1) && Dance["holds"][1].Has("mods") ? Dance["holds"][1]["mods"] : []
	GuardMs := Max(250, 1.1 * Max(Machine.TermMs, Machine.LoneTapMs))
	return TapHoldShouldCancelHeldTap(Dance["key"], GuardMs, HoldKeys) != ""
}

; Runs a tap: "" is the key itself, "none" nothing. The first count goes through
; the shared tap dispatch (CapsWord, the word reset, hotstring end keys), its
; own guard left out: the machine has decided it is a tap. A later count tells
; CapsWord its own action.
_TapDanceSendTap(Dance, Slot, ActionId) {
	KeyId := Dance["key"]
	if (ActionId == "none")
		return
	if AiActionBlocked(ActionId)
		ActionId := ""
	; A pass-through press already was the key itself.
	if (ActionId == "" && Dance["passthrough"])
		return
	TapFn := ActionId == ""
		? TextPressKey.Bind(TapDanceNativeKeyName(KeyId), "Blind")
		: TapHoldInvokeAction.Bind(KeyId, ActionId)
	if (Slot == 1)
		TapHoldDispatchTap(KeyId, TapFn, true)
	else if (ActionId == "")
		TapFn.Call()
	else
		CapsWordAutoOffRunAction(ActionId, TapFn)
}

_TapDancePressHold(Dance, Spec) {
	Held := Map("mods", "", "layer", false, "owner", TapHoldNewOwner())
	Dance["held"] := Held
	if Spec.Has("mods") {
		if !Dance["passthrough"] && _TapDancePressKeys.Call(Spec["mods"], Held["owner"])
			Held["mods"] := Spec["mods"]
	} else if Spec.Has("layer") {
		Held["layer"] := ActivateLayer(Held["owner"])
	}
}

_TapDanceReleaseHold(Dance) {
	Held := Dance["held"]
	Dance["held"] := ""
	if (Held == "")
		return
	if (Held["mods"] != "")
		_TapDanceReleaseKeys.Call(Held["mods"], Held["owner"])
	if Held["layer"]
		DisableLayer(Held["owner"])
}

; Lets go of a modifier taken at key-down whose press turned out a tap.
_TapDanceReleaseEagerHold(Dance) {
	if !Dance["eager_down"]
		return
	Dance["eager_down"] := false
	_TapDanceReleaseHold(Dance)
}

; Runs a machine's decisions, in order.
_TapDanceRun(Dance, Decisions) {
	global TapHold
	for Decision in Decisions {
		Count := Decision["count"]
		switch Decision["kind"] {
			case "tap":
				_TapDanceReleaseEagerHold(Dance)
				Plan := Dance["machine"].TapPlan(Count)
				ActionId := Plan[1] == 1 ? TapHoldTapAction(TapHold, Dance["key"]) : Dance["taps"][Plan[1]]
				Loop Plan[2]
					_TapDanceTapSink.Call(Dance, Plan[1], ActionId)
			case "hold":
				if Dance["eager_down"] {
					Dance["eager_down"] := false
				} else if Dance["holds"][Count].Has("action") {
					_TapDanceTapSink.Call(Dance, Count, Dance["holds"][Count]["action"])
				} else {
					_TapDancePressHold(Dance, Dance["holds"][Count])
				}
			case "release":
				_TapDanceReleaseHold(Dance)
		}
	}
}

; Arms the one timer at the active machine's deadline, or clears it.
_TapDanceArmTimer() {
	State := _TapDanceState()
	Dance := State["active"]
	if (Dance != "" && !Dance["machine"].Busy())
		State["active"] := Dance := ""
	Due := Dance == "" ? "" : Dance["machine"].Deadline()
	if State["timer"]
		TimerCancel(State["timer"])
	State["timer"] := Due == "" ? 0 : TimerAfter(Max(1, Due - _TapDanceTickNow.Call()) / 1000, _TapDanceTick)
}

_TapDanceTick() {
	State := _TapDanceState()
	State["timer"] := 0
	if (State["active"] != "")
		_TapDanceStep(State["active"], "tick")
}

; The tap-dance key goes down (its hotkeys, keyboard/adapters/tap_dance_keys.ahk).
TapDanceKeyDown(KeyId) {
	global TapHold
	Dance := _TapDanceFor(TapHold, KeyId)
	if Dance["lent"]
		return
	if (KeyId == "left_ctrl" && !Dance["machine"].KeyDown())
		_TH_TakeAltGrPress("left_ctrl") ; a mark an unfinished press left
	_TapDanceStep(Dance, "down")
}

; The tap-dance key comes up.
TapDanceKeyUp(KeyId) {
	Dances := _TapDanceState()["dances"]
	if !Dances.Has(KeyId)
		return
	Dance := Dances[KeyId]
	if Dance["lent"] {
		Owner := Dance["lent"]
		Dance["lent"] := 0
		if IsObject(Owner)
			TapHoldSyntheticKeyUp("LCtrl", Owner)
	} else {
		_TapDanceStep(Dance, "up")
	}
	if (KeyId == "left_ctrl")
		TapHoldRecordLCtrlPress()
}

; Another key goes down while a dance is under way: its decisions run first.
TapDanceInterrupt() {
	Dance := _TapDanceState()["active"]
	if (Dance != "")
		_TapDanceStep(Dance, "other")
}

; The keys the dance of a key holds down now, for an action that must run
; without them (_KeyCombinationRunTap).
; @param KeyId {String} Canonical tap-hold key id.
; @returns {Array} AutoHotkey key names, empty when it holds none.
TapDanceHeldKeys(KeyId) {
	Dances := _TapDanceState()["dances"]
	Held := Dances.Has(KeyId) ? Dances[KeyId]["held"] : ""
	return (Held is Map && Held["mods"] is Array) ? Held["mods"].Clone() : []
}

; Something was used while a dance is under way: a key that reached the system,
; a click, the wheel, or a key whose own tap-hold took it. Marked at once, and
; judged in a thread of its own, never in the hook callback that saw it.
; @param KeyId {String} The tap-hold key id of that key, "" for anything else.
TapDanceOnActivity(KeyId := "") {
	Dance := _TapDanceState()["active"]
	if (Dance == "" || KeyId == Dance["key"] || !Dance["machine"].Busy())
		return
	Dance["touched"] := true
	TimerAfter(0.001, _TapDanceJudgeActivity.Bind(Dance))
}

_TapDanceJudgeActivity(Dance) {
	; A later event of the dance may have judged it already.
	if Dance["touched"]
		_TapDanceStep(Dance, "other")
}

; Another tap-hold key was struck and its hotkey took it, so no hook sees it:
; what the dance types goes before that key's own hold.
TapDanceOnSuppressedKey(KeyId) {
	if TapDanceHoldsKeysBack()
		TapDanceInterrupt()
	else
		TapDanceOnActivity(KeyId)
}

; The left_ctrl press under way turned out to be AltGr's fake LCtrl: the taps
; counted before it run, what the dance pressed goes up, and AltGr gets an
; LCtrl of its own when the dance had taken the physical one.
; @param AsAltGr {Boolean} True when the AltGr key is AltGr.
; @returns {Boolean} True when a dance held that press.
TapDanceLendLCtrlToAltGr(AsAltGr) {
	Dances := _TapDanceState()["dances"]
	if !Dances.Has("left_ctrl") || !Dances["left_ctrl"]["machine"].KeyDown()
		return false
	Dance := Dances["left_ctrl"]
	if Dance["passthrough"] {
		TapDanceOnActivity("alt_gr")
		return true
	}
	_TapDanceStep(Dance, "other")
	Dance["machine"].Cancel()
	Dance["eager_down"] := false
	_TapDanceReleaseHold(Dance)
	Owner := TapHoldNewOwner()
	Lent := Owner
	if !AsAltGr || !TapHoldSyntheticKeyDown("LCtrl", Owner)
		Lent := true
	Dance["lent"] := Lent
	return true
}

; Forgets every dance: suspend, reload, exit. The ledger has released or is
; releasing what they pressed (TapHoldReleaseSyntheticKeys calls this), so
; nothing is sent here.
TapDanceReleaseAll() {
	State := _TapDanceState()
	for , Dance in State["dances"] {
		Dance["machine"].Cancel()
		Dance["eager_down"] := false, Dance["held"] := "", Dance["touched"] := false, Dance["lent"] := 0
	}
	if State["timer"]
		TimerCancel(State["timer"])
	State["timer"] := 0, State["active"] := "", State["queue"] := []
}
