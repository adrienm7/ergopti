; tests/unit/hotstrings/engine/personal/saving/test_interruptions.ahk

; ==============================================================================
; MODULE: What May Change During A Read Or A Save
; DESCRIPTION:
; Keys go through while the user's files are read and written. What changed
; meanwhile (the file, its owner, the chosen place) stops the save, and a read
; that was overtaken is not remembered.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Reading =======
; ==========================
; ==========================

; Every entry point lets the keyboard work, even when its caller held it.
_PIN_KeysGoThrough() {
	Body(Path, Logged) {
		Free := 0
		Notes(Answer) => (Args*) => (Free := !A_IsCritical, HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer)
		LetsKeysIn(Name, Asked, Answer, Run, Method := "Call") {
			Free := "not reached"
			Critical("On")
			try _HUI_With([[Asked, Method, Notes(Answer)]], Run), Held := A_IsCritical
			finally Critical("Off")
			AssertEqual("1 1", Free . " " . (Held > 0), Name)
		}
		Lease := _PersonalTomlWriteLeaseTryAcquire
		; The reader keeps the last texts it parsed: whoever read this one before, here or in
		; an earlier test, it is not parsed again, so the listener is where every read goes.
		Nothing := { text: "", lines: [], document: Map(), records: [], physical: [], exact: true }
		ReadPersonalToml(true)
		LetsKeysIn("read", HotstringReadableSource, Nothing, () => ReadPersonalToml(true), "Read")
		LetsKeysIn("save", _PersonalTomlPreserveModel, "text", () => WritePersonalToml(_PRS_Model()))
		LetsKeysIn("replace", StaleTempAgeMs, 60000, () => _PersonalTomlWriteAtomic(Path, "text"))
		LetsKeysIn("patch", Lease, 0, () => _PersonalTomlCommitPatch(Path, (Text) => Text))
		LetsKeysIn("save and reload", _PersonalTomlTryPublishRequest, 1, () => PersonalTomlCommitAndReload(_PRS_Model()))
		LetsKeysIn("read information", _PersonalInfoDecodeSourceBytes, "", () => ReadPersonalInfoToml(Path))
		LetsKeysIn("save information", Lease, 0, () => WritePersonalInfoToml(Path))
		LetsKeysIn("change information", Lease, 0, () => PersonalInfoCommitValues(Path, Map()))
		LetsKeysIn("open information", PersonalInfoTomlPath, Path, () => _PersonalInfoCaptureEditorSource(Path))
	}
	_PIF_With("", (InfoPath, _) => _PRS_WithFile("[[a]]", (Path, Logged) => (ReadPersonalInfoToml(InfoPath), Body(Path, Logged))))
}
Test("personal files: keys go through while they are read and written (personal-interruptions)", _PIN_KeysGoThrough)

_PIN_Overtaken() {
	Body(Path, Logged) {
		global _ReadPersonalTomlCache, _TomlUnreadableFiles, _HS_GrandTotalCache
		_HS_GrandTotalCache := 5
		; A save ends while the file is read.
		Saved(Key) => (_PersonalTomlInvalidateCaches(Path), Key)
		Overtaken(Args*) {
			_ReadPersonalTomlCache := false, _TomlUnreadableFiles := Map()
			_HUI_With([[t, Saved]], () => ReadPersonalToml(Args*))
			AssertTrue(_ReadPersonalTomlCache == false && _TomlUnreadableFiles.Count == 0, "an overtaken read is not remembered")
		}
		Overtaken(true), Overtaken(true, Map())
		AssertEqual(-1, _HS_GrandTotalCache, "the number of hotstrings is counted again")
		_PFI_Held(Path, () => (Overtaken(true), Overtaken(true, Map())))
		Decided := []
		Judge(Args*) => (Decided.Push(A_IsCritical > 0 ? "alone" : "interrupted"), true)
		Reads := () => _HUI_With([[_PersonalTomlReadCurrent, Judge]], () => (ReadPersonalToml(true), ReadPersonalToml(true, Map())))
		Reads(), _PFI_Held(Path, Reads)
		FileDelete(Path)
		Overtaken(true), Overtaken(true, Map())
		Reads()
		AssertEqual("alone alone alone alone alone alone alone alone", _JoinParts(Decided), "and nothing comes between that decision and what is remembered")
	}
	_PRS_WithFile("[[a]]", Body)
}
Test("personal files: a read that a save overtook is forgotten (personal-interruptions)", _PIN_Overtaken)

