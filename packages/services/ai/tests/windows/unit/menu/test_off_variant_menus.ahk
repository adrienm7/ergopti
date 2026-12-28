; tests/unit/ai/menu/test_off_variant_menus.ahk

; ==============================================================================
; MODULE: AI-Off Variant Menus (Windows)
; DESCRIPTION:
; The snapshot of the AI and agent submenus: how the published menus are recorded,
; read back for the same start only, and shown grayed but for the rows that work.
; Real native menus are walked, none is ever opened.
;
; ROOT CAUSE ENCODED:
; The variant shows menus it did not build. A row recorded at the wrong depth, a
; lost check mark or a grayed switch left live shows settings the driver does not
; have.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Recording =======
; ============================
; ============================

; An AI menu: a plain row, a checked one, a separator, a grayed one and a submenu.
_LAOM_Menu() {
	Target := Menu(), Child := Menu()
	Child.Add("Deep | row", (*) => 0), Child.Add("Other", (*) => 0), Child.Check("Other")
	Target.Add("On", (*) => 0), Target.Add("Marked", (*) => 0), Target.Check("Marked"), Target.Add()
	Target.Add("Grey", (*) => 0), Target.Disable("Grey"), Target.Add("More", Child)
	return Target
}

global _LAOM_ROWS := "menu|llm|0|0|On`nmenu|llm|0|8|Marked`nmenu|llm|0|2048|`nmenu|llm|0|3|Grey`nmenu|llm|0|16|More`n"
	. "menu|llm|1|0|Deep | row`nmenu|llm|1|8|Other`n"

_LAOM_Dump() {
	global _LAOM_ROWS
	Target := _LAOM_Menu(), Opened := []
	Text := _LAOV_With([[MenuPopulation_OnInitPopup, (Handle, Rest*) => Opened.Push(Handle)]], _AiOffVariant_Dump.Bind("llm", Target.Handle, 0))
	AssertEqual(_LAOM_ROWS, Text, "every row with its depth, state and label")
	AssertEqual(2, Opened.Length, "a menu built at its first opening is built before it is read")
	AssertEqual(Target.Handle, Opened[1])
	AssertEqual("", _LAOV_With([[MenuPopulation_OnInitPopup, (*) => 0]], _AiOffVariant_Dump.Bind("llm", Menu().Handle, 0)))
}
Test("AI-off menus: every row is recorded after its parent", _LAOM_Dump)

_LAOM_Find() {
	Root := Menu(), Outer := Menu(), Wanted := Menu(), Decoy := Menu()
	for Item in [Wanted, Decoy]
		Item.Add("x", (*) => 0)
	Root.Add("AI", (*) => 0), Root.Add("AIs", Decoy), Root.Add("Outer", Outer), Outer.Add("AI ●", Wanted)
	AssertEqual(Wanted.Handle, _AiOffVariant_TrayChild("AI", Root.Handle), "a nested submenu, a mark after its title")
	AssertEqual(0, _AiOffVariant_TrayChild("Absent", Root.Handle))
	AssertEqual(Outer.Handle, _AiOffVariant_TrayChild("Outer", Root.Handle), "the exact title")
	AssertEqual(0, _AiOffVariant_TrayChild("uter", Root.Handle), "a title is not a part of a label")
	Tabbed := Menu()
	Tabbed.Add("AI`tCtrl+A", Decoy)
	AssertEqual(Decoy.Handle, _AiOffVariant_TrayChild("AI", Tabbed.Handle), "a shortcut may follow it")
}
Test("AI-off menus: a submenu is found by its title wherever it stands", _LAOM_Find)





; ====================================
; ====================================
; ======= 2/ The snapshot file =======
; ====================================
; ====================================

; Runs Body(Root) with these submenus published, both titles being their own names.
_LAOM_Published(Ia, Agent, Body) {
	Titles := Map(t("menu.llm.title"), Ia, t("menu.agent.title"), Agent)
	Lists := [[_AiOffVariant_TrayChild, (Title, Rest*) => Titles.Has(Title) && Titles[Title] ? Titles[Title].Handle : 0],
		[LLM_Menu_PromptChoices, () => [Map("value", "basic", "label", "A | B")]], [AiOffVariant_SnapshotKey, () => "v1|fr"],
		[LLM_Vision_BackendChoices, () => [Map("value", "api", "defaultModel", "m", "label", "C | D")]], [MenuPopulation_OnInitPopup, (*) => 0]]
	_LAOV_InFolder((Root) => _LAOV_With(Lists, Body.Bind(Root)))
}

