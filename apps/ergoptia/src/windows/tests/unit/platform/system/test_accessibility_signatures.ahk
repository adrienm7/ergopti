; tests/unit/platform/system/test_accessibility_signatures.ahk

; ==============================================================================
; MODULE: System Accessibility Native Signatures
; DESCRIPTION:
; The types platform/system/accessibility.ahk hands to Windows, what a refused
; annotation names, and what a screen reader announcement puts back. Recorded in
; a child process (fixtures/platform_child_accessibility_signatures.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_AXS_Signatures() {
	PlatformChildExpect("accessibility_signatures.ahk", "signatures",
		"SystemParametersInfoW(UInt,UInt,Ptr,UInt,Int)", "SystemParametersInfoW(UInt,UInt,Ptr,UInt,Int)",
		"SystemParametersInfoW(UInt,UInt,Ptr,UInt,Int)", "GetSysColor(Int,UInt)", "IsWindow(Ptr,Int)", "ComObject 2",
		"CLSIDFromString(WStr,Ptr,Int)", "annotate(Ptr,UInt,UInt,Ptr,WStr) of 10 structures 16", "IsWindow(Ptr,Int)",
		"ComObject 2", "CLSIDFromString(WStr,Ptr,Int)", "annotate(Ptr,UInt,UInt,Ptr,Ptr) of 10 structures 16 24",
		"IsWindow(Ptr,Int)", "ComObject 2", "CLSIDFromString(WStr,Ptr,Int)",
		"annotate(Ptr,UInt,UInt,Ptr,WStr) of 10 structures 16", "IsWindow(Ptr,Int)", "ComObject 2",
		"CLSIDFromString(WStr,Ptr,Int)", "annotate(Ptr,UInt,UInt,Ptr,Ptr) of 10 structures 16 24",
		"NotifyWinEvent(UInt,Ptr,Int,Int)")
}
Test("accessibility: each native call hands Windows the types its signature has (accessibility-signatures)",
	_AXS_Signatures)

_AXS_Refusals() {
	PlatformChildExpect("accessibility_signatures.ahk", "refusals", "IsWindow(Ptr,Int)",
		"ValueError No window to annotate | _A11ySystem_SetHwndProp | 641", "IsWindow(Ptr,Int)", "ComObject 2",
		"CLSIDFromString(WStr,Ptr,Int)",
		"ValueError The property GUID did not parse | _A11ySystem_SetHwndProp | {608d3df8-8128-4aa7-a428-f55e49267291}")
}
Test("accessibility: a refused annotation names its window or property (accessibility-signatures)",
	_AXS_Refusals)

_AXS_Held() {
	PlatformChildExpect("accessibility_signatures.ahk", "held", "write 1", "write 0", "write 1", "IsWindow(Ptr,Int)",
		"ValueError No window to annotate | _A11ySystem_SetHwndProp | 641", "unread")
}
Test("accessibility: only a read screen reader flag is put back (accessibility-signatures)",
	_AXS_Held)

_AXS_ByValue() {
	AssertEqual(24, _A11ySystem_IntVariant(7, 8).Size)
	Variant := _A11ySystem_IntVariant(-2, 4)
	AssertEqual(16, Variant.Size, "two pointers are shorter on x86")
	AssertEqual("UInt 3 UInt 0 UInt 4294967294 UInt 0", _AXS_Joined(_A11ySystem_ByValue(Variant, 4)),
		"x86 takes the structure itself, word by word")
	Args := _A11ySystem_ByValue(Variant, 8)
	AssertEqual(2, Args.Length)
	AssertEqual("Ptr", Args[1])
	Assert(Args[2] == Variant, "x64 takes a reference to it")
}
_AXS_Joined(Values) {
	Text := ""
	for Value in Values
		Text .= (A_Index > 1 ? " " : "") . Value
	return Text
}
Test("accessibility: a structure is passed as each processor takes it (accessibility-signatures)", _AXS_ByValue)
