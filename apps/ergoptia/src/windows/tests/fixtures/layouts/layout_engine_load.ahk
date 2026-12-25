; tests/fixtures/layouts/layout_engine_load.ahk

; ==============================================================================
; MODULE: Layout Engine Load
; DESCRIPTION:
; Keeps what loading layout.ahk registered, then swaps the collaborators that
; only exist after it and clears the recordings for the case.
; ==============================================================================





; =================================
; =================================
; ======= 1/ AFTER THE LOAD =======
; =================================
; =================================

global _Load := { log: _Log.Clone(), keys: _Keys.Clone(), emulation: _Emulation.Clone(), fallbacks: _Fallbacks.Clone(),
	timers: _Timers.Clone(), remapped: RemappedList.Clone(), idle: UIA_SELECTION_IDLE_REQUIRED_MS,
	age: UIA_SELECTION_MAX_AGE_MS, ttl: _UIA_NO_TP_TTL_MS }
_Keys.Length := 0, _Emulation.Length := 0, _Fallbacks.Length := 0, _Timers.Length := 0
RemappedList.Clear()
Reset()
; The idle gate is passed unless a case raises the bar.
global UIA_SELECTION_IDLE_REQUIRED_MS := 0
InputHook.DefineProp("Call", { call: (Class, Params*) => _FakeInputHook(Params*) })
UIASW_Stop.DefineProp("Call", { call: (Function, Reason := "canceled") => _FakeUiaStop(Reason) })
UIASW_IsReady.DefineProp("Call", { call: (Function) => _FakeUiaIsReady() })
UIASW_StartWhenQuiet.DefineProp("Call", { call: (Function, *) => _FakeUiaStartWhenQuiet() })
UIASW_Request.DefineProp("Call", { call: (Function, Context, Callback) => _FakeUiaRequest(Context, Callback) })





; =============================
; =============================
; ======= 2/ LOAD CASES =======
; =============================
; =============================

_LE_load_order() {
	Order := ""
	for Line in _Load.log
		if InStr(Line, "load:") == 1
			Order .= (Order == "" ? "" : " ") . SubStr(Line, 6)
	Eq("init:bundled-layouts begin:1 passthrough:11 seal:4 accented shift number-row capslock altgr:4",
		Order, "layout tables first, then each layer in creation order, the rolls before the AltGr layer")
	Eq(250, _Load.idle, "a probe waits for a quarter second without input")
	Eq(750, _Load.age, "a selection lives three quarters of a second")
	Eq(30000, _Load.ttl, "a backed off provider is retried after thirty seconds")
	Eq(1, _Load.timers.Length, "the selection poll is armed by the load")
	Eq(500, _Load.timers[1].period, "at its configured period")
}

_LE_load_keys() {
	Names := ""
	for Key in _Load.keys
		Names .= Key.name . "@" . Key.options . " "
	Eq("+SC002@I2 +SC003@I2 SC138 & SC012@I2 SC138 & SC017@I2 ", Names, "the digit swap, then both AltGr rolls")
	Eq(true, _Load.keys[1].criterion.Name == "" && _Load.keys[1].criterion.Call() == 2, "each swap asks for its own key")
	Eq(3, _Load.keys[2].callback.Call(), "and sends it")
	Plain := ""
	for Key in _Load.emulation
		if InStr(Key.name, "*") == 1
			Plain .= Key.name . " "
	Eq("*SC010 *SC011 *SC012 *SC013 ", Plain, "every text or object entry is remapped, anything else is not")
	Eq("SC010|SC011|SC012|SC013", _Load.remapped["q"] . "|" . _Load.remapped["c"] . "|" . _Load.remapped["x"] . "|" . _Load.remapped["v"], "by its character")
}

_LE_load_dead() {
	Dead := _Load.emulation[_Load.emulation.Length]
	Eq("SC01A@I2", Dead.name . "@" . Dead.options, "the dead key is created last, at the remap level")
	global InDeadKeySequence := true
	Dead.callback.Call()
	Eq("¨", Join(_News, "text"), "it is bound to its own bare character")
	global InDeadKeySequence := false
	global _Capture := _LE_Text("a")
	Reset()
	Dead.callback.Call()
	Eq("ä", Join(_News, "text"), "and to its own table")
	Alternative := ""
	for Key in _Load.emulation
		if Key.name == "SC011"
			Alternative := Key
	Reset()
	Alternative.callback.Call()
	Eq("{Text}é", Join(_Sends, "text"), "an entry's alternative character is its bare press")
}
