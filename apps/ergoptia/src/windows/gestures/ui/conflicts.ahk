; gestures/ui/conflicts.ahk

; ==============================================================================
; MODULE: System Gesture Availability (Windows)
; DESCRIPTION:
; Decides which gesture slots are usable. A slot is available when the Windows
; Precision Touchpad settings send the shortcut the app listens for (Ctrl + Win
; + Shift + F1..F10, the generated touchpad table). The menu greys out every
; other slot with the reason, so no separate verification submenu exists.
;
; FEATURES & RATIONALE:
; 1. Read-only: a registry read of at most a few values per slot, cheap enough
;    to run whenever the gestures menu is built or opened.
; 2. One predicate, GestureSystemSlotConfigured, shared by the menu build and
;    the open-time check; a missing key or value means "not assigned".
; 3. Re-evaluated at three moments: every menu build, the open of the Gestures
;    submenu (a stale tray is rebuilt once), and after the app's rewrites or
;    restores the registry.
; 4. A registry read that fails is an ERROR and leaves the slots greyed with
;    their own reason; it is never treated as "available".
; ==============================================================================

; Session owner. Kept behind an accessor so include order cannot reset it.
; "menu" is the HMENU of the published Gestures submenu (0 before its build).
GestureSystemState() {
	static State := Map("slots", Map(), "ready", false, "menu", 0)
	return State
}

; Removes the "notice dismissed" entries of the gesture notice this build no
; longer has. They live in the registry-backed Storage, which the config.toml
; migration registry cannot address, so boot sweeps them; an empty sweep costs
; one enumeration of a few values and a failure only leaves them for the next boot.
; @param EnumValuesFn {Func|Integer} Test seam for the registry enumeration.
; @param DeleteFn {Func|Integer} Test seam for the deletion of one entry.
; @returns {Integer} The number of entries removed.
GestureSystemRetireDismissals(EnumValuesFn := 0, DeleteFn := 0) {
	static Prefix := "gesture_conflict_dismissed."
	if !_ST_EnumerateKeys(&Names, EnumValuesFn)
		return 0
	Removed := 0
	for Name in Names {
		if !(SubStr(Name, 1, StrLen(Prefix)) == Prefix)
			continue
		if IsObject(DeleteFn) ? DeleteFn.Call(Name) : ST_Delete(Name)
			Removed += 1
		else
			try LoggerError("gestures.status", "The retired entry '{1}' could not be removed.", Name)
	}
	if Removed
		try LoggerInfo("gestures.status", "Removed {1} retired gesture notice entry(ies).", Removed)
	return Removed
}

; Checks all fields needed for one slot, including its family and modifier mask.
; Read is injectable and returns an empty string for absent registry values.
GestureSystemSlotConfigured(Slot, Read) {
	global GESTURE_REG_ACTIONS, GESTURE_REG_KEY_PARAMS_NAMES, GESTURE_REG_KEY_PARAMS
	global GESTURE_REG_ENABLE_NAMES, GESTURE_REG_CUSTOM_TAP_NAMES, GESTURE_REG_FAMILY_ENABLES
	global GESTURE_REG_CUSTOM_VALUE, GESTURE_REG_CUSTOM_TAP_VALUE
	if !GESTURE_REG_ACTIONS.Has(Slot)
		return false
	Expected := Map(GESTURE_REG_FAMILY_ENABLES[Slot], GESTURE_REG_CUSTOM_VALUE,
		GESTURE_REG_ACTIONS[Slot], GESTURE_REG_CUSTOM_VALUE,
		GESTURE_REG_KEY_PARAMS_NAMES[Slot], GESTURE_REG_KEY_PARAMS[Slot])
	if GESTURE_REG_ENABLE_NAMES.Has(Slot)
		Expected[GESTURE_REG_ENABLE_NAMES[Slot]] := GESTURE_REG_CUSTOM_VALUE
	if GESTURE_REG_CUSTOM_TAP_NAMES.Has(Slot)
		Expected[GESTURE_REG_CUSTOM_TAP_NAMES[Slot]] := GESTURE_REG_CUSTOM_TAP_VALUE
	for Name, Value in Expected {
		Actual := Read.Call(Name)
		if !(Actual is Integer) || Actual != Value
			return false
	}
	return true
}

; The real registry reader: a value or a whole key that does not exist reads as
; an empty string, which the predicate counts as "not assigned".
; @param Path {String} Registry key path (the generated GESTURE_REG_PATH).
; @return {Func} fn(Name) returning the value or "".
GestureSystemRegistryReader(Path) {
	return (Name) => RegRead(Path, Name, "")
}

; Reads every slot once. Nothing is published, so a caller can compare the
; result with the cached state before deciding to rebuild.
; @param Read {Func|0} Injectable reader; the real registry when omitted.
; @return {Map} slot => Boolean availability; throws when the read is refused.
GestureSystemReadSnapshot(Read := 0) {
	global GESTURE_REG_PATH, GESTURE_SLOTS
	if !IsObject(Read)
		Read := GestureSystemRegistryReader(GESTURE_REG_PATH)
	Snapshot := Map()
	for _, Slot in GESTURE_SLOTS
		Snapshot[Slot] := GestureSystemSlotConfigured(Slot, Read)
	return Snapshot
}

