; tests/unit/metrics/engine/system/test_observed_states.ahk

; ==============================================================================
; MODULE: Observed State Tests
; DESCRIPTION:
; The network, the VPN, the sound and a running capture: which reading is a change,
; what its event says, and that a reading that failed changes nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

; Runs Body with the recording journal and the state of Owner put back afterwards.
_KOS_Run(Owner, Names, Body) {
	return JournalHome_Run.Bind(_KOS_In.Bind(Owner, Names, Body))
}
_KOS_In(Owner, Names, Body, Home) {
	global _Stub_AppendLogRows
	SavedRows := _Stub_AppendLogRows, Saved := Map()
	for Name in Names
		Saved[Name] := Owner.%Name%
	Keystats.session_app := "editor.exe"
	_Stub_AppendLogRows := []
	try Body.Call(Home)
	finally {
		_Stub_AppendLogRows := SavedRows
		for Name, Value in Saved
			Owner.%Name% := Value
	}
}

; The rows written since the last call, each checked to hold these fields and no other.
_KOS_Wrote(Message, Expected*) {
	global _Stub_AppendLogRows
	Rows := _Stub_AppendLogRows, _Stub_AppendLogRows := []
	AssertEqual(Expected.Length, Rows.Length, Message)
	for Index, Fields in Expected {
		AssertEqual(Fields.Count + 1, Rows[Index].Count, Message . " says no more")
		AssertEqual("editor.exe", Rows[Index]["app"], Message)
		for Name, Value in Fields
			AssertEqual(Value, Rows[Index][Name], Message . ": " . Name)
	}
}

_KOS_Paused(Tick, Message) {
	Keystats.initialized := false
	Tick.Call()
	Keystats.initialized := true
	Suspend(true)
	try Tick.Call()
	finally Suspend(false)
	_KOS_Wrote(Message)
}

_KOS_Wifi(Home) {
	Sample := 0
	KLNet.wifi_snapshot_fn := () => Sample
	KLNet.wifi_status := NI_WIFI_STATUS_UNKNOWN, KLNet.last_ssid_hash := "", KLNet.last_signal := ""
	KLNet.wifi_poll_active := false
	See := (Status, Hash := "", Signal := "") => (Sample := Map("status", Status, "ssid_hash", Hash, "signal_pct", Signal), KL_Net_WifiTick())
	On := NI_WIFI_STATUS_CONNECTED, Off := NI_WIFI_STATUS_DISCONNECTED
	Joined := (Hash, Signal, Before) => Map("type", "network_change", "connection_state", On, "ssid_hash", Hash,
		"signal", Signal, "prev_connection_state", Before)
	Sample := Map("status", On, "ssid_hash", "A", "signal_pct", 80)
	_KOS_Paused(KL_Net_WifiTick, "a paused driver")
	See.Call(On, "A", 80)
	_KOS_Wrote("a first network", Joined.Call("A", "excellent", NI_WIFI_STATUS_UNKNOWN))
	See.Call(On, "A", 100)
	_KOS_Wrote("the same strength")
	for Percent, Name in Map(79, "good", 59, "fair", 39, "poor") {
		See.Call(On, "A", Percent)
		Change := Joined.Call("A", Name, On)
		Change["prev_ssid_hash"] := "A"
		_KOS_Wrote("strength " . Percent, Change)
	}
	for Percent, Name in Map(40, "fair", 60, "good", 80, "excellent") {
		See.Call(On, "A", Percent)
		AssertEqual(Name, KLNet.last_signal, "strength " . Percent)
	}
	_KOS_Wrote_Reset()
	for Bad in [[NI_WIFI_STATUS_UNKNOWN], ["other", "B", 80], [On, "", 80], [On, 5, 80], [On, "B", "80"]] {
		See.Call(Bad*)
		_KOS_Wrote("a reading that says nothing: " . A_Index)
		AssertEqual("A", KLNet.last_ssid_hash)
	}
	Sample := 0
	KL_Net_WifiTick()
	_KOS_Wrote("no reading")
	See.Call(Off)
	_KOS_Wrote("the network left", Map("type", "network_change", "connection_state", Off, "prev_connection_state", On,
		"ssid_hash", "", "signal", "", "prev_ssid_hash", "A"))
	AssertEqual(Off, KLNet.wifi_status)
	AssertEqual("", KLNet.last_ssid_hash . KLNet.last_signal)
	See.Call(Off)
	_KOS_Wrote("still without one")
	See.Call(On, "A", 80)
	_KOS_Wrote("back", Joined.Call("A", "excellent", Off))
	KLNet.wifi_poll_active := true
	See.Call(Off)
	_KOS_Wrote("a reading under way")
	KLNet.wifi_poll_active := false
	KLNet.wifi_snapshot_fn := (*) => _KOS_Throw("service gone")
	KL_Net_WifiTick()
	AssertEqual(1, JournalHome_Logged(Home, "preserving the last accepted state: service gone"))
	AssertFalse(KLNet.wifi_poll_active, "the next reading can run")
	AssertEqual(On, KLNet.wifi_status)
}
_KOS_Wrote_Reset() {
	global _Stub_AppendLogRows
	_Stub_AppendLogRows := []
}
_KOS_Throw(Text) {
	throw Error(Text)
}
Test("Observed states: a Wi-Fi change is written once, with what it replaces (observed-states)", _KOS_Run(KLNet,
	["wifi_snapshot_fn", "wifi_status", "last_ssid_hash", "last_signal", "wifi_poll_active"], _KOS_Wifi))

