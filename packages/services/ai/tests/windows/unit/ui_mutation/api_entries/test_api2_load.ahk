; tests/unit/ai/ui_mutation/test_api2_load.ahk

; ==============================================================================
; MODULE: API Entries Loading Tests
; DESCRIPTION:
; How api_entries.json becomes the live list: where the file is, which rows are
; accepted, the exact reason a file is refused, which entry is active afterwards,
; and that a refused or absent file changes nothing.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Path and fields =======
; ==================================
; ==================================

_AP2L_Path() {
	AP2_Run(Body)
	Body(World) {
		global ConfigurationFile
		ConfigurationFile := "C:\private\folder\config.toml"
		AssertEqual("C:\private\folder\api_entries.json", _LLM_Menu_ApiEntriesPath())
		ConfigurationFile := ""
		AssertEqual("", _LLM_Menu_ApiEntriesPath(), "an empty configuration path")
		ConfigurationFile := unset
		AssertEqual("", _LLM_Menu_ApiEntriesPath(), "no configuration path yet")
	}
}
Test("api2 load: api_entries.json lies beside the configuration", _AP2L_Path)

global AP2L_FIELDS := ["Id", "Name", "Provider", "BaseUrl", "Token", "Model"]

_AP2L_FieldsAreSafe() {
	global AP2L_FIELDS
	AssertEqual(true, _LLM_Menu_ApiEntryFieldsAreSafe(AP2_Entry("a", Map("Extra", 5))), "six text fields")
	AssertEqual(false, _LLM_Menu_ApiEntryFieldsAreSafe("entry"), "no map")
	for Field in AP2L_FIELDS {
		Missing := AP2_Entry()
		Missing.Delete(Field)
		AssertEqual(false, _LLM_Menu_ApiEntryFieldsAreSafe(Missing), "without " . Field)
		AssertEqual(false, _LLM_Menu_ApiEntryFieldsAreSafe(AP2_Entry("a", Map(Field, 5))), "a number in " . Field)
		AssertEqual(false, _LLM_Menu_ApiEntryFieldsAreSafe(AP2_Entry("a", Map(Field, "a`tb"))),
			"a control character in " . Field)
	}
}
Test("api2 load: an entry needs its six fields as plain text", _AP2L_FieldsAreSafe)





; ==========================
; ==========================
; ======= 2/ Parsing =======
; ==========================
; ==========================

; One JSON row, with some fields replaced by raw JSON values or left out ("").
_AP2L_Row(Id, Set := 0) {
	global AP2L_FIELDS
	Text := ""
	for Field in AP2L_FIELDS {
		Value := '"' . AP2_Entry(Id)[Field] . '"'
		if Set is Map && Set.Has(Field)
			Value := Set[Field]
		if Value != ""
			Text .= (Text == "" ? "" : ",") . '"' . Field . '":' . Value
	}
	return "{" . Text . "}"
}

_AP2L_Parse(Raw) {
	return _LLM_Menu_ParseAndValidateApiEntries(Raw, AP2_Providers(), (Token) => "clear " . Token)
}

_AP2L_RefusalReasons() {
	global AP2L_FIELDS
	Good := _AP2L_Row("a")
	Cases := [
		["{}", "the top-level value is not an array"],
		["[5]", "entry 1 is not an object"],
		["[" . Good . ",[]]", "entry 2 is not an object"],
		["[" . Good . "," . _AP2L_Row("b", Map("Id", '" "')) . "]", "entry 2 has an empty Id"],
		["[" . Good . "," . Good . "]", "duplicate API entry id 'a'"],
		["[" . _AP2L_Row("b", Map("Provider", '" "')) . "]", "entry 1 has an empty provider"],
		["[" . _AP2L_Row("a", Map("Provider", '"gone"')) . "," . Good . "]", "duplicate API entry id 'a'"],
		["[" . Good . "," . _AP2L_Row("a", Map("Provider", '"gone"')) . "]", "duplicate API entry id 'a'"]
	]
	for Field in AP2L_FIELDS {
		Cases.Push(["[" . Good . "," . _AP2L_Row("b", Map(Field, "")) . "]",
			"entry 2 has a missing or non-string " . Field . " field"])
		Cases.Push(["[" . _AP2L_Row("b", Map(Field, "5")) . "]",
			"entry 1 has a missing or non-string " . Field . " field"])
		Cases.Push(["[" . _AP2L_Row("b", Map(Field, '"a\tb"')) . "]", "entry 1 has a control character in " . Field])
	}
	for Sample in Cases {
		Result := _AP2L_Parse(Sample[1])
		AssertEqual(false, Result["ok"], Sample[2])
		AssertEqual(Sample[2], Result["reason"])
	}
	Broken := _AP2L_Parse("[")
	AssertEqual(false, Broken["ok"])
	try JsonParse("[")
	catch as Err
		AssertEqual("invalid JSON: " . Err.Message, Broken["reason"], "the parser's own words are kept")
	Unlisted := _LLM_Menu_ParseAndValidateApiEntries("[]", "none")
	AssertEqual(false, Unlisted["ok"])
	AssertEqual("the provider catalogue is unavailable", Unlisted["reason"])
}
Test("api2 load: a refused file names its first fault", _AP2L_RefusalReasons)

