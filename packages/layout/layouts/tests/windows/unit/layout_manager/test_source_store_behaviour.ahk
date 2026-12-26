; unit/layouts/layout_manager/test_source_store_behaviour.ahk

; ==============================================================================
; MODULE: Layout Source Store Behaviour Tests (Windows)
; DESCRIPTION:
; Every rule of layouts/ui/layout_manager/source_store.ahk on both of its sides:
; the shared tables it refuses to start from, the exact bounds of names, texts
; and downloads, the UTF-8 grammar byte by byte, and what is left on the disk
; when one of a save's writes fails. The disk is an in-memory one.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_LSB_Folder() => "C:\cfg\layout_sources\"

_LSB_Repeat(Character, Count) => StrReplace(Format("{:" . Count . "}", ""), " ", Character)

_LSB_Raise(Message) {
	throw Error(Message)
}

; The message of what Fn raised, "" when it returned.
_LSB_Raised(Fn) {
	try Fn.Call()
	catch Any as Err
		return Err.Message
	return ""
}

; An in-memory disk; Trace receives each effect in order, Reads each bound asked.
_LSB_Ports(Disk, Trace := 0, Reads := 0) {
	Trace := Trace ? Trace : []
	Reads := Reads ? Reads : Map()
	return Map(
		"exists", (Path) => Disk.Has(Path),
		"read", (Path, MaxBytes) => (Reads[Path] := MaxBytes, Disk.Has(Path) ? Disk[Path] : false),
		"write", (Path, Text) => (Trace.Push("write " . Path), Disk[Path] := Text),
		"delete", (Path) => (Trace.Push("delete " . Path), Disk.Delete(Path), true),
		"list", (Folder) => _LSS_ListNames(Disk, Folder))
}

; The shipped layout defaults with one field of one table changed or removed.
_LSB_Defaults(Table := "", Field := "", Value := unset) {
	global _SharedDir
	Defaults := JsonParse(FileRead(_SharedDir . "\layouts\data\defaults.json", "UTF-8"))
	if Field != "" {
		if IsSet(Value)
			Defaults[Table][Field] := Value
		else
			Defaults[Table].Delete(Field)
	}
	return Defaults
}

; The store's settings with small bounds, so both sides of each are cheap.
_LSB_Small(Overrides) {
	Defaults := _LSB_Defaults()
	for Field, Value in Overrides
		Defaults["source"][Field] := Value
	return SourceStore_Settings(Defaults)
}

_LSB_SmallStudio(Overrides) {
	Defaults := _LSB_Defaults()
	for Field, Value in Overrides
		Defaults["studio"][Field] := Value
	return StudioStore_Settings(Defaults)
}





; ===========================
; ===========================
; ======= 2/ Settings =======
; ===========================
; ===========================

_LSB_SourceTable() {
	Settings := SourceStore_Settings(_LSB_Defaults())
	for Field, Value in Map("folder", "layout_sources", "last_file", "last_source", "nav_file", "layers.toml",
			"max_file_bytes", 4194304, "max_name_length", 80, "compiled_suffix", ".compiled.json",
			"compiled_format", "compiled-layout-source", "compiled_version", 1, "max_export_suffix", 99)
		AssertEqual(Value, Settings[Field], Field)
	AssertEqual(9, Settings["export_extensions"].Count)
	AssertEqual("source_invalid_file", Settings["failures"]["invalid"])
	AssertEqual("write_failed", Settings["failures"]["write"])
	Refused(Field, Values, Message, Named := true) {
		Absent := _LSB_Raised(() => SourceStore_Settings(_LSB_Defaults("source", Field)))
		AssertTrue(Named ? Absent == Message : Absent != "", Field . " absent")
		for Value in Values {
			Defaults := _LSB_Defaults("source", Field, Value)
			AssertEqual(Message, _LSB_Raised(() => SourceStore_Settings(Defaults)), Field . " refused")
		}
	}
	for Field in ["folder", "last_file", "nav_file"]
		Refused(Field, ["", "a/b", "a\b", "a b", 5], "The source " . Field . " is not a plain name.")
	Refused("compiled_suffix", ["compiled.json", ".json", ".compiled.txt", ".Compiled.json", 5],
		"The source compiled_suffix is not a .json suffix.")
	Refused("compiled_format", ["", "Format", "-format", "a b", 5], "The source compiled_format is not a format name.")
	for Field in ["max_file_bytes", "max_name_length", "max_export_suffix", "compiled_version"] {
		Refused(Field, [0, -1, "5", 1.5], "The source " . Field . " is not a positive integer.", false)
		AssertEqual(1, SourceStore_Settings(_LSB_Defaults("source", Field, 1))[Field], Field . ": 1 is the least")
	}
	Refused("export_extensions", [[], "zip", 5], "The source export_extensions is not a list of extensions.")
	for Extension in ["ZIP", "", ".zip", "7z", 5] {
		Defaults := _LSB_Defaults("source", "export_extensions", ["klc", Extension])
		AssertEqual("The source export_extensions holds a value that is not a lowercase extension.",
			_LSB_Raised(() => SourceStore_Settings(Defaults)), String(Extension))
	}
	Refused("failures", [Map("write", "w"), "x"], "The source failures name no invalid code.")
	for Code in ["", "Write", "w-x", 5] {
		Defaults := _LSB_Defaults("source", "failures", Map("invalid", "i", "write", Code))
		AssertEqual("The source failures name no write code.", _LSB_Raised(() => SourceStore_Settings(Defaults)))
	}
	; A closure over a loop variable would see it unset: bind each value.
	for Broken in [Map("source", 5), Map(), 0]
		AssertEqual("The layout defaults have no source table.", _LSB_Raised(SourceStore_Settings.Bind(Broken)))
}
Test("layout source store behaviour: each broken field of the shared source table is named", _LSB_SourceTable)

