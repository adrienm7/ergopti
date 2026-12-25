; tests/fixtures/core/text/toml_editing_body.ahk

; ==============================================================================
; MODULE: TOML Documents Edited
; DESCRIPTION:
; Edits each source text of toml_edits.txt with the writer of the settings, and
; writes the text that comes out or its refusal.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include toml_edits.ahk

Written(Source, Updates, Prefixes) {
	try Result := TOML_BuildConfigDocumentCandidate(Source, Updates, Prefixes)
	catch as Err
		return "refused, " . Err.Message . (Err.HasOwnProp("CaseTwinSetting") ? " (" . Err.CaseTwinSetting . ")" : "")
	return (Result["preserve_source"] ? "kept" : Result["header_admission_parses"]) . " " . Marked(Result["content"])
}
EditAll("toml_edits.txt", Written)
