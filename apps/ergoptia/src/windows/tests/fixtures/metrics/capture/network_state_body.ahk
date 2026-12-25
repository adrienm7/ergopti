; tests/fixtures/metrics/capture/network_state_body.ahk

; ==============================================================================
; MODULE: Network State Child
; DESCRIPTION:
; What the metrics note of the network, with a service, timers and a journal that
; are recorded doubles: no network is asked.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include capture_doubles.ahk

global NI_BINARY_STATUS_UP := "up", NI_BINARY_STATUS_DOWN := "down", NI_BINARY_STATUS_UNKNOWN := "unknown"
global NI_WIFI_STATUS_CONNECTED := "connected", NI_WIFI_STATUS_DISCONNECTED := "disconnected", NI_WIFI_STATUS_UNKNOWN := "unknown"

NI_BeginWifiRead() => Called("begin")
NI_CollectWifiSnapshot() => Called("collect")
NI_GetInternetStatus() => Called("internet")
NI_GetVpnStatus() => Called("vpn")
RegistryEarlyGet(Section, Key) => Section == "keystats" && Key == "wifi_collect_delay_ms" ? 300 : 0
SetTimer(Callback, Period) => Called("timer", Callback, Period)

#Include ../../../../metrics/engine/system/network.ahk

Reset() {
	Collecting()
	KLNet.wifi_status := "unknown", KLNet.last_ssid_hash := "", KLNet.last_signal := "", KLNet.wifi_poll_active := false
	KLNet.wifi_begin_fn := NI_BeginWifiRead, KLNet.wifi_read_begun := false, KLNet.wifi_snapshot_fn := NI_CollectWifiSnapshot
	KLNet.reach_status_fn := NI_GetInternetStatus, KLNet.vpn_status_fn := NI_GetVpnStatus, KLNet.internet_up := true
	KLNet.vpn_active := false, KLNet.vpn_adapter_name := ""
	for Name in ["wifi_fn", "wifi_collect_fn", "reach_fn", "vpn_fn"]
		if KLNet.HasOwnProp(Name)
			KLNet.DeleteProp(Name)
}

Case_Untouched() {
	Same("unknown   0 NI_BeginWifiRead 0 NI_CollectWifiSnapshot NI_GetInternetStatus NI_GetVpnStatus 1 0 ", Untouched)
}

Case_Binary() {
	Reduce(Up, Status) {
		R := KL_Net_ReduceBinarySample(Up, Status)
		return R["accepted"] . " " . R["next_up"] . " " . R.Get("changed", "-")
	}
	Same("1 1 0", Reduce(true, "up"))
	Same("1 1 1", Reduce(false, "up"))
	Same("1 0 1", Reduce(true, "down"))
	Same("1 0 0", Reduce(false, "down"))
	Same("0 1 -", Reduce(true, "unknown"))
	Same("0 0 -", Reduce(false, "other"))
}





; ========================
; ========================
; ======= 1/ Wi-Fi =======
; ========================
; ========================

; The state a sample leads to: "accepted status network strength, event".
Reduce(Status, Hash, Signal, Sample) {
	R := KL_Net_ReduceWifiSample(Status, Hash, Signal, Sample), Text := ""
	for Name, Value in R.Get("event", Map())
		Text .= " " . Name . "=" . Value
	return R["accepted"] . " " . R["next_status"] . " " . R["next_hash"] . " " . R["next_signal"] . "," . Text
}

Joined(Percent, Hash := "A") => Map("status", "connected", "ssid_hash", Hash, "signal_pct", Percent)

