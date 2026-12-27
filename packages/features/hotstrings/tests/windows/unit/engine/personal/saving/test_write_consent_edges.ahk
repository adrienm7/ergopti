; tests/unit/hotstrings/engine/personal/saving/test_write_consent_edges.ahk

; ==============================================================================
; MODULE: Saves That Must Not Happen
; DESCRIPTION:
; The rare cases where a save could replace what the user or another program
; just wrote, or be told as done when nothing was written: a file created and
; held meanwhile, a place chosen elsewhere, an answer that is no permission.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ Personal information =======
; =======================================
; =======================================

; Saves the information over Path with given steps. Meanwhile runs once the
; working file is written. Answers « result, how often the file was replaced ».
_PWE_SaveInformation(Path, Meanwhile) {
	Replaced := 0
	Writer(Stage, Text) => (FSWriteDurable(Stage, Text), Meanwhile.Call(), 1)
	Replace(Stage, Target) => (Replaced += 1, FileMove(Stage, Target, true), 1)
	Answer := WritePersonalInfoToml(Path, Map("city", "Nice"), Map(), Writer, Replace)
	return Answer . " " . Replaced
}

_PWE_CreatedMeanwhile() {
	Body(Path, Logged) {
		Held := 0
		CreatesAndHolds() {
			FileAppend("mine", Path, "UTF-8-RAW")
			Held := FileOpen(Path, "rw-rwd")
		}
		try AssertEqual("0 0", _PWE_SaveInformation(Path, CreatesAndHolds), "a file it cannot read is not a missing one")
		finally Held ? Held.Close() : 0
		AssertExact("mine", FSReadUtf8Exact(Path), "what the other program wrote stays")
		FileDelete(Path)
		AssertEqual("1 1", _PWE_SaveInformation(Path, () => 0), "nothing happened meanwhile")
	}
	_PIF_With("", Body)
}
Test("information consent: a file another program creates and holds during the save stays (write-consent-edges)", _PWE_CreatedMeanwhile)

_PWE_PlaceChosenMeanwhile() {
	Body(Path, Logged) {
		Chooses() => ScriptInformation["PersonalInfoTomlPath"] := Path . "2"
		AssertEqual("0 0", _PWE_SaveInformation(Path, Chooses), "neither written nor told as written")
		AssertExact("[info]", FSReadUtf8Exact(Path))
	}
	_PIF_With("[info]", Body)
}
Test("information consent: a place chosen elsewhere during the save stops it (write-consent-edges)", _PWE_PlaceChosenMeanwhile)

_PWE_Permission() {
	Asked := (Answers*) => _PersonalInfoAuthorizeCommit(Answers*)
	AssertTrue(Asked() == true && Asked(0) == true && Asked(() => 1) == true, "nobody to ask, or the one asked agrees")
	Answer(Permission) => String(_EXP_Answer(() => Asked(Permission)))
	for Wrong in [1, "yes", Map()]
		AssertExact("0", Answer(Wrong), "what cannot be asked permits nothing, case " . A_Index)
}
Test("information consent: a permission comes only from a function that is asked (write-consent-edges)", _PWE_Permission)

_PWE_InformationCutpoint() {
	Body(Path, Logged) {
		Source := _PersonalInfoReadWriteSource(Path), Stage := Path . ".new"
		FileAppend("new", Stage, "UTF-8-RAW")
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path)
		Replace(Last) => _EXP_Answer(() => _PersonalInfoReplaceUnchanged(Source, Lease, 0, Stage, Path, Last))
		for Wrong in [1, "x"] {
			AssertExact("TypeError: The internal personal-information native cutpoint must be callable or zero.", Replace(Wrong))
			AssertExact("[info]", FSReadUtf8Exact(Path), "nothing was replaced")
		}
		AssertTrue(Replace(0) == true)
		AssertExact("new", FSReadUtf8Exact(Path))
		_PersonalTomlWriteLeaseRelease(Lease)
	}
	_PIF_With("[info]", Body)
}
Test("information consent: a last step that cannot run stops the replace (write-consent-edges)", _PWE_InformationCutpoint)

