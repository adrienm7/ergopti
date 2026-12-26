; tests/unit/metrics/engine/system/test_network_transitions.ahk

; ==============================================================================
; MODULE: Keystats Wi-Fi Transition Regression Tests
; DESCRIPTION:
; Proves that a real disconnect clears the accepted SSID state so reconnecting
; to the same network emits a new event, while an unknown adapter result keeps
; the prior state and cannot manufacture a disconnect/reconnect pair. (AHK-23.)
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================================
; =============================================
; ======= 1/ Deterministic adapter seam =======
; =============================================
; =============================================

class _KLNet_TestSamples {
	static items := []
	static index := 0
}

_KLNet_SetSamples(items) {
	_KLNet_TestSamples.items := items
	_KLNet_TestSamples.index := 0
}

_KLNet_NextSample() {
	_KLNet_TestSamples.index += 1
	return _KLNet_TestSamples.items[_KLNet_TestSamples.index]
}

_KLNet_SaveState() {
	global _Stub_AppendLogRows
	return Map(
		"initialized", Keystats.initialized,
		"rows",        _Stub_AppendLogRows,
		"status",      KLNet.wifi_status,
		"hash",        KLNet.last_ssid_hash,
		"signal",      KLNet.last_signal,
		"active",      KLNet.wifi_poll_active,
		"snapshot_fn", KLNet.wifi_snapshot_fn
	)
}

_KLNet_PrepareSequence(samples) {
	global _Stub_AppendLogRows
	Keystats.initialized    := true
	_Stub_AppendLogRows      := []
	KLNet.wifi_status        := NI_WIFI_STATUS_UNKNOWN
	KLNet.last_ssid_hash     := ""
	KLNet.last_signal        := ""
	KLNet.wifi_poll_active   := false
	KLNet.wifi_snapshot_fn   := _KLNet_NextSample
	_KLNet_SetSamples(samples)
}

_KLNet_RestoreState(saved) {
	global _Stub_AppendLogRows
	Keystats.initialized  := saved["initialized"]
	_Stub_AppendLogRows    := saved["rows"]
	KLNet.wifi_status      := saved["status"]
	KLNet.last_ssid_hash   := saved["hash"]
	KLNet.last_signal      := saved["signal"]
	KLNet.wifi_poll_active := saved["active"]
	KLNet.wifi_snapshot_fn := saved["snapshot_fn"]
}





; ==========================================================
; ==========================================================
; ======= 2/ Disconnect and reconnect are observable =======
; ==========================================================
; ==========================================================

_KLNet_DisconnectThenSameSsidReconnects() {
	global _Stub_AppendLogRows
	saved := _KLNet_SaveState()
	try {
		_KLNet_PrepareSequence([
			Map("status", NI_WIFI_STATUS_CONNECTED, "ssid_hash", "hash-a", "signal_pct", 65),
			Map("status", NI_WIFI_STATUS_DISCONNECTED),
			Map("status", NI_WIFI_STATUS_CONNECTED, "ssid_hash", "hash-a", "signal_pct", 65)
		])

		KL_Net_WifiTick()
		KL_Net_WifiTick()
		KL_Net_WifiTick()

		AssertEqual(3, _Stub_AppendLogRows.Length,
			"A -> disconnected -> same A must emit baseline, disconnect, and reconnect")
		disconnect := _Stub_AppendLogRows[2]
		reconnect  := _Stub_AppendLogRows[3]
		AssertEqual(NI_WIFI_STATUS_DISCONNECTED, disconnect["connection_state"],
			"the second row must identify a proven disconnect")
		AssertEqual("hash-a", disconnect["prev_ssid_hash"],
			"the disconnect must retain the network being left")
		AssertEqual(NI_WIFI_STATUS_CONNECTED, reconnect["connection_state"],
			"the third row must identify the reconnect")
		AssertEqual("hash-a", reconnect["ssid_hash"],
			"the reconnect must publish the newly accepted SSID")
		AssertEqual(NI_WIFI_STATUS_CONNECTED, KLNet.wifi_status,
			"the accepted state must finish connected")
		AssertEqual("hash-a", KLNet.last_ssid_hash,
			"the accepted state must finish on the reconnected SSID")
	} finally {
		_KLNet_RestoreState(saved)
	}
}





