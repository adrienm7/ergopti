; tests/unit/hotstrings/engine/catalogue/packs/test_personal_file_settings.ahk

; ==============================================================================
; MODULE: Settings Kept in the User's Own Hotstring Files
; DESCRIPTION:
; The delay, colour, priority, tooltip and symbol a personal file or one of its
; sections gives, which of them the menu may change, the exact text a change
; writes, and the values refused before anything is written.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../../hotstrings/engine/catalogue/personal_file_controls.ahk





; ================================
; ================================
; ======= 1/ Settings read =======
; ================================
; ================================

_PFS_Reads() {
	Source := '[[One]]`n"x" = "1"`n[_meta]`ndelay = 0.5`ncolor = "#112233"`npriority = 4`nshow_tooltip = false`nglyph = "G"`nglyph_name_key = "my.name"`nnote = "kept"`n'
		. '[_meta.sections.One]`ndelay = 0`ncolor = "#445566"`npriority = 9`nshow_tooltip = true`nglyph = "S"`n'
		. '[_meta.sections."Two.b"]`ndelay = 2`n[_meta.sections.bad]`ndelay = -1`npriority = "high"`nshow_tooltip = 1`ncolor = 5`n'
		. '[_meta.other.one]`ndelay = 7`n[_meta.sections]`ndelay = 8`n[_meta.sections.one.deep]`ndelay = 6`n[other]`ndelay = 5`n'
		. '[other.sections.four]`ndelay = 4`n[_meta.sections.split]`ndelay = 3`n[_meta.sections.SPLIT]`npriority = 8`n'
	_PFI_Owned(Source, "", Body)
	Body(Owner, _) {
		Text(Section) {
			Found := Owner.Resolve(Section)
			return Found.Delay . " " . Found.Color . " " . Found.Priority . " " . Found.ShowTooltip . " " . Found.HasOverride
				. " " . Found.Glyph . " " . Found.GlyphNameKey
		}
		File := "0.5 #112233 4 0 0 G my.name"
		AssertEqual(File, Text(""))
		AssertEqual("0 #445566 9 1 0 G my.name", Text("one"), "a section's own values, zero and « yes » included")
		AssertEqual("2 #112233 4 0 0 G my.name", Text("two.b"), "a section's missing values are the file's")
		AssertEqual(File, Text("bad"), "a value of another kind is not read")
		AssertEqual(File, Text("none"))
		AssertEqual("3 #112233 8 0 0 G my.name", Text("split"), "one section written under two spellings keeps both values")
		AssertEqual(4, Owner.config.Sections.Count, "only the settings of a section are read as such")
	}
	_PFI_Owned('[[one]]`n"x" = "1"`n', "", Bare)
	Bare(Owner, _) {
		global GLOBAL_DEFAULT_COLOR, HSE_PRIORITY_PACKAGE, HOTSTRINGS_CATEGORY_DEFAULT_GLYPHS
		Calls := 0
		Resolve(_This, Category, Config) {
			Calls += 1
			return { Glyph: "of " . Category, NameKey: "n" }
		}
		_EXP_WithPorts(Map(_HotstringsResolveGlyph, Resolve), Run)
		Run() {
			Owner.DeleteProp("glyph")
			loop 2
				Found := Owner.Resolve("one")
			AssertEqual(PersonalFileDefaultDelay() . " " . GLOBAL_DEFAULT_COLOR . " " . HSE_PRIORITY_PACKAGE . " 1 of personal n",
				Found.Delay . " " . Found.Color . " " . Found.Priority . " " . Found.ShowTooltip . " " . Found.Glyph . " " . Found.GlyphNameKey)
			AssertEqual(1, Calls, "the symbol is worked out once, not at every key")
		}
	}
}
Test("personal file settings: a section's value comes before its file's (personal-file-settings)", _PFS_Reads)

; What the menu may change: a value it understands, spelled in its exact place.
_PFS_Available() {
	Source := '[[one]]`n"x" = "1"`n[_meta]`ndelay = "soon"`nCOLOR = "#112233"`npriority = 4`n[_META.sections.one]`ndelay = 1`n'
		. '[_meta.sections.two]`ndelay = 1`nshow_tooltip = 1`n[_meta.sections.three]`ndelay = { a = 1 }`n'
	_PFI_Owned(Source, "", Body)
	Body(Owner, _) {
		for Row in [["", "delay", 0], ["", "color", 0], ["", "priority", 1], ["", "show_tooltip", 1], ["one", "delay", 0], ["one", "priority", 0],
			["two", "delay", 1], ["two", "show_tooltip", 0], ["two", "color", 1], ["TWO", "delay", 0], ["three", "delay", 0], ["new", "delay", 1]]
			AssertEqual(Row[3], Owner.MetadataAvailable(Row[1], Row[2]), Row[1] . "." . Row[2])
		for Text, Expected in Map("[_meta]`ndelay = 1`n", 1, "[_meta]`ndelay = -1`n", 0, "[_Meta]`nx = 1`n", 0, "[_meta]`nDelay = 1`n", 0, "_meta = 5`n", 0,
				"[broken", 0, "", 1, "[other]`nDELAY = 1`n", 1)
			AssertEqual(Expected, Owner.MetadataAvailable("", "delay", Text), "« " . StrReplace(Text, "`n", " / ") . " »")
		AssertEqual(0, Owner.MetadataAvailable("", "delay"), "the answers for another text do not replace the file's own")
		TOML_ParseDocument("[_meta]`na = 1`n[_META.x]`nb = 2`n[other]`nc = 3`n", &Records, &Physical)
		Declared := Owner.MetadataPaths(Records, Physical)
		Names := []
		for Kind in [Declared.headers, Declared.records]
			for Path in Kind
				Names.Push(LanguageConflicts_Join(Path, "."))
		AssertEqual("_meta _META.x _meta.a _META.x.b", _JoinParts(Names), "tables, then their settings, in any case")
	}
}
Test("personal file settings: an unclear setting is left to the user's editor (personal-file-settings)", _PFS_Available)

