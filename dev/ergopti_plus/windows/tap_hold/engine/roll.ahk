; tap_hold/engine/roll.ahk

; ==============================================================================
; MODULE: Tap-Holds — A Typing Key Decided By The Order Of The Releases
; DESCRIPTION:
; Space, Enter, Tab, Backspace, Delete and Escape that keep their own key on a
; tap and gain a hold are struck in the flow of text, where the next key goes
; down before they come up. With the hold taken at key-down, « word, Space,
; a » typed « wordA » and then the space: the letter was struck under the
; Shift the hold had already pressed (« fonctionnerA ussi », 2026-10-01).
;
; FEATURES & RATIONALE:
; 1. Such a key takes nothing at key-down. It is a tap when it comes up first
;    or when a second key is struck before either came up (typing rolling on),
;    and its hold when the key struck under it comes up first or its threshold
;    passes. A quick chord therefore stays a chord and needs no wait.
; 2. The keys struck meanwhile must wait for the decision, and they are other
;    hotkeys or no hotkey at all. A block of static hotkeys, eligible only
;    while a key is undecided, takes them (roll_keys.ahk, kept apart
;    so the test suites include this logic without hooking the keyboard); a
;    static variant is created before every Hotkey() one, so it wins over
;    the layout emulation and the layer.
; 3. A key struck during the wait runs as a thread that interrupts the owner
;    of the undecided key, which cannot resume before that thread returns. The
;    decision is therefore taken in the interrupting thread, by looking at the
;    physical keys, and the owner reads it when it resumes.
; 4. The waiting keys are then sent again as the keys they are, above the
;    input level of every hotkey of the driver, so the emulation, the layer or
;    the application handles each exactly as if it had just been struck: after
;    the tap, or under the hold.
; 5. Scope: only the keys of the shared list ([tap_hold.rollover] in
;    _shared/tap_hold/data/defaults.toml) whose tap is the key itself. A modifier
;    key, or a key whose tap runs an action, keeps the hold it takes at
;    key-down: its chords and its clicks must not wait.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ State =======
; ========================
; ========================

; The typing keys decided by the order of the releases, read once here, at
; this file's include position, and never from a #HotIf.
global TAPHOLD_ROLL_KEYS := _TapHoldReadRollKeys()

; How often the thread of a waiting key looks at the physical keys, and the
; send level its key is sent again at: above the input level of every hotkey of
; the driver (the emulation's Alt chords are at 3).
global TAPHOLD_ROLL_POLL_MS := 5
global TAPHOLD_ROLL_REPLAY_SEND_LEVEL := 4

; A waiting key is queued with the modifiers held when it was struck, as bits
; above its scan code, and sent again under them. The replay used to read the
; modifiers live: a keyboard macro's Ctrl+V (Ctrl down, V down and up, Ctrl up
; within a few ms) struck under an undecided Space held as Shift was sent again
; after its Ctrl had come up, and typed « V » instead of Ctrl+Shift+V.
global TAPHOLD_ROLL_SC_MASK := 0xFFFF
global TAPHOLD_ROLL_MODIFIER_BITS := [[0x10000, "Ctrl", "^"], [0x20000, "Alt", "!"],
	[0x40000, "LWin", "#"], [0x80000, "RWin", "#"], [0x100000, "Shift", "+"]]

; The undecided key and the keys waiting for it. "generation" tells one press
; from the next; "outcomes" holds, per key, what was decided and whether the
; hold was pressed, until the key's owner reads it. Owned here and reached
; through this accessor only, so it exists whatever the include order.
_TapHoldRollState() {
	static State := Map("key", "", "sc", 0, "name", "", "down_at", 0, "threshold_ms", 0,
		"tap_fn", 0, "press_fn", 0, "queue", [], "waiting", false, "generation", 0,
		"tapping", "", "tap_down_at", 0, "late", [], "outcomes", Map(), "owner", 0)
	return State
}

