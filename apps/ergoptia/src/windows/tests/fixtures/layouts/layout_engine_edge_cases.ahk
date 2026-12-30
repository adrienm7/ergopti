; tests/fixtures/layouts/layout_engine_edge_cases.ahk

; ==============================================================================
; MODULE: Layout Engine Edge Cases
; DESCRIPTION:
; The loaded table in full, the number-row keys, the selection probe when its
; context moves under it, and the arguments the wrappers pass on.
; ==============================================================================





; ==================================
; ==================================
; ======= 1/ LOAD AND KEYS =========
; ==================================
; ==================================

_LE_edge_load() {
	Names := ""
	for Row in _Load.emulation
		Names .= (A_Index > 1 ? " " : "") . Row.name
	; Only an entry naming an alternative gets the bare variant typed as text.
	Eq("*SC010 ^SC010 ^+SC010 !SC010 !+SC010 *SC011 SC011 ^SC011 ^+SC011 !SC011 !+SC011 "
		. "*SC012 ^SC012 ^+SC012 !SC012 !+SC012 *SC013 ^SC013 ^+SC013 !SC013 !+SC013 SC01A", Names, "every variant")
	Records := ""
	for Line in _Load.log
		if InStr(Line, "record:") == 1
			Records .= Line
	Eq("record:e_acute,SC012,x,w", Records, "only the accented entry is recorded as a shortcut")
	Eq(0, _ContextAtBegin, "the emulation registers outside the digit swap context")
	Digits := ""
	for Key in _Load.keys
		if SubStr(Key.name, 1, 1) == "+"
			Digits .= Key.name . "=" . Key.callback.Call() . " "
	Eq("+SC009=9 +SC00A=10 +SC00B=11 ", Digits, "each digit swap sends the number of its scan code")
}

_LE_edge_digit_keys() {
	global _Digits
	LayoutHotkeys()
	Expected := ""
	for Index, Digit in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"] {
		Name := Format("SC{:03X}", Index + 1)
		for Edge in [Name, Name . " Up"]
			_LE_Strike(Edge)
		Expected .= "down " . Digit . "|up " . Digit . (Index < 10 ? "|" : "")
	}
	Eq(Expected, Join(_Digits), "each digit hotkey sends its own digit")
}

; Runs what AutoHotkey would for one hotkey name: the first created variant whose criterion holds.
_LE_Strike(Name) {
	for Key in _Keys
		if Key.name == Name && Key.criterion.Call(Name)
			return Key.callback.Call(Name)
	throw Error("no hotkey answers " . Name)
}

; Presses real keys, bare then under Shift, and gives what each one did.
_LE_RowPress(Codes, Setup) {
	global _Digits, _RowMode, _RowOwned, _RowEdges, _RowKana
	_Digits := [], _RowMode := Setup.mode
	_RowOwned := Setup.HasOwnProp("owned"), _RowEdges := Setup.HasOwnProp("edges"), _RowKana := Setup.HasOwnProp("kana")
	SendLevel(3)
	for Code in Codes
		SendInput("{" . Code . "}{LShift down}{" . Code . "}{LShift up}")
	Started := A_TickCount
	while _Digits.Length < Codes.Length * 2 && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(10)
	return Join(_Digits)
}

_LE_edge_symbols_first() {
	Codes := ["sc002", "sc003", "sc004", "sc005", "sc006", "sc007", "sc008", "sc009", "sc00a", "sc00b"]
	Expected := ""
	for Code in Codes
		Expected .= (A_Index > 1 ? "|" : "") . "symbol " . StrUpper(SubStr(Code, 3)) . "|symbol " . StrUpper(SubStr(Code, 3)) . "+"
	Eq(Expected, _LE_RowPress(Codes, {mode: "symbols"}), "each digit key sends its own symbols-first level")
	for Setup in [{mode: "symbols", owned: 1}, {mode: "symbols", kana: 1}, {mode: "native"}]
		Eq("layout SC002|layout +SC002", _LE_RowPress(["sc002"], Setup), "the layout keeps its own level, case " . A_Index)
}

