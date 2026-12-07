; tests/unit/hotstrings/engine/template/test_chord_keys.ahk

; ==============================================================================
; MODULE: Hotstring Template Keystrokes (Windows)
; DESCRIPTION:
; A rendered chord becomes one Send string of the template executor's
; SendInput transaction (hotstrings/engine/template/keystrokes.ahk): `mod` is
; Ctrl on Windows, `cmd` and `super` the Windows key, named keys come from the
; shared send-input vocabulary, a letter is sent as its character so the live
; layout presses the key that types it. Every key of the registry must resolve:
; the loader admits them all, so a missing one would fail at expansion time.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Chords to keys =======
; =================================
; =================================

_TCK_Chords() {
	AssertEqual("^{a}", HsTplChordKeys("ctrl+a"), "a letter is its character")
	AssertEqual("^+{Left}", HsTplChordKeys("ctrl+shift+left"), "a named key from the vocabulary")
	AssertEqual("#{e}", HsTplChordKeys("super+e"), "super is the Windows key")
	AssertEqual("#{e}", HsTplChordKeys("cmd+e"), "and so is cmd")
	AssertEqual("!{F4}", HsTplChordKeys("alt+f4"), "a function key")
	AssertEqual("^{F21}", HsTplChordKeys("ctrl+f21"), "F21 to F24 exist on Windows")
	AssertEqual("^{-}", HsTplChordKeys("ctrl+minus"), "a punctuation name is its character")
	AssertEqual("{PgDn}", HsTplChordKeys("page_down"), "a key alone")
	AssertThrows(() => HsTplChordKeys("ctrl+nokey"), "an unknown key is a broken invariant")
	AssertThrows(() => HsTplChordKeys("hyper+a"), "an unknown modifier too")
}
Test("hotstring template keys: a rendered chord is one Send string (template-keys)", _TCK_Chords)

_TCK_EveryRegistryKey() {
	Keys := HsTplSharedRegistry().Data["keys"]
	Assert(Keys.Length > 0, "the registry lists its keys")
	Resolved := 0
	for Key in Keys {
		AssertTrue(HsTplChordKeys("ctrl+" . Key) != "", "the key " . Key . " resolves")
		Resolved += 1
	}
	AssertEqual(Keys.Length, Resolved, "every registry key was checked")
}
Test("hotstring template keys: every key of the registry resolves on Windows (template-keys)", _TCK_EveryRegistryKey)

_TCK_RenderedModChord() {
	Compiled := HsTplAdmitEntry("{key:mod+v}{key:cmd+d}", 1, false)
	Env := {Os: "windows", Now: Map(), Timestamp: 0, Provider: HsTplValuesProvider(Map())}
	Result := HsTplRender(HsTplSharedRegistry(), Compiled, Env)
	AssertTrue(Result["ok"], "the chords render")
	AssertEqual("^{v}", HsTplChordKeys(Result["ops"][1]["key"]), "mod is Ctrl on Windows")
	AssertEqual("#{d}", HsTplChordKeys(Result["ops"][2]["key"]), "cmd is the Windows key")
}
Test("hotstring template keys: mod is Ctrl and cmd the Windows key (template-keys)", _TCK_RenderedModChord)

_TCK_TextAndCaret() {
	AssertEqual("a{+}b{{}c{}}{!}{#}`n", HsTplLiteralKeys("a+b{c}!#`r`n"),
		"text is typed as written: metacharacters escaped, one Enter per line break")
	AssertEqual("{Left 2}", HsTplCaretKeys("é" . Chr(0x1F600)), "one Left per user-perceived character")
	AssertEqual("", HsTplCaretKeys(""), "no move for an empty tail")
}
Test("hotstring template keys: text is literal and the caret steps count characters (template-keys)",
	_TCK_TextAndCaret)
