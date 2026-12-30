; platform/input/key_state.ahk

; ==============================================================================
; MODULE: KeyState Adapter (AutoHotkey)
; DESCRIPTION:
; AHK v2 implementation of the KeyState port contract. Wraps the AHK v2
; built-in GetKeyState() behind two stable functions so tap-hold logic and
; modifier-detection routines can query physical key state without coupling
; to AHK-specific function syntax.
;
; NAMING CONVENTION:
; Port method  → AHK name mapping:
;   KS_IsDown(keyName) → KS_IsDown(KeyName)
;   KS_IsUp(keyName)   → KS_IsUp(KeyName)
;
; PHYSICAL MODE:
; Both port functions use the "P" (physical) mode exclusively. The separate
; Windows-local startup observation reads the native CapsLock toggle; it
; does not extend the cross-platform physical KeyState contract.
;
; FAIL-SAFE:
; GetKeyState is wrapped in try/catch. An unknown key name or any AHK error
; returns 0 (false) from KS_IsDown and 1 (true) from KS_IsUp — an absent key
; is treated as "not pressed".
; ==============================================================================



; ERGOPTI_NAV_KEY_REAL_DOWN and ERGOPTI_NAV_KEY_HIDDEN of platform/native/nav_event_owner.h.
global KS_NATIVE_KEY_REAL_DOWN := 0x01
global KS_NATIVE_KEY_HIDDEN := 0x02
; The key's scan code on every layout, including those that map it to Kana.
global KS_SC_RIGHT_ALT := 0x138

; ===========================================
; ===========================================
; ======= 1/ Adapter Functions ==============
; ===========================================
; ===========================================

; Returns 1 when the key is physically held down, 0 otherwise.
; An unknown key name or any GetKeyState error yields 0 (not pressed).
; @param KeyName {String} Platform key identifier (e.g. "SC038", "LShift").
; @return {Integer} 1 if the key is currently down, 0 otherwise.
KS_IsDown(KeyName) {
	try {
		return GetKeyState(KeyName, "P") ? 1 : 0
	} catch {
		return 0
	}
}

; Returns 1 when the key is not physically held down, 0 otherwise.
; Equivalent to !KS_IsDown(KeyName) — exists so call sites read naturally.
; @param KeyName {String} Platform key identifier (e.g. "SC038", "LShift").
; @return {Integer} 1 if the key is currently up, 0 if it is down.
KS_IsUp(KeyName) {
	try {
		return GetKeyState(KeyName, "P") ? 0 : 1
	} catch {
		return 1
	}
}

