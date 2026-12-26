; tests/fixtures/layouts/layout_engine_ports.ahk

; ==============================================================================
; MODULE: Layout Engine Ports
; DESCRIPTION:
; Every host effect layouts/engine/layout.ahk has (send, hotkey registration,
; hook, focus, UIA worker, lock) is a recording port, declared before it loads.
; ==============================================================================





; ==================================
; ==================================
; ======= 1/ STATE AND PORTS =======
; ==================================
; ==================================

global _Log := [], _Sends := [], _News := [], _Pushed := [], _Keys := [], _Fallbacks := []
global Features := Map("layout", Map("ergopti_alt_gr", true, ConfigLeaf.ERGOPTI_BASE, true),
	"shortcuts", Map(ConfigLeaf.WRAP_TEXT_IF_SELECTED, true),
	"hotstrings", Map("rolls", Map("paren_quote", Map("enabled", true), "bracket_quote", Map("enabled", true),
		"chevron_equal", Map("enabled", true), "hashtag_quote", Map("enabled", true))))
global RemappedList := Map(), LAYOUT_REMAP_CHORD_PREFIXES := ["^", "^+", "!", "!+"]
global _EMIT_SUPPRESSING_HOOKS := ["_HookA", "_HookB", "_HookUnset"], _HookA := "", _HookB := ""
global _HookUnset
global LayerEnabled := false
global _Claims := false, _SihoActive := false, _Held := false, _ChordTaken := false
global _Admit := Map("on", true, "passthrough", false, "altgr", true, "row", true)
global _Caps := false, _Shift := false, _Plus := false, _Last := "", _Delay := 0.5
global _Hwnd := 11, _Control := 22, _Epoch := 33, _Enabled := Map(), _Custom := 0, _SelText := ""
global _InstantOk := true, _Current := true, _Async := []
global _DriverBootPhase := "ready"
global _Host := Map("Valid", true, "Exe", "notepad.exe"), _Ready := true, _Requests := [], _Accept := true
global _Stops := [], _Starts := 0, _Timers := [], _Debug := false

Note(Text) {
	global _Log
	_Log.Push(Text)
}
SendEvent(Text) {
	global _Sends
	_Sends.Push({ text: Text, critical: A_IsCritical })
}
SendNewResult(Text, Params*) {
	global _News
	_News.Push({ text: Text, args: Params, critical: A_IsCritical })
}
; The lock is recorded, not performed. The process id stays truthful: the
; mutation tool names each child's coverage log with it, through this same name.
DllCall(Function, *) => Function == "GetCurrentProcessId" ? ProcessExist() : Note("dll:" . Function)
LoggerWarn(Module, Text, Params*) => Note("warn:" . Format(Text, Params*))
LoggerInfo(Module, Text, Params*) => Note("info:" . Format(Text, Params*))
LoggerDebug(Module, Text, Params*) => Note("debug:" . Format(Text, Params*))
LoggerIsDebugEnabled() => _Debug
HotPath_Now() => 77
HotPath_LogIfSlow(Segment, Started, *) => Note("hot:" . Segment . ":" . Started)
ReportShortcut_Claims(Text) {
	Note("claims:" . Text)
	return _Claims
}
SIHO_HasActive() => _SihoActive
_LSCPush(Character) {
	global _Pushed
	_Pushed.Push(Character)
}
AppState_TouchLastSentKey(Character) => Note("touch:" . Character)
HSE_FeedReset(Params*) => Note("reset:" . Params[1] . "," . Params[2])
GameKeys_TryHold(Sc, Character) {
	Note("hold:" . Sc . ":" . Character . ":" . A_IsCritical)
	return _Held
}
KeyboardShortcutRunLayoutChord(Variant) {
	Note("chord:" . Variant)
	return _ChordTaken
}
ErgoptiShortcutLetter(Feature, LayoutLetter) => _Letters.Has(Feature) ? _Letters[Feature] : LayoutLetter
global _Letters := Map()
AccentedShortcutLayoutLetter(Feature) => Feature == "e_acute" ? "w" : "?"
ErgoptiShortcutKeyRecord(Params*) => Note("record:" . Params[1] . "," . Params[2] . "," . Params[3] . "," . Params[4])
StarSlotRecordLayoutFallback(Sc, Callback, Criterion) {
	global _Fallbacks
	_Fallbacks.Push({ sc: Sc, callback: Callback, criterion: Criterion })
}
LayoutEmulationIsOn() => _Admit["on"]
_LayoutRowPassthroughCriterion(Sc, Name) {
	Note("row:" . Sc . ":" . Name)
	return _Admit["passthrough"]
}
IsRealAltGrPress() => _Admit["altgr"]
LayoutRowIsEmulatedHotkey(Name) {
	Note("emulated:" . Name)
	return _Admit["row"]
}
KS_CapsLockToggleState() => _Caps
KS_GetPhysicalInputEpoch() => _Epoch
WIGetForegroundHwnd() => _Hwnd
WIGetFocusedControlToken() => _Control
AltGrLayerShiftHeld() => _Shift
AltGrLayerEmit(Fn) {
	Note("layer-emit:" . A_IsCritical)
	Fn.Call()
}
ErgoptiLayout_PlusIsActive() => _Plus
GetLastSentCharacterAt(Offset) => Offset == -1 ? _Last : "?"
HotstringsResolve(Section, Key) {
	Note("resolve:" . Section . "/" . Key)
	return { Delay: _Delay }
}
WrapSymbols_IsEnabled(Left) => !_Enabled.Has(Left)
WrapSymbols_CustomPairFor(Symbol) => _Custom
_SendInstantCaptureTarget() => Map("hwnd", _Hwnd, "control", _Control, "pid", 5)
_SendInstantTargetCurrent(Target) => _Current && (!Target.Has("admission") || Target["admission"].Call())
SendInstant(Text, Prefix := "", Target := unset, *) {
	Note("instant:" . Text . ":" . A_IsCritical)
	return _InstantOk
}
GetSelectionAsync(Callback, Options) {
	global _Async
	_Async.Push({ done: Callback, empty: Options["on_empty"], critical: A_IsCritical })
}
_FakeUiaStop(Reason) {
	global _Stops
	_Stops.Push(Reason)
}
_FakeUiaIsReady() => _Ready
_FakeUiaStartWhenQuiet() {
	global _Starts
	_Starts += 1
}
_FakeUiaRequest(Context, Callback) {
	global _Requests
	_Requests.Push({ context: Context, callback: Callback })
	if _Accept == "throw"
		throw Error("boom")
	return _Accept
}
OutputHostResolve() {
	if _Host == "throw"
		throw Error("no host")
	return _Host
}
SetTimer(Callback, Period := 0) {
	global _Timers
	_Timers.Push({ callback: Callback, period: Period })
}
TimingsGet(Section, Key) => Section == "adapters" && Key == "uia_selection_poll_ms" ? 500 : -1

