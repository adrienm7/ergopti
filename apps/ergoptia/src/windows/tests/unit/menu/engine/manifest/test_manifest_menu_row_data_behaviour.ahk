; tests/unit/menu/engine/manifest/test_manifest_menu_row_data_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Row Data Behaviour Tests
; DESCRIPTION:
; The rows the manifest renderer derives from one declaration before
; anything native is drawn: choices, category switches, commands, declared
; parents, and what a missing owner or a refused state does to each of them.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body with a private manifest root and a private active catalogue, then
; restores both. Body receives the root, whose menus it may change freely.
_MMFX_With(Root, Strings, Body) {
	global _MM_MANIFEST_ROOT_CACHE, _I18nCache, _I18nCacheLoaded, _I18nActiveCacheIdentity
	global _MenuItemRefGreyedReasons
	SavedRoot := _MM_MANIFEST_ROOT_CACHE, SavedReasons := _MenuItemRefGreyedReasons
	SavedCache := IsSet(_I18nCache) ? _I18nCache : unset
	SavedLoaded := IsSet(_I18nCacheLoaded) ? _I18nCacheLoaded : unset
	SavedIdentity := IsSet(_I18nActiveCacheIdentity) ? _I18nActiveCacheIdentity : unset
	try {
		_MM_MANIFEST_ROOT_CACHE := Root
		_I18nCache := Strings, _I18nCacheLoaded := true, _I18nActiveCacheIdentity := false
		_MenuItemRefGreyedReasons := Map()
		Body(Root)
	} finally {
		_MM_MANIFEST_ROOT_CACHE := SavedRoot, _MenuItemRefGreyedReasons := SavedReasons
		_I18nCache := IsSet(SavedCache) ? SavedCache : unset
		_I18nCacheLoaded := IsSet(SavedLoaded) ? SavedLoaded : unset
		_I18nActiveCacheIdentity := IsSet(SavedIdentity) ? SavedIdentity : unset
	}
}

_MMFX_Strings() {
	return Map("k.title", "Title", "k.a", "Aye", "k.b", "Bee", "k.current", "Now", "k.free", "Other…",
		"k.unit", "ms", "k.slot", "Size {1}!", "k.why", "Paused: resume first", "k.newer", "Newer: update",
		"k.value", "Value %s", "k.pair", "%s of %s", "k.numbered", "No {1}", "k.off", "Off: turn it on",
		"k.missing", "Missing: install", "k.head", "Section", "k.amp", "R&D", "common.label_value", "{1} = {2}")
}

; One native row as text: caption, then g for greyed, c for ticked, s for a
; submenu, - alone for a separator.
_MMFX_Native(Target) {
	Text := ""
	loop TrayMenuItemCount(Target) {
		Position := A_Index - 1
		if TrayMenuIsSeparatorAt(Target, Position) {
			Text .= "-|"
			continue
		}
		State := TrayMenuHandleItemState(Target.Handle, Position)
		Text .= TrayMenuHandleItemText(Target.Handle, Position) . ((State & 1) ? "/g" : "")
			. ((State & 8) ? "/c" : "") . (TrayMenuSubmenuHandle(Target.Handle, Position) ? "/s" : "") . "|"
	}
	return Text
}

; Field without a throw, so an absent field reads as the word absent.
_MMFX_Field(Row, Name) {
	return Row is Map ? Row.Get(Name, "absent") : "no row"
}





; ==========================
; ==========================
; ======= 2/ Choices =======
; ==========================
; ==========================

_MMRD_ChoiceItem() {
	return Map("type", "choice", "id", "c", "i18n", "k.title", "path", "p", "choices",
		[Map("value", "a", "i18n", "k.a"), Map("value", "b", "label", "Literal", "i18n", "k.b", "label_prefix", "> ")])
}

