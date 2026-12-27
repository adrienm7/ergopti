; tests/unit/hotstrings/engine/catalogue/packs/test_personal_file_guards.ahk

; ==============================================================================
; MODULE: Guards of the User's Own Hotstring Files
; DESCRIPTION:
; What a personal file is asked and what is refused around it: a file whose
; owner is shared stays off, the file's switch is asked alone, an emptied setting
; leaves the file, and a file changed meanwhile writes nothing.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/personal_file_controls.ahk





; ============================
; ============================
; ======= 1/ Discovery =======
; ============================
; ============================

; Without a configured main file nothing is looked for in its place.
_PFG_NoMainFile() {
	Asked := []
	_PFI_With(Map("a.toml", '[[one]]`n"x" = "1"`n'), "", Body)
	Body(Folder) {
		global ScriptInformation
		Exists(_This, Path, *) => (Asked.Push(Path), false)
		Labels() => _EXP_WithPorts(Map(FSStrictExists, Exists), () => PersonalFileControls.Scan()).Length
		AssertEqual(1, Labels())
		AssertExact(Folder . "personal_hotstrings.toml", _HUI_Join(Asked), "control: the main file is looked for")
		Asked.Length := 0
		ScriptInformation.Delete("PersonalTomlPath")
		AssertEqual(1, Labels())
		AssertExact("", _HUI_Join(Asked), "no main file, no search")
	}
}
Test("personal file guards: a main file that is not set is not searched (personal-file-guards)", _PFG_NoMainFile)

; Only a file admitted with an owner of its own can load.
_PFG_SharedOwner() {
	_PFI_With(Map("a.toml", '[[one]]`n"x" = "1"`n'), "", Body)
	Body(_) {
		Plan := PersonalScopePlanAdoption
		Adopted(Admitted, Exclusive) {
			Answer(_This, Candidates) {
				Inventory := []
				for Candidate in Candidates
					Inventory.Push(Map("source", PersonalFileDescriptorCopy(Candidate["source"]), "owner", Candidate["source"]["id"],
						"path", Candidate["path"], "admitted", Admitted, "exclusive", Exclusive))
				return Inventory
			}
			_EXP_WithPorts(Map(Plan, Answer), () => PersonalFileControls.Refresh())
			return PersonalFileControls.owners.Count . " " . PersonalFileControls.ActiveCount()
		}
		AssertExact("1 1", Adopted(true, true))
		AssertExact("0 0", Adopted(true, false), "an owner shared with another file")
		AssertExact("0 0", Adopted(false, true), "a file that was not admitted")
	}
}
Test("personal file guards: a file without an owner of its own stays off (personal-file-guards)", _PFG_SharedOwner)

; A first start has no configuration: its choices are read from an empty text.
_PFG_NoConfiguration() {
	_PFI_With(Map("a.toml", '[[one]]`n"x" = "1"`n'), 0, Body)
	Body(_) {
		global ConfigurationFile
		AssertFalse(FileExist(ConfigurationFile), "control: nothing was configured yet")
		Read := []
		Document(_This, Text) => (Read.Push("« " . Text . " »"), Map())
		_EXP_WithPorts(Map(ConfigTomlSourceDocument, Document), () => PersonalFileControls.Refresh())
		AssertExact("«  »", _HUI_Join(Read))
		AssertEqual(1, PersonalFileControls.ActiveCount())
	}
}
Test("personal file guards: a first start has no choice stored (personal-file-guards)", _PFG_NoConfiguration)





; ================================
; ================================
; ======= 2/ File as whole =======
; ================================
; ================================

