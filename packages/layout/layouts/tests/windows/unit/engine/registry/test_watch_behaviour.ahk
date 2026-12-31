; tests/unit/layouts/engine/registry/test_watch_behaviour.ahk

; ==============================================================================
; MODULE: Keyboard Layout Registry Watch Behavior Tests
; DESCRIPTION:
; The refusals of layouts/engine/registry/watch.ahk: which keys it watches and
; through which port calls, a key that cannot be armed again, a capture that
; fails, and handles that do not close, all on a recording port.
; ==============================================================================

#Requires AutoHotkey v2.0





; A port that records every call; Fail(Call) returns true for a call to refuse.
class _LRWB_Port {
	__New() {
		this.Calls := [], this.Signals := Map(), this.Refuse := "", this.Tick := 0, this.Events := 0
	}
	Note(Call) {
		this.Calls.Push(Call)
		if this.Refuse != "" && InStr(Call, this.Refuse) == 1
			throw Error("refused " . Call)
	}
	Map() {
		Port := this
		return Map(
			"open", (Root, SubKey) => (Port.Note("open " . Root . " " . SubKey), "key " . SubKey),
			"event", () => (Port.Events += 1, Port.Note("event"), "event " . Port.Events),
			"arm", (Handle, Event) => Port.Note("arm " . Handle . " " . Event),
			"signaled", (Event) => Port.Signals.Has(Event),
			"close_key", (Handle) => Port.Note("close_key " . Handle),
			"close_event", (Event) => Port.Note("close_event " . Event),
			"schedule", (Fn, Ms) => (Port.Tick := Fn, Port.Note("schedule " . Ms)))
	}
	Take() {
		Text := ""
		for Call in this.Calls
			Text .= (A_Index == 1 ? "" : "|") . Call
		this.Calls := []
		return Text
	}
}

_LRWB_Keys() => [Map("root", 1, "subkey", "a", "name", "A"), Map("root", 2, "subkey", "b", "name", "B")]

