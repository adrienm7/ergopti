; tests/unit/core/network/adapters/test_network_information_results.ahk

; ==============================================================================
; MODULE: Network Information Results
; DESCRIPTION:
; What each NetworkInfo port method answers for every kind of WLAN observation.
; The observation comes from the adapter's own cache, so no test depends on the
; machine's Wi-Fi; the native internet and VPN readings are compared with the same
; Windows calls made here.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ WLAN answers =======
; ===============================
; ===============================

; Runs Body while the adapter holds Observation as a fresh WLAN result.
_NetInfo_With(Observation, Body) {
	global NI_WLAN_CACHE, NI_WLAN_CACHE_AT
	Saved := [NI_WLAN_CACHE, NI_WLAN_CACHE_AT]
	try {
		NI_WLAN_CACHE := Observation, NI_WLAN_CACHE_AT := A_TickCount
		return Body.Call()
	} finally
		NI_WLAN_CACHE := Saved[1], NI_WLAN_CACHE_AT := Saved[2]
}

; "caf" and 0xE9, a name that is not UTF-8.
_NetInfo_Connected() => Map("status", "connected", "ssid", "636166e9", "signal_pct", 73)

_NetInfo_ConnectedAnswers() {
	; SHA-256 of the text 636166e9
	Digest := "7e9d96d7f05ba97b702608dad2916ac1dffc8557f64d79bb56d21f2de7e58bb0"
	AssertEqual(Digest, _NetInfo_With(_NetInfo_Connected(), NI_GetSsidHash), "the digest of the octets")
	AssertEqual(73, _NetInfo_With(_NetInfo_Connected(), NI_GetSignalStrength), "the signal")
	Snapshot := _NetInfo_With(_NetInfo_Connected(), NI_GetWifiSnapshot)
	AssertEqual("connected", Snapshot["status"])
	AssertEqual(Digest, Snapshot["ssid_hash"])
	AssertEqual(73, Snapshot["signal_pct"])
	AssertEqual(3, Snapshot.Count, "the network name itself never leaves")
}
Test("network information: a connected network answers its digest and signal", _NetInfo_ConnectedAnswers)

_NetInfo_NoNetwork() {
	for Observation in [Map("status", "disconnected", "ssid", "61", "signal_pct", 5),
			Map("status", "unknown", "ssid", "61", "signal_pct", 5), Map("ssid", "61", "signal_pct", 5), 0] {
		AssertEqual("", _NetInfo_With(Observation, NI_GetSsidHash), "no digest, case " . A_Index)
		AssertEqual("", _NetInfo_With(Observation, NI_GetSignalStrength), "no signal, case " . A_Index)
	}
	AssertEqual("", _NetInfo_With(Map("status", "connected"), NI_GetSsidHash), "a connection without a name")
	AssertEqual("", _NetInfo_With(Map("status", "connected"), NI_GetSignalStrength), "a connection without a signal")
}
Test("network information: no proven connection answers an empty text", _NetInfo_NoNetwork)

_NetInfo_SnapshotStates() {
	Disconnected := _NetInfo_With(Map("status", "disconnected"), NI_GetWifiSnapshot)
	AssertEqual("disconnected", Disconnected["status"], "a proven disconnect")
	AssertEqual(1, Disconnected.Count)
	Broken := _NetInfo_Connected
	for Change in [["ssid", ""], ["ssid", 12], ["signal_pct", ""], ["signal_pct", "strong"]] {
		Observation := Broken()
		Observation[Change[1]] := Change[2]
		Snapshot := _NetInfo_With(Observation, NI_GetWifiSnapshot)
		AssertEqual("unknown", Snapshot["status"], "an incomplete connection, case " . A_Index)
		AssertEqual(1, Snapshot.Count, "carries no field, case " . A_Index)
	}
	for Observation in [Map("status", "unknown"), Map(), 0, Map("status", "connected")]
		AssertEqual("unknown", _NetInfo_With(Observation, NI_GetWifiSnapshot)["status"],
			"an unreadable observation is no disconnect, case " . A_Index)
}
Test("network information: only a proven disconnect reads as one", _NetInfo_SnapshotStates)

_NetInfo_CacheEntry() {
	Body() {
		Entry := Map("status", "connected"), Before := A_TickCount
		AssertTrue(_NI_CacheWlanResult(Entry) == Entry, "the result is handed back")
		AssertTrue(NI_WLAN_CACHE == Entry, "and held")
		AssertTrue(NI_WLAN_CACHE_AT >= Before && NI_WLAN_CACHE_AT <= A_TickCount, "with the time it was read")
	}
	_NetInfo_With(0, Body)
}
Test("network information: a WLAN result is held with its time", _NetInfo_CacheEntry)

_NetInfo_CacheAge() {
	global NI_WLAN_CACHE_TTL_MS
	Marker := Map("status", "marker")
	Aged(Age) {
		TickElapsed64.DefineProp("Call", {call: (Self, Start, Now?) => Age})
		try return _NetInfo_With(Marker, () => _NI_QueryWlan() == Marker)
		finally TickElapsed64.DeleteProp("Call")
	}
	AssertTrue(Aged(NI_WLAN_CACHE_TTL_MS - 1), "a result is served until its last millisecond")
	AssertFalse(Aged(NI_WLAN_CACHE_TTL_MS), "then the network is asked again")
}
Test("network information: a held WLAN result ages out on its millisecond", _NetInfo_CacheAge)

