; tests/unit/core/text/edges/test_inline_table_keys.ahk

; ==============================================================================
; MODULE: Keys Of Inline Tables And Their Lenient Default
; DESCRIPTION:
; TOML_ParseKeyPath and TOML_DecodeKey are strict only when their caller asks:
; the generic readers of older files keep a key the document grammar refuses.
; An inline table member without a key is refused with its own reason, before
; its key is parsed.
; ==============================================================================

#Requires AutoHotkey v2.0

_TITK_Refusal(Fn) {
	try {
		Fn()
		return "accepted"
	} catch ValueError as Err
		return Err.Message
}

_TITK_LenientByDefault() {
	Tabbed := '"a' . Chr(9) . 'b"'
	AssertEqual("a" . Chr(9) . "b", TOML_ParseKeyPath(Tabbed)[1], "a quoted key holding a tab, by default")
	AssertEqual("A TOML key contains a control character", _TITK_Refusal(() => TOML_ParseKeyPath(Tabbed, true)),
		"the same key when the document grammar is asked")
	AssertEqual("a b", TOML_DecodeKey("a b"), "a key token outside the bare grammar, by default")
	AssertEqual("Invalid TOML inline table key", _TITK_Refusal(() => TOML_DecodeKey("a b", true)),
		"the same token when the bare grammar is asked")
}
Test("toml keys: the key readers are lenient unless asked to be strict (inline-table-keys)", _TITK_LenientByDefault)

_TITK_MemberWithoutKey() {
	Coerce := (Raw) => Raw
	Reason := "TOML inline table members require a key and value"
	AssertEqual(Reason, _TITK_Refusal(() => TOML_ParseInlineTable('{ = "x" }', Coerce)), "a member without a key")
	Table := TOML_ParseInlineTable('{ "a b" = "x", c.d = 1 }', Coerce)
	AssertEqual('"x"', Table["a b"], "a quoted key keeps its member")
	AssertEqual("1", Table["c"]["d"], "a dotted key builds its parent")
}
Test("toml inline table: a member without a key is refused with its reason (inline-table-keys)",
	_TITK_MemberWithoutKey)
