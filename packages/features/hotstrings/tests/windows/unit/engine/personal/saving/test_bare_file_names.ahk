; tests/unit/hotstrings/engine/personal/saving/test_bare_file_names.ahk

; ==============================================================================
; MODULE: Personal Files With A Bare Name
; DESCRIPTION:
; A personal file may be given by its name alone, whatever the name: it is read
; and saved like one with a folder. A window or a reading that says no name owns
; no file, however the file chosen is called.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ A name alone =======
; ===============================
; ===============================

; Among them the word a mutation run puts in place of an empty text: a name like
; any other, which must not be taken for « no name ».
_PBN_Names() => ["words", "mutated", "none"]

; Runs Action(Name) with the empty folder of Path as the current one.
_PBN_Beside(Action, Name, Path, Logged) {
	Before := A_WorkingDir
	SplitPath(Path, , &Folder)
	try {
		SetWorkingDir(Folder)
		return Action.Call(Name)
	} finally SetWorkingDir(Before)
}

_PBN_Information() {
	SaveAs(Name) {
		global _ReadPersonalInfoTomlCache
		ScriptInformation["PersonalInfoTomlPath"] := Name, _ReadPersonalInfoTomlCache := false
		FileAppend("[info]`ncity = 'Lyon'", Name, "UTF-8-RAW")
		ReadPersonalInfoToml(Name)
		Window := _PersonalInfoCaptureEditorSource(Name)
		AssertTrue(PersonalInfoCommitValues(Name, Map("city", "Nice"), , , , , Window) == true, Name)
		AssertTrue(InStr(FSReadUtf8Exact(Name), 'city = "Nice"') > 0, Name)
	}
	for Name in _PBN_Names()
		_PIF_With("", _PBN_Beside.Bind(SaveAs, Name))
}
Test("personal information: a window saves a file given by its name alone (personal-bare-names)", _PBN_Information)

_PBN_Hotstrings() {
	Save(Source, Name, Window) {
		Lease := _PersonalTomlWriteLeaseTryAcquire(Name)
		try AssertTrue(WritePersonalToml(_PRS_Model(), , , , , Lease, Source) == true, Name)
		finally _PersonalTomlWriteLeaseRelease(Lease)
		AssertExact("a=First: x>y/@2", _PFR_Text(ReadPersonalToml(true)), Name)
	}
	SaveAs(Name) {
		ScriptInformation["PersonalTomlPath"] := Name
		FileAppend("[[a]]", Name, "UTF-8-RAW")
		_PWC_Opened(Name, Save)
	}
	for Name in _PBN_Names()
		_PRS_WithFile("", _PBN_Beside.Bind(SaveAs, Name))
}
Test("personal hotstrings: a window saves a file given by its name alone (personal-bare-names)", _PBN_Hotstrings)





; ==========================
; ==========================
; ======= 2/ No name =======
; ==========================
; ==========================

_PBN_NamelessWindow() {
	Save(Source, Name, Window) {
		Source.Delete("path")
		Lease := _PersonalTomlWriteLeaseTryAcquire(Name)
		try AssertTrue(WritePersonalToml(_PRS_Model(), , , , , Lease, Source) == false, Name)
		finally _PersonalTomlWriteLeaseRelease(Lease)
		AssertExact("[[a]]", FSReadUtf8Exact(Name), "the file stays")
	}
	SaveAs(Name) {
		ScriptInformation["PersonalTomlPath"] := Name
		FileAppend("[[a]]", Name, "UTF-8-RAW")
		_PWC_Opened(Name, Save)
	}
	for Name in _PBN_Names()
		_PRS_WithFile("", _PBN_Beside.Bind(SaveAs, Name))
}
Test("personal hotstrings: a window that says no file saves none (personal-bare-names)", _PBN_NamelessWindow)

_PBN_NamelessReading() {
	ReadAs(Name) {
		global _ReadPersonalInfoTomlCache
		FileAppend("[info]`ncity = 'Lyon'", Name, "UTF-8-RAW")
		_ReadPersonalInfoTomlCache := Map("info", Map("city", "Rome"), "letters", Map(), "source", Map("admitted", true))
		ReadPersonalInfoToml(Name)
		AssertExact("Lyon", PersonalInformation["city"], "the file named " . Name . " is read")
	}
	for Name in ["1", "me"]
		_PIF_With("", _PBN_Beside.Bind(ReadAs, Name))
}
Test("personal information: what was read from nobody knows where is read again (personal-bare-names)", _PBN_NamelessReading)
