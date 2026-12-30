; tap_hold/engine/home_row_input.ahk

; ==============================================================================
; MODULE: Home Row Modifiers — Input And Output
; DESCRIPTION:
; Gives HomeRowMachine (home_row.ahk) the keyboard: which events it takes, how a
; letter it lets go of is sent, and how a modifier it holds is pressed.
; keyboard/adapters/home_row_keys.ahk declares the hotkeys.
;
; FEATURES & RATIONALE:
; 1. A letter let go of is sent again as its scan code, at the send level of the
;    typing-key replay: the layout emulation, the tap-holds, the hotstrings and
;    the metrics meet it as a key of the hand. The hotkeys of this module sit at
;    that level, so none of them takes its own replay.
; 2. One event at a time (_HomeRowPost): events are queued and run in order by the
;    first thread that posts one, because sending lets other hotkeys run.
; 3. A modifier follows the letters sent before it (_HomeRowLetTheKeysOut). A key
;    sent again only starts the emulation's own hotkey, whose thread types later:
;    a Shift pressed at once would capitalise the letter before it.
; 4. What it presses belongs to the tap-hold ledger (TapHoldNewOwner), which
;    releases it on suspend, reload, exit and a fatal error.
; 5. A key this module cannot hold back (a modifier, CapsLock, a click) is told to
;    it (HomeRowOnOtherKey, HomeRowOnPointer): the letters that wait go out first.
; 6. Off, no machine exists and the letters have no hotkey of this module.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ State =======
; ========================
; ========================

; The key each modifier is, the left one as a tap-hold's.
_HomeRowModifierKeys() {
	static Keys := Map("ctrl", "LCtrl", "shift", "LShift", "alt", "LAlt", "super", "LWin")
	return Keys
}

; "machine" is "" while nothing is on. "sent" is whether a key left since the
; last wait for the emulation. "released" is when each modifier last went up,
; "due" when each event was taken whose hotkey has not started yet. "real" says of each
; key pressed whether the native ledger held its last press.
_HomeRowState() {
	static State := Map("machine", "", "queue", [], "running", false, "timer", 0, "watch", 0,
		"owners", Map(), "released", Map(), "due", Map(), "sent", false, "real", Map(), "trace", 0)
	return State
}

; What the machine asks and does (home_row.ahk).
class HomeRowHost {
	static Emit(Kind, Name, Value, Detail) {
		if (Kind == "key")
			_HomeRowSendKey(Name, Value, Detail)
		else
			_HomeRowSendModifier(Name, Value, Detail)
	}

	static LayerActive() {
		global LayerEnabled
		return IsSet(LayerEnabled) && LayerEnabled
	}

	; A typing key still undecided decides by the order of the letters after it.
	static ModifierHeld() => TapHoldAnyModifierHeld() || TapHoldKanaAltGrHeld() || TapHoldRollUndecided()

	static Trace(Key, Became, Why, WaitedMs) {
		if HasMethod(_HomeRowState()["trace"], "Call")
			_HomeRowState()["trace"].Call(Key, Became, Why, WaitedMs)
	}
}

; The home row tables of the user's tap_hold.toml. A file that cannot be decoded
; has none, as on macOS and Linux, and says so.
; @param Path {String} The user's tap_hold.toml.
; @returns {Map} HomeRowSections' result.
HomeRowReadFile(Path) {
	if !FileExist(Path)
		return Map()
	Source := unset
	try {
		Source := FSReadStrict(Path)
		return HomeRowSections(TOML_ParseDocument(Source))
	} catch as Err {
		try LoggerError("HomeRow", "Cannot read the home row of '{1}': {2}. It stays off.", Path,
			IsSet(Source) ? TOML_DocumentFault(Source, Err) : Err.Message)
		return Map()
	}
}