_LE_edge_row_edges() {
	Codes := ["sc029", "sc00c", "sc00d"]
	Expected := "edge 029|edge 029+|edge 00C|edge 00C+|edge 00D|edge 00D+"
	for Mode in ["symbols", "digits"]
		Eq(Expected, _LE_RowPress(Codes, {mode: Mode, edges: 1}), "the edge keys swap their levels: " . Mode)
	for Setup in [{mode: "digits"}, {mode: "digits", edges: 1, kana: 1}, {mode: "native", edges: 1}]
		Eq("layout SC00C|layout +SC00C", _LE_RowPress(["sc00c"], Setup), "the layout keeps its own level, case " . A_Index)
}

; What the layout would type itself, caught here so that no key reaches the host.
sc002::
+sc002::
sc00c::
+sc00c:: _Digits.Push("layout " . A_ThisHotkey)

_LE_edge_plain_remap() {
	global _Asked := []
	AccentedShortcutLayoutLetter.DefineProp("Call", {call: (This, Feature) => (_Asked.Push(Feature), "?")})
	RemapKey("SC010", "q")
	Eq(0, _Asked.Length, "a plain key asks for no layout letter")
}

_LE_edge_criterion_default() {
	_RegisterRollsAltGrHotkeys()
	for Key in _Keys {
		Reset()
		Key.criterion.Call()
		Eq("", Logged("emulated:"), "a criterion asked without a name passes none on")
	}
}





; ==================================
; ==================================
; ======= 2/ SELECTION PROBE =======
; ==================================
; ==================================

_LE_edge_replies() {
	global _UIA_SelectionCache, _UIA_NO_TP_CACHE
	_UIA_SelectionCache := "old"
	_UIA_OnSelectionWorkerTerminal("ok", _LE_Ctx(), Map("Hwnd", 11, "Control", 22))
	Eq(0, _UIA_SelectionCache, "a reply without text publishes nothing")
	_UIA_SelectionCache := "old"
	_UIA_OnSelectionWorkerTerminal("no_text_pattern", _LE_Ctx(), _LE_Reply(""))
	Eq(0, _UIA_SelectionCache, "a provider without text drops the older selection")
	Eq("", _UIA_CurrentSelectionContext()["ProcName"], "an unnamed context names no process")
}

_LE_edge_publish_serialized() {
	global _SeenCritical := []
	WIGetForegroundHwnd.DefineProp("Call", {call: (This) => (_SeenCritical.Push(A_IsCritical > 0), 11)})
	Critical("Off")
	_UIA_OnSelectionWorkerTerminal("ok", _LE_Ctx(), _LE_Reply("x"))
	Eq("1", Join(_SeenCritical), "the live context is checked and published in one transaction")
}

_LE_edge_typing_gate() {
	global _Requests, _UIA_SelectionCache, _Host, UIA_SELECTION_IDLE_REQUIRED_MS
	UIA_SELECTION_IDLE_REQUIRED_MS := 0x7FFFFFFF
	_Host := Map("Valid", false, "Exe", "a.exe")
	_LE_Tick()
	Eq("keep", _UIA_SelectionCache, "while typing the host is not even asked")
}