Case_WifiSample() {
	for Percent, Name in Map(100, "excellent", 80, "excellent", 79, "good", 60, "good", 59, "fair", 40, "fair", 39, "poor", 0, "poor")
		Same("1 connected A " . Name . ", connection_state=connected prev_connection_state=unknown signal=" . Name . " ssid_hash=A",
			Reduce("unknown", "", "", Joined(Percent)))
	Same("1 connected A good,", Reduce("connected", "A", "good", Joined(70)))
	Same("1 connected B good, connection_state=connected prev_connection_state=connected prev_ssid_hash=A signal=good ssid_hash=B",
		Reduce("connected", "A", "good", Joined(70, "B")))
	Same("1 connected A good, connection_state=connected prev_connection_state=connected prev_ssid_hash=A signal=good ssid_hash=A",
		Reduce("connected", "A", "fair", Joined(70)))
	Same("1 connected A good, connection_state=connected prev_connection_state=connected signal=good ssid_hash=A",
		Reduce("connected", "", "good", Joined(70)))
	Same("1 connected A good, connection_state=connected prev_connection_state=disconnected signal=good ssid_hash=A",
		Reduce("disconnected", "A", "good", Joined(70)), "the same network again is a return")
	Same("1 disconnected  , connection_state=disconnected prev_connection_state=connected prev_ssid_hash=A signal= ssid_hash=",
		Reduce("connected", "A", "good", Map("status", "disconnected")))
	Same("1 disconnected  ,", Reduce("unknown", "A", "good", Map("status", "disconnected")))
	for Sample in [0, Map(), Map("status", "unknown"), Map("status", "other", "ssid_hash", "B", "signal_pct", 70), Joined("70"), Joined(70, ""),
		Joined(70, 5), Map("status", "connected", "signal_pct", 70), Map("status", "connected", "ssid_hash", "B")]
		Same("0 connected A good,", Reduce("connected", "A", "good", Sample), "sample " . A_Index)
}

Case_WifiTick() {
	Child.answers["collect"] := Joined(70)
	KL_Net_WifiTick()
	Same("collect, row app=app.exe connection_state=connected prev_connection_state=unknown signal=good ssid_hash=A type=network_change", Calls())
	Same("connected A good 0", KLNet.wifi_status . " " . KLNet.last_ssid_hash . " " . KLNet.last_signal . " " . KLNet.wifi_poll_active)
	KL_Net_WifiTick()
	Same("collect", Calls())
	Child.answers["collect"] := 0
	KL_Net_WifiTick()
	Same("connected A good 0", KLNet.wifi_status . " " . KLNet.last_ssid_hash . " " . KLNet.last_signal . " " . KLNet.wifi_poll_active)
	Child.answers["collect"] := (*) => (Child.answers["busy"] := KLNet.wifi_poll_active, Refuse())
	Calls()
	KL_Net_WifiTick()
	Same("1 0 error Keystats Wi-Fi poll failed; preserving the last accepted state: it broke",
		Child.answers["busy"] . " " . KLNet.wifi_poll_active . " " . Logs())
	Calls()
	KLNet.wifi_poll_active := true
	KL_Net_WifiTick()
	KLNet.wifi_poll_active := false
	Suspended(KL_Net_WifiTick)
	Keystats.initialized := false
	KL_Net_WifiTick()
	Same("", Calls())
}

Case_WifiPoll() {
	Child.answers["collect"] := 0
	Arm := (Name, Callback, Period) => Called("arm", Name, Callback, Period)
	KL_Net_WifiPoll(Arm)
	Same("begin 1", Calls() . " " . KLNet.wifi_read_begun, "a module that is stopping plans nothing")
	KLNet.wifi_collect_fn := NI_CollectWifiSnapshot
	KL_Net_WifiPoll(Arm)
	Same("collect, begin, arm wifi_collect_fn NI_CollectWifiSnapshot -300", Calls(), "what a slow service left is taken first")
	KL_Net_WifiPoll()
	Same("collect, begin, timer NI_CollectWifiSnapshot -300", Calls())
	Suspended(() => KL_Net_WifiPoll(Arm))
	Keystats.initialized := false
	KL_Net_WifiPoll(Arm)
	Same("", Calls())
	Keystats.initialized := true, KLNet.wifi_read_begun := false, Child.answers["begin"] := Refuse
	KL_Net_WifiPoll(Arm)
	Same("error KL_Net Wi-Fi reads cannot start; network changes are not recorded: it broke.", Logs())
	KL_Net_WifiPoll(Arm)
	Same("begin, begin 0", Calls() . " " . KLNet.wifi_read_begun . Logs(), "the same cause is told once")
}





; ================================
; ================================
; ======= 2/ Reach and VPN =======
; ================================
; ================================

Case_Reach() {
	See(Status) {
		Child.answers["internet"] := Status
		KL_Net_ReachTick()
		return Calls() . " " . KLNet.internet_up
	}
	Same("internet 1", See("up"))
	Same("internet, row app=app.exe type=internet_down 0", See("down"))
	Same("internet 0", See("down"))
	Same("internet 0", See("unknown"))
	Same("internet 0", See(Refuse))
	Same("warn KL_Net Internet state is unknown; preserving the last accepted state., "
		. "warn KL_Net Internet probe failed; preserving state: it broke", Logs())
	Same("internet, row app=app.exe type=internet_up 1", See("up"))
	Suspended(KL_Net_ReachTick)
	Keystats.initialized := false
	KL_Net_ReachTick()
	Same("", Calls())
}

