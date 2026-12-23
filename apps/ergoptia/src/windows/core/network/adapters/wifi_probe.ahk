; core/network/adapters/wifi_probe.ahk

; ==============================================================================
; MODULE: Wi-Fi Probe Adapter (AutoHotkey)
; DESCRIPTION:
; Reads the connected Wi-Fi network without waiting for the WLAN service: a thread
; of the driver's native DLL (platform/native/workers/wlan_probe/wlan_probe.c) makes the
; calls, and the script collects what it found.
;
; FEATURES & RATIONALE:
; 1. The thread that answers the keyboard hook never waits. The same read made here
;    held it 0.33 to 1.42 s on hosted Windows, and past 300 ms Windows lets the
;    native key through.
; 2. The observation is the one NI_GetWifiSnapshot gives, with the same digest of the
;    same octets, so a network keeps its identity in the stored metrics.
; 3. No answer is no disconnect: a read under way, a failed one and one from before a
;    pause are all "unknown", which leaves the accepted state alone.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\registry_limits.ahk

; ErgoptiWlan_* results and statuses (platform/native/workers/wlan_probe/wlan_probe.h).
global NI_WIFI_PROBE_OK := 1
global NI_WIFI_PROBE_PENDING := 0
global NI_WIFI_PROBE_DISCONNECTED := 1
global NI_WIFI_PROBE_CONNECTED := 2
global NI_WIFI_PROBE_SSID_OFFSET := 16
; An observation nobody collected for this long is about another moment.
global NI_WIFI_PROBE_MAX_AGE_MS := RegistryEarlyGet("keystats", "wifi_answer_max_age_ms")

; The address of an export, resolved once. The DLL stays loaded while a read runs.
; @param Name {String} "Begin" or "Collect".
; @returns {Integer}
; @throws {OSError|Error} When the DLL or the export is missing.
_NI_WifiProbeExport(Name) {
	global _VendorDir
	static Exports := 0
	if !Exports {
		Module := DllCall("Kernel32\LoadLibraryW", "Str", _VendorDir . "\ergopti_nav_owner.dll", "Ptr")
		if !Module
			throw OSError(A_LastError, -1, "The Wi-Fi probe DLL could not be loaded")
		Found := Map()
		for Export in ["Begin", "Collect"] {
			Address := DllCall("Kernel32\GetProcAddress", "Ptr", Module, "AStr", "ErgoptiWlan_" . Export, "Ptr")
			if !Address
				throw Error("The native DLL lacks ErgoptiWlan_" . Export)
			Found[Export] := Address
		}
		Exports := Found
	}
	return Exports[Name]
}

; Starts a read, unless one is under way, and returns without waiting.
; @throws {OSError|Error} When the read cannot start.
NI_BeginWifiRead() {
	Result := DllCall(_NI_WifiProbeExport("Begin"), "Int")
	if Result != NI_WIFI_PROBE_OK && Result != NI_WIFI_PROBE_PENDING
		throw Error("The Wi-Fi probe thread could not start", -1, Result)
}

; Room for one ErgoptiWlan_Sample: the octets, then how long the read took.
_NI_NewWifiProbeSample() => Buffer(NI_WIFI_PROBE_SSID_OFFSET + NI_WLAN_MAX_SSID_LEN + 4, 0)

; What the last read found, once.
; @returns {Map} As NI_GetWifiSnapshot gives it; "unknown" when nothing new is known.
NI_CollectWifiSnapshot() {
	Sample := _NI_NewWifiProbeSample()
	if DllCall(_NI_WifiProbeExport("Collect"), "Ptr", Sample, "Int") != NI_WIFI_PROBE_OK
		return Map("status", NI_WIFI_STATUS_UNKNOWN)
	return _NI_WifiSnapshotOf(Sample)
}

; Reads one ErgoptiWlan_Sample.
; @param Sample {Buffer}
; @returns {Map}
_NI_WifiSnapshotOf(Sample) {
	Status := NumGet(Sample, 0, "UInt"), Signal := NumGet(Sample, 4, "UInt")
	Age := NumGet(Sample, 8, "UInt"), Length := NumGet(Sample, 12, "UInt")
	if Age > NI_WIFI_PROBE_MAX_AGE_MS
		return Map("status", NI_WIFI_STATUS_UNKNOWN)
	if Status == NI_WIFI_PROBE_DISCONNECTED
		return Map("status", NI_WIFI_STATUS_DISCONNECTED)
	if Status != NI_WIFI_PROBE_CONNECTED || Length < 1 || Length > NI_WLAN_MAX_SSID_LEN
		return Map("status", NI_WIFI_STATUS_UNKNOWN)
	return Map("status", NI_WIFI_STATUS_CONNECTED,
		"ssid_hash", CryptoSha256(_NI_SsidOctetsToHashInput(Sample.Ptr + NI_WIFI_PROBE_SSID_OFFSET, Length)),
		"signal_pct", Signal)
}