_LAOM_WriteThenRead() {
	Agent := Menu()
	Agent.Add("Mode", (*) => 0)
	_LAOM_Published(_LAOM_Menu(), Agent, Body)
	Body(Root) {
		global _LAOM_ROWS, _LLM_Menu
		Saved := _LLM_Menu
		try {
			_LLM_Menu := Map("n_predictions", 4)
			AssertEqual(true, AiOffVariant_WriteSnapshot())
		} finally _LLM_Menu := Saved
		AssertEqual("key|v1|fr`nn_predictions|4`nprompt|basic|A | B`nvision|api|m|C | D`n" . _LAOM_ROWS . "menu|agent|0|0|Mode`n",
			FileRead(Root . "\menus.txt", "UTF-8"))
		AssertFalse(FileExist(Root . "\menus.txt.tmp"), "written beside, then moved")
		Snapshot := AiOffVariant_ReadSnapshot()
		AssertEqual(4, Snapshot["n_predictions"])
		AssertEqual("basic|A | B", Snapshot["prompt"][1]["value"] . "|" . Snapshot["prompt"][1]["label"], "a label keeps its bars")
		Vision := Snapshot["vision"][1]
		AssertEqual("api|m|C | D", Vision["value"] . "|" . Vision["defaultModel"] . "|" . Vision["label"])
		AssertEqual("7|1", Snapshot["llm"].Length . "|" . Snapshot["agent"].Length)
		Deep := Snapshot["llm"][6]
		AssertEqual("1|0|Deep | row", Deep.depth . "|" . Deep.state . "|" . Deep.label)
		AssertTrue(Deep.depth is Integer && Deep.state is Integer, "numbers are read as such")
		_LAOV_With([[AiOffVariant_SnapshotKey, () => "v2|fr"]], () => AssertEqual(false, AiOffVariant_ReadSnapshot(),
			"another version, language or manifest does not use it"))
	}
}
Test("AI-off menus: what was published is read back for the same start only", _LAOM_WriteThenRead)

_LAOM_WriteRefusals() {
	_LAOM_Published(0, 0, NoMenu)
	NoMenu(Root) {
		Lines := []
		_LAOV_WithLog(Lines, () => AssertEqual(false, AiOffVariant_WriteSnapshot(), "without an AI menu"))
		AssertEqual(1, Lines.Length)
		AssertFalse(FileExist(Root . "\menus.txt"), "nothing is written")
	}
	_LAOM_Published(_LAOM_Menu(), 0, NoAgent)
	NoAgent(Root) {
		global _LAOM_ROWS
		AssertEqual(true, AiOffVariant_WriteSnapshot(), "the agent menu may be absent")
		AssertEqual(StrLen(_LAOM_ROWS), StrLen(FileRead(Root . "\menus.txt", "UTF-8")) - InStr(FileRead(Root . "\menus.txt", "UTF-8"), "menu|") + 1,
			"the file ends with the AI menu")
		Refused := "the AI-off menu snapshot could not be written to " . Root . "\menus.txt"
		for Stub in [[FSWrite, (*) => false], [FSAtomicMoveReplace, (*) => false]]
			_LAOV_With([Stub], () => AssertContains(_LNQF_Refusal(AiOffVariant_WriteSnapshot), Refused))
	}
}
Test("AI-off menus: no snapshot without an AI menu, a failed write is an error", _LAOM_WriteRefusals)

_LAOM_Read(Root, Text) {
	Path := Root . "\menus.txt"
	if FileExist(Path)
		FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
}

_LAOM_ReadRefusals() {
	_LAOV_InFolder((Root) => _LAOV_With([[AiOffVariant_SnapshotKey, () => "k"]], Body.Bind(Root)))
	Body(Root) {
		AssertEqual(false, AiOffVariant_ReadSnapshot(), "no file")
		_LAOM_Read(Root, "key|k`r`n`r`nn_predictions|2`r`nmenu|llm|0|0|On`r`n")
		AssertEqual("On", AiOffVariant_ReadSnapshot()["llm"][1].label, "either line ending, empty lines apart")
		for Text in ["key|k`nn_predictions|2`n", "key|k`nmenu|llm|0|0|On`n"] {
			_LAOM_Read(Root, Text)
			AssertEqual("The AI-off menu snapshot is incomplete: " . Root . "\menus.txt", _LNQF_Refusal(AiOffVariant_ReadSnapshot))
		}
		_LAOM_Read(Root, "key|k`nother|2`n")
		AssertEqual("Unknown line in the AI-off menu snapshot: other", _LNQF_Refusal(AiOffVariant_ReadSnapshot))
	}
}
Test("AI-off menus: an incomplete or unknown snapshot is an error", _LAOM_ReadRefusals)