; ======================================================
; ======================================================
; ======= 3/ Adapter errors preserve known state =======
; ======================================================
; ======================================================

_KLNet_UnknownThenSameSsidDoesNotReconnect() {
	global _Stub_AppendLogRows
	saved := _KLNet_SaveState()
	try {
		_KLNet_PrepareSequence([
			Map("status", NI_WIFI_STATUS_CONNECTED, "ssid_hash", "hash-a", "signal_pct", 65),
			Map("status", NI_WIFI_STATUS_UNKNOWN),
			Map("status", NI_WIFI_STATUS_CONNECTED, "ssid_hash", "hash-a", "signal_pct", 65)
		])

		KL_Net_WifiTick()
		KL_Net_WifiTick()
		KL_Net_WifiTick()

		AssertEqual(1, _Stub_AppendLogRows.Length,
			"A -> adapter error -> same A must emit only the initial baseline")
		AssertEqual(NI_WIFI_STATUS_CONNECTED, KLNet.wifi_status,
			"an unknown sample must preserve connected state")
		AssertEqual("hash-a", KLNet.last_ssid_hash,
			"an unknown sample must preserve the accepted SSID hash")
		AssertEqual("good", KLNet.last_signal,
			"an unknown sample must preserve the accepted signal bucket")
	} finally {
		_KLNet_RestoreState(saved)
	}
}


Test("keystats network: A/disconnected/A emits disconnect and reconnect (AHK-23)",
	_KLNet_DisconnectThenSameSsidReconnects)
Test("keystats network: A/unknown/A preserves state without false transitions (AHK-23)",
	_KLNet_UnknownThenSameSsidDoesNotReconnect)





; ================================================================
; ================================================================
; ======= 4/ Binary probe failures preserve accepted state =======
; ================================================================
; ================================================================

class _KL_BinaryProbeSamples {
	static items := []
	static index := 0
}

_KL_BinaryProbeSet(items) {
	_KL_BinaryProbeSamples.items := items
	_KL_BinaryProbeSamples.index := 0
}

_KL_BinaryProbeNext() {
	_KL_BinaryProbeSamples.index += 1
	return _KL_BinaryProbeSamples.items[_KL_BinaryProbeSamples.index]
}

_KLNet_AssertUnknownSequence(TickFn, StateOwner, StateName, InitialValue, StableStatus) {
	global _Stub_AppendLogRows
	_Stub_AppendLogRows := []
	StateOwner.%StateName% := InitialValue
	_KL_BinaryProbeSet([NI_BINARY_STATUS_UNKNOWN, StableStatus])
	TickFn.Call()
	AssertEqual(InitialValue, StateOwner.%StateName%,
		"unknown must preserve the prior accepted binary state")
	TickFn.Call()
	AssertEqual(InitialValue, StateOwner.%StateName%,
		"recovery to the same state must remain stable")
	AssertEqual(0, _Stub_AppendLogRows.Length,
		"unknown followed by the same state must emit no false transition")
}

