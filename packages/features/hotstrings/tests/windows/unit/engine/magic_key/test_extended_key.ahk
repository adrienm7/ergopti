; tests/unit/hotstrings/engine/magic_key/test_extended_key.ahk

; ==============================================================================
; MODULE: Magic Key On An Extended Key
; DESCRIPTION:
; The keys that tell the layout's family are asked by their whole scan code: a key
; of the extended block (SC1xx) is not taken for the one that shares its last digits.
; ==============================================================================

#Requires AutoHotkey v2.0

_MEK_WholeScanCode() {
	Shipped := _MagicKeyPhysicalKeys(), Extended := Map(), Asked := []
	for Code, Record in Shipped {
		Copy := Record.Clone()
		if Copy.Get("ahk", 0) is String
			Copy["ahk"] := "SC1" . SubStr(Copy["ahk"], -2)
		Extended[Code] := Copy
	}
	_HUI_With([[_MagicKeyPhysicalKeys, () => Extended]],
		() => MagicKeyLayoutDefaultFor(false, 1, (Scan, Hkl) => (Asked.Push(Scan), "")))
	AssertTrue(Asked.Length > 0, "the family is read from the keys")
	for Scan in Asked
		AssertEqual(0x100, Scan & 0xF00, "an extended key: " . Format("{:X}", Scan))
}
Test("magic key: the layout's keys are asked by their whole scan code (extended-key)", _MEK_WholeScanCode)