; The native press ledger, bound once the owner's DLL has started; 0 before. It
; answers what AutoHotkey cannot see: a press the owner captured or consumed, or
; replayed with its marker, never reaches the physical state (see the "Native
; press ledger" section of {ergoptia.docs}/design/windows-input-hooks.md).
; @param Bind {Func} Optional: replaces the query, taking a scan code and giving
;        an object with flags and sequence.
; @return {Func|Integer} The query, or 0 while no owner has started.
KS_NativeKeyPressPort(Bind := unset) {
	static Query := 0
	if IsSet(Bind)
		Query := Bind
	return Query
}

; What the ledger holds for one key, or 0 with no owner or no scan code.
_KS_NativeKeyPress(KeyName) {
	Query := KS_NativeKeyPressPort()
	if !Query
		return 0
	; A layout that maps right Alt to Kana gives VK_RMENU no scan code, and the
	; standard AltGr check names that key: the ledger holds it by its own code.
	global KS_SC_RIGHT_ALT
	Sc := KeyName = "RAlt" ? KS_SC_RIGHT_ALT : GetKeySC(KeyName)
	if !(Sc > 0 && Sc <= 0x1FF)
		return 0
	; This runs in #HotIf criteria: a ledger that fails must never take a key with it.
	; Without it the physical state answers and the catalogue decides the order.
	try return Query.Call(Sc)
	catch as Err {
		static Reported := false
		if !Reported {
			Reported := true
			try LoggerError("KeyState", "The press ledger cannot be read ({1}): keys read as AutoHotkey sees them.", Err.Message)
		}
		return 0
	}
}

; Why the press ledger's native owner could not start, "" while it runs or was
; never refused. The keyboard core's tray status row reads it
; (_MI_StageKeyboardCoreStatus): a log warning alone left a degraded keyboard
; invisible. KeyboardArbiterEnsureForLedger is its only writer.
; @param Detail {String} Optional: the new failure, "" when the owner runs.
; @return {String}
KS_LedgerFailure(Detail := unset) {
	static Failure := ""
	if IsSet(Detail) {
		if !(Detail is String)
			throw TypeError("The press ledger failure must be a string.")
		Failure := Detail
	}
	return Failure
}

; Starts the owner of the press ledger, whatever the AI's state. A hook that cannot
; install is no broken keyboard: first keys fall back to the catalogue order, and
; the tray shows the problem until a later start succeeds. A pause or a start
; already in progress is no failure. The boot starts it before the configured
; tray root is built, and a resume before the root is rebuilt for the pause
; state, so the row follows without a rebuild of its own.
; @param StartFn {Func} Test seam, LLM_NavEventOwner_EnsureStarted by default.
; @param FailureFn {Func} Test seam, LLM_NavEventOwner_LastStartFailure by default.
; @return {Boolean} Whether the owner runs.
KeyboardArbiterEnsureForLedger(StartFn := 0, FailureFn := 0) {
	Started := false
	Failure := ""
	try Started := HasMethod(StartFn, "Call") ? StartFn.Call() : LLM_NavEventOwner_EnsureStarted()
	catch as Err {
		Failure := Err.Message
		LoggerError("KeyboardArbiter", "stage=ledger_start outcome=raised detail={1}.", Err.Message)
	}
	if Started {
		if KS_LedgerFailure() != "" {
			KS_LedgerFailure("")
			LoggerSuccess("KeyboardArbiter", "stage=ledger_start outcome=recovered: the keyboard core problem leaves the tray.")
		}
		return true
	}
	LoggerWarn("KeyboardArbiter", "stage=ledger_start outcome=not_started: first keys follow the catalogue order.")
	if Failure == ""
		Failure := HasMethod(FailureFn, "Call") ? FailureFn.Call() : LLM_NavEventOwner_LastStartFailure()
	if (Failure is String) && Failure != "" {
		KS_LedgerFailure(Failure)
		LoggerWarn("KeyboardArbiter", "[diagnosis] code=keyboard_core_degraded detail={1}: the tray shows the problem.", Failure)
	}
	return false
}

; Returns 1 when the key is held for the user: physically down for AutoHotkey,
; or held in the native ledger through a press it never saw. A consumer that
; must treat a replayed edge as physical reads this one, not KS_IsDown.
; @param KeyName {String} Platform key identifier (e.g. "SC138", "RAlt").
; @return {Integer} 1 if the key is held, 0 otherwise.
KS_IsHeld(KeyName) {
	global KS_NATIVE_KEY_HIDDEN
	if KS_IsDown(KeyName)
		return 1
	Press := _KS_NativeKeyPress(KeyName)
	return (Press && (Press.flags & KS_NATIVE_KEY_HIDDEN)) ? 1 : 0
}

; Whether the ledger holds the real key behind a shared scan code, as opposed to
; a system alias of it (the fake LCtrl of AltGr, which AutoHotkey's physical state
; cannot tell from the real one). A missed release is forgotten by the ledger on
; Ctrl+Alt+Del and on every desktop switch, so it cannot stay real here.
; @param KeyName {String} Platform key identifier.
; @return {Integer} 1 real, 0 not real, -1 unknown: no owner is running.
KS_RealPressState(KeyName) {
	global KS_NATIVE_KEY_REAL_DOWN
	Press := _KS_NativeKeyPress(KeyName)
	if !IsObject(Press)
		return -1
	return (Press.flags & KS_NATIVE_KEY_REAL_DOWN) ? 1 : 0
}

; How often a wait for a press only the ledger holds looks at it.
global KS_WAIT_RELEASED_POLL_MS := 10

; Whether Windows holds a key that AutoHotkey never saw physically down and
; that the driver does not hold itself: a press another program injected and
; the driver passed through. A remapper does this (PowerToys or an OEM tool
; turning the Copilot key, Win+Shift+F23, into Ctrl): AutoHotkey counts
; injected input as never physical (hook.cpp KeybdEventIsPhysical), while the
; system holds the key until the remapper's release. A tap-hold's own
; synthetic hold of the same key (_TH_SyntheticHeldKeys) is no such press, or
; a physical press released before its thread ran would wait for that hold.
; @param KeyName {String} Platform key identifier.
; @param PhysicalFn {Func|0} Test seam answering whether the key is physically
;        down; GetKeyState's "P" mode by default.
; @return {Boolean}
KS_ForeignPressHeld(KeyName, PhysicalFn := 0) {
	global _TH_SyntheticHeldKeys
	try {
		if PhysicalFn ? PhysicalFn.Call(KeyName) : GetKeyState(KeyName, "P")
			return false
		Vk := GetKeyVK(KeyName)
		if !(Vk > 0) || !(DllCall("GetAsyncKeyState", "Int", Vk, "Short") & 0x8000)
			return false
		if IsSet(_TH_SyntheticHeldKeys) && (_TH_SyntheticHeldKeys is Map) {
			for Name in _TH_SyntheticHeldKeys {
				if (GetKeyVK(Name) == Vk)
					return false
			}
		}
		return true
	} catch {
		return false
	}
}

; Waits for a key to come up, for a bounded time. AutoHotkey's KeyWait answers at once
; for a press it never saw physically, which made every such press a zero-length
; bounce and dropped its tap. Two such presses are watched elsewhere: one replayed
; after a terminal expansion in the ledger, whose release comes with the replay or
; from a reset (Ctrl+Alt+Del, a desktop switch), and one another program injected
; in the system's key state (KS_ForeignPressHeld): a Copilot key remapped to Ctrl
; kept its Ctrl hold but never tapped (field report, 2026-12-15). Any other press
; is exactly a KeyWait, so its duration does not change. The bound stands either
; way: a release nobody sees costs the timeout, never a stuck key.
; @param KeyName {String} Platform key identifier.
; @param TimeoutSec {Number} The longest wait, in seconds.
; @param Ports {Map} Test seams: "key_wait"(Options), "tick"(), "sleep"(Ms), and
;        optionally "foreign_held"(KeyName) for KS_ForeignPressHeld.
; @return {Boolean} True when the key came up, false at the timeout.
KS_WaitReleased(KeyName, TimeoutSec, Ports := 0) {
	global KS_NATIVE_KEY_HIDDEN, KS_WAIT_RELEASED_POLL_MS
	Press := _KS_NativeKeyPress(KeyName)
	if (Press && (Press.flags & KS_NATIVE_KEY_HIDDEN)) {
		Held := KS_IsHeld
	} else {
		Foreign := (Ports is Map) && Ports.Has("foreign_held") ? Ports["foreign_held"] : KS_ForeignPressHeld
		if !Foreign.Call(KeyName) {
			; One call for the port and the real wait, so the bound the test sees is ours.
			WaitFn := (Ports is Map) ? Ports["key_wait"] : (Options) => KeyWait(KeyName, Options)
			return WaitFn.Call("T" . TimeoutSec)
		}
		Held := Foreign
	}
	Tick := (Ports is Map) ? Ports["tick"] : () => A_TickCount
	Wait := (Ports is Map) ? Ports["sleep"] : Sleep
	Start := Tick.Call()
	while Held.Call(KeyName) {
		if (Tick.Call() - Start >= TimeoutSec * 1000)
			return false
		Wait.Call(KS_WAIT_RELEASED_POLL_MS)
	}
	return true
}

; KS_IsHeld for either Shift: one scan code cannot name both.
; @return {Integer} 1 if a Shift is held, 0 otherwise.
KS_ShiftIsHeld() {
	return (KS_IsHeld("SC02A") || KS_IsHeld("SC036")) ? 1 : 0
}

; The press number of a key held now: higher means pressed later. 0 when the
; ledger never saw this press, so an order read from it is known only when every
; key compared has a number.
; @param KeyName {String} Platform key identifier.
; @return {Integer} The press number, or 0.
KS_PressSequence(KeyName) {
	Press := _KS_NativeKeyPress(KeyName)
	return Press ? Press.sequence : 0
}

; Captures native CapsLock intent once before callbacks can write the LED.
; This Windows-local observation has no include-position globals and keeps
; native read failures visible; physical key state is a different contract.
; @return {Boolean} The native toggle state; throws when observation fails.
KS_CapsLockToggleState() {
	return GetKeyState("CapsLock", "T") ? true : false
}

; Returns the wrap-safe tick epoch of the most recent physical keyboard or
; mouse input. A_TimeIdlePhysical ignores AutoHotkey-generated input while the
; hooks are installed, so a deferred output can distinguish the physical event
; which authorized it from any later user action without observing SendInput.
; This is Windows-local state, not part of the cross-platform KeyState port.
; Both values read the same clock: a tick between the two reads moved the epoch
; back, and the caller took it for a new key. They are read again until none does.
; @param TickFn {Func|0} Test seam for A_TickCount.
; @param IdleFn {Func|0} Test seam for A_TimeIdlePhysical.
; @return {Integer} Unsigned 32-bit A_TickCount epoch.
KS_GetPhysicalInputEpoch(TickFn := 0, IdleFn := 0) {
	Loop {
		Tick := TickFn ? TickFn.Call() : A_TickCount
		Idle := IdleFn ? IdleFn.Call() : A_TimeIdlePhysical
		if (TickFn ? TickFn.Call() : A_TickCount) == Tick
			return (Tick - Idle) & 0xFFFFFFFF
	}
}

; Monotonic user-intent generation advanced by HookDispatcher before it fans out
; a physical key-down, mouse-down or wheel action. Unlike A_TimeIdlePhysical it
; deliberately ignores the matching key/button release: a deferred action
; authorized by Tab must not cancel itself merely because Tab comes back up.
; SendInput is invisible to the dispatcher's InputHook, so the generation also
; stays stable across the atomic output which consumes an admission ticket.
global _KS_PhysicalInputGeneration := 0
global _KS_LastPhysicalKeyVk := -1
global _KS_LastPhysicalKeySc := -1
global _KS_LastPhysicalKeyEpoch := -1
global _KS_LastPhysicalKeySources := Map()

; Record one key-down seen by either of the driver's two InputHooks. The prefix
; watcher is started after HookDispatcher and therefore normally receives the
; same physical event first. The physical idle epoch identifies that key-down;
; a source-set then collapses its two callbacks into one generation. A later
; same-key event has a new epoch even if one hook missed the preceding event, so
; stale peer state cannot consume it. This remains correct if hook order flips.
KS_RecordPhysicalKeyDown(VK, SC, Source, EventEpoch := unset) {
	global _KS_PhysicalInputGeneration
	global _KS_LastPhysicalKeyVk, _KS_LastPhysicalKeySc
	global _KS_LastPhysicalKeyEpoch, _KS_LastPhysicalKeySources
	if !(VK is Integer) or !(SC is Integer)
		throw TypeError("Physical key identity must be integer VK/SC values.")
	if !(Source is String) or (Source != "prefix" and Source != "dispatcher")
		throw ValueError("Physical key source must be 'prefix' or 'dispatcher'.")
	if !IsSet(EventEpoch)
		EventEpoch := KS_GetPhysicalInputEpoch()
	if !(EventEpoch is Integer)
		throw TypeError("Physical key event epoch must be an integer.")
	PreviousCritical := Critical("On")
	try {
		IsPeerCallback := (_KS_LastPhysicalKeyVk == VK
			and _KS_LastPhysicalKeySc == SC
			and _KS_LastPhysicalKeyEpoch == EventEpoch
			and !_KS_LastPhysicalKeySources.Has(Source))
		if IsPeerCallback {
			_KS_LastPhysicalKeySources[Source] := true
			return _KS_PhysicalInputGeneration
		}
		_KS_PhysicalInputGeneration += 1
		_KS_LastPhysicalKeyVk := VK
		_KS_LastPhysicalKeySc := SC
		_KS_LastPhysicalKeyEpoch := EventEpoch
		_KS_LastPhysicalKeySources := Map(Source, true)
		return _KS_PhysicalInputGeneration
	} finally {
		Critical(PreviousCritical)
	}
}

; Pointer intent has only the dispatcher owner, so every call is a distinct
; action. Clear the pending key pair as well: if a yielded key callback really
; lets pointer input land before its peer hook, the peer must not reuse the old
; admission ticket after that intervening action.
KS_RecordPhysicalInput() {
	global _KS_PhysicalInputGeneration
	global _KS_LastPhysicalKeyVk, _KS_LastPhysicalKeySc
	global _KS_LastPhysicalKeyEpoch, _KS_LastPhysicalKeySources
	PreviousCritical := Critical("On")
	try {
		_KS_PhysicalInputGeneration += 1
		_KS_LastPhysicalKeyVk := -1
		_KS_LastPhysicalKeySc := -1
		_KS_LastPhysicalKeyEpoch := -1
		_KS_LastPhysicalKeySources := Map()
		return _KS_PhysicalInputGeneration
	} finally {
		Critical(PreviousCritical)
	}
}

KS_GetPhysicalInputGeneration() {
	global _KS_PhysicalInputGeneration
	return _KS_PhysicalInputGeneration
}


/**
 * The existing context-reset class shared by prefix and prediction observers.
 * The caller still owns Space handling and configurable boundary policies.
 * @param {Integer} VK The native virtual-key code.
 * @returns {Boolean} True when this key makes the caret context unknowable.
 */
KS_IsContextResetKey(VK) {
	if !(VK is Integer)
		throw TypeError("Context reset requires an integer virtual key.")
	static ResetVKs := Map(
		; VK_BACK is deliberately ABSENT: backspace decrements both buffers
		; rather than wiping the preview — each observer owns that edit.
		0x09, true,  ; VK_TAB
		0x0D, true,  ; VK_RETURN
		0x1B, true,  ; VK_ESCAPE
		0x20, true,  ; VK_SPACE
		; Hotstring word resets still depend on hotstrings.arrow_resets_word.
		0x25, true,  ; VK_LEFT
		0x26, true,  ; VK_UP
		0x27, true,  ; VK_RIGHT
		0x28, true,  ; VK_DOWN
		; The rest of the navigation cluster. The engine's own contract lists
		; these as buffer-invalidating, but only the arrows were ever enumerated
		; here — so typing "bonjour ia", pressing Home and typing "." fired
		; ia -> IA with {BackSpace 3} at line start and ate three characters of
		; unrelated text. Delete and Insert belong with them: both rewrite the
		; document by an amount this watcher cannot observe.
		0x21, true,  ; VK_PRIOR  (PgUp)
		0x22, true,  ; VK_NEXT   (PgDn)
		0x23, true,  ; VK_END
		0x24, true,  ; VK_HOME
		0x2D, true,  ; VK_INSERT
		0x2E, true,  ; VK_DELETE
	)
	return ResetVKs.Has(VK)
}





; =========================================
; =========================================
; ======= 2/ Keyboard Layout Probes =======
; =========================================
; =========================================

; Win32 keyboard-layout probes used at boot to detect the active layout and the
; physical scancodes behind logical keys. These wrap MapVirtualKeyExW / ToUnicodeEx
; / SystemParametersInfo so every layout-detection DllCall lives in this adapter
; instead of being inlined in the boot sequence. They are Windows-specific and so
; are NOT part of the cross-platform KeyState port contract (isDown/isUp).

; Resolves the active HKL via a 3-step cascade: the foreground window's layout,
; then the AHK thread's own layout, then the system default input language. At
; tray-only startup there may be no foreground window, hence the fallbacks.
; @param ForegroundFn {Func|0} Test seam for the foreground window's layout.
; @param ThreadFn {Func|0} Test seam for this thread's layout.
; @return {Integer} The resolved HKL, or 0 when none could be obtained.
KS_ResolveKeyboardLayout(ForegroundFn := 0, ThreadFn := 0) {
	; Same fail-safe contract as KS_IsDown/KS_IsUp above: an unguarded DllCall
	; failure at boot must degrade to the documented "could not resolve" return
	; (0), not propagate uncaught and abort the boot sequence.
	try {
		local hkl := ForegroundFn ? ForegroundFn.Call() : GetForegroundKeyboardLayout()
		if hkl = 0
			hkl := ThreadFn ? ThreadFn.Call()
				: DllCall("GetKeyboardLayout", "UInt", DllCall("GetCurrentThreadId", "UInt"), "Ptr")
		if hkl = 0 {
			; SPI_GETDEFAULTINPUTLANG = 0x0059; pvParam receives an HKL.
			local buf := Buffer(A_PtrSize, 0)
			DllCall("SystemParametersInfo", "UInt", 0x0059, "UInt", 0, "Ptr", buf, "UInt", 0)
			hkl := NumGet(buf, 0, "Ptr")
		}
		return hkl
	} catch as e {
		try LoggerError("KeyState", "KS_ResolveKeyboardLayout failed: {1}.", e.Message)
		return 0
	}
}

; Win32 names for the AltGr probe (MapVirtualKeyExW), defined once.
global KS_VK_RMENU := 0xA5
global KS_MAPVK_VK_TO_VSC_EX := 4
global KS_MAPVK_VSC_TO_VK_EX := 3
; Extended scan code of the physical AltGr key (right Alt position).
global KS_SC_ALTGR_EXTENDED := 0xE038

; Probes layout Hkl for the AltGr family, once, and returns what decided it.
; VK_RMENU reverse-probes to a scan code (typically 0xE038) on a standard AltGr
; layout (bépo, AZERTY, US-International) and on QWERTY; on a Kana-style
; KbdEdit/MSKLC remap the AltGr key sits on another virtual key (VK_OEM_8,
; VK_KANA, ...) and VK_RMENU has no scan code at all. The forward lookup of the
; AltGr scan code gives the virtual key the layout puts that key on, which a
; Send must name on a Kana layout (KS_AltGrSendKey). The reverse direction
; proved more reliable than the forward one for the family itself: the forward
; lookup behaved inconsistently across bépo HKLs.
; Never probes HKL 0, which MapVirtualKeyExW reads as HKL_PREV (another loaded
; layout), and a layout that maps neither direction (an invalid HKL answers 0
; to both) is reported as unknown ("valid" false), never as a Kana layout: a
; lone 0 from the reverse probe used to be enough to pick the Kana family.
; "altgr_level" tells an AltGr layout (AZERTY, bépo: Ctrl+Alt types characters,
; and right Alt comes with a fake LCtrl) from one without (QWERTY: right Alt is
; a plain Alt), which the family flag cannot: both keep VK_RMENU.
; @param Hkl {Integer} Keyboard layout handle; 0 is refused.
; @param MapFn {Func} Test seam taking (Code, MapType, Hkl), MapVirtualKeyExW
;        by default.
; @param AltGrLevelFn {Func} Test seam taking Hkl, KS_LayoutHasAltGrLevel by
;        default.
; @return {Map} "hkl", "rmenu_sc" (0 = VK_RMENU unmapped), "altgr_vk", "valid"
;         (the layout knows the AltGr key one way or the other), "kana"
;         (VK_RMENU unmapped while the AltGr key has a virtual key) and
;         "altgr_level".
KS_ProbeAltGrLayout(Hkl, MapFn := 0, AltGrLevelFn := 0) {
	global KS_VK_RMENU, KS_MAPVK_VK_TO_VSC_EX, KS_MAPVK_VSC_TO_VK_EX, KS_SC_ALTGR_EXTENDED
	if (Hkl == 0)
		throw ValueError("The AltGr layout probe needs a keyboard layout; HKL 0 is another loaded layout (HKL_PREV).", -1)
	if !IsObject(MapFn)
		MapFn := (Code, MapType, Layout) => DllCall("MapVirtualKeyExW", "UInt", Code, "UInt", MapType, "Ptr", Layout, "UInt")
	RMenuSc := MapFn.Call(KS_VK_RMENU, KS_MAPVK_VK_TO_VSC_EX, Hkl)
	AltGrVk := MapFn.Call(KS_SC_ALTGR_EXTENDED, KS_MAPVK_VSC_TO_VK_EX, Hkl)
	if !IsObject(AltGrLevelFn)
		AltGrLevelFn := KS_LayoutHasAltGrLevel
	return Map("hkl", Hkl, "rmenu_sc", RMenuSc, "altgr_vk", AltGrVk,
		"valid", RMenuSc != 0 or AltGrVk != 0,
		"kana", RMenuSc == 0 and AltGrVk != 0,
		"altgr_level", AltGrLevelFn.Call(Hkl))
}

; Whether Ctrl+Alt types something on layout Hkl: a character or a dead key on
; one of the character keys (digits, letters, OEM punctuation), which is the
; AltGr level of an AltGr layout. QWERTY has none (measured on this machine:
; AZERTY 13 keys, bépo 45, the Ergopti Kana layout 0). ToUnicodeEx runs with
; flag 0x4 so no dead-key state is left behind.
; @param Hkl {Integer} Keyboard layout handle.
; @return {Boolean}
KS_LayoutHasAltGrLevel(Hkl) {
	static CtrlAltVks := [0x11, 0x12, 0xA2, 0xA5] ; VK_CONTROL, VK_MENU, VK_LCONTROL, VK_RMENU
	static KeyRanges := [[0x30, 0x39], [0x41, 0x5A], [0xBA, 0xC0], [0xDB, 0xDF], [0xE2, 0xE2]]
	State := Buffer(256, 0)
	for _, Vk in CtrlAltVks
		NumPut("UChar", 0x80, State, Vk)
	Chars := Buffer(32, 0)
	for _, Range in KeyRanges {
		Vk := Range[1]
		while (Vk <= Range[2]) {
			Sc := DllCall("MapVirtualKeyExW", "UInt", Vk, "UInt", 0, "Ptr", Hkl, "UInt")
			if (Sc and DllCall("ToUnicodeEx", "UInt", Vk, "UInt", Sc, "Ptr", State,
					"Ptr", Chars, "Int", 8, "UInt", 0x4, "Ptr", Hkl, "Int") != 0)
				return true
			Vk += 1
		}
	}
	return false
}

; The probe record that decides the AltGr family now (keyboard/engine/keys/altgr_family.ahk):
; the KS_ProbeAltGrLayout result of the current layout plus "source" ("probe",
; "override" when the TOML flag decided, "unresolved" when no layout could be
; read). Seeded here as unresolved; HotstringEngineInit replaces it before the
; first hotstring fires, and it then follows the foreground window's layout
; (AltGrFamilyFollow). Every reader below reads it on each call, never a copy.
global _ALTGR_LAYOUT_PROBE := Map("hkl", 0, "rmenu_sc", 0, "altgr_vk", 0,
	"valid", false, "kana", false, "altgr_level", false, "source", "unresolved")

; Whether every AltGr press reaches the hook as the layout's fake LCtrl (scan
; code 0x21D, read as SC01D and recorded as physical) then RAlt: a standard
; AltGr layout, where the layout probe found an AltGr level (AZERTY, bépo). On
; QWERTY right Alt is a plain Alt and adds no LCtrl; a Kana-style AltGr is
; SC138 on another virtual key and adds none either. Read by parse-time #HotIf
; criteria, which are live before this file's globals are assigned.
; @return {Boolean}
KS_AltGrAddsFakeLCtrl() {
	global _ALTGR_KANA_FIXUP, _ALTGR_LAYOUT_PROBE
	return !_ALTGR_KANA_FIXUP and IsSet(_ALTGR_LAYOUT_PROBE) and _ALTGR_LAYOUT_PROBE["altgr_level"]
}

