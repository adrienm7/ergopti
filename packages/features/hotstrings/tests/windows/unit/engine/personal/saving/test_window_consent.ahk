; tests/unit/hotstrings/engine/personal/saving/test_window_consent.ahk

; ==============================================================================
; MODULE: A Window Saves What It Showed
; DESCRIPTION:
; An editor window may only replace the file it was opened on, while the file
; still holds what the window showed. Anything else changed since: no save.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Hotstrings editor =======
; ====================================
; ====================================

; Runs Body(Source, Path, Window) with a hidden editor window opened on a file
; holding « [[a]] ».
_PWC_WithEditor(Body) => _PRS_WithFile("[[a]]", (Path, _) => _PWC_Opened(Path, Body))

; The same on the file Path as it is.
_PWC_Opened(Path, Body) {
	global _HsEdWeb_OpeningSource, _HsEdWeb_SessionEpoch, _HsEdWeb_Gui
	Saved := [_HsEdWeb_OpeningSource, _HsEdWeb_SessionEpoch, IsSet(_HsEdWeb_Gui) ? _HsEdWeb_Gui : unset]
	Window := Gui()
	try {
		Source := _PersonalTomlReadOpeningImage(Path)
		for Key, Value in Map("window", Window, "epoch", 7, "kind", "webview", "ready", true)
			Source[Key] := Value
		_HsEdWeb_OpeningSource := Source, _HsEdWeb_SessionEpoch := 7, _HsEdWeb_Gui := Window
		return Body.Call(Source, Path, Window)
	} finally {
		_HsEdWeb_OpeningSource := Saved[1], _HsEdWeb_SessionEpoch := Saved[2], _HsEdWeb_Gui := Saved.Has(3) ? Saved[3] : unset
		Window.Destroy()
	}
}

; Asks Check once for each value of Wrong[key] put in Source, then puts it back.
_PWC_Refuses(Source, Wrong, Check) {
	for Key, Values in Wrong {
		Kept := Source[Key]
		for Value in Values {
			Source[Key] := Value
			AssertTrue(Check.Call() == false, Key . " " . A_Index)
		}
		Source.Delete(Key)
		AssertTrue(Check.Call() == false, "no " . Key)
		Source[Key] := Kept
	}
	AssertTrue(Check.Call() == true, "all is as it was")
}

_PWC_SameWindow() {
	Body(Source, Path, Window) {
		global _HsEdWeb_OpeningSource, _HsEdWeb_SessionEpoch, _HsEdWeb_Gui
		Identity() => _PersonalTomlOpeningSessionIdentity(Source)
		Other := Gui()
		_PWC_Refuses(Source, Map("admitted", [0, 2, "1"], "window", [0, Other, Map()], "epoch", [0, "7", 8], "kind", ["native", 3]), Identity)
		_PWC_Refuses(Source, Map("ready", [0, 2, "1"]), () => _PersonalTomlOpeningSessionCurrent(Source))
		AssertTrue(_PersonalTomlOpeningSessionIdentity(0) == false && _PersonalTomlOpeningSessionIdentity(Source.Clone()) == false, "another opening of the same file")
		_HsEdWeb_SessionEpoch := 8, AssertTrue(Identity() == false), _HsEdWeb_SessionEpoch := 7
		_HsEdWeb_Gui := Other, AssertTrue(Identity() == false)
		_HsEdWeb_Gui := unset, AssertTrue(Identity() == false, "the window is closed"), _HsEdWeb_Gui := Window
		_HsEdWeb_OpeningSource := false, AssertTrue(Identity() == false), _HsEdWeb_OpeningSource := Source
		Source.Delete("epoch"), _HsEdWeb_SessionEpoch := 1
		AssertTrue(Identity() == false, "a window without a number is not the first one"), Source["epoch"] := 7, _HsEdWeb_SessionEpoch := 7
		AssertTrue(Identity() == true)
		Source["epoch"] := 0, _HsEdWeb_SessionEpoch := 0
		AssertTrue(Identity() == false, "no session has number 0")
		Other.Destroy()
	}
	_PWC_WithEditor(Body)
}
Test("editor consent: only the window now open may save (editor-window-consent)", _PWC_SameWindow)