_MMRD_ChoiceRows(Root) {
	Root["m"] := [_MMRD_ChoiceItem()]
	Chosen := []
	Commands := Map("c", (Value) => Chosen.Push(Value)), Getters := Map("p", () => "b")
	Row := MenuRenderer_ChoiceRow("m", "c", Commands, Getters)
	AssertEqual("Title", _MMFX_Field(Row, "label"))
	AssertEqual("1:m1:c9:container", Row["replay_group"])
	AssertFalse(Row.Has("disabled"), "a live choice carries no greying")
	Rows := Row["items"]
	AssertEqual(2, Rows.Length)
	AssertEqual("Aye", Rows[1]["label"])
	AssertEqual("> Literal", Rows[2]["label"], "a literal label wins over the key and keeps its prefix")
	AssertEqual(0, Rows[1]["checked"])
	AssertEqual(1, Rows[2]["checked"], "the stored value is the ticked one")
	AssertEqual("1:m1:c6:choice6:String1:a", Rows[1]["replay_id"])
	Rows[1]["action"].Call("native", 1)
	Rows[2]["action"].Call()
	AssertEqual("a,b", Chosen[1] . "," . Chosen[2], "each row delivers its own value, not the native arguments")
	Root["m"][1]["command"] := "other"
	AssertFalse(MenuRenderer_ChoiceRow("m", "c", Commands, Getters), "a named command replaces the row id")
	Commands["other"] := (Value) => Chosen.Push("other " . Value)
	MenuRenderer_ChoiceRow("m", "c", Commands, Getters)["items"][1]["action"].Call()
	AssertEqual("other a", Chosen[3])
}
Test("manifest rows: a choice ticks the stored value and delivers the chosen one",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRD_ChoiceRows))

_MMRD_ChoiceUnread(Root) {
	Item := _MMRD_ChoiceItem(), Item["choices"][1]["value"] := "", Root["m"] := [Item]
	Commands := Map("c", (Value) => 0)
	Rows := MenuRenderer_ChoiceRow("m", "c", Commands, Map())["items"]
	AssertEqual(0, Rows[1]["checked"], "an unread value is not the empty value")
	Rows := MenuRenderer_ChoiceRow("m", "c", Commands, Map("p", () => ""))["items"]
	AssertEqual(1, Rows[1]["checked"], "a stored empty value is ticked")
}
Test("manifest rows: a choice whose value cannot be read ticks nothing",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRD_ChoiceUnread))

_MMRD_ChoiceRefusals(Root) {
	Commands := Map("c", (Value) => 0), Getters := Map("p", () => "a")
	for Field, Bad in Map("i18n", "", "path", "", "choices", []) {
		Item := _MMRD_ChoiceItem(), Item[Field] := Bad, Root["m"] := [Item]
		AssertFalse(MenuRenderer_ChoiceRow("m", "c", Commands, Getters), "refused without its " . Field)
	}
	Item := _MMRD_ChoiceItem(), Item["choices"] := "a", Root["m"] := [Item]
	AssertFalse(MenuRenderer_ChoiceRow("m", "c", Commands, Getters))
	Item := _MMRD_ChoiceItem(), Item["id"] := "", Root["m"] := [Item]
	AssertFalse(MenuRenderer_ChoiceRow("m", "", Map("", (Value) => 0), Getters))
	Root["m"] := [_MMRD_ChoiceItem()]
	AssertTrue(MenuRenderer_ChoiceRow("m", "c", Commands, Getters) is Map, "the same row is admitted once complete")
	AssertFalse(MenuRenderer_ChoiceRow("m", "c", Map(), Getters), "no command, no row")
	AssertFalse(MenuRenderer_ChoiceRow("m", "z", Commands, Getters), "an undeclared id")
	Root["m"][1]["platforms"] := ["hs"]
	AssertFalse(MenuRenderer_ChoiceRow("m", "c", Commands, Getters), "another platform's choice")
	Item := _MMRD_ChoiceItem(), Item["type"] := "command", Root["m"] := [Item]
	AssertFalse(MenuRenderer_ChoiceRow("m", "c", Commands, Getters), "a row of another type")
}
Test("manifest rows: an incomplete choice is refused",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRD_ChoiceRefusals))