_KLNet_UnknownInternetAndVpnSamplesAreIgnored() {
	global _Stub_AppendLogRows
	saved := Map(
		"initialized", Keystats.initialized,
		"rows", _Stub_AppendLogRows,
		"internet_up", KLNet.internet_up,
		"vpn_active", KLNet.vpn_active,
		"reach_fn", KLNet.reach_status_fn,
		"vpn_fn", KLNet.vpn_status_fn)
	Captured := []
	try {
		Keystats.initialized := true
		KLNet.reach_status_fn := _KL_BinaryProbeNext
		KLNet.vpn_status_fn := _KL_BinaryProbeNext
		LoggerSetTestSink((Line) => Captured.Push(Line))

		_KLNet_AssertUnknownSequence(KL_Net_ReachTick, KLNet, "internet_up",
			true, NI_BINARY_STATUS_UP)
		_KLNet_AssertUnknownSequence(KL_Net_ReachTick, KLNet, "internet_up",
			false, NI_BINARY_STATUS_DOWN)
		_KLNet_AssertUnknownSequence(KL_Net_VpnTick, KLNet, "vpn_active",
			true, NI_BINARY_STATUS_UP)
		_KLNet_AssertUnknownSequence(KL_Net_VpnTick, KLNet, "vpn_active",
			false, NI_BINARY_STATUS_DOWN)

		UnknownLogs := 0
		for Line in Captured {
			if InStr(Line, "state is unknown")
				UnknownLogs += 1
		}
		AssertEqual(2, UnknownLogs,
			"each network/VPN sensor must keep unknown observations diagnostic-visible")
	} finally {
		LoggerClearTestSink()
		Keystats.initialized := saved["initialized"]
		_Stub_AppendLogRows := saved["rows"]
		KLNet.internet_up := saved["internet_up"]
		KLNet.vpn_active := saved["vpn_active"]
		KLNet.reach_status_fn := saved["reach_fn"]
		KLNet.vpn_status_fn := saved["vpn_fn"]
	}
}

_KLAV_UnknownCaptureSamplesAreIgnored() {
	global _Stub_AppendLogRows
	saved := Map(
		"initialized", Keystats.initialized,
		"rows", _Stub_AppendLogRows,
		"active", KLAVState.capture_active,
		"exe", KLAVState.capture_exe,
		"snapshot_fn", KLAVState.capture_snapshot_fn)
	Captured := []
	try {
		Keystats.initialized := true
		KLAVState.capture_snapshot_fn := _KL_BinaryProbeNext
		LoggerSetTestSink((Line) => Captured.Push(Line))

		_Stub_AppendLogRows := []
		KLAVState.capture_active := true
		KLAVState.capture_exe := "obs64.exe"
		_KL_BinaryProbeSet([
			Map("status", KL_AV_CAPTURE_STATUS_UNKNOWN),
			Map("status", KL_AV_CAPTURE_STATUS_ACTIVE, "exe", "obs64.exe")])
		KL_AV_ScanCapture()
		KL_AV_ScanCapture()
		AssertTrue(KLAVState.capture_active)
		AssertEqual("obs64.exe", KLAVState.capture_exe)
		AssertEqual(0, _Stub_AppendLogRows.Length,
			"active/unknown/active must emit no false capture end/start pair")

		KLAVState.capture_active := false
		KLAVState.capture_exe := ""
		_KL_BinaryProbeSet([
			Map("status", KL_AV_CAPTURE_STATUS_UNKNOWN),
			Map("status", KL_AV_CAPTURE_STATUS_INACTIVE)])
		KL_AV_ScanCapture()
		KL_AV_ScanCapture()
		AssertFalse(KLAVState.capture_active)
		AssertEqual(0, _Stub_AppendLogRows.Length,
			"inactive/unknown/inactive must emit no capture transition")

		UnknownLogs := 0
		for Line in Captured {
			if InStr(Line, "Capture-process state is unknown")
				UnknownLogs += 1
		}
		AssertEqual(1, UnknownLogs,
			"unknown capture observations must remain diagnostic-visible")
	} finally {
		LoggerClearTestSink()
		Keystats.initialized := saved["initialized"]
		_Stub_AppendLogRows := saved["rows"]
		KLAVState.capture_active := saved["active"]
		KLAVState.capture_exe := saved["exe"]
		KLAVState.capture_snapshot_fn := saved["snapshot_fn"]
	}
}