_LSB_StudioTable() {
	Settings := StudioStore_Settings(_LSB_Defaults())
	for Field, Value in Map("folder", "layout_sources", "file", "studio_layouts.json", "id_max_length", 80,
			"max_layouts", 500, "max_layout_bytes", 1048576, "corpus_folder", "ui/layout_analysis/_generated",
			"corpus_prefix", "corpus_", "max_corpus_bytes", 8388608, "profile_file", "studio_profile.json",
			"max_profile_bytes", 262144, "workspace_file", "studio_workspace.json", "max_workspace_bytes", 8388608,
			"setup_stub_file", "ui/layout_editor/_generated/ergopti-layout-setup.exe", "max_setup_stub_bytes", 1048576)
		AssertEqual(Value, Settings[Field], Field)
	for Code, Value in Map("invalid", "studio_invalid_layout", "write", "studio_write_failed", "unreadable", "studio_unreadable",
			"corpus", "studio_corpus_unavailable", "setup_stub", "kbd_setup_stub_unavailable")
		AssertEqual(Value, Settings["failures"][Code], Code)
	Refused(Field, Values, Message, Named := true) {
		Absent := _LSB_Raised(() => StudioStore_Settings(_LSB_Defaults("studio", Field)))
		AssertTrue(Named ? Absent == Message : Absent != "", Field . " absent")
		for Value in Values {
			Defaults := _LSB_Defaults("studio", Field, Value)
			AssertEqual(Message, _LSB_Raised(() => StudioStore_Settings(Defaults)), Field . " refused")
		}
	}
	for Field in ["file", "profile_file", "workspace_file"]
		Refused(Field, ["", "a/b", "a\b", 5], "The studio folder or file is not a plain name.")
	Folder := _LSB_Defaults("source", "folder", "../x")
	AssertEqual("The studio folder or file is not a plain name.", _LSB_Raised(() => StudioStore_Settings(Folder)))
	for Field in ["id_pattern", "corpus_id_pattern"]
		Refused(Field, ["[a-z]+$", "^[a-z]+", 5], "The studio " . Field . " is not an anchored pattern.")
	Refused("corpus_folder", ["/ui", "ui/", "ui//x", "..", "UI", 5], "The studio corpus_folder is not a plain relative folder.")
	Refused("corpus_prefix", ["", "Corpus_", "a/b", 5], "The studio corpus_prefix is not a plain name.")
	Refused("setup_stub_file", ["setup.exe", "/ui/setup.exe", "ui//setup.exe", "ui/..exe", "UI/setup.exe", 5],
		"The studio setup_stub_file is not a plain relative file.")
	for Field in ["id_max_length", "max_layouts", "max_layout_bytes", "max_corpus_bytes", "max_profile_bytes",
			"max_workspace_bytes", "max_setup_stub_bytes"] {
		Refused(Field, [0, -1, "5"], "The studio " . Field . " is not a positive integer.", false)
		AssertEqual(1, StudioStore_Settings(_LSB_Defaults("studio", Field, 1))[Field], Field . ": 1 is the least")
	}
	for Code in ["invalid", "write", "unreadable", "corpus", "setup_stub"] {
		for Value in ["", "Upper", 5] {
			Defaults := _LSB_Defaults()
			Defaults["studio"]["failures"][Code] := Value
			AssertEqual("The studio failures name no " . Code . " code.", _LSB_Raised(() => StudioStore_Settings(Defaults)))
		}
	}
	for Broken in [Map("source", Map()), Map("studio", Map()), 0]
		AssertEqual("The layout defaults have no source or studio table.", _LSB_Raised(StudioStore_Settings.Bind(Broken)))
}
Test("Studio layout store behaviour: each broken field of the shared studio table is named", _LSB_StudioTable)





