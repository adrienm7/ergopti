; metrics/engine/system/network.ahk
; Requires: NetworkInfo, Crypto

; ==============================================================================
; MODULE: Keystats Network State
; DESCRIPTION:
; Tracks network connectivity transitions and emits events that help
; correlate typing patterns with connection context (offline work, VPN
; sessions, location changes via SSID hash).
;
; FEATURES & RATIONALE:
; 1. Network change — polls the active Wi-Fi SSID and connection type
;    every NETWORK_TICK_MS. On change emits a network_change event with
;    a SHA-256 hash of the SSID (never the raw name — privacy) and the
;    signal-strength bracket (excellent/good/fair/poor) derived from the
;    signal-quality percentage reported by the native WLAN API.
; 2. Internet reachability — polls internet connectivity via a lightweight
;    DNS lookup (resolve a known stable hostname) every REACH_TICK_MS.
;    Emits internet_up / internet_down events on transition. This surfaces
;    offline writing sessions.
; 3. VPN detection — checks for known VPN adapter names in the network
;    interface list every VPN_TICK_MS. Emits vpn_connected / vpn_disconnected.
;    VPN-on correlates with « work from external location » or « secure
;    channel required » contexts.
;
; PRIVACY:
; - SSID is SHA-256 hashed before storage; the raw string never touches
;   today.log or data.sql.
; - No packet content, no DNS response content, no IP addresses are logged.
; - The DNS reachability check resolves "dns.msftncsi.com" (Windows NCSI
;   host — always resolves when internet is available) without sending any
;   user data.
; ==============================================================================

#Requires Autohotkey v2.0+





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

class KLNetConst {
		static NETWORK_TICK_MS  := 15000   ; Wi-Fi / SSID poll interval
		static REACH_TICK_MS    := 30000   ; Internet reachability check
		static VPN_TICK_MS      := 20000   ; VPN adapter poll interval

		; WLAN signal-quality percentage thresholds. Below FAIR is "poor".
		static SIGNAL_EXCELLENT_MIN := 80
		static SIGNAL_GOOD_MIN      := 60
		static SIGNAL_FAIR_MIN      := 40

		; Windows NCSI hostname — always resolves when internet is up
		static NCSI_HOST := "dns.msftncsi.com"
}





; ===============================
; ===============================
; ======= 2/ Module state =======
; ===============================
; ===============================

class KLNet {
		static wifi_status      := NI_WIFI_STATUS_UNKNOWN
		static last_ssid_hash   := ""
		static last_signal      := ""
		static wifi_poll_active := false
		static wifi_begin_fn    := NI_BeginWifiRead
		static wifi_read_begun  := false
		static wifi_snapshot_fn := NI_CollectWifiSnapshot
		static reach_status_fn  := NI_GetInternetStatus
		static vpn_status_fn    := NI_GetVpnStatus
		static internet_up      := true   ; assume up until first check
		static vpn_active       := false
		static vpn_adapter_name := ""

		static wifi_fn          := unset
		static wifi_collect_fn  := unset
		static reach_fn         := unset
		static vpn_fn           := unset
}


; Reduce one typed binary observation without changing the accepted state on
; unknown. The live internet and VPN polls share this rule so neither can emit
; a false down/up pair around a transient Win32 failure.
KL_Net_ReduceBinarySample(previous_up, status) {
		result := Map("accepted", false, "next_up", previous_up)
		if (status = NI_BINARY_STATUS_UNKNOWN)
				return result
		if (status != NI_BINARY_STATUS_UP and status != NI_BINARY_STATUS_DOWN)
				return result
		result["accepted"] := true
		result["next_up"]  := status = NI_BINARY_STATUS_UP
		result["changed"]  := result["next_up"] != previous_up
		return result
}





; ====================================
; ====================================
; ======= 3/ Wi-Fi / SSID poll =======
; ====================================
; ====================================

