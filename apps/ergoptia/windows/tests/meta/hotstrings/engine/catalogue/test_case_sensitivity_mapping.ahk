; tests/meta/hotstrings/engine/catalogue/test_case_sensitivity_mapping.ahk

; ==============================================================================
; MODULE: Hotstring Loader Case-Sensitivity Mapping
; DESCRIPTION:
; Every hotstring loader reads the TOML is_case_sensitive flag through one
; mapping, so boot, the live editors and the preview index register the same
; casing family for an entry.
; ==============================================================================

#Requires AutoHotkey v2.0

; F-03  The TOML `is_case_sensitive` flag was interpreted in OPPOSITE directions
; by two groups of loaders. Generator semantics are
; `is_case_sensitive = not case_sensitive`: TRUE registers the literal trigger
; only, FALSE registers the cased family. hotstrings_cache and personal_toml_io
; had it right; LoadHotstringsSection and LoadExtTomlFile were inverted. The
; symptom: the same entry registered a different casing family depending on
; whether it came from boot or from a live editor save.
;
; Class-wide: each of the four loaders is driven with the same entry under both
; flag values, and must register one literal trigger for TRUE and the cased
; family (lower, UPPER, Title) for FALSE. auto_expand = false keeps the explicit
; variant path, so the family is three registrations.

global _A0720HS_TRIGGER := "qzh"

; The entry as each loader's source spells it.
_A0720HS_TomlEntry(IsCaseSensitive) {
	global _A0720HS_TRIGGER
	return '"' . _A0720HS_TRIGGER . '" = { output = "quiz", is_word = true, auto_expand = false, is_case_sensitive = '
		. (IsCaseSensitive ? "true" : "false") . ', final_result = false }`r`n'
}

_A0720HS_WithTomlFile(Section, IsCaseSensitive, Callback) {
	Path := A_Temp . "\ergopti_case_mapping_" . A_TickCount . "_" . Random(1000, 999999) . ".toml"
	FileAppend("[[" . Section . "]]`r`n" . _A0720HS_TomlEntry(IsCaseSensitive), Path, "UTF-8")
	try
		Callback.Call(Path)
	finally
		FileDelete(Path)
}

_A0720HS_LoadSection(IsCaseSensitive) {
	_A0720HS_WithTomlFile("greetings", IsCaseSensitive, _A0720HS_LoadSectionFrom)
}

_A0720HS_LoadSectionFrom(Path) {
	global ScriptInformation
	OldPath := ScriptInformation["PersonalTomlPath"]
	ScriptInformation["PersonalTomlPath"] := Path
	try
		LoadHotstringsSection("personal", "greetings", { TimeActivationSeconds: 0 })
	finally
		ScriptInformation["PersonalTomlPath"] := OldPath
}

_A0720HS_LoadExt(IsCaseSensitive) {
	_A0720HS_WithTomlFile("custom", IsCaseSensitive, (Path) => LoadExtTomlFile(Path, "Custom"))
}

_A0720HS_LoadCache(IsCaseSensitive) {
	global _HS_CACHE_ROWS, _A0720HS_TRIGGER
	Key := "autocorrection.case_mapping_probe"
	_HS_CACHE_ROWS[Key] := [["", _A0720HS_TRIGGER, "quiz", false, false, IsCaseSensitive]]
	try
		_HsCacheRegisterSection(Key, { TimeActivationSeconds: 0 }, Map())
	finally
		_HS_CACHE_ROWS.Delete(Key)
}

_A0720HS_ReloadPersonal(IsCaseSensitive) {
	global Features, _A0720HS_TRIGGER
	Section := "casemappingprobe"
	SavedFeatures := Features
	Features := Map("hotstrings", Map("personal", Map(Section, Map("enabled", true, "time_activation_seconds", 0))))
	Data := Map("sections", Map(Section, Map("entries", [Map(
		"trigger", _A0720HS_TRIGGER, "output", "quiz", "is_word", true, "auto_expand", false,
		"is_case_sensitive", IsCaseSensitive, "final_result", false, "is_case_sensitive_strict", false,
		"priority", "")])))
	try
		ReloadPersonalSection(Data, Section, Map("enabled", true, "time_activation_seconds", 0))
	finally
		Features := SavedFeatures
}

; The registrations a loader makes for the entry, as recorded by the stub registrar.
_A0720HS_Registrations(Loader, IsCaseSensitive) {
	global _Stub_HotstringRegistrations
	HSE_RegistryClear()
	ResetHotstringRecorders()
	try {
		Loader.Call(IsCaseSensitive)
		return _Stub_HotstringRegistrations.Length
	} finally {
		HSE_RegistryClear()
		ResetHotstringRecorders()
	}
}

_A0720HS_AllLoadersShareTheCaseMapping() {
	for Name, Loader in Map("LoadHotstringsSection", _A0720HS_LoadSection, "LoadExtTomlFile", _A0720HS_LoadExt,
			"_HsCacheRegisterSection", _A0720HS_LoadCache, "ReloadPersonalSection", _A0720HS_ReloadPersonal) {
		AssertEqual(1, _A0720HS_Registrations(Loader, true),
			Name . ": is_case_sensitive = true must register the literal trigger only")
		AssertEqual(3, _A0720HS_Registrations(Loader, false),
			Name . ": is_case_sensitive = false must register the cased family — one registration means the loader reads the flag the other way round")
	}
}
Test("hotstrings: every loader shares one is_case_sensitive mapping (F-03)",
	_A0720HS_AllLoadersShareTheCaseMapping)
