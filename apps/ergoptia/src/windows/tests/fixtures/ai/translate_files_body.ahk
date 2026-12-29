; tests/fixtures/ai/translate_files_body.ahk

; ==============================================================================
; MODULE: Translation Files Cases
; DESCRIPTION:
; Reads the translation's three shared files for the first time, which one
; process does once: a private child holds the module beside stand-ins for the
; files and their decoder.
; ==============================================================================

#Requires AutoHotkey v2.0

global _SharedDir := "C:\shared"
global LLM_VISION_SPACE_CLASS := "\s"
global _LTFB_Files := Map()

FSReadStrict(Path) => (_LOCH_Note(SubStr(Path, 11)), Path)
JsonParse(Path) => _LTFB_Files[RegExReplace(Path, ".*\\")]

; Puts Content in the file, which its reader must refuse with this reason.
_LTFB_Refused(Reader, File, Path, Content, Reason) {
	global _LTFB_Files
	_LTFB_Files[File] := Content
	_LOCH_Throws(Reader, ValueError, Path . ": " . Reason, File . " refused for " . Reason)
}

_LTFB_Names() {
	global _LTFB_Files
	File := "locale_names.json", Path := "C:\shared\core\i18n\data\locale_names.json"
	for Content in ["", [], Map(), Map("locales", ["fr"]), Map("locales", Map())]
		_LTFB_Refused(LLM_Translate_LocaleNames, File, Path, Content, "locales must be a non-empty object.")
	for Entry in ["Français", Map("flag", "F"), Map("name", 3, "flag", "F"), Map("name", "", "flag", "F"), Map("name", "Français"), Map("name", "Français", "flag", 1)]
		_LTFB_Refused(LLM_Translate_LocaleNames, File, Path, Map("locales", Map("fr", Entry)), "the locale 'fr' needs a name and a flag.")
	_LOCH_Take()
	_LTFB_Files[File] := Map("locales", Map("fr", Map("name", "Français", "flag", "F")))
	_LOCH_Equal("Français", LLM_Translate_LocaleNames()["locales"]["fr"]["name"], "an accepted file")
	LLM_Translate_LocaleNames()
	_LOCH_Equal("core\i18n\data\locale_names.json", _LOCH_Take(), "read once")

	File := "locale_order.json", Path := "C:\shared\core\i18n\data\locale_order.json"
	for Content in ["", [], Map(), Map("order", Map("fr", 1)), Map("order", [])]
		_LTFB_Refused(LLM_Translate_LocaleOrder, File, Path, Content, "order must be a non-empty array.")
	for Code in ["de", 3]
		_LTFB_Refused(LLM_Translate_LocaleOrder, File, Path, Map("order", ["fr", Code]), "'" . Code . "' is not a locale of locale_names.json.")
	_LOCH_Take()
	_LTFB_Files[File] := Map("order", ["fr"])
	_LOCH_Equal("fr", LLM_Translate_LocaleOrder()["order"][1], "an accepted order")
	LLM_Translate_LocaleOrder()
	_LOCH_Equal("core\i18n\data\locale_order.json", _LOCH_Take(), "read once")
}
_LOCH_Case("names", _LTFB_Names)

_LTFB_Request() {
	global _LTFB_Files
	_LTFB_Files["translate.json"] := Map()
	Refused := false
	try LLM_Translate_Config()
	catch Any
		Refused := true
	_LOCH_Equal(true, Refused, "a file without its fields is refused")
	_LOCH_Equal("ai\data\translate.json", _LOCH_Take(), "the file read")
	Fields := ["ui_value", "tag", "user_prefix", "prompt", "prediction_prompt"]
	Accepted := Map("max_language_bytes", 1, "max_tokens", 1)
	for Key in Fields
		Accepted[Key] := Key
	; A field that is not there is named like one that is empty or no text.
	for Key in Fields
		for Given in ["none", "", 3] {
			Content := Accepted.Clone(), Content[Key] := Given
			if (Given == "none")
				Content.Delete(Key)
			_LTFB_Refused(LLM_Translate_Config, "translate.json", "C:\shared\ai\data\translate.json", Content,
				Key . " must be a non-empty string.")
		}
	_LOCH_Take()
	_LTFB_Files["translate.json"] := Accepted
	_LOCH_Equal("tag", LLM_Translate_Config()["tag"], "an accepted request file")
	LLM_Translate_Config()
	_LOCH_Equal("ai\data\translate.json", _LOCH_Take(), "read once")
}
_LOCH_Case("request", _LTFB_Request)

_LOCH_RunAll()