_MMRD_ChoiceCaption(Root) {
	Item := _MMRD_ChoiceItem(), Item["i18n"] := "k.slot", Item["show_current_choice"] := true, Root["m"] := [Item]
	Commands := Map("c", (Value) => 0), Stored := {Value: "a"}, Getters := Map("p", () => Stored.Value)
	Label() => MenuRenderer_ChoiceRow("m", "c", Commands, Getters)["label"]
	AssertEqual("Size Aye!", Label())
	Item["choices"][1]["current_i18n"] := "k.current"
	AssertEqual("Size Now!", Label(), "a choice may read differently as the current one")
	Stored.Value := "b"
	AssertEqual("Size > Literal!", Label())
	Stored.Value := "gone"
	AssertEqual("Size gone!", Label(), "a value that is no choice is shown as stored")
	Item["current_choice_placeholder"] := "Size"
	AssertEqual("gone {1}!", Label(), "the row names its own placeholder")
	Item["current_choice_label_value"] := true
	AssertEqual("Size {1}! = gone", Label(), "the locale joins label and value")
	Item["show_current_choice"] := false
	AssertEqual("Size {1}!", Label(), "only a row that asks shows its value")
}
Test("manifest rows: a choice caption shows its current value when declared",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRD_ChoiceCaption))

_MMRD_ChoiceFree(Root) {
	Item := _MMRD_ChoiceItem(), Root["m"] := [Item]
	Item["custom_command"] := "free", Item["custom_i18n"] := "k.free", Item["show_current_choice"] := true
	Item["i18n"] := "k.slot", Item["choices"][1]["value"] := 10
	Calls := {Free: 0}, Stored := {Value: 10}
	Commands := Map("c", (Value) => 0, "free", () => Calls.Free += 1), Getters := Map("p", () => Stored.Value)
	Row := MenuRenderer_ChoiceRow("m", "c", Commands, Getters), Rows := Row["items"]
	AssertEqual(4, Rows.Length)
	AssertTrue(Rows[3]["separator"], "a line parts the presets from the free entry")
	AssertEqual("Other…", Rows[4]["label"])
	AssertEqual(0, Rows[4]["checked"], "a preset value leaves the free entry unticked")
	AssertEqual("1:m1:c6:custom6:String4:free", Rows[4]["replay_id"])
	AssertEqual("Size Aye!", Row["label"])
	Rows[4]["action"].Call("native", 4)
	AssertEqual(1, Calls.Free)
	Stored.Value := 12.5
	Row := MenuRenderer_ChoiceRow("m", "c", Commands, Getters)
	AssertEqual(1, Row["items"][4]["checked"], "a value outside the presets is the free one")
	AssertEqual("Size 12.5!", Row["label"])
	Item["custom_unit_i18n"] := "k.unit"
	AssertEqual("Size 12.5 ms!", MenuRenderer_ChoiceRow("m", "c", Commands, Getters)["label"])
	Stored.Value := "text"
	AssertEqual("Size text!", MenuRenderer_ChoiceRow("m", "c", Commands, Getters)["label"],
		"a unit follows a number only")
	AssertEqual(0, MenuRenderer_ChoiceRow("m", "c", Commands, Map())["items"][4]["checked"],
		"an unread value is not a free one")
	Commands.Delete("free")
	AssertFalse(MenuRenderer_ChoiceRow("m", "c", Commands, Getters), "a free entry needs its command")
	Commands["free"] := () => 0
	Item.Delete("custom_i18n")
	AssertFalse(MenuRenderer_ChoiceRow("m", "c", Commands, Getters), "a free entry needs its caption")
}
Test("manifest rows: an open choice closes with a free entry",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRD_ChoiceFree))

