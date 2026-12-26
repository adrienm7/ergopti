; tests/unit/hotstrings/engine/personal/saving/test_identity_file.ahk

; ==============================================================================
; MODULE: The Personal Information File
; DESCRIPTION:
; The user's name, address and numbers: what is read from their file, what is
; written, and when the driver refuses rather than lose or mix an identity.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Reading =======
; ==========================
; ==========================

; A Map as « key=value key=value ».
_PIF_Text(Values) {
	Text := ""
	for Key, Value in Values
		Text .= (Text == "" ? "" : " ") . Key . "=" . Value
	return Text
}

; What the driver knows after Source: « info ; letters », or « ! reason ».
_PIF_Read(Source, Logged := []) {
	Log(Tag, Message, Values*) => Logged.Push(Format(Message, Values*))
	Body() {
		try Read := _PersonalInfoProjectDocument(Source, Map("first_name", "", "city", "Paris"))
		catch as Err
			return "! " . Err.Message
		return _PIF_Text(Read.information) . " / " . _PIF_Text(Read.letters) . (Read.saw_letters ? " letters" : "")
	}
	return _HUI_With([[LoggerWarn, Log]], Body)
}

_PIF_Sources() {
	Q := Chr(34), Field := "! A declared personal-information field must be a TOML String", Alias := "! A personal-information alias must be a TOML String"
	for Row in [["", "city=Paris first_name= / "], ["[info]`nfirst_name = 'Zoé'", "city=Paris first_name=Zoé / "],
		["[info]`nfirst_name = " . Q . Q . Q . "Zoé" . Q . Q . Q, "city=Paris first_name=Zoé / "], ["[info]`nfirst_name = '''Zoé'''", "city=Paris first_name=Zoé / "],
		["[info]`nfirst_name = " . Q . Q . Q . "say " . Q . "a" . Q . " # b" . Q . Q . Q, "city=Paris first_name=say " . Q . "a" . Q . " # b / "], ["[info]`nfirst_name = '''it's # b'''", "city=Paris first_name=it's # b / "],
		["info = { city = 'Lyon' }", "city=Lyon first_name= / "], ["info.city = 'Lyon'", "city=Lyon first_name= / "],
		["[info]`nother = 3`nCity = 'Lyon'", "city=Paris first_name= / "], ["[other]`ncity = 'Lyon'", "city=Paris first_name= / "],
		["[info]`ncity = 3", Field], ["[info]`ncity = true", Field], ["[info]`ncity = 2020-01-01", Field], ["info = { city = 3 }", Field],
		["info = 3", "! Personal-information info must be a table"], ["letters = 3", "! Personal-information letters must be a table"],
		["[letters]", "city=Paris first_name= /  letters"], ["[letters]`nc = 'city'`nn = 'first_name'", "city=Paris first_name= / c=city n=first_name letters"],
		["letters = { c = 'city' }", "city=Paris first_name= / c=city letters"], ["[letters]`nc = 3", Alias], ["[letters]`nc = 2020-01-01", Alias],
		["broken line", "! The personal-information document contains an uninterpreted record"]]
		AssertTrue(_PIF_Read(Row[1]) == Row[2], Row[1] . " gives " . _PIF_Read(Row[1]))
	Logged := []
	AssertEqual("city=Paris first_name= / C=first_name c=city letters", _PIF_Read("[letters]`nc = 'city'`nC = 'first_name'`ncc = 'city'`nx = 'nope'", Logged))
	AssertEqual("Ignoring personal-info letter alias 'cc' because it is not one character. | Ignoring personal-info letter alias 'x' because 'nope' is not an info key.",
		_PRS_Take(Logged))
}
Test("personal information: what the user's file says (personal-info-file)", _PIF_Sources)