; Reads the registry and publishes the snapshot as a whole, or marks the state
; unverified when the read fails.
; @param Read {Func|0} Injectable reader; the real registry when omitted.
; @return {Boolean} True when a complete snapshot was published.
GestureSystemRefresh(Read := 0) {
	LoggerStart("gestures.status", "Reading system gesture settings…")
	try {
		Candidate := GestureSystemReadSnapshot(Read)
	} catch as Err {
		GestureSystemState()["ready"] := false
		LoggerError("gestures.status", "System gesture settings could not be read: {1}.", Err.Message)
		return false
	}
	State := GestureSystemState()
	State["slots"] := Candidate
	State["ready"] := true
	LoggerSuccess("gestures.status", "System gesture settings cached.")
	return true
}

; Whether the cached snapshot says the system sends Ergopti's shortcut for a slot.
; An unverified state is never "available".
; @param Slot {String} Gesture slot id.
; @return {Boolean}
GestureSystemSlotAvailable(Slot) {
	State := GestureSystemState()
	return State["ready"] && State["slots"].Get(Slot, false)
}

; The locale key of why a slot is greyed; empty for an available slot. The
; menu row shows only the head of its text (the words before its colon), the
; « Infos… » dialog the whole of it.
; @param Slot {String} Gesture slot id.
; @return {String} Locale key, or "".
GestureSystemUnavailableReasonKey(Slot) {
	if GestureSystemSlotAvailable(Slot)
		return ""
	return GestureSystemState()["ready"]
		? "gestures.system.slot_unavailable"
		: "gestures.system.slot_unverified"
}

; The full reason a greyed slot has; empty for an available slot.
; @param Slot {String} Gesture slot id.
; @return {String} Localized reason.
GestureSystemUnavailableReason(Slot) {
	Key := GestureSystemUnavailableReasonKey(Slot)
	return Key != "" ? t(Key) : ""
}

; The full reasons of the greyed slots in the cached snapshot, each once, in
; slot order; reads no registry.
; @return {Array} Localized reasons.
GestureSystemUnavailableReasons() {
	global GESTURE_SLOTS
	Seen := Map()
	Reasons := []
	for _, Slot in GESTURE_SLOTS {
		Key := GestureSystemUnavailableReasonKey(Slot)
		if Key == "" || Seen.Has(Key)
			continue
		Seen[Key] := true
		Reasons.Push(t(Key))
	}
	return Reasons
}

; Re-reads the registry after the app rewrote it and rebuilds the tray when the
; availability changed. Deferred so the caller never waits on a rebuild.
GestureSystemRequestRefresh(*) {
	SetTimer(_GestureSystemRefreshAndRebuild, -1)
}

_GestureSystemRefreshAndRebuild(Read := 0, Rebuild := 0) {
	State := GestureSystemState()
	Before := State["ready"] ? State["slots"] : 0
	GestureSystemRefresh(Read)
	; A published menu can also have been built while the state was unverified.
	if State["menu"] && !_GestureSystemSameSnapshot(Before, State["ready"] ? State["slots"] : 0) {
		if IsObject(Rebuild)
			Rebuild.Call()
		else
			RebuildTrayMenu()
	}
}

; True when two availability snapshots (or two "unverified" states) agree.
_GestureSystemSameSnapshot(A, B) {
	if !IsObject(A) || !IsObject(B)
		return !IsObject(A) && !IsObject(B)
	if A.Count != B.Count
		return false
	for Slot, Available in A {
		if !B.Has(Slot) || B[Slot] != Available
			return false
	}
	return true
}

; WM_INITMENUPOPUP: the Gestures submenu is about to open. A change made behind
; The app's back (Windows Settings, another tool) shows in the next build, so a
; stale tray is closed and rebuilt once instead of showing a wrong row.
GestureSystemOnInitPopup(Handle, *) {
	_GestureSystemCheckPopup(Handle)
}

_GestureSystemCheckPopup(Handle, Read := 0, Cancel := 0, Schedule := 0) {
	State := GestureSystemState()
	if !State["menu"] || Handle != State["menu"]
		return
	try {
		Fresh := GestureSystemReadSnapshot(Read)
	} catch as Err {
		LoggerError("gestures.status", "System gesture settings could not be read on menu open: {1}.", Err.Message)
		Fresh := 0
	}
	if _GestureSystemSameSnapshot(State["ready"] ? State["slots"] : 0, Fresh)
		return
	LoggerInfo("gestures.status", "The system gesture settings changed since the menu was built; rebuilding it.")
	if !IsObject(Fresh)
		State["ready"] := false
	if IsObject(Cancel)
		Cancel.Call()
	else
		TrayMenuCancelNavigation()
	if IsObject(Schedule)
		Schedule.Call()
	else
		SetTimer(RebuildTrayMenu, -1)
}

; Removes the open-time check when the driver exits, before its variables are
; freed (MenuPopulation_Shutdown explains why an exit can meet an open menu).
GestureSystemUnwatchMenu() {
	OnMessage(0x117, GestureSystemOnInitPopup, 0)
}

; Registers the open-time check once and remembers which HMENU it guards.
; @param MenuObj {Menu} The Gestures submenu just built.
GestureSystemWatchMenu(MenuObj) {
	static Registered := false
	GestureSystemState()["menu"] := MenuObj.Handle
	if !Registered {
		OnMessage(0x117, GestureSystemOnInitPopup)
		Registered := true
	}
}
