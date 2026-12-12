; modules/keymap/layout/layout_emulation_hotkeys.ahk

; ==============================================================================
; MODULE: Built-in emulation hotkeys
; DESCRIPTION:
; The single owner of the hotkeys only the built-in Ergopti emulation needs:
; its row passthrough, its RemapKey family and its dead keys
; (modules/keymap/layout.ahk). The boot registers them through this owner
; whatever the « Émulation Ergopti » switch says, at their usual place in the
; creation order, and this owner turns them all on or off with the switch.
;
; FEATURES & RATIONALE:
; 1. Never created late: AutoHotkey fires the earliest-created eligible variant,
;    the global one last, so a variant created by a tray click would lose to
;    every criterion variant created since the boot. Each variant is created at
;    start and only turned On or Off; an Off hotkey is not consulted by the hook,
;    so a user without the emulation pays nothing per key.
; 2. One pass under Critical: no hotkey thread runs between two flips. A flip
;    that throws turns the variants already flipped back and reports a refusal,
;    which the caller settles with a reload (docs/design/live-tray-registrations.md).
; 3. The side tables follow the flip: RemappedList publishes the emulation's
;    letters while it is on and an empty set while it is off, as a boot with the
;    switch in either position would.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Owner and state =======
; ==================================
; ==================================

; The owner's one state: "idle" until the boot begins recording, "recording"
; while layout.ahk registers the block, "ready" once sealed. "variants" lists
; each created variant in creation order, with the HotIf criterion it was
; created under (0 for the global variant). "remapped" is the emulation's own
; RemappedList, which stays the owner's while the published one is empty.
_LayoutEmulationState() {
	static State := Map("phase", "idle", "on", false, "variants", [], "criterion", 0, "remapped", Map())
	return State
}

; Whether the built-in emulation's hotkeys are on: what the published hotkeys
; do, not what the switch asks, so a criterion that stands down for the
; emulation agrees with the hook at every moment of a flip.
; @returns {Boolean}
LayoutEmulationIsOn() {
	return _LayoutEmulationState()["on"]
}

; The emulation's own letter → scan table: RemappedList while the emulation is
; on, kept here while it is off so a letter picked meanwhile is not lost.
; @returns {Map}
LayoutEmulationRemapped() {
	return _LayoutEmulationState()["remapped"]
}

; Starts recording the block. The hotkeys are created on when the emulation
; starts on, off otherwise, so no key is ever served by a variant the switch
; does not want.
; @param On {Boolean} Whether the emulation starts on.
LayoutEmulationHotkeysBegin(On) {
	State := _LayoutEmulationState()
	if State["phase"] != "idle"
		throw Error("The built-in emulation hotkeys are already initialized.")
	State["phase"] := "recording"
	State["on"] := On ? true : false
	State["criterion"] := 0
	State["variants"] := []
}

; HotIf for the block: the criterion is recorded for every later variant.
; @param Criterion {Func|Integer} The criterion, or 0 (omitted) for the global variants.
LayoutEmulationHotIf(Criterion := 0) {
	State := _LayoutEmulationRequire("recording")
	State["criterion"] := Criterion
	return Criterion ? HotIf(Criterion) : HotIf()
}

; Hotkey for the block: creates the variant on or off with the emulation and
; records it under the current criterion.
; @param Name {String} The hotkey name.
; @param Callback {Func} Its action.
; @param Options {String} Its options.
LayoutEmulationHotkey(Name, Callback, Options := "") {
	State := _LayoutEmulationRequire("recording")
	Hotkey(Name, Callback, Trim(Options . (State["on"] ? " On" : " Off")))
	State["variants"].Push(Map("name", Name, "criterion", State["criterion"]))
}

; Ends the recording: the emulation's letters become the owner's, and the
; published RemappedList is that table or an empty one.
; @param Remapped {Map} The letter → scan table RemapKey filled.
; @returns {Integer} The variants the owner holds.
LayoutEmulationHotkeysSeal(Remapped) {
	global RemappedList
	State := _LayoutEmulationRequire("recording")
	HotIf()
	State["criterion"] := 0
	State["remapped"] := Remapped
	RemappedList := State["on"] ? Remapped : Map()
	State["phase"] := "ready"
	try LoggerInfo("LayoutEmulation", "Built-in emulation hotkeys registered ({1} variants), {2}.",
		State["variants"].Length, State["on"] ? "on" : "off until the switch is turned on")
	return State["variants"].Length
}