_MMRD_ChoiceGreyed(Root) {
	global _MenuItemRefGreyedReasons
	Item := _MMRD_ChoiceItem(), Item["disabled_when"] := ["ready"], Root["m"] := [Item]
	Commands := Map("c", (Value) => 0), Ready := {Value: true}
	Getters := Map("p", () => "a", "ready", () => Ready.Value)
	AssertFalse(MenuRenderer_ChoiceRow("m", "c", Commands, Getters).Has("disabled"))
	Ready.Value := false
	Row := MenuRenderer_ChoiceRow("m", "c", Commands, Getters)
	AssertEqual(1, _MMFX_Field(Row, "disabled"))
	AssertEqual(2, Row["items"].Length, "without a reason the values stay readable")
	AssertEqual(0, _MenuItemRefGreyedReasons.Count)
	Item["disabled_reason_key"] := "k.why"
	Row := MenuRenderer_ChoiceRow("m", "c", Commands, Getters)
	AssertFalse(Row.Has("items"), "a greyed choice with a reason opens nothing")
	AssertEqual(1, _MMFX_Field(Row, "disabled"))
	AssertEqual("k.why", _MMFX_Field(Row, "disabled_reason_key"))
	AssertEqual("1:m1:c9:container", _MMFX_Field(Row, "replay_group"))
	AssertEqual("k.why", _MenuItemRefGreyedReasons.Get("1:m1:c7:command", ""), "a menu command can name the reason")
	Ready.Value := true
	Row := MenuRenderer_ChoiceRow("m", "c", Commands, Getters)
	AssertTrue(Row.Has("items"))
	AssertFalse(Row.Has("disabled_reason_key"), "a ready choice shows no reason")
}
Test("manifest rows: a greyed choice names its reason and opens nothing",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRD_ChoiceGreyed))





; ======================================
; ======================================
; ======= 3/ Switches & Commands =======
; ======================================
; ======================================

_MMRD_Toggle(Root) {
	global _MenuItemRefGreyedReasons
	Item := Map("type", "toggle", "id", "sw", "i18n", "k.title", "checked_when", ["on"])
	Root["m"] := [Item]
	Run := (*) => 0, On := {Value: true}, Ready := {Value: true}
	Getters := Map("on", () => On.Value, "ready", () => Ready.Value)
	Row := _MR_ToggleRowData(Item, "m", Map("sw", Run), Getters)
	AssertEqual("Title", _MMFX_Field(Row, "label"))
	AssertTrue(Row["action"] == Run)
	AssertEqual(1, Row["checked"])
	AssertEqual("1:m2:sw7:command", Row["replay_id"])
	AssertFalse(Row.Has("disabled"))
	On.Value := false
	AssertEqual(0, Row["checked_fn"].Call(), "a late click reads the live state")
	AssertEqual(0, _MR_ToggleRowData(Item, "m", Map("sw", Run), Getters)["checked"])
	Item["disabled_when"] := ["ready"], Ready.Value := false
	Row := _MR_ToggleRowData(Item, "m", Map("sw", Run), Getters)
	AssertEqual(1, _MMFX_Field(Row, "disabled"))
	AssertTrue(Row.Has("action") && Row.Has("checked_fn"), "without a reason the row keeps its command")
	Item["disabled_reason_key"] := "k.why"
	Row := _MR_ToggleRowData(Item, "m", Map("sw", Run), Getters)
	AssertEqual("k.why", _MMFX_Field(Row, "disabled_reason_key"))
	AssertFalse(Row.Has("action") || Row.Has("checked_fn"), "a reasoned grey row has nothing to run")
	AssertEqual("k.why", _MenuItemRefGreyedReasons.Get("1:m2:sw7:command", ""))
	Item["disabled_reasons"] := [Map("when", "absent", "reason_key", "k.newer")]
	AssertFalse(_MR_ToggleRowData(Item, "m", Map("sw", Run), Getters), "an unreadable reason case refuses the switch")
	Item.Delete("disabled_reasons")
	Item["disabled_reason_key"] := ""
	AssertFalse(_MR_ToggleRowData(Item, "m", Map("sw", Run), Getters), "a declared reason cannot be empty")
	Item["disabled_reason_key"] := 5
	AssertFalse(_MR_ToggleRowData(Item, "m", Map("sw", Run), Getters))
	Item.Delete("disabled_reason_key")
	AssertFalse(_MR_ToggleRowData(Item, "m", Map(), Getters), "a switch without its command")
	Item["command"] := "alt"
	AssertFalse(_MR_ToggleRowData(Item, "m", Map("sw", Run), Getters), "a named command replaces the id")
	AssertTrue(_MR_ToggleRowData(Item, "m", Map("alt", Run), Getters)["action"] == Run)
	for Field in ["id", "i18n"] {
		Bad := Item.Clone(), Bad[Field] := ""
		AssertFalse(_MR_ToggleRowData(Bad, "m", Map("alt", Run), Getters), "a switch needs its " . Field)
	}
}
Test("manifest rows: a category switch carries its state, command and reason",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRD_Toggle))