_AP2L_DecryptionRefusals() {
	for Sample in [
		[Throwing, "entry 2 token decryption failed: locked"],
		[(*) => false, "entry 2 token decryption returned a non-string value"],
		[(*) => "a`nb", "entry 2 has a control character in decrypted Token"]
	] {
		Result := _LLM_Menu_ParseAndValidateApiEntries("[" . _AP2L_Row("a") . "," . _AP2L_Row("b") . "]",
			AP2_Providers(), Second.Bind(Sample[1]))
		AssertEqual(false, Result["ok"], Sample[2])
		AssertEqual(Sample[2], Result["reason"])
	}
	Second(Fn, Token) {
		return Token == "token-b" ? Fn.Call(Token) : Token
	}
	Throwing(*) {
		throw Error("locked")
	}
}
Test("api2 load: a token that cannot be read refuses the file", _AP2L_DecryptionRefusals)

_AP2L_AcceptedRows() {
	Result := _AP2L_Parse("[" . _AP2L_Row("a", Map("Extra", "1")) . ","
		. _AP2L_Row("old", Map("Provider", '"gone"')) . "," . _AP2L_Row("A", Map("Token", '""')) . "]")
	AssertEqual(true, Result["ok"], Result["reason"])
	AssertEqual("", Result["reason"])
	AssertEqual(2, Result["entries"].Length, "ids differ by letter case")
	AP2_AssertMap(AP2_Entry("a", Map("Token", "clear token-a")), Result["entries"][1], "a row with its token read")
	AP2_AssertMap(AP2_Entry("A", Map("Token", "clear ")), Result["entries"][2], "a row without token")
	AssertEqual(1, Result["retired"].Length)
	AP2_AssertMap(AP2_Entry("old", Map("Provider", "gone")), Result["retired"][1], "an unlisted provider's row, as stored")
	Empty := _AP2L_Parse("[]")
	AssertEqual(true, Empty["ok"])
	AssertEqual(0, Empty["entries"].Length + Empty["retired"].Length)
}
Test("api2 load: accepted rows are read, unlisted providers' rows are kept as stored", _AP2L_AcceptedRows)

_AP2L_ParserDefaults() {
	AP2_Run(Body)
	Body(World) {
		global LLM_API_PROVIDERS
		LLM_API_PROVIDERS := Map("private", Map())
		Envelope := _LMT_StableEncryptToken("sealed secret")
		Result := _LLM_Menu_ParseAndValidateApiEntries("[" . _AP2L_Row("a", Map("Provider", '"private"',
			"Token", '"' . Envelope . '"')) . "," . _AP2L_Row("b") . "]")
		AssertEqual(true, Result["ok"], Result["reason"])
		AssertEqual(1, Result["entries"].Length, "the live catalogue decides which provider is listed")
		AssertEqual("sealed secret", Result["entries"][1]["Token"], "the stored key is decrypted")
		AssertEqual("b", Result["retired"][1]["Id"])
	}
}
Test("api2 load: the parser reads the live catalogue and decrypts stored keys", _AP2L_ParserDefaults)





; ==========================
; ==========================
; ======= 3/ Reports =======
; ==========================
; ==========================

_AP2L_FailureReport() {
	AP2_Run(Body)
	Body(World) {
		Heard := []
		AssertEqual(false, _LLM_Menu_ReportApiEntriesLoadFailure("broken", (Reason) => Heard.Push(Reason)))
		AP2_AssertList(["broken"], Heard, "the reporter hears the reason")
		AssertEqual(0, World.Lines.Length, "in place of the log")
		AssertEqual(false, _LLM_Menu_ReportApiEntriesLoadFailure("broken", Refuse))
		AssertEqual(false, _LLM_Menu_ReportApiEntriesLoadFailure("broken"))
		AP2_AssertList(["ERROR API-entry load reporter failed: deaf.", "ERROR Rejected api_entries.json: broken."],
			World.Lines, "the log")
	}
	Refuse(*) {
		throw Error("deaf")
	}
}
Test("api2 load: a refused file is reported once, to the reporter or the log", _AP2L_FailureReport)

