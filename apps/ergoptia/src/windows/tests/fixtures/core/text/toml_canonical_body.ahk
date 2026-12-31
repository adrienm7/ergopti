; tests/fixtures/core/text/toml_canonical_body.ahk

; ==============================================================================
; MODULE: TOML Files Written Again
; DESCRIPTION:
; Edits each source text of toml_canonical.txt with the writer that renders a
; whole file, and writes the text that comes out or what the log says of it.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include toml_edits.ahk

global HotPath_Now := () => 0, HotPath_LogIfSlow := (Rest*) => 0
; No file is read: the text given is the one that is there.
_TOML_WriteSourceMatches.DefineProp("Call", {call: (Rest*) => 1})
Written(Source, Updates, Prefixes) {
	Story.Reset()
	try Result := _TOML_BatchWriteImpl("C:\one.toml", Updates, Prefixes, "build", Source, 1)
	catch as Err
		return "raised " . Err.Message
	return (Result is Map ? (Result["preserve_source"] ? "kept " : "") . Marked(Result["content"]) : Result) . Marked(Story.Trace)
}
Story.One("a new process", () => "twin <" . TOML_TakeCaseTwinRefusal() . "> unread " . _ConfigBootReadFailed)
EditAll("toml_canonical.txt", Written)
