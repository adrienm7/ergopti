; tests/unit/ai/ui_mutation/api_entries/test_apisurv_ids.ahk

; ==============================================================================
; MODULE: API Entries Mutation Tests: ids, retired windows and relative folders
; DESCRIPTION:
; A lookup by id never takes an entry that has none, the removal question names
; the id when no entry carries it, a probe window retired by a newer probe is
; destroyed, and a relative configuration folder is created before writing.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Lookups by id =========
; ==================================
; ==================================

; An entry without an id, whatever id is looked up, is never that entry.
_APISURV_ValidationSkipsIdless() {
	AP2_Run(Body)
	Body(World) {
		global _LLM_Menu
		_LLM_Menu["api_entries"] := [Map("Provider", "openai", "Model", "stray")]
		Owner := LLM_AuxBegin("api_validation:mutated")
		Heard := []
		AssertEqual(false, _LLM_Menu_OnApiValidationDone(true, "Name", "mutated", Owner, (*) => Heard.Push(1)))
		AssertEqual(0, Heard.Length, "no outcome is published for an entry that is not listed")
		AssertTrue(LLM_AuxIsCurrent(Owner), "the refusal leaves the owner to its caller")
	}
}
Test("apisurv ids: a validation never settles on an entry without id", _APISURV_ValidationSkipsIdless)

_APISURV_VerdictSkipsIdless() {
	AP2_Run(Body)
	Body(World) {
		global _LLM_Menu
		_LLM_Menu["api_entries"] := [Map("Provider", "openai", "Model", "stray")]
		Owner := LLM_AuxBegin("api_test:mutated")
		AssertEqual(false, _LLM_Menu_OnApiTestDone(true, "reply", "mutated", "Name", A_TickCount, Owner, World.Notify))
		AssertEqual(0, World.Notices.Length, "no verdict is told for an entry that is not listed")
		AssertEqual(0, World.Boxes.Length)
	}
}
Test("apisurv ids: a verdict never settles on an entry without id", _APISURV_VerdictSkipsIdless)

_APISURV_ProbeSkipsIdless() {
	_AP2D_Run(Body)
	Body(World) {
		global _LLM_Menu
		_LLM_Menu["api_entries"] := [Map("Provider", "openai", "Model", "stray")]
		AssertEqual(false, _LLM_Menu_TestActiveApiEntry(World.Notify, "mutated"))
		AssertEqual(1, World.Notices.Length)
		AssertEqual(t("menu.llm.api_no_entry"), World.Notices[1][2]["body"], "the probe finds no such entry")
		_AP2D_AssertUntouched(World, "a probe of an unlisted id")
	}
}
Test("apisurv ids: a probe never takes an entry without id", _APISURV_ProbeSkipsIdless)

; Runs the removal up to its question, answered No, with a source owner that
; vouches for the menu as it stands: the real one only vouches for a selection
; that names a listed entry.
_APISURV_RemovalTitle(Entries, ActiveId) {
	Titles := []
	AP2_Run(Body)
	Body(World) {
		global _LLM_Menu
		_LLM_Menu["api_entries"] := Entries
		_LLM_Menu["api_entry_id"] := ActiveId
		Prototype := LLM_Menu_ApiPrivateSourceOwner.Prototype
		Capture := Prototype.GetOwnPropDesc("Capture"), Current := Prototype.GetOwnPropDesc("Current")
		Prototype.DefineProp("Capture", {Call: (Self) => LLM_Menu_ApiPrivateSourceReceipt()})
		Prototype.DefineProp("Current", {Call: (Self, Receipt) => true})
		try AssertEqual(false, _LLM_Menu_RemoveActiveApiEntry(Map("confirm",
			(Text, Title, Options) => (Titles.Push(Title), "No"))), "No keeps the entry")
		finally {
			Prototype.DefineProp("Capture", Capture)
			Prototype.DefineProp("Current", Current)
		}
		AssertEqual(0, World.Lines.Length, "a canceled removal is no failure")
	}
	AssertEqual(1, Titles.Length, "one question")
	return Titles[1]
}

_APISURV_RemovalNamesUnlistedId() {
	AssertEqual(StrReplace(t("menu.llm.api_remove_confirm_title"), "%s", "gone"),
		_APISURV_RemovalTitle([AP2_Entry()], "gone"), "an unlisted selection is named by its id")
}
Test("apisurv ids: the removal question names an unlisted selection by its id", _APISURV_RemovalNamesUnlistedId)

_APISURV_RemovalSkipsIdless() {
	Chosen := AP2_Entry("mutated")
	Title := _APISURV_RemovalTitle([Map("Provider", "openai", "Model", "stray"), Chosen], "mutated")
	AssertContains(Title, "model-mutated", "the question names the selected entry")
	AssertFalse(InStr(Title, "stray") > 0, "not the entry without id listed before it")
}
Test("apisurv ids: the removal question never names an entry without id", _APISURV_RemovalSkipsIdless)





; =========================================
; =========================================
; ======= 2/ Retired Probe Windows ========
; =========================================
; =========================================

; A newer probe takes the published place while the window of the first opens:
; only the first one can close that window.
_APISURV_SupersededWindow(At) {
	global _LLM_Menu_ApiTestProgress
	Newer := Map("entry", "newer")
	Supersede := () => _LLM_Menu_ApiTestProgress := Newer
	OnCreate := (Window) => At == "create" ? Supersede.Call() : Window.OnShow := Supersede
	_APIENT_WithWindows(OnCreate, Body)
	Body(Windows) {
		AssertEqual(false, _LLM_Menu_ApiTestProgressShow("e", "Entry"))
		AssertEqual(1, Windows.Length)
		AssertEqual(1, Windows[1].Destroyed, "the superseded window is closed")
		AssertEqual(At == "show" ? 1 : 0, Windows[1].Shown.Length)
		AssertTrue(_LLM_Menu_ApiTestProgress == Newer, "the newer probe keeps its place")
	}
}
Test("apisurv window: a probe superseded while its window is created closes it",
	_APISURV_SupersededWindow.Bind("create"))
Test("apisurv window: a probe superseded while its window is shown closes it",
	_APISURV_SupersededWindow.Bind("show"))





; =====================================
; =====================================
; ======= 3/ Relative Folder ==========
; =====================================
; =====================================

_APISURV_RelativeFolder() {
	AP2_Run(Wired)
	Wired(World) => AP2_WithFolder(Body)
	Body(Dir) {
		global ConfigurationFile
		Previous := A_WorkingDir
		SetWorkingDir(Dir)
		try {
			; The name is a valid folder name like any other.
			ConfigurationFile := "mutated\config.toml"
			AssertEqual(true, _LLM_Menu_PersistApiEntries(Map("api_entries", [])), "the folder is created")
			AssertEqual("[]", FSReadUtf8Exact(Dir . "\mutated\api_entries.json"))
		} finally SetWorkingDir(Previous)
	}
}
Test("apisurv write: a relative configuration folder is created before the file", _APISURV_RelativeFolder)