_MMRD_AppendToggle(Root) {
	Root["m"] := [Map("type", "toggle", "id", "sw", "i18n", "k.title", "checked_when", ["on"]),
		Map("type", "command", "id", "cmd", "i18n", "k.a")]
	Target := Menu(), Commands := Map("sw", (*) => 0, "cmd", (*) => 0), Getters := Map("on", () => 1)
	try {
		AssertEqual(1, MenuRenderer_AppendToggle(Target, "m", "sw", Commands, Getters))
		AssertEqual("Title/c|", _MMFX_Native(Target))
		AssertEqual(0, MenuRenderer_AppendToggle(Target, "m", "cmd", Commands, Getters), "a command is no switch")
		AssertEqual(0, MenuRenderer_AppendToggle(Target, "m", "none", Commands, Getters))
		AssertEqual(1, MenuRenderer_AppendCommand(Target, "m", "cmd", Commands))
		AssertEqual(0, MenuRenderer_AppendCommand(Target, "m", "sw", Commands, Getters), "a switch is no command")
		AssertEqual(0, MenuRenderer_AppendCommand(Target, "m", "cmd", Map()), "a command without its owner")
		AssertEqual("Title/c|Aye|", _MMFX_Native(Target), "a refusal draws nothing")
	} finally MenuDispatcher_PruneMenu(Target)
}
Test("manifest rows: a declared switch or command joins a caller's menu by its own type",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRD_AppendToggle))

_MMRD_Command(Root) {
	global _MenuItemRefGreyedReasons
	Item := Map("type", "check", "id", "ck", "i18n", "k.title", "checked_when", ["on"], "disabled_when", ["ready"])
	Root["m"] := [Item]
	Calls := {N: 0}, On := {Value: true}, Ready := {Value: true}
	Commands := Map("ck", (*) => (Calls.N += 1, "ran"))
	Getters := Map("on", () => On.Value, "ready", () => Ready.Value)
	Row := MenuRenderer_CheckRow("m", "ck", Commands, Getters)
	AssertEqual("Title", _MMFX_Field(Row, "label"))
	AssertEqual(1, Row["checked"])
	AssertEqual("ran", Row["action"].Call("native"))
	AssertEqual(1, Calls.N)
	Ready.Value := false
	AssertFalse(Row["action"].Call(), "a command refused since its menu was drawn does not run")
	AssertEqual(1, Calls.N)
	On.Value := false
	AssertEqual(0, Row["checked_fn"].Call())
	Row := MenuRenderer_CheckRow("m", "ck", Commands, Getters)
	AssertEqual(1, _MMFX_Field(Row, "disabled"))
	AssertTrue(Row.Has("action"))
	AssertEqual(0, _MenuItemRefGreyedReasons.Count)
	Item["disabled_reason_key"] := "k.why"
	Row := MenuRenderer_CheckRow("m", "ck", Commands, Getters)
	AssertEqual(3, Row.Count, "a reasoned grey row is a caption, its state and its reason")
	AssertEqual("Title", Row["label"])
	AssertEqual(1, _MMFX_Field(Row, "disabled"))
	AssertEqual("k.why", _MMFX_Field(Row, "disabled_reason_key"))
	AssertEqual("k.why", _MenuItemRefGreyedReasons.Get("1:m2:ck7:command", ""))
	Getters["newer"] := () => true
	Item["disabled_reasons"] := [Map("when", "newer", "reason_key", "k.newer")]
	AssertEqual("k.newer", _MMFX_Field(MenuRenderer_CheckRow("m", "ck", Commands, Getters), "disabled_reason_key"))
	Getters.Delete("newer")
	AssertFalse(MenuRenderer_CheckRow("m", "ck", Commands, Getters), "an unreadable reason case refuses the row")
	AssertFalse(MenuRenderer_CommandRow("m", "ck", Commands, Getters), "a check is not served as a command")
	Item["type"] := "command", Ready.Value := true
	Row := MenuRenderer_CommandRow("m", "ck", Commands, Getters)
	AssertFalse(Row.Has("checked") || Row.Has("checked_fn"), "a command has no checkmark")
	AssertFalse(Row.Has("disabled"))
	AssertFalse(MenuRenderer_CommandRow("m", "ck", Map(), Getters))
	Item["command"] := ""
	AssertTrue(MenuRenderer_CommandRow("m", "ck", Commands, Getters) is Map, "an empty command name means the id")
	Item["command"] := "alt"
	AssertFalse(MenuRenderer_CommandRow("m", "ck", Commands, Getters))
	Item["i18n"] := ""
	AssertFalse(MenuRenderer_CommandRow("m", "ck", Map("alt", (*) => 0), Getters), "a row needs its caption")
}
Test("manifest rows: a command runs only while its row is ready",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRD_Command))