; Reads tap_hold.toml's home row and puts it in force, or takes it out. The boot
; calls it once the file is versioned; a change of the file calls it again.
; @param Path {String} The user's tap_hold.toml.
HomeRowLoad(Path) {
	global _SharedDir
	Board := ParseTomlFile(_SharedDir . "\tap_hold\data\home_row.toml")
	Settings := HomeRowReadSettings(HomeRowReadFile(Path), Board, "windows", _HomeRowReport.Bind(Path))
	HomeRowInstall(HomeRowMachineSettings(Settings, Board, _HomeRowScanCode, TapHoldLoneTapMaxMs()))
}

; Whether the home row modifiers or the one-shots are on.
HomeRowIsOn() => _HomeRowState()["machine"] != ""

; Puts a machine in force, "" for none. What the previous one held is let go.
HomeRowInstall(MachineSettings) {
	State := _HomeRowState()
	HomeRowReleaseAll()
	State["machine"] := MachineSettings is Map ? HomeRowMachine(MachineSettings, HomeRowHost) : ""
	try LoggerInfo("HomeRow", "Home row modifiers {1}.", MachineSettings is Map ? "on" : "off")
}

_HomeRowReport(Path, Name, Detail) {
	try LoggerWarn("HomeRow", "'{1}': {2} is not used: {3}.", Path, Name, Detail)
}

; The scan code of a physical key, "" for one the hotkeys do not take.
_HomeRowScanCode(Code) {
	static Codes := ""
	if (Codes == "") {
		Codes := Map()
		for Name, Native in PhysicalSlots.Load().Native
			if RegExMatch(Native, "^SC([0-9A-F]{3})$", &Found)
				Codes[Name] := Integer("0x" . Found[1])
	}
	return Codes.Get(Code, "")
}





; ================================
; ================================
; ======= 2/ What it takes =======
; ================================
; ================================

; Whether the hotkey of a key takes this event: the criterion of every hotkey of
; home_row_keys.ahk. A press under way is this module's to the end.
; @param HotkeyName {String} "*$SC021" or "*$SC021 up".
; @returns {Boolean}
HomeRowTakes(HotkeyName) {
	Taken := _HomeRowTakesNow(HotkeyName)
	if Taken
		_HomeRowState()["due"][_HomeRowEventOf(HotkeyName)] := _HomeRowTickNow.Call()
	return Taken
}

; The event of a hotkey, whatever modifiers its name has.
_HomeRowEventOf(HotkeyName) => _HomeRowKeyOf(HotkeyName) . (SubStr(HotkeyName, -3) == " up" ? " up" : "")

; Whether an event was taken whose hotkey has not started: Windows asks for the
; next key before it runs the hotkey of the last one.
_HomeRowIsDue() {
	Due := _HomeRowState()["due"]
	if (Due.Count == 0)
		return false
	Now := _HomeRowTickNow.Call(), Limit := TimingsGet("tap_hold", "home_row_hotkey_backlog_ms")
	for , At in Due
		if (Now - At <= Limit)
			return true
	Due.Clear()
	return false
}

_HomeRowTakesNow(HotkeyName) {
	global TAPHOLD_ROLL_REPLAY_SEND_LEVEL
	State := _HomeRowState(), Machine := State["machine"]
	; The first letters can be struck before the replay's own constant is assigned.
	if (Machine == "" || A_IsSuspended || !IsSet(TAPHOLD_ROLL_REPLAY_SEND_LEVEL))
		return false
	Sc := _HomeRowKeyOf(HotkeyName)
	if Machine.IsDown(Sc)
		return true
	if (SubStr(HotkeyName, -3) == " up")
		return false
	; An event under way may still have a modifier to let go: a key struck meanwhile
	; waits its turn, though the machine is already done with it.
	if State["running"] || _HomeRowIsDue()
		return true
	return !Machine.IsUntouched(Sc) && !_HomeRowStandsDown()
}

; Whether every key is itself now: the Tap-Holds switch, a listed game, the game
; mode, a field that records a shortcut.
_HomeRowStandsDown() {
	global TapHold
	return !IsCategoryGated("TapHolds") || _TapHoldGameSkips(TapHold) || GameChatMode_InGameMode() || RecordingFieldHeld()
}