_PFS_Values() {
	Method(Name, Args*) => PersonalFileAdoptedOwner.Prototype.%Name%.Call(0, Args*)
	for Row in [["delay", 0, 1], ["delay", 1.5, 1], ["delay", -1, 0], ["delay", "1", 0], ["priority", 5, 1], ["priority", "x", 0],
		["show_tooltip", TOML_Bool(false), 1], ["show_tooltip", 1, 0], ["color", "#112233", 1], ["color", "red", 0], ["other", "#112233", 0]]
		AssertEqual(Row[3], Method("MetadataValueValid", Row[1], Row[2]), Row[1] . " " . A_Index)
	for Row in [[["a", "B"], ["A", "b"], 1, 0], [["a", "b"], ["a", "b"], 1, 1], [["a"], ["a", "b"], 0, 0], [["a", "b"], ["a"], 0, 0], [["a", "c"], ["a", "b"], 0, 0],
		[["c", "b"], ["a", "b"], 0, 0]]
		AssertEqual(Row[3] . " " . Row[4], Method("FoldedPath", Row[1], Row[2]) . " " . Method("ExactPath", Row[1], Row[2]), "paths " . A_Index)
}
Test("personal file settings: each field has its own valid values (personal-file-settings)", _PFS_Values)





; ===================================
; ===================================
; ======= 2/ Settings written =======
; ===================================
; ===================================

_PFS_Patches() {
	Source := '# mine`n[_meta]`ndelay = 1`n[[one]]`n"x" = "1"`n'
	_PFI_Owned(Source, "", Body)
	Body(Owner, _) {
		Read(Text, Path*) {
			Found := _TOML_DocumentLookup(TOML_ParseDocument(Text), Path)
			return Found["found"] ? (Found["value"] is TOML_Bool ? "bool" . Found["value"].Value : Found["value"]) : "none"
		}
		Changed := Owner.PatchMetadata("", "delay", 2, Source)
		AssertEqual(StrReplace(Source, "delay = 1", "delay = 2"), Changed, "one value changes, nothing else")
		AssertEqual("none", Read(Owner.PatchMetadata("", "delay", "", Source), "_meta", "delay"), "an empty value gives the default back")
		Tuned := Owner.PatchMetadata("a.b", "show_tooltip", 0, Source)
		AssertEqual("bool0 none 1", Read(Tuned, "_meta", "sections", "a.b", "show_tooltip") . " " . Read(Tuned, "_meta", "show_tooltip") . " "
			. Read(Tuned, "_meta", "delay"))
		AssertContains(Tuned, '"x" = "1"')
		AssertEqual("# mine", SubStr(Tuned, 1, 6), "no hidden mark is added to the file")
		Marked := Owner.PatchMetadata("", "delay", 2, Chr(0xFEFF) . Source)
		AssertEqual(Chr(0xFEFF) . "# mine", SubStr(Marked, 1, 7), "and the one it had stays")
		AssertEqual("ValueError: The personal metadata field has an ambiguous source owner.",
			_EXP_Answer(() => Owner.PatchMetadata("", "delay", 2, "[_META]`ndelay = 1`n")))
	}
}
Test("personal file settings: a change rewrites one setting of the file (personal-file-settings)", _PFS_Patches)

; Commits over the journal's port: what it receives, its rows and its files.
_PFS_Commit(Owner, Args*) {
	Seen := { commits: 0, rows: "" }
	Commit(_This, Area, Mode, Operations, Options, Files) {
		Seen.commits += 1, Seen.scope := Area . "." . Mode, Seen.options := Options, Seen.critical := A_IsCritical, Seen.files := Files
		Rows := Operations.Call()
		for Row in Rows
			Seen.rows .= Row.Section . "|" . Row.Key . "=" . (Row.HasOwnProp("Delete") ? "deleted" . Row.Delete : Type(Row.Value) . Row.Value.Value)
		Seen.built := Files.Build()
		return "the receipt"
	}
	Seen.answer := _EXP_WithPorts(Map(ConfigScopeCommitOperations, Commit), () => _EXP_Answer(() => Owner.Commit(Args*)))
	return Seen
}

