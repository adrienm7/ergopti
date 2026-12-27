; tests/unit/hotstrings/engine/personal/saving/test_quoted_lookalikes.ahk

; ==============================================================================
; MODULE: Values That Only Look Quoted
; DESCRIPTION:
; A value of the personal information file is a text when its quotes hold all of
; it. One with quotes in the middle is refused, and a long one is read whole.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================================
; ============================================
; ======= 1/ Quotes in the wrong place =======
; ============================================
; ============================================

_PQL_Refused() {
	for Value in ['x"""a"""', "x'''a'''", '"#"x', "(''a", "('')", "'('x", "''(", "''(a", '"a"x', "'a'x"] {
		AssertExact("! A declared personal-information field must be a TOML String", _PIF_Read("[info]`ncity = " . Value), Value)
		AssertExact("! A personal-information alias must be a TOML String", _PIF_Read("[letters]`nc = " . Value), "as a letter: " . Value)
	}
	for Value, Text in Map('"#"', "#", "'('", "(", "'''(''a'''", "(''a", '"" # none', "")
		AssertExact("city=" . Text . " first_name= / ", _PIF_Read("[info]`ncity = " . Value), Value)
}
Test("personal information: quotes that do not hold the whole value make no text (personal-quoted-lookalikes)", _PQL_Refused)





; =============================
; =============================
; ======= 2/ Long texts =======
; =============================
; =============================

; A long text between three quotes is read like a short one, and the file stays writable.
_PQL_Long() {
	Quote := Chr(34)
	for Mark in ["'''", Quote . Quote . Quote] {
		Text := StrReplace(Format("{:20000}", ""), " ", "a")
		Body(Path, Logged) {
			ReadPersonalInfoToml(Path)
			AssertTrue(PersonalInformation["city"] == Text, "read whole, " . StrLen(PersonalInformation["city"]) . " characters")
			AssertExact("", _PRS_Take(Logged), "nothing to complain about")
			AssertTrue(PersonalInfoCommitValues(Path, Map("first_name", "Zoé")) == true, "the file may still be saved")
		}
		_PIF_With("[info]`ncity = " . Mark . Text . Mark, Body)
	}
}
Test("personal information: a long text between three quotes is read whole (personal-quoted-lookalikes)", _PQL_Long)