_KOS_Reach(Home) {
	Status := NI_BINARY_STATUS_UP
	KLNet.reach_status_fn := () => Status, KLNet.internet_up := false
	_KOS_Paused(KL_Net_ReachTick, "a paused driver")
	KL_Net_ReachTick()
	_KOS_Wrote("up", Map("type", "internet_up"))
	KL_Net_ReachTick()
	_KOS_Wrote("still up")
	Status := NI_BINARY_STATUS_DOWN
	KL_Net_ReachTick()
	_KOS_Wrote("down", Map("type", "internet_down"))
	AssertFalse(KLNet.internet_up)
	KL_Net_ReachTick()
	_KOS_Wrote("still down")
	for Unknown in [NI_BINARY_STATUS_UNKNOWN, "other"] {
		JournalHome_ForgetLines(Home)
		Status := Unknown
		KL_Net_ReachTick()
		AssertEqual(1, JournalHome_Logged(Home, "Internet state is unknown"))
	}
	KLNet.reach_status_fn := (*) => _KOS_Throw("no answer")
	KL_Net_ReachTick()
	AssertEqual(1, JournalHome_Logged(Home, "Internet probe failed; preserving state: no answer"))
	_KOS_Wrote("an unknown state")
	AssertFalse(KLNet.internet_up)
}
Test("Observed states: the connection is lost and found once each (observed-states)",
	_KOS_Run(KLNet, ["reach_status_fn", "internet_up"], _KOS_Reach))

_KOS_Vpn(Home) {
	Status := NI_BINARY_STATUS_UP
	KLNet.vpn_status_fn := () => Status, KLNet.vpn_active := false, KLNet.vpn_adapter_name := ""
	_KOS_Paused(KL_Net_VpnTick, "a paused driver")
	KL_Net_VpnTick()
	_KOS_Wrote("on", Map("type", "vpn_connected", "adapter", "vpn"))
	AssertTrue(KLNet.vpn_active)
	KL_Net_VpnTick()
	_KOS_Wrote("still on")
	Status := NI_BINARY_STATUS_UNKNOWN
	KL_Net_VpnTick()
	AssertEqual(1, JournalHome_Logged(Home, "VPN state is unknown"))
	KLNet.vpn_status_fn := (*) => _KOS_Throw("no answer")
	KL_Net_VpnTick()
	AssertEqual(1, JournalHome_Logged(Home, "VPN probe failed; preserving state: no answer"))
	_KOS_Wrote("an unknown state")
	AssertTrue(KLNet.vpn_active)
	KLNet.vpn_status_fn := () => NI_BINARY_STATUS_DOWN
	KL_Net_VpnTick()
	_KOS_Wrote("off", Map("type", "vpn_disconnected", "adapter", "vpn"))
	AssertFalse(KLNet.vpn_active)
	AssertEqual("", KLNet.vpn_adapter_name)
	KL_Net_VpnTick()
	_KOS_Wrote("still off")
}
Test("Observed states: a VPN is on and off once each (observed-states)",
	_KOS_Run(KLNet, ["vpn_status_fn", "vpn_active", "vpn_adapter_name"], _KOS_Vpn))