_AP2L_RetiredReport() {
	AP2_Run(Body)
	Body(World) {
		Path := "C:\private\" . A_TickCount . "\api_entries.json"
		Expected := []
		for Id in ["one", "two"]
			Expected.Push("Outdated entry 'entries[id=" . Id . "]' in '" . Path . "' ignored (this build no longer "
				. "lists its provider 'gone'; the entry is not usable and is written back unchanged); the config "
				. "cleanup only covers config.toml, so fix or delete it in that file.")
		Rows := [Map("Id", "one", "Provider", "gone"), Map("Id", "two", "Provider", "gone")]
		_LLM_Menu_ReportRetiredApiEntries(Path, Rows)
		AP2_AssertList(["WARNING " . Expected[1], "WARNING " . Expected[2]], World.Lines, "the log")
		Heard := []
		_LLM_Menu_ReportRetiredApiEntries(Path . "2", [Rows[1]], (Message, Args*) => Heard.Push(Format(Message, Args*)))
		AP2_AssertList([StrReplace(Expected[1], Path, Path . "2")], Heard, "the given sink")
		AssertEqual(2, World.Lines.Length, "in place of the log")
	}
}
Test("api2 load: each unlisted provider's row is warned about by name", _AP2L_RetiredReport)





; ===============================
; ===============================
; ======= 4/ Active entry =======
; ===============================
; ===============================

_AP2L_ResolveActive() {
	Two := [AP2_Entry("a"), AP2_Entry("b")]
	for Sample in [[Two, "b", "b"], [Two, "a", "a"], [Two, "B", "a"], [Two, "gone", "a"], [Two, "", "a"],
			[[AP2_Entry("only")], "", "only"], [[], "gone", ""], [[], "", ""]]
		AssertEqual(Sample[3], _LLM_Menu_ResolveApiEntryId(Sample[1], Sample[2]), "case " . A_Index)
	for Sample in [[Map(), "a"], [Two, 5]] {
		Refusal := 0
		try _LLM_Menu_ResolveApiEntryId(Sample[1], Sample[2])
		catch as Err
			Refusal := Err
		AssertTrue(Refusal is TypeError, "refusal " . A_Index)
		AssertEqual("API selection requires validated entries and a String id.", Refusal.Message)
	}
}
Test("api2 load: the requested entry stays active, else the first", _AP2L_ResolveActive)





; ==========================
; ==========================
; ======= 5/ Loading =======
; ==========================
; ==========================

; A menu state that records whether its writes could be interrupted.
class _AP2L_WatchedMenu extends Map {
	Interruptible := 0
	__Item[Key] {
		get => super[Key]
		set {
			if !A_IsCritical
				this.Interruptible += 1
			super[Key] := Value
		}
	}
}

; Runs Body(World, Path) with api_entries.json holding Raw, or absent when "".
_AP2L_WithFile(Raw, Body) {
	AP2_WithFolder((Dir) => AP2_Run(Wired.Bind(Dir)))
	Wired(Dir, World) {
		global ConfigurationFile
		ConfigurationFile := Dir . "\config.toml"
		if Raw != ""
			AssertEqual(1, FSWriteCreateDurable(Dir . "\api_entries.json", Raw), "the stored file")
		Body.Call(World, Dir . "\api_entries.json")
	}
}

_AP2L_AssertUnchanged(Entries, Name) {
	global _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration
	AssertEqual(Entries, _LLM_Menu["api_entries"], Name . " keeps the live entries")
	AssertEqual("prod", _LLM_Menu["api_entry_id"], Name . " keeps the active entry")
	AssertFalse(_LLM_Menu.Has("api_entries_retired"), Name . " adds no kept row")
	AssertEqual(9, _LLM_Menu_ApiPrivateAuthorityGeneration, Name . " withdraws no receipt")
}