; A save that cannot start says why, and says nothing about the values it did not look at.
_PWE_RefusedFirst() {
	Body(Path, Logged) {
		Unknown := Map("planet", "Mars")
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path)
		AssertTrue(PersonalInfoCommitValues(Path, Unknown) == false)
		AssertExact("PersonalToml: Refusing to write 'FILE': another configuration transaction is already in progress.", _PRS_Take(Logged))
		_PersonalTomlWriteLeaseRelease(Lease)
		ReadPersonalInfoToml(Path)
		Window := _PersonalInfoCaptureEditorSource(Path)
		AssertTrue(PersonalInfoCommitValues(Path, Unknown, , , , , Window) == false)
		AssertExact("PersonalToml: Refusing a personal-information save containing an unknown field.", _PRS_Take(Logged))
		PersonalInformation["city"] := "Rome"
		AssertTrue(PersonalInfoCommitValues(Path, Unknown, , , , , Window) == false)
		AssertExact("", _PRS_Take(Logged), "a window that is out of date is not listened to")
		AssertExact("[info]`ncity = 'Lyon'", FSReadUtf8Exact(Path))
	}
	_PIF_With("[info]`ncity = 'Lyon'", Body)
}
Test("information consent: a save that may not start does not look at its values (write-consent-edges)", _PWE_RefusedFirst)

; A text with a character the file cannot hold would be saved cut short.
_PWE_WholeText() {
	Says(Value) => _EXP_Answer(() => _PersonalInfoSerializeCandidate(Map("city", Value), Map()))
	AssertExact("ValueError: The text source contains an unsupported Unicode scalar.", Says("Lyon" . Chr(0) . "`n9e"))
	AssertExact("ValueError: The text source contains an unpaired UTF-16 surrogate.", Says("Lyon" . Chr(0xD83D)))
	Smile := Chr(0x1F600)
	AssertExact('[info]`r`ncity = "Lyon ' . Smile . '"`r`n[letters]`r`n', Says("Lyon " . Smile))
}
Test("information consent: a text that would be cut is refused whole (write-consent-edges)", _PWE_WholeText)





; ======================================
; ======================================
; ======= 2/ Personal hotstrings =======
; ======================================
; ======================================

; What is asked of the disk when the window may not save: nothing.
_PWE_StaleWindow() {
	Body(Source, Path, Window) {
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path), Written := 0
		Writer(Stage, Text) => (Written += 1, FSWriteDurable(Stage, Text))
		Save(Opening) => WritePersonalToml(_PRS_Model(), Writer, , , , Lease, Opening) . " " . Written
		FileOpen(Path, "w", "UTF-8-RAW").Write("[[mine]]")
		AssertEqual("0 0", Save(Source), "the file changed since the window opened")
		AssertEqual("0 0", Save(1), "no window at all")
		AssertExact("[[mine]]", FSReadUtf8Exact(Path))
		Source["content"] := "[[mine]]"
		AssertEqual("1 1", Save(Source))
		_PersonalTomlWriteLeaseRelease(Lease)
	}
	_PWC_WithEditor(Body)
}
Test("editor consent: a window that is out of date writes nothing, not even aside (write-consent-edges)", _PWE_StaleWindow)

_PWE_NoPlace() {
	Body(Source, Path, Window) {
		ScriptInformation["PersonalTomlPath"] := "", Source["path"] := ""
		Lease := _PersonalTomlWriteLeaseTryAcquire("")
		AssertTrue(_PersonalTomlWriteLeaseOwns(Lease, ""))
		AssertTrue(_PersonalTomlOpeningAuthority(Source, "", Lease) == false)
		_PersonalTomlWriteLeaseRelease(Lease)
		ScriptInformation["PersonalTomlPath"] := Path, Source["path"] := Path
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path)
		AssertTrue(_PersonalTomlOpeningAuthority(Source, Path, Lease) == true)
		_PersonalTomlWriteLeaseRelease(Lease)
	}
	_PWC_WithEditor(Body)
}
Test("editor consent: without a place chosen nothing may be saved (write-consent-edges)", _PWE_NoPlace)

_PWE_Publisher() {
	Body(Path, Logged) {
		AssertTrue(_PersonalTomlWriteAtomic(Path, "new", , , , , 1) == false)
		AssertExact("PersonalToml: Refusing to write 'FILE': the live-publication callback is not callable.", _PRS_Take(Logged))
		AssertExact("old", FSReadUtf8Exact(Path))
	}
	_PRS_WithFile("old", Body)
}
Test("personal write: a text nobody can take over is not written (write-consent-edges)", _PWE_Publisher)