_PIN_OvertakenInformation() {
	Body(Path, Logged) {
		Overtaken(Change, Broken) {
			global PersonalInformation, PersonalInformationLetters, _ReadPersonalInfoTomlCache, _TomlUnreadableFiles
			PersonalInformation := Map("city", "Paris"), PersonalInformationLetters := Map("c", "city"), _ReadPersonalInfoTomlCache := false, _TomlUnreadableFiles := Map()
			Decode(Bytes) {
				Change.Call()
				if Broken
					throw Error("wrong text")
				return "[info]`ncity = 'Lyon'`n[letters]`nx = 'city'"
			}
			_HUI_With([[_PersonalInfoDecodeSourceBytes, Decode]], () => ReadPersonalInfoToml(Path))
			return PersonalInformation["city"] . " " . _PIF_Text(PersonalInformationLetters) . " " . (_ReadPersonalInfoTomlCache is Map) . " " . _TomlUnreadableFiles.Count
		}
		AssertEqual("Lyon x=city 1 0", Overtaken(() => 0, false))
		AssertEqual("Paris c=city 0 1", Overtaken(() => 0, true))
		Info() {
			global PersonalInformation
			PersonalInformation := Map("city", "Rome")
		}
		Letters() {
			global PersonalInformationLetters
			PersonalInformationLetters := Map("r", "city")
		}
		Cache() {
			global _ReadPersonalInfoTomlCache
			_ReadPersonalInfoTomlCache := Map()
		}
		for Broken in [false, true] {
			AssertEqual("Rome c=city 0 0", Overtaken(Info, Broken))
			AssertEqual("Paris r=city 0 0", Overtaken(Letters, Broken))
			AssertEqual("Paris c=city 1 0", Overtaken(Cache, Broken))
		}
	}
	_PIF_With("[info]", Body)
}
Test("personal information: a read that something overtook changes nothing (personal-interruptions)", _PIN_OvertakenInformation)





; ==========================
; ==========================
; ======= 2/ Writing =======
; ==========================
; ==========================

; The last questions before the driver's own replace of the file.
_PIN_LastQuestions() {
	Body(Path, Logged) {
		global ScriptInformation
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path), Free := _PersonalTomlWriteLeaseTryAcquire(Path . "x"), Asked := 0
		_PersonalTomlWriteLeaseRelease(Free)
		Asks(Answer) => () => (Asked += 1, Answer)
		AssertTrue(_PersonalTomlAuthorizeOwnedWrite(Lease, Path) == true && _PersonalTomlAuthorizeOwnedWrite(Lease, Path, Asks(1)) == true && Asked == 1)
		for Other in [0, Free]
			AssertTrue(_PersonalTomlAuthorizeOwnedWrite(Other, Path) == false && _PersonalTomlAuthorizeOwnedWrite(Other, Path, Asks(1)) == false && Asked == 1, "only the owner of the file is asked")
		Ends() => (_PersonalTomlWriteLeaseRelease(Lease), true)
		AssertTrue(_PersonalTomlAuthorizeOwnedWrite(Lease, Path, Ends) == false, "it let the file go while it was asked")
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path)
		May(Args*) => _PersonalTomlNativeAdmission(Path, Args*)
		for Row in [[[], 1], [[0], 1], [[1], 0], [["x"], 0], [[Lease], 1], [[Free], 0], [[Lease, 1], 0], [[Lease, Map()], 0], [[Lease, 0, Map()], 1]]
			AssertEqual(Row[2], May(Row[1]*), "case " . A_Index)
		AssertTrue(_PersonalTomlNativeAdmission(Path . "x", Lease) == false)
		Given := Map()
		AssertEqual("asked 1", _HUI_With([[_PersonalInfoWriteSourceCurrent, (Source, Owner, File) => "asked " . (Source == Given && Owner == Lease && File == Path)]], () => May(Lease, 0, 0, Given)))
		ScriptInformation["PersonalTomlPath"] := Path . "2"
		AssertTrue(May(Lease, 0, Map()) == false && May(Lease) == true, "the user chose another file")
		_PersonalTomlWriteLeaseRelease(Lease)
	}
	_PRS_WithFile("old", Body)
}
Test("personal write: the last questions before a file is replaced (personal-interruptions)", _PIN_LastQuestions)

