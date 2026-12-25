; tap_hold/engine/home_row.ahk

; ==============================================================================
; MODULE: Home Row Modifiers — The Decision Machine
; DESCRIPTION:
; The port of _shared/tap_hold/engine/home_row.lua, method by method; its header
; holds the rules. Every key event goes in with its time; the same events leave,
; in the same order, with the modifiers between them. Both replay
; _shared/tests/corpus/home_row/vectors.json
; (tests/meta/keyboard/tap_hold/test_corpus_home_row.ahk).
;
; FEATURES & RATIONALE:
; 1. Pure: no timer, no Send, no log. home_row_keys.ahk gives it the keyboard.
; 2. Its caller runs one event at a time (HomeRowPost): what it emits may yield,
;    and an event that arrived meanwhile waits its turn there.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Construction =======
; ===============================
; ===============================

; Settings: Map("keys", Map(key, modifier), "hands", Map(key, "left"|"right"),
; "flow", Map(key, true), "modifiers", Map(key, true), "one_shot", Map(key,
; true), "escape", key, "tap_hold", Boolean, "opposite_hand", Boolean,
; "hold_ms", "prior_idle_ms", "quick_tap_ms", "lone_tap_ms", Integers).
; Host: an object with Emit(Kind, Name, Value, Detail), LayerActive(),
; ModifierHeld() and Trace(Key, Became, Why, WaitedMs).
class HomeRowMachine {
	; The values of a key event.
	static UP := 0
	static DOWN := 1
	static REPEAT := 2

	__New(Settings, Host) {
		for Name in ["keys", "hands", "flow", "modifiers", "one_shot"]
			if !(Settings.Get(Name, "") is Map)
				throw ValueError("Home row modifiers need the table " . Name . ".", -1)
		for Name in ["hold_ms", "prior_idle_ms", "quick_tap_ms", "lone_tap_ms"]
			if !IsInteger(Settings.Get(Name, "")) || Settings[Name] < 0
				throw ValueError("Home row modifiers need " . Name . " in whole ms.", -1)
		this.Set := Settings
		this.Host := Host
		this.Queue := []       ; the undecided key-down, then every event since
		this.Down := Map()     ; key -> true, each key the hand holds
		this.Role := Map()     ; key -> what it became, while it is down
		this.Holds := []       ; the keys down as modifiers, oldest first
		this.Refs := Map()     ; modifier -> how many holders keep it down
		this.Armed := []       ; the one-shot modifiers waiting for a key, in order
		this.Wrapped := ""     ; the key an armed modifier was spent on, until it is up
		this.LastFlow := ""    ; when the last key of typed text went down
		this.LastTap := Map()  ; home row key -> when it was last released as a letter
		this.Flushing := false
	}





	; =========================
	; =========================
	; ======= 2/ Output =======
	; =========================
	; =========================

	_Press(Modifier) {
		this.Refs[Modifier] := this.Refs.Get(Modifier, 0) + 1
		if (this.Refs[Modifier] == 1)
			this.Host.Emit("modifier", Modifier, HomeRowMachine.DOWN, false)
	}

	_Release(Modifier, Unused := false) {
		Count := this.Refs.Get(Modifier, 0) - 1
		if (Count > 0) {
			this.Refs[Modifier] := Count
			return
		}
		if this.Refs.Has(Modifier)
			this.Refs.Delete(Modifier)
		if (Count == 0)
			this.Host.Emit("modifier", Modifier, HomeRowMachine.UP, Unused)
	}

	; Takes back the modifiers a one-shot put around a key.
	_Unwrap() {
		Wrapped := this.Wrapped
		if (Wrapped == "")
			return
		this.Wrapped := ""
		Loop Wrapped["modifiers"].Length
			this._Release(Wrapped["modifiers"][Wrapped["modifiers"].Length - A_Index + 1])
	}

