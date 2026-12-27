; tests/unit/hotstrings/engine/personal/saving/test_information_save_edges.ahk

; ==============================================================================
; MODULE: Saving The Personal Information, Edge By Edge
; DESCRIPTION:
; What is given is what is written, also when the caller holds the keyboard; a
; save that lost its place says so, and the first file is made where it is asked.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ What is written =======
; ==================================
; ==================================

_PIE_HeldKeys() {
	Body(Path, Logged) {
		Saves(Save) {
			Critical("On")
			try Answer := _EXP_Answer(Save), Held := A_IsCritical > 0
			finally Critical("Off")
			AssertTrue(Held, "the caller stays uninterrupted")
			return Answer . " " . StrReplace(FSReadUtf8Exact(Path), "`r`n", "|")
		}
		AssertExact('1 [info]|city = "Nice"|[letters]|n = "city"|', Saves(() => WritePersonalInfoToml(Path, Map("city", "Nice"), Map("n", "city"))), "both are given")
		AssertExact('1 [info]|city = "Rome"|[letters]|c = "city"|', Saves(() => WritePersonalInfoToml(Path, Map("city", "Rome"))), "the usual letters")
		AssertExact('1 [info]|city = "Paris"|first_name = ""|[letters]|x = "city"|', Saves(() => WritePersonalInfoToml(Path, , Map("x", "city"))), "the known information")
	}
	_PIF_With("[info]", Body)
}
Test("personal information: a save writes what it is given, whoever holds the keys (information-save-edges)", _PIE_HeldKeys)

_PIE_GivenSteps() {
	Body(Path, Logged) {
		Seen := []
		Writer(Stage, Text) => (Seen.Push(_ConfigWriteLeaseCurrent(Path).kind), FSWriteDurable(Stage, Text))
		AssertTrue(WritePersonalInfoToml(Path, Map("city", "Nice"), Map(), Writer) == true)
		AssertExact("personal-toml-personal-info-writer", _JoinParts(Seen), "the holder of the file says what it does")
		Before := FSReadUtf8Exact(Path)
		AssertTrue(WritePersonalInfoToml(Path, Map("city", "Rome"), Map(), 0, (*) => (Seen.Push("replace"), 0)) == false, "the replace given refuses")
		AssertExact("replace", Seen[2])
		AssertExact(Before, FSReadUtf8Exact(Path))
	}
	_PIF_With("[info]", Body)
}
Test("personal information: a save uses each step it is given (information-save-edges)", _PIE_GivenSteps)

_PIE_PlaceMoved() {
	Body(Path, Logged) {
		Read(File) {
			Source := Func.Prototype.Call.Call(_PersonalInfoReadWriteSource, File)
			ScriptInformation["PersonalInfoTomlPath"] := Path . "2"
			return Source
		}
		AssertTrue(_HUI_With([[_PersonalInfoReadWriteSource, Read]], () => WritePersonalInfoToml(Path, Map("city", "Nice"), Map())) == false)
		AssertExact("PersonalToml: Refusing to write 'FILE': its current identity source could not be retained.", _PRS_Take(Logged))
		AssertExact("[info]", FSReadUtf8Exact(Path))
	}
	_PIF_With("[info]", Body)
}
Test("personal information: a place chosen while the file is read stops the save at once (information-save-edges)", _PIE_PlaceMoved)





; =================================
; =================================
; ======= 2/ The first file =======
; =================================
; =================================

_PIE_AtTheRoot() {
	Body(Path, Logged) {
		Asked := [], File := "\ergopti-" . A_ScriptHwnd . "-" . A_TickCount . ".toml"
		_HUI_With([[WritePersonalInfoToml, (Target) => (Asked.Push(Target), true)]], () => EnsurePersonalInfoTomlFile(File))
		AssertExact(File, _JoinParts(Asked), "the root of a disk is always there")
		AssertTrue(RegExMatch(_PRS_Take(Logged), "^\w+: \QPersonal info file created from defaults at '" . File . "'.\E$") == 1, "the log names the file, once")
	}
	_PIF_With("", Body)
}
Test("personal information: the first file may be at the root of a disk (information-save-edges)", _PIE_AtTheRoot)
