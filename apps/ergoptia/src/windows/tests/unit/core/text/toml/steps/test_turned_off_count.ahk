; tests/unit/core/text/toml/steps/test_turned_off_count.ahk

; ==============================================================================
; MODULE: Count of a Section with Turned-Off Entries
; DESCRIPTION:
; The menus show how many entries of a section can fire. An entry the personal
; editor turned off (`enabled = false`) registers nothing, but was still counted.
; ==============================================================================

#Requires AutoHotkey v2.0

_TOC_Count() {
	Counts := TomlCountSectionEntries('[[words]]`noff = { output = "never", enabled = false }`non = { output = "always", enabled = true }`nplain = { output = "p" }`nsimple = "s"')
	AssertEqual(3, Counts["words"], "the entry turned off is not counted")
}
Test("toml count: an entry turned off is not counted (personal-enabled-count)", _TOC_Count)