; The scan code a hotkey is declared by.
_HomeRowKeyOf(HotkeyName) {
	static Known := Map()
	if !Known.Has(HotkeyName) {
		if !RegExMatch(HotkeyName, "i)SC([0-9A-F]{3})( up)?$", &Found)
			throw ValueError("A home row hotkey must be named by its scan code.", -1, HotkeyName)
		Known[HotkeyName] := Integer("0x" . Found[1])
	}
	return Known[HotkeyName]
}

; A key goes down or comes up (home_row_keys.ahk).
HomeRowKey(HotkeyName) {
	Sc := _HomeRowKeyOf(HotkeyName), IsUp := SubStr(HotkeyName, -3) == " up"
	Struck := IsUp ? 0
		: _HomeRowNotOwn(TapHoldRollHeldModifiers()) | _HomeRowNotOwn(TapHoldRollHotkeyModifiers(HotkeyName), true)
	_HomeRowPost(IsUp ? "up" : "down", Sc, Struck, _HomeRowEventOf(HotkeyName))
}

; Modifier bits without the ones this module holds: a key struck as its own Shift
; goes up was not struck under a Shift.
; @param JustReleased {Boolean} Also without the ones let go a moment ago: the hook
;        chose the hotkey while they were down, and its thread runs after.
_HomeRowNotOwn(Bits, JustReleased := false) {
	global TAPHOLD_ROLL_MODIFIER_BITS
	State := _HomeRowState()
	for Modifier in TAPHOLD_ROLL_MODIFIER_BITS {
		Name := _HomeRowModifierOf(Modifier[3])
		if State["owners"].Has(Name) || (JustReleased && State["released"].Has(Name)
				&& _HomeRowTickNow.Call() - State["released"][Name] <= TimingsGet("tap_hold", "home_row_hotkey_backlog_ms"))
			Bits &= ~Modifier[1]
	}
	return Bits
}

; The name of the modifier a Send symbol is.
_HomeRowModifierOf(Symbol) {
	static NameOf := Map("^", "ctrl", "!", "alt", "#", "super", "+", "shift")
	return NameOf[Symbol]
}

; A key that reached the system, or that a tap-hold took. While nothing waits, a
; letter of the text tells the machine the user is typing; while a letter waits,
; it goes out before what this key does.
; @param KeyId {String} Its tap-hold key id, "" for an ordinary key.
; @param Vk {Integer} Its virtual key, 0 when a tap-hold took it.
; @param Sc {Integer} Its scan code, 0 when a tap-hold took it.
HomeRowOnOtherKey(KeyId, Vk := 0, Sc := 0) {
	State := _HomeRowState(), Machine := State["machine"]
	; What this module sends again comes back here while it sends it.
	if (Machine == "" || State["running"])
		return
	if (Machine.Queue.Length > 0) {
		_HomeRowPost("waiting")
	} else if Machine.IsIdle() {
		; The emulation types characters, which carry no scan code (VK_PACKET).
		IsText := KeyId == "space" || Vk == 0xE7
		Machine.NoteTyping(IsText ? _HomeRowScanCode("Space") : Sc, _HomeRowTickNow.Call())
	}
}

; A click or the wheel.
HomeRowOnPointer() {
	if (_HomeRowState()["machine"] != "" && !_HomeRowState()["machine"].IsIdle())
		_HomeRowPost("pointer")
}





; ======================================
; ======================================
; ======= 3/ One event at a time =======
; ======================================
; ======================================

; @param Taken {String} The taken event this is, no longer due once it is in the queue.
_HomeRowPost(Op, Sc := 0, Struck := 0, Taken := "") {
	State := _HomeRowState()
	PreviousCritical := Critical("On")
	State["queue"].Push([Op, Sc, Struck, _HomeRowTickNow.Call()])
	if State["due"].Has(Taken)
		State["due"].Delete(Taken)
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
			_HomeRowRun(Event*)
		}
	} finally {
		; An event that threw must not leave every later key unheard.
		if !Finished
			State["queue"] := [], State["running"] := false
	}
}