; Whether the layout's AltGr key is an AltGr: a Kana-style AltGr, or right Alt
; on a layout where the layout probe found an AltGr level. On QWERTY right Alt is
; a plain Alt. Read by #HotIf criteria, live before this file's globals are
; assigned.
; @return {Boolean}
KS_LayoutHasAltGr() {
	global _ALTGR_KANA_FIXUP, _ALTGR_LAYOUT_PROBE
	return _ALTGR_KANA_FIXUP or (IsSet(_ALTGR_LAYOUT_PROBE) and _ALTGR_LAYOUT_PROBE["altgr_level"])
}

; AHK key name that presses the active layout's AltGr. Standard AltGr layouts
; put AltGr on VK_RMENU, so "RAlt" is AltGr there. Kana-style remaps
; (_ALTGR_KANA_FIXUP, following the foreground layout) move AltGr to another virtual key and
; leave VK_RMENU without a scan code: a synthetic RAlt is then a plain Alt that
; opens a window's menu bar on release and types nothing on a chord, while the
; physical scan code SC138 still is the layout's AltGr.
; @return {String} "SC138" on a Kana-style layout, otherwise "RAlt".
KS_AltGrKeyName() {
	global _ALTGR_KANA_FIXUP
	return _ALTGR_KANA_FIXUP ? "SC138" : "RAlt"
}

