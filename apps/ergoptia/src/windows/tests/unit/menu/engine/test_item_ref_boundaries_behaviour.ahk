; tests/unit/menu/engine/test_item_ref_boundaries_behaviour.ahk

; ==============================================================================
; MODULE: Menu Item Reference Boundary Tests
; DESCRIPTION:
; Which twin of a row a reference reads, what a published but unfinished tray
; completes before it answers, the exact length bound of the listing and the
; reason of each refusal (menu/engine/item_ref.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with a manifest root of its own and no grayed row.
_IBB_WithRoot(Root, Body) {
	global _MM_MANIFEST_ROOT_CACHE, _MenuItemRefGreyedReasons
	_TMIG_Load()
	Saved := _MM_MANIFEST_ROOT_CACHE, SavedReasons := _MenuItemRefGreyedReasons
	_MM_MANIFEST_ROOT_CACHE := Root, _MenuItemRefGreyedReasons := Map()
	try Body.Call()
	finally _MM_MANIFEST_ROOT_CACHE := Saved, _MenuItemRefGreyedReasons := SavedReasons
}

_IBB_Names() {
	global MENU_ITEM_REF_BINDABLE, MENU_ITEM_REF_SWITCHES
	for Kind, Bindable in MENU_ITEM_REF_BINDABLE
		AssertEqual(true, Bindable, Kind)
	for Kind, Switches in MENU_ITEM_REF_SWITCHES
		AssertTrue(Switches && MENU_ITEM_REF_BINDABLE[Kind], Kind)
	AssertEqual("", MenuItemRef_RowName(Map("type", "command")), "a row without an id has no name")
	AssertEqual(false, MenuItemRef_Parse(Map()), "an object is no reference")
	Command := MenuItemRef_Resolve(Map("m", [Map("type", "command", "id", "run")]), "ahk", "m/run")
	AssertEqual("", Command["choice_value"], "a command chooses nothing")
}
Test("menu item reference: only named rows of a bindable kind are references (item-ref-boundaries)", _IBB_Names)

_IBB_Twins() {
	_TMIG_Load()
	Here := Map("type", "check", "id", "row", "platforms", ["ahk"])
	Greyed := Map("type", "check", "id", "row", "platforms", ["hs"], "unavailable", "grey", "reason_key", "why.grey")
	Hidden := Map("type", "check", "id", "row", "platforms", ["linux"])
	Visible := MenuItemRef_Resolve(Map("m", [Here, Greyed]), "ahk", "m/row:on")
	AssertTrue(Visible["item"] == Here && Visible["available"], "the drawn row answers, not its grayed twin")
	AssertEqual("", Visible["reason_key"])
	for Order in [[Greyed, Hidden], [Hidden, Greyed]]
		AssertEqual("why.grey", MenuItemRef_Resolve(Map("m", Order), "ahk", "m/row:on")["reason_key"],
			"a row hidden here reads with its grayed twin, in either order")
}
Test("menu item reference: a drawn row wins, else its grayed twin gives the reason (item-ref-boundaries)", _IBB_Twins)

_IBB_ThisDriver(Fixture) {
	global _MenuReloadReplayRoot
	Root := Menu()
	Fixture.Menus.Push(Root)
	_MenuReloadReplayRoot := Root
	Manifest := Map("m", [Map("type", "command", "id", "row", "platforms", ["hs"]),
		Map("type", "check", "id", "row", "platforms", ["ahk"])])
	_IBB_WithRoot(Manifest, _Body)
	_Body() {
		AssertTrue(MenuItemRef_IsValid("m/row:on"), "read as the check of this platform")
		AssertFalse(MenuItemRef_IsValid("m/row"), "not as the command of another")
		Lines := _DRB_Logged(() => MenuItemRef_Run("m/row:on", _MRR_Notify.Bind(Fixture)))
		AssertEqual(1, _DRB_Count(Lines, "refused (menu_command.refused.not_shown)"))
	}
}
Test("menu item reference: a reference is read for this driver (item-ref-boundaries)",
	(*) => _MRR_Run(_IBB_ThisDriver))

_IBB_Refusals(Fixture) {
	global _MenuItemRefGreyedReasons, _MenuReloadReplayRoot
	Tray := _MRR_BuildTray(Fixture, "here")
	_MenuReloadReplayRoot := Tray.Root
	Saved := _MenuItemRefGreyedReasons, Refusal := 0
	_MenuItemRefGreyedReasons := 5
	try MenuItemRef_NoteGreyed("m/row", "why")
	catch as Err
		Refusal := Err
	finally _MenuItemRefGreyedReasons := Saved
	AssertTrue(Refusal is TypeError)
	AssertContains(Refusal.Message, "reasons of the tray are not a Map.")
	AssertEqual("MenuItemRef_NoteGreyed", Refusal.What, "the refusal names the function that raised it")
	_MWT_Override(TrayMenuHandleItemState, (*) => 0xFFFFFFFF,
		() => AssertEqual("A tray row's state could not be read.",
			_RRA_Extra(() => _MenuItemRefCollect(Tray.Root.Handle, (*) => true, [], Map()))))
	Told := []
	_MWT_Override(NotifierSend, (Self, Message, Options) => Told.Push(Message . "|" . Options["level"]),
		() => _MenuItemRefNotify("refused", 0))
	AssertEqual("refused|warning", _TSCS_Join(Told), "without a port the user is notified the usual way")
}
Test("menu item reference: an unreadable tray or a damaged reason table is said (item-ref-boundaries)",
	(*) => _MRR_Run(_IBB_Refusals))

_IBB_Wanted(Menus) {
	NativeMenu := _DRB_Menu(Menus)
	RegisterMenuItem(NativeMenu, "Plain", NoAction)
	RegisterMenuItem(NativeMenu, "Entry", NoAction)
	Entry := MenuRowEntry_Mark(Map("label", "Entry"), "e")
	Entry["entry"].List := "m/other"
	MenuRowEntry_NoteLeaf(NativeMenu, Entry)
	Plain := _MenuItemIdAtPosition(NativeMenu, 0), Marked := _MenuItemIdAtPosition(NativeMenu, 1)
	AssertEqual(false, _MenuItemRefWanted("m/rows", "", "", Plain, ""), "a row no list drew is no entry")
	AssertEqual(false, _MenuItemRefWanted("m/rows", "", "e", Marked, "e"), "nor is the entry of another list")
	AssertTrue(_MenuItemRefWanted("m/other", "", "e", Marked, "e"))
}
Test("menu item reference: an entry belongs to the list that drew it (item-ref-boundaries)",
	(*) => _DRB_Isolated(_IBB_Wanted))

_IBB_Unfinished(Fixture) {
	global _MenuReloadReplayRoot, _MenuPopulationPublished
	Rows := []
	for Name in ["first", "second", "third"]
		Rows.Push(MenuRowEntry_Mark(Map("label", Name, "action", NoAction,
			"replay_id", _MR_ReplayIdentity("fx", Name)), Name))
	MenuRowEntry_NameList(Rows, "fx/rows")
	for Resolved in [_IRB_Resolved("rows", "third", , "list"), _IRB_Resolved("third")] {
		Owner := MenuPopulation()
		Fixture.Populations.Push(Owner)
		Leaf := Owner.Create(Rows, "ibb_leaf", 1), Root := Menu()
		Root.Add("Leaf", Leaf)
		Fixture.Menus.Push(Leaf, Root)
		_MenuReloadReplayRoot := Root, _MenuPopulationPublished := Owner
		AssertEqual(1, _MenuItemCount(Leaf), "only the first row is drawn yet")
		Plan := MenuItemRef_Plan(Resolved)
		AssertEqual("ran", Plan.Status, "a row still to be drawn is found: " . Resolved["type"])
		AssertEqual("third", Plan.Target.Label)
	}
}
Test("menu item reference: a tray still being drawn is completed before it answers (item-ref-boundaries)",
	(*) => _MRR_Run(_IBB_Unfinished))

; The references the listing gives for one marked row of a list named List.
_IBB_Offered(Fixture, List, Entry) {
	global _MenuReloadReplayRoot
	Root := Menu()
	Fixture.Menus.Push(Root)
	Row := MenuRowEntry_Mark(Map("label", "Row", "action", NoAction), Entry)
	Row["entry"].List := List
	_MR_RenderRows(Root, [Row], "ibb", 1, 0)
	_MenuReloadReplayRoot := Root
	return MenuItemRef_TrayChoices().Length
}

_IBB_Listing(Fixture) {
	global _MenuReloadReplayRoot
	_TMIG_Load()
	Limit := TimingsGet("limits", "menu_item_ref_bytes")
	Exact := "m/é"
	while StrPut(Exact . "@e", "UTF-8") - 1 < Limit
		Exact .= "a"
	AssertEqual(1, _IBB_Offered(Fixture, Exact, "e"), "a reference of exactly the limit is offered")
	AssertEqual(0, _IBB_Offered(Fixture, Exact . "a", "e"), "one byte more is not")
	AssertEqual(0, _IBB_Offered(Fixture, "", "e"), "a row no list names cannot be named")
	Root := Menu()
	RegisterMenuItem(Root, "Row", NoAction)
	Fixture.Menus.Push(Root)
	_MenuReloadReplayRoot := Root
	Asked := {Count: 0}
	Back(*) => ++Asked.Count > 20 ? 0 : Root.Handle
	_MWT_Override(TrayMenuSubmenuHandle, Back, MenuItemRef_TrayChoices)
	AssertEqual(1, Asked.Count, "a menu already walked is not walked again")
}
Test("menu item reference: the listing offers what a binding can store, once (item-ref-boundaries)",
	(*) => _MRR_Run(_IBB_Listing))

_IBB_RunsAtOnce(Fixture) {
	Tray := _TMIR_Tray(Fixture)
	Lines := _DRB_Logged(() => AssertTrue(MenuItemRef_Run("debug_menu/open_logs", _MRR_Notify.Bind(Fixture))))
	AssertEqual(0, _DRB_Count(Lines, "Deferred menu command runs"), "a run that never waited says nothing of a wait")
}
Test("menu item reference: a reference runs at once (item-ref-boundaries)", (*) => _MRR_Run(_IBB_RunsAtOnce))

_IBB_GreyedHints(Fixture) {
	global _I18nMissWarned
	Tray := _TMIR_Tray(Fixture)
	Tray.Debug.Disable("Open logs")
	SavedWarned := _I18nMissWarned
	_I18nMissWarned := Map()
	try Lines := _DRB_Logged(MenuItemRef_TrayChoices)
	finally _I18nMissWarned := SavedWarned
	AssertEqual(0, _DRB_Count(Lines, "No translation for ''"), "a row grayed without a reason asks no translation")
	Greyed := 0
	_Count() {
		Greyed := 0
		for Choice in MenuItemRef_TrayChoices()
			Greyed += Choice["disabled"] ? 1 : 0
		return Greyed
	}
	AssertEqual(1, _Count())
	AssertEqual(0, _MWT_Override(TrayMenuHandleItemState, (*) => 0xFFFFFFFF, _Count),
		"a row whose state cannot be read is not shown as grayed")
}
Test("menu item reference: only a row read as grayed is listed grayed (item-ref-boundaries)",
	(*) => _MRR_Run(_IBB_GreyedHints))