global _HotIfNow := 0
HotIf(Criterion := 0) {
	global _HotIfNow
	_HotIfNow := Criterion
}
Hotkey(Name, Callback, Options) {
	global _Keys
	_Keys.Push({ name: Name, callback: Callback, options: Options, criterion: _HotIfNow })
}

global _SihoStarts := true, _Settled := true, _Capture := 0, _Hook := 0, _WaitAction := 0
class _FakeHook {
	__New(Params*) {
		this.args := Params
		this.EndMods := ""
		this.keyopts := []
		this.waited := -1
	}
	KeyOpt(Keys, Option) => this.keyopts.Push([Keys, Option])
	Wait() {
		this.waited := A_IsCritical
		if _WaitAction
			_WaitAction.Call(this)
	}
}
_FakeInputHook(Params*) {
	global _Hook
	_Hook := _FakeHook(Params*)
	return _Hook
}
_SIHO_ScalarEndKeys() => "{SCALAR}"
SIHO_StartOwned(Hook, Owner, Exclusive) {
	Note("start:" . Owner . ":" . Exclusive)
	return _SihoStarts ? 900 : 0
}
SIHO_StopOwned(Token, Hook) {
	Note("stop:" . Token)
	return _Settled
}
_SIHO_ReadScalar(Hook, NamedKeys) => _Capture





; =============================
; =============================
; ======= 2/ LOAD PORTS =======
; =============================
; =============================

_SHIFT_DIGIT_SCS_Stub() => Map("SC002", "&", "SC003", "é")
global _SHIFT_DIGIT_SCS := _SHIFT_DIGIT_SCS_Stub(), _Load := []

; What layout.ahk calls while it loads, each recorded in call order.
LayoutRegistry_BundledDir() => "bundled-layouts"
ErgoptiLayout_Init(Dir) => Note("load:init:" . Dir)
_DigitRowSwapIsLive(Sc, *) => Sc
_DigitRowSwapSend(Sc, *) => Sc
LayoutEmulationHotkeysBegin(Enabled) => Note("load:begin:" . Enabled)
; The chosen shortcut layout has its own suite; the built-in keys are these.
ShortcutLayout_RegisterBuiltin(*) {
}
ShortcutLayout_BootRemapped(*) {
}
RegisterLayoutRowPassthrough(Register, Context) {
	Note("load:passthrough:" . (Register == LayoutEmulationHotkey) . (Context == LayoutEmulationHotIf))
}
LayoutEmulationHotkey(Name, Callback, Options := "") {
	global _Emulation
	_Emulation.Push({ name: Name, callback: Callback, options: Options })
}
global _Emulation := []
LayoutEmulationHotIf(*) => 0
ErgoptiBaseMapping() => Map(0x10, "q", 0x11, { c: "c", alt: "é" }, 0x12, { c: "x", feature: "e_acute" }, 0x13, { c: "v" }, 0x14, 5)
ErgoptiBaseDeadKeys() => Map("SC01A", Map("chain", "¨", "table", Map("a", "ä")))
LayoutEmulationHotkeysSeal(List) => Note("load:seal:" . List.Count)
AccentedShortcuts_Register() => Note("load:accented")
RegisterShiftLayer() => Note("load:shift")
RegisterBuiltinNumberRow() => Note("load:number-row")
RegisterCapsLockLayer() => Note("load:capslock")
RegisterAltGrLayer() => Note("load:altgr:" . _Keys.Length)





; =============================
; =============================
; ======= 3/ ASSERTIONS =======
; =============================
; =============================

Eq(Expected, Actual, Message) {
	if !(Expected == Actual)
		throw Error(Message . ": expected [" . Expected . "], got [" . Actual . "]")
}
Join(Items, Key := "") {
	Out := ""
	for Item in Items
		Out .= (A_Index > 1 ? "|" : "") . (Key == "" ? Item : Item.%Key%)
	return Out
}
Logged(Prefix) {
	Out := ""
	for Item in _Log
		if InStr(Item, Prefix, true) == 1
			Out .= (Out == "" ? "" : "|") . SubStr(Item, StrLen(Prefix) + 1)
	return Out
}
Reset() {
	global _Log := [], _Sends := [], _News := [], _Pushed := []
}