; AHK key name a Send must use to press or release the layout's AltGr key.
; KS_AltGrKeyName stays the key's identity for GetKeyState, KeyWait, the
; hotkeys and the synthetic ledger, but on a Kana-style layout its "SC138" is
; unfit for a Send: AutoHotkey reads a bare SC138 as the right Alt modifier
; (KeyToModifiersLR, case SC_RALT) while it injects the layout's own virtual
; key for that scan code (VK_OEM_8 on the Ergopti layout), which is no
; modifier. At the end of a SendInput it then pressed the right Alt it believed
; missing, a plain Alt on that layout, and left it down: Alt chords instead of
; AltGr characters, and a stuck Alt after the hold. The virtual key the layout
; probe read for the AltGr scan code ("vkDF") injects the same key without that
; bookkeeping. On a layout where right Alt is AltGr, "RAlt" is correct as is.
; @return {String} "vkXX" on a Kana-style layout, "" when the layout probe found
;         no virtual key for it (a Send must then refuse), otherwise "RAlt".
KS_AltGrSendKey() {
	global _ALTGR_KANA_FIXUP, _ALTGR_LAYOUT_PROBE
	if !_ALTGR_KANA_FIXUP
		return "RAlt"
	Vk := _ALTGR_LAYOUT_PROBE["altgr_vk"]
	return Vk ? Format("vk{:X}", Vk) : ""
}