; Runs Body(Path, Logged) with an identity of two fields and a file holding Text.
_PIF_With(Text, Body) {
	global ScriptInformation, PersonalInformation, PersonalInformationLetters, _ReadPersonalInfoTomlCache, _TomlUnreadableFiles, HSE_RuntimeDecisionGeneration
	Saved := [ScriptInformation, IsSet(PersonalInformation) ? PersonalInformation : unset, IsSet(PersonalInformationLetters) ? PersonalInformationLetters : unset, _ReadPersonalInfoTomlCache, _TomlUnreadableFiles, HSE_RuntimeDecisionGeneration]
	Folder := _LCT_TempDir(), Path := Folder . "\me.toml", Logged := []
	Log(Tag, Message, Values*) => Logged.Push(Tag . ": " . StrReplace(Format(Message, Values*), Path, "FILE"))
	try {
		ScriptInformation := Saved[1].Clone(), ScriptInformation["PersonalInfoTomlPath"] := Path
		PersonalInformation := Map("first_name", "", "city", "Paris"), PersonalInformationLetters := Map("c", "city")
		_ReadPersonalInfoTomlCache := false, _TomlUnreadableFiles := Map()
		if (Text != "")
			FileAppend(Text, Path, "UTF-8-RAW")
		return _HUI_With([[LoggerError, Log], [LoggerWarn, Log], [LoggerInfo, Log]], () => Body.Call(Path, Logged))
	} finally {
		ScriptInformation := Saved[1], PersonalInformation := Saved.Has(2) ? Saved[2] : unset, PersonalInformationLetters := Saved.Has(3) ? Saved[3] : unset
		_ReadPersonalInfoTomlCache := Saved[4], _TomlUnreadableFiles := Saved[5], HSE_RuntimeDecisionGeneration := Saved[6]
		DirDelete(Folder, true)
	}
}

_PIF_Known() => _PIF_Text(PersonalInformation) . " / " . _PIF_Text(PersonalInformationLetters)

_PIF_Files() {
	Body(Path, Logged) {
		global _ReadPersonalInfoTomlCache, _TomlUnreadableFiles, PersonalInformation
		ReadPersonalInfoToml(Path)
		AssertEqual("city=Lyon first_name= / c=city", _PIF_Known(), "without [letters] the usual ones stay")
		FileOpen(Path, "w", "UTF-8-RAW").Write("[info]`ncity = 'Nice'`n[letters]")
		PersonalInformation := Map()
		ReadPersonalInfoToml(Path)
		AssertEqual("city=Lyon first_name= / c=city", _PIF_Known(), "the file is read once")
		_ReadPersonalInfoTomlCache := false, _TomlUnreadableFiles[Path] := true, PersonalInformation := Map("city", "", "first_name", "")
		Critical("On")
		ReadPersonalInfoToml(Path)
		Held := A_IsCritical, Critical("Off")
		AssertEqual("city=Nice first_name= /  1 0", _PIF_Known() . " " . (Held > 0) . " " . _TomlUnreadableFiles.Count, "read again, with no letter left")
		_ReadPersonalInfoTomlCache := false
		FileOpen(Path, "w", "UTF-8-RAW").Write("[info]`ncity = 3")
		ReadPersonalInfoToml(Path)
		AssertEqual("city=Nice first_name= / ", _PIF_Known(), "a wrong file changes nothing")
		AssertTrue(_TomlUnreadableFiles.Has(Path) && _ReadPersonalInfoTomlCache == false)
		AssertEqual("hotstrings: Could not read or interpret personal info TOML 'FILE'. Writes are blocked so an incomplete identity cannot replace its source (failure content withheld).", _PRS_Take(Logged))
		AssertTrue(WritePersonalInfoToml(Path) == false)
		AssertEqual("PersonalToml: Refusing to write 'FILE': it could not be read, so the identity in memory is the shipped placeholder rather than the user's. Reopen the editor once the file is readable.", _PRS_Take(Logged))
		FileDelete(Path), _TomlUnreadableFiles := Map()
		ReadPersonalInfoToml(Path)
		AssertEqual("city=Nice first_name= / 0", _PIF_Known() . _TomlUnreadableFiles.Count, "no file: nothing to read, nothing wrong")
		Other := Map("info", Map("city", "Rome"), "letters", Map("r", "city"))
		_ReadPersonalInfoTomlCache := Other
		ReadPersonalInfoToml(Path)
		AssertEqual("city=Rome / r=city", _PIF_Known())
		AssertTrue(PersonalInformation != Other["info"], "a copy, so a later edit does not reach what was read")
		Other["source"] := Map("path", Path . "x"), PersonalInformation := Map()
		ReadPersonalInfoToml(Path)
		AssertEqual(" / r=city", _PIF_Known(), "what another file said is not used")
	}
	_PIF_With("[info]`ncity = 'Lyon'", Body)
}
Test("personal information: the file is read once and a wrong one is left alone (personal-info-file)", _PIF_Files)





; ==========================
; ==========================
; ======= 2/ Writing =======
; ==========================
; ==========================

