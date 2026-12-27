; tests/fixtures/platform_child_zone_signatures.ahk

; ==============================================================================
; MODULE: Time Zone And Language Signature Fixture
; DESCRIPTION:
; Loads time_zone.ahk and locale.ahk over a recorder standing for kernel32 that
; writes the native signature of each call and what each refusal names.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\time_zone.ahk
#Include %A_LineFile%\..\..\..\platform\system\locale.ahk

global Refusing := false

DllCall(Name, A*) {
	global Refusing
	Types := ""
	loop (A.Length + 1) // 2
		Types .= (A_Index > 1 ? "," : "") . A[A_Index * 2 - 1]
	Out(StrSplit(Name, "\")[2] . "(" . Types . ")")
	A_LastError := 5
	switch StrSplit(Name, "\")[2] {
		case "GetDynamicTimeZoneInformation":
			return Refusing ? 0xFFFFFFFF : 1
		case "GetUserDefaultUILanguage":
			return 0x040C
		case "GetLocaleInfoW":
			return 0
		default:
			return Refusing ? 0 : 1
	}
}

Refuse(Call) {
	try Call.Call(), Out("accepted")
	catch OSError as Err
		Out("OSError " . Err.Number . " in " . Err.What . " " . Err.Extra)
}

Signatures() {
	NativeTimeZoneOffsetMinutesEast()
	Zone := NativeDynamicTimeZone()
	Time := Buffer(16, 0)
	NativeZoneLocalFromUtc(Zone, Time, "a")
	NativeZoneLocalFromUtc(0, Time, "b")
	NativeZoneUtcFromLocal(Zone, Time, "c")
	NativeSystemUiLanguageCode()
}

Refusals() {
	global Refusing
	Refusing := true
	Time := Buffer(16, 0)
	Refuse(() => NativeDynamicTimeZone())
	Refuse(() => NativeZoneLocalFromUtc(0, Time, "that instant"))
	Refuse(() => NativeZoneUtcFromLocal(0, Time, "that time"))
}

ChildMain(Map("signatures", Signatures, "refusals", Refusals))