; Whether releasing key Name with nothing typed under it opens a menu: an Alt
; key puts the focused window's menu bar in menu mode, a Win key opens Start.
; RAlt counts: it is a plain Alt wherever right Alt is not AltGr. Such a
; release is masked first (TextSendMenuMask).
; @param Name {String} AHK key name.
; @return {Boolean}
KS_IsMenuModifier(Name) {
	static MenuModifiers := Map("LAlt", true, "RAlt", true, "LWin", true, "RWin", true)
	return MenuModifiers.Has(Name)
}

; Scan code of the key KS_AltGrKeyName presses. A key event is the AltGr key
; when its scan code matches, whatever virtual key the layout gives it: VK_RMENU
; on standard layouts, another one (VK_OEM_8, VK_KANA...) on Kana-style ones.
; @return {Integer} The scan code, extended keys carrying 0x100.
KS_AltGrScanCode() {
	return GetKeySC(KS_AltGrKeyName())
}

; Enumerates base scancodes 0x01-0x7F under Hkl and returns the first whose
; no-modifier output equals TargetChar. ToUnicodeEx is called with wFlags=0x4
; (UNICODE_NOCHAR) so the probe never corrupts pending Win32 dead-key state.
; @param Hkl {Integer} The keyboard layout handle to probe.
; @param TargetChar {String} The character to locate (e.g. the magic-key source).
; @return {Map} Map("scan", SC, "vk", VK); scan = 0 when no scancode matches.
KS_ScanScancodeForChar(Hkl, TargetChar) {
	local keyState := Buffer(256, 0)  ; all modifier keys unpressed
	local foundScan := 0, foundVK := 0
	try {
		; Probe every base scancode. 0x01-0x58 covers all standard keys;
		; extend to 0x7F as a safety margin for exotic layouts.
		Loop 127 {
			local sc := A_Index
			; MAPVK_VSC_TO_VK_EX = 3: extended-key-aware SC -> VK.
			local vk := DllCall("MapVirtualKeyExW", "UInt", sc, "UInt", 3, "Ptr", Hkl, "UInt")
			if vk = 0
				continue
			; Reset buffer before each call - dead-key state can persist across calls.
			local charBuf := Buffer(10, 0)
			local len := DllCall("ToUnicodeEx",
				"UInt", vk, "UInt", sc, "Ptr", keyState,
				"Ptr", charBuf, "Int", 4, "UInt", 0x4, "Ptr", Hkl, "Int")
			if len <= 0
				continue
			local ch := StrGet(charBuf, len, "UTF-16")
			if ch = TargetChar {
				foundScan := sc
				foundVK := vk
				break
			}
		}
	} catch as e {
		try LoggerError("KeyState", "KS_ScanScancodeForChar failed: {1}.", e.Message)
	}
	return Map("scan", foundScan, "vk", foundVK)
}