_AP2L_AbsentFile() {
	_AP2L_WithFile("", Body)
	Body(World, Path) {
		global _LLM_Menu, ConfigurationFile
		Entries := _LLM_Menu["api_entries"], Reads := [], Reports := []
		AssertEqual(true, _LLM_Menu_LoadApiEntries((File) => Reads.Push(File), (Reason) => Reports.Push(Reason)))
		ConfigurationFile := ""
		AssertEqual(true, _LLM_Menu_LoadApiEntries((File) => Reads.Push(File), (Reason) => Reports.Push(Reason)))
		AssertEqual(0, Reads.Length + Reports.Length, "nothing is read or reported")
		_AP2L_AssertUnchanged(Entries, "an absent file")
	}
}
Test("api2 load: an absent file is a normal first run", _AP2L_AbsentFile)

_AP2L_RefusedFile() {
	_AP2L_WithFile("{}", Body)
	Body(World, Path) {
		global _LLM_Menu
		Entries := _LLM_Menu["api_entries"], Reports := []
		AssertEqual(false, _LLM_Menu_LoadApiEntries(Refuse, (Reason) => Reports.Push(Reason)))
		AssertEqual(false, _LLM_Menu_LoadApiEntries(0, (Reason) => Reports.Push(Reason)))
		AP2_AssertList(["the file could not be read: denied", "the top-level value is not an array"], Reports, "the reasons")
		_AP2L_AssertUnchanged(Entries, "a refused file")
		AssertEqual("{}", FSReadUtf8Exact(Path), "and the file is kept")
	}
	Refuse(*) {
		throw Error("denied")
	}
}
Test("api2 load: an unreadable or invalid file changes nothing", _AP2L_RefusedFile)

_AP2L_LoadsTheFile() {
	Raw := "[" . _AP2L_Row("a", Map("Name", '"Clé"')) . "," . _AP2L_Row("prod") . ","
		. _AP2L_Row("old", Map("Provider", '"gone"')) . "]"
	_AP2L_WithFile(Raw, Body)
	Body(World, Path) {
		global _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration
		for Level in [0, 1] {
			_LLM_Menu := _AP2L_WatchedMenu("api_entry_id", "prod")
			Critical(Level ? "On" : "Off")
			Before := A_IsCritical
			Loaded := _LLM_Menu_LoadApiEntries()
			After := A_IsCritical
			Critical("Off")
			AssertEqual(true, Loaded)
			AssertEqual(Before, After, "the caller's interruptibility is put back")
			AssertEqual(0, _LLM_Menu.Interruptible, "the list, its kept rows and its selection change together")
			AssertEqual(9 + A_Index, _LLM_Menu_ApiPrivateAuthorityGeneration, "each load is a new authority")
		}
		AssertEqual(2, _LLM_Menu["api_entries"].Length)
		AP2_AssertMap(AP2_Entry("a", Map("Name", "Clé")), _LLM_Menu["api_entries"][1], "the first row, read as UTF-8")
		AP2_AssertMap(AP2_Entry(), _LLM_Menu["api_entries"][2], "the second row")
		AP2_AssertMap(AP2_Entry("old", Map("Provider", "gone")), _LLM_Menu["api_entries_retired"][1], "the kept row")
		AssertEqual("prod", _LLM_Menu["api_entry_id"], "the active entry stays")
		AssertEqual(1, World.Lines.Length, "the kept row is warned about once")
		AssertContains(World.Lines[1], "'entries[id=old]' in '" . Path . "'")
		_LLM_Menu.Delete("api_entry_id")
		AssertEqual(true, _LLM_Menu_LoadApiEntries())
		AssertEqual("a", _LLM_Menu["api_entry_id"], "without a selection the first entry is active")
	}
}
Test("api2 load: a valid file becomes the live list in one step", _AP2L_LoadsTheFile)

_AP2L_InjectedPorts() {
	_AP2L_WithFile("[]", Body)
	Body(World, Path) {
		global _LLM_Menu
		Reads := []
		AssertEqual(true, _LLM_Menu_LoadApiEntries(Read, 0, (Token) => "clear " . Token, Map("private", Map())))
		AP2_AssertList([Path], Reads, "the reader is given the path")
		AssertEqual(1, _LLM_Menu["api_entries"].Length, "the given catalogue decides")
		AssertEqual("clear token-a", _LLM_Menu["api_entries"][1]["Token"], "the given decryptor reads the key")
		AssertEqual("b", _LLM_Menu["api_entries_retired"][1]["Id"])
		Read(File) {
			Reads.Push(File)
			return "[" . _AP2L_Row("a", Map("Provider", '"private"')) . "," . _AP2L_Row("b") . "]"
		}
	}
}
Test("api2 load: given ports replace the file, the catalogue and the decryptor", _AP2L_InjectedPorts)
