; tests/unit/core/ui/windows/terminal_output/test_preview_identity.ahk

; ==============================================================================
; MODULE: Terminal Preview Identity
; DESCRIPTION:
; The preview of a terminal text belongs to the capture it was asked for: a capture
; that does not name its owner, its token or its sequence owns no preview, whatever
; the native side answers, and number 1 is an identity like another.
; ==============================================================================

#Requires AutoHotkey v2.0

_TPID_Identities() {
	Guard := "The terminal output preview ownership or guard is invalid."
	for Index, Name in ["owner", "token", "sequence"] {
		World := _TCRJ_Preview()
		World.Snapshot[Name] := 1
		NumPut("UInt64", 1, World.Summary, (Index - 1) * 8)
		AssertEqual(1, _TCRJ_Decode(World)[Name], "the first " . Name . " is one")
		World.Snapshot.Delete(Name)
		AssertEqual(Guard, _TCRJ_Refusal(_TCRJ_Decode.Bind(World)), "a capture without its " . Name . " owns nothing")
	}
}
Test("terminal output: a preview needs a capture that names itself (terminal-preview-identity)", _TPID_Identities)