; Asks the checks made on the written working file. Given: read (what the working
; file holds), opening, matches, authority, kept, info, seen, current, last.
_PIN_Checked(Path, Given, Lease, Content := "x") {
	Alone := []
	Get(Name, Default := 0) => Given.HasOwnProp(Name) ? Given.%Name% : Default
	Pure(Name) => (Args*) => (Alone.Push(A_IsCritical > 0), Get(Name, 1))
	Read(Handle, Rest*) => Handle == 5 ? Get("read", Content) : Func.Prototype.Call.Call(_FSReadUtf8ExactHandle, Handle, Rest*)
	Fakes := [[_FSRewind, (*) => 0], [_FSReadUtf8ExactHandle, Read], [_PersonalTomlOpeningImageMatches, (*) => Get("matches", 1)],
		[_PersonalTomlOpeningAuthority, Pure("authority")], [_PersonalInfoReadWriteSource, (*) => Get("seen")], [_PersonalInfoWriteSourceCurrent, Pure("current")]]
	Answer := _HUI_With(Fakes, () => _EXP_Answer(() => _PersonalTomlHeldPreflight({ handle: 5 }, Path, Path, Content, Get("allow"), Get("opening"), Lease, Get("kept"), Get("last"), Get("info"))))
	for Uninterrupted in Alone
		AssertTrue(Uninterrupted, "nothing comes between the answer and its use")
	return Answer
}

_PIN_WorkingFile() {
	Body(Path, Logged) {
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path)
		Checked(Given, Content := "x") => _PIN_Checked(Path, Given, Lease, Content)
		AssertEqual("1 1", Checked({}) . " " . Checked({}, ""))
		for Row in [["new", "neW"], ["new", "ne"], ["new", ""], ["x", 0], ["", "x"]]
			AssertEqual(0, Checked({ read: Row[2] }, Row[1]), "the working file does not hold the text " . A_Index)
		for Row in [[1, 1, 1], [1, 0, 0], [0, 1, 0]]
			AssertEqual(Row[3], Checked({ opening: Map(), matches: Row[1], authority: Row[2] }), "window " . A_Index)
		AssertEqual(0, Checked({ opening: 1, matches: 0 }), "no window at all")
		Kept := (Present, Text) => Map("present", Present, "content", Text)
		for Row in [[1, "old", 1], [0, "old", 0], [1, "Old", 0], [0, "", 0]]
			AssertEqual(Row[3], Checked({ kept: Kept(Row[1], Row[2]) }), "the file as it was read " . A_Index)
		AssertEqual(0, _PFI_Held(Path, () => Checked({ kept: Kept(0, "") })), "held by another program, it is not known to be missing")
		AssertEqual(0, _PIN_Checked(Path, { kept: Kept(1, "old") }, 0), "its owner let it go")
		ScriptInformation["PersonalTomlPath"] := Path . "2"
		AssertEqual("0 1", Checked({ kept: Kept(1, "old") }) . " " . Checked({}))
		Seen(Admitted, Present, Size) => Map("admitted", Admitted, "present", Present, "bytes", Buffer(Size, 7))
		for Row in [[1, 1, 3, 1, 1], [0, 1, 3, 1, 0], [1, 0, 3, 1, 0], [1, 1, 2, 1, 0], [1, 1, 3, 0, 0]]
			AssertEqual(Row[5], Checked({ info: Seen(1, 1, 3), seen: Seen(Row[1], Row[2], Row[3]), current: Row[4] }), "information " . A_Index)
		for Wrong in [1, "x"]
			AssertEqual("TypeError: The internal personal TOML native cutpoint must be callable or zero.", Checked({ last: Wrong }))
		_PersonalTomlWriteLeaseRelease(Lease)
	}
	_PRS_WithFile("old", Body)
}
Test("personal write: the working file replaces only the file it was made from (personal-interruptions)", _PIN_WorkingFile)