; =============================
; =============================
; ======= 3/ The checks =======
; =============================
; =============================

; The table of well-formed UTF-8 byte sequences (Unicode, table 3-7), each range at its edges.
_LSB_Utf8Grammar() {
	Valid := [[], [0x00], [0x7F], [0xC2, 0x80], [0xDF, 0xBF], [0xE0, 0xA0, 0x80], [0xE1, 0x80, 0x80], [0xEC, 0xBF, 0xBF],
		[0xED, 0x80, 0x80], [0xED, 0x9F, 0xBF], [0xEE, 0x80, 0x80], [0xEF, 0xBF, 0xBF], [0xF0, 0x90, 0x80, 0x80],
		[0xF1, 0x80, 0x80, 0x80], [0xF3, 0xBF, 0xBF, 0xBF], [0xF4, 0x8F, 0xBF, 0xBF], [0xC3, 0xA9, 0x41]]
	for Bytes in Valid
		AssertTrue(SourceStore_IsUtf8(_LSS_Bytes(Bytes*)), "valid sequence " . A_Index)
	Invalid := [[0x80], [0xBF], [0xC1, 0xBF], [0xC2, 0x7F], [0xC2, 0xC0], [0xC2], [0xE0, 0x9F, 0xBF], [0xE1, 0x7F, 0x80],
		[0xE1, 0x80, 0x7F], [0xE1, 0x80, 0xC0], [0xE1, 0x80], [0xED, 0xA0, 0x80], [0xEF, 0xC0, 0x80],
		[0xF0, 0x8F, 0xBF, 0xBF], [0xF0, 0x90, 0x80], [0xF1, 0x80, 0x80, 0x7F], [0xF4, 0x90, 0x80, 0x80],
		[0xF5, 0x80, 0x80, 0x80], [0xFF], [0x41, 0x80]]
	for Bytes in Invalid
		AssertFalse(SourceStore_IsUtf8(_LSS_Bytes(Bytes*)), "malformed sequence " . A_Index)
	; Only the first Length bytes count: a sequence cut by it is incomplete, garbage past it is not read.
	AssertFalse(SourceStore_IsUtf8(_LSS_Bytes(0xC3, 0xA9), 1), "cut in the middle of a character")
	AssertTrue(SourceStore_IsUtf8(_LSS_Bytes(0x41, 0xFF), 1))
	AssertTrue(SourceStore_IsUtf8(_LSS_Bytes(0xFF), 0), "no byte to read")
}
Test("layout source store behaviour: UTF-8 is accepted exactly within Unicode's byte ranges", _LSB_Utf8Grammar)

_LSB_FileRules() {
	Settings := _LSB_Small(Map("max_file_bytes", 4, "max_name_length", 10))
	Check(Name, Text) => SourceStore_Check(Settings, Map("filename", Name, "text", Text))
	AssertEqual("", Check("abcde.toml", "éé"), "ten characters, four bytes")
	AssertEqual("the file name is not a plain lowercase name", Check("abcdef.toml", "x"), "eleven characters")
	AssertEqual("the file is larger than its bound", Check("a.toml", "ééx"), "five bytes in three characters")
	for Name in ["1a.toml", "_a.toml", "a", "a.b.toml", "a-b.toml", "A.toml", "a.TOML", ".toml", 5]
		AssertEqual("the file name is not a plain lowercase name", Check(Name, "x"), String(Name))
	AssertEqual("", Check("a_1.toml", "x"))
	AssertEqual("", SourceStore_Check(SourceStore_SharedSettings(), Map("filename", "a.keylayout", "text", "x")))
	AssertEqual("the file type is not one the editor saves", Check("a.json", "x"))
	AssertEqual("the file is empty", Check("a.toml", ""))
	AssertEqual("the file is empty", Check("a.toml", 5))
	AssertEqual("the file is not UTF-8 text", Check("a.toml", Chr(0xD800)))
	AssertEqual("the save request is not a table", SourceStore_Check(Settings, "x"))
	AssertEqual("the file name is not a plain lowercase name", SourceStore_Check(Settings, Map("text", "x")))
}
Test("layout source store behaviour: a saved file is refused by the rule it breaks", _LSB_FileRules)

