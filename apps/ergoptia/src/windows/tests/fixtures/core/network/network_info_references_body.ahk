; tests/fixtures/core/network/network_info_references_body.ahk

; ==============================================================================
; MODULE: Network Information Over Strict References
; DESCRIPTION:
; Two Wi-Fi readings over a stand-in of the WLAN service that, like the built-in
; DllCall, refuses a reference to a variable that holds no value. One interface is
; connected. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off

; Stands for the built-in function in the whole script, the adapters included.
DllCall(Target, Parts*) {
	static List := Buffer(540, 0), Attributes := Buffer(600, 0)
	Name := RegExReplace(Target, "^.*\\")
	; The mutation coverage reports from here as well.
	if Name == "GetCurrentProcessId"
		return ProcessExist()
	loop Parts.Length // 2
		if SubStr(Parts[2 * A_Index - 1], -1) == "*" && !IsSetRef(Parts[2 * A_Index])
			throw UnsetError("This local variable has not been assigned a value.")
	switch Name {
		case "WlanOpenHandle": %Parts[8]% := 77
		case "WlanEnumInterfaces":
			; One interface, connected.
			NumPut("UInt", 1, List), NumPut("UInt", 1, List, 536), %Parts[6]% := List.Ptr
		case "WlanQueryInterface":
			; A name of two octets and its signal.
			NumPut("UInt", 2, Attributes, 520), NumPut("UInt", 60, Attributes, 576)
			%Parts[10]% := Attributes.Size, %Parts[12]% := Attributes.Ptr, %Parts[14]% := 0
	}
	return 0
}
CryptoSha256(Text) => "digest of " . Text

#Include ..\..\..\..\core\logger\engine\tick_count.ahk
#Include ..\..\..\..\core\network\adapters\info.ahk

for Label in ["connected", "read again"] {
	global NI_WLAN_CACHE_AT := 0
	Reading := NI_GetWifiSnapshot()
	FileAppend(Label . ": " . Reading["status"] . " " . Reading.Get("signal_pct", "none") . "`n", A_Args[1], "UTF-8-RAW")
}
ExitApp(0)
