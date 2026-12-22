; tap_hold/engine/tap_dance.ahk

; ==============================================================================
; MODULE: Tap-Holds — Tap Dance
; DESCRIPTION:
; A key that does one thing tapped once, others tapped several times, and other
; holds after some taps, up to TapDanceMaxCount() taps (loader.ahk, the shared
; [tap_dance] max_tap_count). The decision machine is the port of _shared/tap_hold/engine/tap_dance.lua, which the Linux engine runs; both
; replay _shared/tests/corpus/tap_dance/vectors.json
; (tests/meta/corpus/test_corpus_tap_dance.ahk).
;
; FEATURES & RATIONALE:
; 1. The earliest unambiguous moment: a release waits for another tap only
;    while a later count has an action; the last count without a hold fires
;    at its key-down. A key without a tap-dance slot is never eligible here
;    (TapDanceKeyEligible), so its own hotkeys run as before, with no wait.
; 2. One term, the key's tap-hold threshold (TapHoldDuration): a longer press
;    is that count's hold, a longer gap ends the dance.
; 3. Another key never waits. While a dance is busy, the static block of
;    roll_keys.ahk takes the character keys (TapHoldRollUndecided), runs
;    TapDanceInterrupt and sends the key again: struck in the gap, the counted
;    taps are typed first; struck under the key, a typing key types its tap and
;    any other key takes its hold.
; 4. The tap-dance hotkeys (tap_dance_keys.ahk) are created before every key
;    file's own, so the earliest-created eligible variant is this one.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ The tap-dance fields =======
; ======================================
; ======================================

; The fields are the loader's (TapDanceTapFields, TapDanceHoldFields in
; loader.ahk), read at run time so their include order does not matter. A
; tap dance cannot be set on AltGr, the fake LCtrl and RAlt pair on Windows,
; nor on Copilot, a Win+Shift+F23 chord: neither is one key a hotkey pair can
; count (tap_dance_keys.ahk lists the keys it can).

; Whether a tap-dance slot field holds a slot: a non-empty string.
_TapDanceSlot(Entry, Field) {
	return Entry.Has(Field) && Entry[Field] is String && Trim(Entry[Field]) != ""
}

; Whether KeyId has a tap-dance slot in the loaded configuration.
; @returns {Boolean}
TapDanceHas(TapHold, KeyId) {
	if !TapHoldIsActive(TapHold, KeyId)
		return false
	Entry := TapHold["keys"][KeyId]
	for _, Field in TapDanceTapFields()
		if _TapDanceSlot(Entry, Field)
			return true
	for _, Field in TapDanceHoldFields()
		if _TapDanceSlot(Entry, Field)
			return true
	return false
}





; =====================================
; =====================================
; ======= 2/ The decision machine =====
; =====================================
; =====================================

; The pure machine of one key, ported method by method from tap_dance.lua (its
; header holds the rules). Taps and Holds map a count to its action, any
; non-empty value; a later hold equal to count 1's is the key's ordinary hold
; again. Interrupt is "hold" or "tap". Every method returns an Array of
; decisions, each Map("kind", "tap"|"hold"|"release", "count", N).
; MaxCount is the most taps a dance counts, TapDanceMaxCount() in the driver;
; AtOnce runs each tap when it is made; LoneTapMs and TapMinMs are the longest
; press alone and the shortest press that tap.
class TapDanceMachine {
	__New(Taps, Holds, TermMs, Interrupt, MaxCount, AtOnce := false, LoneTapMs := 0, TapMinMs := 0) {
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
		this.LoneTapMs := LoneTapMs, this.TapMinMs := TapMinMs
		; Phase: idle, down, fired, holding, gap or spent. Alone: no other key
		; since the last key-down, DownAt.
		this.Phase := "idle", this.Count := 0, this.AtMs := 0, this.DownAt := 0, this.Alone := false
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
		this.Phase := "idle", this.Count := 0, this.AtMs := 0
	}

	; The key came up within a dance that may go on.
	_OpenGap(NowMs) {
		if this._MoreAfter(this.Count)
			this.Phase := "gap", this.AtMs := NowMs
		else
			this._Rest()
	}

	_FinishTap(Out, StillDown) {
		this._Decide(Out, "tap", this.Count)
		if StillDown
			this.Phase := "spent", this.AtMs := 0
		else
			this._Rest()
		return Out
	}