; Asked about without a section, the file answers for itself alone.
_PFG_WholeFile() {
	Source := '[[one]]`n"x" = "1"`n[_meta]`ndelay = 0.5`n[_meta.sections.one]`ndelay = 2`n'
	_PFI_Owned(Source, _PFI_Config("[hotstrings.groups]`n<id> = false`n"), (Owner, _) =>
		AssertExact("0 1", Owner.Selected() . " " . Owner.Selected("one"), "the file is switched off, not its section"))
	_PFI_Owned(Source, "", Body)
	Body(Owner, _) {
		Asked := []
		Owner.DefineProp("Selected", { Call: (_This, Section := "none given") => (Asked.Push("[" . Section . "]"), true) })
		AssertEqual(1, Owner.Enabled())
		AssertExact("[]", _HUI_Join(Asked, " "), "only the switch of the file")
		Asked.Length := 0
		AssertEqual(1, Owner.Enabled(""))
		AssertExact("[]", _HUI_Join(Asked, " "))
		Asked.Length := 0
		AssertEqual(1, Owner.Enabled("one"))
		AssertExact("[] [one]", _HUI_Join(Asked, " "), "a section needs both switches")
		Named := []
		Sections := Owner.config.Sections
		Owner.config.Sections := { Get: (_This, Section, Other) => (Named.Push("[" . Section . "]"), Sections.Get(Section, Other)) }
		AssertExact("0.5 2", Owner.Resolve().Delay . " " . Owner.Resolve("one").Delay)
		AssertExact("[] [one]", _HUI_Join(Named, " "), "the settings of the file are those of no section")
	}
}
Test("personal file guards: the file is asked without its sections (personal-file-guards)", _PFG_WholeFile)





; ==========================
; ==========================
; ======= 3/ Writing =======
; ==========================
; ==========================

; A writer that adds a byte order mark must not add one to the user's file.
_PFG_ByteOrderMark() {
	Source := '[_meta]`ndelay = 1`n[[one]]`n"x" = "1"`n', Mark := Chr(0xFEFF)
	_PFI_Owned(Source, "", Body)
	Body(Owner, _) {
		Patch(Content, Answer) => _EXP_WithPorts(Map(TOML_BuildConfigDocumentCandidate, (*) => Map("content", Answer)),
			() => Owner.PatchMetadata("", "delay", 2, Content))
		AssertExact("delay = 2", Patch(Source, Mark . "delay = 2"), "the mark is taken off, and nothing else")
		AssertExact("delay = 2", Patch(Source, "delay = 2"))
		AssertExact(Mark . "delay = 2", Patch(Mark . Source, Mark . "delay = 2"), "a file that had one keeps it")
		; The first character of another alphabet's text is no mark.
		AssertExact(Chr(0xFF00) . "delay = 2", Patch(Source, Chr(0xFF00) . "delay = 2"))
	}
}
Test("personal file guards: a change adds no byte order mark (personal-file-guards)", _PFG_ByteOrderMark)

; An emptied box gives the setting back to the level above.
_PFG_EmptiedSetting() {
	Source := '[_meta]`ndelay = 1`ncolor = "#112233"`npriority = 4`nshow_tooltip = false`n[[one]]`n"x" = "1"`n'
	_PFI_Owned(Source, "", Body)
	Body(Owner, _) {
		for Field, Line in Map("delay", "delay = 1`n", "color", 'color = "#112233"`n', "priority", "priority = 4`n", "show_tooltip", "show_tooltip = false`n") {
			Written := _PFS_Commit(Owner, "", Field, "")
			AssertExact("the receipt", Written.answer, Field)
			AssertExact(StrReplace(Source, Line), Written.built[1].image["content"], "only « " . Field . " » leaves the file")
		}
	}
}
Test("personal file guards: an emptied setting leaves the file (personal-file-guards)", _PFG_EmptiedSetting)

; The file is checked before the configuration's own rows are given, for a
; switch as for a setting.
_PFG_ChangedMeanwhile() {
	_PFI_Owned('[[one]]`n"x" = "1"`n', "", Body)
	Body(Owner, Folder) {
		Rows := (_This, Area, Mode, Operations, *) => Operations.Call().Length . " row"
		Commit(Field, Value) => _EXP_WithPorts(Map(ConfigScopeCommitOperations, Rows), () => _EXP_Answer(() => Owner.Commit("", Field, Value)))
		AssertExact("1 row", Commit("enabled", 0))
		AssertExact("0 row", Commit("delay", 2))
		_PFI_Write(Folder . "a.toml", '[[one]]`n"x" = "changed"`n')
		Changed := "Error: The personal hotstring source changed before scoped publication."
		AssertExact(Changed, Commit("enabled", 0))
		AssertExact(Changed, Commit("delay", 2))
	}
}
Test("personal file guards: a switch of a file changed meanwhile is not stored (personal-file-guards)", _PFG_ChangedMeanwhile)
