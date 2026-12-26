; tests/unit/hotstrings/engine/catalogue/packs/test_broken_extension_start.ahk

; ==============================================================================
; MODULE: Broken Settings at the Start
; DESCRIPTION:
; What the driver keeps when a hotstring file, an extension or config.toml holds
; a value that nobody can read: the start goes on, the other hotstrings load, and
; the log names what was left out.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================================
; ===============================================
; ======= 1/ A priority that is no number =======
; ===============================================
; ===============================================

global _BXS_WRONG_PRIORITIES := ["[", "[1", "{", '"\uD800"', '"\u0000"', '"5"', "'5'", "true", "5.0", "5,", "9223372036854775808", "101", "-1", "x"]

_BXS_Priorities() {
	global _BXS_WRONG_PRIORITIES
	for Raw, Expected in Map("75", 75, "7_5", 75, "0x10", 16, "+7", 7, "0", 0, " 9 ", 9)
		AssertExact("1 " . Expected, TomlTrySpelledPriority(Raw, &Priority) . " " . Priority, Raw)
	for Raw in _BXS_WRONG_PRIORITIES {
		AssertExact("0 ", TomlTrySpelledPriority(Raw, &Priority) . " " . Priority, Raw)
		AssertExact(60, _ParseEntryPriority('"a" = { output = "b", priority = ' . (Raw ~= "^[\[{]" ? '"["' : Raw == "5," ? "x" : Raw) . " }", 60), Raw)
	}
}
Test("broken start: a priority that is no number is no priority (broken-start)", _BXS_Priorities)

; The other settings of the file, and its hotstrings, stay as they are written.
_BXS_FileKept() {
	global _BXS_WRONG_PRIORITIES
	for Raw in _BXS_WRONG_PRIORITIES
		Check(Raw)
	Check(Raw) {
		Source := "[_meta]`npriority = " . Raw . "`nglyph = {`ndelay = 0.25`n[_meta.sections.near]`npriority = " . Raw . '`ndelay = 0.5`n[[near]]`n"a" = "b"`n'
		_EXP_WithFiles(Map("mine.toml", Source), Kept)
		Kept(Folder) {
			Config := ParseTomlGroupConfig("mine", Folder . "mine.toml")
			AssertExact("0.25 0.5 | ", Config.Delay . " " . Config.Sections["near"].Delay . " | " . Config.Priority . Config.Sections["near"].Priority, Raw)
			AssertExact(1, _TomlWarmFileCounts(Folder . "mine.toml")["near"])
		}
	}
}
Test("broken start: the delays and hotstrings of such a file stay (broken-start)", _BXS_FileKept)





; =====================================
; =====================================
; ======= 2/ A broken extension =======
; =====================================
; =====================================

_BXS_Start(Folder, Told) {
	Say(Module, Words, Values*) => Told.Push(StrReplace(Format(Words, Values*), Folder))
	return _HUI_With([[LoggerError, Say]], () => HotstringExtensions_Prepare(ManifestBuildFeaturesMap(), [Folder . "packs", { pack: "" }]))
}

_BXS_Extensions() {
	Good := '[[near]]`n"a" = "b"`n'
	Bound := '[extension.hotstring_bindings.rolls]`ncategory = "rolls"`nfeature_section = "hotstrings.rolls"`nsource = "common"`n'
	Files := Map("packs\bracket\manifest.toml", "", "packs\bracket\hotstrings\words.toml", "[_meta]`npriority = [`n" . Good,
		"packs\good\manifest.toml", "", "packs\good\hotstrings\words.toml", Good, "packs\good\hotstrings\worse.toml", Good,
		"packs\lost\manifest.toml", Bound, "packs\named\manifest.toml", "[extension]`nname = 5`n", "packs\named\hotstrings\words.toml", Good)
	_EXP_WithFiles(Files, Body)
	Body(Folder) {
		Told := [], Read := TOML_UnreadableFile
		Found := _EXP_WithPorts(Map(TOML_UnreadableFile, (_This, Path) => InStr(Path, "worse.toml") > 0), () => _BXS_Start(Folder, Told))
		AssertExact("bracket « bracket »`ntoml_files ext:bracket:words words 1 | near, near, 1`ngood « good »`ntoml_files ext:good:words words 1 | near, near, 1`n", _EXP_ScanText(Found), "every extension that can be read is there")
		Skipped := " is skipped, the other extensions still load: "
		AssertExact("'packs\good\hotstrings\worse.toml' cannot be read and" . Skipped . "Extension hotstring read did not commit."
			. "`n'packs\lost' cannot be read and" . Skipped . "Bound extension hotstring file is missing."
			. "`n'packs\named' cannot be read and" . Skipped . "Extension name must be a string."
			. "`n'an extension folder' cannot be read and" . Skipped . "Invalid extension pack root.", _HUI_Join(Told, "`n"), "and the log names the others")
	}
}
Test("broken start: a broken extension never stops the start (broken-start)", _BXS_Extensions)





; ================================================
; ================================================
; ======= 3/ A config.toml nobody can read =======
; ================================================
; ================================================

; A number too large refuses the file: the user is told which line to correct.
_BXS_ConfigLine() {
	Told := []
	_FMS_WithSource("wide", "[hotstrings]`nexpansion_delay = 1`nidle_reset_seconds = 99999999999999999999`n", Body)
	Body(Path) {
		Say(Module, Words, Values*) => Told.Push(Format(Words, Values*))
		_HUI_With([[LoggerError, Say]], Read)
		Read() {
			AssertExact(0, ParseConfigTomlFile(Path).Count, "nothing of it is applied")
			AssertExact(-1, ApplyBootConfigToml(ManifestBuildFeaturesMap(), Path))
			AssertFalse(ConfigFullStateCanPersist(), "and the file is never written over")
		}
	}
	for Index in [1, 2]
		AssertContains(Told[Index], "line 3: an integer is outside the signed 64-bit range", "message " . Index)
}
Test("broken start: the log names the line of config.toml to correct (broken-start)", _BXS_ConfigLine)
