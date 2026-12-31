; menu/engine/item_ref.ahk

; ==============================================================================
; MODULE: Menu Item Reference (Windows)
; DESCRIPTION:
; The AutoHotkey port of common/menu/engine/item_ref.lua: names one tray
; row of menu_manifest.json from a binding (the menu_command action) or a
; workflow step, and runs it through the row the tray registered, so it does
; exactly what a click on that row does.
;
; FEATURES & RATIONALE:
; 1. One grammar with the Lua drivers: « <menu_key>/<row> », plus « :on »,
;    « :off » or « :toggle » for a check, toggle or feature row, « =<value> »
;    for a choice; the shared vectors of
;    common/tests/corpus/menu/menu_item_ref_vectors.json pin it.
; 2. The row is found by its canonical replay identity (_MR_ReplayIdentity),
;    the key the reload replay already trusts, deferred submenus completed
;    first; it runs through MenuCommandRun, the same gate as a click.
; 3. A row drawn once per entry is named with « @<entry> » after the row, the
;    stable key its provider marked it with (row_entries.ahk).
; 4. A greyed row refuses with the reason its tray shows; a row this platform
;    hides, or one the tray does not draw now, refuses with a shared reason.
; ==============================================================================

#Requires AutoHotkey v2.0

global MENU_ITEM_REF_BINDABLE := Map("command", true, "check", true, "toggle", true, "choice", true, "feature", true)
global MENU_ITEM_REF_SWITCHES := Map("check", true, "toggle", true, "feature", true)
; Reason key of each greyed row of the tray drawn now, by replay identity;
; cleared with the identities when the tray is rebuilt.
global _MenuItemRefGreyedReasons := Map()





; =======================================
; =======================================
; ======= 1/ Grammar and manifest =======
; =======================================
; =======================================

/**
 * Splits a reference into its parts, syntax only.
 * @param {Any} Text The reference.
 * @param {VarRef} Code Receives "syntax" when refused.
 * @returns {Map|Boolean} menu_key, row and entry ("" for none), plus mode or value; false when refused.
 */
MenuItemRef_Parse(Text, &Code := "") {
	Code := "syntax"
	if !(Text is String) || Text == "" || StrPut(Text, "UTF-8") - 1 > TimingsGet("limits", "menu_item_ref_bytes")
			|| RegExMatch(Text, "[\x00-\x1F\x7F]")
		return false
	if !RegExMatch(Text, "s)^([a-z][a-z0-9_]*)/(.+)$", &Parts)
		return false
	Ref := Map("menu_key", Parts[1])
	Rest := Parts[2]
	Eq := InStr(Rest, "=")
	if Eq {
		Row := SubStr(Rest, 1, Eq - 1)
		Value := SubStr(Rest, Eq + 1)
		if Value == ""
			return false
		Ref["value"] := Value
	} else if RegExMatch(Rest, "^([^:]+):([a-z]+)$", &ModeMatch) {
		Row := ModeMatch[1]
		if !(ModeMatch[2] == "on" || ModeMatch[2] == "off" || ModeMatch[2] == "toggle")
			return false
		Ref["mode"] := ModeMatch[2]
	} else {
		Row := Rest
	}
	Ref["entry"] := ""
	if RegExMatch(Row, "^([^@]+)@([A-Za-z0-9_.%/\-]+)$", &Named)
		Row := Named[1], Ref["entry"] := Named[2]
	if !RegExMatch(Row, "^[A-Za-z0-9_][A-Za-z0-9_.]*$")
		return false
	Ref["row"] := Row
	Code := ""
	return Ref
}

/**
 * The row name of a manifest row: its id, or the config path of a feature.
 * @param {Map} Item Manifest row.
 * @returns {String} Empty when the row has neither.
 */
MenuItemRef_RowName(Item) {
	if !(Item is Map)
		return ""
	Name := Item.Get("type", "") == "feature" ? Item.Get("path", "") : Item.Get("id", "")
	return Name is String ? Name : ""
}

/** Whether a manifest row is drawn on a platform ("ahk", "hs" or "linux"). */
MenuItemRef_ForPlatform(Item, Platform) {
	if !Item.Has("platforms") || !(Item["platforms"] is Array)
		return true
	for Name in Item["platforms"]
		if Name == Platform
			return true
	return false
}

