; tests/unit/hotstrings/engine/catalogue/files/test_override_guards.ahk

; ==============================================================================
; MODULE: Guards Around the Override File
; DESCRIPTION:
; What is not asked, opened or removed when the answer is already known, the
; order of the names a save writes, and the settings that could not remember the
; file they were written to.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The start =======
; ============================
; ============================

; Without a folder of its own the start reads the driver's shared one.
_OGD_SharedFolder() {
	global _SharedDir
	Saved := _SharedDir, Folder := RTrim(_LCT_TempDir(), "\")
	try {
		_SharedDir := Folder
		AssertExact("Error: _shared/hotstrings/data/catalogue/defaults.toml introuvable ou vide : " . Folder . "\hotstrings\data\catalogue\defaults.toml",
			_EXP_Answer(() => HotstringsConfigLoadSharedDefaults()))
		_SharedDir := unset
		AssertExact("Error: _shared/hotstrings/data/catalogue/defaults.toml introuvable ou vide : \hotstrings\data\catalogue\defaults.toml",
			_EXP_Answer(() => HotstringsConfigLoadSharedDefaults()), "no folder is made up before the driver's is known")
	} finally {
		_SharedDir := Saved
		DirDelete(Folder, true)
	}
}
Test("override guards: the shared defaults come from the driver's folder (override-guards)", _OGD_SharedFolder)

; A color that was never loaded stops the start like an empty one.
_OGD_ColorNeverLoaded() {
	global UI_AI_LOADING_HEX, HOTSTRINGS_CATEGORY_DEFAULT_COLORS
	Saved := UI_AI_LOADING_HEX, Colors := HOTSTRINGS_CATEGORY_DEFAULT_COLORS
	try {
		HOTSTRINGS_CATEGORY_DEFAULT_COLORS := Map(), UI_AI_LOADING_HEX := unset
		AssertContains(_EXP_Answer(HotstringsConfigLoadLlmPredictionColor), "UI_AI_LOADING_HEX not loaded")
		AssertEqual(0, HOTSTRINGS_CATEGORY_DEFAULT_COLORS.Count)
	} finally UI_AI_LOADING_HEX := Saved, HOTSTRINGS_CATEGORY_DEFAULT_COLORS := Colors
}
Test("override guards: an AI color never loaded stops the start (override-guards)", _OGD_ColorNeverLoaded)





; ==================================
; ==================================
; ======= 2/ Before a saving =======
; ==================================
; ==================================

; Settings that are already out of date are refused without asking whose turn
; it is to write.
_OGD_NotAsked() {
	Body(Path, Logged) {
		Mine := _HotstringsOverrides, Receipt := _HotstringsOverrideSourceFor(Mine, Path), Asked := []
		Other := _ParseOverrides(Path), Fresh := _HotstringsOverrideSourceFor(Other, Path)
		Allow(*) => (Asked.Push("asked"), 1)
		Memory(Owner, Origin, Live) => _HUI_With([[_HotstringsAuthorizeOverrideCommit, Allow]],
			() => _HotstringsOverrideCommitMemoryCurrent(Owner, Origin, Path, Live, {}) ? 1 : 0)
		AssertExact("1 asked", Memory(Mine, Receipt, true) . " " . _PRS_Take(Asked), "control: settings in use")
		AssertExact("0 ", Memory(Mine, Fresh, false) . " " . _PRS_Take(Asked), "the origin of other settings")
		AssertExact("0 ", Memory(Other, Fresh, true) . " " . _PRS_Take(Asked), "settings that are not in use")
		Source(Origin) => _HotstringsOverrideCommitSourceCurrent(Mine, Origin, Path, Allow, true, false) ? 1 : 0
		AssertExact("1 asked", Source(Receipt) . " " . _PRS_Take(Asked), "control: their own origin")
		AssertExact("0 ", Source(Fresh) . " " . _PRS_Take(Asked), "the caller is not asked for nothing")
	}
	_ORL_With("[rolls]`npriority = 1`n", Body)
}
Test("override guards: out of date settings ask nobody (override-guards)", _OGD_NotAsked)

_OGD_Losses() {
	Body(Path, Logged) {
		Opened := []
		_EXP_WithPorts(Map(_HotstringsOverrideReadDocument, (*) => (Opened.Push("opened"), Map())),
			() => AssertExact("ok", (_HotstringsOverrideSourceIsRepresentable(Path . ".none", &Why) ? "ok" : "lost") . Why))
		AssertEqual(0, Opened.Length, "an absent file is not opened")
		; Characters that look like a number are still the user's text.
		Of(Word, Consumed) => { Word: Word, Consumed: Consumed }
		Kept(Receipt) => _HotstringsOverrideSourceIsRepresentable(Path, &Why, Receipt) ? "ok" : Why
		Older := "legacy delimiter strings have no matching durable migration receipt"
		_ORL_Write(Path, "[__global__]`nword_delimiters = '1'`nconsumed_delimiters = '2'`n")
		AssertExact("ok", Kept(Of("1", "2")))
		AssertExact(Older, Kept(Of(1, "2")), "a number is no receipt of the word delimiters")
		AssertExact(Older, Kept(Of("1", 2)), "nor of the consumed ones")
	}
	_ORL_With("", Body)
}
Test("override guards: only the exact older delimiters may leave the file (override-guards)", _OGD_Losses)





; =========================
; =========================
; ======= 3/ Saving =======
; =========================
; =========================

; Names keep one alphabetical order, whatever their case.
_OGD_Order() {
	Body(Path, Logged) {
		Live := _HotstringsOverrides
		Record(Color) => { Delay: "", Color: Color, ShowTooltip: "" }
		Category(Color) {
			Made := Record(Color)
			Made.Sections := Map()
			return Made
		}
		Live["Beta"] := Category("1"), Live["alpha"] := Category("2"), Live["gamma"] := Category("")
		Live["alpha"].Sections["Two"] := Record("3"), Live["alpha"].Sections["one"] := Record("4"), Live["alpha"].Sections["void"] := Record("")
		AssertTrue(_SaveOverrides() == true)
		Text := FSReadUtf8Exact(Path)
		AssertExact('[alpha]`ncolor = "2"`n`n[alpha.one]`ncolor = "4"`n`n[alpha.Two]`ncolor = "3"`n`n[Beta]`ncolor = "1"`n`n', SubStr(Text, InStr(Text, "[alpha]")),
			"in order, and a record without a rank gets none")
	}
	_ORL_With("", Body)
}
Test("override guards: a save writes names in one order whatever their case (override-guards)", _OGD_Order)

; Settings read apart, with their own origin, are saved without being in use.
_OGD_ReadApart() {
	Body(Path, Logged) {
		Apart := _ParseOverrides(Path)
		Apart["rolls"].Priority := 8
		AssertTrue(_SaveOverrides(Apart, , , Path, , , , _HotstringsOverrideSourceFor(Apart, Path)) == true, _PRS_Take(Logged))
		AssertEqual(8, _ParseOverrides(Path)["rolls"].Priority)
		AssertEqual(3, _HotstringsOverrides["rolls"].Priority, "the settings in use are left alone")
	}
	_ORL_With("[rolls]`npriority = 3`n", Body)
}
Test("override guards: settings read apart are saved on their own origin (override-guards)", _OGD_ReadApart)

; A caller that writes the file itself needs no place worked out for the driver's
; own way of writing.
_OGD_OwnWriter() {
	Body(Path, Logged) {
		Resolved := []
		Write(Stage, Text) => (_ORL_Write(Stage, Text), 1)
		Move(Stage, Target) => (FileMove(Stage, Target, true), 1)
		Resolve(File) {
			Resolved.Push(File)
			throw Error("no luck")
		}
		_HotstringsOverrides["rolls"].Priority := 8
		_HUI_With([[FSResolveAbsolutePath, Resolve]], () => AssertTrue(_SaveOverrides(_HotstringsOverrides, Write, Move) == true, "saved by the caller's own steps"))
		AssertEqual(0, Resolved.Length)
		AssertContains(FileRead(Path, "UTF-8"), "priority = 8")
	}
	_ORL_With("[rolls]`npriority = 3`n", Body)
}
Test("override guards: a caller's own writing keeps the place it was given (override-guards)", _OGD_OwnWriter)

; The driver's own writing owns its copy: a save whose text cannot be read back
; reports it and removes nothing by name.
_OGD_OwnCopy() {
	Body(Path, Logged) {
		Calls := []
		Publish(_This, Target, Text, Suffix, &Detail, StageFn, Preflight, Admission, Replaces, &Publication) {
			Detail := "", Publication := { renamed: true, durable: true }
			_ORL_Write(Target . Suffix, "another copy")
			Calls.Push(Target . Suffix)
			return 1
		}
		_HUI_With([[ConfigReportPersistenceFailure, (*) => 0]],
			() => _EXP_WithPorts(Map(FSWriteReplaceOwned, Publish), () => AssertTrue(_SaveOverrides() == 0)))
		AssertExact("another copy", FileExist(Calls[1]) ? FileRead(Calls[1], "UTF-8") : "removed")
	}
	_ORL_With("[rolls]`npriority = 3`n", Body)
}
Test("override guards: a copy the driver did not make is not removed (override-guards)", _OGD_OwnCopy)

; The caller took the settings, but their new origin could not be noted: the next
; save would be refused, so this one is not reported as good.
_OGD_OriginNotNoted() {
	Body(Path, Logged) {
		Write(Stage, Text) => (_ORL_Write(Stage, Text), 1)
		Move(Stage, Target) => (FileMove(Stage, Target, true), 1)
		Bind(*) {
			throw Error("no luck")
		}
		_HotstringsOverrides["rolls"].Priority := 8
		_HUI_With([[_HotstringsOverrideBindSource, Bind]],
			() => AssertTrue(_SaveOverrides(_HotstringsOverrides, Write, Move, , , (*) => 1) == false))
		AssertExact("ERROR HotstringsConfig: Override file 'FILE' was replaced but live publication raised: no luck. Reload is required.", _PRS_Take(Logged))
	}
	_ORL_With("[rolls]`npriority = 3`n", Body)
}
Test("override guards: settings without their new origin are reported (override-guards)", _OGD_OriginNotNoted)