_LayoutEmulationRequire(Phase) {
	State := _LayoutEmulationState()
	if State["phase"] != Phase
		throw Error("The built-in emulation hotkeys are " . State["phase"] . ", not " . Phase . ".")
	return State
}





; ============================
; ============================
; ======= 2/ Live flip =======
; ============================
; ============================

/**
 * Follows the switch just published: when the built-in emulation is wanted
 * (BuiltinNumberRowIsActive, the effective switch under the Layout category and
 * a selected registry layout) and its hotkeys are off, or the reverse, every
 * recorded variant is flipped in one pass under Critical, RemappedList is
 * published, then the keyboard slots and the Win broker that depend on it follow.
 * Until 2026-12-12 the switch and the Layout category reloaded the driver.
 * @param {Map} Ports Test seams: "hotkey" and "hotif" (the built-ins), "slots"
 *   (KeyboardShortcutsFollowLayout), "broker" (KeyboardShortcutsFollowBroker).
 * @returns {Boolean} True once everything follows; false after a refusal, which
 *   is logged and which only a reload settles.
 */
LayoutEmulationFollow(Ports := unset) {
	global RemappedList
	State := _LayoutEmulationState()
	if State["phase"] != "ready" {
		LoggerError("LayoutEmulation", "The built-in emulation hotkeys are {1}: the switch cannot follow live.", State["phase"])
		return false
	}
	Ports := IsSet(Ports) ? Ports : Map()
	Wanted := BuiltinNumberRowIsActive() ? true : false
	if Wanted == State["on"]
		return true
	LoggerStart("LayoutEmulation", "Turning the built-in emulation {1} live…", Wanted ? "on" : "off")
	PreviousCritical := Critical("On")
	try {
		_LayoutEmulationFlip(State["variants"], Wanted, Ports.Get("hotkey", Hotkey), Ports.Get("hotif", HotIf))
		State["on"] := Wanted
		RemappedList := Wanted ? State["remapped"] : Map()
	} catch as Err {
		LoggerError("LayoutEmulation", "The built-in emulation could not be turned {1} live: {2}", Wanted ? "on" : "off", Err.Message)
		return false
	} finally {
		Critical(PreviousCritical)
	}
	Slots := Ports.Get("slots", KeyboardShortcutsFollowLayout).Call() == true
	Broker := Ports.Get("broker", KeyboardShortcutsFollowBroker).Call() == true
	if !(Slots && Broker) {
		LoggerError("LayoutEmulation", "The built-in emulation is {1}, but its shortcuts could not follow (slots={2}, Win broker={3}).",
			Wanted ? "on" : "off", Slots ? "ok" : "refused", Broker ? "ok" : "refused")
		return false
	}
	LoggerSuccess("LayoutEmulation", "Built-in emulation turned {1} live ({2} variants).", Wanted ? "on" : "off", State["variants"].Length)
	return true
}

; Turns every variant On or Off. A refusal turns back the ones already flipped,
; so the hook never keeps half the emulation, then rethrows.
_LayoutEmulationFlip(Variants, On, HotkeyFn, HotIfFn) {
	Done := 0
	try {
		for Variant in Variants {
			_LayoutEmulationSelect(Variant, HotIfFn)
			HotkeyFn.Call(Variant["name"], On ? "On" : "Off")
			Done += 1
		}
	} catch as Err {
		loop Done {
			Variant := Variants[A_Index]
			try {
				_LayoutEmulationSelect(Variant, HotIfFn)
				HotkeyFn.Call(Variant["name"], On ? "Off" : "On")
			} catch as BackErr {
				try LoggerError("LayoutEmulation", "Variant '{1}' could not be turned back: {2}", Variant["name"], BackErr.Message)
			}
		}
		throw Err
	} finally {
		HotIfFn.Call()
	}
}

_LayoutEmulationSelect(Variant, HotIfFn) {
	if Variant["criterion"]
		HotIfFn.Call(Variant["criterion"])
	else
		HotIfFn.Call()
}