/** A manifest scalar as the reference spells it. */
MenuItemRef_ValueText(Value) {
	; %g writes no trailing zero of its own: those it leaves are digits of the number.
	return Value is Float ? Format("{:.15g}", Value) : String(Value)
}

/**
 * Checks a reference against the manifest.
 * @param {Map} Root Decoded menu_manifest.json.
 * @param {String} Platform "ahk", "hs" or "linux".
 * @param {Any} Text The reference.
 * @param {VarRef} Code Receives the closed refusal code.
 * @returns {Map|Boolean} key, menu_key, row, type, mode, value, choice_value,
 *     item, available and reason_key; false when refused.
 */
MenuItemRef_Resolve(Root, Platform, Text, &Code := "") {
	global MENU_ITEM_REF_BINDABLE, MENU_ITEM_REF_SWITCHES
	Ref := MenuItemRef_Parse(Text, &Code)
	if !Ref
		return false
	Rows := (Root is Map && Root.Has(Ref["menu_key"])) ? Root[Ref["menu_key"]] : 0
	if Rows is Map && Rows.Has("rows")
		Rows := Rows["rows"]
	Matches := [], Visible := 0
	if Rows is Array {
		for Item in Rows {
			if Item is Map && MenuItemRef_RowName(Item) == Ref["row"] {
				Matches.Push(Item)
				if MenuItemRef_ForPlatform(Item, Platform)
					Visible := Item
			}
		}
	}
	if !Matches.Length {
		Code := "unknown_item"
		return false
	}
	Item := Visible ? Visible : Matches[1]
	if !Visible {
		; Twins of one row share a name; a hidden one reads with its greyed twin.
		for Other in Matches
			if Other.Get("unavailable", "") == "grey"
				Item := Other
	}
	Kind := Item.Get("type", "")
	; A switch that lets code run answers a click alone
	if Item.Get("click_only", false) {
		Code := "click_only"
		return false
	}
	; A list has no row of its own: one of its entries is a switch or a command,
	; which only the tray knows, so its mode is checked when it runs.
	Listed := Kind == "list" && Ref["entry"] != ""
	if !MENU_ITEM_REF_BINDABLE.Has(Kind) && !Listed {
		Code := "not_bindable"
		return false
	}
	ChoiceValue := ""
	if Listed {
		Code := Ref.Has("value") ? "value_forbidden" : ""
	} else if MENU_ITEM_REF_SWITCHES.Has(Kind) {
		Code := Ref.Has("value") ? "value_forbidden" : !Ref.Has("mode") ? "mode_required" : ""
	} else if Kind == "choice" {
		Code := Ref.Has("mode") ? "mode_forbidden" : !Ref.Has("value") ? "value_required" : "unknown_value"
		if Code == "unknown_value" && Item.Has("choices") && Item["choices"] is Array {
			for Choice in Item["choices"] {
				if Choice is Map && Choice.Has("value") && MenuItemRef_ValueText(Choice["value"]) == Ref["value"] {
					ChoiceValue := Choice["value"]
					Code := ""
				}
			}
		}
	} else {
		Code := Ref.Has("mode") ? "mode_forbidden" : Ref.Has("value") ? "value_forbidden" : ""
	}
	if Code != ""
		return false
	Key := Ref["menu_key"] . "/" . Ref["row"] . (Ref.Has("value") ? "=" . Ref["value"] : "")
	Resolved := Map("key", Key, "menu_key", Ref["menu_key"], "row", Ref["row"], "type", Kind,
		"entry", Ref["entry"], "mode", Ref.Get("mode", ""), "value", Ref.Get("value", ""), "choice_value", ChoiceValue,
		"item", Item, "available", Visible ? true : false, "reason_key", "")
	if !Visible
		Resolved["reason_key"] := Item.Get("unavailable", "") == "grey" && Item.Get("reason_key", "") != ""
			? Item["reason_key"] : "menu_command.refused.hidden"
	return Resolved
}

/** Whether a reference names a runnable row of this driver's manifest. */
MenuItemRef_IsValid(Text) {
	return MenuItemRef_Resolve(_MM_GetManifestRoot(), "ahk", Text) is Map
}

/**
 * The replay identity the tray registers for a resolved row.
 * @param {Map} Resolved What MenuItemRef_Resolve returned.
 * @returns {String}
 */