_NetInfo_OctetText() {
	Octets := Buffer(4, 0)
	NumPut("UChar", 0x00, "UChar", 0x0A, "UChar", 0xFF, "UChar", 0x61, Octets)
	AssertEqual("000aff61", _NI_SsidOctetsToHashInput(Octets.Ptr, 4), "two digits for each octet, in lower case")
	AssertEqual("000a", _NI_SsidOctetsToHashInput(Octets.Ptr, 2), "only the named octets")
	AssertEqual("", _NI_SsidOctetsToHashInput(Octets.Ptr, 0), "no octet")
}
Test("network information: the octets of a name become two digits each", _NetInfo_OctetText)





; =====================================
; =====================================
; ======= 2/ Wi-Fi probe sample =======
; =====================================
; =====================================

; One sample as the native thread writes it: status, signal, age, length, octets.
_NetInfo_Sample(Status, Signal, Age, Length) {
	Sample := _NI_NewWifiProbeSample()
	AssertEqual(52, Sample.Size, "four numbers, 32 octets and the read time")
	NumPut("UInt", Status, "UInt", Signal, "UInt", Age, "UInt", Length, Sample)
	loop 32
		NumPut("UChar", 0x41, Sample, 15 + A_Index)
	return _NI_WifiSnapshotOf(Sample)
}

_NetInfo_SampleBoundaries() {
	One := _NetInfo_Sample(2, 40, 0, 1)
	AssertEqual("connected", One["status"], "a name of one octet")
	; SHA-256 of the text 41
	AssertEqual("3d914f9348c9cc0ff8a79716700b9fcd4d2f3e711608004eb8f138bcba7f14d9", One["ssid_hash"])
	AssertEqual(40, One["signal_pct"])
	Longest := _NetInfo_Sample(2, 40, 30000, 32)
	AssertEqual("connected", Longest["status"], "a name of 32 octets, at the last accepted age")
	; SHA-256 of 32 times the text 41
	AssertEqual("e5476d8362bb0972c9a5ba256fd10ad8a425b952a228d5836b77ad31ccf97e40", Longest["ssid_hash"])
	AssertEqual("disconnected", _NetInfo_Sample(1, 0, 30000, 0)["status"], "a disconnect at the last accepted age")
	for Row in [[2, 0, 0], [2, 0, 33], [2, 30001, 4], [1, 30001, 0], [0, 0, 4], [3, 0, 4]] {
		Unknown := _NetInfo_Sample(Row[1], 40, Row[2], Row[3])
		AssertEqual("unknown", Unknown["status"], "an unusable sample, case " . A_Index)
		AssertEqual(1, Unknown.Count, "carries no field, case " . A_Index)
	}
}
Test("network information: a probe sample is read within its length and age", _NetInfo_SampleBoundaries)





; ===================================
; ===================================
; ======= 3/ Internet and VPN =======
; ===================================
; ===================================

_NetInfo_Internet() {
	Flags := 0
	Online := DllCall("Wininet\InternetGetConnectedState", "UInt*", &Flags, "UInt", 0, "Int") != 0
	AssertEqual(Online ? "up" : "down", NI_GetInternetStatus(), "Windows' own answer")
	Reachable := NI_IsInternetReachable()
	AssertTrue(Reachable is Integer, "the port method answers a Boolean")
	AssertEqual(Online ? 1 : 0, Reachable, "the same answer as a Boolean")
}
Test("network information: the internet state is the one Windows reports", _NetInfo_Internet)

; Whether one adapter in service has a name, read here from the same list.
_NetInfo_ServingAdapterName() {
	Size := 0
	DllCall("Iphlpapi\GetAdaptersAddresses", "UInt", 0, "UInt", 0xF, "Ptr", 0, "Ptr", 0, "UInt*", &Size, "UInt")
	List := Buffer(Max(Size, 1), 0)
	if DllCall("Iphlpapi\GetAdaptersAddresses", "UInt", 0, "UInt", 0xF, "Ptr", 0, "Ptr", List, "UInt*", &Size, "UInt") != 0
		return ""
	Entry := List.Ptr
	while Entry {
		if NumGet(Entry, 104, "UInt") == 1 {
			Name := StrGet(NumGet(Entry, 72, "Ptr"), "UTF-16")
			if Name != ""
				return Name
		}
		Entry := NumGet(Entry, 8, "Ptr")
	}
	return ""
}

_NetInfo_Vpn() {
	global NI_VPN_NAME_HINTS
	Saved := NI_VPN_NAME_HINTS
	try {
		NI_VPN_NAME_HINTS := []
		AssertEqual("down", NI_GetVpnStatus(), "an adapter whose name is no VPN's")
		AssertFalse(NI_IsVpnActive(), "the same answer as a Boolean")
		Name := _NetInfo_ServingAdapterName()
		if Name == ""
			TestNotExecuted("This host has no named network adapter in service.")
		NI_VPN_NAME_HINTS := ["no adapter has this name", StrLower(Name)]
		AssertEqual("up", NI_GetVpnStatus(), "an adapter in service that a hint names: " . Name)
		AssertTrue(NI_IsVpnActive(), "the same answer as a Boolean")
	} finally
		NI_VPN_NAME_HINTS := Saved
}
Test("network information: a VPN is an adapter in service with a known name", _NetInfo_Vpn)

_NetInfo_VpnNames() {
	for Name in ["Contoso VPN", "WireGuard Tunnel", "Tailscale", "Cisco AnyConnect Client", "GlobalProtect"] {
		Known := false
		for Hint in NI_VPN_NAME_HINTS
			Known := Known || InStr(StrLower(Name), Hint, true) > 0
		AssertTrue(Known, "a known VPN name: " . Name)
	}
	for Name in ["Ethernet", "Wi-Fi", "Loopback Pseudo-Interface 1"]
		for Hint in NI_VPN_NAME_HINTS
			AssertFalse(InStr(StrLower(Name), Hint, true), "no VPN name: " . Name)
}
Test("network information: the names of the known VPNs", _NetInfo_VpnNames)