; Pure transition reducer used by the live poll and unit tests. An unknown
; observation is rejected and preserves the previous accepted state. A proven
; disconnect clears it and emits a transition only when the prior state was
; connected; a later observation of the same SSID is therefore a reconnect.
KL_Net_ReduceWifiSample(previous_status, previous_hash, previous_signal, sample) {
		result := Map(
				"accepted",    false,
				"next_status", previous_status,
				"next_hash",   previous_hash,
				"next_signal", previous_signal
		)
		if !(sample is Map)
				return result

		status := sample.Get("status", NI_WIFI_STATUS_UNKNOWN)
		if (status = NI_WIFI_STATUS_UNKNOWN)
				return result

		if (status = NI_WIFI_STATUS_DISCONNECTED) {
				result["accepted"]    := true
				result["next_status"] := NI_WIFI_STATUS_DISCONNECTED
				result["next_hash"]   := ""
				result["next_signal"] := ""
				if (previous_status = NI_WIFI_STATUS_CONNECTED) {
						result["event"] := Map(
								"connection_state", NI_WIFI_STATUS_DISCONNECTED,
								"prev_connection_state", previous_status,
								"ssid_hash",        "",
								"signal",           "",
								"prev_ssid_hash",   previous_hash
						)
				}
				return result
		}

		if (status != NI_WIFI_STATUS_CONNECTED)
				return result

		ssid_hash  := sample.Get("ssid_hash", "")
		signal_pct := sample.Get("signal_pct", "")
		if !(ssid_hash is String) or ssid_hash = "" or !(signal_pct is Number)
				return result

		signal := "poor"
		if (signal_pct >= KLNetConst.SIGNAL_EXCELLENT_MIN)
				signal := "excellent"
		else if (signal_pct >= KLNetConst.SIGNAL_GOOD_MIN)
				signal := "good"
		else if (signal_pct >= KLNetConst.SIGNAL_FAIR_MIN)
				signal := "fair"

		result["accepted"]    := true
		result["next_status"] := NI_WIFI_STATUS_CONNECTED
		result["next_hash"]   := ssid_hash
		result["next_signal"] := signal
		if (previous_status != NI_WIFI_STATUS_CONNECTED
				or ssid_hash != previous_hash or signal != previous_signal) {
				result["event"] := Map(
						"connection_state", NI_WIFI_STATUS_CONNECTED,
						"prev_connection_state", previous_status,
						"ssid_hash",        ssid_hash,
						"signal",           signal
				)
				if (previous_status = NI_WIFI_STATUS_CONNECTED and previous_hash != "")
						result["event"]["prev_ssid_hash"] := previous_hash
		}
		return result
}


; One turn of the Wi-Fi poll. The WLAN service answers on another thread: this turn
; takes what a slow service left behind, starts the next read, and collects it soon.
KL_Net_WifiPoll(ArmFn := _KL_Net_ArmOwnedRecurring) {
		static Reported := false
		if !Keystats.initialized || A_IsSuspended
				return
		if KLNet.wifi_read_begun
				KL_Net_WifiTick()
		begin_fn := KLNet.wifi_begin_fn
		try begin_fn.Call()
		catch as Err {
				; The same cause comes back at each turn; its first line is enough.
				if !Reported
						try LoggerError("KL_Net", "Wi-Fi reads cannot start; network changes are not recorded: {1}.", Err.Message)
				Reported := true
				return
		}
		KLNet.wifi_read_begun := true
		if KLNet.HasOwnProp("wifi_collect_fn")
				ArmFn.Call("wifi_collect_fn", KLNet.wifi_collect_fn, -RegistryEarlyGet("keystats", "wifi_collect_delay_ms"))
}