MenuItemRef_Identity(Resolved) {
	if Resolved["type"] == "feature"
		return _MR_ReplayIdentity("@feature", Resolved["row"])
	if Resolved["type"] == "choice"
		return _MR_ReplayIdentity(Resolved["menu_key"], Resolved["row"], "choice", Resolved["choice_value"])
	return _MR_ReplayIdentity(Resolved["menu_key"], Resolved["row"])
}

/** Records the reason of a greyed row the renderer drew, by its identity. */
MenuItemRef_NoteGreyed(Identity, ReasonKey) {
	global _MenuItemRefGreyedReasons
	; The declaration and MenuItemRef_ClearGreyed own this Map; anything else
	; would drop the reasons a refused reference must show.
	if !(_MenuItemRefGreyedReasons is Map)
		throw TypeError("The greyed-row reasons of the tray are not a Map.", -1)
	if Identity is String && Identity != "" && ReasonKey is String && ReasonKey != ""
		_MenuItemRefGreyedReasons[Identity] := ReasonKey
}

/** Forgets the greyed rows of a retired tray. */
MenuItemRef_ClearGreyed() {
	global _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
}





; =====================================
; =====================================
; ======= 2/ Running a tray row =======
; =====================================
; =====================================

; Every leaf of the live tray that Wanted (ItemId, EntryPath) accepts.
_MenuItemRefCollect(Handle, Wanted, Matches, Seen, Path := "") {
	if Seen.Has(Handle)
		return
	Seen[Handle] := true
	Loop _MenuReloadReplayCount(Handle) {
		Position := A_Index - 1
		Flags := TrayMenuHandleItemState(Handle, Position)
		if Flags == 0xFFFFFFFF
			throw OSError(A_LastError, A_ThisFunc, "A tray row's state could not be read.")
		Sub := TrayMenuSubmenuHandle(Handle, Position)
		if Sub {
			_MenuItemRefCollect(Sub, Wanted, Matches, Seen, MenuRowEntry_Path(Path, MenuRowEntry_OfSubmenu(Sub)))
			continue
		}
		ItemId := TrayMenuHandleItemId(Handle, Position)
		if Wanted.Call(ItemId, MenuRowEntry_Path(Path, MenuRowEntry_OfLeaf(ItemId)))
			Matches.Push({ItemId: ItemId, Handle: Handle, Position: Position + 1, Flags: Flags,
				Label: _MenuReloadReplayLabel(Handle, Position)})
	}
}

; Whether a leaf is the row a reference names: by its declared identity, or by
; the list that drew it when it has none (Identity ""); Entry "" takes any entry.
_MenuItemRefWanted(Key, Identity, Entry, ItemId, Path) {
	if Entry != "" && !(Path == Entry)
		return false
	if Identity != ""
		return _MenuReloadReplayIdentityOf(ItemId) == Identity
	Leaf := MenuRowEntry_OfLeaf(ItemId)
	return IsObject(Leaf) && Leaf.List == Key
}

/**
 * Decides what a resolved reference does on the live tray.
 * @param {Map} Resolved What MenuItemRef_Resolve returned.
 * @returns {Object} Status ("ran", "already", "refused"), ReasonKey, Target.
 */