; Reads [tap_hold.rollover] keys from the shared defaults.
; @returns {Map} Key id -> true; empty when the list cannot be read, which is
;          logged: every key then keeps the hold it takes at key-down.
_TapHoldReadRollKeys() {
	global _SharedDir
	Keys := Map()
	Path := (IsSet(_SharedDir) ? _SharedDir : "") . "\tap_hold\data\defaults.toml"
	try {
		; The cached read: the tap-hold loader decoded this shipped file already.
		Sections := ParseTomlFile(Path)
		List := Sections.Has("tap_hold.rollover") ? Sections["tap_hold.rollover"].Get("keys", "") : ""
		if !(List is Array) || List.Length == 0
			throw Error("[tap_hold.rollover] declares no keys")
		for KeyId in List
			Keys[KeyId] := true
	} catch as Err {
		try LoggerError("TapHoldRoll", "The typing keys could not be read from '{1}': {2}. Every hold is taken at key-down.",
			Path, Err.Message)
		return Map()
	}
	return Keys
}

; Whether KeyId is decided by the order of the releases: a typing key of the
; shared list whose tap is the key itself.
; @param KeyId {String} Canonical tap-hold key id.
; @returns {Boolean}
TapHoldKeyRolls(KeyId) {
	global TapHold, TAPHOLD_ROLL_KEYS
	if !IsSet(TAPHOLD_ROLL_KEYS) || !TAPHOLD_ROLL_KEYS.Has(KeyId)
		return false
	Tap := TapHoldTapAction(TapHold, KeyId)
	return Tap == "" || Tap == KeyId
}

; Whether a typing key is down and not yet a tap or a hold, or its tap is being
; typed: the criterion of the block of hotkeys in roll_keys.ahk.
; @returns {Boolean}
TapHoldRollUndecided() {
	; A key waiting for its chord partner holds the next characters the same way.
	State := _TapHoldRollState()
	; While the tap is typed, its output (the space, then the burst of the
	; hotstring it completes) is not all on screen yet. When another AutoHotkey
	; keyboard hook runs, SendInput falls back to SendEvent, and a key struck
	; meanwhile reached the application between the burst's Backspaces: « asa »,
	; Space, « a » typed « aASA » with no space (asa-space-tap-interleave). Such a
	; key waits too, and the tap's thread sends it again after the output.
	; A tap dance with something to type before the next key takes it too, types
	; it and sends the key again (TapHoldRollOtherKey, tap_dance.ahk).
	return KeyCombinationChordIsBusy()
		|| (State["key"] != "" && TapHoldOwnerCurrent(State["owner"]))
		|| State["tapping"] != ""
		|| TapDanceHoldsKeysBack()
}

; Whether the tap of KeyId is being typed by the roll owner now: the keys
; struck around it are typing, not a chord, and do not cancel it.
; @returns {Boolean}
TapHoldRollTapIsRunning(KeyId) {
	return _TapHoldRollState()["tapping"] == KeyId
}

; The tick at which the key whose tap is being typed now went down. A tap is typed
; when the key comes up (or when the next key goes down), so a time gate on the
; character it types would otherwise count the time the key stayed down.
; @returns {Integer} A_TickCount of the press, 0 outside a roll tap.
TapHoldRollTapDownTick() {
	return _TapHoldRollState()["tap_down_at"]
}





; =========================
; =========================
; ======= 2/ Owners =======
; =========================
; =========================

; The hold of a key, on a modifier: decided by the order of the releases for a
; typing key, taken at key-down for every other.
; @param TapFn {Func} Types the key's tap; the roll owner runs it itself, at
;        the moment the order of the keys requires it.
; @returns {Map} As TapHoldOwnImmediateModifier. "tap" is false for a typing
;          key: its tap is already typed.
TapHoldOwnHoldModifier(KeyId, KeyName, ModKey, TapThresholdSec, TapFn) {
	Owner := TapHoldNewOwner()
	Owner.KeyId := KeyId
	if !TapHoldKeyRolls(KeyId)
		return TapHoldOwnImmediateModifier(KeyId, KeyName, ModKey, TapThresholdSec,
			0, 0, 0, 0, 0, 0, false, 0, Owner)
	return TapHoldOwnRoll(KeyId, KeyName, TapThresholdSec, TapFn,
		_TapHoldRollPressModifier.Bind(KeyId, ModKey, Owner),
		_TapHoldRollOwnModifier.Bind(KeyId, KeyName, ModKey, TapThresholdSec, Owner), 0, Owner)
}

