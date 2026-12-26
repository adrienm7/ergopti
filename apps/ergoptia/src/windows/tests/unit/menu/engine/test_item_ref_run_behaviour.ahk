; tests/unit/menu/engine/test_item_ref_run_behaviour.ahk

; ==============================================================================
; MODULE: Menu Item Reference Run Edge Tests
; DESCRIPTION:
; The refusal of each kind of reference, the entry syntax, the reason a greyed or
; missing row gives, and what the tray listing leaves out
; (menu/engine/item_ref.ahk), against synthetic manifests and native fixture
; trays.
; ==============================================================================

#Requires AutoHotkey v2.0

_IRB_Syntax() {
	_TMIG_Load()
	Ref := MenuItemRef_Parse("m/r@a/b.c%C3-_D9", &Code)
	AssertEqual("r", Ref["row"])
	AssertEqual("a/b.c%C3-_D9", Ref["entry"])
	AssertEqual("", Code)
	AssertEqual("", MenuItemRef_Parse("m/r")["entry"])
	Switched := MenuItemRef_Parse("m/r@e:on")
	AssertEqual("e", Switched["entry"])
	AssertEqual("on", Switched["mode"])
	Valued := MenuItemRef_Parse("m/r@e=v@w")
	AssertEqual("e", Valued["entry"])
	AssertEqual("v@w", Valued["value"])
	for Text in ["m/r@", "m/@e", "m/r@x y", "m/r@a@b", "m/r@é", "m9_/r!", "m/r:", "m/r:on:off"]
		_TMIG_Refused(Text)
}
Test("menu item reference: an entry follows the row, before the mode or value", _IRB_Syntax)

_IRB_Manifest() {
	return Map("m", [
		Map("type", "list", "id", "rows"),
		Map("type", "toggle", "id", "tog"),
		Map("type", "choice", "id", "none"),
		Map("type", "choice", "id", "text", "choices", "x"),
		Map("type", "choice", "id", "partial", "choices", [Map("label", "no value"), Map("value", "v")]),
		Map("type", "command", "id", "late", "platforms", ["hs"]),
		Map("type", "check", "id", "late"),
		Map("type", "command", "id", "quiet", "platforms", ["hs"], "unavailable", "grey"),
		Map("type", "command", "id", "hidden", "platforms", ["hs"], "reason_key", "not.used"),
		"not a row"])
}

_IRB_Refuses(Text, Expected) {
	Code := ""
	AssertEqual(false, MenuItemRef_Resolve(_IRB_Manifest(), "ahk", Text, &Code), Text)
	AssertEqual(Expected, Code, Text)
}

_IRB_Resolve() {
	_TMIG_Load()
	AssertEqual(false, MenuItemRef_Resolve("text", "ahk", "m/rows", &Code))
	AssertEqual("unknown_item", Code, "a manifest that is no Map holds no row")
	_IRB_Refuses("m/rows", "not_bindable")
	_IRB_Refuses("m/rows@e=1", "value_forbidden")
	_IRB_Refuses("m/tog", "mode_required")
	_IRB_Refuses("m/none=1", "unknown_value")
	_IRB_Refuses("m/text=x", "unknown_value")
	_IRB_Refuses("m/partial=w", "unknown_value")
	_IRB_Refuses("m/late", "mode_required")
	Entry := MenuItemRef_Resolve(_IRB_Manifest(), "ahk", "m/rows@e", &Code)
	AssertEqual("", Code)
	AssertEqual("e", Entry["entry"])
	AssertEqual("list", Entry["type"])
	AssertEqual("m/rows", Entry["key"])
	AssertEqual("on", MenuItemRef_Resolve(_IRB_Manifest(), "ahk", "m/rows@e:on")["mode"],
		"a listed entry may carry a mode")
	Partial := MenuItemRef_Resolve(_IRB_Manifest(), "ahk", "m/partial=v")
	AssertEqual("v", Partial["choice_value"])
	AssertEqual("m/partial=v", Partial["key"])
	AssertEqual("v", Partial["value"])
	AssertEqual("partial", Partial["row"])
	AssertEqual("m", Partial["menu_key"])
	AssertEqual("v", Partial["item"]["choices"][2]["value"])
	Visible := MenuItemRef_Resolve(_IRB_Manifest(), "ahk", "m/late:on")
	AssertEqual("check", Visible["type"], "the row this platform draws wins over an earlier twin")
	AssertTrue(Visible["available"])
	for Name in ["quiet", "hidden"] {
		Gone := MenuItemRef_Resolve(_IRB_Manifest(), "ahk", "m/" . Name)
		AssertFalse(Gone["available"])
		AssertEqual("menu_command.refused.hidden", Gone["reason_key"],
			"only a greyed row with a reason names its own: " . Name)
	}
}
Test("menu item reference: each row kind refuses what it cannot take, and resolves what it can", _IRB_Resolve)

; A resolved reference built by hand, run against a fixture tray.
_IRB_Resolved(Row, Entry := "", Mode := "", Type := "command", Value := "") {
	Resolved := Map("available", true, "type", Type, "entry", Entry, "menu_key", "fx", "row", Row,
		"key", "fx/" . Row, "mode", Mode, "value", Value, "choice_value", Value, "reason_key", "")
	return Resolved
}

