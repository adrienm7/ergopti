; tests/unit/hotstrings/engine/personal/saving/test_receipts.ahk

; ==============================================================================
; MODULE: What A Save Relies On
; DESCRIPTION:
; Before a personal file is replaced, the driver asks what the file was, who
; holds it and whether the model is whole. An answer that is not certain is no.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ The file as it was =======
; =====================================
; =====================================

; What is known of a file: « admitted present size place configured ».
_POW_Known(Path) {
	Image := _PersonalInfoReadWriteSource(Path)
	Place(Key) => Image[Key] == "" ? "-" : Image[Key] == _ConfigWriteLeaseKey(PersonalInfoTomlPath()) ? "chosen" : "other"
	return _HUI_Join([Image["admitted"], Image["present"], Image["bytes"].Size, Place("target_key"), Place("configured_key")], " ")
}

_POW_Files() {
	Body(Path, Logged) {
		AssertExact("1 1 6 chosen chosen", _POW_Known(Path))
		AssertExact("1 0 0 other chosen", _POW_Known(Path . "x"), "no such file")
		for Wrong in ["", 3]
			AssertExact("0 0 0 - -", _POW_Known(Wrong), "no path, nothing is noted")
		AssertExact("0 0 0 chosen chosen", _PFI_Held(Path, () => _POW_Known(Path)), "held by another program")
		Image := _HUI_With([[FSReadBytesStrict, (*) => "text"]], () => _PersonalInfoReadWriteSource(Path))
		AssertTrue(Image["admitted"] == false && Image["present"] == false, "what came is not its bytes")
	}
	_PIF_With("[info]", Body)
}
Test("information consent: what is known of a file is certain or nothing (personal-save-receipts)", _POW_Files)

_POW_Receipts() {
	Body(Path, Logged) {
		Missing := _PersonalInfoReadWriteSource(Path . "x")
		AssertTrue(_PersonalInfoEditorReceiptValid(Missing) == true, "a window may open on no file")
		for Key in ["target_key", "configured_key"] {
			Nameless := Missing.Clone(), Nameless[Key] := ""
			AssertTrue(_PersonalInfoEditorReceiptValid(Nameless) == false, "no " . Key)
		}
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path)
		Source := _PersonalInfoReadWriteSource(Path)
		AssertTrue(_PersonalInfoWriteSourceCurrent(Source, Lease, Path) == true)
		ScriptInformation["PersonalInfoTomlPath"] := "", Source["configured_key"] := ""
		AssertTrue(_PersonalInfoWriteSourceCurrent(Source, Lease, Path) == false, "no place is chosen")
		_PersonalTomlWriteLeaseRelease(Lease)
	}
	_PIF_With("[info]", Body)
}
Test("information consent: a save needs a file and a place that have a name (personal-save-receipts)", _POW_Receipts)

_POW_WindowOfAnotherFile() {
	Body(Path, Logged) {
		global _ReadPersonalInfoTomlCache
		ReadPersonalInfoToml(Path)
		Source(File) => _EXP_Answer(() => _PersonalInfoCaptureEditorSource(File)["source"])
		AssertTrue(Source(Path) is Map)
		AssertExact("0", String(Source(Path . "x")), "what was read is another file's")
		_ReadPersonalInfoTomlCache["source"]["path"] := []
		AssertExact("0", String(Source(Path)), "or nobody knows whose")
	}
	_PIF_With("[info]`ncity = 'Lyon'", Body)
}
Test("information consent: a window knows only the file it was read from (personal-save-receipts)", _POW_WindowOfAnotherFile)

_POW_WindowNames() {
	Body(Path, Logged) {
		ReadPersonalInfoToml(Path)
		Owner := _PersonalInfoCaptureEditorSource(Path)
		AssertTrue(_PersonalInfoEditorSourceCurrent(Owner, Path) == true)
		Owner["web_epoch"] := 0.0
		AssertTrue(_PersonalInfoEditorSourceCurrent(Owner, Path) == false, "the number of a window is whole")
		Owner["web_epoch"] := 0
		; A file named « 3 » is not the number 3.
		Owner["path"] := "3", Owner["source"]["target_key"] := _ConfigWriteLeaseKey("3")
		AssertTrue(_PersonalInfoEditorSourceCurrent(Owner, "3") == true)
		AssertTrue(_PersonalInfoEditorSourceCurrent(Owner, 3) == false)
		Owner["path"] := 3
		AssertTrue(_PersonalInfoEditorSourceCurrent(Owner, "3") == false)
	}
	_PIF_With("[info]`ncity = 'Lyon'", Body)
}
Test("information consent: a window and its file are told by exact names (personal-save-receipts)", _POW_WindowNames)