; The WLAN service held the keyboard's thread 0.33 to 1.42 s: the poll starts a read,
; and what it found is applied by a later turn.
_KLNet_PollNeverReadsItself() {
	global _Stub_AppendLogRows
	Saved := _KLNet_SaveState()
	SavedBegin := KLNet.wifi_begin_fn, SavedBegun := KLNet.wifi_read_begun
	HadCollector := KLNet.HasOwnProp("wifi_collect_fn")
	if HadCollector
		SavedCollector := KLNet.wifi_collect_fn
	Steps := [], Armed := []
	Collector := (*) => 0
	try {
		_KLNet_PrepareSequence([Map("status", NI_WIFI_STATUS_CONNECTED, "ssid_hash", "hash-a", "signal_pct", 65)])
		KLNet.wifi_read_begun := false
		KLNet.wifi_begin_fn := () => Steps.Push("begin")
		KLNet.wifi_collect_fn := Collector
		KL_Net_WifiPoll((Property, Callback, Period) => Armed.Push([Callback, Period]))
		AssertEqual(1, Steps.Length, "the first turn starts a read")
		AssertEqual(0, _Stub_AppendLogRows.Length, "and waits for no answer")
		AssertEqual(1, Armed.Length)
		AssertEqual(ObjPtr(Collector), ObjPtr(Armed[1][1]), "its answer is collected soon")
		AssertEqual(-RegistryEarlyGet("keystats", "wifi_collect_delay_ms"), Armed[1][2])
		KL_Net_WifiPoll((*) => 0)
		AssertEqual(1, _Stub_AppendLogRows.Length, "an answer that came late is taken by the next turn")
		AssertEqual(2, Steps.Length, "which starts the next read")
		KLNet.wifi_read_begun := false
		KLNet.wifi_begin_fn := _KLNet_RefuseRead
		KL_Net_WifiPoll((*) => Steps.Push("armed"))
		AssertEqual(2, Steps.Length, "a read that cannot start leaves nothing to collect")
		AssertEqual(1, _Stub_AppendLogRows.Length)
	} finally {
		KLNet.wifi_begin_fn := SavedBegin
		KLNet.wifi_read_begun := SavedBegun
		if HadCollector
			KLNet.wifi_collect_fn := SavedCollector
		else
			KLNet.DeleteProp("wifi_collect_fn")
		_KLNet_RestoreState(Saved)
	}
}
_KLNet_RefuseRead() {
	throw Error("no thread")
}
Test("keystats network: the Wi-Fi poll never waits for the WLAN service (wifi-off-thread)", _KLNet_PollNeverReadsItself)

_KLNet_ProbeSample(Status, Signal, Age, Octets) {
	Sample := _NI_NewWifiProbeSample()
	for Index, Value in [Status, Signal, Age, Octets.Length]
		NumPut("UInt", Value, Sample, (Index - 1) * 4)
	for Index, Octet in Octets
		if Index <= NI_WLAN_MAX_SSID_LEN
			NumPut("UChar", Octet, Sample, NI_WIFI_PROBE_SSID_OFFSET + Index - 1)
	return _NI_WifiSnapshotOf(Sample)
}
_KLNet_ProbeSamplesAreTyped() {
	Known := _KLNet_ProbeSample(NI_WIFI_PROBE_CONNECTED, 65, 10, [0xC3, 0x28])
	AssertEqual(NI_WIFI_STATUS_CONNECTED, Known["status"])
	AssertEqual(CryptoSha256("c328"), Known["ssid_hash"], "a network keeps the digest it had in the stored metrics")
	AssertEqual(65, Known["signal_pct"])
	AssertEqual(NI_WIFI_STATUS_DISCONNECTED, _KLNet_ProbeSample(NI_WIFI_PROBE_DISCONNECTED, 0, 10, [])["status"])
	AssertEqual(NI_WIFI_STATUS_UNKNOWN, _KLNet_ProbeSample(0, 0, 10, [])["status"], "a failed read is no disconnect")
	AssertEqual(NI_WIFI_STATUS_UNKNOWN,
		_KLNet_ProbeSample(NI_WIFI_PROBE_DISCONNECTED, 0, NI_WIFI_PROBE_MAX_AGE_MS + 1, [])["status"],
		"an answer from before a pause says nothing of now")
	AssertEqual(NI_WIFI_STATUS_UNKNOWN, _KLNet_ProbeSample(NI_WIFI_PROBE_CONNECTED, 65, 10, [])["status"])
	TooLong := []
	loop NI_WLAN_MAX_SSID_LEN + 1
		TooLong.Push(0x61)
	AssertEqual(NI_WIFI_STATUS_UNKNOWN, _KLNet_ProbeSample(NI_WIFI_PROBE_CONNECTED, 65, 10, TooLong)["status"])
}
Test("network info: a probe sample reads as the snapshot it replaces (wifi-off-thread)", _KLNet_ProbeSamplesAreTyped)