_IRB_Plan(Resolved, Status, Reason, What) {
	Plan := MenuItemRef_Plan(Resolved)
	AssertEqual(Status, Plan.Status, What)
	AssertEqual(Reason, Plan.ReasonKey, What)
	return Plan
}

_IRB_PlanBody(Fixture) {
	global _MenuItemRefGreyedReasons, _MenuReloadReplayRoot, _MenuDispatchCallbacks
	Saved := _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
	try {
		Root := Menu(), Sub := Menu()
		RegisterMenuItem(Sub, "Plain", NoAction, _MR_ReplayIdentity("fx", "plain"))
		RegisterMenuItem(Sub, "Ticked", NoAction, _MR_ReplayIdentity("fx", "ticked"))
		RegisterMenuItem(Sub, "Choice", NoAction, _MR_ReplayIdentity("fx", "pick", "choice", "a"))
		Sub.Check("Ticked")
		Root.Add("Sub", Sub)
		Fixture.Menus.Push(Sub, Root)
		_MenuReloadReplayRoot := Root

		Ran := _IRB_Plan(_IRB_Resolved("plain"), "ran", "", "an unchecked command runs")
		AssertEqual(_MenuItemIdAtPosition(Sub, 0), Ran.Target.ItemId)
		AssertEqual(1, Ran.Target.Position)
		AssertEqual(Sub.Handle, Ran.Target.Handle)
		AssertEqual("Plain", Ran.Target.Label)
		_IRB_Plan(_IRB_Resolved("plain", , "off", "check"), "already", "", "off on an unchecked row")
		_IRB_Plan(_IRB_Resolved("plain", , "on", "check"), "ran", "", "on on an unchecked row")
		_IRB_Plan(_IRB_Resolved("ticked", , "on", "check"), "already", "", "on on a checked row")
		_IRB_Plan(_IRB_Resolved("ticked", , "off", "check"), "ran", "", "off on a checked row")
		_IRB_Plan(_IRB_Resolved("ticked", , "toggle", "check"), "ran", "", "toggle")
		_IRB_Plan(_IRB_Resolved("ticked"), "ran", "", "a checked command still runs")
		_IRB_Plan(_IRB_Resolved("pick", , , "choice", "a"), "ran", "", "an unchecked choice")
		Sub.Check("Choice")
		_IRB_Plan(_IRB_Resolved("pick", , , "choice", "a"), "already", "", "the current choice")

		_IRB_Plan(_IRB_Resolved("absent"), "refused", "menu_command.refused.not_shown", "no such row")
		_IRB_Plan(_IRB_Resolved("plain", "e"), "refused", "menu_command.refused.entry_gone", "no such entry")
		MenuItemRef_NoteGreyed(_MR_ReplayIdentity("fx", "absent"), "why.gone")
		_IRB_Plan(_IRB_Resolved("absent"), "refused", "why.gone", "a greyed row that was not registered")
		MenuItemRef_NoteGreyed(_MR_ReplayIdentity("fx", "pick"), "why.parent")
		_IRB_Plan(_IRB_Resolved("pick", , , "choice", "b"), "refused", "why.parent",
			"an undrawn choice takes its parent's reason")
		MenuItemRef_NoteGreyed(_MR_ReplayIdentity("fx", "pick", "choice", "b"), "why.own")
		_IRB_Plan(_IRB_Resolved("pick", , , "choice", "b"), "refused", "why.parent", "the parent's reason wins")
		_IRB_Plan(_IRB_Resolved("pick", , , "command"), "refused", "why.parent", "a command reads its row")

		Sub.Disable("Plain")
		_IRB_Plan(_IRB_Resolved("plain"), "refused", "menu_command.refused.greyed", "greyed without a reason")
		MenuItemRef_NoteGreyed(_MR_ReplayIdentity("fx", "plain"), "why.plain")
		_IRB_Plan(_IRB_Resolved("plain"), "refused", "why.plain", "greyed with its reason")
		Sub.Enable("Plain")
		Id := _MenuItemIdAtPosition(Sub, 0)
		Kept := _MenuDispatchCallbacks[Id]
		_MenuDispatchCallbacks.Delete(Id)
		try _IRB_Plan(_IRB_Resolved("plain"), "refused", "why.plain", "a row with no command")
		finally _MenuDispatchCallbacks[Id] := Kept
	} finally _MenuItemRefGreyedReasons := Saved
}
Test("menu item reference: a plan states ran, already or the reason of its refusal",
	(*) => _MRR_Run(_IRB_PlanBody))