; Applies the last observation, if there is a new one.
KL_Net_WifiTick() {
		if !Keystats.initialized
				return
		if A_IsSuspended
				return
		if KLNet.wifi_poll_active
				return
		KLNet.wifi_poll_active := true

		; Wrap the entire poll in try so a transient WLAN API failure (unavailable
		; adapter, mid-suspend state) never surfaces as an uncaught error that would
		; cascade into PrefixWatcher and other per-keystroke callbacks.
		try {
				; One typed snapshot keeps disconnects distinct from transient adapter
				; failures and guarantees the hash/signal pair came from one query.
				; Copy the property-stored Func before calling so AHK does not inject
				; KLNet as an implicit first argument.
				snapshot_fn := KLNet.wifi_snapshot_fn
				sample := snapshot_fn.Call()
				transition := KL_Net_ReduceWifiSample(
						KLNet.wifi_status,
						KLNet.last_ssid_hash,
						KLNet.last_signal,
						sample
				)
				if !transition["accepted"]
						return

				if transition.Has("event") {
						entry := transition["event"]
						entry["type"] := "network_change"
						entry["app"]  := Keystats.session_app
						KL_AppendLog(entry)
				}
				KLNet.wifi_status    := transition["next_status"]
				KLNet.last_ssid_hash := transition["next_hash"]
				KLNet.last_signal    := transition["next_signal"]
		} catch as err {
				try LoggerError("Keystats",
						"Wi-Fi poll failed; preserving the last accepted state: {1}", err.Message)
		} finally {
				KLNet.wifi_poll_active := false
		}
}





; =============================================
; =============================================
; ======= 4/ Internet reachability poll =======
; =============================================
; =============================================

KL_Net_ReachTick() {
		if !Keystats.initialized
				return
		if A_IsSuspended
				return

		; Use the typed adapter snapshot. Unknown is observable in diagnostics but
		; never committed as a real connectivity state.
		status_fn := KLNet.reach_status_fn
		try status := status_fn.Call()
		catch as Err {
				try LoggerWarn("KL_Net", "Internet probe failed; preserving state: {1}", Err.Message)
				return
		}
		transition := KL_Net_ReduceBinarySample(KLNet.internet_up, status)
		if !transition["accepted"] {
				try LoggerWarn("KL_Net", "Internet state is unknown; preserving the last accepted state.")
				return
		}
		up := transition["next_up"]

		if transition["changed"] and up {
				KLNet.internet_up := true
				KL_AppendLog(Map("type", "internet_up", "app", Keystats.session_app))
		} else if transition["changed"] {
				KLNet.internet_up := false
				KL_AppendLog(Map("type", "internet_down", "app", Keystats.session_app))
		}
}





; ========================================
; ========================================
; ======= 5/ VPN adapter detection =======
; ========================================
; ========================================

KL_Net_VpnTick() {
		if !Keystats.initialized
				return
		if A_IsSuspended
				return
		; Delegate to the typed NetworkInfo snapshot.
		; The adapter name is not exposed by the port contract; we use a stable
		; sentinel so the log field is always present and non-empty.
		status_fn := KLNet.vpn_status_fn
		try status := status_fn.Call()
		catch as Err {
				try LoggerWarn("KL_Net", "VPN probe failed; preserving state: {1}", Err.Message)
				return
		}
		transition := KL_Net_ReduceBinarySample(KLNet.vpn_active, status)
		if !transition["accepted"] {
				try LoggerWarn("KL_Net", "VPN state is unknown; preserving the last accepted state.")
				return
		}
		now_active := transition["next_up"]
		found_name := now_active ? "vpn" : ""
		if transition["changed"] and now_active {
				KLNet.vpn_active       := true
				KLNet.vpn_adapter_name := found_name
				KL_AppendLog(Map(
						"type",    "vpn_connected",
						"app",     Keystats.session_app,
						"adapter", found_name
				))
		} else if transition["changed"] {
				KLNet.vpn_active := false
				KL_AppendLog(Map(
						"type",    "vpn_disconnected",
						"app",     Keystats.session_app,
						"adapter", KLNet.vpn_adapter_name
				))
				KLNet.vpn_adapter_name := ""
		}
}








; ============================
; ============================
; ======= 7/ Lifecycle =======
; ============================
; ============================

