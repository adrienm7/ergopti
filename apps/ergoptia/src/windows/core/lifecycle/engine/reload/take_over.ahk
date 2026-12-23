; core/lifecycle/engine/reload/take_over.ahk

; ==============================================================================
; MODULE: Reload Take-Over
; DESCRIPTION:
; The one instant of a boot when it replaces the previous driver. What only one
; process may own (the single-owner mutex, the log files, the tray icon, the
; keyboard hook) is handed to ReloadTakeOver_Own, which holds it until
; ReloadTakeOver is called.
;
; FEATURES & RATIONALE:
; 1. One boot, one order. The call comes first today, so every owner starts where
;    it is written. A boot that prepares beside the previous driver makes the same
;    call later (the reload hand-over's design note); there is no second path.
; 2. Any step may call it. The first call decides and names its reason; the
;    others do nothing.
; 3. A file is a reason too. Until the call, the first write, move or deletion makes
;    it (FSWriteGate): a migration that is due or a file to create then happens as in
;    an ordinary boot, and no writer has to know it runs beside another driver.
; 4. An owner that fails throws out of the call: the boot ends as it would have
;    where the owner is written.
; ==============================================================================

#Requires AutoHotkey v2.0

; The process's one take-over; a test passes its own ReloadTakeOverNew().
_ReloadTakeOverState() {
	static State := ReloadTakeOverNew()
	return State
}

/**
 * A take-over that nobody asked for yet.
 * @returns {Map}
 */
ReloadTakeOverNew() {
	return Map("stage", "preparing", "reason", "", "owners", [])
}

/**
 * Takes over before a file changes: the gate of a boot that still prepares.
 * @param {String} Path The file or folder about to change.
 */
ReloadTakeOver_BeforeWrite(Path) {
	ReloadTakeOver("a write to " . Path)
}

/**
 * Whether the owners are started.
 * @param {Map} State The take-over, the process's own by default.
 * @returns {Boolean}
 */
ReloadTakeOver_IsDone(State := _ReloadTakeOverState()) {
	return State["stage"] == "done"
}

/**
 * Starts an owner at the take-over: now if it is over, else in its turn.
 * @param {Func} StartFn Starts what only one driver may own.
 * @param {Map} State The take-over, the process's own by default.
 */
ReloadTakeOver_Own(StartFn, State := _ReloadTakeOverState()) {
	if ReloadTakeOver_IsDone(State)
		StartFn.Call()
	else
		State["owners"].Push(StartFn)
}

/**
 * Registers a hotkey that works while the driver is suspended.
 *
 * A driver that has not taken over is suspended, and the previous one would answer
 * the same key: until the take-over this one is an ordinary hotkey. It is registered
 * at once all the same, since the order decides between two hotkeys of one key.
 * @param {String} Name The hotkey's name.
 * @param {Func} Callback What it runs.
 * @param {String} Level Its input level option, « I3 ».
 * @param {Func} Criterion The #HotIf it belongs to.
 * @param {Func} HotkeyFn Test seam for the Hotkey built-in.
 * @param {Func} HotIfFn Test seam for the HotIf built-in.
 * @param {Map} State The take-over, the process's own by default.
 */
ReloadTakeOver_BindExempt(Name, Callback, Level, Criterion, HotkeyFn := Hotkey,
		HotIfFn := HotIf, State := _ReloadTakeOverState()) {
	Bind(Args*) {
		HotIfFn.Call(Criterion)
		try HotkeyFn.Call(Name, Args*)
		finally HotIfFn.Call()
	}
	Exempt := Level . " S"
	if ReloadTakeOver_IsDone(State)
		return Bind(Callback, Exempt)
	Bind(Callback, Level)
	ReloadTakeOver_Own(() => Bind(Callback, Exempt), State)
}

/**
 * Takes the place of the previous driver: starts the owners held so far, in
 * their order.
 * @param {String} Reason Why now; kept from the first call.
 * @param {Map} State The take-over, the process's own by default.
 * @returns {Boolean} Whether this call is the one that did it.
 */
ReloadTakeOver(Reason, State := _ReloadTakeOverState()) {
	if State["stage"] != "preparing"
		return false
	State["stage"] := "taking"
	State["reason"] := Reason
	; An owner may hand over another one: it joins the end of this list.
	while State["owners"].Length
		State["owners"].RemoveAt(1).Call()
	State["stage"] := "done"
	return true
}