	; The gap ends the dance: with the taps counted, unless they already ran.
	_EndGap(Out) {
		if !this.AtOnce
			return this._FinishTap(Out, false)
		this._Rest()
		return Out
	}

	; Whether the hold of the current count is the key's ordinary hold.
	_IsOrdinaryHold() => this.Holds.Has(1) && this.Holds.Has(this.Count) && this.Holds[this.Count] == this.Holds[1]

	_StartHold(Out) {
		if (this.Count > 1 && this._IsOrdinaryHold() && !this.AtOnce)
			this._Decide(Out, "tap", this.Count - 1)
		this._Decide(Out, "hold", this.Count)
		this.Phase := "holding", this.AtMs := 0
		return Out
	}

	Down(NowMs) {
		Out := []
		if (this.Phase == "fired") {
			this.Alone := false
			return this._Decide(Out, "tap", this.Count)
		}
		if (this.Phase == "down" || this.Phase == "holding" || this.Phase == "spent")
			return Out
		this.Count := this.Phase == "gap" ? this.Count + 1 : 1
		this.Phase := "down", this.AtMs := NowMs, this.DownAt := NowMs, this.Alone := true
		if (this.AtOnce && !this.Holds.Has(this.Count)) {
			this.Phase := "fired", this.AtMs := 0
			return this._Decide(Out, "tap", this.Count)
		}
		if (this.Count >= this.Last && !this.Holds.Has(this.Count))
			return this._FinishTap(Out, true)
		return Out
	}