; Spaces and line ends around a value do not change what it is.
_POW_Texts() {
	Answer(Raw) => String(_EXP_Answer(() => _PersonalInfoStringLiteral(Raw)))
	Q := Chr(34)
	for Raw in [Q . "a" . Q, "'a'", "`r`n 'a'`t`r`n", "`n" . Q . "a" . Q . "`n", Q . Q . Q . "a" . Q . Q . Q, "'''a'''"]
		AssertExact("1", Answer(Raw), Raw)
	for Raw in ["3", "true", "a", "", 3, 0, [], Map()]
		AssertExact("0", Answer(Raw), "not a text, case " . A_Index)
}
Test("personal information: which values of the file are texts (personal-save-receipts)", _POW_Texts)





; ===============================
; ===============================
; ======= 2/ Who holds it =======
; ===============================
; ===============================

; The file's holder says what it does, so that a lasting one can be named.
_POW_Holders() {
	Seen := []
	Note(Path) => Seen.Push(_ConfigWriteLeaseCurrent(Path).kind)
	Hotstrings(Path, Logged) {
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path)
		Note(Path), _PersonalTomlWriteLeaseRelease(Lease)
		Written := (Stage, Text) => (Note(Path), FSWriteDurable(Stage, Text))
		AssertTrue(WritePersonalToml(_PRS_Model(), Written) == true)
		AssertTrue(_PersonalTomlCommitPatch(Path, (Text) => (Note(Path), Text)) == true)
	}
	_PRS_WithFile("[[a]]", Hotstrings)
	Information(Path, Logged) => AssertTrue(PersonalInfoCommitValues(Path, Map("city", "Nice"), (Stage, Text) => (Note(Path), FSWriteDurable(Stage, Text))) == true)
	_PIF_With("[info]", Information)
	AssertExact("personal-toml-writer personal-toml-writer personal-toml-metadata-patch personal-toml-personal-info-editor", _JoinParts(Seen))
}
Test("personal write: the holder of a file says what it does (personal-save-receipts)", _POW_Holders)





; ================================
; ================================
; ======= 3/ A whole model =======
; ================================
; ================================

; Sections that name « a » twice, as a list built from two sources may.
_POW_TwiceNamed() {
	Sections := Map("a", Map())
	Twice(This, Count) {
		Left := 2
		Next(&Key, &Value) {
			Key := "a", Value := Map()
			return Left-- > 0
		}
		return Next
	}
	Sections.DefineProp("__Enum", { Call: Twice })
	return Sections
}

_POW_Refusals() {
	Of(Sections, Order) => Map("sections", Sections, "sections_order", Order)
	One := Map("a", Map())
	for Row in [["not a model", "candidate data is not a Map"], [Map(), "candidate sections is not a Map"],
		[Map("sections", One), "candidate sections_order is not an Array"],
		[Of(Map("A b", Map()), []), "candidate sections contains an invalid identifier; expected lowercase letters, digits, and underscores"],
		[Of(Map("a", 3), []), "candidate section 'a' is not a Map"],
		[Of(_POW_TwiceNamed(), []), "candidate sections contains case-equivalent keys for 'a'"],
		[Of(One, [""]), "candidate sections_order contains a non-string or empty name"],
		[Of(One, ["b"]), "candidate sections_order references missing section 'b'"]] {
		Order := _PersonalTomlCanonicalSectionOrder(Row[1], &Detail)
		AssertExact(Row[2], Detail)
		AssertTrue(Order is Integer && Order == 0, "a refusal is no order: " . Detail)
	}
}
Test("personal save: a model that is not whole has no order (personal-save-receipts)", _POW_Refusals)

; Several reloads in a row rebuild the preview once, after this pause.
Test("personal receipts: the preview is rebuilt 120 ms after the last reload (personal-receipts)",
	() => AssertEqual(120, HS_PERSONAL_RELOAD_INDEX_DELAY_MS, "the pause that joins several reloads"))