; ===================================
; ===================================
; ======= 4/ Declared Parents =======
; ===================================
; ===================================

_MMRD_Parent(Root) {
	Item := Map("type", "group", "id", "g", "i18n", "k.title"), Root["m"] := [Item]
	Child := Menu()
	Row := MenuRenderer_GroupRow("m", "g", Child)
	AssertEqual("Title", _MMFX_Field(Row, "label"))
	AssertTrue(Row["submenu"] == Child)
	AssertEqual("1:m1:g9:container", Row["replay_group"])
	AssertEqual(3, Row.Count, "a plain parent carries nothing else")
	Item["checked_when"] := ["on"], Item["disabled_when"] := ["ready"]
	Row := MenuRenderer_GroupRow("m", "g", Child, Map("on", () => 1, "ready", () => 0))
	AssertEqual(1, _MMFX_Field(Row, "checked"))
	AssertEqual(1, _MMFX_Field(Row, "disabled"))
	AssertFalse(Row.Has("disabled_reason_key"))
	Item["disabled_reason_key"] := "k.why"
	Row := MenuRenderer_GroupRow("m", "g", Child, Map("on", () => 0, "ready", () => 0))
	AssertEqual(0, _MMFX_Field(Row, "checked"))
	AssertEqual("k.why", _MMFX_Field(Row, "disabled_reason_key"))
	Row := MenuRenderer_GroupRow("m", "g", Child, Map("on", () => 0, "ready", () => 1))
	AssertFalse(Row.Has("disabled") || Row.Has("disabled_reason_key"), "a ready parent shows no reason")
	for Field in ["checked_when", "disabled_when", "disabled_reason_key"]
		Item.Delete(Field)
	Item["i18n"] := "k.value", Item["caption_getter"] := "cap"
	Row := MenuRenderer_GroupRow("m", "g", Child, Map("cap", () => "100% %s"))
	AssertEqual("Value 100% %s", _MMFX_Field(Row, "label"), "the value is literal text")
	AssertFalse(Row.Has("replay_group"), "a contextual caption keeps its literal route")
	AssertFalse(MenuRenderer_GroupRow("m", "g", Child, Map("cap", () => 5)), "a number is no caption")
	AssertFalse(MenuRenderer_GroupRow("m", "g", Child, Map()), "a missing caption reader")
	AssertFalse(MenuRenderer_GroupRow("m", "g", Child, Map("cap", _MMRD_Throw)), "a failing caption reader")
	Item["i18n"] := "k.title"
	AssertFalse(MenuRenderer_GroupRow("m", "g", Child, Map("cap", () => "x")), "a caption without a slot takes no value")
	Item["i18n"] := "k.value.absent.%s"
	AssertFalse(MenuRenderer_GroupRow("m", "g", Child, Map("cap", () => "x")), "a raw key is no translated caption")
}
_MMRD_Throw(*) {
	throw Error("the reader failed")
}
Test("manifest rows: a declared parent joins its child, state and caption value",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRD_Parent))