	Up(NowMs) {
		Out := []
		if (this.Phase == "holding") {
			this._Decide(Out, "release", this.Count)
			if (this.Alone && this._IsOrdinaryHold() && NowMs - this.DownAt <= this.LoneTapMs)
				this._Decide(Out, "tap", 1)
			this._Rest()
			return Out
		}
		if (this.Phase == "fired" && this.Alone) {
			this._OpenGap(NowMs)
			return Out
		}
		if (this.Phase == "spent" || this.Phase == "fired") {
			this._Rest()
			return Out
		}
		if (this.Phase != "down")
			return Out
		if (this.Count == 1 && this.Holds.Has(1) && NowMs - this.DownAt < this.TapMinMs) {
			this._Rest()
			return Out
		}
		if this.AtOnce {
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
		if (this.Phase == "gap")
			return this._EndGap(Out)
		if (this.Phase != "down")
			return Out
		if (this.Holds.Has(this.Count) && this.Interrupt == "hold")
			return this._StartHold(Out)
		return this._FinishTap(Out, true)
	}

	; The next instant Tick can decide something, or "" for none.
	Deadline() {
		if (this.Phase == "down" && this.Holds.Has(this.Count)) || this.Phase == "gap"
			return this.AtMs + this.TermMs + 1
		return ""
	}

	Tick(NowMs) {
		Out := []
		Due := this.Deadline()
		if (Due == "" || NowMs < Due)
			return Out
		if (this.Phase == "down")
			return this._StartHold(Out)
		return this._EndGap(Out)
	}

	Busy() => this.Phase != "idle"

	KeyDown() => this.Phase != "idle" && this.Phase != "gap"

	Cancel() {
		Out := []
		if (this.Phase == "holding")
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

; The dance of each key, rebuilt when its configuration changes, and the key
; whose dance is under way. Reached through this accessor only.
_TapDanceState() {
	static State := Map("dances", Map(), "active", "", "timer", 0)
	return State
}

; The configuration fingerprint a key's machine was built from.
_TapDanceFingerprint(TapHold, KeyId) {
	Entry := TapHold["keys"][KeyId]
	Text := TapHoldDuration(TapHold, KeyId) . "|" . TapHoldTapAction(TapHold, KeyId)
		. "|" . TapHoldHoldModifier(TapHold, KeyId) . "|" . TapHoldHoldLayer(TapHold, KeyId)
	for _, Field in TapDanceTapFields()
		Text .= "|" . (_TapDanceSlot(Entry, Field) ? Entry[Field] : "")
	for _, Field in TapDanceHoldFields()
		Text .= "|" . (_TapDanceSlot(Entry, Field) ? Entry[Field] : "")
	return Text
}

; What a tap-dance hold holds: Map("mods", [AHK key names]), Map("layer", id)
; or Map("action", id).
_TapDanceHoldSpec(KeyId, Value) {
	Value := Trim(Value)
	if (Value == "nav")
		return Map("layer", Value)
	Parts := _TapHoldHoldModifierParts(Value, &Invalid)
	if (Invalid.Length == 0 && Parts.Length > 0) {
		Resolved := ResolveHoldModifierKey(Value, KeyId)
		return Map("mods", Resolved is Array ? Resolved : [Resolved])
	}
	return Map("action", Value)
}

; The dance of KeyId for the configuration in force, built on first use.
_TapDanceFor(TapHold, KeyId) {
	global TAPHOLD_ROLL_KEYS
	State := _TapDanceState()
	Print := _TapDanceFingerprint(TapHold, KeyId)
	if State["dances"].Has(KeyId) && State["dances"][KeyId]["print"] == Print
		return State["dances"][KeyId]
	Entry := TapHold["keys"][KeyId]
	Taps := Map(1, true), Holds := Map(), TapSlots := Map(), HoldSlots := Map()
	for Index, Field in TapDanceTapFields() {
		if _TapDanceSlot(Entry, Field)
			Taps[Index + 1] := true, TapSlots[Index + 1] := Trim(Entry[Field])
	}
	for Index, Field in TapDanceHoldFields() {
		if _TapDanceSlot(Entry, Field)
			Holds[Index + 1] := true, HoldSlots[Index + 1] := _TapDanceHoldSpec(KeyId, Entry[Field])
	}
	if (TapHoldHoldLayer(TapHold, KeyId) != "")
		Holds[1] := true, HoldSlots[1] := Map("layer", TapHoldHoldLayer(TapHold, KeyId))
	else if (TapHoldHoldModifier(TapHold, KeyId) != "")
		Holds[1] := true, HoldSlots[1] := _TapDanceHoldSpec(KeyId, TapHoldHoldModifier(TapHold, KeyId))
	Interrupt := TAPHOLD_ROLL_KEYS.Has(KeyId) ? "tap" : "hold"
	TermMs := Round(TapHoldDuration(TapHold, KeyId) * 1000)
	Dance := Map("print", Print, "key", KeyId, "taps", TapSlots, "holds", HoldSlots,
		"machine", TapDanceMachine(Taps, Holds, TermMs, Interrupt, TapDanceMaxCount()),
		"eager", Interrupt == "hold" && HoldSlots.Has(1) && HoldSlots[1].Has("mods"),
		"eager_down", false, "held", "")
	State["dances"][KeyId] := Dance
	return Dance
}

; Whether the tap-dance hotkey of KeyId takes this event: the key has a slot,
; and the navigation layer is off unless this very dance is under way.
; @returns {Boolean}
TapDanceKeyEligible(KeyId) {
	global TapHold, LayerEnabled
	if A_IsSuspended || !TapDanceHas(TapHold, KeyId)
		return false
	State := _TapDanceState()
	if State["dances"].Has(KeyId) && State["dances"][KeyId]["machine"].KeyDown()
		return true
	return !LayerEnabled
}

; Whether a dance is under way: the keys struck now interrupt it.
; @returns {Boolean}
TapDanceBusy() {
	Active := _TapDanceState()["active"]
	return Active != "" && Active["machine"].Busy()
}

; Runs one tap action of a dance key: "" types the key itself, "none" nothing.
_TapDanceRunTap(KeyId, ActionId) {
	if (ActionId == "none")
		return
	if (ActionId == "") {
		TextPressKey(TapDanceNativeKeyName(KeyId), "Blind")
		return
	}
	TapHoldInvokeAction(KeyId, ActionId)
}

; The AHK key name a key's own tap types.
TapDanceNativeKeyName(KeyId) {
	static Names := Map("escape", "Escape", "tab", "Tab", "caps_lock", "CapsLock", "left_shift", "LShift",
		"left_ctrl", "LCtrl", "win", "LWin", "left_alt", "LAlt", "space", "Space", "right_ctrl", "RCtrl",
		"context_menu", "AppsKey", "right_shift", "RShift", "enter", "Enter", "backspace", "BackSpace",
		"delete", "Delete")
	return Names[KeyId]
}

_TapDancePressHold(Dance, Spec) {
	Held := Map("mods", [], "layer", false)
	if Spec.Has("mods") {
		for _, ModKey in Spec["mods"] {
			SendEvent("{Blind}{" . ModKey . " down}")
			Held["mods"].Push(ModKey)
		}
	}
	if Spec.Has("layer")
		Held["layer"] := ActivateLayer()
	Dance["held"] := Held
}

_TapDanceReleaseHold(Dance) {
	Held := Dance["held"]
	if (Held == "")
		return
	Dance["held"] := ""
	Index := Held["mods"].Length
	while (Index >= 1) {
		SendEvent("{Blind}{" . Held["mods"][Index] . " up}")
		Index -= 1
	}
	if Held["layer"]
		DisableLayer()
}

; Runs a machine's decisions.
_TapDanceRun(Dance, Decisions) {
	global TapHold
	for _, Decision in Decisions {
		Kind := Decision["kind"], Count := Decision["count"]
		if (Kind == "tap") {
			if Dance["eager_down"] {
				Dance["eager_down"] := false
				_TapDanceReleaseHold(Dance)
			}
			Plan := Dance["machine"].TapPlan(Count)
			ActionId := Plan[1] == 1 ? TapHoldTapAction(TapHold, Dance["key"]) : Dance["taps"][Plan[1]]
			Loop Plan[2]
				_TapDanceRunTap(Dance["key"], ActionId)
		} else if (Kind == "hold") {
			if Dance["eager_down"] {
				Dance["eager_down"] := false
				continue
			}
			Spec := Dance["holds"][Count]
			if Spec.Has("action")
				TapHoldInvokeAction(Dance["key"], Spec["action"])
			else
				_TapDancePressHold(Dance, Spec)
		} else {
			_TapDanceReleaseHold(Dance)
		}
	}
	_TapDanceArmTimer(Dance)
}

; Arms the one timer at the machine's deadline, or clears it.
_TapDanceArmTimer(Dance) {
	State := _TapDanceState()
	if State["timer"]
		SetTimer(State["timer"], 0), State["timer"] := 0
	Due := Dance["machine"].Deadline()
	if !Dance["machine"].Busy() && State["active"] == Dance
		State["active"] := ""
	if (Due == "")
		return
	State["timer"] := _TapDanceTick
	SetTimer(_TapDanceTick, -Max(1, Due - A_TickCount))
}

_TapDanceTick() {
	State := _TapDanceState()
	State["timer"] := 0
	Active := State["active"]
	if (Active == "" || A_IsSuspended)
		return
	_TapDanceRun(Active, Active["machine"].Tick(A_TickCount))
}

; The tap-dance key goes down (its hotkey, tap_dance_keys.ahk).
TapDanceKeyDown(KeyId) {
	global TapHold
	State := _TapDanceState()
	Dance := _TapDanceFor(TapHold, KeyId)
	if (State["active"] != "" && State["active"] != Dance)
		TapDanceInterrupt()
	State["active"] := Dance
	Machine := Dance["machine"]
	Decisions := Machine.Down(A_TickCount)
	if (Dance["eager"] && Machine.Phase == "down" && Machine.Count == 1) {
		_TapDancePressHold(Dance, Dance["holds"][1])
		Dance["eager_down"] := true
	}
	_TapDanceRun(Dance, Decisions)
}

; The tap-dance key comes up.
TapDanceKeyUp(KeyId) {
	global TapHold
	Dance := _TapDanceFor(TapHold, KeyId)
	Machine := Dance["machine"]
	Decisions := Machine.Up(A_TickCount)
	if (Dance["eager_down"] && Machine.Phase == "gap") {
		Dance["eager_down"] := false
		_TapDanceReleaseHold(Dance)
	}
	_TapDanceRun(Dance, Decisions)
}

; Another key goes down while a dance is under way: its decisions run first.
TapDanceInterrupt() {
	Active := _TapDanceState()["active"]
	if (Active == "")
		return
	_TapDanceRun(Active, Active["machine"].OtherDown(A_TickCount))
}

; Forgets every dance (suspension, reload): a hold under way goes up.
TapDanceReleaseAll() {
	State := _TapDanceState()
	for _, Dance in State["dances"] {
		Dance["machine"].Cancel()
		Dance["eager_down"] := false
		_TapDanceReleaseHold(Dance)
	}
	if State["timer"]
		SetTimer(State["timer"], 0), State["timer"] := 0
	State["active"] := ""
}