; Returns VkKeyScanExW's answer for one character in Hkl: the virtual key in the
; low byte, the shift state (1 Shift, 2 Ctrl, 4 Alt) in the high byte.
; @param Hkl {Integer} The keyboard layout handle to probe.
; @param Char {String} One character of the Basic Multilingual Plane.
; @return {Integer} The keystroke, or -1 when the layout has no key for it.
KS_KeyScanForChar(Hkl, Char) {
	return DllCall("VkKeyScanExW", "UShort", Ord(Char), "Ptr", Hkl, "Short")
}

; Returns the scancode of the key that types Char with no Shift, Ctrl or Alt in
; Hkl (VkKeyScanExW high byte 0), or 0 when the character needs a modifier or is
; absent from the layout.
; @param Hkl {Integer} The keyboard layout handle to probe.
; @param Char {String} One character.
; @return {Integer} The scancode, or 0.
KS_DirectScanCodeForChar(Hkl, Char) {
	try {
		local result := DllCall("VkKeyScanExW", "UShort", Ord(Char), "Ptr", Hkl, "Short")
		; -1 (no such key) also carries a non-zero shift state.
		if ((result >> 8) & 0xFF) != 0
			return 0
		; MAPVK_VK_TO_VSC = 0.
		return DllCall("MapVirtualKeyExW", "UInt", result & 0xFF, "UInt", 0, "Ptr", Hkl, "UInt")
	} catch as e {
		try LoggerError("KeyState", "KS_DirectScanCodeForChar failed: {1}.", e.Message)
		return 0
	}
}

; The digit-row keys, 1 to 0: virtual key (VK_1..VK_9, VK_0) and scan code.
global KS_DIGIT_ROW_KEYS := [[0x31, 0x02], [0x32, 0x03], [0x33, 0x04], [0x34, 0x05],
	[0x35, 0x06], [0x36, 0x07], [0x37, 0x08], [0x38, 0x09], [0x39, 0x0A], [0x30, 0x0B]]
; MapVirtualKeyExW map type: virtual key to its unshifted character.
global KS_MAPVK_VK_TO_CHAR := 2

; Whether layout Hkl types the digit 1 only with Shift (AZERTY, bépo), so its
; digit row types symbols unshifted. VkKeyScanExW takes the character itself:
; passed as a string, it read the low bits of the string's address, found no
; such character (-1) on every layout, and the -1's high byte read as Shift, so
; QWERTY and the Ergopti Kana layout counted as shifted too.
; @param Hkl {Integer} Keyboard layout handle; 0 (none read) is not shifted.
; @return {Boolean}
KS_LayoutDigitsAreShifted(Hkl) {
	if (Hkl == 0)
		return false
	Result := DllCall("VkKeyScanExW", "UShort", Ord("1"), "Ptr", Hkl, "Short")
	return Result != -1 and ((Result >> 8) & 0x01) != 0
}