; The hold of a key, on the navigation layer: as TapHoldOwnHoldModifier.
TapHoldOwnHoldLayer(KeyId, KeyName, TapThresholdSec, TapFn) {
	Owner := TapHoldNewOwner()
	if !TapHoldKeyRolls(KeyId)
		return TapHoldOwnImmediateLayer(KeyId, KeyName, TapThresholdSec, 0, 0, 0, 0, 0, 0, Owner)
	return TapHoldOwnRoll(KeyId, KeyName, TapThresholdSec, TapFn,
		() => ActivateLayer(Owner), _TapHoldRollOwnLayer.Bind(KeyId, KeyName, TapThresholdSec, Owner), 0, Owner)
}

; Presses a modifier hold from the thread of the key struck under it, and
; publishes it as the immediate owner does (TapHoldAltGrTakesItsLCtrl).
_TapHoldRollPressModifier(KeyId, ModKey, Owner) {
	global _TH_OwnedModifiers
	if !TapHoldSyntheticKeyDown(ModKey, Owner)
		return false
	return _TapHoldPublishModifierOwner(KeyId, ModKey, Owner)
}

; Owns a modifier hold until the key comes up: the immediate owner, which
; presses nothing more when the hold is already down.
_TapHoldRollOwnModifier(KeyId, KeyName, ModKey, TapThresholdSec, Owner, Pressed) {
	return TapHoldOwnImmediateModifier(KeyId, KeyName, ModKey, TapThresholdSec, 0, 0, 0,
		Pressed ? (*) => true : 0, 0, 0, false, 0, Owner)
}

; Owns a layer hold until the key comes up, as _TapHoldRollOwnModifier.
_TapHoldRollOwnLayer(KeyId, KeyName, TapThresholdSec, Owner, Pressed) {
	return TapHoldOwnImmediateLayer(KeyId, KeyName, TapThresholdSec, 0, 0, 0,
		Pressed ? (*) => true : 0, 0, 0, Owner)
}

; Owns one press of a typing key from its key-down to its release.
; @param KeyId {String} Canonical tap-hold key id.
; @param KeyName {String} Key name the release wait watches.
; @param TapThresholdSec {Number} The key's tap threshold.
; @param TapFn {Func} Types the key's tap.
; @param PressHoldFn {Func} Presses the hold; returns true when it is down.
; @param OwnHoldFn {Func} OwnHoldFn(Pressed) owns the hold until the release.
; @param Ports {Map} Test seams: "wait_release"(KeyName, Seconds), "tick"(),
;        "replay"(ScanCodes).
; @returns {Map} "activated" (the hold was owned), "tap" (always false),
;          "decision" ("tap", "hold" or "" for a press a click made neither).
TapHoldOwnRoll(KeyId, KeyName, TapThresholdSec, TapFn, PressHoldFn, OwnHoldFn, Ports := 0, Owner := 0) {
	if !IsObject(Owner)
		Owner := TapHoldNewOwner()
	if !TapHoldOwnerCurrent(Owner) || A_IsSuspended
		return Map("activated", false, "tap", false, "decision", "")
	WaitRelease := _TapHoldRollPort(Ports, "wait_release", _TapHoldModifierWaitRelease)
	Tick := _TapHoldRollPort(Ports, "tick", _TapHoldModifierTickNow)
	State := _TapHoldRollState()
	; A typing key struck while another is undecided is the next key of the text.
	if (State["key"] != "")
		_TapHoldRollResolve("tap")
	StartedAt := Tick.Call()
	if !TapHoldOwnerCurrent(Owner) || A_IsSuspended
		return Map("activated", false, "tap", false, "decision", "")
	_TapHoldClaimPress(KeyId)
	try {
		PreviousCritical := Critical("On")
		if !TapHoldOwnerCurrent(Owner) || A_IsSuspended {
			Critical(PreviousCritical)
			return Map("activated", false, "tap", false, "decision", "")
		}
		State["generation"] += 1
		State["owner"] := Owner
		State["key"] := KeyId
		State["sc"] := _TapHoldScanCodeOf(KeyId)
		State["name"] := KeyName
		State["down_at"] := StartedAt
		State["threshold_ms"] := TapThresholdSec * 1000
		State["tap_fn"] := TapFn
		State["press_fn"] := PressHoldFn
		State["queue"] := []
		State["waiting"] := false
		if State["outcomes"].Has(KeyId)
			State["outcomes"].Delete(KeyId)
		Critical(PreviousCritical)
		; A key struck during this wait decides in its own thread (TapHoldRollOtherKey).
		Released := WaitRelease.Call(KeyName, TapThresholdSec)
		_TapHoldRollResolve(Released ? "tap" : "hold", KeyId, Ports, Owner)
		Outcome := State["outcomes"].Has(KeyId) && State["outcomes"][KeyId]["owner"] == Owner
			? State["outcomes"][KeyId] : Map("decision", "", "pressed", false)
		if !TapHoldOwnerCurrent(Owner)
			return Map("activated", false, "tap", false, "decision", "")
		Result := Map("activated", false, "tap", false, "decision", Outcome["decision"])
		if (Outcome["decision"] == "hold") {
			OwnHoldFn.Call(Outcome["pressed"])
			Result["activated"] := true
		} else if !Released {
			; Its tap is typed and the key is still down: nothing more until it is up.
			_TapHoldRollWaitUp(KeyName, WaitRelease)
		}
		return Result
	} finally {
		PreviousCritical := Critical("On")
		try {
			if State["owner"] == Owner {
				State["key"] := ""
				State["owner"] := 0
			}
			if State["outcomes"].Has(KeyId) && State["outcomes"][KeyId]["owner"] == Owner
				State["outcomes"].Delete(KeyId)
		} finally Critical(PreviousCritical)
		_TapHoldEndPressClaim(KeyId)
	}
}