MenuItemRef_Plan(Resolved) {
	global _MenuPopulationPublished, _MenuItemRefGreyedReasons, _MenuDispatchCallbacks, MENU_ROW_ENTRY_SEPARATOR
	if !Resolved["available"]
		return {Status: "refused", ReasonKey: Resolved["reason_key"]}
	Listed := Resolved["type"] == "list"
	Entry := Resolved["entry"]
	Identity := Listed ? "" : MenuItemRef_Identity(Resolved)
	if IsSet(_MenuPopulationPublished) && _MenuPopulationPublished is MenuPopulation {
		if Listed {
			Keys := StrSplit(Entry, MENU_ROW_ENTRY_SEPARATOR)
			_MenuPopulationPublished.CompleteEntry(Keys[Keys.Length])
		} else
			_MenuPopulationPublished.CompleteReplayIdentity(Identity)
	}
	Matches := []
	_MenuItemRefCollect(_MenuReloadReplayRootMenu().Handle, _MenuItemRefWanted.Bind(Resolved["key"], Identity, Entry),
		Matches, Map())
	if Matches.Length > 1
		return {Status: "refused", ReasonKey: "menu_command.refused.per_entry"}
	Greyed := _MenuItemRefGreyedReasons.Get(Identity, "")
	if Matches.Length == 0 && Resolved["type"] == "choice" {
		Parent := _MR_ReplayIdentity(Resolved["menu_key"], Resolved["row"])
		Greyed := _MenuItemRefGreyedReasons.Get(Parent, Greyed)
	}
	if Matches.Length == 0
		return {Status: "refused", ReasonKey: Greyed != "" ? Greyed
			: Entry != "" ? "menu_command.refused.entry_gone" : "menu_command.refused.not_shown"}
	Target := Matches[1]
	if (Target.Flags & 0x3) || !_MenuDispatchCallbacks.Has(Target.ItemId)
		return {Status: "refused", ReasonKey: Greyed != "" ? Greyed : "menu_command.refused.greyed"}
	Checked := (Target.Flags & 0x8) ? true : false
	Mode := Resolved["mode"]
	if Listed && (Mode != "") != MenuRowEntry_OfLeaf(Target.ItemId).Switches
		return {Status: "refused", ReasonKey: Mode != "" ? "menu_command.error.mode_forbidden" : "menu_command.error.mode_required"}
	if (Mode == "on" && Checked) || (Mode == "off" && !Checked) || (Resolved["type"] == "choice" && Checked)
		return {Status: "already", ReasonKey: ""}
	return {Status: "ran", ReasonKey: "", Target: Target}
}

/**
 * Runs one menu item reference end to end: a binding's parameter or a
 * workflow step's. A refusal is notified with the reason the tray shows.
 * @param {String} Reference « <menu_key>/<row> » with its mode or value.
 * @param {Func} NotifyFn Test seam for the refusal notice.
 * @returns {Boolean} True when the row ran or already showed the asked state.
 */
MenuItemRef_Run(Reference, NotifyFn := 0) {
	global _MenuDispatchCallbacks, _MenuDispatchTokens
	LoggerStart("MenuCommand", "Menu command '{1}'.", Reference)
	Resolved := MenuItemRef_Resolve(_MM_GetManifestRoot(), "ahk", Reference, &Code)
	if !Resolved {
		LoggerError("MenuCommand", "Menu command '{1}' refused: {2}.", Reference, Code)
		_MenuItemRefNotify(StrReplace(t("menu_command.error." . Code), "{1}", Reference), NotifyFn)
		return false
	}
	Plan := MenuItemRef_Plan(Resolved)
	if Plan.Status == "refused" {
		Label := Resolved["item"].Get("i18n", "") != "" ? t(Resolved["item"]["i18n"]) : Reference
		LoggerWarn("MenuCommand", "Menu command '{1}' refused ({2}).", Reference, Plan.ReasonKey)
		_MenuItemRefNotify(StrReplace(StrReplace(t("menu_command.notice.refused"), "{1}", Label),
			"{2}", t(Plan.ReasonKey)), NotifyFn)
		return false
	}
	if Plan.Status == "already" {
		LoggerSuccess("MenuCommand", "Menu command '{1}': the row already shows the asked state.", Reference)
		return true
	}
	Target := Plan.Target
	Registration := {ItemId: Target.ItemId, Token: _MenuDispatchTokens[Target.ItemId]}
	MenuCommandRun(_MenuDispatchCallbacks[Target.ItemId],
		[Target.Label, Target.Position, MenuFromHandle(Target.Handle)], 0, 0, 0, Registration)
	LoggerSuccess("MenuCommand", "Menu command '{1}': ran.", Reference)
	return true
}

/**
 * Every row of the live tray a reference can name, in tray order, for the
 * binding editors: its menu path, its reference and its kind. A row drawn for
 * an entry is named with it; one whose entry has no stable key is left out, as
 * a reference cannot say which it means.
 * @returns {Array} Maps value (the reference without a mode), label (the path
 *     from the tray root), path (the submenu labels above it), leaf (its own
 *     label), type, disabled and hint (a greyed row's translated reason).
 */