; The character each digit-row key types unshifted on layout Hkl: "&" to "à"
; on AZERTY, the digits themselves on QWERTY. MapVirtualKeyExW (MAPVK_VK_TO_CHAR)
; is what AutoHotkey's GetKeyName reads for these keys, but on the script's own
; thread layout, which need not be the layout the digit row was probed on; this
; reads the probed one. ToUnicodeEx is not used: it answered the digit on
; KbdEdit layouts.
; @param Hkl {Integer} Keyboard layout handle; 0 gives an empty map.
; @return {Map} Scan code -> one-character string; a key with no character is
;         left out.
KS_LayoutDigitRowSymbols(Hkl) {
	global KS_DIGIT_ROW_KEYS, KS_MAPVK_VK_TO_CHAR
	Symbols := Map()
	if (Hkl == 0)
		return Symbols
	for _, Key in KS_DIGIT_ROW_KEYS {
		Char := DllCall("MapVirtualKeyExW", "UInt", Key[1], "UInt", KS_MAPVK_VK_TO_CHAR, "Ptr", Hkl, "UInt") & 0xFFFF
		if (Char >= 0x20)
			Symbols[Key[2]] := Chr(Char)
	}
	return Symbols
}

; What each digit-row key types with Shift on layout Hkl: the digits on AZERTY,
; "!" to ")" on US QWERTY. MapVirtualKeyExW has no Shift level, so this asks
; ToUnicodeEx with Shift down and flag 4, which leaves the kernel keyboard and
; dead-key state untouched. A dead key reads as its accent (the call answers
; -1 with the accent in the buffer); a key typing nothing is left out.
; @param Hkl {Integer} Keyboard layout handle; 0 gives an empty map.
; @return {Map} Scan code -> string.
KS_LayoutDigitRowShiftedSymbols(Hkl) {
	global KS_DIGIT_ROW_KEYS
	Symbols := Map()
	if (Hkl == 0)
		return Symbols
	State := Buffer(256, 0)
	NumPut("UChar", 0x80, State, 0x10) ; VK_SHIFT
	NumPut("UChar", 0x80, State, 0xA0) ; VK_LSHIFT
	Chars := Buffer(32, 0)
	for _, Key in KS_DIGIT_ROW_KEYS {
		Count := DllCall("ToUnicodeEx", "UInt", Key[1], "UInt", Key[2], "Ptr", State,
			"Ptr", Chars, "Int", 16, "UInt", 4, "Ptr", Hkl, "Int")
		if (Count > 0)
			Symbols[Key[2]] := StrGet(Chars, Count, "UTF-16")
		else if (Count < 0)
			Symbols[Key[2]] := StrGet(Chars, 1, "UTF-16")
	}
	return Symbols
}

; What each of the keys Scs types unshifted and with Shift on layout Hkl, read
; as KS_LayoutDigitRowSymbols and KS_LayoutDigitRowShiftedSymbols read the
; digit keys (the edge keys of the number row have no fixed virtual key, so
; theirs is looked up on that layout). A level typing nothing is "".
; @param Hkl {Integer} Keyboard layout handle; 0 gives empty levels.
; @param Scs {Array} Scan codes.
; @return {Map} Scan code -> Map("plain", String, "shift", String).
KS_LayoutKeyLevels(Hkl, Scs) {
	global KS_MAPVK_VK_TO_CHAR
	Levels := Map()
	State := Buffer(256, 0)
	NumPut("UChar", 0x80, State, 0x10) ; VK_SHIFT
	NumPut("UChar", 0x80, State, 0xA0) ; VK_LSHIFT
	Chars := Buffer(32, 0)
	for _, Sc in Scs {
		Plain := "", Shift := ""
		Vk := Hkl == 0 ? 0 : DllCall("MapVirtualKeyExW", "UInt", Sc, "UInt", 3, "Ptr", Hkl, "UInt")
		if (Vk != 0) {
			Char := DllCall("MapVirtualKeyExW", "UInt", Vk, "UInt", KS_MAPVK_VK_TO_CHAR, "Ptr", Hkl, "UInt") & 0xFFFF
			if (Char >= 0x20)
				Plain := Chr(Char)
			Count := DllCall("ToUnicodeEx", "UInt", Vk, "UInt", Sc, "Ptr", State,
				"Ptr", Chars, "Int", 16, "UInt", 4, "Ptr", Hkl, "Int")
			if (Count > 0)
				Shift := StrGet(Chars, Count, "UTF-16")
			else if (Count < 0)
				Shift := StrGet(Chars, 1, "UTF-16")
			; A control character (Ctrl-like output of some layouts) types nothing.
			if (Shift != "" && Ord(Shift) < 0x20)
				Shift := ""
		}
		Levels[Sc] := Map("plain", Plain, "shift", Shift)
	}
	return Levels
}

; Translates a scancode into its virtual key under Hkl, distinguishing left and
; right keys (MAPVK_VSC_TO_VK_EX = 3).
; @param Scancode {Integer} The physical scancode.
; @param Hkl {Integer} The keyboard layout handle to probe.
; @return {Integer} The virtual key, or 0 when the scancode is unmapped.
KS_ScancodeToVk(Scancode, Hkl) {
	try {
		return DllCall("MapVirtualKeyExW", "UInt", Scancode, "UInt", 3, "Ptr", Hkl, "UInt")
	} catch as e {
		try LoggerError("KeyState", "KS_ScancodeToVk failed: {1}.", e.Message)
		return 0
	}
}

; What one key types under Hkl, optionally with Shift/Caps. ToUnicodeEx uses
; wFlags=0x4 so reading a dead key cannot arm it for the user's next keystroke.
; @param Vk {Integer} The virtual key.
; @param Scancode {Integer} The physical scancode.
; @param Hkl {Integer} The keyboard layout handle to probe.
; @return {Object} { Count, Text }: ToUnicodeEx's result (-1 for a dead key,
;   0 when the key types nothing or the call failed) and the characters written.
; @param Shift {boolean} Whether to resolve the shifted native character.
; @param Caps {boolean} Whether CapsLock is toggled in the probed state.
KS_KeyTextNoStateChange(Vk, Scancode, Hkl, Shift := false, Caps := false) {
	try {
		local keyState := Buffer(256, 0)
		if Shift
			NumPut("UChar", 0x80, keyState, 0x10)
		if Caps
			NumPut("UChar", 1, keyState, 0x14)
		local charBuf := Buffer(32, 0)
		local count := DllCall("ToUnicodeEx", "UInt", Vk, "UInt", Scancode, "Ptr", keyState,
			"Ptr", charBuf, "Int", 16, "UInt", 0x4, "Ptr", Hkl, "Int")
		return { Count: count, Text: (count = 0) ? "" : StrGet(charBuf, Abs(count), "UTF-16") }
	} catch as e {
		try LoggerError("KeyState", "KS_KeyTextNoStateChange failed: {1}.", e.Message)
		return { Count: 0, Text: "" }
	}
}