; What may type meanwhile is asked between two decisions, never inside one.
_PWE_AskedAlone() {
	Body(Path, Logged) {
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path), Alone := ""
		Note(Name, Answer) => (Args*) => (Alone .= Name . (A_IsCritical > 0), Answer)
		Fakes := [[PersonalTomlPath, Note("place", Path)], [_PersonalTomlOpeningImageMatches, (*) => true], [_PersonalTomlOpeningAuthority, Note("window", true)]]
		Write(Text, Writer, Opening) {
			Alone := ""
			Kept := _PersonalTomlReadOpeningImage(Path)
			AssertTrue(_HUI_With(Fakes, () => _PersonalTomlWriteAtomic(Path, Text, Writer, , , , , Opening, Lease, Kept)) == true)
			AssertTrue(InStr(Alone, "place1") > 0 && !InStr(Alone, "place0") && !InStr(Alone, "window0"), Alone)
			return InStr(Alone, "window1") > 0
		}
		Given := (Stage, Text) => FSWriteDurable(Stage, Text)
		AssertFalse(Write("a", 0, 0)), AssertFalse(Write("b", Given, 0))
		AssertTrue(Write("c", Given, _PersonalTomlReadOpeningImage(Path)))
		_PersonalTomlWriteLeaseRelease(Lease)
	}
	_PRS_WithFile("old", Body)
}
Test("personal write: no key comes between the last look at the place and its use (write-consent-edges)", _PWE_AskedAlone)

; The file a save prepares beside the user's own.
_PWE_WorkingName() {
	Body(Path, Logged) {
		SplitPath Path, &Name, &Folder
		Seen := ""
		Look() {
			loop files Folder . "\*"
				if A_LoopFileName != Name
					Seen .= A_LoopFileName
		}
		AssertTrue(_PersonalTomlWriteAtomic(Path, "new", , , , , , , , , Look) == true)
		AssertTrue(RegExMatch(Seen, "^\Q" . Name . "\E\." . A_ScriptHwnd . "-\d+\.tmp$") > 0, Seen)
		Lost := Folder . "\" . StrReplace(Seen, "." . A_ScriptHwnd . "-", ".4294967295-")
		FileAppend("lost", Lost), FileSetTime("20200101", Lost)
		AssertTrue(_PersonalTomlWriteAtomic(Path, "newer") == true && !FileExist(Lost), "left by a crash, it is removed by the next save")
	}
	_PRS_WithFile("old", Body)
}
Test("personal write: the working file of a crash is known by its name (write-consent-edges)", _PWE_WorkingName)

; Whoever reads while a save is under way reads the file, not what was read before.
_PWE_ReadDuringSave() {
	Body(Path, Logged) {
		AssertExact("a=a:", _PFR_Text(ReadPersonalToml()))
		FileOpen(Path, "w", "UTF-8-RAW").Write("[[b]]")
		Seen := ""
		Writer(Stage, Text) => (Seen := _PFR_Text(ReadPersonalToml()), FSWriteDurable(Stage, Text))
		AssertTrue(WritePersonalToml(_PRS_Model(), Writer) == true)
		AssertExact("b=b:", Seen)
		AssertExact("a=First: x>y/@2", _PFR_Text(ReadPersonalToml()), "and what was saved once it is there")
	}
	_PRS_WithFile("[[a]]", Body)
}
Test("personal write: a read during a save reads the file (write-consent-edges)", _PWE_ReadDuringSave)

; The three answers a save gives its window.
_PWE_Answers() {
	Body(World) {
		Told := Map(), World.During := () => Told["waits"] := World.Save("b", true)
		Told["saved"] := World.Save("a")
		World.Allowed := () => 0
		Told["refused"] := World.Save("c")
		AssertTrue(Told["saved"] != Told["refused"] && Told["saved"] != Told["waits"] && Told["refused"] != Told["waits"], "a window tells them apart")
		AssertTrue(!Told["refused"] && Told["saved"] && Told["waits"], "only a refusal is no")
		AssertExact("a=First: x>b/@2", _PSQ_OnDisk(World))
	}
	_PSQ_With(Body)
}
Test("save queue: saved, waiting and refused are three answers (write-consent-edges)", _PWE_Answers)