_MMRD_ParentRefusals(Root) {
	Child := Menu(), Good := Map("type", "group", "id", "g", "i18n", "k.title")
	Root["m"] := [Good]
	AssertTrue(MenuRenderer_GroupRow("m", "g", Child) is Map)
	AssertFalse(MenuRenderer_GroupRow("", "g", Child))
	AssertFalse(MenuRenderer_GroupRow("m", "", Child))
	AssertFalse(MenuRenderer_GroupRow("m", "g", "menu"), "a child that is no menu")
	AssertFalse(MenuRenderer_GroupRow("m", "z", Child))
	for Field, Value in Map("type", "command", "i18n", "", "label_prefix", "> ", "platforms", ["hs"]) {
		Bad := Good.Clone(), Bad[Field] := Value, Root["m"] := [Bad]
		AssertFalse(MenuRenderer_GroupRow("m", "g", Child), "a parent refused for its " . Field)
	}
	Root["m"] := [Good, Good.Clone()]
	AssertFalse(MenuRenderer_GroupRow("m", "g", Child), "a doubled id is ambiguous")
}
Test("manifest rows: a parent that is not one unique declared group is refused",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRD_ParentRefusals))

_MMRD_Receiver(Root) {
	Item := Map("type", "group", "id", "g", "i18n", "k.title", "checked_when", ["on"]), Root["m"] := [Item]
	Child := Menu(), Getters := Map("on", () => true)
	Receive := MenuRenderer_GroupReceiver("m", "g")
	AssertTrue(HasMethod(Receive, "Call"))
	Row := Receive.Call(Child, Getters)
	AssertTrue(Row is Map && Row["submenu"] == Child)
	AssertEqual(1, Row["checked"])
	AssertFalse(Receive.Call("menu", Getters))
	AssertFalse(Receive.Call(Child, "getters"))
	AssertFalse(Receive.Call(Child, Map("on", "text")), "a state reader must be callable")
	Item["i18n"] := "k.a"
	AssertFalse(Receive.Call(Child, Getters), "a declaration changed since its capture is refused")
	Item["i18n"] := "k.title"
	AssertTrue(Receive.Call(Child, Getters) is Map, "the captured declaration is served again")
	Withdraw() {
		Item["i18n"] := "k.a"
		return true
	}
	AssertFalse(Receive.Call(Child, Map("on", Withdraw)), "a reader that changes the declaration is refused")
	Item["i18n"] := "k.title"
	AssertFalse(MenuRenderer_GroupReceiver("m", "z"))
	AssertFalse(MenuRenderer_GroupReceiver("m", ""))
	for Field, Value in Map("type", "command", "i18n", "", "platforms", ["linux"]) {
		Bad := Map("type", "group", "id", "g", "i18n", "k.title"), Bad[Field] := Value, Root["m"] := [Bad]
		AssertFalse(MenuRenderer_GroupReceiver("m", "g"), "no receiver for a parent refused for its " . Field)
	}
	Root["m"] := [Item, Item.Clone()]
	AssertFalse(MenuRenderer_GroupReceiver("m", "g"))
}
Test("manifest rows: a captured parent refuses a declaration changed since its capture",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRD_Receiver))

_MMRD_ReplayParent() {
	Item := Map("type", "group", "id", "g", "i18n", "k")
	AssertEqual("1:m1:g9:container", _MR_DeclaredReplayGroupIdentity(Item, "m"))
	for Field in ["caption_source", "caption_getters", "caption_getter", "caption_format", "caption_layout",
			"caption_joiner", "label_prefix", "caption_count_policy"] {
		Contextual := Item.Clone(), Contextual[Field] := "x"
		AssertEqual("", _MR_DeclaredReplayGroupIdentity(Contextual, "m"), "no shared route with " . Field)
	}
	Counted := Item.Clone(), Counted["caption_count_policy"] := _MMCP_Policy()
	AssertEqual("1:m1:g9:container", _MR_DeclaredReplayGroupIdentity(Counted, "m"), "a bounded count is cosmetic")
	Other := Item.Clone(), Other["type"] := "list"
	AssertEqual("", _MR_DeclaredReplayGroupIdentity(Other, "m"))
	Unnamed := Item.Clone(), Unnamed["i18n"] := ""
	AssertEqual("", _MR_DeclaredReplayGroupIdentity(Unnamed, "m"))
}
Test("manifest rows: only a parent with a fixed caption owns a replay route", _MMRD_ReplayParent)