; The tracked DLL itself, with or without a WLAN service on this machine.
_KLNet_TrackedProbeAnswers() {
	NI_BeginWifiRead()
	Status := NI_CollectWifiSnapshot()["status"]
	AssertTrue(Status == NI_WIFI_STATUS_UNKNOWN || Status == NI_WIFI_STATUS_CONNECTED
		|| Status == NI_WIFI_STATUS_DISCONNECTED, "a read under way is an unknown one")
	NI_BeginWifiRead()
}
Test("network info: the tracked DLL reads the Wi-Fi on its own thread (wifi-off-thread)", _KLNet_TrackedProbeAnswers)

Test("keystats network: unknown internet and VPN samples preserve both baselines (probe-unknown-preserves-state)",
	_KLNet_UnknownInternetAndVpnSamplesAreIgnored)
Test("keystats AV: unknown capture samples preserve both baselines (probe-unknown-preserves-state)",
	_KLAV_UnknownCaptureSamplesAreIgnored)


; A later durability failure leaves KL_Stop retryable. Auxiliary Stop calls
; therefore cannot append the same accepted closing row on every retry.
_KLNet_StopClosesOnce(StopFn, Owner, ActiveProperty, NameProperty, EventType) {
	global _Stub_AppendLogRows, _Stub_AppendLogAccept
	global _Stub_AppendLogRejectSuspend, _Stub_AppendLogHook
	SavedRows := _Stub_AppendLogRows
	SavedAccept := _Stub_AppendLogAccept
	SavedReject := _Stub_AppendLogRejectSuspend
	SavedHook := _Stub_AppendLogHook
	SavedActive := Owner.%ActiveProperty%
	SavedName := Owner.%NameProperty%
	TimerProperties := ["wifi_start_fn", "reach_start_fn", "vpn_start_fn",
		"wifi_fn", "wifi_collect_fn", "reach_fn", "vpn_fn", "warmup_fn", "fast_fn", "slow_fn"]
	SavedTimers := Map()
	for PropertyName in TimerProperties
		if Owner.HasOwnProp(PropertyName)
			SavedTimers[PropertyName] := Owner.%PropertyName%
	try {
		_Stub_AppendLogRows := []
		_Stub_AppendLogAccept := true
		_Stub_AppendLogRejectSuspend := false
		_Stub_AppendLogHook := 0
		Owner.%ActiveProperty% := true
		Owner.%NameProperty% := "closing-test"
		AssertTrue(StopFn.Call((*) => 0))
		AssertTrue(StopFn.Call((*) => 0))
		AssertEqual(1, _Stub_AppendLogRows.Length,
			"a repeated shutdown must emit the accepted close exactly once")
		AssertEqual(EventType, _Stub_AppendLogRows[1]["type"])
		AssertFalse(Owner.%ActiveProperty%, "the accepted interval must be retired")
		AssertEqual("", Owner.%NameProperty%, "retired metadata cannot seed another close")
	} finally {
		_Stub_AppendLogRows := SavedRows
		_Stub_AppendLogAccept := SavedAccept
		_Stub_AppendLogRejectSuspend := SavedReject
		_Stub_AppendLogHook := SavedHook
		Owner.%ActiveProperty% := SavedActive
		Owner.%NameProperty% := SavedName
		for PropertyName in TimerProperties {
			if SavedTimers.Has(PropertyName)
				Owner.%PropertyName% := SavedTimers[PropertyName]
			else if Owner.HasOwnProp(PropertyName)
				Owner.%PropertyName% := unset
		}
	}
}
Test("keystats network: a shutdown retry closes VPN once (sensor-close-once)",
	_KLNet_StopClosesOnce.Bind(KL_Net_Stop, KLNet, "vpn_active", "vpn_adapter_name", "vpn_disconnected"))