MenuItemRef_TrayChoices() {
	ByIdentity := Map()
	Root := _MM_GetManifestRoot()
	for MenuKey, Rows in Root {
		if !(Rows is Array)
			continue
		for Item in Rows {
			if !(Item is Map) || !MENU_ITEM_REF_BINDABLE.Has(Item.Get("type", ""))
					|| !MenuItemRef_ForPlatform(Item, "ahk")
				continue
			Name := MenuItemRef_RowName(Item)
			if Name == ""
				continue
			Base := MenuKey . "/" . Name
			Kind := Item["type"]
			if Kind == "choice" {
				if Item.Has("choices") && Item["choices"] is Array {
					for Choice in Item["choices"]
						if Choice is Map && Choice.Has("value")
							ByIdentity[_MR_ReplayIdentity(MenuKey, Name, "choice", Choice["value"])] :=
								{Ref: Base . "=" . MenuItemRef_ValueText(Choice["value"]), Type: Kind}
				}
			} else {
				Identity := Kind == "feature" ? _MR_ReplayIdentity("@feature", Name) : _MR_ReplayIdentity(MenuKey, Name)
				ByIdentity[Identity] := {Ref: Base, Type: Kind}
			}
		}
	}
	Found := [], Seen := Map()
	_MenuItemRefTrayWalk(_MenuReloadReplayRootMenu().Handle, [], ByIdentity, Found, Seen, Map())
	Choices := []
	for Entry in Found
		if Seen[Entry.Ref] == 1
			Choices.Push(Map("value", Entry.Ref, "label", Entry.Label, "type", Entry.Type, "disabled", Entry.Disabled,
				"path", Entry.Path, "leaf", Entry.Leaf, "hint", Entry.Hint))
	return Choices
}

_MenuItemRefTrayWalk(Handle, Path, ByIdentity, Found, Seen, Visited, Entries := "") {
	global _MenuItemRefGreyedReasons
	if Visited.Has(Handle)
		return
	Visited[Handle] := true
	Loop _MenuReloadReplayCount(Handle) {
		Position := A_Index - 1
		Label := _MenuReloadReplayLabel(Handle, Position)
		Sub := TrayMenuSubmenuHandle(Handle, Position)
		if Sub {
			Path.Push(Label)
			_MenuItemRefTrayWalk(Sub, Path, ByIdentity, Found, Seen, Visited,
				MenuRowEntry_Path(Entries, MenuRowEntry_OfSubmenu(Sub)))
			Path.Pop()
			continue
		}
		ItemId := TrayMenuHandleItemId(Handle, Position)
		Identity := _MenuReloadReplayIdentityOf(ItemId)
		Leaf := MenuRowEntry_OfLeaf(ItemId)
		if Identity != "" && ByIdentity.Has(Identity)
			Entry := ByIdentity[Identity]
		else if IsObject(Leaf) && Leaf.List != ""
			Entry := {Ref: Leaf.List, Type: Leaf.Switches ? "check" : "command"}
		else
			continue
		Entry := {Ref: MenuItemRef_WithEntry(Entry.Ref, MenuRowEntry_Path(Entries, Leaf)), Type: Entry.Type}
		if StrPut(Entry.Ref, "UTF-8") - 1 > TimingsGet("limits", "menu_item_ref_bytes")
			continue
		Seen[Entry.Ref] := Seen.Get(Entry.Ref, 0) + 1
		Text := ""
		for Part in Path
			Text .= Part . " › "
		Flags := TrayMenuHandleItemState(Handle, Position)
		Disabled := Flags != 0xFFFFFFFF && (Flags & 0x3) ? true : false
		Reason := Disabled ? _MenuItemRefGreyedReasons.Get(Identity, "") : ""
		Found.Push({Ref: Entry.Ref, Type: Entry.Type, Label: Text . Label, Path: Path.Clone(), Leaf: Label,
			Disabled: Disabled, Hint: Reason != "" ? t(Reason) : ""})
	}
}

; A reference with the entry of its row, before its value: « row@entry=value ».
MenuItemRef_WithEntry(Ref, Entry) {
	if Entry == ""
		return Ref
	Eq := InStr(Ref, "=")
	return Eq ? SubStr(Ref, 1, Eq - 1) . "@" . Entry . SubStr(Ref, Eq) : Ref . "@" . Entry
}

_MenuItemRefNotify(Message, NotifyFn) {
	Options := Map("level", "warning")
	if HasMethod(NotifyFn, "Call")
		NotifyFn.Call(Message, Options)
	else
		try NotifierSend(Message, Options)
}