; The same questions when the steps of the replace are given.
_PIN_GivenSteps() {
	Body(Path, Logged) {
		SplitPath Path, &Name, &Folder
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path), Names := []
		Stage(File, Text) => (Names.Push(File), FSWriteDurable(File, Text))
		Left() {
			Count := 0
			loop files Folder . "\*.tmp"
				Count += 1
			return Count
		}
		Write(Opening, Matches, Authority, Kept := 0, Last := 0, Writer := Stage) => _HUI_With([[_PersonalTomlOpeningImageMatches, (*) => Matches],
			[_PersonalTomlOpeningAuthority, (*) => Authority]], () => _PersonalTomlWriteAtomic(Path, "new", Writer, , , , , Opening, Lease, Kept, Last))
		for Row in [[Map(), 1, 0], [Map(), 0, 1], [1, 0, 0]]
			AssertEqual("0 old 0", Write(Row*) . " " . FSReadUtf8Exact(Path) . " " . Left(), "window " . A_Index)
		Old := Map("present", true, "content", "old")
		AssertEqual("0 old 0", Write(0, 1, 1, Map("present", true, "content", "older")) . " " . FSReadUtf8Exact(Path) . " " . Left(), "the file changed")
		Ends(File, Text) => (Stage(File, Text), _PersonalTomlWriteLeaseRelease(Lease))
		AssertEqual("0 old 0", Write(0, 1, 1, Old, 0, Ends) . " " . FSReadUtf8Exact(Path) . " " . Left(), "its owner let it go")
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path)
		AssertEqual("", _PRS_Take(Logged))
		AssertEqual(0, Write(0, 1, 1, 0, 1))
		AssertEqual("PersonalToml: Atomic replace of 'FILE' failed: The internal personal TOML native cutpoint must be callable or zero.. The previous contents are intact.", _PRS_Take(Logged))
		Opened := Map("present", false, "content", "")
		AssertEqual("1 new", Write(Opened, 1, 1, Old) . " " . FSReadUtf8Exact(Path))
		AssertEqual("1 new", Opened["present"] . " " . Opened["content"], "the window now holds what it saved")
		for Given in Names
			AssertTrue(FSAtomicTempOwnerIsGone(RegExReplace(Given, "^.*\\(.*\.toml\.)\d+", "$14294967295"), Name), "a working file left by a crash is known by its name: " . Given)
		for Native in [true, false] {
			Lost := Path . ".4294967295-1.tmp"
			FileAppend("lost", Lost), FileSetTime("20200101", Lost)
			AssertEqual("1 0", (Native ? _PersonalTomlWriteAtomic(Path, "new") : Write(0, 1, 1)) . " " . Left(), "and removed by the next save")
		}
		_PersonalTomlWriteLeaseRelease(Lease)
	}
	_PRS_WithFile("old", Body)
}
Test("personal write: given steps are held to the same questions (personal-interruptions)", _PIN_GivenSteps)

