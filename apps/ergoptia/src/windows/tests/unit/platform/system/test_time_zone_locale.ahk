; tests/unit/platform/system/test_time_zone_locale.ahk

; ==============================================================================
; MODULE: Time Zone And UI Language Tests
; DESCRIPTION:
; What platform/system/time_zone.ahk and locale.ahk answer from kernel32: the
; offset of each daylight state, the year-rule conversions and their failures,
; and the UI language code. The native boundary is recorded in a child process
; (fixtures/platform_child_native_facts.ahk); the live calls are checked against
; independent Windows answers.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_TZL_OffsetFollowsTheSeason() {
	PlatformChildExpect("native_facts.ahk", "offsets", "tz 172", "<60>", "tz 172", "<55>", "tz 172", "<90>", "tz 172", "<>", "tz 172", "<>",
		"tz 172", "<-270>", "tz 172", "<>")
}
Test("time zone: minutes east of UTC per season, empty when Windows cannot say", _TZL_OffsetFollowsTheSeason)

_TZL_ConversionsUseTheZoneOfTheYear() {
	PlatformChildExpect("native_facts.ahk", "zones", "zone 432", "432", "SystemTimeToTzSpecificLocalTimeEx zone 2020 16", "1999",
		"SystemTimeToTzSpecificLocalTime 0 2020 16", "1999", "toutc zone 2020 16", "2001",
		"zone 432", "OSError 3 the active time zone is unreadable",
		"SystemTimeToTzSpecificLocalTime 0 2020 16", "OSError 13 the UTC instant that instant has no local time",
		"toutc zone 2020 16", "OSError 13 the local timestamp that time has no instant",
		"zone 432", "432")
}
Test("time zone: conversions use the given zone or the active one and raise on failure",
	_TZL_ConversionsUseTheZoneOfTheYear)

; The offset of this host, against the difference of the two clocks.
_TZL_LiveOffsetMatchesTheClocks() {
	Offset := NativeTimeZoneOffsetMinutesEast()
	AssertEqual(Round(DateDiff(A_Now, A_NowUTC, "Seconds") / 60), Offset)
}
Test("time zone: the live offset is the difference between local time and UTC", _TZL_LiveOffsetMatchesTheClocks)

_TZL_LanguageNeedsAResolvedCode() {
	Read := "locale 1036 89 32 16"
	PlatformChildExpect("native_facts.ahk", "language", Read, "<fr>", Read, "<fr>", Read, "<>", Read, "<>", "<>",
		"locale broken 89 32 16", "<>")
}
Test("ui language: the ISO code of the UI language, empty when Windows resolves none", _TZL_LanguageNeedsAResolvedCode)

_TZL_LanguagesOfTheKeyboards() {
	Read := "locale 1036 89 32 16"
	PlatformChildExpect("native_facts.ahk", "languages", Read, "keyboards 0", "keyboards 0", "<1>",
		Read, "keyboards 0", "keyboards 2", "locale 1031 89 32 16", "locale 1033 89 32 16", "<3>",
		Read, "keyboards 0", "warn SystemLanguages", "<1>")
}
Test("system languages: the one of Windows, then those of its keyboards, the first alone when they are not listed",
	_TZL_LanguagesOfTheKeyboards)

_TZL_LiveLanguageMatchesTheLocaleName() {
	Language := DllCall("Kernel32\GetUserDefaultUILanguage", "UShort")
	Name := Buffer(170, 0)
	AssertTrue(DllCall("Kernel32\LCIDToLocaleName", "UInt", Language, "Ptr", Name, "Int", 85, "UInt", 0, "Int") > 0)
	AssertEqual(StrSplit(StrGet(Name, "UTF-16"), "-")[1], NativeSystemUiLanguageCode())
}
Test("ui language: the live code is the language of the UI locale", _TZL_LiveLanguageMatchesTheLocaleName)
