; tests/unit/core/network/refusals/test_network_information_over_windows.ahk

; ==============================================================================
; MODULE: Network Information Over A Failing Windows
; DESCRIPTION:
; Each Windows call of the Wi-Fi, internet and VPN readings and of the Wi-Fi probe
; answers, refuses or breaks in turn, over a stand-in of Windows
; (network_info_fake_windows_body.ahk). A refusal reads as unknown, never as a
; disconnect, and all that Windows allocated is given back once.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Checks scenarios: label, answer, calls when they matter. Nothing may stay held, nor be asked in a way Windows refuses.
_NFW_Expect(Report, Rows*) {
	for Row in Rows {
		if !RegExMatch(Report.Get(Row[1], ""), "^(.*) held=(\d+) faults=(.*?) trace=(.*)$", &Seen)
			throw Error("The scenario did not run: " . Row[1])
		AssertEqual(Row[2], Seen[1], Row[1])
		AssertEqual(Row[1] == "release that breaks" ? "3" : "0", Seen[2], "all is given back: " . Row[1])
		AssertEqual("", Seen[3], "no argument Windows refuses, nothing released twice: " . Row[1])
		if Row.Length > 2
			AssertEqual(Row[3], Seen[4], "the calls of " . Row[1])
	}
	return Rows.Length
}

; The first connection Windows describes whole is the one read.
_NFW_Connected(Report) {
	Two := "<signal_pct=60,ssid_hash=digest of e1e2,status=connected>"
	Asked := "WlanOpenHandle WlanEnumInterfaces RtlMoveMemory WlanQueryInterface #", Closed := " WlanFreeMemory WlanFreeMemory WlanCloseHandle"
	return _NFW_Expect(Report, ["connected", Two, Asked . "1" . Closed], ["second interface", Two, Asked . "2" . Closed],
		["first one refused", "<signal_pct=7,ssid_hash=digest of e1,status=connected>", Asked . "1 RtlMoveMemory WlanQueryInterface #2" . Closed],
		["shortest attributes", Two], ["name of 32 octets", "<74>"], ["release that breaks", Two],
		["full signal", "<signal_pct=100,ssid_hash=digest of e1e2,status=connected>"],
		["signal above full", "<signal_pct=100,ssid_hash=digest of e1e2,status=connected>"],
		["port methods", "<getSignalStrength=60 getSsidHash=digest of e1e2 isInternetReachable=1 isVpnActive=0 >"])
}

; Only a list without a connection is a disconnect.
_NFW_NotConnected(Report) {
	Rows := [["no interface", "<status=disconnected>"], ["idle interfaces", "<status=disconnected>"],
		["service refused", "<status=unknown>", "WlanOpenHandle"],
		; A failure is held like an answer: the service that does not answer is the dearest to ask.
		["typed results", "<unknown unknown unknown >"], ["signal of a name of no octet", "<>"],
		["service refused, asked twice", "<unknown unknown>", "WlanOpenHandle"],
		["no service handle", "<status=unknown>", "WlanOpenHandle"],
		["list refused", "<status=unknown>", "WlanOpenHandle WlanEnumInterfaces WlanCloseHandle"],
		["no list", "<status=unknown>", "WlanOpenHandle WlanEnumInterfaces WlanCloseHandle"]]
	for Label in ["first observation", "last one refused", "refused with an address", "accepted without an address", "cut attributes",
			"name of 33 octets", "name of no octet", "service absent", "question that breaks", "no digest", "unknown with a name",
			"list nobody can read", "connected without a name"]
		Rows.Push([Label, "<status=unknown>"])
	return _NFW_Expect(Report, Rows*)
}

; The internet and the VPN are up, down or unknown.
_NFW_InternetAndVpn(Report) {
	Rows := [["internet", "<up1>"], ["no internet", "<down0>"], ["internet unknown", "<unknown>"], ["vpn up", "<up1>"], ["vpn down", "<down0>"],
		["vpn no size", "<unknown>", "GetAdaptersAddresses"], ["vpn unsized", "<unknown>", "GetAdaptersAddresses"],
		["vpn refused", "<unknown>", "GetAdaptersAddresses GetAdaptersAddresses"], ["vpn absent", "<unknown>"]]
	for Name in ["WireGuard Tunnel", "Fortinet Adapter", "Cisco AnyConnect Client", "GlobalProtect", "Zscaler", "Tailscale", "Mullvad"]
		Rows.Push(["vpn " . Name, "<up1>"])
	return _NFW_Expect(Report, Rows*)
}

; A library that fails is named, then loaded once.
_NFW_Probe(Report) {
	Library := "LoadLibraryW vendor\ergopti_nav_owner.dll GetProcAddress 500 ErgoptiWlan_Begin GetProcAddress"
	return _NFW_Expect(Report, ["probe without its library", "OSError: 126 what=_NI_WifiProbeExport extra=The Wi-Fi probe DLL could not be loaded", "LoadLibraryW"],
		["probe without a function", "Error: The native DLL lacks ErgoptiWlan_Collect what=_NI_WifiProbeExport extra=", Library],
		["probe begins", "<began>", Library . " 500 ErgoptiWlan_Collect Begin"], ["probe under way", "<began>", "Begin"],
		["probe refused", "Error: The Wi-Fi probe thread could not start what=NI_BeginWifiRead extra=2", "Begin"],
		["probe answer", "<signal_pct=44,ssid_hash=digest of 6162,status=connected>", "Collect"],
		["probe without answer", "<status=unknown>", "Collect"])
}

_NFW_Whole() {
	Report := TestReportOfChild("fixtures\core\network\network_info_fake_windows_body.ahk")
	Seen := _NFW_Connected(Report) + _NFW_NotConnected(Report) + _NFW_InternetAndVpn(Report) + _NFW_Probe(Report)
	AssertEqual(Seen, Report.Count, "every scenario is checked")
}
Test("network readings: a refusal is unknown, never a disconnect, and all is given back once (network-failing-windows)", _NFW_Whole)