KL_Net_Start(TimerFn := SetTimer) {
		; The recurring probes are native calls on the thread that answers the
		; keyboard hook: stall spans name them when one holds it. The Wi-Fi read, a
		; round trip to the WLAN service, is the one that did: it has its own thread.
		; Stagger initial fires to avoid a simultaneous WMI + netsh + WinHTTP burst.
		; Starters are named global functions (not arrow lambdas) because AHK v2
		; parses (f(), g()) as calling f with g() as an argument, not as a comma
		; sequence — causing KL_Net_VpnTick to receive an unexpected parameter.
		; Stored as BoundFuncs in KLNet so KL_Net_Stop() can cancel them by reference.
		; Publish recurring identities in the same transaction as their starters.
		; The recurring callbacks remain unarmed until their staggered starter fires.
		return KL_TimerGroupStart(KLNet, [
				Map("property", "wifi_fn", "callback", HotPath_TimerSpan("KL.NetWifi", KL_Net_WifiPoll.Bind()),
						"period", 0, "arm", false),
				Map("property", "wifi_collect_fn", "callback", HotPath_TimerSpan("KL.NetWifiCollect", KL_Net_WifiTick.Bind()),
						"period", 0, "arm", false),
				Map("property", "reach_fn", "callback", HotPath_TimerSpan("KL.NetReach", KL_Net_ReachTick.Bind()),
						"period", 0, "arm", false),
				Map("property", "vpn_fn", "callback", HotPath_TimerSpan("KL.NetVpn", KL_Net_VpnTick.Bind()),
						"period", 0, "arm", false),
				Map("property", "wifi_start_fn", "callback", KL_Net_WifiStarter.Bind(),
						"period", -5000),
				Map("property", "reach_start_fn", "callback", KL_Net_ReachStarter.Bind(),
						"period", -8000),
				Map("property", "vpn_start_fn", "callback", KL_Net_VpnStarter.Bind(),
						"period", -11000)
		], TimerFn, "network")
}

; One-shot starter functions for KL_Net_Start() — fire the tick once then arm
; the repeating timer. Named functions avoid the AHK v2 comma-expression parsing
; ambiguity that would make (f(), g()) pass g() as an argument to f.
; The BoundFunc is copied to a local variable before calling: calling
; KLNet.xxx_fn() directly treats it as a class method and passes KLNet as an
; implicit first argument, which makes the zero-param tick functions throw
; "too many parameters".
KL_Net_WifiStarter() {
		fn := KLNet.wifi_fn
		fn()
		_KL_Net_ArmOwnedRecurring("wifi_fn", fn, KLNetConst.NETWORK_TICK_MS)
}
KL_Net_ReachStarter() {
		fn := KLNet.reach_fn
		fn()
		_KL_Net_ArmOwnedRecurring("reach_fn", fn, KLNetConst.REACH_TICK_MS)
}
KL_Net_VpnStarter() {
		fn := KLNet.vpn_fn
		fn()
		_KL_Net_ArmOwnedRecurring("vpn_fn", fn, KLNetConst.VPN_TICK_MS)
}


; Native probes may pump a shutdown or restart before their starter resumes.
; Publish the recurring timer only while the exact pre-probe identity still
; owns this slot; checking and arming share one short native transaction.
_KL_Net_ArmOwnedRecurring(PropertyName, Callback, Period, TimerFn := SetTimer) {
		PreviousCritical := Critical("On")
		try {
				if !KLNet.HasOwnProp(PropertyName)
						|| ObjPtr(KLNet.%PropertyName%) != ObjPtr(Callback)
						return false
				TimerFn.Call(Callback, Period)
				return true
		} finally {
				Critical(PreviousCritical)
		}
}

KL_Net_Stop(TimerFn := SetTimer) {
		TimersStopped := KL_TimerGroupStop(KLNet,
				["wifi_start_fn", "reach_start_fn", "vpn_start_fn",
						"wifi_fn", "wifi_collect_fn", "reach_fn", "vpn_fn"], TimerFn, "network")
		IntervalClosed := _KL_StopObservedInterval(KLNet, "vpn_active",
				"vpn_adapter_name", "vpn_disconnected", "adapter")
		return TimersStopped && IntervalClosed
}
