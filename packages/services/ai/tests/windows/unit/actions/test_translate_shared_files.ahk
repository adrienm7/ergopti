; tests/unit/ai/actions/test_translate_shared_files.ahk

; ==============================================================================
; MODULE: Translation Shared Files (Windows)
; DESCRIPTION:
; What the translation reads of its shared files, the interface language in its
; choices, and the edges of a language name and of an answer.
;
; ROOT CAUSE ENCODED:
; A locale without its name gave a prompt that asks for a translation into
; nothing, and a mark left by the model was typed with the translation.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The Files =======
; ============================
; ============================

for _LTSF_Row in [["names", "each locale has a name and a flag, and the order names only those"], ["request", "a request file without its fields is refused"]]
	Test("LLM translate files: " . _LTSF_Row[2], _LOCH_Verdict.Bind(_LTSF_Row[1], "LLM_Translate_LocaleNames", "translate_files_body.ahk"))

_LTSF_InterfaceLanguage() {
	Label := ""
	_AAG_WithFn(t, (Self, Key) => "(" . Key . " {1})", () => _AAG_WithFn(I18nGetLocale, (Self) => "de",
		() => Label := LLM_Translate_ShippedChoices()[1]["label"]))
	AssertEqual("(llm.translate.ui_language Deutsch)", Label, "the choice tells the language it follows")
}
Test("LLM translate: the interface choice names the interface's language", _LTSF_InterfaceLanguage)





; ============================
; ============================
; ======= 2/ The Edges =======
; ============================
; ============================

_LTSF_Edges() {
	Low := Chr(0xDC00), High := Chr(0xDBFF)
	for Row in [[Low . Chr(0xDC01), false], [High . Low, true], [Chr(0xD800) . Low, true], [High, false], ["a" . High, false], [High . "a", false]]
		AssertEqual(Row[2], LLM_Translate_IsLanguageText(Row[1]) ? true : false, "pair " . A_Index)
	Tag := Map("tag", "T:")
	for Row in [["**T:**x", "x"], ["**T:** x", "x"], ["*T:**x", "**x"], ["**T:x", "x"], ["a **T:**bc**", "bc**"], ["T: x ", "x"], ["none", ""]]
		AssertEqual(Row[2], LLM_Translate_Extract(Tag, Row[1]), Row[1])
}
Test("LLM translate: a broken character is no language, and the tag's own marks go with it", _LTSF_Edges)
