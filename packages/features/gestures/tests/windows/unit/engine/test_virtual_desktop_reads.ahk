; tests/unit/gestures/engine/test_virtual_desktop_reads.ahk

; ==============================================================================
; MODULE: Virtual Desktop Reads and Reports (Windows)
; DESCRIPTION:
; What the wrapping desktop actions answer when they are asked the default way:
; the position is read where Explorer keeps it, a refused input says why, and
; the log tells a wrap, a failed read and a refused press apart.
;
; The default read is exercised on a private key that stands for Explorer's, so
; Explorer's own values are never read nor touched.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Refused inputs =======
; =================================
; =================================

; @returns {String} The message of the error Body raises, "" when it raises none.
_GVDR_Refusal(Body) {
	try Body()
	catch as Err
		return Err.Message
	return ""
}

_GVDR_InputsAreNamed() {
	Message := _GVDR_Refusal(() => DesktopNavigationTarget(0, 0, "next", true))
	AssertContains(Message, "the desktop count must be a whole number >= 1, got 0")
	Message := _GVDR_Refusal(() => DesktopNavigationTarget(5, 4, "next", true))
	AssertContains(Message, "index 5 is outside the 4 desktop(s)")
	Message := _GVDR_Refusal(() => DesktopNavigationTarget(0, 4, "up", true))
	AssertContains(Message, "unknown direction 'up'")
	Message := _GVDR_Refusal(() => DesktopNavigationTarget(0, 4, "next", 2))
	AssertContains(Message, "wrap must be a boolean, got 2")
}
Test("virtual desktops: a refused step names the input that was wrong", _GVDR_InputsAreNamed)

_GVDR_StateFailuresAreNamed() {
	Id := Format("{:032X}", 1), Other := Format("{:032X}", 2)
	Message := _GVDR_Refusal(() => VirtualDesktopStateFrom(Id . "ABC", Id))
	AssertContains(Message, "VirtualDesktopIDs holds 35 hex digits, not whole desktop ids")
	Message := _GVDR_Refusal(() => VirtualDesktopStateFrom(Id . Other, "12AB"))
	AssertContains(Message, "the current desktop id is unreadable ('12AB')")
	Message := _GVDR_Refusal(() => VirtualDesktopStateFrom(Id . Other, Format("{:032X}", 3)))
	AssertContains(Message, "the current desktop is not among the 2 listed desktops")
}
Test("virtual desktops: a failed read says what could not be read", _GVDR_StateFailuresAreNamed)

_GVDR_UnknownDirectionSendsNothing() {
	Pressed := []
	Message := _GVDR_Refusal(() => GestureDesktopNavigateWrap("up",
		() => { Index: 0, Count: 2 }, (Key, Mods) => (Pressed.Push(Key), true)))
	AssertContains(Message, "unknown direction 'up'")
	AssertEqual(0, Pressed.Length, "a refused direction must not fall back to a key press")
}
Test("virtual desktops: an unknown wrap direction is refused without a press", _GVDR_UnknownDirectionSendsNothing)





; ======================================
; ======================================
; ======= 2/ Explorer's own keys =======
; ======================================
; ======================================

; Runs Body(Private) while every read under Explorer's key goes to the key Private.
; Redirecting HKEY_CURRENT_USER itself is not enough: Windows accepted it, and the reads
; of this process still went to the real key.
_GVDR_WithPrivateHive(Body) {
	Private := "HKCU\Software\ErgoptiTests\DesktopHive_" . A_TickCount
	Redirected(Self, Key, Name, &Value) {
		AssertEqual(1, InStr(Key, _GVDR_Explorer() . "\"), "the position is read under Explorer's key, not at " . Key)
		return (Func.Prototype.Call)(Self, Private . SubStr(Key, StrLen(_GVDR_Explorer()) + 1), Name, &Value)
	}
	RegWrite("1", "REG_SZ", Private, "SandboxMarker")
	Reg_TryRead.DefineProp("Call", {Call: Redirected})
	try Body(Private)
	finally {
		Reg_TryRead.DeleteProp("Call")
		RegDeleteKey(Private)
	}
}

_GVDR_Explorer() {
	return "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer"
}

_GVDR_DefaultReadBody(Private) {
	First := Format("{:032X}", 1), Second := Format("{:032X}", 2), Third := Format("{:032X}", 3)
	State := VirtualDesktopReadState()
	AssertEqual(0, State.Index, "a session that never listed a desktop has the single one")
	AssertEqual(1, State.Count)
	RegWrite(First . Second . Third, "REG_BINARY", Private . "\VirtualDesktops", "VirtualDesktopIDs")
	AssertContains(_GVDR_Refusal(VirtualDesktopReadState), "the current desktop id is unreadable ('')",
		"a listed row with no current desktop is a failed read")
	Session := 0
	DllCall("ProcessIdToSessionId", "UInt", DllCall("GetCurrentProcessId", "UInt"), "UInt*", &Session)
	RegWrite(Second, "REG_BINARY", Private . "\SessionInfo\" . Session . "\VirtualDesktops",
		"CurrentVirtualDesktop")
	State := VirtualDesktopReadState()
	AssertEqual(1, State.Index, "Windows 10 keeps the current desktop under the session")
	AssertEqual(3, State.Count)
	RegWrite(Third, "REG_BINARY", Private . "\VirtualDesktops", "CurrentVirtualDesktop")
	AssertEqual(2, VirtualDesktopReadState().Index, "Windows 11 keeps it next to the list")
}

_GVDR_DefaultReadUsesExplorer() {
	_GVDR_WithPrivateHive(_GVDR_DefaultReadBody)
}
Test("virtual desktops: the default read is the position Explorer keeps", _GVDR_DefaultReadUsesExplorer)





; ====================================
; ====================================
; ======= 3/ What the log says =======
; ====================================
; ====================================

; Runs the wrap action and returns what it logged.
_GVDR_Log(Direction, ReadState, Accept := true) {
	return CoreCapturedLog(() => GestureDesktopNavigateWrap(Direction, ReadState, (Key, Mods) => Accept))
}

_GVDR_WrapIsReported() {
	Lines := _GVDR_Log("prev", () => { Index: 0, Count: 3 })
	AssertEqual(1, CoreCapturedLogCount(Lines, "Wrapping from desktop 1 to desktop 3 of 3."),
		"a jump of two says where it goes")
	Lines := _GVDR_Log("next", () => { Index: 2, Count: 4 })
	AssertEqual(0, CoreCapturedLogCount(Lines, "Wrapping from desktop"), "a single step is no wrap")
	Lines := _GVDR_Log("next", () => { Index: 1, Count: 2 })
	AssertEqual(0, CoreCapturedLogCount(Lines, "Wrapping from desktop"), "one press is not reported")
	Lines := _GVDR_Log("next", () => { Index: 0, Count: 1 })
	AssertEqual(1, CoreCapturedLogCount(Lines, "A single virtual desktop"), "nothing to wrap to is said")
}
Test("virtual desktops: a wrap across several desktops is logged with both ends", _GVDR_WrapIsReported)

_GVDR_FailuresAreReported() {
	Lines := _GVDR_Log("next", _GVDR_Unreadable, false)
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING]", "Cannot wrap the virtual desktops (no list)"))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR]", "The fallback desktop navigation press was refused."))
	Lines := _GVDR_Log("next", () => { Index: 2, Count: 3 }, false)
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR]", "stopped after 0 press(es)"))
}
Test("virtual desktops: a failed read and a refused press are logged", _GVDR_FailuresAreReported)

_GVDR_Unreadable() {
	throw Error("no list")
}