_PFS_Commits() {
	Source := '[[one]]`n"x" = "1"`n'
	_PFI_Owned(Source, "", Body)
	Body(Owner, Folder) {
		Key := TOML_RenderKey(Owner.id)
		Off := _PFS_Commit(Owner, "", "enabled", 0)
		AssertEqual("the receipt", Off.answer)
		AssertEqual("hotstrings.personal_file_preference", Off.scope)
		AssertEqual("hotstrings.groups|" . Owner.id . "=TOML_Bool0", Off.rows)
		AssertEqual(0, Off.options.Count)
		AssertEqual(Folder . "a.toml", _JoinParts(Off.files.paths), "the file is held while its switch is written")
		Image := Off.built[1].image
		AssertEqual(1, Off.built.Length)
		AssertEqual(Folder . "a.toml ok rendered 1 1 6", Off.built[1].path . " " . Image["status"] . " " . Image["kind"] . " " . Image["source_present"]
			. " " . Image["force_target"] . " " . Image.Count)
		AssertTrue(Image["content"] == Source && Image["source_content"] == Source, "a switch leaves the file as it is")
		AssertEqual("hotstrings.modules." . Key . "|one=TOML_Bool0", _PFS_Commit(Owner, "one", "enabled", 0).rows)
		AssertEqual("hotstrings.modules." . Key . "|one=deleted1", _PFS_Commit(Owner, "one", "enabled", 1).rows, "on is the default, so nothing is stored")
		Options := Map("reload", 1)
		Slow := _PFS_Commit(Owner, "one", "delay", 2, Options)
		AssertTrue(Slow.options == Options)
		AssertEqual("", Slow.rows, "a setting of the file is not stored elsewhere")
		AssertEqual("2 " . Source, _TOML_DocumentLookup(TOML_ParseDocument(Slow.built[1].image["content"]), ["_meta", "sections", "one", "delay"])["value"]
			. " " . Slow.built[1].image["source_content"])
		for Row in [["priority", 7], ["show_tooltip", 0], ["color", "#112233"], ["delay", ""], ["color", ""]]
			AssertEqual("the receipt", _PFS_Commit(Owner, "", Row[1], Row[2]).answer, Row[1] . " " . Row[2])
		Previous := Critical(40)
		try {
			Held := A_IsCritical, Urgent := _PFS_Commit(Owner, "", "enabled", 0), Kept := A_IsCritical
			WithPorts := _PFS_Commit(Owner, "", "enabled", 0, Options)
		} finally Critical(Previous)
		AssertEqual("the receipt 0", Urgent.answer . " " . Urgent.critical, "keys go through during the writing")
		AssertEqual(Held, Kept)
		AssertTrue(WithPorts.options == Options)
	}
}
Test("personal file settings: a switch goes to the configuration, a setting to the file (personal-file-settings)", _PFS_Commits)

_PFS_Refusals() {
	_PFI_Owned('[[one]]`n"x" = "1"`n', "", Body)
	Body(Owner, Folder) {
		for Row in [["two", "enabled", 1, "The adopted file does not own this section."], ["", "enabled", "1", "Personal activation requires a Boolean value."],
			["", "enabled", 2, "Personal activation requires a Boolean value."], ["", "enabled", -1, "Personal activation requires a Boolean value."],
			["", "glyph", "x", "Invalid personal-file metadata target."], ["", "Delay", 1, "Invalid personal-file metadata target."],
			["", "delay", -1, "Invalid personal-file delay."], ["", "delay", "1", "Invalid personal-file delay."],
			["", "priority", "x", "Invalid personal-file priority."], ["", "show_tooltip", 2, "Invalid personal-file tooltip preference."],
			["", "color", "red", "Personal-file color must have 3, 4, 6 or 8 hexadecimal digits."]] {
			Refused := _PFS_Commit(Owner, Row[1], Row[2], Row[3])
			AssertEqual("ValueError: " . Row[4], Refused.answer, "refusal " . A_Index)
			AssertEqual(0, Refused.commits, "nothing is opened for it")
		}
		_PFI_Write(Folder . "a.toml", '[[one]]`n"x" = "changed"`n')
		AssertEqual("Error: The personal hotstring source changed before scoped publication.", _PFS_Commit(Owner, "", "enabled", 0).answer)
		Files := PersonalFileControlPublication(Owner, "", "delay", 1)
		AssertEqual("Error: The personal hotstring source changed before scoped publication.", _EXP_Answer(() => Files.Build()),
			"checked again when the file is rebuilt")
	}
}
Test("personal file settings: a wrong value or a changed file writes nothing (personal-file-settings)", _PFS_Refusals)