; The disk took the new file but did not confirm it: that is not « nothing changed ».
_PIN_Unconfirmed() {
	Body(Path, Logged) {
		Told := []
		Replace(This, Target, Text, Suffix, &Detail, StageFn, Before, Admission, Existing, &Publication) {
			Detail := "no answer", Publication := { renamed: true, durable: Durable }
			return 0
		}
		Report(What, Notify, Detail, Unchanged) => (Told.Push(What . "|" . Notify . "|" . Detail . "|" . Unchanged), false)
		Write() {
			AssertFalse(FSWriteReplaceOwned.HasOwnProp("Call"))
			FSWriteReplaceOwned.DefineProp("Call", { Call: Replace })
			try return _HUI_With([[ConfigReportPersistenceFailure, Report]], () => _PersonalTomlWriteAtomic(Path, "new"))
			finally FSWriteReplaceOwned.DeleteProp("Call")
		}
		Durable := false
		AssertTrue(Write() == false)
		AssertEqual("personal hotstring publication|0|A native replacement occurred without complete durable acknowledgement. Verify the current image and reload its opening receipt if stale. no answer|0", _JoinParts(Told))
		AssertEqual("", _PRS_Take(Logged))
		Durable := true
		AssertTrue(Write() == false && Told.Length == 1)
		AssertEqual("PersonalToml: Owned personal publication was refused: no answer. No target was replaced.", _PRS_Take(Logged))
	}
	_PRS_WithFile("old", Body)
}
Test("personal write: a file the disk did not confirm is reported as changed (personal-interruptions)", _PIN_Unconfirmed)

_PIN_InformationSave() {
	Body(Path, Logged) {
		global ScriptInformation, HSE_RuntimeDecisionGeneration
		ReadPersonalInfoToml(Path)
		Owner := _PersonalInfoCaptureEditorSource(Path), Before := FSReadUtf8Exact(Path)
		Save(Change, Source?) => PersonalInfoCommitValues(Path, Map("city", "Rome"), , , , () => (Change.Call(), true), Source?)
		Typed() {
			global HSE_RuntimeDecisionGeneration
			HSE_RuntimeDecisionGeneration += 1
		}
		Moved() => ScriptInformation["PersonalInfoTomlPath"] := Path . "2"
		AssertTrue(Save(Typed, Owner) == false && FSReadUtf8Exact(Path) == Before, "the driver changed under the window")
		AssertTrue(Save(Moved) == false && FSReadUtf8Exact(Path) == Before, "the user chose another file")
		AssertEqual("city=Lyon first_name= / c=city", _PIF_Known())
		ScriptInformation["PersonalInfoTomlPath"] := Path
		AssertTrue(Save(Typed) == true)
	}
	_PIF_With("[info]`ncity = 'Lyon'", Body)
}
Test("personal information: a change during a save stops it (personal-interruptions)", _PIN_InformationSave)

; A small change starts from the file, not from what was read before.
_PIN_FreshPatch() {
	Body(Path, Logged) {
		AssertEqual("old", ReadTomlFile(Path))
		FileOpen(Path, "w", "UTF-8-RAW").Write("mine")
		AssertTrue(_PersonalTomlCommitPatch(Path, (Text) => Text . "+") == true)
		AssertEqual("mine+", FSReadUtf8Exact(Path))
	}
	_PRS_WithFile("old", Body)
}
Test("personal write: a small change keeps what the user wrote meanwhile (personal-interruptions)", _PIN_FreshPatch)

_PIN_SuggestionsFollow() {
	Body(Path, Logged) {
		Calls := []
		Quiet := [[HotstringsPersonalSections, (*) => []], [HotstringsLoadPersonalSections, (*) => 0], [HotstringPrefixWatcherRebuildIndex, (*) => Calls.Push("rebuilt")],
			[LoggerDebug, (Tag, Text) => Calls.Push(Tag . ": " . Text)]]
		Run() {
			loop 2
				ReloadPersonalHotstrings()
			Started := A_TickCount
			while Calls.Length < 3 && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
				Sleep(1)
			SetTimer(HotstringPrefixWatcherRebuildIndex, 0)
			Text := _JoinParts(Calls)
			_TomlUnreadableFiles[Path] := true
			return Text . " / " . _EXP_Answer(ReloadPersonalHotstrings)
		}
		Armed := "PersonalToml: Preview-index resync armed after reloading the personal hotstrings."
		AssertEqual(Armed . " " . Armed . " rebuilt / OSError: the saved file could not be read", _HUI_With(Quiet, Run), "twice in a row: once")
		SetTimer(HotstringPrefixWatcherRebuildIndex, 0)
	}
	_PRS_WithFile("[[a]]", Body)
}
Test("personal reload: the suggestions follow a moment later, once (personal-interruptions)", _PIN_SuggestionsFollow)
