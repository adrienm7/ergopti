; tests/unit/platform/input/hotkey_registrar/test_hotkey_registrar_lifecycle.ahk

; ==============================================================================
; MODULE: Hotkey registrar lifecycle answers, probes and physical broker
; DESCRIPTION:
; What each lifecycle call answers for a binding in each state, how the native
; probes fail closed, and how a contextual physical broker keeps its own ports.
; ==============================================================================

#Requires AutoHotkey v2.0



global _HRLC_HotIfCalls := Map("retained", 0, "explicit", 0)

_HRLC_HotIf(Name, *) {
	global _HRLC_HotIfCalls
	_HRLC_HotIfCalls[Name] += 1
}

_HRLC_ScanDescriptor(Spec) {
	return HotkeyRegistrarResolvedNativeDescriptor(Spec,
		_HotkeyRegistrarResolveNativeKeyIdentityAtLayout.Bind(0x0409, Map()))
}

_HRLC_Ports() {
	return Map("hotkey", _HKRT_NativeHotkey, "probe", _HKRT_Probe,
		"hotif", _HRLC_HotIf.Bind("retained"))
}

_HRLC_AbortOnlyDiscardsReservations() {
	global _HKRT_Events
	_HKRT_Reset()
	AssertEqual(false, _HotkeyRegistrarAbort("hotkey#999"), "an unknown handle")
	AssertEqual(false, _HotkeyRegistrarAbort(5), "a non-handle")
	Active := _HKRT_Bind("Ctrl+J", _HKRT_First)
	AssertEqual(false, _HotkeyRegistrarAbort(Active), "an active binding is not a reservation")
	AssertEqual("Ctrl+J", HotkeyRegistrarChordOf(Active))
	Reserved := _HKRT_Reserve("Ctrl+K", _HKRT_First)
	Before := _HKRT_Events.Length
	AssertTrue(_HotkeyRegistrarAbort(Reserved))
	AssertEqual("", HotkeyRegistrarChordOf(Reserved), "an aborted handle is unknown")
	AssertEqual(Before, _HKRT_Events.Length, "abort touches no native variant")
	AssertEqual(false, _HotkeyRegistrarAbort(Reserved), "a second abort has nothing to do")
}
Test("hotkey registrar: abort only discards a reservation", _HRLC_AbortOnlyDiscardsReservations)

_HRLC_SetEnabledAnswers() {
	global _HKRT_Events
	_HKRT_Reset()
	AssertEqual("", HotkeyRegistrarBind("Ctrl+J", "not a function"))
	AssertEqual("", HotkeyRegistrarBind("Ctrl+J+K", _HKRT_First))
	AssertEqual("", _HKRT_Reserve("Ctrl+J", "not a function"), "nothing is reserved either")
	Handle := _HKRT_Bind("Ctrl+J", _HKRT_First)
	Before := _HKRT_Events.Length
	AssertEqual(true, _HotkeyRegistrarSetEnabled(Handle, true, _HKRT_NativeHotkey),
		"already enabled is the requested state")
	AssertEqual(Before, _HKRT_Events.Length)
	AssertTrue(_HotkeyRegistrarSetEnabled(Handle, false, _HKRT_NativeHotkey))
	Before := _HKRT_Events.Length
	AssertEqual(true, _HotkeyRegistrarSetEnabled(Handle, false, _HKRT_NativeHotkey),
		"already disabled is the requested state")
	AssertEqual(Before, _HKRT_Events.Length)
	Reserved := _HKRT_Reserve("Ctrl+K", _HKRT_First)
	for Index, Want in [true, false]
		AssertEqual(false, _HotkeyRegistrarSetEnabled(Reserved, Want, _HKRT_NativeHotkey),
			"a reservation is neither enabled nor disabled: " . Index)
	AssertEqual(false, _HotkeyRegistrarSetEnabled("hotkey#999", true, _HKRT_NativeHotkey))
	AssertEqual(false, _HotkeyRegistrarSetEnabled(0, true, _HKRT_NativeHotkey))
	AssertEqual(false, HotkeyRegistrarUnbind(0))
	AssertEqual(false, HotkeyRegistrarUnbind("hotkey#999"))
	AssertEqual("", HotkeyRegistrarChordOf(0))
	AssertEqual("", HotkeyRegistrarPhysicalIdentityOf("hotkey#999"))
}
Test("hotkey registrar: each lifecycle call answers for the state it finds", _HRLC_SetEnabledAnswers)

_HRLC_RefusedActivationBindsNothing() {
	global _HKRT_ThrowOnSpecs
	_HKRT_Reset()
	_HKRT_ThrowOnSpecs["^j"] := true
	AssertEqual("", _HKRT_Bind("Ctrl+J", _HKRT_First), "a refused On yields no handle")
	AssertEqual(0, HotkeyRegistrarLiveCount())
	AssertEqual(0, HotkeyRegistrarLiveSpecs().Length)
}
Test("hotkey registrar: a refused activation leaves nothing bound", _HRLC_RefusedActivationBindsNothing)