_LSB_DownloadRules() {
	Settings := _LSB_Small(Map("max_file_bytes", 4, "max_name_length", 10))
	Check(Name, Data) {
		Refusal := SourceStore_CheckExport(Settings, Map("filename", Name, "data", Data), &Bytes)
		if Refusal != ""
			AssertEqual(0, Bytes, "a refused download has no bytes")
		return Refusal != "" ? Refusal : "size " . Bytes.Size
	}
	AssertEqual("size 1", Check("Ab-1_c.zip", "QQ=="))
	AssertEqual("size 4", Check("a.zip", "QUJDRA=="), "the largest download")
	AssertEqual("the download is larger than its bound", Check("a.zip", "QUJDREU="), "five bytes in the same length")
	AssertEqual("the download is empty or larger than its bound", Check("a.zip", "QUJDREVGQUJD"), "refused before decoding")
	Name := "the download name is not a plain file name"
	for Bad in ["Ab-12_c.zip", ".zip", "-a.zip", "a", "a..zip", "a b.zip", "a/b.zip", "a.ZIP", 5]
		AssertEqual(Name, Check(Bad, "QQ=="), String(Bad))
	AssertEqual("the download type is not one the editor writes", Check("a.exe", "QQ=="))
	for Bad in ["", 5]
		AssertEqual("the download is empty or larger than its bound", Check("a.zip", Bad))
	for Bad in ["QQ", "QQQ", "QQ=Q", "====", "Q===", "QQ-_", "Q Q="]
		AssertEqual("the download is not base64", Check("a.zip", Bad), Bad)
	AssertEqual("the download request is not a table", SourceStore_CheckExport(Settings, "x", &Bytes))
}
Test("layout source store behaviour: a download is refused by the rule it breaks", _LSB_DownloadRules)

_LSB_FreeNames() {
	Free(Taken, MaxSuffix) {
		Asked := []
		Path := SourceStore_FreeExportPath("D:\", "a.b.zip", (Candidate) => (Asked.Push(Candidate), Taken >= Asked.Length), MaxSuffix)
		return Path . "|" . Asked.Length
	}
	AssertEqual("D:\a.b.zip|1", Free(0, 3))
	AssertEqual("D:\a.b (2).zip|2", Free(1, 3), "the suffix goes before the last extension")
	AssertEqual("D:\a.b (3).zip|3", Free(2, 3), "the last suffix")
	AssertEqual("|3", Free(3, 3), "every name taken")
}
Test("layout source store behaviour: a download tries its suffixes up to the last one", _LSB_FreeNames)

_LSB_CompiledRules() {
	Settings := _LSB_Small(Map("max_file_bytes", 4))
	Check(Compiled) => SourceStore_CheckCompiled(Settings, Compiled)
	AssertEqual("", Check(Map("keylayout", "éé")))
	AssertEqual("", Check(Map("keylayout", "k", "emulation", "éé")))
	AssertEqual("", Check(Map("refused", 1)))
	AssertEqual("the compiled form is not a table", Check("x"))
	for Bad in [0, 2, "yes"]
		AssertEqual("a refused compiled form carries refused = true alone", Check(Map("refused", Bad)))
	AssertEqual("a refused compiled form carries refused = true alone", Check(Map("refused", 1, "keylayout", "k")))
	AssertEqual("a refused compiled form carries refused = true alone", Check(Map("refused", 1, "emulation", "e")))
	for Bad in ["", 5, "ééx", Chr(0xD800)] {
		AssertEqual("the compiled keylayout is not UTF-8 text within its bound", Check(Map("keylayout", Bad)))
		AssertEqual("the compiled emulation is not UTF-8 text within its bound", Check(Map("keylayout", "k", "emulation", Bad)))
	}
	AssertEqual("the compiled keylayout is not UTF-8 text within its bound", Check(Map("emulation", "e")))
}
Test("layout source store behaviour: a compiled form is a refusal alone or texts within their bound", _LSB_CompiledRules)

_LSB_CompiledFile() {
	Settings := SourceStore_SharedSettings()
	AssertEqual("mine.compiled.json", SourceStore_CompiledName(Settings, "mine.toml"))
	Head := '{"format":"compiled-layout-source","version":1,'
	AssertEqual(Head . '"refused":true}', _SourceStore_CompiledJson(Settings, Map("refused", 1)))
	AssertEqual(Head . '"keylayout":"<k a=\"b\"/>"}', _SourceStore_CompiledJson(Settings, Map("keylayout", '<k a="b"/>')))
	AssertEqual(Head . '"keylayout":"k","emulation":"e"}', _SourceStore_CompiledJson(Settings, Map("keylayout", "k", "emulation", "e")))
	AssertTrue(SourceStore_IsSource("mine.toml"))
	AssertFalse(SourceStore_IsSource("layers.toml"), "the navigation export is no source")
	AssertFalse(SourceStore_IsSource("mine.keylayout"))
	AssertFalse(SourceStore_IsSource("mine.toml.bak"))
}
Test("layout source store behaviour: the compiled file keeps its format, version and fields in order", _LSB_CompiledFile)