; Lists the keyboard layouts installed for the user (GetKeyboardLayoutList).
; @return {Array} HKL handles; empty when the list cannot be read.
KS_InstalledKeyboardLayouts() {
	local layouts := []
	try {
		local count := DllCall("GetKeyboardLayoutList", "Int", 0, "Ptr", 0, "Int")
		if count <= 0
			return layouts
		local buf := Buffer(count * A_PtrSize, 0)
		count := DllCall("GetKeyboardLayoutList", "Int", count, "Ptr", buf, "Int")
		Loop count
			layouts.Push(NumGet(buf, (A_Index - 1) * A_PtrSize, "Ptr"))
	} catch as e {
		try LoggerError("KeyState", "KS_InstalledKeyboardLayouts failed: {1}.", e.Message)
	}
	return layouts
}

; Machine-readable contract map - consumed by the generic adapter compliance test
; (tests/unit/platform/system/test_adapter_compliance.ahk) to verify every required method exists
; and is callable without manually listing functions per-adapter.
global ADAPTER_KEY_STATE := Map(
    "isDown", KS_IsDown,
    "isUp",   KS_IsUp,
)


/**
 * Observes a native level without consuming or clearing Windows dead-key state.
 * This descriptor is a preview, never a physical-input or output capability.
 * Negative ToUnicodeEx counts remain dead levels; no KLE action/state is invented.
 * @param Vk {Integer} Native virtual key resolved on Hkl.
 * @param Scancode {Integer} Native physical scan code.
 * @param Hkl {Integer} Explicit keyboard-layout handle; never inferred from text.
 * @param Shift {Boolean} Explicit level selector.
 * @param Caps {Boolean} Explicit hardware toggle snapshot.
 * @param ReadFn {Function|Integer} Optional observation port, or exact zero.
 * @return {Map|Integer} Detached Kind/Text/Count descriptor, or zero on refusal.
 */
KS_NativeKeyLevel(Vk, Scancode, Hkl, Shift, Caps, ReadFn := 0) {
	if !(Vk is Integer) || Vk < 1 || Vk > 0xFF
			|| !(Scancode is Integer) || Scancode < 1 || Scancode > 0x1FF
			|| !(Hkl is Integer) || Hkl == 0
			|| !(Shift is Integer) || (Shift != true && Shift != false)
			|| !(Caps is Integer) || (Caps != true && Caps != false)
			|| (!HasMethod(ReadFn, "Call") && !((ReadFn is Integer) && ReadFn == 0))
		return 0
	try {
		Observed := HasMethod(ReadFn, "Call")
			? ReadFn.Call(Vk, Scancode, Hkl, Shift, Caps)
			: KS_KeyTextNoStateChange(Vk, Scancode, Hkl, Shift, Caps)
		if !IsObject(Observed) || !Observed.HasOwnProp("Count") || !Observed.HasOwnProp("Text")
			return 0
		; Own properties may be stateful getters. Capture each external scalar once,
		; then validate and publish only those detached values, including on reentry.
		Count := Observed.Count
		Text := Observed.Text
		if !(Count is Integer) || Abs(Count) > 16 || !(Text is String)
				|| (Count == 0 && Text != "")
				|| (Count != 0 && StrLen(Text) != Abs(Count))
			return 0
		Kind := Count < 0 ? "dead" : (Count > 0 ? "text" : "none")
		return Map("Kind", Kind, "Text", Text, "Count", Count)
	} catch Any {
		; External ports and native read failures have no authority to expose their
		; details or promote an incomplete observation into a usable source pair.
		return 0
	}
}

/**
 * Reads both levels of the ten native physical number-row positions on one HKL.
 * Reuses the native scan-code registry and probes each VK on that same HKL.
 * Caps is explicit; inspection neither emits nor registers a hotkey and is not
 * a source/currentness receipt. A delivery owner must independently join native
 * input, source epoch, modifiers and output retirement before using these rows.
 * @param Hkl {Integer} Explicit keyboard-layout handle.
 * @param Caps {Boolean} Explicit CapsLock state.
 * @param ReadFn {Function|Integer} Optional non-mutating level observation port.
 * @param MapFn {Function|Integer} Optional scan-code-to-VK port.
 * @return {Map|Integer} Detached hkl/caps/rows observation, or zero on refusal.
 */
KS_NativeNumberRowLevels(Hkl, Caps, ReadFn := 0, MapFn := 0) {
	global KS_DIGIT_ROW_KEYS
	if !(Hkl is Integer) || Hkl == 0
			|| !(Caps is Integer) || (Caps != true && Caps != false)
			|| (!HasMethod(ReadFn, "Call") && !((ReadFn is Integer) && ReadFn == 0))
			|| (!HasMethod(MapFn, "Call") && !((MapFn is Integer) && MapFn == 0))
		return 0
	try {
		Rows := Map()
		for _, Key in KS_DIGIT_ROW_KEYS {
			Scancode := Key[2]
			Vk := HasMethod(MapFn, "Call") ? MapFn.Call(Scancode, Hkl) : KS_ScancodeToVk(Scancode, Hkl)
			Plain := KS_NativeKeyLevel(Vk, Scancode, Hkl, false, Caps, ReadFn)
			Shifted := KS_NativeKeyLevel(Vk, Scancode, Hkl, true, Caps, ReadFn)
			if !(Plain is Map) || !(Shifted is Map)
				return 0
			Rows[Scancode] := Map("plain", Plain, "shift", Shifted)
		}
		return Map("hkl", Hkl, "caps", Caps, "rows", Rows)
	} catch Any {
		return 0
	}
}
