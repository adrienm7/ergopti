; tests/unit/hotstrings/engine/catalogue/test_language_conflicts_manifest.ahk

; ==============================================================================
; MODULE: Typed Languages From The Manifest (language-conflicts-manifest)
; DESCRIPTION:
; The manifest's enum is the one source of the typed languages. Over a stand-in
; manifest in a process of its own (language_conflicts_manifest_body.ahk): a
; manifest without a usable enum is refused, never cached, a good one is read
; once, a number never stands for a code, and a process without the matcher
; still publishes.
; ==============================================================================

#Requires AutoHotkey v2.0

_LCM_All() {
	Asked := " manifest(hotstrings.typed_languages)"
	Refused := "raised Error The manifest declares no hotstrings.typed_languages languages. |" . Asked
	AssertChildReport(["languages of no entry", Refused,
		"languages of no enum", Refused,
		"languages of an enum of text", Refused,
		"languages of an empty enum", Refused,
		"languages", "[1,de,en] [1,de,en] |" . Asked,
		"bits", "1 0 0 4 |",
		"published without the matcher", "[en] |"], TestReportOfChild("fixtures\hotstrings\language_conflicts_manifest_body.ahk"))
}
Test("language conflicts: the manifest's enum is refused when unusable and read once (language-conflicts-manifest)", _LCM_All)