_PWC_SameFile() {
	Body(Source, Path, Window) {
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path)
		Matches() => _PersonalTomlOpeningImageMatches(Source, Path, Lease)
		_PWC_Refuses(Source, Map("path", ["", 3, Path . "x"], "ready", [0]), () => _PersonalTomlOpeningAuthority(Source, Path, Lease))
		_PWC_Refuses(Source, Map("content", [3, "[[A]]", ""], "present", [0, 2, "1"]), Matches)
		AssertTrue(_PersonalTomlOpeningAuthority(Source, Path, 0) == false && _PersonalTomlOpeningAuthority(Source, Path . "x", Lease) == false)
		Model := () => _PRS_Model()
		AssertTrue(WritePersonalToml(Model(), , , , , Lease, Source.Clone()) == false && FSReadUtf8Exact(Path) == "[[a]]", "a window that is not the one open")
		FileOpen(Path, "w", "UTF-8-RAW").Write("[[a]] # mine")
		AssertTrue(Matches() == false, "the file changed since")
		AssertTrue(WritePersonalToml(Model(), , , , , Lease, Source) == false && FSReadUtf8Exact(Path) == "[[a]] # mine", "the user's change stays")
		Source["content"] := "[[a]] # mine"
		AssertTrue(WritePersonalToml(Model(), , , , , Lease, Source) == true)
		AssertTrue(Source["content"] == FSReadUtf8Exact(Path) && Source["present"] == 1, "the window now holds what it saved")
		Late(Stage, Text) => (FSWriteDurable(Stage, Text), FileOpen(Path, "w", "UTF-8-RAW").Write("late"), 1)
		AssertTrue(WritePersonalToml(Model(), Late, , , , Lease, Source) == false && FSReadUtf8Exact(Path) == "late", "changed while the new text was written")
		FileDelete(Path)
		AssertTrue(Matches() == false, "or deleted")
		Source["present"] := 0, Source["content"] := ""
		AssertTrue(Matches() == true, "opened on no file, still none")
		AssertTrue(WritePersonalToml(Model(), , , , , Lease, Source) == true && Matches() == true, "the first save makes the file the window's own")
		ScriptInformation["PersonalTomlPath"] := Path . "x"
		AssertTrue(_PersonalTomlOpeningAuthority(Source, Path, Lease) == false, "the user chose another file")
		_PersonalTomlWriteLeaseRelease(Lease)
	}
	_PWC_WithEditor(Body)
}
Test("editor consent: the file must still hold what the window showed (editor-window-consent)", _PWC_SameFile)

_PWC_Image() {
	Body(Path, Logged) {
		Text(Image) => _HUI_Join([Image["admitted"], Image["present"], Image["content"], Image["path"] == Path, Image.Count])
		Read(Name) => Text(_PersonalTomlReadOpeningImage(Name))
		AssertEqual("1|1|[[a]]|1|4", Read(Path))
		AssertEqual("0|0||0|4", Read("")), AssertEqual("0|0||0|4", Read(3))
		Lock := FileOpen(Path, "rw-rwd")
		try AssertEqual("0|0||1|4", Read(Path), "held by another program")
		finally Lock.Close()
		FileDelete(Path)
		AssertEqual("1|0||1|4", Read(Path), "no file is known for sure")
	}
	_PRS_WithFile("[[a]]", Body)
}
Test("editor consent: what the window was opened on (editor-window-consent)", _PWC_Image)





; ==============================
; ==============================
; ======= 2/ Information =======
; ==============================
; ==============================

_PWC_Identity() {
	Body(Path, Logged) {
		global PersonalInformation, PersonalInformationLetters, HSE_RuntimeDecisionGeneration
		AssertEqual(0, _PersonalInfoEditorAdapterSource(Path), "the file was not read yet")
		ReadPersonalInfoToml(Path)
		Critical("On")
		Owner := _PersonalInfoCaptureEditorSource(Path), Held := A_IsCritical, Critical("Off")
		AssertTrue(Held > 0 && Owner["source"] is Map && _PersonalInfoEditorAdapterSource(Path) is Map)
		Current() => _PersonalInfoEditorSourceCurrent(Owner, Path)
		_PWC_Refuses(Owner, Map("kind", ["other"], "active", [0, 2, "1"], "path", ["", 3, Path . "x"], "information", [0, Map("city", "Rome")], "letters", [0, Map()],
			"resident_info", [0, Map()], "resident_letters", [0], "generation", ["x", HSE_RuntimeDecisionGeneration + 1], "source", [0, Map()], "web_epoch", ["x"],
			"configured_key", ["", 3, "other"]), Current)
		Source := Owner["source"]
		_PWC_Refuses(Source, Map("admitted", [0, 2, "1"], "present", [2, "1"], "bytes", [0], "target_key", ["", 3, "x"], "configured_key", ["", 3, "x"]), Current)
		AssertTrue(_PersonalInfoEditorSourceCurrent(0, Path) == false && _PersonalInfoEditorSourceCurrent(Owner, "") == false && _PersonalInfoEditorSourceCurrent(Owner, 3) == false)
		HSE_RuntimeDecisionGeneration += 1, AssertTrue(Current() == false, "the driver changed since"), HSE_RuntimeDecisionGeneration -= 1
		Kept := PersonalInformation, PersonalInformation := Kept.Clone(), AssertTrue(Current() == false), PersonalInformation := Kept
		Kept := PersonalInformationLetters, PersonalInformationLetters := Kept.Clone(), AssertTrue(Current() == false), PersonalInformationLetters := Kept
		PersonalInformation["city"] := "Rome", AssertTrue(Current() == false), PersonalInformation["city"] := "Lyon"
		ScriptInformation["PersonalInfoTomlPath"] := Path . "x", AssertTrue(Current() == false && _PersonalInfoEditorPathCurrent(Owner) == false)
		ScriptInformation["PersonalInfoTomlPath"] := "", AssertTrue(_PersonalInfoEditorPathCurrent(Owner) == false)
		ScriptInformation["PersonalInfoTomlPath"] := Path, AssertTrue(_PersonalInfoEditorPathCurrent(Owner) == true && _PersonalInfoEditorPathCurrent(0) == false)
		Owner["web_epoch"] := 5
		Asked := []
		Answer := _HUI_With([[_PiEdWeb_EditorSourceCurrent, (Epoch, Given) => (Asked.Push(Epoch, Given == Owner), "asked")]], Current)
		AssertEqual("asked 5 1", Answer . " " . _JoinParts(Asked), "a page answers for its own window")
	}
	_PIF_With("[info]`ncity = 'Lyon'", Body)
}
Test("information consent: only what the window showed may be replaced (editor-window-consent)", _PWC_Identity)