	; Takes back the modifiers held by Hand, or by both without one: a letter of it
	; goes out. The ones nothing used were letters after all, in their order.
	_RetireHand(Hand, At) {
		Kept := [], Unused := []
		for Entry in this.Holds {
			if (Entry["role"] == "hold" && (Hand == "" || this.Set["hands"].Get(Entry["key"], "") == Hand)) {
				this._Release(Entry["modifier"], !Entry["used"])
				this.Role[Entry["key"]] := "swallowed"
				if !Entry["used"]
					Unused.Push(Entry)
			} else {
				Kept.Push(Entry)
			}
		}
		this.Holds := Kept
		for Entry in Unused {
			this.Host.Emit("key", Entry["key"], HomeRowMachine.DOWN, Entry["ref"])
			this.Host.Emit("key", Entry["key"], HomeRowMachine.UP, Entry["ref"])
			this.LastFlow := At
		}
	}

	; Sends a key down as itself, under whatever modifiers are for it.
	_Strike(Event) {
		Key := Event["key"], Set := this.Set
		if Set["modifiers"].Has(Key) {
			this.Host.Emit("key", Key, HomeRowMachine.DOWN, Event["ref"])
			return
		}
		if (Key == Set["escape"] && this.Armed.Length > 0) {
			this.Armed := [], this.Role[Key] := "swallowed"
			return
		}
		Hand := Set["hands"].Get(Key, "")
		if (Set["opposite_hand"] && Hand != "" && this.Holds.Length > 0)
			this._RetireHand(Hand, Event["at"])
		this._Unwrap()
		for Entry in this.Holds
			Entry["used"] := true
		if (this.Armed.Length > 0) {
			this.Wrapped := Map("key", Key, "modifiers", this.Armed), this.Armed := []
			for Modifier in this.Wrapped["modifiers"]
				this._Press(Modifier)
		}
		; A shortcut's key is no typing: the next letter may be a modifier again.
		if (Set["flow"].Has(Key) && this.Refs.Count == 0 && !this.Host.LayerActive())
			this.LastFlow := Event["at"]
		this.Host.Emit("key", Key, HomeRowMachine.DOWN, Event["ref"])
	}





	; ============================
	; ============================
	; ======= 3/ Decisions =======
	; ============================
	; ============================

	_Within(At, Since, TermMs) => Since != "" && At - Since < TermMs

	; Whether a hand other than the key's holds a modifier: the key is then what the
	; modifier is for.
	_OtherHandHolds(Key) {
		if !this.Set["opposite_hand"]
			return false
		for Entry in this.Holds
			if (Entry["role"] == "hold"
					&& this.Set["hands"].Get(Entry["key"], "") != this.Set["hands"].Get(Key, ""))
				return true
		return false
	}

	; Why a home row key going down is a letter at once, "" when it must wait.
	_LetterAtOnce(Event) {
		Key := Event["key"], At := Event["at"]
		if (this.Refs.Count == 0 && this.Host.ModifierHeld())
			return "modifier_held"
		if this._OtherHandHolds(Key)
			return "shortcut"
		if (this.Armed.Length > 0)
			return "one_shot"
		if this._Within(At, this.LastTap.Get(Key, ""), this.Set["quick_tap_ms"])
			return "quick_tap"
		if this._Within(At, this.LastFlow, this.Set["prior_idle_ms"])
			return "typing"
		return ""
	}

	; What one later event says of the key that waits: [role, why], or "".
	; Struck holds the keys struck since, updated.
	_DecideBy(Head, Event, Struck) {
		Key := Event["key"], Hands := this.Set["hands"]
		SameHand := this.Set["opposite_hand"] && Hands.Has(Key) && Hands[Key] == Hands.Get(Head["key"], "")
		if (Event["value"] == HomeRowMachine.UP) {
			if (Key == Head["key"])
				return ["letter", "released_first"]
			if !Struck.Has(Key)
				return ""
			return SameHand ? ["letter", "same_hand"] : ["modifier", "nested"]
		}
		if this.Set["modifiers"].Has(Key)
			return ""
		; Another home row key of the hand may be a second modifier.
		if (SameHand && !this.Set["keys"].Has(Key))
			return ["letter", "same_hand"]
		Struck[Key] := true
		return ""
	}

	; What the queue says of its first key: [role, why], or "" to wait on.
	_Decide(Now) {
		Head := this.Queue[1], Struck := Map()
		for Index, Event in this.Queue {
			Decision := Index == 1 ? "" : this._DecideBy(Head, Event, Struck)
			if (Decision != "")
				return Decision
		}
		if (Now - Head["at"] >= this.Set["hold_ms"])
			return ["modifier", "delay"]
		return this.Flushing ? ["letter", "stopped"] : ""
	}

