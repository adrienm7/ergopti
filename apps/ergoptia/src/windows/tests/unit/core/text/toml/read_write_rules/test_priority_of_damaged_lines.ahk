; tests/unit/core/text/toml/read_write_rules/test_priority_of_damaged_lines.ahk

; ==============================================================================
; MODULE: The Priority of a Damaged Hotstring Line
; DESCRIPTION:
; A comma or a word left after a hotstring made the reading of its priority raise
; an error, and every other hotstring of the user was lost at the start. A
; priority that cannot be read costs the hotstring its priority, nothing more.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\toml_rule_helpers.ahk
#Include %A_LineFile%\..\test_category_registration.ahk
#Include %A_LineFile%\..\test_long_and_broken_entries.ahk





; =============================
; =============================
; ======= 1/ The lines ========
; =============================
; =============================

; What a user can leave behind an entry that has a priority.
_TPDL_Lines() {
	Fields := 'is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false, priority = 5'
	Entry := '"x" = { output = "t", ' . Fields . " }"
	return [Entry . ",", Entry . " junk", Entry . " }", Entry . ' "', Entry . " ]", Entry . " = 3",
		'"x" = { output = "t", ' . Fields . ", priority = 6 }", '"x" = { output = "t", ' . Fields . ", output = " . '"u" }']
}

_TPDL_Priority() {
	for Line in _TPDL_Lines()
		AssertEqual(31, _ParseEntryPriority(Line, 31), "it takes its section's: " . Line)
	AssertEqual(5, _ParseEntryPriority('x = { output = "t", priority = 5 } # kept', 31), "a comment is no damage")
}
Test("hotstring priority: one that cannot be read is the section's (damaged-priority)", _TPDL_Priority)





; ===============================
; ===============================
; ======= 2/ The readers ========
; ===============================
; ===============================

_TPDL_Text(Line, Header) => Header . '`n"aa" = { output = "1", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false }`n'
	. Line . '`n"zz" = { output = "2", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false }`n'

_TPDL_Loaders(Folder) {
	for Line in _TPDL_Lines() {
		for Reader in ["section", "pack"] {
			Loaded := _TLBE_Load(Folder, _TPDL_Text(Line, "[one]"), Reader)
			AssertExact("1 2", Loaded.Get("aa", "lost") . " " . Loaded.Get("zz", "lost"), Reader . ", around « " . Line . " »")
		}
		Path := Folder . "\preview_" . A_Index . ".toml", Index := Map(), Triggers := Map()
		FileAppend(_TPDL_Text(Line, "[one]"), Path, "UTF-8-RAW")
		_RegisterExtPackTriggers(Path, "pack", Index, Triggers)
		AssertTrue(Triggers.Has("aa") && Triggers.Has("zz"), "the others keep their preview, around « " . Line . " »")
	}
}
Test("hotstring files: a word after an entry with a priority costs no other (damaged-priority)", () => _TLCR_WithCatalogue(_TPDL_Loaders))

; The start of the driver: the personal file is read, then its sections register.
_TPDL_Start(Folder) {
	global Features, ScriptInformation, HSE_RegistryByGroup, _ReadPersonalTomlCache, _PersonalTomlReadGeneration, _TomlUnreadableFiles
	Saved := [Features, ScriptInformation["PersonalTomlPath"], _ReadPersonalTomlCache, PersonalFileControls.owners, _TomlUnreadableFiles]
	PersonalFileControls.owners := Map()
	try {
		for Line in _TPDL_Lines() {
			Text := _TPDL_Text(Line, "[[one]]"), Path := Folder . "\personal_" . A_Index . ".toml"
			FileAppend(Text, Path, "UTF-8-RAW")
			ScriptInformation["PersonalTomlPath"] := Path, _ReadPersonalTomlCache := false, _TomlUnreadableFiles := Map()
			Features := Map("hotstrings", Map("personal", Map("one", Map("enabled", true))))
			HSE_RegistryClear()
			HotstringsLoadPersonalSections()
			Loaded := ""
			for Spec in HSE_RegistryByGroup.Get("personal.one", [])
				if Spec.Trigger == "aa" || Spec.Trigger == "zz"
					Loaded .= Spec.Trigger . "=" . Spec.Replacement . " "
			AssertExact("aa=1 zz=2 ", Loaded, "at the start, around « " . Line . " »")
			AssertTrue(FileRead(Path, "UTF-8") == Text, "the file keeps its bytes")
		}
	} finally {
		HSE_RegistryClear()
		Features := Saved[1], ScriptInformation["PersonalTomlPath"] := Saved[2], _ReadPersonalTomlCache := Saved[3]
		PersonalFileControls.owners := Saved[4], _TomlUnreadableFiles := Saved[5]
	}
}
Test("personal hotstrings: the start loads the others beside a damaged line (damaged-priority)", () => _TLCR_WithCatalogue(_TPDL_Start))