_TapHoldRollPort(Ports, Name, Default) {
	return (Ports is Map) && Ports.Has(Name) ? Ports[Name] : Default
}

; Waits for a key whose tap is already typed to come up.
_TapHoldRollWaitUp(KeyName, WaitRelease) {
	loop {
		if A_IsSuspended || WaitRelease.Call(KeyName, STUCK_MODIFIER_RELEASE_TIMEOUT_SEC)
			return
		if !_TapHoldModifierKeyIsDown(KeyName)
			return
	}
}

; Decides the undecided key, once: types its tap or presses its hold, then
; sends the waiting keys again in the order they were struck. A second call,
; from the owner or from another waiting key, changes nothing.
; @param Decision {String} "tap" or "hold".
; @param OnlyKeyId {String} When given, decide only while that key is the
;        undecided one (the owner's own call).
; @param Ports {Map} Test seam "replay"(ScanCodes).
_TapHoldRollResolve(Decision, OnlyKeyId := "", Ports := 0, ExpectedOwner := 0) {
	State := _TapHoldRollState()
	PreviousCritical := Critical("On")
	try {
		KeyId := State["key"]
		if (KeyId == "" || (OnlyKeyId != "" && OnlyKeyId != KeyId))
			return
		Owner := State["owner"]
		if IsObject(ExpectedOwner) && ExpectedOwner != Owner
			return
		TapFn := State["tap_fn"]
		PressFn := State["press_fn"]
		Queue := State["queue"]
		DownAt := State["down_at"]
		State["key"] := ""
		State["queue"] := []
		Outcome := Map("decision", Decision, "pressed", false, "owner", Owner)
		State["outcomes"][KeyId] := Outcome
	} finally Critical(PreviousCritical)
	if A_IsSuspended || !TapHoldOwnerCurrent(Owner) {
		Outcome["decision"] := ""
	} else if (Decision == "hold") {
		Outcome["pressed"] := PressFn.Call() ? true : false
	} else {
		Previous := State["tapping"]
		PreviousDownAt := State["tap_down_at"]
		PreviousLate := State["late"]
		State["tapping"] := KeyId
		State["tap_down_at"] := DownAt
		State["late"] := []
		try TapFn.Call()
		finally {
			; The keys struck while the tap was typed follow the keys struck before it.
			for Sc in State["late"]
				Queue.Push(Sc)
			State["tapping"] := Previous
			State["tap_down_at"] := PreviousDownAt
			State["late"] := PreviousLate
		}
	}
	if (!A_IsSuspended && TapHoldOwnerCurrent(Owner) && Queue.Length > 0)
		_TapHoldRollPort(Ports, "replay", (Keys) => _TapHoldRollReplay(Keys, SendEvent, Owner)).Call(Queue)
}

; The modifiers logically held now, as the bits a queued key carries.
; @param IsDownFn {Func} (Name) -> logical state; _TapHoldModifierIsHeld by default.
; @returns {Integer}
TapHoldRollHeldModifiers(IsDownFn := 0) {
	global TAPHOLD_ROLL_MODIFIER_BITS, _TapHoldModifierIsHeld
	; A #HotIf criterion asks, and one can run before these globals exist.
	if !IsSet(TAPHOLD_ROLL_MODIFIER_BITS) || !IsSet(_TapHoldModifierIsHeld)
		return 0
	if !HasMethod(IsDownFn, "Call")
		IsDownFn := _TapHoldModifierIsHeld
	Bits := 0
	for Modifier in TAPHOLD_ROLL_MODIFIER_BITS
		if IsDownFn.Call(Modifier[2])
			Bits |= Modifier[1]
	return Bits
}

; The modifiers a hotkey's name requires, as the bits a queued key carries. The
; hook chose that variant with the modifiers held at key-down, so they hold even
; when a keyboard macro let its Ctrl go before the thread ran and read nothing
; live (macro-ctrl-shift-v). A wildcard or bare name requires none.
; @param HotkeyName {String} The hotkey that fired, "^+SC02F" for example.
; @returns {Integer}
TapHoldRollHotkeyModifiers(HotkeyName) {
	global TAPHOLD_ROLL_MODIFIER_BITS
	if !RegExMatch(HotkeyName, "i)^([~*$^!+#<>]*)SC[0-9A-F]{3}$", &Found)
		throw ValueError("A typing-key roll hotkey must be named by its scan code.", -1, HotkeyName)
	Bits := 0
	for Modifier in TAPHOLD_ROLL_MODIFIER_BITS
		if Modifier[2] != "RWin" && InStr(Found[1], Modifier[3])
			Bits |= Modifier[1]
	return Bits
}

; The Send text of one queued key: its scan code under the modifiers it was
; struck with. {Blind} leaves a modifier still down as it is and presses, for
; this key only, one that came up since.
; @param Entry {Integer} Scan code, with TAPHOLD_ROLL_MODIFIER_BITS above it.
; @returns {String}
TapHoldRollReplayKeys(Entry) {
	global TAPHOLD_ROLL_SC_MASK, TAPHOLD_ROLL_MODIFIER_BITS
	Prefix := ""
	for Modifier in TAPHOLD_ROLL_MODIFIER_BITS
		if (Entry & Modifier[1]) && !InStr(Prefix, Modifier[3])
			Prefix .= Modifier[3]
	return "{Blind}" . Prefix . "{" . Format("SC{:03X}", Entry & TAPHOLD_ROLL_SC_MASK) . "}"
}

; Sends keys again as the keys they are, press and release: the hook suppresses
; the release of a key whose press a hotkey suppressed, and a key still held
; types on through its own auto-repeat.
; @param ScanCodes {Array} Scan codes, extended ones above 0x100, each with the
;        modifier bits it was struck under (TapHoldRollReplayKeys).
; @param SendFn {Func} Keystroke sender; injectable without typing into the OS.
_TapHoldRollReplay(ScanCodes, SendFn := SendEvent, Owner := 0) {
	if !IsObject(Owner)
		Owner := TapHoldNewOwner()
	global TAPHOLD_ROLL_REPLAY_SEND_LEVEL
	if A_IsSuspended || !TapHoldOwnerCurrent(Owner)
		return
	PreviousLevel := A_SendLevel
	SendLevel(TAPHOLD_ROLL_REPLAY_SEND_LEVEL)
	try {
		for Sc in ScanCodes {
			; SendEvent may yield between keys: a pause interrupts this same thread.
			if A_IsSuspended || !TapHoldOwnerCurrent(Owner)
				return
			SendFn.Call(TapHoldRollReplayKeys(Sc))
		}
	} finally SendLevel(PreviousLevel)
}

; A key struck while a typing key is undecided: it waits, and its thread takes
; the decision the order of the keys gives.
; @param HotkeyName {String} The hotkey that fired; A_ThisHotkey by default.
; @param Ports {Map} Test seams: "is_down"(ScanCode), "tick"(), "sleep"(Ms),
;        "replay"(ScanCodes), "modifiers"() (TapHoldRollHeldModifiers).
TapHoldRollOtherKey(HotkeyName := unset, Ports := 0) {
	global TAPHOLD_ROLL_POLL_MS
	; Read first, while a macro's modifier is likeliest to still be down.
	Held := _TapHoldRollPort(Ports, "modifiers", TapHoldRollHeldModifiers).Call()
	Observer := TapHoldNewOwner()
	if A_IsSuspended
		return
	Name := IsSet(HotkeyName) ? HotkeyName : A_ThisHotkey
	if !RegExMatch(Name, "i)SC([0-9A-F]{3})$", &Found)
		throw ValueError("A typing-key roll hotkey must be named by its scan code.", -1, Name)
	Sc := Integer("0x" . Found[1])
	Entry := Sc | Held | TapHoldRollHotkeyModifiers(Name)
	global _KeyCombinationChordBusy
	if KeyCombinationChordIsBusy() {
		; The chord queue sends it again under the same modifiers.
		KeyCombinationChordInterrupt(Entry)
		return
	}
	IsDown := _TapHoldRollPort(Ports, "is_down", _TapHoldRollScIsDown)
	Tick := _TapHoldRollPort(Ports, "tick", _TapHoldModifierTickNow)
	Wait := _TapHoldRollPort(Ports, "sleep", Sleep)
	State := _TapHoldRollState()
	PreviousCritical := Critical("On")
	try {
		if !TapHoldOwnerCurrent(Observer)
			return
		Late := false
		if (State["key"] == "") {
			; Decided since the criterion was read: the key is itself. While the tap
			; is still being typed, the tap's own thread sends it again once its
			; output is out (TapHoldRollUndecided).
			Undecided := false
			if (State["tapping"] != "") {
				State["late"].Push(Entry)
				Late := true
			}
		} else {
			Undecided := true
			Owner := State["owner"]
			if !TapHoldOwnerCurrent(Owner)
				return
			; The undecided key's own auto-repeat belongs to its owner.
			if (Sc == State["sc"])
				return
			State["queue"].Push(Entry)
			Second := State["waiting"]
			State["waiting"] := true
			Generation := State["generation"]
			KeySc := State["sc"]
		}
	} finally Critical(PreviousCritical)
	if !Undecided {
		; The dance's counted taps, or its hold, go before the key struck now.
		TapDanceInterrupt()
		if Late
			return
		if TapHoldOwnerCurrent(Observer) && !A_IsSuspended
			_TapHoldRollPort(Ports, "replay", (Keys) => _TapHoldRollReplay(Keys, SendEvent, Observer)).Call([Entry])
		return
	}
	; A second key struck before either came up: typing rolling on.
	if Second {
		_TapHoldRollResolve("tap", , Ports, Owner)
		return
	}
	loop {
		; Suspend leaves this waiting hotkey thread alive. Cancel before another
		; physical-state poll, and let the owner release its press claim.
		if A_IsSuspended || !TapHoldOwnerCurrent(Observer) || !TapHoldOwnerCurrent(Owner) {
			_TapHoldRollResolve("tap", , Ports, Owner)
			return
		}
		; Decided by a key struck after this one, which sent this one again too.
		if (State["key"] == "" || State["generation"] != Generation || State["owner"] != Owner)
			return
		if !IsDown.Call(KeySc) {
			_TapHoldRollResolve("tap", , Ports, Owner)
			return
		}
		if (!IsDown.Call(Sc) || TickElapsed(State["down_at"], Tick.Call()) > State["threshold_ms"]) {
			_TapHoldRollResolve("hold", , Ports, Owner)
			return
		}
		Wait.Call(TAPHOLD_ROLL_POLL_MS)
	}
}

; Whether the key of a scan code is held, a replayed press included.
_TapHoldRollScIsDown(Sc) {
	return KS_IsHeld(Format("SC{:03X}", Sc))
}