_PWC_IdentityFile() {
	Body(Path, Logged) {
		global _ReadPersonalInfoTomlCache, PersonalInformation
		ReadPersonalInfoToml(Path)
		Owner := _PersonalInfoCaptureEditorSource(Path)
		Equal(Changes := Map()) {
			Seen := _PersonalInfoReadWriteSource(Path)
			for Key, Value in Changes
				Seen[Key] := Value
			return _PersonalInfoEditorSourcesEqual(Owner["source"], Seen)
		}
		AssertTrue(Equal() == true)
		for Changes in [Map("present", 0, "bytes", Buffer(0)), Map("target_key", "x"), Map("configured_key", "x"), Map("bytes", Buffer(3, 0)), Map("admitted", 0)]
			AssertTrue(Equal(Changes) == false, "change " . A_Index)
		AssertTrue(_PersonalInfoEditorReceiptValid(Map("admitted", 1, "present", 0, "bytes", Buffer(1), "target_key", "a", "configured_key", "a")) == false, "no file has no text")
		AssertTrue(PersonalInfoCommitValues(Path, Map("city", "Nice"), , , , , Owner) == true)
		AssertTrue(PersonalInfoCommitValues(Path, Map("city", "Rome"), , , , , Owner) == false, "a second save from the same picture")
		AssertTrue(InStr(FSReadUtf8Exact(Path), '"Nice"') > 0)
		_ReadPersonalInfoTomlCache := false, ReadPersonalInfoToml(Path)
		Owner := _PersonalInfoCaptureEditorSource(Path)
		FileAppend("# mine", Path, "UTF-8-RAW")
		AssertTrue(PersonalInfoCommitValues(Path, Map("city", "Rome"), , , , , Owner) == false && InStr(FSReadUtf8Exact(Path), "# mine"), "the user's change stays")
		AssertTrue(_PersonalInfoCaptureEditorSource(Path . "x")["source"] == 0 && _PersonalInfoCaptureEditorSource(Path . "x", true)["source"]["present"] == 0, "a file that does not exist")
		ReadPersonalInfoToml(Path)
		AssertTrue(_PersonalInfoCaptureEditorSource(Path, true)["source"]["present"] == 1)
		PersonalInformation["city"] := "Rome"
		AssertTrue(_PersonalInfoCaptureEditorSource(Path, true)["source"] == 0, "the driver no longer holds what the file says")
		AssertEqual("x", _PersonalInfoCaptureEditorSource(Path, false, "x")["configured_key"])
		AssertTrue(_PersonalInfoReadWriteSource("")["admitted"] == false && _PersonalInfoReadWriteSource(3)["admitted"] == false)
		ScriptInformation["PersonalInfoTomlPath"] := ""
		AssertTrue(_PersonalInfoReadWriteSource(Path)["admitted"] == false && WritePersonalInfoToml(Path) == false)
		AssertTrue(InStr(_PRS_Take(Logged), "PersonalToml: Refusing to write 'FILE': its current identity source could not be retained.") > 0)
	}
	_PIF_With("[info]`ncity = 'Lyon'", Body)
}
Test("information consent: a file changed since is never replaced (editor-window-consent)", _PWC_IdentityFile)