Case_Vpn() {
	See(Status) {
		Child.answers["vpn"] := Status
		KL_Net_VpnTick()
		return Calls() . " " . KLNet.vpn_active . " " . KLNet.vpn_adapter_name
	}
	Same("vpn 0 ", See("down"))
	Same("vpn, row adapter=vpn app=app.exe type=vpn_connected 1 vpn", See("up"))
	Same("vpn 1 vpn", See("up"))
	Same("vpn 1 vpn", See("unknown"))
	Same("vpn 1 vpn", See(Refuse))
	Same("warn KL_Net VPN state is unknown; preserving the last accepted state., "
		. "warn KL_Net VPN probe failed; preserving state: it broke", Logs())
	Same("vpn, row adapter=vpn app=app.exe type=vpn_disconnected 0 ", See("down"))
	Suspended(KL_Net_VpnTick)
	Keystats.initialized := false
	KL_Net_VpnTick()
	Same("", Calls())
}





; ============================
; ============================
; ======= 3/ Lifecycle =======
; ============================
; ============================

Case_Life() {
	KL_Net_Start("own")
	Same("span KL.NetWifi, span KL.NetWifiCollect, span KL.NetReach, span KL.NetVpn, "
		. "timers network wifi_fn:0:off wifi_collect_fn:0:off reach_fn:0:off vpn_fn:0:off wifi_start_fn:-5000 reach_start_fn:-8000 "
		. "vpn_start_fn:-11000 KLNet own", Calls())
	for Name, First in Map("wifi_fn", "begin", "wifi_collect_fn", "collect", "reach_fn", "internet", "vpn_fn", "vpn") {
		Child.answers[First] := "unknown"
		KLNet.%Name% := Timer(Name)
		Timer(Name).Call()
		Same(First, StrSplit(Calls(), ",")[1])
	}
	KLNet.DeleteProp("wifi_collect_fn")
	for Row in [["wifi_start_fn", "collect, begin, timer  15000"], ["reach_start_fn", "internet, timer  30000"], ["vpn_start_fn", "vpn, timer  20000"]] {
		Timer(Row[1]).Call()
		Same(Row[2], Calls(), Row[1])
	}
	Same(1, KL_Net_Stop("own"))
	Same("stop network wifi_start_fn reach_start_fn vpn_start_fn wifi_fn wifi_collect_fn reach_fn vpn_fn KLNet own, "
		. "close KLNet vpn_active vpn_adapter_name vpn_disconnected adapter", Calls())
	Child.answers["close"] := 0
	Same(0, KL_Net_Stop())
	Child.answers["close"] := 1, Child.answers["stop network wifi_start_fn reach_start_fn vpn_start_fn wifi_fn wifi_collect_fn reach_fn vpn_fn"] := 0
	Same(0, KL_Net_Stop())
}

Case_Arm() {
	Arm(Callback) => _KL_Net_ArmOwnedRecurring("vpn_fn", Callback, 5, (Fn, Period) => Called("arm", Fn, Period, A_IsCritical ? "alone" : "open"))
	Same(false, Arm(Refuse), "a stopped module arms nothing")
	KLNet.vpn_fn := NI_GetVpnStatus
	Same(false, Arm(Refuse), "nor does the probe of an earlier start")
	Same("", Calls())
	Same(true, Arm(NI_GetVpnStatus))
	Same("arm NI_GetVpnStatus 5 alone", Calls())
	KeepsCritical(() => Arm(NI_GetVpnStatus))
}

global Untouched := KLNet.wifi_status . " " . KLNet.last_ssid_hash . " " . KLNet.last_signal . " " . KLNet.wifi_poll_active . " "
	. KLNet.wifi_begin_fn.Name . " " . KLNet.wifi_read_begun . " " . KLNet.wifi_snapshot_fn.Name . " " . KLNet.reach_status_fn.Name . " "
	. KLNet.vpn_status_fn.Name . " " . KLNet.internet_up . " " . KLNet.vpn_active . " " . KLNet.vpn_adapter_name

Child_RunCases(Reset, Case_Untouched, Case_Binary, Case_WifiSample, Case_WifiTick, Case_WifiPoll, Case_Reach, Case_Vpn, Case_Life, Case_Arm)