_HomeRowRun(Op, Sc, Struck, At) {
	State := _HomeRowState(), Machine := State["machine"]
	if (Machine == "")
		return
	switch Op {
		case "down":
			; Each press answers for itself: the release of the last one may never have come.
			if !Machine.IsDown(Sc)
				State["real"][Sc] := KS_RealPressState(Format("SC{:03X}", Sc)) == 1
			if !Machine.Event(Sc, HomeRowMachine.DOWN, At, Struck)
				_HomeRowSendKey(Sc, HomeRowMachine.DOWN, Struck)
		case "up":
			if !Machine.Event(Sc, HomeRowMachine.UP, At, Struck)
				_HomeRowSendKey(Sc, HomeRowMachine.UP, Struck)
		case "tick": Machine.Tick(At)
		case "waiting": Machine.TypeWaiting(At)
		case "pointer": Machine.Pointer()
		case "watch": Machine.Reconcile(_HomeRowStillHeld, At)
		default: throw ValueError("Unknown home row event.", -1, Op)
	}
	_HomeRowArmTimers()
}

; Whether the hand holds a key, as far as can be known: only a key the ledger saw
; pressed can be found released there.
_HomeRowStillHeld(Sc) => !_HomeRowState()["real"][Sc] || KS_RealPressState(Format("SC{:03X}", Sc)) != 0

; Arms the timer of the delay, and the watch while a key is down.
_HomeRowArmTimers() {
	State := _HomeRowState(), Machine := State["machine"]
	Due := Machine == "" ? "" : Machine.Deadline()
	if State["timer"]
		TimerCancel(State["timer"])
	State["timer"] := Due == "" ? 0 : TimerAfter(Max(1, Due - _HomeRowTickNow.Call()) / 1000, _HomeRowOnTimer.Bind("timer", "tick"))
	; A key let go at a lock is still followed: its release may never come.
	Holding := Machine != "" && (Machine.Holds.Length > 0 || Machine.Role.Count > 0)
	if (Holding && !State["watch"])
		State["watch"] := TimerAfter(TimingsGetSec("tap_hold", "home_row_watch_ms"), _HomeRowOnTimer.Bind("watch", "watch"))
}

_HomeRowOnTimer(Name, Op) {
	_HomeRowState()[Name] := 0
	if !A_IsSuspended
		_HomeRowPost(Op)
}

; Types what waits and lets go of every modifier: a suspend, a reload, an exit.
; The machine starts afresh, and a key still down does nothing more.
HomeRowReleaseAll() {
	State := _HomeRowState(), Machine := State["machine"]
	for Name in ["timer", "watch"] {
		if State[Name]
			TimerCancel(State[Name])
		State[Name] := 0
	}
	State["queue"] := []
	if (Machine == "")
		return
	Machine.ReleaseAll(_HomeRowTickNow.Call())
	; A replay this thread interrupted ends on the machine it began on.
	Machine.Flushing := true
	Fresh := HomeRowMachine(Machine.Set, HomeRowHost)
	Fresh.Down := Machine.Down, Fresh.Role := Machine.Role
	State["machine"] := Fresh
}

; A lock or a sleep (SessionEnd_Watch): the modifiers held go up, or they would act
; on what is typed next, the password first. The lock screen keeps the releases to
; itself, so the watch then ends the keys the ledger no longer holds.
HomeRowOnSessionEnd() {
	if (_HomeRowState()["machine"] == "" || A_IsSuspended)
		return
	HomeRowReleaseAll()
	_HomeRowPost("watch")
}





; =========================
; =========================
; ======= 4/ Output =======
; =========================
; =========================

