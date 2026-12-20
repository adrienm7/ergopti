; tests/meta/platform/system/test_reg_keyexists_value_only.ahk

; ==============================================================================
; MODULE: Reg_KeyExists Value-Only Key
; DESCRIPTION:
; Behaviour guard for the reg-keyexists-false-negative-value-only-key finding.
;
; The original Reg_KeyExists() proved existence by (a) enumerating sub-keys
; and, if none, (b) reading the (Default) value. A key that holds only named
; values (no sub-keys, no (Default) value) is a valid existing key - the
; common case for an app settings key - yet the default-value probe throws
; FILE_NOT_FOUND on it, so the function wrongly reported the key absent.
;
; The fix opens the key itself with query access, which also recognises an
; empty key. The test creates a value-only key under its own HKCU\Software
; name, as tests/unit/settings/test_registry.ahk does for an empty one, and
; deletes it afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================================
; ===========================================
; ======= 1/ Value-only key existence =======
; ===========================================
; ===========================================

_RKVO_KeyExistsEnumeratesValues() {
	; A disposable key no product owns, so no product name is typed.
	Path := "HKCU\Software\RegKeyExistsTest_ValueOnly_" . A_TickCount . "_" . Random(1000, 999999)
	AssertFalse(Reg_KeyExists(Path), "the fresh test key must not exist before it is created")
	try {
		RegWrite("kept", "REG_SZ", Path, "named_value")
		AssertTrue(Reg_KeyExists(Path),
			"a key holding only a named value — no sub-key, no (Default) value — must exist")
	} finally {
		try RegDelete(Path, "named_value")
		try RegDeleteKey(Path)
	}
	AssertFalse(Reg_KeyExists(Path), "the deleted test key must no longer exist")
}
Test("registry: Reg_KeyExists enumerates values for value-only keys (reg-keyexists-false-negative-value-only-key)", _RKVO_KeyExistsEnumeratesValues)