_PIF_Written() {
	Says(Expected, Args*) {
		try Text := _PersonalInfoSerializeCandidate(Args*)
		catch as Err
			Text := "! " . Err.Message
		AssertTrue(Text == Expected, Text)
	}
	Q := Chr(34)
	Says("[info]`r`na_1 = " . Q . "x\" . Q . "{Enter}y" . Q . "`r`n[letters]`r`nZ = " . Q . "a_1" . Q . "`r`n", Map("a_1", "x" . Q . "`ny"), Map("Z", "a_1"))
	Says("[info]`r`n[letters]`r`n", Map(), Map())
	Says("! The personal-information candidate must be a Map.", 3, Map()), Says("! The personal-information letter aliases must be a Map.", Map(), 3)
	for Key in [3, "", "1a", "a-b", "é", "a b"]
		Says("! Invalid personal-information key.", Map(Key, "x"), Map())
	Says("! Personal-information values must be strings.", Map("a", 3), Map())
	for Letter in ["", "ab", "-", "é", 3.5]
		Says("! Invalid personal-information letter alias.", Map("a", ""), Map(Letter, "a"))
	for Key in ["b", 3]
		Says("! A personal-information letter alias references an unknown field.", Map("a", ""), Map("a", Key))
}
Test("personal information: the text that is written (personal-info-file)", _PIF_Written)

_PIF_Saves() {
	Body(Path, Logged) {
		global PersonalInformation, PersonalInformationLetters, HSE_RuntimeDecisionGeneration, _ReadPersonalInfoTomlCache
		Refused(Expected, Args*) {
			Before := _PIF_Known()
			AssertTrue(PersonalInfoCommitValues(Args*) == false)
			Said := _PRS_Take(Logged)
			AssertTrue(Said == Expected, Said)
			AssertEqual(Before, _PIF_Known()), AssertFalse(FileExist(Path))
		}
		for Wrong in ["", 3]
			Refused("PersonalToml: Refusing a personal-information save with an invalid path.", Wrong, Map())
		Refused("PersonalToml: Refusing a personal-information save whose values are not a Map.", Path, [])
		Refused("PersonalToml: Refusing a personal-information save with a non-callable authorization guard.", Path, Map(), , , , 1)
		Refused("PersonalToml: Refusing a personal-information save containing an unknown field.", Path, Map("other", "x"))
		Refused("PersonalToml: Refusing a personal-information save containing an unknown field.", Path, Map(3, "x"))
		Refused("PersonalToml: Refusing a personal-information save whose field 'city' is not a string.", Path, Map("city", 3))
		Owner := _PersonalTomlWriteLeaseTryAcquire(Path)
		Refused("PersonalToml: Refusing to write 'FILE': another configuration transaction is already in progress.", Path, Map("city", "Lyon"))
		AssertTrue(WritePersonalInfoToml(Path) == false && _PRS_Take(Logged) == "PersonalToml: Refusing to write 'FILE': another configuration transaction is already in progress.")
		AssertTrue(WritePersonalInfoToml(Path, , , , , , , Owner) == true && _PersonalTomlWriteLeaseOwns(Owner, Path), "its owner writes and keeps it")
		_PersonalTomlWriteLeaseRelease(Owner), FileDelete(Path)
		AssertTrue(WritePersonalInfoToml(Path, , , , , , , Owner) == false && _PRS_Take(Logged) == "PersonalToml: Refusing to write 'FILE' through a stale logical owner.")
		for Name in ["PersonalInformation", "PersonalInformationLetters"] {
			Kept := %Name%, %Name% := 0
			AssertTrue(PersonalInfoCommitValues(Path, Map()) == false)
			%Name% := Kept
			AssertEqual("PersonalToml: Refusing a personal-information save before its state is initialized.", _PRS_Take(Logged))
		}
		for Allow in [() => false, () => "yes", () => 2]
			Refused("PersonalToml: Owned personal publication was refused: owned text publication preflight refused. No target was replaced.", Path, Map("city", "Lyon"), , , , Allow)
		Generation := HSE_RuntimeDecisionGeneration, _ReadPersonalInfoTomlCache := Map()
		Critical("On")
		Saved := PersonalInfoCommitValues(Path, Map("city", "Lyon"), , , , () => true)
		Held := A_IsCritical, Critical("Off")
		AssertEqual("1 1 city=Lyon first_name= / c=city", Saved . " " . (Held > 0) . " " . _PIF_Known())
		AssertTrue(HSE_RuntimeDecisionGeneration > Generation && _ReadPersonalInfoTomlCache == false, "what was on screen is decided again")
		AssertTrue(FSReadUtf8Exact(Path) == '[info]`r`ncity = "Lyon"`r`nfirst_name = ""`r`n[letters]`r`nc = "city"`r`n', FSReadUtf8Exact(Path))
		AssertTrue(_PersonalTomlWriteLeaseRelease(_PersonalTomlWriteLeaseTryAcquire(Path)), "the file is free again")
		Told := 0
		Save(Allow) => _HUI_With([[HSE_InvalidateRuntimeDecisionProjection, () => Told += 1]], () => PersonalInfoCommitValues(Path, Map("city", "Lyon"), , , , Allow))
		Forget() {
			global PersonalInformationLetters
			PersonalInformationLetters := Map()
			return true
		}
		AssertTrue(Save(() => false) == false && Told == 0)
		_PRS_Take(Logged)
		AssertTrue(Save(Forget) == true && Told == 1, "what is on screen is asked again, once")
		AssertEqual("city=Lyon first_name= / c=city", _PIF_Known(), "the driver knows what it wrote, whatever changed meanwhile")
		AssertTrue(WritePersonalInfoToml(Path, Map("a", 3)) == false)
		AssertEqual("PersonalToml: Refusing to serialize personal information for 'FILE': Personal-information values must be strings.", _PRS_Take(Logged))
		AssertTrue(WritePersonalInfoToml(Path, Map("city", "Nice")) == true && WritePersonalInfoToml(Path, , Map()) == true)
		AssertTrue(FSReadUtf8Exact(Path) == '[info]`r`ncity = "Lyon"`r`nfirst_name = ""`r`n[letters]`r`n', "what is not given is what the driver knows")
	}
	_PIF_With("", Body)
}
Test("personal information: a save is whole or refused with its reason (personal-info-file)", _PIF_Saves)

_PIF_FirstFile() {
	Body(Path, Logged) {
		SplitPath Path, , &Folder
		Deep := Folder . "\new\deep\me.toml"
		ScriptInformation["PersonalInfoTomlPath"] := Deep
		EnsurePersonalInfoTomlFile(Deep)
		AssertTrue(InStr(_PRS_Take(Logged), ": Personal info file created from defaults at '" . Deep . "'.") > 0)
		Written := FSReadUtf8Exact(Deep)
		AssertTrue(InStr(Written, 'city = "Paris"') > 0)
		PersonalInformation["city"] := "Lyon"
		EnsurePersonalInfoTomlFile(Deep)
		AssertTrue(FSReadUtf8Exact(Deep) == Written && _PRS_Take(Logged) == "", "an existing file is never replaced")
		PersonalInformation["city"] := 3
		EnsurePersonalInfoTomlFile(Path)
		AssertTrue(InStr(_PRS_Take(Logged), ": Could not create personal info file at 'FILE'.") > 0)
		FileAppend("", Folder . "\plain"), PersonalInformation["city"] := ""
		EnsurePersonalInfoTomlFile(Folder . "\plain\me.toml")
		AssertTrue(InStr(_PRS_Take(Logged), ": Could not create personal info file at '") > 0, "a folder that cannot exist")
	}
	_PIF_With("", Body)
}
Test("personal information: the first file holds the defaults (personal-info-file)", _PIF_FirstFile)





; ============================
; ============================
; ======= 3/ One image =======
; ============================
; ============================

_PIF_Compared() {
	Bytes(Values*) {
		Buf := Buffer(Values.Length)
		for Index, Value in Values
			NumPut("UChar", Value, Buf, Index - 1)
		return Buf
	}
	Same(A, B) => _PersonalInfoSourceBytesEqual(A, B)
	AssertTrue(Same(Bytes(), Bytes()) == true && Same(Bytes(1, 2, 3, 4, 5, 6), Bytes(1, 2, 3, 4, 5, 6)) == true)
	loop 6 {
		Other := Bytes(1, 2, 3, 4, 5, 6)
		NumPut("UChar", 9, Other, A_Index - 1)
		AssertTrue(Same(Bytes(1, 2, 3, 4, 5, 6), Other) == false, "byte " . A_Index)
	}
	AssertTrue(Same(Bytes(1), Bytes(1, 2)) == false && Same(3, Bytes(1)) == false && Same(Bytes(1), 3) == false)
	Maps(A, B) => _PersonalInfoMapsEqual(A, B)
	AssertTrue(Maps(Map("a", "x", "b", ""), Map("b", "", "a", "x")) == true && Maps(Map(), Map()) == true)
	for Pair in [[Map("a", "x"), Map("a", "X")], [Map("a", "x"), Map("b", "x")], [Map("a", "x"), Map()], [Map(), Map("a", "x")], [3, Map()], [Map(), 3],
		[Map(1, "x"), Map(1, "x")], [Map("a", 1), Map("a", 1)], [Map("a", "1"), Map("a", 1)]]
		AssertTrue(Maps(Pair*) == false)
}
Test("personal information: two images are the same byte for byte (personal-info-file)", _PIF_Compared)