; ====================================
; ====================================
; ======= 3/ Showing the menus =======
; ====================================
; ====================================

; A native menu as « depth state label » lines, a submenu's state without its row count.
_LAOM_Shown(Handle, Depth := 0) {
	Text := ""
	loop TrayMenuHandleItemCount(Handle) {
		Sub := TrayMenuSubmenuHandle(Handle, A_Index - 1)
		State := TrayMenuHandleItemState(Handle, A_Index - 1) & (Sub ? 0xFF : 0xFFFF)
		; Windows calls a separator grayed as well, Wine does not.
		State := !Sub && (State & 0x800) ? 0x800 : State
		Text .= Depth . " " . State . " " . TrayMenuHandleItemText(Handle, A_Index - 1) . "`n" . (Sub ? _LAOM_Shown(Sub, Depth + 1) : "")
	}
	return Text
}

_LAOM_Render() {
	Row := (Depth, State, Label) => { depth: Depth, state: State, label: Label }
	Rows := [Row(0, 0, "On"), Row(0, 11, "Marked"), Row(0, 2048, ""), Row(0, 16, "More"), Row(1, 8, "Deep"), Row(1, 0, "Live"),
		Row(0, 24, "Dead"), Row(1, 0, "Inner"), Row(1, 2048, ""), Row(0, 0, "Last")]
	Asked := ""
	Live(Path) {
		Asked .= _LMCT_Joined(Path) . ";"
		return Path[Path.Length] == "Live" || Path[Path.Length] == "On" ? (*) => 0 : 0
	}
	Target := AiOffVariant_RenderMenu(Rows, Live)
	AssertEqual("0 0 On`n0 11 Marked`n0 2048 `n0 16 More`n1 11 Deep`n1 0 Live`n0 27 Dead`n1 3 Inner`n1 2048 `n0 3 Last`n",
		_LAOM_Shown(Target.Handle), "marks kept, dead rows grayed, a parent open only for a live row")
	AssertEqual("On;Marked;More|Deep;More|Live;Dead|Inner;Last;", Asked, "each row is named by its path")
	AssertEqual(0, TrayMenuHandleItemCount(AiOffVariant_RenderMenu([], Live).Handle))
	AssertEqual("0 3 Grey`n0 16 More`n1 0 Live`n", _LAOM_Shown(AiOffVariant_RenderMenu([Row(0, 3, "Grey"), Row(0, 16, "More"), Row(1, 0, "Live")],
		Live).Handle), "a grayed row carries no mark, and the last row may be a submenu's only one")
	AssertEqual("A grayed AI-off menu row was invoked.", _LNQF_Refusal(_AiOffVariant_Inert.Bind("row", 1)))
}
Test("AI-off menus: the snapshot is shown grayed but for the live rows", _LAOM_Render)

; The driver saves its configuration right after a start, when this menu is new. The
; switch went to the native row alone, so a click then was refused with an error
; window and lost (hosted run 52206065209, 2026-12-28).
_LAOM_LiveRowWaits() {
	global _MenuDispatchCallbacks, _MenuDispatchTokens
	Runs := [], Armed := []
	TurnOn(Row*) => Runs.Push(Row.Length)
	Rows := [{ depth: 0, state: 0, label: "On" }, { depth: 0, state: 3, label: "Grey" }]
	Target := AiOffVariant_RenderMenu(Rows, (Path) => Path[1] == "On" ? TurnOn : 0)
	try {
		On := TrayMenuHandleItemId(Target.Handle, 0)
		AssertTrue(_MenuDispatchTokens.Has(On), "the switch is a command of the menu dispatcher")
		AssertFalse(_MenuDispatchTokens.Has(TrayMenuHandleItemId(Target.Handle, 1)), "a grayed row is not")
		Click := (Busy) => MenuCommandRun(_MenuDispatchCallbacks[On], ["On", 1, Target], 0, () => Busy,
			(Callback, Delay) => Armed.Push(Callback), { ItemId: On, Token: _MenuDispatchTokens[On] })
		Click(true)
		AssertEqual("0|1", Runs.Length . "|" . Armed.Length, "during a write the click waits")
		Click(false)
		AssertEqual("1|3", Runs.Length . "|" . Runs[1], "then the switch runs with its row")
	} finally {
		Target.Delete()
		MenuDispatcher_PruneMenu(Target)
	}
}
Test("AI-off menus: a click on the AI switch waits for the configuration write in progress", _LAOM_LiveRowWaits)
