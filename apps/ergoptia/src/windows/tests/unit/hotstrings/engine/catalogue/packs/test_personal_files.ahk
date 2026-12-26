; tests/unit/hotstrings/engine/catalogue/packs/test_personal_files.ahk

; ==============================================================================
; MODULE: The User's Additional Hotstring Files
; DESCRIPTION:
; Which files of the personal folder may load, with the reason of each refusal,
; what their own settings give, what one switch or field writes, and how a file
; changed by another program meanwhile stops the writing.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../../hotstrings/engine/catalogue/personal_file_controls.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body with a personal folder holding Files (name → text, or bytes when a
; Buffer) and a configuration, and gives every catalogue back.
_PFI_With(Files, Config, Body) {
	global ScriptInformation, ConfigurationFile
	Saved := [ScriptInformation, ConfigurationFile, PersonalFileControls.owners, PersonalFileControls.inventory]
	Folder := _LCT_TempDir(), DirCreate(Folder . "files")
	try {
		for Name, Text in Files
			_PFI_Write(Folder . "files\" . Name, Text)
		if Config is String
			_PFI_Write(Folder . "config.toml", Config)
		ScriptInformation := Map("PersonalHotstringsDir", Folder . "files\", "PersonalTomlPath", Folder . "files\personal_hotstrings.toml", "MagicKey", "★")
		ConfigurationFile := Folder . "config.toml"
		PersonalFileControls.owners := Map(), PersonalFileControls.inventory := []
		return Body.Call(Folder . "files\")
	} finally {
		ScriptInformation := Saved[1], ConfigurationFile := Saved[2]
		PersonalFileControls.owners := Saved[3], PersonalFileControls.inventory := Saved[4]
		DirDelete(Folder, true)
	}
}

_PFI_Write(Path, Text) {
	File := FileOpen(Path, "w", "UTF-8-RAW")
	if Text is Buffer
		File.RawWrite(Text)
	else
		File.Write(Text)
	File.Close()
}

; Adopts the one file « a.toml » holding Text and passes its owner to Body.
_PFI_Owned(Text, Config, Body) {
	_PFI_With(Map("a.toml", Text), Config, Run)
	Run(Folder) {
		PersonalFileControls.Refresh()
		Id := PersonalFileDescribe(["a.toml"])["id"]
		AssertTrue(PersonalFileControls.owners.Has(Id), "the file is adopted")
		Body.Call(PersonalFileControls.owners[Id], Folder)
	}
}

; Runs Body while another program holds the file open for itself alone.
_PFI_Held(Path, Body) {
	Held := FileOpen(Path, "rw-rwd")
	try return Body.Call()
	finally Held.Close()
}

; Reads « id » in a configuration text as the file's own key.
_PFI_Config(Text) => StrReplace(Text, "<id>", TOML_RenderKey(PersonalFileDescribe(["a.toml"])["id"]))





; ============================
; ============================
; ======= 2/ Discovery =======
; ============================
; ============================

; A file saved in another encoding cannot be read: the log says so, and does not
; send the user looking for a mistake in its text.
_PFI_WrongEncoding() {
	Bytes := Buffer(StrPut('"x" = "?"', "UTF-8") - 1)
	StrPut('"x" = "?"', Bytes, Bytes.Size, "UTF-8")
	NumPut("UChar", 0xE9, Bytes, 7)
	_PFI_With(Map("latin.toml", Bytes), "", Body)
	Body(Folder) {
		Found := PersonalFileControls.Scan()[1]
		AssertTrue(Found["admitted"] == false && Found["exclusive"] == false)
		AssertTrue(Found["reason"] == "unreadable-source", "refused as " . Found["reason"])
	}
}
Test("personal files: a file in another encoding is reported as unreadable (personal-file-encoding)", _PFI_WrongEncoding)

_PFI_Scans() {
	Words := '[_meta]`ndelay = 1`n[[One]]`n"x" = "1"`n"y" = { output = "2", is_word = true, auto_expand = true, is_case_sensitive = true, final_result = false }`n'
		. '# note`n[_meta.sections.one]`npriority = 3`n[[two]] # last`n"z" = "3"`n'
	Files := Map("a.toml", Words, "b.toml", "", "c.toml", '[[one]]`n"x" = "bad\uD800"`n', "d.toml", '[[One]]`n"x" = "1"`n[[one]]`n"y" = "2"`n',
		"e.toml", '[[a..b]]`n"x" = "1"`n', "f.toml", Chr(0xFEFF) . '[[one]]`n"x" = "1"`n', "g.toml", "",
		"h.toml", '[[one]]`n"x" = "1"`n[_meta]`n"color" = "#112233"`n', "i.toml", '[_meta]`nx = [`n[1, 2]`n]`n', "j.toml", '[["a\q"]]`n"x" = "1"`n',
		"personal_hotstrings.toml", '[[one]]`n"x" = "1"`n')
	_PFI_With(Files, "", Body)
	Body(Folder) {
		Text := ""
		Found := _PFI_Held(Folder . "b.toml", () => PersonalFileControls.Scan())
		for Record in Found
			Text .= Record["source"]["label"] . " " . Record["admitted"] . Record["exclusive"] . " " . Record["count"] . " " . Record.Get("reason", "-") . "`n"
		AssertEqual("a 11 3 -`nb 00 0 unreadable-source`nc 00 1 malformed-source`nd 00 2 ambiguous-section-owner`ne 00 0 unaddressable-section`n"
			. "f 11 1 -`ng 11 0 -`nh 11 1 -`ni 00 0 unaddressable-section`nj 00 0 unaddressable-section`n", Text, "each file with its hotstrings, or its reason")
		AssertEqual(Folder . "a.toml", Found[1]["path"])
		AssertEqual(Folder . "a.toml", Found[1]["pack"]["Path"])
		AssertEqual(Words, Found[1]["content"])
		AssertEqual(Words, Found[1]["parsed"]["content"])
		AssertEqual(1, Found[1]["parsed"]["document"]["_meta"]["delay"])
		AssertTrue(Found[1]["parsed"]["records"].Length > 0 && Found[1]["parsed"]["physical"].Length > 0)
		AssertEqual(PersonalFileControls.Physical(Folder . "a.toml"), Found[1]["physical"])
		Turn := 0
		Raced := _EXP_WithPorts(Map(FSHandleSnapshot, (*) => Map("ok", true, "volume", 1, "index_high", 0, "index_low", ++Turn)), () => PersonalFileControls.Scan())
		AssertEqual("unreadable-source", Raced[1]["reason"], "a file replaced while it was read is refused")
	}
}
Test("personal files: each file of the folder is admitted or refused with its reason (personal-files)", _PFI_Scans)

_PFI_Aliases() {
	_PFI_With(Map("a.toml", '[[one]]`n"x" = "1"`n', "personal_hotstrings.toml", '[[one]]`n"x" = "1"`n'), "", Body)
	Body(Folder) {
		global ScriptInformation
		AssertTrue(DllCall("kernel32\CreateHardLinkW", "Str", Folder . "b.toml", "Str", Folder . "personal_hotstrings.toml", "Ptr", 0, "Int"))
		Reasons() {
			Text := ""
			for Record in PersonalFileControls.Scan()
				Text .= Record["source"]["label"] . " " . Record.Get("reason", "-") . "; "
			return Text
		}
		AssertEqual("a -; b physical-alias; ", Reasons(), "another name of the main file loads nothing twice")
		ScriptInformation["PersonalTomlPath"] := Folder . "gone.toml"
		AssertEqual("a -; b -; ", Reasons(), "a main file not written yet reserves nothing")
		ScriptInformation.Delete("PersonalTomlPath")
		AssertEqual("a -; b -; ", Reasons())
	}
}
Test("personal files: a second name of the main file is refused (personal-files)", _PFI_Aliases)

_PFI_Identity() {
	Closed := 0
	Identify(Snapshot, Handle := { Handle: 5, Close: (*) => Closed += 1 }) => _EXP_Answer(() => _EXP_WithPorts(
		Map(FSOpenReadStrict, (*) => Handle, FSHandleSnapshot, (_This, Native) => Native == 5 ? Snapshot : 0), () => PersonalFileControls.Physical("a")))
	AssertEqual("7:8:9", Identify(Map("ok", true, "volume", 7, "index_high", 8, "index_low", 9)))
	AssertEqual("Error: The personal hotstring file identity is unavailable.", Identify(Map("ok", false)))
	AssertEqual("Error: The personal hotstring file identity is unavailable.", Identify(Map()))
	AssertEqual(3, Closed, "the file is let go each time")
	AssertEqual("Error: The personal hotstring file is unreadable.", Identify(Map(), 0))
	AssertEqual("[a] é", PersonalFileControls.ParseContent(Chr(0xFEFF) . "[a] é"))
	AssertEqual("[a] é", PersonalFileControls.ParseContent("[a] é"))
	for Raw, Name in Map(" One ", "one", '"A.b"', "a.b", " A . b ", "a . b", "A.B", "a.b")
		AssertTrue(PersonalFileControls.SectionName(Raw) == Name, "section « " . Raw . " » is « " . PersonalFileControls.SectionName(Raw) . " »")
	for Header, Metadata in Map("_meta", 1, "_META", 1, "_meta.sections.a", 1, "_metal", 0, "a._meta", 0, "a..b", 0, '_meta."a\q"', 0)
		AssertEqual(Metadata, _PersonalFileMetadataHeader(Header), "table " . Header)
}
Test("personal files: a file is known by its place on the disk (personal-files)", _PFI_Identity)





; ================================
; ================================
; ======= 3/ Adopted files =======
; ================================
; ================================

_PFI_Loads() {
	Files := Map("a.toml", '[[one]]`n"x" = "1"`n"y" = "2"`n[[Two]]`n"z" = "3"`n[[one]]`n"w" = "4"`n', "b.toml", "", "c.toml", '"lost" = "0"`n[[one]]`n"x" = "1"`n')
	_PFI_With(Files, _PFI_Config("[hotstrings.modules.<id>]`ntwo = false`n"), Body)
	Body(Folder) {
		global ConfigurationFile
		Loaded := [], Warned := []
		_EXP_WithPorts(Map(LoadExtTomlFile, (_This, Args*) => Loaded.Push(Args), LoggerWarn, (_This, Tag, Line, Values*) => Warned.Push(Format(Line, Values*))),
			() => _PFI_Held(Folder . "b.toml", () => PersonalFileControls.Register()))
		Owner := PersonalFileControls.ForPath(Folder . "A.toml")
		AssertEqual(2, Loaded.Length)
		AssertTrue(Loaded[1][5] == Owner && Loaded[1][3] == "" && Loaded[1][4]["id"] == Owner.id)
		AssertEqual(Folder . "a.toml a", Loaded[1][1] . " " . Loaded[1][2])
		AssertEqual(1, Warned.Length)
		AssertContains(Warned[1], "b.toml' is not loaded (unreadable-source)")
		AssertEqual(Folder . "a.toml", PersonalFileControls.Path(Owner.id))
		AssertEqual("", PersonalFileControls.Path("other"))
		AssertEqual(0, PersonalFileControls.ForPath(Folder . "b.toml"))
		AssertEqual(4, PersonalFileControls.ActiveCount(), "the section switched off is not counted")
		AssertTrue(PersonalFileControls.ActiveOwner(Map("owner", Owner.id)) == Owner)
		AssertEqual(0, PersonalFileControls.ActiveOwner(Map("owner", "other")))
		Previewed := []
		_EXP_WithPorts(Map(_RegisterExtPackTriggers, (_This, Args*) => Previewed.Push(Args)), () => PersonalFileControls.BuildPreview("index", "set"))
		AssertEqual(2, Previewed.Length)
		AssertEqual(Folder . "a.toml a index set ", Previewed[1][1] . " " . Previewed[1][2] . " " . Previewed[1][3] . " " . Previewed[1][4] . " " . Previewed[1][5])
		AssertTrue(Previewed[1][7] == Owner && Previewed[1][6]["id"] == Owner.id)
		AssertEqual("1 1 0", PersonalFileControls.IsCurrent(Owner) . " " . Owner.Authorize(Folder . "a.toml", Owner.source) . " " . PersonalFileControls.IsCurrent(0))
		AssertEqual(0, Owner.Authorize(Folder . "A.toml", Owner.source))
		AssertEqual(0, Owner.Authorize(Folder . "a.toml", PersonalFileDescribe(["c.toml"])))
		AssertEqual(0, Owner.Authorize(Folder . "a.toml", 0))
		PersonalFileControls.Refresh()
		AssertEqual("0 0 0", PersonalFileControls.IsCurrent(Owner) . " " . Owner.Enabled("one") . " " . Owner.Authorize(Folder . "a.toml", Owner.source),
			"an owner read before is no longer trusted")
		FileDelete(ConfigurationFile)
		PersonalFileControls.Refresh()
		AssertEqual(5, PersonalFileControls.ActiveCount(), "without a configuration every section is on")
		_PFI_Write(ConfigurationFile, Buffer(3, 0xFF))
		AssertEqual("Error: The personal-file activation configuration is unreadable.", _EXP_Answer(() => PersonalFileControls.Refresh()))
	}
}
Test("personal files: only adopted files load and count (personal-files)", _PFI_Loads)

_PFI_Gates() {
	Source := '[[one]]`n"x" = "1"`n[[two]]`n"y" = "2"`n[_meta]`nx = 1`n'
	Off := _PFI_Config("[hotstrings.groups]`n<id> = false`n[hotstrings.modules.<id>]`ntwo = false`none = true`n")
	_PFI_Owned(Source, Off, (Owner, _) => AssertEqual("0 0 1 0 0", Owner.Enabled("") . " " . Owner.Enabled("one") . " " . Owner.Selected("one") . " "
		. Owner.Selected("two") . " " . Owner.ActiveCount(), "a file switched off keeps its sections' choices"))
	_PFI_Owned(Source, _PFI_Config("[hotstrings]`ngroups = 5`nmodules = 5`n"), (Owner, _) => AssertEqual("1 1 2 2", Owner.Enabled("") . " " . Owner.Enabled("two")
		. " " . Owner.ActiveCount() . " " . Owner.sectionNames.Count, "a file starts switched on"))
	_PFI_Owned(Source, "", Gate)
	Gate(Owner, _) {
		for Row in [[TOML_Bool(true), 1], [TOML_Bool(false), 0], [1, 0], ["true", 0]]
			AssertEqual(Row[2], Owner.Gate(Map("k", Row[1]), "k"), "only a yes is a yes " . A_Index)
		AssertEqual(1, Owner.Gate(Map(), "k"))
	}
}
Test("personal files: the file and its sections have separate switches (personal-files)", _PFI_Gates)

_PFI_Changed() {
	_PFI_Owned('[[one]]`n"x" = "1"`n', "", Body)
	Body(Owner, Folder) {
		Record := PersonalFileControls.inventory[1]
		Adopt(Field, Value) {
			Changed := Record.Clone(), Changed[Field] := Value
			return _EXP_Answer(() => PersonalFileAdoptedOwner(Changed, Map()))
		}
		AssertTrue(Adopt("reason", "") is PersonalFileAdoptedOwner)
		Unreadable := "Error: The adopted personal source is unreadable."
		AssertEqual(Unreadable, Adopt("content", "other")), AssertEqual(Unreadable, Adopt("physical", "1:2:3"))
		Unparsed := Record.Clone(), Unparsed.Delete("parsed")
		Missing := "Error: The adopted personal source has no parse of its admitted content."
		AssertEqual(Missing, _EXP_Answer(() => PersonalFileAdoptedOwner(Unparsed, Map())))
		AssertEqual(Missing, Adopt("parsed", Map("content", "other")))
		AssertEqual("", Owner.Recheck())
		Stale := "Error: The personal hotstring source changed before scoped publication."
		AssertTrue(DllCall("kernel32\CreateHardLinkW", "Str", Folder . "b.toml", "Str", Folder . "a.toml", "Ptr", 0, "Int"))
		AssertEqual(Stale, _EXP_Answer(() => Owner.Recheck()), "the same file now has two names")
		FileDelete(Folder . "b.toml")
		AssertEqual("", Owner.Recheck())
		FileMove(Folder . "a.toml", Folder . "a.old"), FileCopy(Folder . "a.old", Folder . "a.toml")
		AssertEqual(Stale, _EXP_Answer(() => Owner.Recheck()), "another file with the same text took its place")
		FileMove(Folder . "a.old", Folder . "a.toml", true)
		AssertEqual("", Owner.Recheck())
		_PFI_Write(Folder . "a.toml", '[[one]]`n"x" = "2"`n')
		AssertEqual(Stale, _EXP_Answer(() => Owner.Recheck()), "the file changed since the menu was drawn")
		_PFI_Write(Folder . "a.toml", Buffer(3, 0xFF))
		AssertEqual(Stale, _EXP_Answer(() => Owner.Recheck()))
		PersonalFileControls.owners := Map()
		AssertEqual("Error: The personal hotstring owner is stale.", _EXP_Answer(() => Owner.Recheck()))
	}
}
Test("personal files: a file changed meanwhile is never overwritten (personal-files)", _PFI_Changed)
