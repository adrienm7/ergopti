; tests/unit/platform/system/test_platform_refusal_words.ahk

; ==============================================================================
; MODULE: Platform Refusals And Native Signatures
; DESCRIPTION:
; What a failed notice, a registry value that did not stay written and a refused
; time zone or language call say, and the types handed to Windows for the last
; two. Recorded in child processes (fixtures/platform_child_notice_labels.ahk,
; fixtures/platform_child_zone_signatures.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_PRW_Labels() {
	PlatformChildExpect("notice_labels.ahk", "labels", "warn Notifier: Start at login notification was not shown.",
		"warn Notifier: Fixture action was refused while paused.",
		"warn Notifier: Paused refusal notification was not shown.")
}
Test("platform refusals: a notice that is not shown is logged under its own name (platform-refusals)",
	_PRW_Labels)

_PRW_Identity() {
	PlatformChildExpect("notice_labels.ahk", "readback", "write REG_SZ DisplayName", "write REG_SZ IconUri",
		"Error The application identity value DisplayName of 'root\fr.example.app' reads '' after the write",
		"write REG_SZ DisplayName", "write REG_SZ IconUri",
		"Error The application identity value DisplayName of 'root\fr.example.app' reads 'lost' after the write",
		"write REG_SZ DisplayName", "write REG_SZ IconUri", "-> 1",
		"ValueError The application identity icon must be an absolute .ico path: 'logo.ico'",
		"ValueError The application identity icon must be an absolute .ico path: 'C:\fixture\logo.png'",
		"Error The application identity icon is missing: 'C:\fixture\logo.ico'")
}
Test("platform refusals: an identity that did not stay written or has no icon says so (platform-refusals)",
	_PRW_Identity)

_PRW_Signatures() {
	PlatformChildExpect("zone_signatures.ahk", "signatures", "GetTimeZoneInformation(Ptr,UInt)",
		"GetDynamicTimeZoneInformation(Ptr,UInt)", "SystemTimeToTzSpecificLocalTimeEx(Ptr,Ptr,Ptr,Int)",
		"SystemTimeToTzSpecificLocalTime(Ptr,Ptr,Ptr,Int)", "TzSpecificLocalTimeToSystemTimeEx(Ptr,Ptr,Ptr,Int)",
		"GetUserDefaultUILanguage(UShort)", "GetLocaleInfoW(UInt,UInt,Ptr,Int,Int)")
}
Test("platform refusals: the time zone and language calls pass the types of their signatures (platform-refusals)",
	_PRW_Signatures)

_PRW_Refusals() {
	PlatformChildExpect("zone_signatures.ahk", "refusals", "GetDynamicTimeZoneInformation(Ptr,UInt)",
		"OSError 5 in NativeDynamicTimeZone the active time zone is unreadable",
		"SystemTimeToTzSpecificLocalTime(Ptr,Ptr,Ptr,Int)",
		"OSError 5 in NativeZoneLocalFromUtc the UTC instant that instant has no local time",
		"TzSpecificLocalTimeToSystemTimeEx(Ptr,Ptr,Ptr,Int)",
		"OSError 5 in NativeZoneUtcFromLocal the local timestamp that time has no instant")
}
Test("platform refusals: a refused time zone conversion names its code and instant (platform-refusals)",
	_PRW_Refusals)
