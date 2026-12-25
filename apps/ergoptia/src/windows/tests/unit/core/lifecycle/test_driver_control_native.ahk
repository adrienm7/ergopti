; tests/unit/core/lifecycle/test_driver_control_native.ahk

; ==============================================================================
; MODULE: Local Driver Control Native Adapter Tests
; DESCRIPTION:
; The two system calls of the local reload command: the window message a name
; registers and the random digits of a session token.
; ==============================================================================

#Requires AutoHotkey v2.0

; What Body threw, as « Type: message », "" when it returned.
_DCN_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

_DCN_AMessageBelongsToItsName() {
	First := DriverControl_RegisterMessage("Lifecycle.Test.Control.A")
	AssertTrue(First is Integer && First >= 0xC000 && First <= 0xFFFF, "Windows' range of registered messages: " . First)
	AssertEqual(First, DriverControl_RegisterMessage("Lifecycle.Test.Control.A"), "the requester finds the same one by name")
	AssertFalse(First == DriverControl_RegisterMessage("Lifecycle.Test.Control.B"))
	for Name in ["", 5, Map()]
		AssertEqual("ValueError: The driver control message needs a name.", _DCN_Thrown(DriverControl_RegisterMessage.Bind(Name)))
}
Test("driver control: a message is found by its name (driver-control-native)", _DCN_AMessageBelongsToItsName)

_DCN_ATokenIsRandomHex() {
	for Digits in [2, 64] {
		Token := DriverControl_RandomHex(Digits)
		AssertEqual(Digits, StrLen(Token))
		AssertTrue(RegExMatch(Token, "\A[0-9a-f]+\z") > 0, Token)
	}
	AssertFalse(DriverControl_RandomHex(64) == DriverControl_RandomHex(64), "two sessions share no token")
	; Every byte is drawn: over many tokens each position takes several values.
	Seen := []
	loop 8
		Seen.Push(Map())
	loop 64 {
		Token := DriverControl_RandomHex(8)
		loop 8
			Seen[A_Index][SubStr(Token, A_Index, 1)] := true
	}
	for Values in Seen
		AssertTrue(Values.Count > 4, "digit " . A_Index . " is not random")
	for Digits in [0, -2, 3, "4", 2.0]
		AssertEqual("ValueError: The driver control token needs an even number of digits.", _DCN_Thrown(DriverControl_RandomHex.Bind(Digits)))
}
Test("driver control: a token is as many random digits as asked (driver-control-native)", _DCN_ATokenIsRandomHex)
