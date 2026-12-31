; tests/fixtures/layouts/altgr_dispatch_body.ahk

; ==============================================================================
; MODULE: AltGr Dispatch Body
; DESCRIPTION:
; The real AltGr layer module between recording ports. The child owns
; the key state, so a case says which keys are physically down: a suite cannot
; hold AltGr, and the dispatcher refuses to type while it is up.
; ==============================================================================

global _Down := Map(), _Log := [], _ResyncKey := ""
global _TapHoldKeyIsDown := (Name, Mode) => _Down.Has(Name), _TH_SyntheticHeldKeys := Map()

GetKeyState(Name, Mode := "") => _Down.Has(Name)
KS_IsDown(Name) => _Down.Has(Name)
KS_IsHeld(Name) => _Down.Has(Name)
KS_AltGrKeyName() => "RAlt"
GameChatMode_TryResyncChord(Sc) => Sc == _ResyncKey
LoggerWarn(Module, Text, Values*) => _Log.Push("warn:" . Module . ":" . Format(Text, Values*))
TapHoldSendWithOwnedKeyUp(Name, EmitFn) => (_Log.Push("around:" . Name), EmitFn.Call())

_ADB_Type(Text) => _Log.Push("type:" . Text . ":" . (A_IsCritical ? "serialized" : "open"))

; What pressing Sc on the layer does, with the keys of Down held.
_ADB_Press(Sc, Down*) {
	global _Down := Map(), _Log := []
	for Name in Down
		_Down[Name] := true
	AltGrShiftDispatch(Sc, _ADB_Table, "SC138 & " . Sc)
	Out := ""
	for Line in _Log
		Out .= (A_Index > 1 ? "|" : "") . Line
	return Out
}

_ADB_Eq(Expected, Actual, Message) {
	if !(Expected == Actual)
		throw Error(Message . ": expected [" . Expected . "], got [" . Actual . "]")
}

global _ADB_Table := Map("SC010", { Plain: _ADB_Type.Bind("e"), Shifted: _ADB_Type.Bind("E") },
	"SC011", { Plain: _ADB_Refuses, Shifted: _ADB_Refuses })
_ADB_Refuses() {
	throw Error("the send was refused")
}

try {
	Critical("Off")
	_ADB_Eq("around:RAlt|type:e:serialized", _ADB_Press("SC010", "SC138"), "AltGr and the key")
	_ADB_Eq("around:RAlt|type:E:serialized", _ADB_Press("SC010", "SC138", "Shift"), "Shift, AltGr and the key")
	_ADB_Eq(0, A_IsCritical, "typing leaves the thread as it was")
	Reason := ""
	try _ADB_Press("SC011", "SC138")
	catch as Refused
		Reason := Refused.Message
	_ADB_Eq("the send was refused", Reason, "a refused send is reported to the caller")
	_ADB_Eq(0, A_IsCritical, "and leaves the thread as it was too")
	_ADB_Eq("", _ADB_Press("SC012", "SC138"), "a key the layer has nothing for types nothing")
	Late := _ADB_Press("SC010")
	_ADB_Eq(1, InStr(Late, "warn:LayoutAltGr:Spurious AltGr dispatch"), "AltGr already up is reported")
	_ADB_Eq(0, InStr(Late, "type:"), "and types nothing")
	_ResyncKey := "SC010"
	_ADB_Eq("", _ADB_Press("SC010", "SC138"), "in a listed game the resync chord is the game mode's")
	FileAppend("PASS altgr-dispatch", "*")
	ExitApp(0)
} catch as Failure {
	FileAppend(Failure.Message . " (line " . Failure.Line . ")`n" . Failure.Stack, "**")
	ExitApp(1)
}