	; Starts a one-shot: a real modifier while it is held, armed when it is not used.
	_StartOneShot(Event) {
		Modifier := this.Set["keys"][Event["key"]], Kept := [], Cancels := false
		for Armed in this.Armed {
			if (Armed == Modifier)
				Cancels := true
			else
				Kept.Push(Armed)
		}
		this.Armed := Kept
		this.Role[Event["key"]] := "one_shot"
		this.Holds.Push(Map("key", Event["key"], "modifier", Modifier, "role", "one_shot", "at", Event["at"],
			"used", false, "cancels", Cancels, "ref", Event["ref"]))
		this._Press(Modifier)
		this.Host.Trace(Event["key"], "modifier", Cancels ? "one_shot_cancel" : "one_shot", 0)
	}

	_GoDown(Event) {
		Key := Event["key"]
		if (this.Set["keys"].Has(Key) && !this.Flushing) {
			if this.Host.LayerActive() {
				if this.Set["one_shot"].Has(Key) {
					this._StartOneShot(Event)
					return
				}
			} else if this.Set["tap_hold"] {
				Why := this._LetterAtOnce(Event)
				if (Why == "") {
					this.Queue.Push(Event)
					return
				}
				this.Host.Trace(Key, "letter", Why, 0)
			}
		}
		this._Strike(Event)
	}

	; Ends a key down as a modifier.
	_EndHold(Event) {
		for Index, Entry in this.Holds {
			if (Entry["key"] != Event["key"])
				continue
			if (Entry["role"] == "hold" && !Entry["used"] && Event["at"] - Entry["at"] <= this.Set["lone_tap_ms"]) {
				; A letter after all, never typed under the hand's other modifiers.
				this._RetireHand(this.Set["opposite_hand"] ? this.Set["hands"].Get(Entry["key"], "") : "", Event["at"])
				this.Role.Delete(Entry["key"])
				return
			}
			this.Holds.RemoveAt(Index)
			this._Release(Entry["modifier"], !Entry["used"])
			if (Entry["role"] == "one_shot" && !Entry["used"] && !Entry["cancels"])
				this.Armed.Push(Entry["modifier"])
			return
		}
	}

	_GoUp(Event) {
		Key := Event["key"]
		Role := this.Role.Get(Key, "")
		if (Role != "")
			this.Role.Delete(Key)
		if (Role == "hold" || Role == "one_shot") {
			this._EndHold(Event)
			return
		}
		if (Role == "swallowed")
			return
		if this.Set["keys"].Has(Key)
			this.LastTap[Key] := Event["at"]
		this.Host.Emit("key", Key, HomeRowMachine.UP, Event["ref"])
		if (this.Wrapped != "" && this.Wrapped["key"] == Key)
			this._Unwrap()
	}

	; Lets an event through, or behind the key that waits.
	_Admit(Event) {
		if (this.Queue.Length > 0)
			this.Queue.Push(Event)
		else if (Event["value"] == HomeRowMachine.UP)
			this._GoUp(Event)
		else
			this._GoDown(Event)
	}

	; Decides what can be decided at Now, replaying what waited behind it.
	_Settle(Now) {
		while (this.Queue.Length > 0) {
			Decision := this._Decide(Now)
			if (Decision == "")
				return
			Waited := this.Queue, Head := Waited[1]
			this.Queue := []
			this.Host.Trace(Head["key"], Decision[1], Decision[2], Now - Head["at"])
			if (Decision[1] == "modifier") {
				Modifier := this.Set["keys"][Head["key"]]
				this.Role[Head["key"]] := "hold"
				this.Holds.Push(Map("key", Head["key"], "modifier", Modifier, "role", "hold", "at", Head["at"],
					"used", false, "cancels", false, "ref", Head["ref"]))
				this._Press(Modifier)
			} else {
				this._Strike(Head)
			}
			for Index, Event in Waited
				if (Index > 1)
					this._Admit(Event)
		}
	}





	; =================================
	; =================================
	; ======= 4/ The host's side =======
	; =================================
	; =================================

