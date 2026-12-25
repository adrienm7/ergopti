; tests/unit/platform/system/test_accessibility_native.ahk

; ==============================================================================
; MODULE: Accessibility Native Call Tests
; DESCRIPTION:
; What platform/system/accessibility.ahk asks of Windows and answers: each
; setting's flag and failure, the text scale bounds, the colour order, the
; screen reader flag put back, and the annotations of a named or announced
; window. The native boundary is recorded in a child process
; (fixtures/platform_child_accessibility.ahk); the live calls are exercised by
; test_accessibility.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_AXN_HighContrastIsTheFirstBit() {
	Read := "contrast 16 16 16 0"
	PlatformChildExpect("accessibility.ahk", "contrast", Read, "0", Read, "1", Read, "0", Read, "1", Read,
		"warn A11ySystem SPI_GETHIGHCONTRAST failed (error {1}); high contrast is taken as off.", "0")
}
Test("a11y native: high contrast is the first flag bit, off and logged when unreadable", _AXN_HighContrastIsTheFirstBit)

_AXN_ScreenReaderFlag() {
	Read := "reader 0 0"
	PlatformChildExpect("accessibility.ahk", "reader", Read, "0", Read, "1", Read, "1", Read,
		"warn A11ySystem SPI_GETSCREENREADER failed (error {1}); no screen reader is assumed.", "0")
}
Test("a11y native: a screen reader runs when the flag is set, none when unreadable", _AXN_ScreenReaderFlag)

_AXN_UiaUseIsAnnouncedOnceAndPutBack() {
	PlatformChildExpect("accessibility.ahk", "announcement", "reader 0 0", "set 71 1 0 2", "held", "set 71 0 0 2", "released",
		"set 71 1 0 2",
		"warn A11ySystem SPI_SETSCREENREADER failed (error {1}); some programs may not answer UI Automation.",
		"reader 0 0", "set 71 1 0 2", "again")
}
Test("a11y native: the screen reader flag is set once for the session and put back",
	_AXN_UiaUseIsAnnouncedOnceAndPutBack)

_AXN_TextScaleIsBounded() {
	Lines := []
	for Answer in [100, 100, 101, 150, 224, 225, 225, 175, 100, 100]
		Lines.Push("registry HKCU\Software\Microsoft\Accessibility TextScaleFactor 100", String(Answer))
	Lines.Push("registry HKCU\Software\Microsoft\Accessibility TextScaleFactor 100",
		"warn A11ySystem The text scale could not be read: {1}.", "100")
	PlatformChildExpect("accessibility.ahk", "scale", Lines*)
}
Test("a11y native: the text scale is read from 100 to 225 %, 100 when unusable", _AXN_TextScaleIsBounded)

_AXN_ColorsAreRedFirst() {
	PlatformChildExpect("accessibility.ahk", "colors", "color 23", "112233", "color 24", "0B0A00", "contrast 16 16 16 0",
		"registry HKCU\Software\Microsoft\Accessibility TextScaleFactor 100", "color 24", "color 23",
		"1 150 112233 112233")
}
Test("a11y native: a system colour reads RRGGBB and the state gathers the tooltip pair", _AXN_ColorsAreRedFirst)

_AXN_Name(Text) => "annotate slot 7 ComValue 640 4294967292 0 {608d3df8-8128-4aa7-a428-f55e49267291} WStr "
	. Text . " of 10"

_AXN_Live(Value) => "annotate slot 6 ComValue 640 4294967292 0 {c12bcd8e-2a8e-4950-8ae7-3625111d58eb} Ptr type 3 value "
	. Value . " size 24 of 10"

_AXN_NameAnnotatesTheClientObject() {
	Refused := "warn A11ySystem The accessible name '{1}' could not be set: {2}."
	PlatformChildExpect("accessibility.ahk", "names", _AXN_Name("Restore"), "1", _AXN_Name("12"), "1", Refused, "0", Refused, "0", Refused, "0")
}
Test("a11y native: a name annotates the control, refused for a missing window or bad GUID",
	_AXN_NameAnnotatesTheClientObject)

_AXN_AnnouncementIsAPoliteLiveRegion() {
	PlatformChildExpect("accessibility.ahk", "announce", _AXN_Name("preview"), _AXN_Live(1), "event 0x8019 640 4294967292 0", "1", "0",
		"warn A11ySystem The screen-reader live region could not be announced: {1}.", "0")
	PlatformChildExpect("accessibility.ahk", "integers", _AXN_Live(7))
}
Test("a11y native: an announcement names a polite live region and raises its change",
	_AXN_AnnouncementIsAPoliteLiveRegion)
