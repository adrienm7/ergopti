; tests/unit/core/text/toml/read_write_rules/test_config_top_level_value.ahk

; ==============================================================================
; MODULE: Configuration Value At The Top Of The File
; DESCRIPTION:
; A plain value written at the top of config.toml under the name of a section is
; one outdated setting: the rest of the file still applies.
; ==============================================================================

#Requires AutoHotkey v2.0

_TCTL_SectionNamedAsValue() {
	OldFeatures := _FM_BeginIsolated()
	try {
		Path := _FM_WriteFixture("top_level_value", 'gestures = false`nlayout = 5`n`n[script]`nlocale = "en"`n')
		Gestures := Features["gestures"]
		AssertEqual(1, ApplyConfigToml(Features, Path, &Rejected, &Migrated, &Outdated))
		AssertEqual("en", Features["script"]["locale"])
		AssertTrue(Features["gestures"] == Gestures, "the section keeps its settings")
		AssertEqual("0 2", Rejected . " " . Outdated.Count)
		AssertEqual("it would change the shape of a table setting", Outdated["`ngestures"])
		FileDelete(Path)
	} finally {
		_FM_EndIsolated(OldFeatures)
	}
}
Test("ApplyConfigToml: a value named as a section leaves the rest of the file applied (config-top-level-value)", _TCTL_SectionNamedAsValue)