Test("keystats AV: a shutdown retry closes capture once (sensor-close-once)",
	_KLNet_StopClosesOnce.Bind(KL_AV_Stop, KLAVState, "capture_active", "capture_exe", "screen_recording_end"))


_KLNet_CloseAppendHook(Mode, Owner, Entry) {
	if Mode = "reenter" {
		AssertTrue(_KL_StopObservedInterval(Owner, "active", "name", "vpn_disconnected", "adapter"),
			"a committed close must already be retired before a reentrant stop")
		return
	}
	throw Error("injected closing-row failure")
}

_KLNet_CloseOutcome(Mode) {
	global _Stub_AppendLogRows, _Stub_AppendLogAccept
	global _Stub_AppendLogRejectSuspend, _Stub_AppendLogHook
	SavedRows := _Stub_AppendLogRows
	SavedAccept := _Stub_AppendLogAccept
	SavedReject := _Stub_AppendLogRejectSuspend
	SavedHook := _Stub_AppendLogHook
	Owner := {active: true, name: "closing-test"}
	try {
		_Stub_AppendLogRows := []
		_Stub_AppendLogAccept := Mode != "privacy" && Mode != "throw-before"
		_Stub_AppendLogRejectSuspend := Mode = "suspend"
		_Stub_AppendLogHook := Mode = "throw-before" || Mode = "throw-after" || Mode = "reenter"
			? _KLNet_CloseAppendHook.Bind(Mode, Owner) : 0
		Completed := _KL_StopObservedInterval(Owner, "active", "name", "vpn_disconnected", "adapter")
		AssertEqual(Mode = "privacy" || Mode = "reenter", Completed,
			"privacy is terminal; suspension and technical failures remain retryable")
		AssertEqual(Mode = "suspend" || Mode = "throw-before", Owner.active,
			"an accepted or privacy-dropped close must retire its interval")
		AssertEqual(Mode = "throw-after" || Mode = "reenter" ? 1 : 0, _Stub_AppendLogRows.Length,
			"only an acknowledged append may publish a closing row")

		_Stub_AppendLogAccept := true
		_Stub_AppendLogRejectSuspend := false
		_Stub_AppendLogHook := 0
		AssertTrue(_KL_StopObservedInterval(Owner, "active", "name", "vpn_disconnected", "adapter"))
		AssertTrue(_KL_StopObservedInterval(Owner, "active", "name", "vpn_disconnected", "adapter"))
		AssertEqual(Mode = "privacy" ? 0 : 1, _Stub_AppendLogRows.Length,
			"retry must publish pending technical debt once and never replay a privacy drop")
		AssertFalse(Owner.active)
		AssertEqual("", Owner.name)
	} finally {
		_Stub_AppendLogRows := SavedRows
		_Stub_AppendLogAccept := SavedAccept
		_Stub_AppendLogRejectSuspend := SavedReject
		_Stub_AppendLogHook := SavedHook
	}
}
for _KLNet_CloseMode in ["privacy", "suspend", "throw-before", "throw-after", "reenter"]
	Test("keystats shutdown: closing outcome " . _KLNet_CloseMode . " (sensor-close-once)",
		_KLNet_CloseOutcome.Bind(_KLNet_CloseMode))