_IRB_RunLogBody(Fixture) {
	global _MenuItemRefGreyedReasons
	Saved := _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
	try {
		Tray := _TMIR_Tray(Fixture)
		Notify := _MRR_Notify.Bind(Fixture)
		Result := Map()
		Lines := _DRB_Logged(() => (Result["bad"] := MenuItemRef_Run("nonsense", Notify)))
		AssertFalse(Result["bad"])
		AssertEqual(1, _DRB_Count(Lines, "Menu command 'nonsense' refused: syntax."))
		AssertEqual(1, _DRB_Count(Lines, "Menu command 'nonsense'."), "the run is opened")
		AssertContains(Fixture.Notices[1].Message, "nonsense")
		AssertEqual("warning", Fixture.Notices[1].Level)
		Tray.Debug.Disable("Open logs")
		Lines := _DRB_Logged(() => MenuItemRef_Run("debug_menu/open_logs", Notify))
		AssertEqual(1, _DRB_Count(Lines,
			"Menu command 'debug_menu/open_logs' refused (menu_command.refused.greyed)."))
		Item := MenuItemRef_Resolve(_MM_GetManifestRoot(), "ahk", "debug_menu/open_logs")["item"]
		AssertContains(Fixture.Notices[2].Message, t(Item["i18n"]), "the refusal names the row's caption")
		AssertContains(Fixture.Notices[2].Message, t("menu_command.refused.greyed"))
		Lines := _DRB_Logged(() => MenuItemRef_Run("debug_menu/detailed_log:off", Notify))
		AssertEqual(1, _DRB_Count(Lines, "the row already shows the asked state"))
		AssertEqual(0, Fixture.Runs.Length)
	} finally _MenuItemRefGreyedReasons := Saved
}
Test("menu item reference: every outcome of a run is logged and a refusal names its row",
	(*) => _MRR_Run(_IRB_RunLogBody))

; A synthetic manifest: only its bindable rows of this platform are offered.
_IRB_ListingBody(Fixture) {
	global _MM_MANIFEST_ROOT_CACHE, _MenuReloadReplayRoot, _TimingsCache, _MenuItemRefGreyedReasons
	_TMIG_Load()
	Saved := _MM_MANIFEST_ROOT_CACHE, SavedReasons := _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
	try {
		_MM_MANIFEST_ROOT_CACHE := Map("scalar", "x", "fx", ["text",
			Map("type", "label", "id", "title"),
			Map("type", "command", "id", "mac", "platforms", ["hs"]),
			Map("type", "command"),
			Map("type", "toggle", "id", "tog"),
			Map("type", "feature", "path", "a.b"),
			Map("type", "choice", "id", "pick", "choices", ["bad", Map("label", "l"), Map("value", 2)]),
			Map("type", "choice", "id", "empty", "choices", "none")])
		Root := Menu()
		for Row in [["Title", _MR_ReplayIdentity("fx", "title")], ["Mac", _MR_ReplayIdentity("fx", "mac")],
				["Toggle", _MR_ReplayIdentity("fx", "tog")], ["Feature", _MR_ReplayIdentity("@feature", "a.b")],
				["Two", _MR_ReplayIdentity("fx", "pick", "choice", 2)], ["Unnamed", ""]]
			RegisterMenuItem(Root, Row[1], NoAction, Row[2])
		Fixture.Menus.Push(Root)
		_MenuReloadReplayRoot := Root
		Seen := ""
		for Choice in MenuItemRef_TrayChoices() {
			Seen .= Choice["value"] . ":" . Choice["type"] . ":" . Choice["label"] . ";"
			AssertEqual(0, Choice["path"].Length)
			AssertFalse(Choice["disabled"])
		}
		AssertEqual("fx/tog:toggle:Toggle;fx/a.b:feature:Feature;fx/pick=2:choice:Two;", Seen)
		Root.Disable("Toggle")
		First := MenuItemRef_TrayChoices()[1]
		AssertTrue(First["disabled"])
		AssertEqual("", First["hint"], "a greyed row without a recorded reason has no hint")
	} finally {
		_MM_MANIFEST_ROOT_CACHE := Saved
		_MenuItemRefGreyedReasons := SavedReasons
	}
}
Test("menu item reference: the listing offers only the bindable rows this platform draws",
	(*) => _MRR_Run(_IRB_ListingBody))

_IRB_WithEntry() {
	AssertEqual("m/r", MenuItemRef_WithEntry("m/r", ""))
	AssertEqual("m/r@e/f", MenuItemRef_WithEntry("m/r", "e/f"))
	AssertEqual("m/r@e=v=w", MenuItemRef_WithEntry("m/r=v=w", "e"))
}
Test("menu item reference: an entry is written before the value", _IRB_WithEntry)

_IRB_Cycle(Fixture) {
	Looped := Menu(), Holder := Menu()
	Holder.Add("loop", Looped)
	Looped.Add("leaf", NoAction)
	Fixture.Menus.Push(Holder, Looped)
	Matches := []
	Seen := Map()
	_MenuItemRefCollect(Holder.Handle, (ItemId, Path) => true, Matches, Seen)
	AssertEqual(1, Matches.Length)
	_MenuItemRefCollect(Holder.Handle, (ItemId, Path) => true, Matches, Seen)
	AssertEqual(1, Matches.Length, "a menu already walked is not walked again")
}
Test("menu item reference: a menu is walked once", (*) => _MRR_Run(_IRB_Cycle))