_LRWB_WatchedKeys() {
	global KLS_LAYOUTS_KEY
	Keys := LayoutRegistryWatch_DefaultKeys()
	AssertEqual(2, Keys.Length, "the user's layouts and the machine's")
	; HKEY_CURRENT_USER and HKEY_LOCAL_MACHINE, sign-extended as RegOpenKeyExW takes them.
	AssertEqual("0xFFFFFFFF80000001 Keyboard Layout", Format("0x{:X} {}", Keys[1]["root"], Keys[1]["subkey"]))
	AssertEqual("0xFFFFFFFF80000002 SYSTEM\CurrentControlSet\Control\Keyboard Layouts",
		Format("0x{:X} {}", Keys[2]["root"], Keys[2]["subkey"]))
	AssertEqual("HKCU\Keyboard Layout", Keys[1]["name"])
	AssertEqual("HKLM\" . Keys[2]["subkey"], Keys[2]["name"])
	Saved := KLS_LAYOUTS_KEY
	try {
		KLS_LAYOUTS_KEY := "HKCU\SYSTEM\Layouts"
		AssertThrows(() => LayoutRegistryWatch_DefaultKeys(), "the machine's layouts are under HKLM")
	} finally KLS_LAYOUTS_KEY := Saved
	AssertThrows(() => LayoutRegistryWatch_Start(0, _LRWB_Keys(), _LRWB_Port().Map()), "a watch needs a capture")
	AssertFalse(LayoutRegistryWatch_IsRunning())
}
Test("layout registry watch behavior: the user's and the machine's layout keys are watched", _LRWB_WatchedKeys)

_LRWB_StartAndStop() {
	Port := _LRWB_Port()
	AssertTrue(LayoutRegistryWatch_Start(() => 0, _LRWB_Keys(), Port.Map()))
	try {
		AssertEqual("open 1 a|event|arm key a event 1|open 2 b|event|arm key b event 2|schedule "
			. TimingsGet("adapters", "layout_registry_watch_poll_ms"), Port.Take(), "each key armed with its event, then the poll")
		First := LayoutRegistryWatch_ChangeCount()
		AssertTrue(LayoutRegistryWatch_Stop())
		AssertEqual("schedule 0|close_key key a|close_event event 1|close_key key b|close_event event 2", Port.Take(),
			"the poll ends before its handles close")
		AssertTrue(LayoutRegistryWatch_Stop(), "a second stop has nothing to do")
		AssertEqual("", Port.Take())
		LayoutRegistryWatch_Start(() => 0, _LRWB_Keys(), _LRWB_Port().Map())
		AssertEqual(First + 1, LayoutRegistryWatch_ChangeCount(), "a restart may have missed a change")
	} finally LayoutRegistryWatch_Stop()
}
Test("layout registry watch behavior: a stop closes what the start opened, once", _LRWB_StartAndStop)

_LRWB_CloseRefused() {
	Port := _LRWB_Port()
	LayoutRegistryWatch_Start(() => 0, _LRWB_Keys(), Port.Map())
	Port.Take()
	Port.Refuse := "close_key key a"
	AssertFalse(LayoutRegistryWatch_Stop(), "a handle left open is reported")
	AssertEqual("schedule 0|close_key key a|close_event event 1|close_key key b|close_event event 2", Port.Take(),
		"every other handle is still closed")
	AssertFalse(LayoutRegistryWatch_IsRunning())
	; A start whose second key cannot be armed closes the four handles it opened.
	Port := _LRWB_Port()
	Port.Refuse := "arm key b"
	AssertFalse(LayoutRegistryWatch_Start(() => 0, _LRWB_Keys(), Port.Map()))
	Calls := Port.Take()
	AssertContains(Calls, "arm key b event 2|close_key key a|close_event event 1|close_key key b|close_event event 2")
	AssertFalse(InStr(Calls, "schedule"))
	; A second key that has no event yet has only its key to close.
	Port := _LRWB_Port()
	Port.Refuse := "open 2"
	AssertFalse(LayoutRegistryWatch_Start(() => 0, _LRWB_Keys(), Port.Map()))
	AssertContains(Port.Take(), "open 2 b|close_key key a|close_event event 1")
}
Test("layout registry watch behavior: a refused close or start leaves the other handles closed", _LRWB_CloseRefused)

_LRWB_TickRefusals() {
	Port := _LRWB_Port()
	Captures := 0
	LayoutRegistryWatch_Start(() => Captures += 1, _LRWB_Keys(), Port.Map())
	try {
		Port.Signals["event 2"] := true
		Port.Tick.Call(), Port.Tick.Call()
		AssertEqual(2, Captures, "each tick that sees a change captures")
		Port.Take()
		Port.Refuse := "arm key b"
		Port.Tick.Call()
		AssertEqual(2, Captures, "a key that cannot be armed again is not captured")
		AssertFalse(LayoutRegistryWatch_IsRunning(), "and ends the watch: the layout poll remains")
		AssertEqual("arm key b event 2|schedule 0|close_key key a|close_event event 1|close_key key b|close_event event 2",
			Port.Take())
	} finally LayoutRegistryWatch_Stop()
	Port := _LRWB_Port()
	Fail() {
		throw Error("refused")
	}
	LayoutRegistryWatch_Start(Fail, _LRWB_Keys(), Port.Map())
	try {
		Before := LayoutRegistryWatch_ChangeCount()
		Port.Signals["event 1"] := true
		Port.Tick.Call()
		AssertTrue(LayoutRegistryWatch_IsRunning(), "a capture that fails does not end the watch")
		AssertEqual(Before + 1, LayoutRegistryWatch_ChangeCount(), "the change was still seen")
	} finally LayoutRegistryWatch_Stop()
}
Test("layout registry watch behavior: a key lost ends the watch, a failed capture does not", _LRWB_TickRefusals)

; What the boot starts: no key and no port given, the real registry watched.
; Windows always has both keys; a Wine desktop may lack one, which the test then
; creates and removes.
_LRWB_ShippedWatch() {
	AssertFalse(LayoutRegistryWatch_IsRunning())
	Created := []
	for Key in LayoutRegistryWatch_DefaultKeys() {
		Name := (A_Index == 1 ? "HKCU\" : "HKLM\") . Key["subkey"]
		if _LRWB_KeyExists(Key["root"], Key["subkey"])
			continue
		RegCreateKey(Name)
		Created.Push(Name)
	}
	try {
		Refusals := _LSR_Logged("could not start", () => LayoutRegistryWatch_Start(() => 0))
		AssertEqual("", Refusals.Length ? Refusals[1] : "", "Windows lets the driver watch its layout keys")
		AssertTrue(LayoutRegistryWatch_IsRunning())
		AssertTrue(LayoutRegistryWatch_Stop(), "and every handle is given back")
		AssertFalse(LayoutRegistryWatch_IsRunning())
	} finally {
		LayoutRegistryWatch_Stop()
		for Name in Created
			RegDeleteKey(Name)
	}
}
_LRWB_KeyExists(Root, SubKey) {
	try Handle := RegistryNotifyOpenKey(Root, SubKey)
	catch OSError
		return false
	RegistryNotifyCloseKey(Handle)
	return true
}
Test("layout registry watch behavior: the watch the driver starts runs on the real registry", _LRWB_ShippedWatch)