; The second reading of the focus or the input stream disagrees with the first.
_LE_edge_split_context() {
	global _Requests, _UIA_SelectionCache, _Reads, _Moving, UIA_SELECTION_IDLE_REQUIRED_MS
	WIGetForegroundHwnd.DefineProp("Call", {call: (This) => _Moving == "window" && ++_Reads > 1 ? 12 : 11})
	KS_GetPhysicalInputEpoch.DefineProp("Call", {call: (This) => _Moving == "input" && ++_Reads > 1 ? 34 : 33})
	WIGetFocusedControlToken.DefineProp("Call", {call: _LE_Focused})
	for Moved in ["window", "input", "typing"] {
		_Moving := Moved, _Reads := 0, UIA_SELECTION_IDLE_REQUIRED_MS := 0
		_LE_Tick()
		Eq(0, _Requests.Length, "no request for a split generation: " . Moved)
		Eq("keep", _UIA_SelectionCache, "and the snapshot stays: " . Moved)
	}
	_Moving := "nothing", UIA_SELECTION_IDLE_REQUIRED_MS := 0
	_LE_Tick()
	Eq(1, _Requests.Length, "a settled context is probed")
}
global _Reads := 0, _Moving := "nothing"
_LE_Focused(This) {
	global UIA_SELECTION_IDLE_REQUIRED_MS
	if _Moving == "typing"
		UIA_SELECTION_IDLE_REQUIRED_MS := 0x7FFFFFFF
	return 22
}

_LE_edge_poll_detail() {
	global _Details := []
	HotPath_LogIfSlow.DefineProp("Call", {call: (This, Segment, Started, Detail*) => _Details.Push(Detail.Length ? Detail[1] : "")})
	_LE_Tick()
	Eq("", Join(_Details), "the poll timing carries no detail")
}





; ===========================
; ===========================
; ======= 3/ WRAPPING =======
; ===========================
; ===========================

_LE_edge_send_prefix() {
	global _Prefixes := []
	SendInstant.DefineProp("Call", {call: (This, Text, Prefix := "", *) => (_Prefixes.Push("[" . Prefix . "]"), true)})
	_LE_Wrap(_LE_Snap())
	_WrapSelectionReady({ Symbol: "(", Left: "(", Right: ")", Target: Map() }, "word")
	Eq("[]|[]", Join(_Prefixes), "a wrap replaces the selection with nothing before it")
}

_LE_edge_roll_wraps() {
	global _Last, _Shift, _Plus, _UIA_SelectionCache
	for Row in [["a", true, "%word%", () => AddRollEqual(0)], ["a", false, "#word#", () => HashtagOrQuote(0)]] {
		_Last := Row[1], _Plus := Row[2], _UIA_SelectionCache := _LE_Snap()
		Reset()
		Row[4].Call()
		Eq(Row[3] . ":0", Logged("instant:"), "the roll wraps the selection in its symbol")
	}
	Reset()
	_Last := "<", _Plus := false
	AddRollEqual(0)
	Eq("rolls/chevron_equal", Logged("resolve:"), "the chevron roll reads its own delay")
	Reset()
	_Last := "("
	HashtagOrQuote(0)
	Eq("rolls/hashtag_quote", Logged("resolve:"), "the hashtag roll reads its own delay")
}

_LE_edge_roll_debug() {
	global _Last := "a", _Debug := true
	HashtagOrQuote(0)
	Eq(true, InStr(Logged("debug:"), "section ''") > 0, "no roll section outside a bracket")
}

_LE_edge_held() {
	global _Held := true
	Critical("Off")
	_RemapHeldEmit("SC010", "{Blind}a", "a")
	Eq(true, Integer(StrSplit(Logged("hold:"), ":")[3]) > 0, "the key is taken and held in one transaction")
}

_LE_edge_lock() {
	Critical("Off")
	_LockWorkstationEmit()
	Eq(true, A_IsCritical > 0, "the lock is serialized with the remaps")
}

_LE_edge_owner_only() {
	global _Async
	_LE_Wrap(_LE_Snap(1))
	Eq(0, _Async.Length, "without a physical input port no deferred read starts")
	Eq("(", Join(_News, "text"), "the key is typed")
}

_LE_edge_fresh_nothing() {
	global _Async
	_LE_Wrap()
	Eq(0, _Async.Length, "no selection, no deferred read")
	Eq("(", Join(_News, "text"), "the key is typed")
}