_HRLC_LiveSpecsListOnlyLiveOwners() {
	_HKRT_Reset()
	Gone := _HKRT_Bind("Ctrl+J", _HKRT_First, "gone")
	Off := _HKRT_Bind("Ctrl+K", _HKRT_First, "disabled owner")
	_HKRT_Reserve("Ctrl+L", _HKRT_First, "reserved owner")
	_HotkeyRegistrarSetEnabled(Off, false, _HKRT_NativeHotkey)
	_HotkeyRegistrarRetire(Gone, _HKRT_NativeHotkey)
	Found := Map()
	for Entry in HotkeyRegistrarLiveSpecs()
		Found[Entry["spec"]] := Entry["owner"]
	AssertEqual(2, Found.Count)
	AssertEqual("disabled owner", Found["^k"])
	AssertEqual("reserved owner", Found["^l"])
	AssertEqual(1, HotkeyRegistrarLiveCount() - 1, "two handles stay held")
}
Test("hotkey registrar: the live list keeps disabled and reserved owners only",
	_HRLC_LiveSpecsListOnlyLiveOwners)

_HRLC_NativeProbeFailsClosed() {
	_HKRT_Reset()
	AssertTrue(_HotkeyRegistrarNativeExists("^f20", , _HRIDM_Throw), "a failing probe")
	AssertTrue(_HotkeyRegistrarNativeExists("^f20", , , _HRIDM_Throw), "a failing context")
	AssertFalse(_HotkeyRegistrarNativeExists("^f20", _HKRT_NativeHotkey),
		"an injected native seam never reads the live process")
	AssertFalse(_HotkeyRegistrarNativeExists("^!+f20"), "nothing holds this chord")
	Hotkey("^!+f21", (*) => 0, "Off")
	AssertTrue(_HotkeyRegistrarNativeExists("^!+f21"), "a disabled variant still exists")
	AssertTrue(_HotkeyRegistrarNativeExists([]), "an unreadable name is occupied")
	AssertFalse(_HotkeyRegistrarBrokerProbe("^!+f20"))
	AssertTrue(_HotkeyRegistrarBrokerProbe("^!+f21"))
	AssertTrue(_HotkeyRegistrarBrokerProbe([]), "the broker probe fails closed")
}
Test("hotkey registrar: native probes report an unknown state as occupied", _HRLC_NativeProbeFailsClosed)

_HRLC_BrokerKeepsItsPorts() {
	global _HRLC_HotIfCalls, _HKRT_NativeBindings
	_HKRT_Reset()
	Descriptor := _HRLC_ScanDescriptor("#sc027")
	Handle := HotkeyRegistrarReservePhysicalBroker("Cmd+SC027", _HKRT_First, "broker",
		Descriptor, (*) => true, _HRLC_Ports())
	Assert(Handle != "", "the broker must reserve")
	AssertEqual("#sc0027", HotkeyRegistrarPhysicalIdentityOf(Handle))
	AssertTrue(_HotkeyRegistrarActivate(Handle), "the retained native port activates")
	AssertTrue(_HKRT_NativeBindings["#sc027"].enabled)
	_HRLC_HotIfCalls["retained"] := 0
	_HRLC_HotIfCalls["explicit"] := 0
	AssertTrue(_HotkeyRegistrarSetEnabled(Handle, false, _HKRT_NativeHotkey,
		_HRLC_HotIf.Bind("explicit")))
	AssertEqual(1, _HRLC_HotIfCalls["explicit"], "an explicit context stays authoritative")
	AssertEqual(0, _HRLC_HotIfCalls["retained"])
	AssertTrue(HotkeyRegistrarUnbind(Handle))
}
Test("hotkey registrar: a physical broker keeps its own native ports", _HRLC_BrokerKeepsItsPorts)

_HRLC_BrokerRefusals() {
	global _HKRT_NativeBindings
	_HKRT_Reset()
	Descriptor := _HRLC_ScanDescriptor("#sc027")
	AssertEqual("", HotkeyRegistrarReservePhysicalBroker("Cmd+SC027", _HKRT_First, "broker",
		Descriptor, 0, _HRLC_Ports()), "a broker needs a criterion")
	AssertEqual("", HotkeyRegistrarReservePhysicalBroker("Cmd+SC027", _HKRT_First, "broker",
		Map(), (*) => true, _HRLC_Ports()), "a broker needs a resolved identity")
	_HKRT_NativeBindings["#sc027"] := {callback: _HKRT_Second, enabled: true}
	AssertEqual("", HotkeyRegistrarReservePhysicalBroker("Cmd+SC027", _HKRT_First, "broker",
		Descriptor, (*) => true, _HRLC_Ports()), "an occupied variant is left to its owner")
	for Index, Name in ["hotkey", "hotif", "probe"] {
		Ports := _HRLC_Ports()
		Ports.Delete(Name)
		Message := ""
		try HotkeyRegistrarReservePhysicalBroker("Cmd+SC027", _HKRT_First, "broker",
			Descriptor, (*) => true, Ports)
		catch TypeError as Err
			Message := Err.Message
		Assert(InStr(Message, "native ownership ports"), "a broker without " . Name . " must throw")
	}
}
Test("hotkey registrar: a physical broker refuses without criterion, identity or ports",
	_HRLC_BrokerRefusals)

_HRLC_BrokerDefaultsToTheRealContext() {
	_HKRT_Reset()
	Handle := HotkeyRegistrarReservePhysicalBroker("Cmd+SC07F", _HKRT_First, "broker",
		_HRLC_ScanDescriptor("#sc07f"), (*) => false)
	Assert(Handle != "", "the default ports must reserve an inert variant")
	AssertEqual("#sc007F", HotkeyRegistrarPhysicalIdentityOf(Handle))
	AssertTrue(HotkeyRegistrarUnbind(Handle))
}
Test("hotkey registrar: a physical broker reserves through the real context by default",
	_HRLC_BrokerDefaultsToTheRealContext)