_KOS_Capture(Home) {
	Sample := 0
	KLAVState.capture_snapshot_fn := () => Sample, KLAVState.capture_active := false, KLAVState.capture_exe := ""
	See := (Status, Exe := "") => (Sample := Map("status", Status, "exe", Exe), KL_AV_SlowTick())
	Sample := Map("status", KL_AV_CAPTURE_STATUS_ACTIVE, "exe", "obs64.exe")
	_KOS_Paused(KL_AV_SlowTick, "a paused driver")
	See.Call(KL_AV_CAPTURE_STATUS_INACTIVE)
	_KOS_Wrote("no capture")
	See.Call(KL_AV_CAPTURE_STATUS_ACTIVE, "obs64.exe")
	_KOS_Wrote("a capture", Map("type", "screen_recording_start", "exe", "obs64.exe"))
	See.Call(KL_AV_CAPTURE_STATUS_ACTIVE, "zoom.exe")
	_KOS_Wrote("a second one is the same capture")
	AssertEqual("obs64.exe", KLAVState.capture_exe)
	for Bad in [[KL_AV_CAPTURE_STATUS_UNKNOWN], ["other", "zoom.exe"], [KL_AV_CAPTURE_STATUS_ACTIVE, ""],
		[KL_AV_CAPTURE_STATUS_ACTIVE, 5]] {
		JournalHome_ForgetLines(Home)
		See.Call(Bad*)
		AssertEqual(1, JournalHome_Logged(Home, "Capture-process state is unknown"), "reading " . A_Index)
	}
	Sample := 0
	KL_AV_SlowTick()
	KLAVState.capture_snapshot_fn := (*) => _KOS_Throw("no list")
	KL_AV_SlowTick()
	AssertEqual(1, JournalHome_Logged(Home, "Capture-process probe failed; preserving state: no list"))
	_KOS_Wrote("an unknown state")
	KLAVState.capture_snapshot_fn := () => Map("status", KL_AV_CAPTURE_STATUS_INACTIVE)
	KL_AV_SlowTick()
	_KOS_Wrote("the end", Map("type", "screen_recording_end", "exe", "obs64.exe"))
	AssertFalse(KLAVState.capture_active)
	AssertEqual("", KLAVState.capture_exe)
	for Name in KLAVConst.CAPTURE_EXES
		AssertTrue(RegExMatch(Name, "^[a-z0-9]+\.exe$") > 0, "<" . Name . "> is a program in lower case")
	AssertEqual(KL_AV_CAPTURE_STATUS_INACTIVE, _KL_AV_FindCaptureExeSnapshot()["status"], "none runs here")
	KLAVConst.CAPTURE_EXES.Push(StrLower(StrSplit(A_AhkPath, "\")[-1]))
	try {
		Found := _KL_AV_FindCaptureExeSnapshot()
		AssertEqual(KL_AV_CAPTURE_STATUS_ACTIVE, Found["status"], "a listed program that runs is found")
		AssertEqual(KLAVConst.CAPTURE_EXES[-1], Found["exe"])
	} finally KLAVConst.CAPTURE_EXES.Pop()
}
Test("Observed states: a screen capture starts and ends once (observed-states)",
	_KOS_Run(KLAVState, ["capture_snapshot_fn", "capture_active", "capture_exe"], _KOS_Capture))

; Timers armed by a module, by the period asked for.
_KOS_Timers(Home) {
	for Group in [[KL_Net_Start, KL_Net_Stop, [-5000, -8000, -11000], 7], [KL_AV_Start, KL_AV_Stop, [-3000, 1000, 30000], 3]] {
		Periods := []
		Timer := (Callback, Period) => Periods.Push(Period)
		AssertTrue(Group[1].Call(Timer))
		AssertEqual(Group[3].Length, Periods.Length)
		for Index, Period in Group[3]
			AssertEqual(Period, Periods[Index])
		AssertFalse(Group[1].Call(Timer), "it starts once")
		Periods.Length := 0
		AssertTrue(Group[2].Call(Timer))
		AssertEqual(Group[4], Periods.Length, "each timer is stopped")
		for Period in Periods
			AssertEqual(0, Period)
	}
	Armed := []
	Port := (Callback, Period) => Armed.Push(Period)
	Mine := (*) => 0, Other := (*) => 1
	AssertFalse(_KL_Net_ArmOwnedRecurring("vpn_fn", Mine, 5, Port), "a stopped module arms nothing")
	KLNet.vpn_fn := Mine
	Previous := Critical(37)
	try {
		AssertFalse(_KL_Net_ArmOwnedRecurring("vpn_fn", Other, 5, Port), "nor does a probe of another start")
		AssertTrue(_KL_Net_ArmOwnedRecurring("vpn_fn", Mine, 5, Port))
		AssertEqual(37, A_IsCritical)
	} finally {
		Critical(Previous)
		KLNet.vpn_fn := unset
	}
	AssertEqual(1, Armed.Length)
	AssertEqual(5, Armed[1])
}
Test("Observed states: the probes start staggered and all stop (observed-states)",
	_KOS_Run(KLNet, ["vpn_active", "vpn_adapter_name"], _KOS_Timers))
