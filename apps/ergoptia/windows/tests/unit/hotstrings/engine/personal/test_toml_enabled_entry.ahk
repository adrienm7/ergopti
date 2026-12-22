; tests/unit/hotstrings/engine/personal/test_toml_enabled_entry.ahk

; ==============================================================================
; MODULE: Personal TOML Turned-Off Entries (Windows)
; DESCRIPTION:
; The shared personal editor can turn an entry off (`enabled = false`): the
; file keeps it, the editor shows it, no engine fires it. This pins the Windows
; half: the entry pattern knows the key, the boot loader, the extension loader,
; the preview index and the live reload skip a turned-off row, and the reader
; and writer keep the key on a round trip and drop it when the entry is on.
;
; ROOT CAUSE ENCODED:
; The entry pattern did not know the key: a turned-off row failed the pattern
; and was dropped from the file's rows by accident, while the Lua drivers,
; whose reader ignored the key, kept firing it.

; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================================
; ==============================================
; ======= 1/ Pattern and loader ================
; ==============================================
; ==============================================

_PTE_Line(Extra) {
	return '"off" = { output = "never", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false' . Extra . ' }'
}

_PTE_LoaderSkipsDisabled() {
	global _HOTSTRING_ENTRY_PATTERN
	Off := _PTE_Line(", enabled = false")
	AssertTrue(RegExMatch(Off, _HOTSTRING_ENTRY_PATTERN) > 0, "the entry pattern recognises the key")
	AssertTrue(HS_EntryLineDisabled(Off), "an enabled = false entry is turned off")
	AssertFalse(HS_EntryLineDisabled(_PTE_Line(", enabled = true")), "enabled = true is on")
	AssertFalse(HS_EntryLineDisabled(_PTE_Line("")), "no key is on")
	Leading := '"off" = { enabled = false, output = "never", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false }'
	AssertTrue(RegExMatch(Leading, _HOTSTRING_ENTRY_PATTERN) > 0, "the key may come first")
	AssertTrue(HS_EntryLineDisabled(Leading), "and still turns the entry off")
	Spelled := '"on" = { output = "enabled = false", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false }'
	AssertFalse(HS_EntryLineDisabled(Spelled), "a key spelled inside the output is no key")
	AssertEqual(0, RegExMatch(_PTE_Line(', enabled = "no"'), _HOTSTRING_ENTRY_PATTERN),
		"a non-boolean is no entry")
}
Test("personal-enabled: the entry pattern knows enabled and a turned-off line is recognised (personal-enabled)",
	_PTE_LoaderSkipsDisabled)

_PTE_EveryRegistrarSkips() {
	Sections := _DriverFuncBody("HotstringsSectionEntries")
	AssertTrue(InStr(Sections, "HS_EntryLineDisabled(Line)") > 0, "the section rows skip a turned-off row")
	Extension := _DriverFuncBody("LoadExtTomlFile")
	AssertTrue(InStr(Extension, "HS_EntryLineDisabled(Line)") > 0, "the extension loader skips it")
	Index := _DriverFuncBody("_RegisterCategoryTriggers")
	AssertTrue(InStr(Index, "HS_EntryLineDisabled(Line)") > 0, "the preview index skips it")
	Reload := _DriverFuncBody("ReloadPersonalSection")
	AssertTrue(InStr(Reload, 'E.Get("enabled", true)') > 0, "the live reload skips it")
}
Test("personal-enabled: every loader, the preview index and the live reload skip a turned-off row (personal-enabled)",
	_PTE_EveryRegistrarSkips)

_PTE_ModelRefusesNonBoolean() {
	Data := Map("meta_description", "Off", "sections_order", ["words"],
		"sections", Map("words", Map("description", "Words", "entries", [Map(
			"trigger", "off", "output", "x", "is_word", 0, "auto_expand", 1,
			"is_case_sensitive", 0, "final_result", 0, "enabled", "no")])))
	Order := _PersonalTomlCanonicalSectionOrder(Data, &Detail)
	AssertTrue(Order is Array, "the order is canonical")
	AssertFalse(_PersonalTomlModelFieldsAreValid(Data, Order, &Detail), "a non-boolean enabled is refused")
	AssertContains(Detail, "non-Boolean enabled")
	Data["sections"]["words"]["entries"][1]["enabled"] := 0
	AssertTrue(_PersonalTomlModelFieldsAreValid(Data, Order, &Detail), "a boolean enabled is admitted")
}
Test("personal-enabled: the writer refuses an enabled that is not a boolean (personal-enabled)",
	_PTE_ModelRefusesNonBoolean)





; ===========================================
; ===========================================
; ======= 2/ Round trip =====================
; ===========================================
; ===========================================

_PTE_RoundTrip() {
	global ScriptInformation, _ReadPersonalTomlCache
	Path := A_Temp . "\ergopti_enabled_roundtrip_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	OldPath := ScriptInformation["PersonalTomlPath"], OldCache := _ReadPersonalTomlCache
	OffRow := _PTE_Line(", enabled = false")
	OnRow := '"zz" = { output = "plain", is_word = false, auto_expand = true'
		. ', is_case_sensitive = false, final_result = false }'
	try {
		try FileDelete(Path)
		ScriptInformation["PersonalTomlPath"] := Path
		_ReadPersonalTomlCache := false
		AssertTrue(FSWriteDurable(Path, "[[words]]`n" . OffRow . "`n" . OnRow . "`n"))
		Data := ReadPersonalToml(true)
		Entries := Data["sections"]["words"]["entries"]
		AssertEqual(2, Entries.Length, "the turned-off row is the editor's own")
		AssertFalse(Entries[1]["enabled"], "its state reads back")
		AssertFalse(Entries[2].Has("enabled"), "an entry that is on carries no key")

		; An edit of the other row leaves the turned-off row byte for byte.
		Entries[2]["output"] := "changed"
		AssertTrue(WritePersonalToml(Data), "the writer publishes the edit")
		AssertContains(FSReadUtf8Exact(Path), OffRow . "`n")

		; The editor turns the plain row off, then back on.
		Data := ReadPersonalToml(true)
		Data["sections"]["words"]["entries"][2]["enabled"] := false
		AssertTrue(WritePersonalToml(Data), "the writer publishes the new state")
		AssertContains(FSReadUtf8Exact(Path), 'output = "changed", is_word = false, auto_expand = true, '
			. 'is_case_sensitive = false, final_result = false, enabled = false }')
		Data := ReadPersonalToml(true)
		Data["sections"]["words"]["entries"][2]["enabled"] := true
		AssertTrue(WritePersonalToml(Data), "the writer publishes the entry turned on")
		AssertContains(FSReadUtf8Exact(Path), 'output = "changed", is_word = false, auto_expand = true, '
			. 'is_case_sensitive = false, final_result = false }')
	} finally {
		try FileDelete(Path)
		_PersonalTomlInvalidateCaches(Path)
		ScriptInformation["PersonalTomlPath"] := OldPath
		_ReadPersonalTomlCache := OldCache
	}
}
Test("personal-enabled: a turned-off row round-trips byte for byte and the state toggles (personal-enabled)",
	_PTE_RoundTrip)