	; Whether an event of Key can be passed on without this machine: nothing is
	; held, armed or waiting, and it is no home row key.
	IsUntouched(Key) => this.IsIdle() && !this.Set["keys"].Has(Key) && !this.Role.Has(Key)

	; Whether nothing is waiting, held or armed.
	IsIdle() => this.Queue.Length == 0 && this.Holds.Length == 0 && this.Armed.Length == 0 && this.Wrapped == ""

	; Whether the hand holds Key, as the events told.
	IsDown(Key) => this.Down.Has(Key)

	; Takes one key event. A second press of a key that is down is a repeat, as
	; Windows sends it.
	; @returns {Boolean} False: the host passes the event on itself, unchanged.
	Event(Key, Value, At, Ref := "") {
		if (Value == HomeRowMachine.DOWN && this.Down.Has(Key))
			Value := HomeRowMachine.REPEAT
		; The key that repeats is the last one struck: undecided, or decided.
		if (Value == HomeRowMachine.REPEAT)
			return this.Queue.Length > 0 || this.Role.Has(Key)
		Known := this.Down.Has(Key)
		if (Value == HomeRowMachine.DOWN)
			this.Down[Key] := true
		else if Known
			this.Down.Delete(Key)
		if this.IsUntouched(Key) {
			if (Value == HomeRowMachine.DOWN)
				this.NoteTyping(Key, At)
			return false
		}
		if (this.Queue.Length > 0)
			this._Settle(At)
		if (Value == HomeRowMachine.UP && !Known && !this.Role.Has(Key) && this.Queue.Length == 0)
			return false
		this._Admit(Map("key", Key, "value", Value, "at", At, "ref", Ref))
		this._Settle(At)
		return true
	}

	; Tells of a key of typed text struck outside the machine, for its host whose
	; ordinary keys never come through it.
	NoteTyping(Key, At) {
		if (this.Set["flow"].Has(Key) && !this.Host.LayerActive())
			this.LastFlow := At
	}

	; The next instant Tick must be called at, "" for none.
	Deadline() => this.Queue.Length > 0 ? this.Queue[1]["at"] + this.Set["hold_ms"] : ""

	Tick(Now) {
		this._Settle(Now)
	}

	; A click or the wheel: the modifiers down are used, so none is a letter after all.
	Pointer() {
		for Entry in this.Holds
			Entry["used"] := true
	}

	; Types what waits, whatever the delay: the host is about to let a key past it
	; that the queue does not hold.
	TypeWaiting(Now) {
		Closed := this.Flushing
		this.Flushing := true
		this._Settle(Now)
		this.Flushing := Closed
	}

	; Lets go of everything: what waits is typed, every modifier goes up, the armed
	; ones are forgotten.
	ReleaseAll(Now) {
		this.TypeWaiting(Now)
		this._Unwrap()
		Loop this.Holds.Length {
			Entry := this.Holds[this.Holds.Length - A_Index + 1]
			this.Role[Entry["key"]] := "swallowed"
			this._Release(Entry["modifier"], !Entry["used"])
		}
		this.Holds := [], this.Armed := [], this.LastFlow := "", this.LastTap := Map()
	}

	; Forgets everything without a Send: the tap-hold ledger has released what this
	; machine pressed. A key still down stays swallowed until its release.
	Forget() {
		for Entry in this.Holds
			this.Role[Entry["key"]] := "swallowed"
		for Event in this.Queue
			if (Event["value"] == HomeRowMachine.DOWN)
				this.Role[Event["key"]] := "swallowed"
		this.Queue := [], this.Holds := [], this.Armed := [], this.Wrapped := "", this.Refs := Map()
		this.LastFlow := "", this.LastTap := Map()
	}

	; Ends the keys whose release never came (a lock screen took it). IsDownFn(Key)
	; says whether the hand holds the key now.
	Reconcile(IsDownFn, Now) {
		Lost := []
		for Key in this.Down
			if !IsDownFn.Call(Key)
				Lost.Push(Key)
		for Key in Lost
			if !this.Event(Key, HomeRowMachine.UP, Now)
				this.Host.Emit("key", Key, HomeRowMachine.UP, "")
	}
}