; Sends a key again as itself, under the modifiers it was struck with and this
; module's own: one that came down since is not for it.
; @param Struck {Integer} The modifier bits of its press (TapHoldRollHeldModifiers).
_HomeRowSendKey(Sc, Value, Struck) {
	global TAPHOLD_ROLL_REPLAY_SEND_LEVEL
	Prefix := "", Blind := "{Blind}"
	if (Value == HomeRowMachine.DOWN && Struck is Integer) {
		Changed := _HomeRowModifiersSince(Struck)
		Blind := Changed[1] == "" ? "{Blind}" : "{Blind" . Changed[1] . "}"
		Prefix := Changed[2]
	}
	Keys := Blind . Prefix . "{" . Format("SC{:03X}", Sc) . (Value == HomeRowMachine.UP ? " up}" : " down}")
	PreviousLevel := A_SendLevel
	; Suspended, no hotkey of the driver is left to meet it: the key is the system's.
	SendLevel(A_IsSuspended ? 0 : TAPHOLD_ROLL_REPLAY_SEND_LEVEL)
	try _HomeRowSendSink.Call(Keys)
	finally SendLevel(PreviousLevel)
	_HomeRowState()["sent"] := true
}

; Where the keys go, a global holding a function so tests can stand in for it.
global _HomeRowSendSink := (Keys) => SendEvent(Keys)

; What changed among the modifiers since a press: [the ones to lift, the ones to
; press for it], as Send symbols. The modifiers this module holds are neither.
_HomeRowModifiersSince(Struck) {
	global TAPHOLD_ROLL_MODIFIER_BITS
	Own := _HomeRowState()["owners"], Now := TapHoldRollHeldModifiers(), Lift := "", Press := ""
	for Modifier in TAPHOLD_ROLL_MODIFIER_BITS {
		Symbol := Modifier[3]
		if Own.Has(_HomeRowModifierOf(Symbol))
			continue
		if (Now & Modifier[1]) && !(Struck & Modifier[1]) && !InStr(Lift, Symbol)
			Lift .= Symbol
		else if (Struck & Modifier[1]) && !(Now & Modifier[1]) && !InStr(Press, Symbol)
			Press .= Symbol
	}
	return [Lift, Press]
}

_HomeRowSendModifier(Name, Value, Unused) {
	State := _HomeRowState(), Key := _HomeRowModifierKeys()[Name]
	_HomeRowLetTheKeysOut()
	if (Value == HomeRowMachine.DOWN) {
		Owner := TapHoldNewOwner()
		if TextSenderKeepingHook(() => _HomeRowPressKey.Call(Key, Owner))
			State["owners"][Name] := Owner
		return
	}
	if !State["owners"].Has(Name)
		return
	; Its own until it is up: a key struck meanwhile was not struck under it.
	try TextSenderKeepingHook(() => _HomeRowReleaseKey.Call(Key, State["owners"][Name], Unused))
	finally {
		State["released"][Name] := _HomeRowTickNow.Call()
		State["owners"].Delete(Name)
	}
}

; Lets the hotkeys the last keys started run to their end, before a modifier
; changes what they type.
_HomeRowLetTheKeysOut() {
	State := _HomeRowState()
	if !State["sent"]
		return
	State["sent"] := false
	_HomeRowYield.Call()
}

; Globals holding a function, so tests need neither wait nor press a key.
global _HomeRowYield := () => Sleep(TimingsGet("tap_hold", "home_row_yield_ms"))
global _HomeRowTickNow := _TapHoldModifierTickNow
global _HomeRowPressKey := _HomeRowPressOwned
global _HomeRowReleaseKey := (Key, Owner, Unused) => _HomeRowReleaseOwned(Key, Owner, Unused)

; Presses a modifier; the machine holds it only when its press is proven.
_HomeRowPressOwned(Key, Owner) {
	if !TapHoldSyntheticKeyDown(Key, Owner)
		return false
	return true
}

; A lone Alt or Win release opens a menu, so it is masked first.
_HomeRowReleaseOwned(Key, Owner, Unused) {
	if Unused
		_TH_MaskMenuModifierRelease(Key)
	return TapHoldSyntheticKeyUp(Key, Owner)
}
