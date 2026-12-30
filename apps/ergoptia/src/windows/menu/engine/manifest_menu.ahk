; menu/engine/manifest_menu.ahk

; ==============================================================================
; MODULE: Menu Renderer
; DESCRIPTION:
; Generic manifest-driven menu builder shared by all submenu builders.
; Reads a ``*_menu`` array from ``menu_manifest.json`` and constructs an AHK
; Menu object, dispatching each item type to the appropriate render function.
;
; FEATURES & RATIONALE:
; 1. Single renderer: every submenu (shortcuts, metrics, layout, hotstrings,
;    gestures, tap_holds) is built by the same loop — structure lives in the
;    manifest, not in per-submenu AHK code.
; 2. No escape hatch: the retired ``dynamic`` type handed a row back to the
;    caller, and the menu compiler refuses it now. A row whose contents are
;    runtime data is a ``list``, whose provider returns DATA drawn here; only
;    the legacy ``action`` type still hands its id to a caller handler.
; 3. Platform filtering: entries with a ``platforms`` array that does not
;    include "ahk" are silently skipped.
; ==============================================================================

#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk
#Include population.ahk

; Capture only built-in metadata at include, before DATA/user callbacks can run.
if !_MR_FrameNativeConstructorCurrent(Menu)
	throw Error("The native Menu constructor lost its interpreter-owned authority")






; =============================================
; =============================================
; ======= 1/ Manifest Root Access Layer =======
; =============================================
; =============================================

; Returns the parsed manifest root Map, or ``false`` on any read / parse failure.
;
; Thin delegate to the single shared accessor. This function used to keep its own
; independent cache of the very same menu_manifest.json, so the 12.5 KB file was
; decoded once here and again in menu/engine/manifest.ahk — ~44 ms of pure duplicate
; work on the boot path. One decoder means one decode per process, and the
; failure contract is inherited unchanged: a failed load is never cached, so a
; transient I/O error stays retryable instead of freezing the session into the
; fallback defaults.
_MR_GetManifestRoot() {
	return _MM_GetManifestRoot()
}

; Returns the array at ``Key`` inside the manifest root, or an empty Array.
_MR_GetMenuDef(Key) {
	Root := _MR_GetManifestRoot()
	if (Root == false) {
		return []
	}
	if !(Root.Has(Key)) {
		try LoggerWarn("MenuRenderer", "menu key '{1}' not found in manifest.", Key)
		return []
	}
	Arr := Root[Key]
	return (Arr is Array) ? Arr : []
}

; Read the shared Dynamic child records through the existing manifest owner.
; A missing declaration is a boot-model error, never an invented private order.
_MR_GetDynamicHotstringFamilies() {
	Root := _MR_GetManifestRoot()
	Node := Root is Map ? Root.Get("dynamic_hotstring_families", false) : false
	Rows := Node is Map ? Node.Get("rows", false) : false
	if !(Rows is Array) || !Rows.Length
		throw Error("Dynamic hotstring families require their shared menu declaration.")
	Result := [], Seen := Map()
	for Row in Rows {
		if !(Row is Map)
			throw Error("Dynamic hotstring family must be a record.")
		if Row.Get("separator", false) {
			if Row.Has("id")
				throw Error("Dynamic separator cannot also be a family.")
		} else {
			for Key in ["id", "section", "i18n", "legacy_key"] {
				if !Row.Has(Key) || Type(Row[Key]) != "String" || Row[Key] == ""
					throw Error("Dynamic hotstring family requires " . Key . ".")
			}
			if Seen.Has(Row["id"])
				throw Error("Duplicate Dynamic hotstring family: " . Row["id"] . ".")
			Seen[Row["id"]] := true
		}
		Result.Push(ManifestCloneValue(Row))
	}
	return Result
}

; Preserve the native legacy identities while sharing every displayed family.
_MR_DynamicHotstringsKeyMap() {
	Result := Map()
	for Row in _MR_GetDynamicHotstringFamilies() {
		if !Row.Get("separator", false)
			Result[Row["legacy_key"]] := Row["id"]
	}
	return Result
}

; The tray and headless native fixtures consume this same boot-order owner.
_MR_DynamicHotstringsOrder() {
	Result := []
	for Row in _MR_GetDynamicHotstringFamilies()
		Result.Push(Row.Get("separator", false) ? "-" : Row["legacy_key"])
	return Result
}





; ==============================================
; ==============================================
; ======= 2/ Platform Filter Helpers ==========
; ==============================================
; ==============================================

; Returns true when the entry is visible on ``Platform``.
; Driver-neutral: call as _MR_IsForPlatform(Entry, "ahk") for Windows,
; _MR_IsForPlatform(Entry, "linux") for the future Linux driver.
; An entry with no ``platforms`` restriction is visible on all platforms.
_MR_IsForPlatform(Entry, Platform) {
	if !(Entry is Map) or !Entry.Has("platforms") {
		return true
	}
	Plats := Entry["platforms"]
	if !(Plats is Array) {
		return true
	}
	for _, P in Plats {
		if P == Platform {
			return true
		}
	}
	return false
}

; Legacy alias: Windows driver entry point.
_MR_IsForAhk(Entry) {
	return _MR_IsForPlatform(Entry, "ahk")
}

; Safe map-get with a default value.
_MR_Get(Obj, Key, Default := "") {
	if !(Obj is Map) or !Obj.Has(Key) {
		return Default
	}
	return Obj[Key]
}




; ==============================================
; ==============================================
; ======= 3/ Core Renderer ====================
; ==============================================
; ==============================================

; Build an AHK Menu from a manifest menu definition array.
;
; ``ManifestKey``   — key in ``menu_manifest.json`` (e.g. "shortcuts_menu")
; ``CategoryName``  — v1 PascalCase master-gate category (e.g. "Shortcuts")
; ``DynamicHandlers`` — Map of id → Func to call for
;   ``type:"action"`` entries, which receive ``(Menu, CategoryName)`` and
;   populate the menu in place. The name is historical: the ``dynamic`` type
;   it once also served is retired, and a stale one is an unknown type below.
; ``GroupBuilders`` — Map of group_id → Func to call for ``type:"group"`` entries.
;   Each builder receives no arguments and returns a Menu object (or ``false``
;   to skip the entry entirely).
; ``ListProviders`` — Map of list_id → Func to call for ``type:"list"`` entries.
;   A provider returns DATA, never a Menu: each row is a Map with "label" and
;   optionally "action", "items", "checked", "disabled" or "separator", and this
;   renderer turns it into AHK menu items. The asymmetry is the point — a
;   provider that could return a finished Menu would be building menu items
;   outside the renderer again, which is what the list type exists to stop. The
;   macOS renderer takes the same shape, which is what lets a section rendered on
;   both drivers finally be compared.
;
; An optional empty target keeps caller-owned references used by native repaint
; callbacks while the shared declaration still owns command and separator order.
; Optional GroupDisabled maps declared ids to resolved native Boolean greying.
; Such groups must return a genuine Menu before any parent is attached.
; Returns the populated Menu object.
MenuRenderer_Build(ManifestKey, CategoryName, DynamicHandlers, GroupBuilders := "", ListProviders := "", Commands := "", StateGetters := "", TargetMenu := unset, GroupDisabled := unset, DeclaredFrames := unset) {
	if IsSet(TargetMenu) && (!(TargetMenu is Menu)
			|| TrayMenuItemCount(TargetMenu) != 0)
		throw Error("A manifest menu target must be an empty native menu.")
	if (GroupBuilders == "") {
		GroupBuilders := Map()
	}
	if (ListProviders == "") {
		ListProviders := Map()
	}
	; The two the declarative "check" / "command" types read. Optional so every
	; existing caller keeps working unchanged: a menu with no declarative row
	; passes neither, and the branch that needs them says so when one is missing
	; rather than rendering a row with no behaviour.
	if (Commands == "") {
		Commands := Map()
	}
	if (StateGetters == "") {
		StateGetters := Map()
	}

	if IsSet(GroupDisabled) {
		if !(GroupDisabled is Map)
			throw Error("Native group greying must be a Map.")
		for Id, Disabled in GroupDisabled {
			if Type(Id) != "String" || Id == "" || Type(Disabled) != "Integer"
				|| (Disabled != 0 && Disabled != 1)
				throw Error("Native group greying requires an explicit Boolean fact.")
		}
	}
	static FrameDataOwner := MenuRenderer_AppendFrameData, FrameSnapshotOwner := _MR_ReasonedGroupSnapshot
	if IsSet(DeclaredFrames) {
		if FrameDataOwner != MenuRenderer_AppendFrameData || FrameSnapshotOwner != _MR_ReasonedGroupSnapshot
			|| Object.Prototype.HasOwnProp.Call(FrameDataOwner, "Call")
			|| Object.Prototype.HasOwnProp.Call(FrameSnapshotOwner, "Call")
			throw Error("Declared frame DATA owner is unavailable")
		FrameBindings := FrameSnapshotOwner.Call(DeclaredFrames)
		HandlersReceipt := FrameSnapshotOwner.Call(DynamicHandlers)
		ProvidersReceipt := FrameSnapshotOwner.Call(ListProviders)
		if !FrameBindings || !(DeclaredFrames is Map) || !HandlersReceipt || !ProvidersReceipt
			throw Error("Declared frame DATA registrations must be plain")
		for FrameId, Binding in DeclaredFrames {
			if Type(FrameId) != "String" || FrameId == "" || !(Binding is Map)
				|| (DynamicHandlers is Map && DynamicHandlers.Has(FrameId)) || ListProviders.Has(FrameId)
				throw Error("Declared frame DATA registration has competing owners")
		}
	}
	; Inside a deferred build, each row's cost is its own probe segment
	; (MenuDeferredProbe); elsewhere the token is 0 and every step returns at once.
	ProbeToken := MenuDeferred_ProbeBegin(ManifestKey)
	if ProbeToken
		MenuDeferred_ProbeStep(ProbeToken, ManifestKey . ":prologue")
	MenuDef    := _MR_GetMenuDef(ManifestKey)
	if IsSet(TargetMenu)
		Result := TargetMenu
	else
		Result := Menu()
	ItemCount  := 0      ; real items added so far
	PendingSep := false  ; separator deferred until next real item

	; One question about write admission (a registry deep compare of about 21 ms) is asked by
	; every greyed row of a build. Within this synchronous build it has one answer.
	BuildMemo := _MR_BuildMemoEnter()
	BetweenRows := MenuRenderer_BetweenRows()
	; The rows each entry draws are read off the menu when the next entry starts:
	; the branches below leave through `continue`.
	OffRule := Map("reason_key", "", "roles", Map(), "settled", 0, "item", 0)
	try {
		for Item in MenuDef {
			if ProbeToken
				MenuDeferred_ProbeStep(ProbeToken, ManifestKey . "/" . _MR_Get(Item, "id", _MR_Get(Item, "type", "?")))
			; A submenu built before paint holds the native menu's loop, and the
			; keyboard hook waits on this thread for every #HotIf criterion
			; (2026-12-21: a 553-653 ms hold inside the menu).
			if BetweenRows
				BetweenRows.Call()
			_MR_OffRuleSettle(OffRule, Result, ManifestKey, StateGetters)
			OffRule["item"] := Item
			if !_MR_CommandLiteralPrefix(Item, &Prefix) {
				try LoggerError("MenuRenderer", "Invalid literal command prefix — row refused.")
				continue
			}
			if !_MR_IsForAhk(Item) {
				; A handler registered for an entry the platform filter drops is
				; always drift: the driver implements the action, the manifest says
				; this platform does not have it, and the row silently disappears
				; with nothing anywhere to explain why. Surface the asymmetry.
				FilteredId := _MR_Get(Item, "id")
				if (FilteredId != "" and DynamicHandlers is Map and DynamicHandlers.Has(FilteredId)) {
					try LoggerDebug("MenuRenderer", "Item '{1}' in '{2}' is platform-filtered out but a handler is registered for it — manifest/driver drift.", FilteredId, ManifestKey)
				}
				; Hidden unless declared `unavailable = "grey"`: not yet ported here, so
				; drawn disabled with the short form of its reason (the maintainer's
				; rule of 2026-09-30); a hidden row is not applicable here.
				if _MR_Get(Item, "unavailable") == "grey" {
					if PendingSep and ItemCount > 0
						Result.Add()
					PendingSep := false
					ItemCount += Item.Has("label_prefix")
						? _MR_RenderGreyedStandIn(Result, Item, ManifestKey, Prefix . t(_MR_Get(Item, "i18n")))
						: _MR_RenderGreyedStandIn(Result, Item, ManifestKey)
				}
				continue
			}

			if Item.Has("caption_count_policy") && !_MR_TranslatedCountPolicy(Item)
				continue
			ItemType := _MR_Get(Item, "type", "")

			if ItemType == "---" {
				; Defer separator — only flush when a real item follows.
				PendingSep := true
				continue
			}

			; Frame DATA admission precedes every native effect belonging to this entry.
			if IsSet(DeclaredFrames) && DeclaredFrames.Has(_MR_Get(Item, "id")) {
				Id := _MR_Get(Item, "id")
				if ItemType != "list" || FrameDataOwner != MenuRenderer_AppendFrameData
					|| Object.Prototype.HasOwnProp.Call(FrameDataOwner, "Call")
					|| !_MR_ReasonedGroupCurrent(FrameBindings)
					|| !_MR_ReasonedGroupCurrent(HandlersReceipt) || !_MR_ReasonedGroupCurrent(ProvidersReceipt)
					|| (DynamicHandlers is Map && DynamicHandlers.Has(Id)) || ListProviders.Has(Id)
					throw Error("Declared frame DATA registration was withdrawn")
				Added := FrameDataOwner.Call(Result, ManifestKey, Id, DeclaredFrames[Id], MenuDef, Item, &FrameAdmitted, [FrameBindings, HandlersReceipt, ProvidersReceipt])
				if !FrameAdmitted
					throw Error("Declared frame DATA was refused before publication")
				; This frame owns its literal prefix; skipped frames never flush PendingSep.
				if Added > 0
					PendingSep := false
				ItemCount += Added
				continue
			}
			; Flush deferred separator before any real item (never at position 0).
			if PendingSep and ItemCount > 0 {
				Result.Add()
			}
			PendingSep := false

			if ItemType == "toggle" {
				ItemCount += _MR_RenderToggle(Result, Item, ManifestKey, Commands, StateGetters)

			} else if ItemType == "choice" {
				ItemCount += _MR_RenderChoice(Result, Item, ManifestKey, Commands, StateGetters)

			} else if ItemType == "feature" {
				_MR_RenderFeature(Result, Item, CategoryName)
				ItemCount++

			} else if ItemType == "action" {
				Id := _MR_Get(Item, "id")
				if (Id != "" and DynamicHandlers is Map and DynamicHandlers.Has(Id)) {
					(DynamicHandlers[Id])(Result, CategoryName)
					ItemCount++
				} else {
					; Manifest/handler drift: the entry exists but nothing can render
					; it, so the item simply vanishes from the menu. Every sibling
					; branch reports, and the unknown-item-type fallback below has
					; logged since it was written — this one was the exception.
					try LoggerWarn("MenuRenderer", "No handler for action item '{1}' in '{2}' — skipped.", Id, ManifestKey)
				}

			} else if ItemType == "section_header" {
				_MR_RenderSectionHeader(Result, Item)
				ItemCount++

			} else if ItemType == "group" {
				Id := _MR_Get(Item, "id")
				if IsSet(GroupDisabled) && GroupDisabled.Has(Id) {
					if !_MR_RenderGroup(Result, Item, CategoryName, GroupBuilders, ManifestKey, StateGetters, GroupDisabled[Id])
						throw Error("Declared native group '" . Id . "' was refused.")
				} else {
					_MR_RenderGroup(Result, Item, CategoryName, GroupBuilders, ManifestKey, StateGetters)
				}
				ItemCount++

			} else if ItemType == "letter_picker" {
				_MR_RenderLetterPicker(Result, Item, CategoryName)
				ItemCount++

			} else if ItemType == "list" {
				Id := _MR_Get(Item, "id")
				if (Id != "" and ListProviders is Map and ListProviders.Has(Id)) {
					Rows := (ListProviders[Id])()
					; The provider's data and its native rows are two segments.
					if ProbeToken
						MenuDeferred_ProbeStep(ProbeToken, ManifestKey . "/" . Id . ":render")
					MenuRowEntry_NameList(Rows, ManifestKey . "/" . Id)
					Added := _MR_RenderRows(Result, Rows, Id, 1)
					ItemCount += Added
				} else {
					; Same class of drift as the action branch: a list
					; entry with no provider is a whole menu section that vanishes
					try LoggerWarn("MenuRenderer", "No provider for list item '{1}' in '{2}' — skipped.", Id, ManifestKey)
				}

			} else if (ItemType == "check" or ItemType == "command") {
				if !Object.Prototype.HasOwnProp.Call(_MR_RenderCommand, "Call")
					ItemCount += _MR_RenderCommand(Result, Item, ManifestKey, Commands, StateGetters)

			} else {
				try LoggerWarn("MenuRenderer", "Unknown item type '{1}' in '{2}' — skipped.", ItemType, ManifestKey)
			}
		}
		_MR_OffRuleSettle(OffRule, Result, ManifestKey, StateGetters)
	} finally _MR_BuildMemoLeave(BuildMemo)

	; Positions are read before the separator pass can move a row.
	if ProbeToken
		MenuDeferred_ProbeStep(ProbeToken, ManifestKey . ":epilogue")
	Missing := _MR_UnavailableCapability(ManifestKey, MenuDef)
	if Missing is Map
		_MR_ApplyCapabilityGate(Result, OffRule, Missing)
	else
		_MR_ApplyCategoryOff(Result, OffRule)
	_MR_NormalizeSeparators(Result)
	MenuDeferred_ProbeEnd(ProbeToken)
	return Result
}

; Whether a menu's enable row reads off. An unanswered state is not "off": the
; row reports its drift where it is drawn, and the menu stays as built.
; @param Item {Map} The enable row: a toggle, or a choice with its off value.
; @returns {Boolean}
_MR_EnableRowReadsOff(Item, ManifestKey, StateGetters) {
	if _MR_Get(Item, "type") == "toggle" {
		for Key in Item["checked_when"] {
			if !StateGetters.Has(Key)
				return false
		}
		return !MenuRenderer_ResolveCheckedWhen(ManifestKey, Item["id"], StateGetters)
	}
	Path := Item["path"]
	return StateGetters.Has(Path) && (StateGetters[Path])() == Item["submenu_off_value"]
}

; What the category-off rule does to the rows one manifest entry draws: "live"
; stays clickable, "unreasoned" may already be grey for another cause and still
; owes the reason, "driver_grayed" is gray because the category is off
; (`disabled_when_off`) and owes it, "plain" owes it unless already gray, as a
; caption or a row naming its own reason is. The shared Lua renderer classifies
; identically.
_MR_OffRuleRole(Item) {
	if Item.Has("submenu_off_reason_key") || _MR_Get(Item, "readable_when_off", false)
		|| _MR_Get(Item, "independent_of_category", false)
		return "live"
	if Item.Has("disabled_when") && !Item.Has("disabled_reason_key") && _MR_IsForAhk(Item)
		return "unreasoned"
	if _MR_Get(Item, "disabled_when_off", false)
		return "driver_grayed"
	return "plain"
}

; Records the rows the previous entry drew, by one-based native position.
_MR_OffRuleSettle(OffRule, Result, ManifestKey, StateGetters) {
	Count := TrayMenuItemCount(Result)
	Item := OffRule["item"]
	if Item is Map {
		if Count > OffRule["settled"] && Item.Has("submenu_off_reason_key")
			&& _MR_EnableRowReadsOff(Item, ManifestKey, StateGetters)
			OffRule["reason_key"] := Item["submenu_off_reason_key"]
		Role := _MR_OffRuleRole(Item)
		; The capabilities each drawn row fixes, read by _MR_ApplyCapabilityGate.
		if !OffRule.Has("fixes")
			OffRule["fixes"] := Map()
		Fixes := _MR_Get(Item, "fixes", [])
		loop Count - OffRule["settled"] {
			OffRule["roles"][OffRule["settled"] + A_Index] := Role
			OffRule["fixes"][OffRule["settled"] + A_Index] := Fixes
			; The rows a driver draws below its setting are captions of it.
			if Role == "driver_grayed" && TrayMenuHandleItemText(Result.Handle, OffRule["settled"] + A_Index - 1) != ""
				Role := "plain"
		}
	}
	OffRule["settled"] := Count
}

; The capability probes of this driver: one per capability ([menu.capabilities]
; in menu.toml), registered by the owner of the engine it describes, read at
; every build. The Lua twin is common/menu/engine/capabilities.lua. A probe
; answers true, false, or "" while it cannot tell; "" and an unregistered
; capability leave the rows live. The owner of an engine registering again
; replaces its own probe; another owner is refused, so two engines never
; answer for one capability. Nothing registers here today: `remap_runtime` is
; not probed on Windows, whose tap-holds and chords are AutoHotkey hooks of this
; process, so no separate engine can be missing.
; @returns {Map} Map("probes", Map(), "owners", Map()).
_MenuCapabilityTable() {
	static Table := Map("probes", Map(), "owners", Map())
	return Table
}

; Registers the probe of one capability for its owner.
; @param Name {String} Capability name, as [menu.capabilities] declares it.
; @param Owner {String} The module that owns the engine.
; @param Probe {Func} Returns true, false, or "" while it cannot tell.
MenuCapability_Register(Name, Owner, Probe) {
	Table := _MenuCapabilityTable()
	if Type(Name) != "String" || !RegExMatch(Name, "^[a-z][a-z0-9_]*$")
		throw ValueError("A menu capability name must be snake_case.", -1, Name)
	if Type(Owner) != "String" || Owner == ""
		throw ValueError("Menu capability '" . Name . "' needs its owner.", -1)
	if !HasMethod(Probe)
		throw TypeError("Menu capability '" . Name . "' needs a probe function.", -1)
	if Table["owners"].Has(Name) && Table["owners"][Name] != Owner
		throw Error("Menu capability '" . Name . "' is already probed by " . Table["owners"][Name] . ".", -1)
	Table["probes"][Name] := Probe
	Table["owners"][Name] := Owner
}

; Reads one capability now.
; @param Name {String} Capability name.
; @param Err {VarRef} Receives why the probe gave no answer, or "".
; @returns {Integer|String} 1 or 0 as the probe answers; "" when no probe is
;   registered or it cannot tell yet.
MenuCapability_Read(Name, &Err := "") {
	Err := ""
	Probes := _MenuCapabilityTable()["probes"]
	if !Probes.Has(Name)
		return ""
	try Value := (Probes[Name])()
	catch as Failure {
		Err := Failure.Message
		return ""
	}
	if Value == ""
		return ""
	if Type(Value) != "Integer" || (Value != 0 && Value != 1) {
		Err := "probe returned " . Type(Value) . ", expected a Boolean or an empty answer"
		return ""
	}
	return Value
}

; Forgets every probe, for a test that registers its own.
MenuCapability_ResetForTest() {
	Table := _MenuCapabilityTable()
	Table["probes"] := Map()
	Table["owners"] := Map()
}

; The first capability a menu's enable row requires that this driver's probe
; answers unavailable. A capability Windows does not probe, an unregistered one
; and an unanswered probe leave the menu as built.
; @returns {Map|String} Map("name", "reason_key") of the missing capability, or "".
_MR_UnavailableCapability(ManifestKey, MenuDef) {
	for Item in MenuDef {
		if !(Item is Map) || _MR_Get(Item, "type") != "toggle" || !Item.Has("requires") || !_MR_IsForAhk(Item)
			continue
		Root := _MR_GetManifestRoot()
		Declared := Root.Has("capabilities") && Root["capabilities"] is Map ? Root["capabilities"] : Map()
		for Name in Item["requires"] {
			if !Declared.Has(Name) || !(Declared[Name] is Map) || !Declared[Name].Has("reason_key") {
				try LoggerError("MenuRenderer", "'{1}' requires the undeclared capability '{2}' — its rows stay live.", ManifestKey, Name)
				continue
			}
			if !_MR_IsForAhk(Declared[Name])
				continue
			Available := MenuCapability_Read(Name, &Err)
			if Err != ""
				try LoggerError("MenuRenderer", "The '{1}' capability probe gave no answer ({2}) — '{3}' stays live.", Name, Err, ManifestKey)
			if Available == 0
				return Map("name", Name, "reason_key", Declared[Name]["reason_key"])
		}
	}
	return ""
}

; Greys a finished submenu whose feature lacks a capability it requires: every
; row, the switch included and unticked, since nothing set here can take
; effect, except the entries whose `fixes` names it. Declared on the enable row
; in the manifest, so no driver lists the rows (maintainer, 2026-12-20). It
; replaces the category-off rule. A fix row is recognised by its own manifest
; entry here; the shared Lua renderer also follows a fix a provider hands over.
_MR_ApplyCapabilityGate(Result, OffRule, Missing) {
	Suffix := " — " . _MR_ReasonHead(t(Missing["reason_key"]))
	Handle := Result.Handle
	loop TrayMenuItemCount(Result) {
		Position := A_Index
		Caption := TrayMenuHandleItemText(Handle, Position - 1)
		if Caption == ""
			continue
		Fixed := false
		for Name in OffRule.Get("fixes", Map()).Get(Position, [])
			Fixed := Fixed || Name == Missing["name"]
		if Fixed
			continue
		State := TrayMenuHandleItemState(Handle, Position - 1)
		if State == 0xFFFFFFFF
			throw OSError(A_LastError, -1, "GetMenuState failed")
		if !(State & 1) || OffRule["roles"].Get(Position, "plain") == "unreasoned"	; MF_GRAYED
			Result.Rename(Position . "&", Caption . Suffix)
		Result.Uncheck(Position . "&")
		Result.Disable(Position . "&")
	}
}

; Greys a finished category submenu whose enable row reads off: one rule,
; declared on that row in the manifest, so no driver restates it. A greyed row
; that opens a submenu opens nothing.
_MR_ApplyCategoryOff(Result, OffRule) {
	if OffRule["reason_key"] == ""
		return
	Suffix := " — " . _MR_ReasonHead(t(OffRule["reason_key"]))
	Handle := Result.Handle
	for Position, Role in OffRule["roles"] {
		Caption := TrayMenuHandleItemText(Handle, Position - 1)
		if Role == "live" || Caption == ""
			continue
		State := TrayMenuHandleItemState(Handle, Position - 1)
		if State == 0xFFFFFFFF
			throw OSError(A_LastError, -1, "GetMenuState failed")
		if !(State & 1) || Role == "unreasoned" || Role == "driver_grayed"	; MF_GRAYED
			Result.Rename(Position . "&", Caption . Suffix)
		Result.Disable(Position . "&")
	}
}




; ============================================
; ============================================
; ======= 4/ Per-Type Render Helpers =========
; ============================================
; ============================================

; How deep a list provider's rows may nest. A provider returning a structure that
; contains itself would recurse until the stack gave out, taking the whole menu
; with it, so this is a runaway-recursion guard — NOT a statement about how deep a
; menu may legitimately be. Kept equal to the shared Lua renderer's
; MAX_LIST_DEPTH so a list that renders on one driver cannot be silently
; truncated on another
;
; Raised 3 → 8 on 2026-08-07. Three was documented as "deeper than any menu the
; driver draws" and that was already false on macOS: the personal-extensions tree
; follows a folder the USER writes, so its depth is theirs to choose, and a single
; level of subfolder already reaches four. A cap sized for a hand-declared menu
; cannot bound a filesystem. This driver's own scan stops at _HS_SCAN_MAX_DEPTH
; (16) for the same tree
global MR_MAX_LIST_DEPTH := 8
; How many native menus _MR_DeclaredTwinLabel remembers before it forgets the
; destroyed ones; a tray rebuild creates a few dozen.
global MR_NATIVE_NAME_PRUNE_AT := 256

; Report a row written in the OTHER drivers' dialect, field by field.
;
; "title", "fn" and "menu" are the hs.menubar field names, and a provider row
; says "label", "action" and "items". The mistake costs nothing to make and used
; to cost everything to find: a "title" is not a label, so the row was dropped
; with a generic warning, and a "menu" was never read at all, so the row appeared
; with its whole subtree missing and NOTHING was logged. It happened three times
; on macOS in the days its menu moved onto the renderer. The shared Lua renderer
; carries the identical check, because a row that renders on one driver and
; vanishes on another is the exact failure this whole migration exists to end.
_MR_ReportDriverDialect(Row, ListId) {
	Named := Row.Has("label") ? Row["label"] : (Row.Has("title") ? Row["title"] : "?")
	if (Row.Has("title") and !Row.Has("label")) {
		try LoggerError("MenuRenderer", "List '{1}' row '{2}' uses 'title' — a provider row says 'label', so this row is dropped.", ListId, Named)
	}
	if (Row.Has("menu") and !Row.Has("items") and !Row.Has("submenu")) {
		try LoggerError("MenuRenderer", "List '{1}' row '{2}' hangs its subtree on 'menu' — a provider row says 'items' (or 'submenu' for a tree already built), so the row renders with nothing under it.", ListId, Named)
	}
	if (Row.Has("fn") and !Row.Has("action")) {
		try LoggerError("MenuRenderer", "List '{1}' row '{2}' carries 'fn' — a provider row says 'action', so the row does nothing when clicked.", ListId, Named)
	}
	; A Win32 item that opens a submenu sends no command, so the subtree wins
	; below and this action is dropped. Mirrors the shared Lua renderer, where the
	; same shape left four macOS categories impossible to switch on.
	if (Row.Has("action") and (Row.Has("items") or Row.Has("submenu"))) {
		try LoggerError("MenuRenderer", "List '{1}' row '{2}' carries both an 'action' and a subtree — a row that opens a submenu is never clicked, so the action can never run.", ListId, Named)
	}
}

; Turn a list provider's row DATA into AHK menu items.
;
; This is the only place a provider's rows become menu items, which is the whole
; reason the two shapes differ: a provider hands over labels, callbacks and
; nested rows, and knows nothing about Menu, Add or Check. A row missing a label
; is dropped with a warning rather than added blank — an unlabelled item is one
; the user cannot identify and cannot report.
;
; Returns the number of items added.
/**
 * The call made between two rows of every menu build, 0 when none: the boot
 * installs the keyboard hook guard's serve (KeyboardHookGuard_ServeHook), so a
 * submenu built before paint, which holds the native menu's loop, still
 * answers the hook's #HotIf requests.
 * @param {Func|Integer} Fn The call to install, 0 to remove it; omitted, read it.
 * @returns {Func|Integer} The installed call.
 */
MenuRenderer_BetweenRows(Fn := unset) {
	; Static ownership: the first tray render can precede this file's globals.
	static Installed := 0
	if IsSet(Fn) {
		if !HasMethod(Fn, "Call") && !(Fn is Integer && Fn == 0)
			throw TypeError("The call between menu rows must be callable or 0.", -1)
		Installed := Fn
	}
	return Installed
}

_MR_RenderRows(TargetMenu, Rows, ListId, Depth, PopulationOwner := unset, RequireTracking := false) {
	global MR_MAX_LIST_DEPTH
	global _MenuPopulationBuilding
	if !IsSet(PopulationOwner)
		PopulationOwner := _MenuPopulationBuilding

	if (Depth > MR_MAX_LIST_DEPTH) {
		try LoggerError("MenuRenderer", "List '{1}' nests deeper than {2} level(s) — truncated.", ListId, MR_MAX_LIST_DEPTH)
		return 0
	}
	if (!(Rows is Array)) {
		try LoggerWarn("MenuRenderer", "List '{1}' produced no row array — skipped.", ListId)
		return 0
	}
	; A tracked call renders a batch of a leaf whose complete list
	; MenuPopulation.Fill already made distinct; the batch alone cannot see it.
	if !RequireTracking
		Rows := _MR_NativeDistinctRows(Rows)

	Added := 0
	BetweenRows := MenuRenderer_BetweenRows()
	for Row in Rows {
		; The keyboard hook is answered between rows, as in MenuRenderer_Build.
		if BetweenRows
			BetweenRows.Call()
		if (!(Row is Map)) {
			try LoggerWarn("MenuRenderer", "List '{1}' produced a non-row entry — skipped.", ListId)
			continue
		}
		if (Row.Has("separator") and Row["separator"]) {
			TargetMenu.Add()
			continue
		}
		_MR_ReportDriverDialect(Row, ListId)
		Label := Row.Has("label") ? Row["label"] : ""
		if (Label == "") {
			try LoggerWarn("MenuRenderer", "List '{1}' produced a row with no label — skipped.", ListId)
			continue
		}
		; A greyed row that names why (disabled_reason_key) reads like every greyed
		; row with a reason, « label — head of the reason », and has nothing to run.
		Greyed := Row.Has("disabled") && Row["disabled"] && Row.Has("disabled_reason_key")
			&& Row["disabled_reason_key"] != ""
		if Greyed
			Label := Label . " — " . _MR_ReasonHead(t(Row["disabled_reason_key"]))
		; Rows carry literal text; only the native menu syntax treats & as a mnemonic.
		Label := StrReplace(Label, "&", "&&")

		if (Row.Has("items") and Row["items"] is Array) {
			if PopulationOwner is MenuPopulation && MenuPopulation_IsLeaf(Row["items"]) {
				SubMenu := PopulationOwner.Create(Row["items"], ListId, Depth + 1)
			} else {
				SubMenu := Menu()
				_MR_RenderRows(SubMenu, Row["items"], ListId, Depth + 1, PopulationOwner)
				_MR_NormalizeSeparators(SubMenu)
			}
			if Row.Has("replay_group")
				MenuReloadReplay_SetMenuIdentity(SubMenu, Row["replay_group"])
			MenuRowEntry_NoteSubmenu(SubMenu, Row)
			TargetMenu.Add(Label, SubMenu)
		} else if (Row.Has("submenu") and Row["submenu"] is Menu) {
			; A submenu this driver has ALREADY built as a native Menu.
			;
			; TRANSITIONAL, and narrow on purpose. The row itself — its label, its
			; checkmark, its position among the manifest's other rows — is
			; materialised here, which is the whole point; only the tree hanging off
			; it is still the driver's. That tree is `SubMenus[Category]`, assembled
			; by a different subsystem, and turning it into data is the next
			; migration rather than a precondition for this one.
			;
			; It is deliberately NOT `items`: a caller must say which of the two it
			; is handing over, so a Menu passed where row data was expected fails
			; here instead of rendering an empty submenu.
			if Row.Has("replay_group")
				MenuReloadReplay_SetMenuIdentity(Row["submenu"], Row["replay_group"])
			MenuRowEntry_NoteSubmenu(Row["submenu"], Row)
			TargetMenu.Add(Label, Row["submenu"])
		} else if (Row.Has("action") and (Row["action"] is Func
				or Row["action"] is MenuStartupUiCommand
				or Row["action"] is MenuStartupRepeatableToggleCommand) and !Greyed) {
			Tracked := RegisterMenuItem(TargetMenu, Label, Row["action"], Row.Get("replay_id", ""), Row.Get("checked_fn", 0))
			if RequireTracking && Tracked != 1
				throw Error("Native leaf command registration was refused")
			MenuRowEntry_NoteLeaf(TargetMenu, Row)
		} else {
			; A row with neither a submenu nor an action is a label; AHK needs a
			; callback regardless, so it gets an inert one and is disabled below.
			; A greyed declared row keeps its identity: a menu command naming it
			; finds it and refuses with its reason (item_ref.ahk); the reload
			; replay never resolves a disabled row.
			Tracked := RegisterMenuItem(TargetMenu, Label, (*) => "", Greyed ? Row.Get("replay_id", "") : "")
			if RequireTracking && Tracked != 1
				throw Error("Native leaf label registration was refused")
			MenuRowEntry_NoteLeaf(TargetMenu, Row)
		}

		; An optional per-row icon. Win32 menus can carry one and hs.menubar rows
		; cannot, which is why the language selector was the last common menu with
		; no shared declaration: describing it would have cost this driver its flags.
		; The field is optional, so a driver that cannot draw icons simply ignores it.
		; An icon that cannot be drawn leaves the row without one, and says so.
		if (Row.Has("icon") and Row["icon"] != "") {
			try TargetMenu.SetIcon(Label, Row["icon"])
			catch as Err
				LoggerWarn("MenuRenderer", "The icon of menu row '{1}' could not be drawn: {2}", Label, Err.Message)
		}
		if (Row.Has("checked") and Row["checked"]) {
			try TargetMenu.Check(Label)
		}
		; A row with none of the three — no nested rows, no native submenu, no
		; callback — is a label, and AHK needs it disabled to read as one.
		if ((Row.Has("disabled") and Row["disabled"])
			or (!Row.Has("items") and !Row.Has("action") and !Row.Has("submenu"))) {
			try TargetMenu.Disable(Label)
		}
		Added++
	}
	return Added
}

; Applies physical explicit affixes before any native child/command publication.
_MR_ExplicitCaption(Item, Getters, &Caption, RawTitle := unset) {
	I18nKey := _MR_Get(Item, "i18n")
	Caption := IsSet(RawTitle) ? RawTitle : t(I18nKey)
	_MR_CaptionFormat(Caption, "", &SourceSlot)
	Getter := _MR_Get(Item, "caption_getter")
	if !_MR_CaptionLayoutMetadata(Item) || Type(_MR_Get(Item, "id")) != "String" || _MR_Get(Item, "id") == ""
		|| Type(I18nKey) != "String" || I18nKey == "" || Type(Caption) != "String" || Caption == ""
		|| Caption == I18nKey || SourceSlot || !(Getters is Map) || !Getters.Has(Getter)
		|| !HasMethod(Getters[Getter], "Call") {
		try LoggerError("MenuRenderer", "Invalid explicit caption source — row refused.")
		return false
	}
	Value := Getters[Getter].Call()
	if Type(Value) != "String" {
		try LoggerError("MenuRenderer", "Invalid explicit caption receipt — row refused.")
		return false
	}
	Caption := Item["caption_layout"] == "prefix" ? Caption . Item["caption_joiner"] . Value
		: Value . Item["caption_joiner"] . Caption
	return true
}

; Accepts literal command decoration without replacing malformed Unicode units.
_MR_CommandLiteralPrefix(Item, &Prefix) {
	Prefix := ""
	if !(Item is Map)
		return false
	if !Item.Has("label_prefix")
		return true
	Prefix := Item["label_prefix"]
	if _MR_Get(Item, "type") != "command" || Type(Prefix) != "String"
		|| Type(_MR_Get(Item, "id")) != "String" || _MR_Get(Item, "id") == ""
		|| Type(_MR_Get(Item, "i18n")) != "String" || _MR_Get(Item, "i18n") == ""
		return false
	return _MR_PlainUnicodeCaption(Prefix)
}

; One literal Unicode validator serves command decoration and native record names.
_MR_PlainUnicodeCaption(Caption) {
	if Type(Caption) != "String"
		return false
	Position := 1
	while Position <= StrLen(Caption) {
		Unit := Ord(SubStr(Caption, Position, 1))
		if Unit < 0x20 || Unit == 0x7F
			return false
		if Unit >= 0xD800 && Unit <= 0xDBFF {
			if Position == StrLen(Caption)
				return false
			NextUnit := Ord(SubStr(Caption, Position + 1, 1))
			if NextUnit < 0xDC00 || NextUnit > 0xDFFF
				return false
			Position += 2
		} else {
			if Unit >= 0xDC00 && Unit <= 0xDFFF
				return false
			Position += 1
		}
	}
	return true
}

; Length-prefixed canonical parts survive locale and live-caption changes.
; Native values qualify choices by type; their display text never names an action.
_MR_ReplayIdentity(ManifestKey, RowId, Kind := "command", Value := unset) {
	Parts := [ManifestKey, RowId, Kind]
	if IsSet(Value) {
		if !(Value is String || Value is Integer || Value is Float)
			throw TypeError("A menu replay choice requires a scalar value.")
		Parts.Push(Type(Value), String(Value))
	}
	Key := ""
	for Index, Part in Parts {
		if !(Part is String) || (Index <= 3 && Part == "")
			throw ValueError("A menu replay identity requires nonempty canonical parts.")
		Key .= StrLen(Part) . ":" . Part
	}
	return Key
}

; AHK names a menu item by its caption: Menu.Add with a caption the menu already
; holds updates that item instead of adding one, and Check or Disable reach the
; first match. Two declared rows drawn into one menu may share a caption (the
; notification area and widget « colour by source » checks), so the later one
; gets a zero-width space per twin already drawn there: it reads the same and is
; its own native item. Only a DIFFERENT declared row earns it: drawing the same
; row again, and every provider or template append, keeps Menu.Add's in-place
; update, which the reload replay and template repairs rely on. Row data keeps
; the declared caption; only the native name differs.
; @param TargetMenu {Menu} The menu the row is drawn into.
; @param RowKey {String} The declaration and id of the row.
; @param Label {String} The caption the row would be added under.
; @returns {String} The caption to add the row under.
_MR_DeclaredTwinLabel(TargetMenu, RowKey, Label) {
	global MR_NATIVE_NAME_PRUNE_AT
	static ZeroWidthSpace := Chr(0x200B), Drawn := Map()
	; The captions declared rows drew, per native menu, keep the common case free
	; of native reads; a remembered caption is confirmed natively, so a menu that
	; was emptied or a recycled handle never earns a suffix it does not need.
	Handle := TargetMenu.Handle
	if !Drawn.Has(Handle) {
		if Drawn.Count >= MR_NATIVE_NAME_PRUNE_AT {
			Gone := []
			for Known in Drawn
				if TrayMenuHandleItemCount(Known) < 0
					Gone.Push(Known)
			for Known in Gone
				Drawn.Delete(Known)
		}
		Names := Map()
		Names.CaseSense := "Off"
		Drawn[Handle] := Names
	}
	Names := Drawn[Handle]
	while Names.Has(Label) && Names[Label] != RowKey
			&& _MR_MenuHoldsCaption(TargetMenu, StrReplace(Label, "&", "&&"))
		Label .= ZeroWidthSpace
	Names[Label] := RowKey
	return Label
}

; Keep every row of one list its own native item.
;
; AHK names menu items with the user locale's comparison, which gives some
; symbols no weight: « Ergopti » and « Ergopti➕ » (U+2795) name ONE item, so the
; later Menu.Add updates the earlier row in place and its command is never
; registered. A later row whose different caption the native match merges with an
; earlier one gets a zero-width space per collision, as declared twins do. The
; same caption drawn again keeps Menu.Add's in-place update. Only the native name
; differs: the provider's row Maps are left untouched.
; @param Rows {Array} The complete row list of one native menu.
; @returns {Array} Rows, with a relabelled copy in place of each colliding row.
_MR_NativeDistinctRows(Rows) {
	static ZeroWidthSpace := Chr(0x200B), MaxSuffixes := 8
	if !(Rows is Array)
		return Rows
	; Locale-equal captions share their letters and digits, so only captions with
	; the same skeleton need the comparison.
	Buckets := Map()
	Distinct := []
	for Row in Rows {
		if !(Row is Map) || !Row.Has("label") || !(Row["label"] is String) || Row["label"] == "" {
			Distinct.Push(Row)
			continue
		}
		Label := Row["label"]
		Skeleton := StrLower(RegExReplace(Label, "[^\p{L}\p{N}]"))
		if !Buckets.Has(Skeleton)
			Buckets[Skeleton] := []
		Bucket := Buckets[Skeleton]
		Suffixes := 0
		loop {
			Merged := false
			for Earlier in Bucket {
				; Case included: the native menu names « alpha » and « Alpha » one item.
				if StrCompare(Earlier, Label, "Locale") == 0 && StrCompare(Earlier, Label, true) != 0 {
					Merged := true
					break
				}
			}
			if !Merged
				break
			if ++Suffixes > MaxSuffixes
				throw Error("Menu caption '" . Row["label"] . "' cannot be made a distinct native item")
			Label .= ZeroWidthSpace
		}
		if Label !== Row["label"] {
			Row := Row.Clone()
			Row["label"] := Label
		}
		Bucket.Push(Label)
		Distinct.Push(Row)
	}
	return Distinct
}

; Whether a native row of TargetMenu already carries Caption, compared as AHK
; compares item names (case-insensitively).
_MR_MenuHoldsCaption(TargetMenu, Caption) {
	Loop TrayMenuItemCount(TargetMenu) {
		if TrayMenuItemCaption(TargetMenu, A_Index - 1) = Caption
			return true
	}
	return false
}

; Renders the same declared command/check in full and native-built menus.
_MR_CommandRowData(Item, ManifestKey, Commands, StateGetters) {
	if !_MR_CommandLiteralPrefix(Item, &Prefix) {
		try LoggerError("MenuRenderer", "Invalid literal command prefix — row refused.")
		return false
	}
	ItemType := _MR_Get(Item, "type")
	Id := _MR_Get(Item, "id")
	I18nKey := _MR_Get(Item, "i18n")
	CmdId := _MR_Get(Item, "command", Id)
	if CmdId == ""
		CmdId := Id
	if Id == "" || (I18nKey == "" && _MR_Get(Item, "caption_source") != "native") || !(Commands is Map) || !Commands.Has(CmdId) {
		try LoggerError("MenuRenderer", "Missing declaration or command for '{1}.{2}'.", ManifestKey, Id)
		return false
	}
	Label := unset
	if Item.Has("caption_format") && !_MR_ReadNumberedCaption(Item, StateGetters, &Label)
		return false
	if Item.Has("caption_source") && !_MR_ReadNativeCaption(Item, StateGetters, &Label)
		return false
	if Item.Has("caption_layout") || Item.Has("caption_joiner") {
		if !_MR_ExplicitCaption(Item, StateGetters, &Label)
			return false
	}
	if Item.Has("caption_getters") {
		if !_MR_ReadCaptionValues(Item, StateGetters, &Label)
			return false
	}
	if Item.Has("label_prefix")
		Label := Prefix . (IsSet(Label) ? Label : t(I18nKey))
	Disabled := MenuRenderer_ResolveDisabledWhen(ManifestKey, Id, StateGetters)
	ReasonKey := _MR_Get(Item, "disabled_reason_key")
	if Disabled && ReasonKey != "" && !_MR_DisabledReason(Item, ManifestKey, StateGetters, &ReasonKey)
		return false
	; A menu command naming this row refuses with the reason it shows (item_ref.ahk).
	if Disabled && ReasonKey != ""
		MenuItemRef_NoteGreyed(_MR_ReplayIdentity(ManifestKey, Id), ReasonKey)
	if Disabled && ReasonKey != "" && IsSet(Label)
		return Map("label", Label, "disabled", true, "disabled_reason_key", ReasonKey)
	if Disabled && ReasonKey != ""
		return Map("label", t(I18nKey), "disabled", true, "disabled_reason_key", ReasonKey)
	Row := Map("label", IsSet(Label) ? Label : t(I18nKey), "action", Commands[CmdId],
		"replay_id", _MR_ReplayIdentity(ManifestKey, Id))
	if Disabled
		Row["disabled"] := true
	if ItemType == "check" {
		Row["checked"] := MenuRenderer_ResolveCheckedWhen(ManifestKey, Id, StateGetters)
		; The dispatcher reads the live checkmark when a late command runs.
		Row["checked_fn"] := MenuRenderer_ResolveCheckedWhen.Bind(ManifestKey, Id, StateGetters)
	}
	return Row
}

_MR_RenderCommand(ResultMenu, Item, ManifestKey, Commands, StateGetters) {
	if !(Item is Map) || ObjGetBase(Item) != Map.Prototype
		return 0
	for Name in ObjOwnProps(Item)
		return 0
	Cohort := false, Getters := StateGetters
	if Item.Has("caption_format") {
		if Object.Prototype.HasOwnProp.Call(_MR_NumberedCommandCohort, "Call")
			return 0
		Cohort := _MR_NumberedCommandCohort(Item, ManifestKey, Commands, StateGetters)
		if !Cohort
			return 0
		Getters := Map()
		for Key, Getter in StateGetters {
			if !_MR_DeclaredParentCallable(Getter)
				return 0
			Getters[Key] := _MR_ReadNumberedCommandState.Bind(Cohort, Getter)
		}
	}
	Row := _MR_CommandRowData(Item, ManifestKey, Commands, Getters)
	if !(Row is Map)
		return 0
	if Cohort && (Object.Prototype.HasOwnProp.Call(_MR_NumberedCommandCurrent, "Call") || !_MR_NumberedCommandCurrent(Cohort))
		return 0
	; Keep the existing native stand-in owner and its untracked inert callback.
	if Row.Has("disabled_reason_key") && (Item.Has("caption_layout") || Item.Has("caption_joiner") || Item.Has("label_prefix") || Item.Has("caption_getters"))
		return _MR_RenderGreyedStandIn(ResultMenu,
			Map("id", _MR_Get(Item, "id"), "i18n", _MR_Get(Item, "i18n"),
				"reason_key", Row["disabled_reason_key"]), ManifestKey, Row["label"])
	if Row.Has("disabled_reason_key")
		return _MR_RenderGreyedStandIn(ResultMenu,
			Map("id", _MR_Get(Item, "id"), "i18n", _MR_Get(Item, "i18n"),
				"reason_key", Row["disabled_reason_key"]), ManifestKey)
	Row["label"] := _MR_DeclaredTwinLabel(ResultMenu, ManifestKey . "`n" . _MR_Get(Item, "id"), Row["label"])
	return _MR_RenderRows(ResultMenu, [Row], _MR_Get(Item, "id"), 1)
}

; Numbered command captions retain their actual visible declaration and ports.
_MR_NumberedCommandCohort(Item, ManifestKey, Commands, Getters) {
	Owners := [_MR_GetManifestRoot, _MR_GetMenuDef, _MR_FindItemById, _MR_ReasonedGroupSnapshot,
		_MR_ReasonedGroupCurrent, _MR_FrameReceiptCallablesCurrent, _MR_DeclaredParentCallable,
		_MR_CommandRowData, _MR_ReadNumberedCaption, _MR_RenderRows, _MR_NumberedCommandCurrent,
		_MR_ReadNumberedCommandState, _MR_RenderCommand, _MR_NumberedCommandCohort,
		_MM_GetManifestRoot, _MR_Get, _MR_IsForAhk, _MR_IsForPlatform]
	for Owner in Owners
		if !(Owner is Func || Owner is BoundFunc) || Object.Prototype.HasOwnProp.Call(Owner, "Call")
			return false
	if !(Item is Map) || !(Commands is Map) || !(Getters is Map)
		return false
	Root := _MR_GetManifestRoot()
	if !(Root is Map) || ObjGetBase(Root) != Map.Prototype
		return false
	for Name in ObjOwnProps(Root)
		return false
	Rows := _MR_GetMenuDef(ManifestKey)
	Source := _MR_ReasonedGroupSnapshot(Rows), CommandPorts := _MR_ReasonedGroupSnapshot(Commands)
	StatePorts := _MR_ReasonedGroupSnapshot(Getters)
	if !Source || !CommandPorts || !StatePorts
		return false
	Cohort := Map("root", Root, "key", ManifestKey, "rows", Rows, "item", Item,
		"id", _MR_Get(Item, "id"), "source", Source, "commands", CommandPorts,
		"states", StatePorts, "owners", Owners, "getters", Getters)
	return _MR_NumberedCommandCurrent(Cohort) ? Cohort : false
}

; Currentness is pure: no getter or callback is invoked during these comparisons.
_MR_NumberedCommandCurrent(Cohort) {
	CurrentOwners := [_MR_GetManifestRoot, _MR_GetMenuDef, _MR_FindItemById, _MR_ReasonedGroupSnapshot,
		_MR_ReasonedGroupCurrent, _MR_FrameReceiptCallablesCurrent, _MR_DeclaredParentCallable,
		_MR_CommandRowData, _MR_ReadNumberedCaption, _MR_RenderRows, _MR_NumberedCommandCurrent,
		_MR_ReadNumberedCommandState, _MR_RenderCommand, _MR_NumberedCommandCohort,
		_MM_GetManifestRoot, _MR_Get, _MR_IsForAhk, _MR_IsForPlatform]
	for Index, Owner in Cohort["owners"]
		if Owner != CurrentOwners[Index] || !(Owner is Func || Owner is BoundFunc)
			|| Object.Prototype.HasOwnProp.Call(Owner, "Call")
			return false
	Root := Cohort["root"]
	if ObjGetBase(Root) != Map.Prototype
		return false
	for Name in ObjOwnProps(Root)
		return false
	for Receipt in [Cohort["source"], Cohort["commands"], Cohort["states"]]
		if !_MR_ReasonedGroupCurrent(Receipt) || !_MR_FrameReceiptCallablesCurrent(Receipt)
			return false
	if _MR_GetManifestRoot() != Root || !Root.Has(Cohort["key"]) || Root[Cohort["key"]] != Cohort["rows"]
		|| _MR_FindItemById(Cohort["key"], Cohort["id"]) != Cohort["item"]
		return false
	return true
}

; A retained wrapper rechecks the full cohort on both sides of each actual read.
_MR_ReadNumberedCommandState(Cohort, Getter) {
	if Object.Prototype.HasOwnProp.Call(_MR_NumberedCommandCurrent, "Call") || !_MR_NumberedCommandCurrent(Cohort)
		throw Error("The numbered command owner was withdrawn before its state read.")
	Value := Getter.Call()
	if Object.Prototype.HasOwnProp.Call(_MR_NumberedCommandCurrent, "Call") || !_MR_NumberedCommandCurrent(Cohort)
		throw Error("The numbered command owner changed during its state read.")
	return Value
}

; Provider callbacks use the same current declaration as the drawn row.
_MR_CommandProviderDelivery(ManifestKey, CommandId, Action, Getters, *) {
	if MenuRenderer_ResolveDisabledWhen(ManifestKey, CommandId, Getters)
		return false
	return Action.Call()
}

/**
 * Supplies one declared command as provider data for a caller-owned menu.
 * @param {String} ManifestKey Owning shared menu declaration.
 * @param {String} CommandId Declared command identifier.
 * @param {Map} Commands Native callbacks indexed by command identifier.
 * @param {Map} StateGetters Native state readers.
 * @returns {Map|false} Canonical provider row or a refused declaration.
 */
_MR_DeclaredProviderRow(ManifestKey, CommandId, Commands, StateGetters, ExpectedType) {
	Item := _MR_FindItemById(ManifestKey, CommandId)
	if !(Item is Map) || _MR_Get(Item, "type") != ExpectedType || !_MR_IsForAhk(Item)
		return false
	Getters := IsSet(StateGetters) ? StateGetters : Map()
	Row := _MR_CommandRowData(Item, ManifestKey, Commands, Getters)
	if Row is Map && Row.Has("action")
		Row["action"] := _MR_CommandProviderDelivery.Bind(ManifestKey, CommandId, Row["action"], Getters)
	return Row
}

; A checked command uses the same declaration and retained readiness policy.
MenuRenderer_CommandRow(ManifestKey, CommandId, Commands, StateGetters := unset) {
	return _MR_DeclaredProviderRow(ManifestKey, CommandId, Commands,
		IsSet(StateGetters) ? StateGetters : Map(), "command")
}

/**
 * Captures one canonical parent before its actual native child builder runs.
 * @param {String} ManifestKey Owning declaration.
 * @param {String} RowId Identified group.
 * @returns {Func|false} Completed-child receiver, with no state read on admission.
 */
MenuRenderer_GroupReceiver(ManifestKey, RowId) {
	Owner := MenuRenderer_GroupRow
	if !_MR_DeclaredParentCallable(Owner)
		return false
	Root := _MR_GetManifestRoot(), Rows := _MR_GetMenuDef(ManifestKey)
	Selected := false, Matches := 0
	for Item in Rows {
		if _MR_Get(Item, "id") == RowId
			Selected := Item, Matches += 1
	}
	if Type(RowId) != "String" || RowId == "" || Matches != 1 || _MR_Get(Selected, "type") != "group"
		|| !_MR_IsForAhk(Selected) || Type(_MR_Get(Selected, "i18n")) != "String" || _MR_Get(Selected, "i18n") == ""
		|| (Selected.Has("caption_count_policy") && !_MR_TranslatedCountPolicy(Selected))
		return false
	Source := _MR_ReasonedGroupSnapshot(Rows)
	if !Source || MenuRenderer_GroupRow != Owner || !_MR_DeclaredParentCallable(Owner)
		return false
	return _MR_ReceiveDeclaredParent.Bind(ManifestKey, RowId, Root, Rows, Source, Owner)
}

; A callable identity alone does not own dispatch when the same object gains Call.
; Use the intrinsic property test, never the callable object's own HasOwnProp.
_MR_DeclaredParentCallable(Owner) {
	return (Owner is Func || Owner is BoundFunc)
		&& !Object.Prototype.HasOwnProp.Call(Owner, "Call")
}

_MR_DeclaredParentCurrent(Cohort) {
	if MenuRenderer_GroupRow != Cohort["owner"] || !_MR_DeclaredParentCallable(Cohort["owner"])
		|| _MR_GetManifestRoot() != Cohort["root"] || _MR_GetMenuDef(Cohort["key"]) != Cohort["rows"]
		|| !_MR_ReasonedGroupCurrent(Cohort["source"]) || !_MR_ReasonedGroupCurrent(Cohort["states"])
		return false
	for Key, Owner in Cohort["callables"]
		if !Cohort["getters"].Has(Key) || Cohort["getters"][Key] != Owner || !_MR_DeclaredParentCallable(Owner)
			return false
	return true
}

; Each wrapper checks the whole retained original cohort before and after the
; real getter. Withdrawal by one getter cannot invoke a later foreign getter.
_MR_ReadDeclaredParentState(Cohort, Owner) {
	if !_MR_DeclaredParentCurrent(Cohort)
		throw Error("The admitted native feature-parent owner was withdrawn.")
	Value := Owner.Call()
	if !_MR_DeclaredParentCurrent(Cohort)
		throw Error("The native feature-parent owner changed during its state read.")
	return Value
}

_MR_ReceiveDeclaredParent(ManifestKey, RowId, Root, Rows, Source, Owner, Child, Getters) {
	if !(Getters is Map) || !(Child is Menu)
		return false
	States := _MR_ReasonedGroupSnapshot(Getters)
	if !States
		return false
	Cohort := Map("owner", Owner, "root", Root, "key", ManifestKey, "rows", Rows,
		"source", Source, "states", States, "getters", Getters, "callables", Map())
	Guarded := Map()
	for Key, Getter in Getters {
		if !_MR_DeclaredParentCallable(Getter)
			return false
		Cohort["callables"][Key] := Getter
		Guarded[Key] := _MR_ReadDeclaredParentState.Bind(Cohort, Getter)
	}
	if !_MR_DeclaredParentCurrent(Cohort)
		return false
	try Row := Owner.Call(ManifestKey, RowId, Child, Guarded)
	catch
		return false
	if !(Row is Map) || !_MR_DeclaredParentCurrent(Cohort)
		return false
	return Row
}

/**
 * Supplies one declared parent around a completed native Menu.
 * @param {String} ManifestKey Owning shared menu declaration.
 * @param {String} RowId Unique declared group identity.
 * @param {Menu|MenuTemplateChild} NativeChild Finished child retained by identity.
 * @param {Map} StateGetters Actual native state readers.
 * @returns {Map|false} Canonical parent row or refused declaration.
 */
MenuRenderer_GroupRow(ManifestKey, RowId, NativeChild, StateGetters := unset) {
	if Type(ManifestKey) != "String" || ManifestKey == "" || Type(RowId) != "String" || RowId == "" {
		try LoggerError("MenuRenderer", "Invalid declared parent identity — provider row refused.")
		return false
	}
	; A template child is attached only while the renderer still publishes it.
	if NativeChild is MenuTemplateChild
		NativeChild := _MR_TemplateChildMenu(NativeChild)
	Selected := false
	Matches := 0
	for Item in _MR_GetMenuDef(ManifestKey) {
		if _MR_Get(Item, "id") == RowId {
			Selected := Item
			Matches += 1
		}
	}
	if Type(RowId) != "String" || RowId == "" || Matches != 1
		|| !(_MR_Get(Selected, "type") == "group") || Selected.Has("label_prefix") || !_MR_IsForAhk(Selected)
		|| ((Type(_MR_Get(Selected, "i18n")) != "String" || _MR_Get(Selected, "i18n") == "") && _MR_Get(Selected, "caption_source") != "native")
		|| !(NativeChild is Menu) {
		try LoggerError("MenuRenderer", "Missing or invalid declared parent '{1}.{2}' — provider row refused.", ManifestKey, RowId)
		return false
	}
	Getters := IsSet(StateGetters) ? StateGetters : Map()
	Label := _MR_Get(Selected, "caption_source") == "native" ? "" : t(_MR_Get(Selected, "i18n"))
	if Selected.Has("caption_count_policy") {
		if !_MR_ReadTranslatedCountCaption(Selected, Getters, &Label)
			return false
	} else if Selected.Has("caption_format") {
		if !_MR_ReadNumberedCaption(Selected, Getters, &Label)
			return false
	} else if Selected.Has("caption_source") {
		if !_MR_ReadNativeCaption(Selected, Getters, &Label)
			return false
	} else if Selected.Has("caption_getters") {
		if !_MR_ReadCaptionValues(Selected, Getters, &Label)
			return false
	} else if Selected.Has("caption_layout") || Selected.Has("caption_joiner") {
		if !_MR_ExplicitCaption(Selected, Getters, &Label, Label)
			return false
	} else if Selected.Has("caption_getter") {
		Getter := Selected["caption_getter"]
		_MR_CaptionFormat(Label, "", &SourceSlot)
		if Type(Getter) != "String" || Getter == "" || !SourceSlot || Label == Selected["i18n"]
			|| !(Getters is Map) || !Getters.Has(Getter) || !HasMethod(Getters[Getter], "Call") {
			try LoggerError("MenuRenderer", "Missing or invalid declared parent caption — provider row refused.")
			return false
		}
		try Value := Getters[Getter].Call()
		catch
			return false
		if Type(Value) != "String" {
			try LoggerError("MenuRenderer", "Invalid declared parent caption receipt — provider row refused.")
			return false
		}
		Label := _MR_CaptionFormat(Label, Value, &HasSlot)
	}
	Row := Map("label", Label, "submenu", NativeChild)
	ReplayGroup := _MR_DeclaredReplayGroupIdentity(Selected, ManifestKey)
	if ReplayGroup != ""
		Row["replay_group"] := ReplayGroup
	if MenuRenderer_ResolveDisabledWhen(ManifestKey, RowId, Getters) {
		Row["disabled"] := true
		if Selected.Has("disabled_reason_key")
			Row["disabled_reason_key"] := Selected["disabled_reason_key"]
	}
	if _MR_Get(Selected, "checked_when", 0) is Array
		Row["checked"] := MenuRenderer_ResolveCheckedWhen(ManifestKey, RowId, Getters)
	return Row
}

/**
 * Supplies an ordered declared child template as provider data.
 * @param {String} ManifestKey Shared child declaration.
 * @param {Map} Commands Native callback owners.
 * @param {Map} StateGetters Native state and current caption readers.
 * @param {Map} Children Native child data indexed by declared group identity.
 * @returns {Array|false} Canonical provider rows or a refused template.
 */
MenuRenderer_TemplateRows(ManifestKey, Commands, StateGetters, Children) {
	return _MR_TemplateRows(ManifestKey, Commands, StateGetters, Children, Map())
}

/**
 * Supplies inert status declared on an existing live provider row.
 * @param {String} ManifestKey Owning menu declaration.
 * @param {String} RowId Existing provider identity.
 * @param {String} Status Named native status to project.
 * @returns {Array|false} Translated inactive data or a refused declaration.
 */
MenuRenderer_StatusRows(ManifestKey, RowId, Status) {
	Owner := _MR_FindItemById(ManifestKey, RowId)
	Statuses := Owner is Map ? Owner.Get("status_rows", false) : false
	Def := Statuses is Map ? Statuses.Get(Status, false) : false
	if !(Def is Array) || Def.Length == 0 {
		try LoggerError("MenuRenderer", "Missing provider status '{1}.{2}.{3}' — rows refused.", ManifestKey, RowId, Status)
		return false
	}
	for Item in Def {
		if !(Item is Map)
			return false
		ItemType := Item.Get("type", "")
		Label := (ItemType == "label" || ItemType == "section_header")
			&& Item.Get("i18n", false) is String && Item["i18n"] != ""
		if ItemType != "---" && !Label
			return false
		for Field in Item
			if Field != "type" && !(Label && Field == "i18n")
				return false
	}
	return _MR_TemplateRows(ManifestKey, Map(), Map(), Map(), Map(), Def)
}

; Preflight the complete presentation target before collecting any callback/getter rows.
_MR_TemplateInertPresentation(ManifestKey, Checking, RowId := unset) {
	Def := _MR_GetMenuDef(ManifestKey)
	if Checking.Has(ManifestKey) || Def.Length == 0
		return false
	if IsSet(RowId) {
		Matches := 0
		for Item in Def {
			if _MR_Get(Item, "id") == RowId {
				Matches += 1
			}
		}
		if Matches != 1
			return false
	}
	Checking[ManifestKey] := true
	Loop Def.Length
		if !Def.Has(A_Index)
			return false
	for Item in Def {
		if !(Item is Map)
			return false
		Kind := _MR_Get(Item, "type")
		if Kind == "include" {
			Fields := Map("type", true, "section", true, "row_id", true)
			Section := _MR_Get(Item, "section")
			if Type(Section) != "String" || Section == ""
				|| (Item.Has("row_id") && (Type(Item["row_id"]) != "String" || Item["row_id"] == ""))
				return false
			Valid := Item.Has("row_id")
				? _MR_TemplateInertPresentation(Section, Checking, Item["row_id"])
				: _MR_TemplateInertPresentation(Section, Checking)
			if !Valid
				return false
		} else if Kind == "---" {
			Fields := Map("type", true, "platforms", true, "unavailable", true)
			if Item.Has("unavailable") && !(Item["unavailable"] == "hide")
				return false
		} else if Kind == "label" || Kind == "section_header" {
			Fields := Map("type", true, "id", true, "i18n", true, "platforms", true, "unavailable", true)
			Id := _MR_Get(Item, "id")
			Caption := _MR_Get(Item, "i18n")
			Unavailable := _MR_Get(Item, "unavailable")
			if Type(Caption) != "String" || Caption == ""
				|| (Item.Has("id") && (Type(Id) != "String" || Id == ""))
				|| (Kind == "label" && !Item.Has("id"))
				return false
			if Kind == "section_header" {
				Fields["reason_key"] := true
				if Item.Has("unavailable") && !(Unavailable == "hide") && !(Unavailable == "grey")
					return false
				if Unavailable == "grey" && !Item.Has("reason_key")
					return false
				if Item.Has("reason_key") && (Type(Item["reason_key"]) != "String" || Item["reason_key"] == "" || Unavailable == "hide")
					return false
			} else if Item.Has("unavailable") && !(Unavailable == "hide")
				return false
		} else
			return false
		for Field in Item
			if !Fields.Has(Field)
				return false
		if Item.Has("platforms") {
			Platforms := Item["platforms"]
			if !(Platforms is Array) || Platforms.Length == 0
				return false
			Seen := Map()
			Loop Platforms.Length {
				if !Platforms.Has(A_Index)
					return false
				Platform := Platforms[A_Index]
				if Type(Platform) != "String" || (!(Platform == "ahk") && !(Platform == "hs") && !(Platform == "linux")) || Seen.Has(Platform)
					return false
				Seen[Platform] := true
			}
		}
	}
	Checking.Delete(ManifestKey)
	return true
}

; Includes retain their declaration's original command readiness policy.
_MR_TemplateRows(ManifestKey, Commands, StateGetters, Children, Visiting, StatusDefinition := unset, RowId := unset) {
	Def := IsSet(StatusDefinition) ? StatusDefinition : _MR_GetMenuDef(ManifestKey)
	if IsSet(RowId) {
		Selected := false
		Matches := 0
		for Item in Def {
			if _MR_Get(Item, "id") == RowId {
				Selected := Item
				Matches += 1
			}
		}
		if Type(RowId) != "String" || RowId == "" || Matches != 1 {
			try LoggerError("MenuRenderer", "Missing or ambiguous child-template row '{1}.{2}' — rows refused.", ManifestKey, RowId)
			return false
		}
		Def := [Selected]
	}
	if Visiting.Has(ManifestKey) || Def.Length == 0 {
		try LoggerError("MenuRenderer", "Missing or cyclic child template '{1}' — provider rows refused.", ManifestKey)
		return false
	}
	Visiting[ManifestKey] := true
	Rows := []
	for Item in Def {
		if !_MR_CommandLiteralPrefix(Item, &Prefix)
			return false
		if Item.Has("caption_count_policy") && !_MR_TranslatedCountPolicy(Item)
			return false
		if !_MR_CaptionLayoutMetadata(Item) || !_MR_CaptionVectorMetadata(Item, StateGetters, _MR_IsForAhk(Item))
			|| (Item.Has("caption_format") && _MR_IsForAhk(Item) && !_MR_ReadNumberedCaption(Item, StateGetters, &NumberedCaption))
			|| (Item.Has("caption_source") && _MR_IsForAhk(Item) && !_MR_ReadNativeCaption(Item, StateGetters, &NativeCaption))
			return false
		if Item.Has("on_refusal") && _MR_Get(Item, "type") != "include" {
			try LoggerError("MenuRenderer", "Invalid presentation omission policy in '{1}' — rows refused.", ManifestKey)
			return false
		}
		if !_MR_IsForAhk(Item) && !(_MR_Get(Item, "type") == "section_header" && _MR_Get(Item, "unavailable") == "grey")
			continue
		ItemType := _MR_Get(Item, "type")
		Id := _MR_Get(Item, "id")
		if ItemType == "include" {
			Fields := Map("type", true, "section", true, "row_id", true, "present_when", true, "on_refusal", true)
			for Field in Item
				if !Fields.Has(Field)
					return false
			Section := _MR_Get(Item, "section")
			if Type(Section) != "String" || Section == ""
				return false
			Target := _MR_GetMenuDef(Section)
			Omit := Item.Has("on_refusal") && Item["on_refusal"] == "omit_presentation"
			if (Item.Has("on_refusal") && !Omit) || (!Omit && Target.Length == 0)
				return false
			if Item.Has("row_id") {
				SelectedId := Item["row_id"]
				Matches := 0
				for Child in Target
					if _MR_Get(Child, "id") == SelectedId
						Matches += 1
				if Type(SelectedId) != "String" || SelectedId == "" || Matches != 1
					return false
			}
			Present := true
			if Item.Has("present_when") {
				GetterKey := Item["present_when"]
				if Type(GetterKey) != "String" || GetterKey == "" || !StateGetters.Has(GetterKey)
					|| !HasMethod(StateGetters[GetterKey], "Call")
					return false
				try Present := StateGetters[GetterKey].Call()
				catch
					return false
				if Type(Present) != "Integer" || (Present != 0 && Present != 1)
					return false
			}
			PresentationValid := !Omit || (Item.Has("row_id")
				? _MR_TemplateInertPresentation(Section, Map(), Item["row_id"])
				: _MR_TemplateInertPresentation(Section, Map()))
			if !PresentationValid {
				try LoggerError("MenuRenderer", "Invalid inert presentation include '{1}' in '{2}' — presentation omitted.", Section, ManifestKey)
			} else if Present {
				Included := Item.Has("row_id")
					? _MR_TemplateRows(_MR_Get(Item, "section"), Commands, StateGetters, Children, Visiting, , Item["row_id"])
					: _MR_TemplateRows(_MR_Get(Item, "section"), Commands, StateGetters, Children, Visiting)
				if !(Included is Array)
					return false
				for Child in Included
					Rows.Push(Child)
			}
			continue
		}
		if ItemType == "list" {
			Fields := Map("type", true, "id", true, "platforms", true, "unavailable", true)
			for Field in Item
				if !Fields.Has(Field)
					return false
			Supplied := Children.Has(Id) ? _MR_TemplateNativeChildren(Id, Children[Id]) : false
			if !(Supplied is Array)
				return false
			for Child in Supplied
				Rows.Push(Child)
			continue
		}
		if ItemType == "---"
			Row := Map("separator", true)
		else if IsSet(StatusDefinition) && ItemType == "label"
			Row := Map("label", t(Item["i18n"]), "disabled", true)
		else if ItemType == "label" {
			Fields := Map("type", true, "id", true, "i18n", true, "platforms", true, "unavailable", true, "caption_getter", true, "caption_getters", true, "caption_layout", true, "caption_joiner", true)
			I18nKey := _MR_Get(Item, "i18n")
			Unavailable := _MR_Get(Item, "unavailable")
			Valid := Type(Id) == "String" && Id != "" && Type(I18nKey) == "String" && I18nKey != ""
				&& (!Item.Has("unavailable") || Unavailable == "hide")
			Valid := Valid && (!Item.Has("caption_getter") || (Type(Item["caption_getter"]) == "String"
				&& Item["caption_getter"] != "" && Type(Id) == "String" && Id != ""))
			for Field in Item {
				if !Fields.Has(Field)
					Valid := false
			}
			if !Valid {
				try LoggerError("MenuRenderer", "Invalid inert label in template '{1}' — provider rows refused.", ManifestKey)
				return false
			}
			Row := Map("label", t(I18nKey), "disabled", true)
		}
		else if ItemType == "section_header" {
			Fields := Map("type", true, "id", true, "i18n", true, "platforms", true,
				"unavailable", true, "reason_key", true, "caption_getter", true)
			I18nKey := _MR_Get(Item, "i18n")
			Unavailable := _MR_Get(Item, "unavailable")
			Reason := _MR_Get(Item, "reason_key")
			Valid := (!Item.Has("id") || (Type(Id) == "String" && Id != ""))
				&& Type(I18nKey) == "String" && I18nKey != ""
				&& (!Item.Has("unavailable") || Unavailable == "hide" || Unavailable == "grey")
				&& (Unavailable != "grey" || Item.Has("reason_key"))
				&& (!Item.Has("reason_key") || (Type(Reason) == "String" && Reason != ""
					&& Unavailable != "hide"))
			Valid := Valid && (!Item.Has("caption_getter") || (Type(Item["caption_getter"]) == "String"
				&& Item["caption_getter"] != "" && Type(Id) == "String" && Id != ""))
			for Field in Item {
				if !Fields.Has(Field)
					Valid := false
			}
			if !Valid {
				try LoggerError("MenuRenderer", "Invalid section header in template '{1}' — provider rows refused.", ManifestKey)
				return false
			}
			if _MR_IsForAhk(Item)
				Row := Map("label", MenuSectionTitle(t(I18nKey)), "disabled", true)
			else
				Row := Map("label", t(I18nKey) . " — " . _MR_ReasonHead(t(Reason)), "disabled", true)
		}
		else if ItemType == "command" {
			Row := MenuRenderer_CommandRow(ManifestKey, Id, Commands, StateGetters)
			if !(Row is Map)
				return false
		} else if ItemType == "check" {
			Row := MenuRenderer_CheckRow(ManifestKey, Id, Commands, StateGetters)
			if !(Row is Map)
				return false
		} else if ItemType == "group" && Children.Has(Id) && (Children[Id] is Array || HasMethod(Children[Id], "Call")) {
			Label := unset
			if Item.Has("caption_count_policy") && !_MR_ReadTranslatedCountCaption(Item, StateGetters, &Label)
				return false
			if Item.Has("caption_format") && !_MR_ReadNumberedCaption(Item, StateGetters, &Label)
				return false
			if Item.Has("caption_source") && !_MR_ReadNativeCaption(Item, StateGetters, &Label)
				return false
			if Item.Has("caption_layout") || Item.Has("caption_joiner") {
				if !_MR_ExplicitCaption(Item, StateGetters, &Label)
					return false
			}
			Items := Children[Id] is Array ? Children[Id] : _MR_TemplateNativeChildren(Id, Children[Id])
			if !(Items is Array)
				return false
			Row := Map("label", IsSet(Label) ? Label : t(_MR_Get(Item, "i18n")), "items", Items)
			ReplayGroup := _MR_DeclaredReplayGroupIdentity(Item, ManifestKey)
			if ReplayGroup != ""
				Row["replay_group"] := ReplayGroup
			if Item.Has("icon_getter") {
				IconGetter := Item["icon_getter"]
				if Type(IconGetter) != "String" || IconGetter == "" || !(StateGetters is Map)
					|| !StateGetters.Has(IconGetter) || !HasMethod(StateGetters[IconGetter], "Call")
					return false
				try Icon := StateGetters[IconGetter].Call()
				catch
					return false
				if Type(Icon) != "String"
					return false
				Row["icon"] := Icon
			}
			if Item.Has("disabled_when") && MenuRenderer_ResolveDisabledWhen(ManifestKey, Id, StateGetters) {
				Row["disabled"] := true
				if Item.Has("disabled_reason_key")
					Row["disabled_reason_key"] := Item["disabled_reason_key"]
			}
		}
		else {
			try LoggerError("MenuRenderer", "Missing child data or unsupported row in template '{1}' — provider rows refused.", ManifestKey)
			return false
		}
		if Item.Has("caption_getters") && ItemType != "command" && ItemType != "check" {
			if !_MR_ReadCaptionValues(Item, StateGetters, &Caption)
				return false
			Row["label"] := Prefix . Caption
		}
		CaptionGetter := _MR_Get(Item, "caption_getter")
		if !Item.Has("caption_format") && !Item.Has("caption_source") && CaptionGetter != "" && !((ItemType == "command" || ItemType == "group")
			&& (Item.Has("caption_layout") || Item.Has("caption_joiner"))) {
			if !StateGetters.Has(CaptionGetter) || !HasMethod(StateGetters[CaptionGetter], "Call") {
				try LoggerError("MenuRenderer", "Missing or invalid caption getter in template '{1}' — provider rows refused.", ManifestKey)
				return false
			}
			RawTitle := t(_MR_Get(Item, "i18n"))
			CaptionLayout := _MR_Get(Item, "caption_layout")
			if ItemType == "label" || ItemType == "section_header" {
				_MR_CaptionFormat(RawTitle, "", &SourceSlot)
				Valid := CaptionLayout == "" ? SourceSlot : !SourceSlot && Type(RawTitle) == "String"
					&& RawTitle != "" && RawTitle != _MR_Get(Item, "i18n")
				if !Valid {
					try LoggerError("MenuRenderer", "Invalid inert caption format in template '{1}' — provider rows refused.", ManifestKey)
					return false
				}
			}
			Value := CaptionLayout == "" ? StateGetters[CaptionGetter].Call() : ""
			Title := ItemType == "section_header" ? Row["label"] : RawTitle
			if Type(Value) != "String" {
				try LoggerError("MenuRenderer", "Invalid caption getter in template '{1}' — provider rows refused.", ManifestKey)
				return false
			}
			Caption := _MR_CaptionFormat(Title, Value, &HasSlot)
			if CaptionLayout != "" {
				if !_MR_ExplicitCaption(Item, StateGetters, &Caption, RawTitle)
					return false
				HasSlot := true
			}
			if (ItemType == "label" || ItemType == "section_header") && !HasSlot {
				try LoggerError("MenuRenderer", "Invalid inert caption format in template '{1}' — provider rows refused.", ManifestKey)
				return false
			}
			Row["label"] := Prefix . Caption
		}
		Rows.Push(Row)
	}
	Visiting.Delete(ManifestKey)
	return Rows
}

; Explicit numbered formats interpret only their original {1}; native values remain literal.
_MR_ReadNumberedCaption(Item, Getters, &Caption) {
	if _MR_Get(Item, "caption_format") != "numbered" || !InStr("|command|group|", "|" . _MR_Get(Item, "type") . "|")
		|| Type(_MR_Get(Item, "id")) != "String" || _MR_Get(Item, "id") == ""
		|| Type(_MR_Get(Item, "i18n")) != "String" || _MR_Get(Item, "i18n") == ""
		|| Item.Has("caption_getters") || Item.Has("caption_source") || Item.Has("caption_layout")
		|| Item.Has("caption_joiner") || Item.Has("label_prefix") || Item.Has("reason_key")
		|| Item.Has("disabled_reason_key") || !(Getters is Map)
		return false
	Getter := _MR_Get(Item, "caption_getter")
	if Type(Getter) != "String" || Getter == "" || !Getters.Has(Getter) || !HasMethod(Getters[Getter], "Call")
		return false
	Title := t(_MR_Get(Item, "i18n"))
	if Type(Title) != "String" || Title == _MR_Get(Item, "i18n") || !InStr(Title, "{1}") || !_MR_PlainUnicodeCaption(Title)
		return false
	Remainder := StrReplace(Title, "{1}", "")
	if InStr(Remainder, "{") || InStr(Remainder, "}")
		return false
	try Value := Getters[Getter].Call()
	catch
		return false
	if Type(Value) != "String" || !_MR_PlainUnicodeCaption(Value)
		return false
	Caption := StrReplace(Title, "{1}", Value)
	return true
}

; A translated caption consumes a bounded native count, not a supplied native label.
_MR_TranslatedCountPolicy(Item) {
	if _MR_Get(Item, "type") != "group" || Type(_MR_Get(Item, "id")) != "String" || _MR_Get(Item, "id") == ""
		|| Type(_MR_Get(Item, "i18n")) != "String" || _MR_Get(Item, "i18n") == ""
		return false
	for Field in ["caption_source", "caption_format", "caption_getter", "caption_getters", "caption_layout", "caption_joiner", "caption_count_getter", "caption_count_format", "label_prefix"]
		if Item.Has(Field)
			return false
	Policy := _MR_Get(Item, "caption_count_policy", false)
	if !(Policy is Map) || ObjGetBase(Policy) != Map.Prototype || Policy.Count != 6
		return false
	for Name in ObjOwnProps(Policy)
		return false
	Fields := Map("value_getter", true, "present_getter", true, "visibility", true, "style", true, "format", true, "maximum", true)
	for Field in Policy
		if !Fields.Has(Field)
			return false
	for Field in ["value_getter", "present_getter"]
		if Type(Policy[Field]) != "String" || Policy[Field] == ""
			return false
	Maximum := Policy["maximum"], CountFormat := Policy["format"]
	if !IsNumber(Maximum) || Type(Maximum) == "String" || Maximum != Maximum || Maximum < 0 || Maximum > 2**53 - 1 || Mod(Maximum, 1) != 0
		|| Type(CountFormat) != "String" || !_MR_PlainUnicodeCaption(CountFormat) || !_MR_CaptionValues(CountFormat, ["", ""], &Probe)
		return false
	for Field in ["visibility", "style"] {
		Values := Policy[Field]
		if !(Values is Map) || ObjGetBase(Values) != Map.Prototype || Values.Count != 3
			return false
		for Name in ObjOwnProps(Values)
			return false
		for Platform in ["ahk", "hs", "linux"] {
			if !Values.Has(Platform)
				return false
			Value := Values[Platform]
			if Type(Value) != "String" || (Field == "visibility" ? !(Value == "always" || Value == "available" || Value == "positive") : !(Value == "space" || Value == "decimal"))
				return false
		}
	}
	return Policy
}

_MR_ReadTranslatedCountCaption(Item, Getters, &Caption) {
	Policy := _MR_TranslatedCountPolicy(Item)
	if !Policy || !(Getters is Map)
		return false
	for Field in ["value_getter", "present_getter"]
		if !Getters.Has(Policy[Field]) || !_MR_DeclaredParentCallable(Getters[Policy[Field]])
			return false
	ValueOwner := Getters[Policy["value_getter"]], PresentOwner := Getters[Policy["present_getter"]]
	Title := t(Item["i18n"])
	if Type(Title) != "String" || Title == "" || Title == Item["i18n"] || !_MR_PlainUnicodeCaption(Title)
		return false
	try {
		if Getters[Policy["value_getter"]] != ValueOwner || Getters[Policy["present_getter"]] != PresentOwner
			|| !_MR_DeclaredParentCallable(ValueOwner) || !_MR_DeclaredParentCallable(PresentOwner)
			return false
		Total := ValueOwner.Call()
		if Getters[Policy["value_getter"]] != ValueOwner || Getters[Policy["present_getter"]] != PresentOwner
			|| !_MR_DeclaredParentCallable(ValueOwner) || !_MR_DeclaredParentCallable(PresentOwner)
			return false
		Present := PresentOwner.Call()
		if Getters[Policy["value_getter"]] != ValueOwner || Getters[Policy["present_getter"]] != PresentOwner
			|| !_MR_DeclaredParentCallable(ValueOwner) || !_MR_DeclaredParentCallable(PresentOwner)
			return false
	} catch
		return false
	if Type(Present) != "Integer" || (Present != 0 && Present != 1)
		|| !IsNumber(Total) || Type(Total) == "String" || Total != Total || Total < 0 || Total > Policy["maximum"] || Mod(Total, 1) != 0
		return false
	Visible := Policy["visibility"]["ahk"]
	if Visible != "always" && (!Present || (Visible == "positive" && Total == 0)) {
		Caption := Title
		return true
	}
	Text := Total == 0 ? "0" : Format("{:.0f}", Total)
	if Policy["style"]["ahk"] == "space" {
		Grouped := "", Length := StrLen(Text)
		loop Length {
			Position := A_Index
			Grouped .= SubStr(Text, Position, 1)
			if Position < Length && Mod(Length - Position, 3) == 0
				Grouped .= " "
		}
		Text := Grouped
	}
	return _MR_CaptionValues(Policy["format"], [Title, Text], &Caption)
}

; Record captions are native Unicode data, with kind and policy owned by the declaration.
_MR_ReadNativeCaption(Item, Getters, &Caption) {
	if _MR_Get(Item, "caption_source") != "native" || !InStr("|check|group|", "|" . _MR_Get(Item, "type") . "|")
		|| Item.Has("i18n") || Item.Has("caption_getters") || Item.Has("caption_layout") || Item.Has("caption_joiner")
		|| Item.Has("label_prefix") || Item.Has("reason_key") || Item.Has("disabled_reason_key")
		|| _MR_Get(Item, "unavailable") != "hide" || !(Getters is Map)
		return false
	Getter := _MR_Get(Item, "caption_getter")
	if Type(Getter) != "String" || Getter == "" || !Getters.Has(Getter) || !HasMethod(Getters[Getter], "Call")
		return false
	try Caption := Getters[Getter].Call()
	catch
		return false
	if Type(Caption) != "String" || Caption == "" || !_MR_PlainUnicodeCaption(Caption)
		return false
	if Item.Has("caption_count_getter") || Item.Has("caption_count_format") {
		CountGetter := _MR_Get(Item, "caption_count_getter")
		CountFormat := _MR_Get(Item, "caption_count_format")
		if _MR_Get(Item, "type") != "group" || Type(CountGetter) != "String" || CountGetter == ""
			|| Type(CountFormat) != "String" || !_MR_PlainUnicodeCaption(CountFormat)
			|| !Getters.Has(CountGetter) || !HasMethod(Getters[CountGetter], "Call")
			return false
		try Count := Getters[CountGetter].Call()
		catch
			return false
		if Type(Count) != "String" || Count == "" || !_MR_PlainUnicodeCaption(Count)
			return false
		return _MR_CaptionValues(CountFormat, [Caption, Count], &Caption)
	}
	return true
}

/**
 * Captures finite personal-file DATA and the original callable cohort.
 * @returns {Map|false} Exact source and owner receipt, without native state reads.
 */
MenuRenderer_PersonalFileCaptionPolicy() {
	Guard := _MR_DeclaredParentCallable, Parent := MenuRenderer_PersonalFileParentRow
	Formatter := _MR_CaptionValues, RootReader := _MR_GetManifestRoot, Loader := _MM_GetManifestRoot
	Current := _MR_ReasonedGroupCurrent, Snapshot := _MR_ReasonedGroupSnapshot, Plain := _MR_PlainUnicodeCaption
	if Object.Prototype.HasOwnProp.Call(Guard, "Call") || !(Guard is Func || Guard is BoundFunc)
		return false
	for Owner in [Guard, Parent, Formatter, RootReader, Loader, Current, Snapshot, Plain]
		if !Guard.Call(Owner)
			return false
	Root := RootReader.Call()
	if !(Root is Map) || ObjGetBase(Root) != Map.Prototype
		return false
	for Name in ObjOwnProps(Root)
		return false
	if !Root.Has("hotstring_personal_file_caption")
		return false
	Policy := Root["hotstring_personal_file_caption"], Source := Snapshot.Call(Policy)
	if !Source || !(Policy is Map) || Policy.Count != 1 || !Policy.Has("format")
		|| Type(Policy["format"]) != "String" || !Plain.Call(Policy["format"])
		|| !Formatter.Call(Policy["format"], ["", ""], &Probe)
		return false
	return Map("root", Root, "policy", Policy, "source", Source, "parent", Parent,
		"formatter", Formatter, "root_reader", RootReader, "loader", Loader, "current", Current, "guard", Guard)
}

/**
 * Projects original literal receipts only through the retained callable owners.
 * @param {Map} Receipt Previously admitted source and original callable cohort.
 * @param {String} Stem Completed original native concatenation receipt.
 * @param {String} Count Completed original formatted-count concatenation receipt.
 * @param {MenuTemplateChild} Child Filled child the renderer still publishes.
 * @returns {Map|false} Declared caption/child DATA or owner/source refusal.
 */
MenuRenderer_PersonalFileParentRow(Receipt, Stem, Count, Child) {
	if !(Receipt is Map) || ObjGetBase(Receipt) != Map.Prototype
		return false
	for Name in ObjOwnProps(Receipt)
		return false
	if Receipt.Count != 9 || Type(Stem) != "String" || Type(Count) != "String"
		return false
	ChildMenu := _MR_TemplateChildMenu(Child)
	if !ChildMenu
		return false
	for Key in ["root", "policy", "source", "parent", "formatter", "root_reader", "loader", "current", "guard"]
		if !Receipt.Has(Key)
			return false
	Guard := Receipt["guard"]
	if Guard != _MR_DeclaredParentCallable || Object.Prototype.HasOwnProp.Call(Guard, "Call")
		|| !(Guard is Func || Guard is BoundFunc)
		return false
	for Pair in [[Receipt["parent"], MenuRenderer_PersonalFileParentRow], [Receipt["formatter"], _MR_CaptionValues],
		[Receipt["root_reader"], _MR_GetManifestRoot], [Receipt["loader"], _MM_GetManifestRoot],
		[Receipt["current"], _MR_ReasonedGroupCurrent]]
		if Pair[1] != Pair[2] || !Guard.Call(Pair[1])
			return false
	Root := Receipt["root_reader"].Call()
	if Root != Receipt["root"] || !(Root is Map) || ObjGetBase(Root) != Map.Prototype
		return false
	for Name in ObjOwnProps(Root)
		return false
	if !Root.Has("hotstring_personal_file_caption") || Root["hotstring_personal_file_caption"] != Receipt["policy"]
		|| !Receipt["current"].Call(Receipt["source"])
		return false
	if !Receipt["formatter"].Call(Receipt["policy"]["format"], [Stem, Count], &Label)
		return false
	if Guard != _MR_DeclaredParentCallable || Object.Prototype.HasOwnProp.Call(Guard, "Call")
		return false
	for Pair in [[Receipt["parent"], MenuRenderer_PersonalFileParentRow], [Receipt["formatter"], _MR_CaptionValues],
		[Receipt["root_reader"], _MR_GetManifestRoot], [Receipt["loader"], _MM_GetManifestRoot],
		[Receipt["current"], _MR_ReasonedGroupCurrent]]
		if Pair[1] != Pair[2] || !Guard.Call(Pair[1])
			return false
	if Receipt["root_reader"].Call() != Root || ObjGetBase(Root) != Map.Prototype
		return false
	for Name in ObjOwnProps(Root)
		return false
	if !Root.Has("hotstring_personal_file_caption") || Root["hotstring_personal_file_caption"] != Receipt["policy"]
		|| !Receipt["current"].Call(Receipt["source"])
		return false
	return Map("label", Label, "submenu", ChildMenu)
}

/**
 * Captures finite personal-folder DATA and the original callable cohort.
 * @returns {Map|false} Exact source and owner receipt, without native state reads.
 */
MenuRenderer_PersonalFolderCaptionPolicy() {
	Guard := _MR_DeclaredParentCallable, Parent := MenuRenderer_PersonalFolderParentRow
	Formatter := _MR_CaptionValues, RootReader := _MR_GetManifestRoot, Loader := _MM_GetManifestRoot
	Current := _MR_ReasonedGroupCurrent, Snapshot := _MR_ReasonedGroupSnapshot, Plain := _MR_PlainUnicodeCaption
	if Object.Prototype.HasOwnProp.Call(Guard, "Call") || !(Guard is Func || Guard is BoundFunc)
		return false
	for Owner in [Guard, Parent, Formatter, RootReader, Loader, Current, Snapshot, Plain]
		if !Guard.Call(Owner)
			return false
	Root := RootReader.Call()
	if !(Root is Map) || ObjGetBase(Root) != Map.Prototype
		return false
	for Name in ObjOwnProps(Root)
		return false
	if !Root.Has("hotstring_personal_folder_caption")
		return false
	Policy := Root["hotstring_personal_folder_caption"], Source := Snapshot.Call(Policy)
	if !Source || !(Policy is Map) || Policy.Count != 2 || !Policy.Has("positive_format") || !Policy.Has("nonpositive_format")
		|| Type(Policy["positive_format"]) != "String" || !Plain.Call(Policy["positive_format"])
		|| Type(Policy["nonpositive_format"]) != "String" || !Plain.Call(Policy["nonpositive_format"])
		|| !Formatter.Call(Policy["positive_format"], ["", ""], &PositiveProbe)
		|| !Formatter.Call(Policy["nonpositive_format"], [""], &NonpositiveProbe)
		return false
	return Map("root", Root, "policy", Policy, "source", Source, "parent", Parent,
		"formatter", Formatter, "root_reader", RootReader, "loader", Loader, "current", Current, "guard", Guard)
}

/**
 * Projects original literal receipts only through the retained callable owners.
 * @param {Map} Receipt Previously admitted source and original callable cohort.
 * @param {Integer} Positive Original native total comparison, without a new numeric domain.
 * @param {String} FolderName Completed original outer native concatenation receipt.
 * @param {String} Count Completed positive native count coercion, empty on the skipped branch.
 * @param {MenuTemplateChild} Child Filled child the renderer still publishes.
 * @returns {Map|false} Declared caption/child DATA or owner/source refusal.
 */
MenuRenderer_PersonalFolderParentRow(Receipt, Positive, FolderName, Count, Child) {
	if !(Receipt is Map) || ObjGetBase(Receipt) != Map.Prototype
		return false
	for Name in ObjOwnProps(Receipt)
		return false
	if Receipt.Count != 9 || Type(Positive) != "Integer" || (Positive != 0 && Positive != 1)
		|| Type(FolderName) != "String" || Type(Count) != "String"
		return false
	ChildMenu := _MR_TemplateChildMenu(Child)
	if !ChildMenu
		return false
	for Key in ["root", "policy", "source", "parent", "formatter", "root_reader", "loader", "current", "guard"]
		if !Receipt.Has(Key)
			return false
	Guard := Receipt["guard"]
	if Guard != _MR_DeclaredParentCallable || Object.Prototype.HasOwnProp.Call(Guard, "Call")
		|| !(Guard is Func || Guard is BoundFunc)
		return false
	for Pair in [[Receipt["parent"], MenuRenderer_PersonalFolderParentRow], [Receipt["formatter"], _MR_CaptionValues],
		[Receipt["root_reader"], _MR_GetManifestRoot], [Receipt["loader"], _MM_GetManifestRoot],
		[Receipt["current"], _MR_ReasonedGroupCurrent]]
		if Pair[1] != Pair[2] || !Guard.Call(Pair[1])
			return false
	Root := Receipt["root_reader"].Call()
	if Root != Receipt["root"] || !(Root is Map) || ObjGetBase(Root) != Map.Prototype
		return false
	for Name in ObjOwnProps(Root)
		return false
	if !Root.Has("hotstring_personal_folder_caption") || Root["hotstring_personal_folder_caption"] != Receipt["policy"]
		|| !Receipt["current"].Call(Receipt["source"])
		return false
	CountFormat := Receipt["policy"][Positive ? "positive_format" : "nonpositive_format"]
	Values := Positive ? [FolderName, Count] : [FolderName]
	if !Receipt["formatter"].Call(CountFormat, Values, &Label)
		return false
	if Guard != _MR_DeclaredParentCallable || Object.Prototype.HasOwnProp.Call(Guard, "Call")
		return false
	for Pair in [[Receipt["parent"], MenuRenderer_PersonalFolderParentRow], [Receipt["formatter"], _MR_CaptionValues],
		[Receipt["root_reader"], _MR_GetManifestRoot], [Receipt["loader"], _MM_GetManifestRoot],
		[Receipt["current"], _MR_ReasonedGroupCurrent]]
		if Pair[1] != Pair[2] || !Guard.Call(Pair[1])
			return false
	if Receipt["root_reader"].Call() != Root || ObjGetBase(Root) != Map.Prototype
		return false
	for Name in ObjOwnProps(Root)
		return false
	if !Root.Has("hotstring_personal_folder_caption") || Root["hotstring_personal_folder_caption"] != Receipt["policy"]
		|| !Receipt["current"].Call(Receipt["source"])
		return false
	return Map("label", Label, "submenu", ChildMenu)
}

; Ordered getter vectors retain original translated formats and reject malformed native data.
_MR_CaptionVectorMetadata(Item, Getters, ValidateGetters := true) {
	if !Item.Has("caption_getters")
		return true
	Names := Item["caption_getters"]
	if Item.Has("caption_getter") || Item.Has("caption_source") || Item.Has("caption_layout")
		|| Item.Has("caption_joiner") || !(Names is Array) || Names.Length == 0
		|| !InStr("|command|check|group|label|", "|" . _MR_Get(Item, "type") . "|")
		|| Type(_MR_Get(Item, "i18n")) != "String" || _MR_Get(Item, "i18n") == ""
		|| Type(_MR_Get(Item, "id")) != "String" || _MR_Get(Item, "id") == "" || (ValidateGetters && !(Getters is Map))
		return false
	loop Names.Length {
		if !Names.Has(A_Index)
			return false
		Name := Names[A_Index]
		if Type(Name) != "String" || Name == "" || (ValidateGetters && (!Getters.Has(Name) || !HasMethod(Getters[Name], "Call")))
			return false
	}
	return true
}

_MR_ReadCaptionValues(Item, Getters, &Caption) {
	if !_MR_CaptionVectorMetadata(Item, Getters)
		return false
	Values := []
	for Getter in Item["caption_getters"] {
		try Value := Getters[Getter].Call()
		catch
			return false
		if Type(Value) != "String"
			return false
		Values.Push(Value)
	}
	return _MR_CaptionValues(t(_MR_Get(Item, "i18n")), Values, &Caption)
}

_MR_CaptionValues(Format, Values, &Caption) {
	if Type(Format) != "String" || !(Values is Array) || Values.Length == 0
		return false
	for Value in Values
		if Type(Value) != "String"
			return false
	Caption := "", Position := 1, Argument := 1
	while Position <= StrLen(Format) {
		Character := SubStr(Format, Position, 1), Following := SubStr(Format, Position + 1, 1)
		if Character == "%" && Following == "%" {
			Caption .= "%"
			Position += 2
		} else if Character == "%" && Following == "s" {
			if Argument > Values.Length || !Values.Has(Argument)
				return false
			Caption .= Values[Argument]
			Argument += 1
			Position += 2
		} else if Character == "%"
			return false
		else {
			Caption .= Character
			Position += 1
		}
	}
	return Argument == Values.Length + 1
}

; Formats supported slots without interpreting percent bytes inside the native value.
_MR_CaptionFormat(Title, Value, &HasSlot) {
	HasSlot := false
	Caption := "", Position := 1
	while Position <= StrLen(Title) {
		Character := SubStr(Title, Position, 1), Following := SubStr(Title, Position + 1, 1)
		if Character == "%" && Following == "%" {
			Caption .= "%", Position += 2
		} else if Character == "%" && Following == "s" {
			Caption .= Value, HasSlot := true, Position += 2
		} else {
			Caption .= Character, Position += 1
		}
	}
	return Caption
}

; Shares strict native provider admission between template lists and lazy groups.
_MR_TemplateNativeChildren(Id, Provider) {
	if Type(Id) != "String" || Id == "" || !HasMethod(Provider, "Call")
		return false
	try Supplied := Provider.Call()
	catch
		return false
	if !(Supplied is Array)
		return false
	loop Supplied.Length {
		if !Supplied.Has(A_Index)
			return false
		Child := Supplied[A_Index]
		if !(Child is Map) || Child.Has("title") || Child.Has("fn") || Child.Has("menu")
			|| (Child.Has("separator") && (Type(Child["separator"]) != "Integer"
				|| (Child["separator"] != 0 && Child["separator"] != 1)))
			|| (!(Child.Has("separator") && Child["separator"] == 1)
				&& !(Child.Has("label") && Type(Child["label"]) == "String" && Child["label"] != ""))
			return false
	}
	Canonical := []
	for Child in Supplied
		Canonical.Push(Child)
	return Canonical
}

MenuRenderer_CheckRow(ManifestKey, CheckId, Commands, StateGetters := unset) {
	return _MR_DeclaredProviderRow(ManifestKey, CheckId, Commands,
		IsSet(StateGetters) ? StateGetters : Map(), "check")
}

/**
 * Appends one declared command to a menu assembled by its native owner.
 * @param {Menu} TargetMenu Native menu receiving the command.
 * @param {String} ManifestKey Canonical menu declaration.
 * @param {String} CommandId Declared command identifier.
 * @param {Map} Commands Owner callbacks indexed by command identifier.
 * @returns {Integer} Number of rows drawn.
 */
MenuRenderer_AppendCommand(TargetMenu, ManifestKey, CommandId, Commands, StateGetters := unset) {
	Item := _MR_FindItemById(ManifestKey, CommandId)
	if !(Item is Map) || _MR_Get(Item, "type") != "command" || !_MR_IsForAhk(Item)
		return 0
	if Object.Prototype.HasOwnProp.Call(_MR_RenderCommand, "Call")
		return 0
	return _MR_RenderCommand(TargetMenu, Item, ManifestKey, Commands, IsSet(StateGetters) ? StateGetters : Map())
}

; Renders a category's master switch as a checkbox row, in manifest order.
;
; The row is labelled by the toggle's one ``i18n`` key, ticked from its
; ``checked_when`` getters and greyed by its ``disabled_when`` ones, exactly like
; a ``check`` row, and it runs the command the caller registered under its id.
; It used to be a row whose label alternated between « ✅ … (cliquer pour
; désactiver) » and « ❌ … (cliquer pour activer) », inserted at position 1 with
; its own separator, and three builders inserted theirs by hand instead. A toggle
; with no registered command is reported and not drawn: falling back to a
; generic category flip would hide a builder that forgot the switch.
; @returns {Integer} 1 when the row was drawn, 0 otherwise.
_MR_RenderToggle(ResultMenu, Item, ManifestKey, Commands, StateGetters) {
	Row := _MR_ToggleRowData(Item, ManifestKey, Commands, StateGetters)
	if !(Row is Map)
		return 0
	Id := _MR_Get(Item, "id"), CmdId := _MR_Get(Item, "command")
	if CmdId == ""
		CmdId := Id
	if Row.Has("action") && ManifestKey == "llm_menu" && Id == MenuCommand.LLM_TOGGLE && CmdId == MenuCommand.LLM_TOGGLE
		Row["action"] := MenuStartupRepeatableToggleCommand(Id, Row["action"])
	return _MR_RenderRows(ResultMenu, [Row], Id, 1)
}

; Projects the category switch through its declared state and static reason.
; @returns {Map|Integer} Row data, or false when the declaration is refused.
_MR_ToggleRowData(Item, ManifestKey, Commands, StateGetters) {
	Id := _MR_Get(Item, "id")
	I18nKey := _MR_Get(Item, "i18n")
	CmdId := _MR_Get(Item, "command")
	if (CmdId == "") {
		CmdId := Id
	}
	if (Id == "" or I18nKey == "") {
		try LoggerWarn("MenuRenderer", "toggle item in '{1}' missing id or i18n — skipped.", ManifestKey)
		return false
	}
	if !(Commands is Map and Commands.Has(CmdId)) {
		try LoggerError("MenuRenderer", "No command '{1}' for the '{2}' category switch — its submenu has no way to turn it on or off.", CmdId, ManifestKey)
		return false
	}
	ReasonKey := _MR_Get(Item, "disabled_reason_key")
	if Item.Has("disabled_reason_key") && (Type(ReasonKey) != "String" || ReasonKey == "") {
		try LoggerError("MenuRenderer", "Invalid disabled reason for toggle '{1}' — skipped.", Id)
		return false
	}
	Row := Map(
		"label",   t(I18nKey),
		"action",  Commands[CmdId],
		"replay_id", _MR_ReplayIdentity(ManifestKey, Id),
		"checked", MenuRenderer_ResolveCheckedWhen(ManifestKey, Id, StateGetters),
		"checked_fn", MenuRenderer_ResolveCheckedWhen.Bind(ManifestKey, Id, StateGetters))
	if MenuRenderer_ResolveDisabledWhen(ManifestKey, Id, StateGetters) {
		Row["disabled"] := true
		if ReasonKey != "" && !_MR_DisabledReason(Item, ManifestKey, StateGetters, &ReasonKey)
			return false
		if ReasonKey != "" {
			MenuItemRef_NoteGreyed(Row["replay_id"], ReasonKey)
			Row["disabled_reason_key"] := ReasonKey
			Row.Delete("action")
			Row.Delete("checked_fn")
		}
	}
	return Row
}

; Renders a ``choice`` row: one setting with a fixed set of values, drawn as ONE
; row whose submenu lists the values with the current one ticked.
;
; The values and their label keys come from the row's ``choices``, which
; build-menu-manifest.js projects from the enum feature at ``path`` — a value
; added to the feature appears without a driver change. The driver supplies the
; current value through ``StateGetters[path]`` and what choosing a value does
; through ``Commands[id]``, called with that value. The shared Lua renderer
; draws the identical row. Optional show_current_choice fills {1} in the parent
; caption from its selected leaf, with no competing native label policy.
; @returns {Integer} 1 when the row was drawn, 0 otherwise.
_MR_ChoiceRowData(Item, ManifestKey, Commands, StateGetters) {
	Id := _MR_Get(Item, "id")
	I18nKey := _MR_Get(Item, "i18n")
	Path := _MR_Get(Item, "path")
	Choices := _MR_Get(Item, "choices", 0)
	CmdId := _MR_Get(Item, "command")
	if (CmdId == "") {
		CmdId := Id
	}
	if (Id == "" or I18nKey == "" or Path == "" or !(Choices is Array) or Choices.Length == 0) {
		try LoggerError("MenuRenderer", "choice item in '{1}' needs id, i18n, path and choices — skipped.", ManifestKey)
		return false
	}
	if !(Commands is Map and Commands.Has(CmdId)) {
		try LoggerError("MenuRenderer", "No command '{1}' for the '{2}.{3}' choice — skipped.", CmdId, ManifestKey, Id)
		return false
	}
	; Fails open like checked_when: no value is ticked rather than a guessed one,
	; and the drift is loud.
	Current := ""
	HasCurrent := false
	if (StateGetters is Map and StateGetters.Has(Path)) {
		Current := (StateGetters[Path])()
		HasCurrent := true
	} else {
		try LoggerError("MenuRenderer", "No getter for the '{1}' value of choice '{2}.{3}' — nothing is ticked.", Path, ManifestKey, Id)
	}
	Command := Commands[CmdId]
	Rows := []
	CurrentLabel := ""
	for Choice in Choices {
		Value := _MR_Get(Choice, "value")
		ChoiceLabel := _MR_Get(Choice, "label")
		if ChoiceLabel == ""
			ChoiceLabel := t(_MR_Get(Choice, "i18n"))
		ChoiceLabel := _MR_Get(Choice, "label_prefix") . ChoiceLabel
		if HasCurrent and Current == Value {
			CurrentI18n := _MR_Get(Choice, "current_i18n")
			CurrentLabel := CurrentI18n == "" ? ChoiceLabel : t(CurrentI18n)
		}
		Rows.Push(Map(
			"label",   ChoiceLabel,
			"checked", HasCurrent and Current == Value,
			"action",  ((V) => (*) => Command(V))(Value),
			"replay_id", _MR_ReplayIdentity(ManifestKey, Id, "choice", Value)))
	}
	; An open catalogue closes its presets with a free-entry row whose command
	; prompts natively; it carries the tick when the stored value is no preset.
	; The shared Lua renderer appends the identical row.
	CustomId := _MR_Get(Item, "custom_command")
	if (CustomId != "") {
		CustomI18n := _MR_Get(Item, "custom_i18n")
		if !(Commands.Has(CustomId) and CustomI18n != "") {
			try LoggerError("MenuRenderer", "No command '{1}' for the '{2}.{3}' free entry — choice skipped.", CustomId, ManifestKey, Id)
			return false
		}
		CustomCurrent := HasCurrent and CurrentLabel == ""
		Rows.Push(Map("separator", true))
		Rows.Push(Map(
			"label",   t(CustomI18n),
			"checked", CustomCurrent,
			"action",  ((Fn) => (*) => Fn())(Commands[CustomId]),
			"replay_id", _MR_ReplayIdentity(ManifestKey, Id, "custom", CustomId)))
		if (CustomCurrent and IsNumber(Current)) {
			CurrentLabel := _MR_FormatFreeNumber(Current)
			UnitI18n := _MR_Get(Item, "custom_unit_i18n")
			if (UnitI18n != "")
				CurrentLabel .= " " . t(UnitI18n)
		}
	}
	Label := t(I18nKey)
	if _MR_Get(Item, "show_current_choice", false) {
		if CurrentLabel == ""
			CurrentLabel := String(Current)
		Label := _MR_Get(Item, "current_choice_label_value", false)
			? LabelValue(Label, CurrentLabel)
			: StrReplace(Label, _MR_Get(Item, "current_choice_placeholder", "{1}"), CurrentLabel)
	}
	Disabled := MenuRenderer_ResolveDisabledWhen(ManifestKey, Id, StateGetters)
	; A greyed choice that declares why (``disabled_reason_key``) opens nothing
	; and names its reason: no driver repeats that policy. Without a reason it
	; stays navigable, as before.
	ReasonKey := _MR_Get(Item, "disabled_reason_key")
	if (Disabled && ReasonKey != "")
		MenuItemRef_NoteGreyed(_MR_ReplayIdentity(ManifestKey, Id), ReasonKey)
	if (Disabled && ReasonKey != "")
		return Map("label", Label, "disabled", true, "disabled_reason_key", ReasonKey,
			"replay_group", _MR_ReplayIdentity(ManifestKey, Id, "container"))
	Row := Map("label", Label, "items", Rows, "replay_group", _MR_ReplayIdentity(ManifestKey, Id, "container"))
	if Disabled
		Row["disabled"] := true
	return Row
}

; Spells a free numeric value the way Lua's "%g" does for menu captions: an
; integral value without a fraction, any other with its shortest decimals.
; @param Value {Number} The stored value.
; @returns {String} The caption text.
_MR_FormatFreeNumber(Value) {
	if (Value = Round(Value))
		return String(Round(Value))
	return RTrim(RTrim(Format("{:.6f}", Value), "0"), ".")
}

; Returns provider DATA for one published choice, using the ordinary renderer's
; label, checked-state and mutation policy. Drivers supply only native owners.
; @returns {Map|Integer} The row data, or false when the declaration is absent.
MenuRenderer_ChoiceRow(ManifestKey, RowId, Commands, StateGetters) {
	for Item in _MR_GetMenuDef(ManifestKey) {
		if (_MR_Get(Item, "type") == "choice" and _MR_Get(Item, "id") == RowId and _MR_IsForPlatform(Item, "ahk"))
			return _MR_ChoiceRowData(Item, ManifestKey, Commands, StateGetters)
	}
	try LoggerError("MenuRenderer", "Missing declared choice '{1}.{2}' — provider row refused.", ManifestKey, RowId)
	return false
}

; Draws the same declared choice DATA used by native list providers.
; @returns {Integer} The number of drawn rows.
_MR_RenderChoice(ResultMenu, Item, ManifestKey, Commands, StateGetters) {
	Row := _MR_ChoiceRowData(Item, ManifestKey, Commands, StateGetters)
	return Row is Map ? _MR_RenderRows(ResultMenu, [Row], _MR_Get(Item, "id"), 1) : 0
}

; The command every master-gated category registers for its switch: flip
; ``CategoryEnabled[Category]`` and leave the category's own rows as they are.
; The state is read at click time, not captured when the menu was built.
; @param Category {String} Master-gate category name (e.g. "Shortcuts").
; @returns {Func} The menu callback.
MenuRenderer_CategoryGateCommand(Category) {
	return (*) => ToggleCategoryAllFeatures(Category, !IsCategoryGated(Category))
}

; Renders ONE declared toggle into a menu a driver builds itself.
;
; The IA submenu is assembled natively row by row and does not go through
; MenuRenderer_Build, but its switch is still the manifest's row: the same
; label, tick and command lookup as every other category, from the same code.
; @param TargetMenu {Menu} The menu being built.
; @param ManifestKey {String} Manifest array holding the toggle (e.g. "llm_menu").
; @param ToggleId {String} The toggle row's id.
; @param Commands {Map} Command id → callback.
; @param StateGetters {Map} checked_when / disabled_when key → getter.
; @returns {Integer} 1 when the row was drawn, 0 otherwise.
MenuRenderer_AppendToggle(TargetMenu, ManifestKey, ToggleId, Commands, StateGetters) {
	Item := _MR_FindItemById(ManifestKey, ToggleId)
	if (Item == false or _MR_Get(Item, "type") != "toggle") {
		try LoggerError("MenuRenderer", "No toggle '{1}' in '{2}' — the category switch is not drawn.", ToggleId, ManifestKey)
		return 0
	}
	return _MR_RenderToggle(TargetMenu, Item, ManifestKey, Commands, StateGetters)
}

; Render a manifest-path feature toggle.
_MR_RenderFeature(ResultMenu, Item, CategoryName) {
	Path := _MR_Get(Item, "path")
	if (Path == "") {
		; Some feature entries carry only ``id`` — try constructing a plausible path.
		try LoggerWarn("MenuRenderer", "feature item has no path — skipped.")
		return
	}
	; A row carrying a ``group_label`` names a feature SECTION: it becomes one
	; submenu, titled by that label, holding every feature of the section — the
	; key-combination families of key_combinations_group (AltGrLAlt, …).
	GroupLabel := _MR_Get(Item, "group_label")
	if (GroupLabel != "") {
		GroupSub := Menu()
		for FeatureEntry in ManifestFeaturesForSection(Path) {
			MenuAddItemFromManifest(GroupSub, FeatureEntry, CategoryName . "." . GroupLabel)
		}
		ResultMenu.Add(GroupLabel, GroupSub)
		return
	}
	Entry := ManifestFindEntryByPath(Path)
	if (Entry == false) {
		try LoggerWarn("MenuRenderer", "feature path '{1}' not in manifest — skipped.", Path)
		return
	}
	MenuAddItemFromManifest(ResultMenu, Entry, CategoryName)
}

; Deletes every separator of ``TargetMenu`` that does not sit between two real
; items: a leading one, a trailing one, or the second of two in a row.
;
; The deferred "---" in MenuRenderer_Build only sees the manifest's own
; separators. Rows the driver supplies bring their own — list providers return
; separator rows — and one landing beside a manifest "---" drew two lines in a
; row under « Disposition », back when the category switch was inserted by hand
; with a separator of its own. The shared Lua renderer applies the same rule.
_MR_NormalizeSeparators(TargetMenu) {
	Count := TrayMenuItemCount(TargetMenu)
	Position := 0            ; zero-based, as TrayMenuIsSeparatorAt takes it
	PreviousWasSep := true   ; a leading separator counts as doubled
	while (Position < Count) {
		IsSep := TrayMenuIsSeparatorAt(TargetMenu, Position)
		if (IsSep and PreviousWasSep) {
			TargetMenu.Delete((Position + 1) . "&")
			Count--
			continue
		}
		PreviousWasSep := IsSep
		Position++
	}
	if (Count > 0 and PreviousWasSep) {
		TargetMenu.Delete(Count . "&")
	}
}

; The short form of a translated reason: the text before its first colon,
; ASCII or full-width, which every platform reason opens with, or the whole
; text when it has none.
; Names the reason a greyed row shows: the first ``disabled_reasons`` entry
; whose state getter answers true (a configuration saved by a newer version),
; otherwise its ``disabled_reason_key``. A malformed entry or a missing getter
; refuses the row, as the manifest generator refuses the declaration.
; @returns {Integer} 1 with ReasonKey set, 0 when the row is refused.
_MR_DisabledReason(Item, ManifestKey, StateGetters, &ReasonKey) {
	ReasonKey := _MR_Get(Item, "disabled_reason_key")
	if !Item.Has("disabled_reasons")
		return 1
	Cases := Item["disabled_reasons"]
	if !(Cases is Array) || Cases.Length == 0 || Type(ReasonKey) != "String" || ReasonKey == "" {
		try LoggerError("MenuRenderer", "Invalid disabled reasons on '{1}.{2}' — row refused.", ManifestKey, _MR_Get(Item, "id"))
		return 0
	}
	for ReasonCase in Cases {
		When := (ReasonCase is Map) ? _MR_Get(ReasonCase, "when") : ""
		CaseKey := (ReasonCase is Map) ? _MR_Get(ReasonCase, "reason_key") : ""
		if Type(When) != "String" || When == "" || Type(CaseKey) != "String" || CaseKey == ""
			|| !(StateGetters is Map) || !StateGetters.Has(When) {
			try LoggerError("MenuRenderer", "No getter or reason for disabled reason '{1}' on '{2}.{3}' — row refused.",
				When, ManifestKey, _MR_Get(Item, "id"))
			return 0
		}
		Answer := (StateGetters[When])()
		if (Answer is Integer) && Answer == 1 {
			ReasonKey := CaseKey
			return 1
		}
	}
	return 1
}

_MR_ReasonHead(Text) {
	Cut := 0
	for _, Mark in [":", "："] {
		At := InStr(Text, Mark, true)
		if At && (Cut == 0 || At < Cut)
			Cut := At
	}
	return Trim(Cut ? SubStr(Text, 1, Cut - 1) : Text)
}

; Render the disabled stand-in of a row this platform has not yet ported: its
; label and the short form of its translated reason. Returns 1 once drawn.
_MR_RenderGreyedStandIn(ResultMenu, Item, ManifestKey, ResolvedLabel := unset) {
	I18nKey := _MR_Get(Item, "i18n")
	ReasonKey := _MR_Get(Item, "reason_key")
	if (I18nKey == "" or ReasonKey == "") {
		try LoggerError("MenuRenderer", "Grayed row '{1}' in '{2}' lacks its label or reason — not drawn.",
			_MR_Get(Item, "id"), ManifestKey)
		return 0
	}
	if IsSet(ResolvedLabel)
		Label := ResolvedLabel . " — " . _MR_ReasonHead(t(ReasonKey))
	else
		Label := t(I18nKey) . " — " . _MR_ReasonHead(t(ReasonKey))
	ResultMenu.Add(Label, (*) => "")
	ResultMenu.Disable(Label)
	return 1
}

; Render a disabled section header label (visual grouping, not clickable).
_MR_RenderSectionHeader(ResultMenu, Item) {
	I18nKey := _MR_Get(Item, "i18n")
	if (I18nKey == "") {
		return
	}
	Label := MenuSectionTitle(t(I18nKey))
	ResultMenu.Add(Label, (*) => "")
	ResultMenu.Disable(Label)
}

/**
 * Appends one current declared group while retaining its genuine native Menu.
 * @param {Menu} TargetMenu Detached native destination.
 * @param {String} ManifestKey Current declaration owner.
 * @param {String} GroupId Declared group identity.
 * @param {Map} GroupBuilders Genuine native child builders.
 * @param {Integer} Disabled Explicit resolved greying fact, zero or one.
 * @returns {Boolean} Whether the complete parent was attached.
 */
MenuRenderer_AppendGroup(TargetMenu, ManifestKey, GroupId, GroupBuilders, Disabled := false) {
	if !(TargetMenu is Menu) || !(GroupBuilders is Map)
		|| Type(Disabled) != "Integer" || (Disabled != 0 && Disabled != 1)
		return false
	Selected := false, Matches := 0
	for Item in _MR_GetMenuDef(ManifestKey) {
		if Item is Map && _MR_IsForAhk(Item) && _MR_Get(Item, "id") == GroupId {
			Selected := Item
			Matches += 1
		}
	}
	if Matches != 1 || _MR_Get(Selected, "type") != "group"
		|| Type(_MR_Get(Selected, "i18n")) != "String" || _MR_Get(Selected, "i18n") == ""
		|| !GroupBuilders.Has(GroupId) || !HasMethod(GroupBuilders[GroupId], "Call")
		return false
	return _MR_RenderGroup(TargetMenu, Selected, "LLM", GroupBuilders, ManifestKey, "", Disabled)
}

; Render a named group submenu. A group declaring ``checked_when`` ticks its
; title from those getters, as a category's parent row shows its switch: the
; key-combinations group is checked while its own first-row switch is on.

; Plain source/container receipts retain nested identities and callback owners.
_MR_ReasonedGroupSnapshot(Value, Seen := unset) {
	if !(Value is Map) && !(Value is Array)
		return Map("value", Value)
	if ObjGetBase(Value) != (Value is Map ? Map.Prototype : Array.Prototype)
		return false
	for Name in ObjOwnProps(Value)
		return false
	Seen := IsSet(Seen) ? Seen : Map()
	Identity := ObjPtr(Value)
	if Seen.Has(Identity)
		return Seen[Identity]
	Receipt := Map("value", Value, "fields", Map(), "size", Value is Map ? Value.Count : Value.Length)
	Seen[Identity] := Receipt
	if Value is Array {
		loop Value.Length
			if !Value.Has(A_Index)
				return false
	}
	for Key, Field in Value {
		Captured := _MR_ReasonedGroupSnapshot(Field, Seen)
		if !Captured
			return false
		Receipt["fields"][Key] := Captured
	}
	return Receipt
}

; No native getter runs after this pure final receipt comparison.
_MR_ReasonedGroupCurrent(Receipt, Seen := unset) {
	if !(Receipt is Map)
		return false
	if !Receipt.Has("fields")
		return true
	Value := Receipt["value"]
	if ObjGetBase(Value) != (Value is Map ? Map.Prototype : Array.Prototype)
		return false
	for Name in ObjOwnProps(Value)
		return false
	if (Value is Map ? Value.Count : Value.Length) != Receipt["size"]
		return false
	Seen := IsSet(Seen) ? Seen : Map()
	Identity := ObjPtr(Receipt)
	if Seen.Has(Identity)
		return true
	Seen[Identity] := true
	for Key, Captured in Receipt["fields"] {
		if !Value.Has(Key) || Type(Value[Key]) != Type(Captured["value"])
			|| !(Value[Key] == Captured["value"]) || !_MR_ReasonedGroupCurrent(Captured, Seen)
			return false
	}
	return true
}

; A child template can serve several files. Only its declared parent owns the
; route identity; bounded counts are cosmetic, while contextual captions keep
; their literal owner in the route.
_MR_DeclaredReplayGroupIdentity(Item, ManifestKey) {
	if _MR_Get(Item, "type") != "group" || Type(_MR_Get(Item, "i18n")) != "String" || _MR_Get(Item, "i18n") == ""
		return ""
	for Field in ["caption_source", "caption_getters", "caption_getter", "caption_format",
		"caption_layout", "caption_joiner", "label_prefix"] {
		if Item.Has(Field)
			return ""
	}
	if Item.Has("caption_count_policy") && !_MR_TranslatedCountPolicy(Item)
		return ""
	return _MR_ReplayIdentity(ManifestKey, _MR_Get(Item, "id"), "container")
}

_MR_RenderGroup(ResultMenu, Item, CategoryName, GroupBuilders, ManifestKey := "", StateGetters := "", Disabled := unset) {
	if Item.Has("disabled_reason_key") {
		Root := _MR_GetManifestRoot(), SourceRows := _MR_GetMenuDef(ManifestKey)
		Source := _MR_ReasonedGroupSnapshot(SourceRows)
		States := _MR_ReasonedGroupSnapshot(StateGetters)
		Builders := _MR_ReasonedGroupSnapshot(GroupBuilders)
		if !Source || !States || !Builders
			return false
		Id := _MR_Get(Item, "id")
		Sub := GroupBuilders is Map && GroupBuilders.Has(Id)
			? GroupBuilders[Id]() : _MR_BuildBuiltinGroup(Id, CategoryName)
		if !(Sub is Menu)
			return false
		Row := MenuRenderer_GroupRow(ManifestKey, Id, Sub, StateGetters)
		if !(Row is Map) || Row["submenu"] != Sub
			return false
		if IsSet(Disabled) && Disabled
			Row["disabled"] := true
		CurrentRoot := _MR_GetManifestRoot()
		if CurrentRoot != Root || !Root.Has(ManifestKey) || Root[ManifestKey] != SourceRows
			|| !_MR_ReasonedGroupCurrent(Source) || !_MR_ReasonedGroupCurrent(States)
			|| !_MR_ReasonedGroupCurrent(Builders)
			return false
		return _MR_RenderRows(ResultMenu, [Row], ManifestKey, 1) == 1
	}

	Id    := _MR_Get(Item, "id")
	I18nKey := _MR_Get(Item, "i18n")
	if (Id == "" or (I18nKey == "" && _MR_Get(Item, "caption_source") != "native")) {
		try LoggerWarn("MenuRenderer", "group item missing id or i18n — skipped.")
		return
	}
	Label := _MR_Get(Item, "caption_source") == "native" ? "" : t(I18nKey)
	if Item.Has("caption_count_policy") && !_MR_ReadTranslatedCountCaption(Item, StateGetters, &Label)
		return false
	if Item.Has("caption_format") && !_MR_ReadNumberedCaption(Item, StateGetters, &Label)
		return false
	if Item.Has("caption_source") && !_MR_ReadNativeCaption(Item, StateGetters, &Label)
		return false
	if Item.Has("caption_getters") && !_MR_ReadCaptionValues(Item, StateGetters, &Label)
		return false
	if Item.Has("caption_layout") || Item.Has("caption_joiner") {
		if !_MR_ExplicitCaption(Item, StateGetters, &Label, Label)
			return false
	}

	; The caller-supplied builder first, else the built-in accented_letters_group.
	if (GroupBuilders is Map and GroupBuilders.Has(Id)) {
		Sub := (GroupBuilders[Id])()
	} else {
		Sub := _MR_BuildBuiltinGroup(Id, CategoryName)
	}
	if !(Sub is Menu) {
		return false
	}
	; New typed captions are literal data; preserve the native ampersand transport.
	; Existing unspecified/scalar group captions retain their prior byte behavior.
	if Item.Has("caption_source") || Item.Has("caption_getters") || Item.Has("caption_format") || Item.Has("caption_count_policy")
		Label := StrReplace(Label, "&", "&&")
	ReplayGroup := _MR_DeclaredReplayGroupIdentity(Item, ManifestKey)
	if ReplayGroup != ""
		MenuReloadReplay_SetMenuIdentity(Sub, ReplayGroup)
	ResultMenu.Add(Label, Sub)
	if IsSet(Disabled) && Disabled
		ResultMenu.Disable(Label)
	if (_MR_Get(Item, "checked_when", 0) is Array) {
		if MenuRenderer_ResolveCheckedWhen(ManifestKey, Id, StateGetters) {
			try ResultMenu.Check(Label)
		}
	}
	return true
}

; Render a letter-picker submenu entry. The manifest ``id`` is the v2 alpha id
; (e.g. "e_grave"); accented-letter pickers live under the shortcuts section and
; are gated by the Shortcuts master.
_MR_RenderLetterPicker(ResultMenu, Item, _CategoryName) {
	Id := _MR_Get(Item, "id")
	if (Id == "") {
		try LoggerWarn("MenuRenderer", "letter_picker item missing id — skipped.")
		return
	}
	MenuAddLetterPicker(ResultMenu, "shortcuts." . Id, "Shortcuts")
}

; Build a built-in named group that is always rendered the same way.
_MR_BuildBuiltinGroup(GroupId, CategoryName) {
	; The rows come from the manifest section named after the group — the
	; ``<id>_group`` convention the renderer already uses for hotstrings_params.
	; The list used to be hardcoded here as well as declared in the manifest,
	; so editing the manifest moved nothing and the code copy was the real source.
	; The key-combination families left this builder with their group: the
	; Shortcuts menu renders key_combinations_group, first-row switch included.
	Section := _MR_GetMenuDef(GroupId . "_group")

	if (GroupId == "accented_letters") {
		Sub := Menu()
		for Entry in Section {
			if !_MR_IsForAhk(Entry)
				continue
			LetterId := _MR_Get(Entry, "id")
			if (LetterId == "")
				continue
			MenuAddLetterPicker(Sub, "shortcuts." . LetterId, "Shortcuts")
		}
		return Sub
	}

	try LoggerWarn("MenuRenderer", "Unknown built-in group '{1}'.", GroupId)
	return false
}





; =======================================================
; =======================================================
; ======= 5/ Declarative Disabled Resolver (MG-1) =======
; =======================================================
; =======================================================

; Finds the unique item with the given ``id`` visible to the native Windows menu.
; Hidden siblings cannot decide a native caption, readiness gate or provider status.
; Returns the original item Map, or ``false`` for a missing or ambiguous owner.
_MR_FindItemById(MenuKey, ItemId) {
	if Type(MenuKey) != "String" || MenuKey == "" || Type(ItemId) != "String" || ItemId == ""
		return false
	Selected := false
	for Item in _MR_GetMenuDef(MenuKey) {
		if (Item is Map) && _MR_Get(Item, "id") == ItemId && _MR_IsForAhk(Item) {
			if Selected is Map
				return false
			Selected := Item
		}
	}
	return Selected
}

; Getters whose answer is the same for every row of one synchronous menu build, and
; costly to compute: write admission deep-compares the migration registry each time.
; Outside a build (a click, a repaint, a test) every call is live.
global MR_BUILD_MEMO_GETTERS := Map("llm_toggle_ready", true, "llm_scope_ready", true)
global _MR_BuildMemoActive := false

; Opens the memo for the outermost build; nested builds share it.
_MR_BuildMemoEnter() {
	global _MR_BuildMemoActive
	if _MR_BuildMemoActive is Map
		return false
	_MR_BuildMemoActive := Map()
	return true
}

_MR_BuildMemoLeave(Owner) {
	global _MR_BuildMemoActive
	if Owner
		_MR_BuildMemoActive := false
}

; Evaluates a disabled_when getter, once per build for the memoised ones.
_MR_EvaluateDisabledGetter(Key, Getter) {
	global _MR_BuildMemoActive, MR_BUILD_MEMO_GETTERS
	if !(_MR_BuildMemoActive is Map) || !MR_BUILD_MEMO_GETTERS.Has(Key)
		return Getter.Call()
	if !_MR_BuildMemoActive.Has(Key) {
		PerfCount("menu.disabled_getter_evaluated")
		_MR_BuildMemoActive[Key] := Getter.Call() ? true : false
	} else
		PerfCount("menu.disabled_getter_reused")
	return _MR_BuildMemoActive[Key]
}

; Evaluates the declarative ``disabled_when`` predicate of a manifest item
; against a caller-supplied Map of canonical state key -> zero-arg getter Func.
;
; ``disabled_when`` is an array of canonical state keys; the item is enabled
; only when EVERY key's getter returns a truthy value — it is disabled as
; soon as any one of them is falsy. Items without a ``disabled_when`` array
; are never disabled by this mechanism (returns ``false``).
;
; A missing getter for a declared key means the manifest and the driver's
; getters Map have drifted — logged as ERROR and treated as disabled so the
; mismatch fails loud instead of silently rendering an always-enabled item (§5.3).
MenuRenderer_ResolveDisabledWhen(MenuKey, ItemId, Getters) {
	Item := _MR_FindItemById(MenuKey, ItemId)
	if (Item == false) {
		; A lookup miss means the caller passed an id that is not in MenuKey's
		; array — a typo'd or drifted manifest reference. Failing OPEN here
		; silently renders a security-sensitive item (e.g. a keystats-gated
		; toggle) as always-enabled, so fail CLOSED, matching both the sibling
		; getter-mismatch branch below and the macOS twin (§5.3).
		try LoggerError("MenuRenderer", "No manifest item '{1}.{2}' — treating as disabled.", MenuKey, ItemId)
		return true
	}

	Keys := _MR_Get(Item, "disabled_when", 0)
	if !(Keys is Array) or Keys.Length == 0 {
		return false
	}

	for Key in Keys {
		if !(Getters is Map) or !Getters.Has(Key) {
			try LoggerError("MenuRenderer", "No getter for disabled_when key '{1}' on item '{2}.{3}' — treating as disabled.", Key, MenuKey, ItemId)
			return true
		}
		if !_MR_EvaluateDisabledGetter(Key, Getters[Key]) {
			return true
		}
	}

	return false
}

; Evaluates the declarative ``checked_when`` predicate of a manifest item, the
; mirror of ``disabled_when``: an array of canonical state keys, the item checked
; only when EVERY getter returns truthy. Items without the array are never
; checked by this mechanism (returns ``false``).
;
; FAILS OPEN, unlike its sibling, and the asymmetry is deliberate. A checkmark
; is an ASSERTION to the user that something is currently on. Inventing one when
; the state cannot be read tells them a filter is active that is not — they stop
; looking for the setting, and the data they thought was excluded is being
; recorded. `disabled_when` fails CLOSED for the same underlying reason: in both
; directions the safe answer is the one that does not overstate what is enabled.
;
; A missing getter is still logged as an ERROR — the manifest and the driver's
; getters Map have drifted, and a row whose checkmark silently never appears is
; exactly the kind of quiet wrong that this file exists to make loud.
MenuRenderer_ResolveCheckedWhen(MenuKey, ItemId, Getters) {
	Item := _MR_FindItemById(MenuKey, ItemId)
	if (Item == false) {
		try LoggerError("MenuRenderer", "No manifest item '{1}.{2}' — treating as unchecked.", MenuKey, ItemId)
		return false
	}

	Keys := _MR_Get(Item, "checked_when", 0)
	if !(Keys is Array) or Keys.Length == 0 {
		return false
	}

	for Key in Keys {
		if !(Getters is Map) or !Getters.Has(Key) {
			try LoggerError("MenuRenderer", "No getter for checked_when key '{1}' on item '{2}.{3}' — treating as unchecked.", Key, MenuKey, ItemId)
			return false
		}
		if !(Getters[Key])() {
			return false
		}
	}

	return true
}

; Fills an EXISTING menu from one list row's provider, instead of returning a
; fresh Menu the way MenuRenderer_Build does.
;
; The language submenu is attached to the tray empty and populated later — its
; twenty-one locales cost ~156 ms, which is not spent on the boot path — so the
; object is already in the tray by the time its rows exist. Building a new Menu
; would leave the tray pointing at the old empty one.
;
; @param TargetMenu Menu The menu to fill (cleared first).
; @param MenuKey string Manifest key, for the log.
; @param ListId string Row id, for the log.
; @param Provider Func Returns the row array.
; @returns {Integer} Rows added.
MenuRenderer_FillFromList(TargetMenu, MenuKey, ListId, Provider) {
	global _MenuPopulationBuilding
	try TargetMenu.Delete()
	Rows := ""
	try {
		Rows := Provider()
	} catch as e {
		try LoggerError("MenuRenderer", "List '{1}.{2}' provider threw ({3}) — menu left empty.", MenuKey, ListId, e.Message)
		return 0
	}
	if _MenuPopulationBuilding is MenuPopulation && MenuPopulation_IsLeaf(Rows) {
		_MenuPopulationBuilding.Fill(TargetMenu, Rows, ListId, 1)
		return TrayMenuItemCount(TargetMenu)
	}
	return _MR_RenderRows(TargetMenu, Rows, ListId, 1)
}

; Returns a NEW menu filled from one list row's provider.
;
; The AI menu rebuilds its submenus on every open, so none of them has an
; attached object to keep: each builder used to create its own Menu and fill
; it, one direct Menu() per submenu. Creating it here keeps that platform call
; in one place.
;
; @param MenuKey string Manifest key, for the log.
; @param ListId string Row id, for the log.
; @param Provider Func Returns the row array.
; @returns {Menu} The filled menu (empty when the provider threw).
MenuRenderer_NewFromList(MenuKey, ListId, Provider) {
	Target := Menu()
	MenuRenderer_FillFromList(Target, MenuKey, ListId, Provider)
	return Target
}

/**
 * Stages one permanently disabled root presentation without building its feature.
 * The row is not a paused feature head, so resume cannot enable it later.
 * @param {Map} Entry Exact shared top-level declaration.
 */
MenuRenderer_StageDisabledTopLevel(Entry) {
	if !(Entry is Map) || Entry.Get("disabled", false) != true
		|| Type(Entry.Get("i18n", "")) != "String" || Entry.Get("i18n", "") == ""
		|| Type(Entry.Get("reason_key", "")) != "String" || Entry.Get("reason_key", "") == ""
		throw ValueError("Disabled root presentation requires its declared label and reason")
	Label := t(Entry["i18n"]) . " — " . _MR_ReasonHead(t(Entry["reason_key"]))
	TrayMenuStage_AddAction(Label, (*) => false)
	TrayMenuStage_Disable(Label)
}

; Appends row DATA to an EXISTING menu, at its current end.
;
; The third entry point, and the narrowest: unlike MenuRenderer_FillFromList it
; does not clear the target, so a caller assembling a menu in several passes can
; hand each pass over. The model picker is the case — its head rows, the curated
; catalogue and its tail rows are three separate decisions — and the catalogue
; pass has to keep its own function boundary because a regression test pins the
; call that appends it.
;
; @param TargetMenu Menu The menu to append to (left as-is otherwise).
; @param MenuKey string Manifest key, for the log.
; @param ListId string Row id, for the log.
; @param Rows array The row data.
; @returns {Integer} Rows added.
MenuRenderer_AppendRows(TargetMenu, MenuKey, ListId, Rows) {
	if (!(Rows is Array)) {
		try LoggerWarn("MenuRenderer", "List '{1}.{2}' got no row array to append — nothing added.", MenuKey, ListId)
		return 0
	}
	return _MR_RenderRows(TargetMenu, Rows, ListId, 1)
}

; Affix policy belongs only to normal declared inert labels, never status or actions.
_MR_CaptionLayoutMetadata(Item) {
	if !Item.Has("caption_layout") && !Item.Has("caption_joiner")
		return true
	if !(_MR_Get(Item, "type") == "label" || _MR_Get(Item, "type") == "command"
		|| _MR_Get(Item, "type") == "group") || !Item.Has("caption_layout") || !Item.Has("caption_joiner")
		return false
	Layout := Item["caption_layout"], Joiner := Item["caption_joiner"]
	Getter := _MR_Get(Item, "caption_getter")
	return Type(Layout) == "String" && (Layout == "prefix" || Layout == "suffix")
		&& Type(Joiner) == "String" && !RegExMatch(Joiner, "[\x00-\x1f\x7f]")
		&& Type(Getter) == "String" && Getter != ""
}

/**
 * Appends one complete shared template to its existing native Menu owner.
 * The declaration and entire provider tree are admitted before drawing. Unlike
 * Build, this preserves the owner's leading separators and nonempty target.
 * @param {Menu} TargetMenu The exact existing destination object.
 * @param {String} ManifestKey Whole canonical template identity.
 * @param {Map} Commands Existing native commands.
 * @param {Map} StateGetters Existing state and caption readers.
 * @param {Map} Children Existing child rows or declared providers.
 * @returns {Integer} Number of nonseparator rows appended, zero on refusal.
 */
MenuRenderer_AppendTemplate(TargetMenu, ManifestKey, Commands, StateGetters, Children, &Admitted := unset) {
	Admitted := false
	if !(TargetMenu is Menu) || Type(ManifestKey) != "String" || ManifestKey == ""
		return 0
	try {
		Rows := MenuRenderer_TemplateRows(ManifestKey, Commands, StateGetters, Children)
		if !_MR_AppendTemplateRowsAdmitted(Rows, 1, Map())
			return 0
	} catch {
		return 0
	}
	Admitted := true
	return _MR_RenderRows(TargetMenu, Rows, ManifestKey, 1)
}

; Pure whole-tree admission for this declared entry point, never a row-drawing
; escape hatch. Intrinsic own-name inspection precedes native container methods.
_MR_AppendTemplateRowsAdmitted(Rows, Depth, Active) {
	global MR_MAX_LIST_DEPTH
	if !(Rows is Array) || ObjGetBase(Rows) != Array.Prototype || Depth > MR_MAX_LIST_DEPTH
		return false
	for PropertyName in ObjOwnProps(Rows)
		return false
	Identity := ObjPtr(Rows)
	if Active.Has(Identity)
		return false
	Active[Identity] := true
	Fields := Map("label", true, "separator", true, "action", true, "items", true,
		"submenu", true, "checked", true, "disabled", true, "disabled_reason_key", true, "icon", true, "replay_id", true, "replay_group", true,
		"checked_fn", true, "entry", true)
	loop Rows.Length {
		if !Rows.Has(A_Index)
			return false
		Row := Rows[A_Index]
		if !(Row is Map) || ObjGetBase(Row) != Map.Prototype
			return false
		for PropertyName in ObjOwnProps(Row)
			return false
		for Field in Row {
			if Type(Field) != "String" || !Fields.Has(Field)
				return false
		}
		for BooleanKey in ["separator", "checked", "disabled"] {
			if Row.Has(BooleanKey) && (Type(Row[BooleanKey]) != "Integer"
				|| (Row[BooleanKey] != 0 && Row[BooleanKey] != 1))
				return false
		}
		for ReplayField in ["replay_id", "replay_group"] {
			if Row.Has(ReplayField) && (Type(Row[ReplayField]) != "String" || Row[ReplayField] == "")
				return false
		}
		if (Row.Has("replay_id") && !Row.Has("action")) || (Row.Has("replay_group") && !Row.Has("items") && !Row.Has("submenu"))
			return false
		; A checkmark predicate belongs to a check row's command only.
		if Row.Has("checked_fn") && (!Row.Has("action") || !Row.Has("checked") || !(Row["checked_fn"] is Func))
			return false
		if Row.Has("icon") && Type(Row["icon"]) != "String"
			return false
		if Row.Has("entry") && !(Row["entry"] is MenuRowEntry)
			return false
		if Row.Has("disabled_reason_key") && Type(Row["disabled_reason_key"]) != "String"
			return false
		if Row.Has("separator") && Row["separator"] == 1 {
			if Row.Count != 1
				return false
			continue
		}
		if !Row.Has("label") || Type(Row["label"]) != "String" || Row["label"] == ""
			return false
		Variants := (Row.Has("items") ? 1 : 0) + (Row.Has("submenu") ? 1 : 0) + (Row.Has("action") ? 1 : 0)
		if Variants > 1
			return false
		if Row.Has("items") && !_MR_AppendTemplateRowsAdmitted(Row["items"], Depth + 1, Active)
			return false
		if Row.Has("submenu") && !(Row["submenu"] is Menu)
			return false
		if Row.Has("action") && !(Row["action"] is Func || Row["action"] is MenuStartupUiCommand)
			return false
	}
	Active.Delete(Identity)
	return true
}

/**
 * A native child Menu whose rows only the renderer draws and repaints.
 * Driver code keeps this handle for its repaint callbacks instead of the Menu:
 * the renderer fills the child once, hands the Menu out only inside a declared
 * parent row, and refuses every later use once the child no longer holds
 * exactly the rows it drew. Its fields belong to the renderer.
 */
class MenuTemplateChild {
	__New(NativeMenu) {
		this._native := NativeMenu
		this._handle := NativeMenu.Handle
		this._key := ""
		this._drawn := -1
		this._checks := Map()
	}
}

/**
 * Reserves an empty renderer-owned child before its commands are built, so
 * those commands can name the handle they will repaint.
 * @param {Array} OwnedMenus The caller's release ledger, which receives the Menu.
 * @returns {MenuTemplateChild} The reserved, still unpublished child.
 */
MenuRenderer_TemplateChild(OwnedMenus) {
	if !(OwnedMenus is Array)
		throw TypeError("A template child joins its caller's release ledger.")
	NativeMenu := Menu()
	OwnedMenus.Push(NativeMenu)
	return MenuTemplateChild(NativeMenu)
}

/**
 * Draws one complete shared template into a reserved child, once.
 * The declaration and entire provider tree are admitted before drawing, as for
 * MenuRenderer_AppendTemplate; the child is published only when the native
 * menu then holds exactly one item per admitted row.
 * @param {MenuTemplateChild} Child A reserved child that was never filled.
 * @param {String} ManifestKey Whole canonical template identity.
 * @param {Map} Commands Existing native commands.
 * @param {Map} StateGetters Existing state and caption readers.
 * @param {Map} Children Existing child rows or declared providers.
 * @returns {Integer} Number of nonseparator rows drawn, zero on refusal.
 */
MenuRenderer_FillTemplateChild(Child, ManifestKey, Commands, StateGetters, Children, &Admitted := unset) {
	Admitted := false
	if !(Child is MenuTemplateChild) || Child._key != "" || Child._drawn != -1
		|| Type(ManifestKey) != "String" || ManifestKey == ""
		return 0
	NativeMenu := Child._native
	if !(NativeMenu is Menu) || NativeMenu.Handle != Child._handle || TrayMenuHandleItemCount(Child._handle) != 0
		return 0
	try {
		Rows := MenuRenderer_TemplateRows(ManifestKey, Commands, StateGetters, Children)
		if !_MR_AppendTemplateRowsAdmitted(Rows, 1, Map())
			return 0
	} catch as ErrorInfo {
		try LoggerError("MenuRenderer", "Template child '{1}' refused during admission: {2}", ManifestKey, ErrorInfo.Message)
		return 0
	}
	; One fill per reservation, even when the native result is refused below.
	Child._key := ManifestKey
	Admitted := true
	Added := _MR_RenderRows(NativeMenu, Rows, ManifestKey, 1)
	if TrayMenuHandleItemCount(Child._handle) != Rows.Length {
		try LoggerError("MenuRenderer", "Template child '{1}' drew a different native row count — refused.", ManifestKey)
		return 0
	}
	; The child was empty, so each admitted row sits at its own native position.
	Checks := Map()
	for Index, Row in Rows {
		if Row.Has("checked")
			Checks[Row["label"]] := Index
	}
	Child._checks := Checks
	Child._drawn := Rows.Length
	return Added
}

; The child's Menu while the renderer still publishes it, false otherwise.
_MR_TemplateChildMenu(Child) {
	if !(Child is MenuTemplateChild) || Child._drawn < 0 || !(Child._native is Menu)
		return false
	if TrayMenuHandleItemCount(Child._handle) != Child._drawn
		return false
	try Current := Child._native.Handle == Child._handle
	catch
		return false
	return Current ? Child._native : false
}

/**
 * Commits one state change and redraws a published child's ticks and parent caption.
 * Refuses before the commit unless the renderer still publishes the child and
 * ParentMenu attaches it at exactly one row.
 * @param {MenuTemplateChild} Child A filled child.
 * @param {Menu} ParentMenu Native menu holding the child's parent row.
 * @param {Map} OldParent Declared parent row as currently drawn.
 * @param {Map} NewParent Declared parent row to draw.
 * @param {String} Checked Label of the one drawn check row to tick, "" for none.
 * @param {Func} Commit State change made once the child is admitted.
 * @returns {Boolean} True once committed and redrawn, false on refusal.
 */
MenuRenderer_RepaintTemplateChild(Child, ParentMenu, OldParent, NewParent, Checked, Commit) {
	NativeMenu := _MR_TemplateChildMenu(Child)
	if !NativeMenu || !(ParentMenu is Menu) || Type(Checked) != "String" || !HasMethod(Commit, "Call")
		return false
	for Parent in [OldParent, NewParent] {
		if !(Parent is Map) || Type(Parent.Get("label", 0)) != "String" || Parent["label"] == ""
			|| Parent.Get("submenu", 0) != NativeMenu
			return false
	}
	if Checked != "" && !(Child._checks.Get(Checked, 0) > 0)
		return false
	ParentHandle := ParentMenu.Handle, Position := 0
	loop TrayMenuHandleItemCount(ParentHandle) {
		if TrayMenuSubmenuHandle(ParentHandle, A_Index - 1) == Child._handle {
			if Position
				return false
			Position := A_Index
		}
	}
	if !Position
		return false
	Commit.Call()
	for _, CheckPosition in Child._checks {
		if CheckPosition
			NativeMenu.Uncheck(CheckPosition . "&")
	}
	if Checked != ""
		NativeMenu.Check(Child._checks[Checked] . "&")
	; Rows carry literal text; only the native menu syntax treats & as a mnemonic.
	ParentMenu.Rename(Position . "&", StrReplace(NewParent["label"], "&", "&&"))
	return true
}


/**
 * Captures an existing declared group before its native child producer runs.
 * The returned receiver never adopts a successor source or destination owner.
 * @param {Menu} TargetMenu Existing native destination.
 * @param {String} ManifestKey Canonical declaration owner.
 * @param {String} GroupId Unique declared parent identity.
 * @param {Menu} PreviousChild Exact child currently attached to the parent.
 * @returns {Func|false} Captured replacement receiver, or refused admission.
 */
MenuRenderer_GroupReplacement(TargetMenu, ManifestKey, GroupId, PreviousChild) {
	static EntryOwner := MenuRenderer_GroupReplacement, GroupOwner := MenuRenderer_GroupRow
	static RootOwner := _MR_GetManifestRoot, DefinitionOwner := _MR_GetMenuDef
	static SnapshotOwner := _MR_ReasonedGroupSnapshot, CurrentOwner := _MR_ReasonedGroupCurrent
	static CaptionOwner := TrayMenuItemCaption, CountOwner := TrayMenuHandleItemCount
	static ChildOwner := TrayMenuSubmenuHandle, RenderOwner := _MR_RenderRows
	static TranslationOwner := t, FieldOwner := _MR_Get, PlatformOwner := _MR_IsForAhk
	static DisabledOwner := MenuRenderer_ResolveDisabledWhen, CheckedOwner := MenuRenderer_ResolveCheckedWhen
	static DialectOwner := _MR_ReportDriverDialect, SharedRootOwner := _MM_GetManifestRoot, ItemCountOwner := TrayMenuItemCount
	static LookupOwner := _MR_FindItemById, PlatformAliasOwner := _MR_IsForPlatform
	static TranslationLookupOwner := I18nLookup, ActiveLocaleOwner := _I18nEnsureActiveLoaded
	static FallbackLocaleOwner := _I18nEnsureFallbacksLoaded
	static NativeMethods := Map("Add", Object.Prototype.GetOwnPropDesc.Call(Menu.Prototype, "Add").Call,
		"Enable", Object.Prototype.GetOwnPropDesc.Call(Menu.Prototype, "Enable").Call,
		"Uncheck", Object.Prototype.GetOwnPropDesc.Call(Menu.Prototype, "Uncheck").Call,
		"Check", Object.Prototype.GetOwnPropDesc.Call(Menu.Prototype, "Check").Call)
	NativeLive() {
		if ObjGetBase(TargetMenu) != Menu.Prototype || Object.Prototype.HasOwnProp.Call(TargetMenu, "Handle")
			|| ObjGetBase(PreviousChild) != Menu.Prototype || Object.Prototype.HasOwnProp.Call(PreviousChild, "Handle")
			return false
		for Name, Method in NativeMethods {
			if Object.Prototype.HasOwnProp.Call(TargetMenu, Name)
				|| !Object.Prototype.HasOwnProp.Call(Menu.Prototype, Name)
				|| Object.Prototype.GetOwnPropDesc.Call(Menu.Prototype, Name).Call != Method
				|| Object.Prototype.HasOwnProp.Call(Method, "Call")
				return false
		}
		return true
	}
	OwnersLive() {
		for Owner in [EntryOwner, GroupOwner, RootOwner, DefinitionOwner, SnapshotOwner,
			CurrentOwner, CaptionOwner, CountOwner, ChildOwner, RenderOwner,
			TranslationOwner, FieldOwner, PlatformOwner, DisabledOwner, CheckedOwner,
			DialectOwner, SharedRootOwner, ItemCountOwner, LookupOwner, PlatformAliasOwner,
			TranslationLookupOwner, ActiveLocaleOwner, FallbackLocaleOwner] {
			if Object.Prototype.HasOwnProp.Call(Owner, "Call")
				return false
		}
		return EntryOwner == MenuRenderer_GroupReplacement && GroupOwner == MenuRenderer_GroupRow
			&& RootOwner == _MR_GetManifestRoot && DefinitionOwner == _MR_GetMenuDef
			&& SnapshotOwner == _MR_ReasonedGroupSnapshot && CurrentOwner == _MR_ReasonedGroupCurrent
			&& CaptionOwner == TrayMenuItemCaption && CountOwner == TrayMenuHandleItemCount
			&& ChildOwner == TrayMenuSubmenuHandle && RenderOwner == _MR_RenderRows
			&& TranslationOwner == t && FieldOwner == _MR_Get && PlatformOwner == _MR_IsForAhk
			&& DisabledOwner == MenuRenderer_ResolveDisabledWhen && CheckedOwner == MenuRenderer_ResolveCheckedWhen
			&& DialectOwner == _MR_ReportDriverDialect && SharedRootOwner == _MM_GetManifestRoot
			&& ItemCountOwner == TrayMenuItemCount && LookupOwner == _MR_FindItemById
			&& PlatformAliasOwner == _MR_IsForPlatform && TranslationLookupOwner == I18nLookup
			&& ActiveLocaleOwner == _I18nEnsureActiveLoaded && FallbackLocaleOwner == _I18nEnsureFallbacksLoaded
			&& NativeLive()
	}
	if !(TargetMenu is Menu) || !(PreviousChild is Menu) || !OwnersLive()
		|| Type(ManifestKey) != "String" || ManifestKey == ""
		|| Type(GroupId) != "String" || GroupId == ""
		return false
	Root := RootOwner.Call()
	if !OwnersLive() || !(Root is Map)
		return false
	SourceRows := DefinitionOwner.Call(ManifestKey)
	if !OwnersLive() || !Root.Has(ManifestKey) || Root[ManifestKey] != SourceRows
		return false
	Source := SnapshotOwner.Call(SourceRows)
	if !OwnersLive() || !Source
		return false
	Row := GroupOwner.Call(ManifestKey, GroupId, PreviousChild, Map())
	if !OwnersLive() || !(Row is Map) || Row.Get("submenu", false) != PreviousChild || Row.Get("disabled", false)
		return false
	Caption := Row["label"], Handle := TargetMenu.Handle, PreviousHandle := PreviousChild.Handle
	SourceLive() {
		if !OwnersLive()
			return false
		CurrentRoot := RootOwner.Call()
		if !OwnersLive() || CurrentRoot != Root || !Root.Has(ManifestKey) || Root[ManifestKey] != SourceRows
			return false
		Accepted := CurrentOwner.Call(Source)
		return OwnersLive() && (Accepted is Integer) && Accepted == 1
	}
	SlotLive() {
		if !SourceLive() || TargetMenu.Handle != Handle || PreviousChild.Handle != PreviousHandle
			return false
		Count := CountOwner.Call(Handle)
		if !SourceLive() || Count < 0
			return false
		Matches := 0, CaptionMatches := 0, Position := -1
		loop Count {
			Text := CaptionOwner.Call(TargetMenu, A_Index - 1)
			if !SourceLive()
				return false
			if Text == Caption
				CaptionMatches += 1
			ChildHandle := ChildOwner.Call(Handle, A_Index - 1)
			if !SourceLive()
				return false
			if ChildHandle == PreviousHandle {
				if Text != Caption
					return false
				Position := A_Index - 1
				Matches += 1
			}
		}
		return Matches == 1 && CaptionMatches == 1 && Position >= 0 && SourceLive()
			&& TargetMenu.Handle == Handle && PreviousChild.Handle == PreviousHandle
	}
	Publish(NativeChild) {
		if !OwnersLive() || !(NativeChild is Menu) || TargetMenu == NativeChild || PreviousChild == NativeChild
			|| ObjGetBase(NativeChild) != Menu.Prototype || Object.Prototype.HasOwnProp.Call(NativeChild, "Handle")
			return false
		PreviousCritical := Critical("On")
		try {
			if !SlotLive()
				return false
			NewRow := GroupOwner.Call(ManifestKey, GroupId, NativeChild, Map())
			if !SourceLive() || !(NewRow is Map) || NewRow.Get("submenu", false) != NativeChild
				|| NewRow.Get("label", "") != Caption || NewRow.Get("disabled", false) || !SlotLive()
				return false
			if RenderOwner.Call(TargetMenu, [NewRow], ManifestKey, 1) != 1
				return false
			TargetMenu.Enable(Caption)
			if !NewRow.Get("checked", false)
				TargetMenu.Uncheck(Caption)
			return true
		} finally Critical(PreviousCritical)
	}
	return SlotLive() ? Publish : false
}


/**
 * Receives one declared leaf DATA frame through its retained native destination.
 * The provider never receives the destination and cannot draw the frame itself.
 * @param {Menu} TargetMenu Exact existing destination.
 * @param {String} ManifestKey Owning menu declaration.
 * @param {String} EntryId Owning declared list identity.
 * @param {Map} Binding Plain manifest_key/children_id/provider registration.
 * @param {Array} ExpectedDefinition Original Build-owned definition, if supplied.
 * @param {Map} ExpectedItem Original Build-owned list row, if supplied.
 * @param {Boolean} Admitted True for a successful append or current intentional skip.
 * @returns {Integer} Number of appended nonseparator parents, zero on refusal/skip.
 */
MenuRenderer_AppendFrameData(TargetMenu, ManifestKey, EntryId, Binding,
		ExpectedDefinition := unset, ExpectedItem := unset, &Admitted := unset, Registrations := unset) {
	global _MenuPopulationBuilding, _MenuDispatchCallbacks, _MenuDispatchTokens, _MenuPopulationLoadedFill
	global _MenuDispatchOwnerHandles, _MenuDispatchLastFire, _MenuDispatchClickSequences, _MenuDispatcherEpoch
	static EntryOwner := MenuRenderer_AppendFrameData
	static RootOwner := _MR_GetManifestRoot, SharedRootOwner := _MM_GetManifestRoot, DefinitionOwner := _MR_GetMenuDef
	static SnapshotOwner := _MR_ReasonedGroupSnapshot, CurrentOwner := _MR_ReasonedGroupCurrent
	static TemplateOwner := MenuRenderer_TemplateRows, InnerTemplateOwner := _MR_TemplateRows
	static AdmissionOwner := _MR_AppendTemplateRowsAdmitted, LeafOwner := _MR_FrameLeafAdmitted
	static RenderOwner := _MR_RenderRows, NormalizeOwner := _MR_NormalizeSeparators
	static RegisterOwner := RegisterMenuItem, PruneOwner := MenuDispatcher_PruneMenu
	static DestinationOwner := _MR_FrameDestinationSnapshot, ReleaseOwner := _MR_FrameReleaseChild
	static FrameOwner := _MR_FrameDefinitionAdmitted, PlatformOwner := _MR_IsForAhk
	static PublishOwner := _MR_FramePublish, StageOwner := _MR_FrameStageAdmitted
	static FieldOwner := _MR_Get, TranslationOwner := t
	static NativeConstructor := Menu, NativePortOwner := TrayMenuFrameNative
	static ConstructorOwner := _MR_FrameNativeConstructorCurrent
	static CaptionOwner := TrayMenuItemCaption, CountOwner := TrayMenuItemCount
	static LookupOwner := _MR_FindItemById, AliasOwner := MenuFromHandle
	static ImageOwner := _MR_FrameNativeImageEqual, PendingOwner := _MR_FramePendingOwnEntry
	static HandleCountOwner := TrayMenuHandleItemCount
	static PrefixOwner := _MR_CommandLiteralPrefix, CaptionLayoutOwner := _MR_CaptionLayoutMetadata
	static CaptionVectorOwner := _MR_CaptionVectorMetadata, CountPolicyOwner := _MR_TranslatedCountPolicy
	static CaptionFormatOwner := _MR_CaptionFormat, DialectOwner := _MR_ReportDriverDialect
	static PendingCaptureOwner := _MR_FramePendingSnapshot, PendingCurrentOwner := _MR_FramePendingCurrent
	static ReceiptCallbacksOwner := _MR_FrameReceiptCallablesCurrent, ReceiptAdmissionOwner := _MR_FrameReceiptAdmitted
	static NativeHandleGetter := Object.Prototype.GetOwnPropDesc.Call(Menu.Prototype, "Handle").Get
	static NativeMethods := Map()
	if NativeMethods.Count == 0 {
		for Name in ["Add", "Delete", "Check", "Disable", "Enable", "Uncheck", "SetIcon"]
			NativeMethods[Name] := Object.Prototype.GetOwnPropDesc.Call(Menu.Prototype, Name).Call
	}
	Admitted := false
	Child := false, ChildHandle := 0, LeafCallbacks := [], Published := false, Population := false, Pending := false, PendingEntry := false
	PrimaryError := false
	; This whole function runs under Critical, so between two calls out to code the
	; frame cannot vouch for, nothing but its own comparisons runs, and a check passed
	; at one Foreign count stays passed until the next. Foreign counts those calls: the
	; provider, and a Fill that is not the one the interpreter loaded. The template
	; rows, the native constructor and the native methods of the publication are the
	; owners OwnersLive pins, and the loaded Fill only renders the admitted leaves and
	; adds this frame's own pending entry, which SourceStageCheck checks at each change.
	; The owner and source checks, the walk of the EARLIER deferred leaves' receipts,
	; the native rereads of the destination and the staged child, and the receipts of
	; the provider's data and the frame rows are therefore repeated only after such a
	; call. Repeated at every check, the walk alone took 1.0 s of a 14 s boot
	; (2026-11-22); counted as foreign, the eight calls of the frame's own owners
	; re-ran all of them and took 232 ms of the 352 ms Shortcuts build (startup smoke
	; on the maintainer's configuration, 2026-12-16). The native readers
	; (DestinationOwner) only read native state, so they are not counted. A pending
	; entry keeps its rows sealed (MenuSealedRows): a capture holds its ticket and its
	; stamp, not its rows.
	Guard := { Foreign: 0, PendingKey: "", OwnersAt: -1, SourceKey: "", StageKey: "",
		DestinationAt: -1, DataKey: "", StagedAt: -1 }
	RegistryOwners := [_MenuDispatchCallbacks, _MenuDispatchTokens, _MenuDispatchOwnerHandles,
		_MenuDispatchLastFire, _MenuDispatchClickSequences]
	DispatcherEpoch := _MenuDispatcherEpoch
	OriginalCritical := Critical("On")
	OwnersLive() {
		if Guard.OwnersAt == Guard.Foreign {
			PerfCount("menu.frame_owner_skip")
			return true
		}
		PerfCount("menu.frame_owner_check")
		if !OwnersLiveCheck()
			return false
		Guard.OwnersAt := Guard.Foreign
		return true
	}
	OwnersLiveCheck() {
		Pairs := [[EntryOwner, MenuRenderer_AppendFrameData], [RootOwner, _MR_GetManifestRoot],
			[SharedRootOwner, _MM_GetManifestRoot], [DefinitionOwner, _MR_GetMenuDef], [SnapshotOwner, _MR_ReasonedGroupSnapshot],
			[CurrentOwner, _MR_ReasonedGroupCurrent], [TemplateOwner, MenuRenderer_TemplateRows],
			[InnerTemplateOwner, _MR_TemplateRows], [AdmissionOwner, _MR_AppendTemplateRowsAdmitted],
			[LeafOwner, _MR_FrameLeafAdmitted], [RenderOwner, _MR_RenderRows],
			[NormalizeOwner, _MR_NormalizeSeparators], [RegisterOwner, RegisterMenuItem],
			[PruneOwner, MenuDispatcher_PruneMenu], [DestinationOwner, _MR_FrameDestinationSnapshot],
			[ReleaseOwner, _MR_FrameReleaseChild], [FrameOwner, _MR_FrameDefinitionAdmitted],
			[PlatformOwner, _MR_IsForAhk], [FieldOwner, _MR_Get], [TranslationOwner, t],
			[NativeConstructor, Menu], [ConstructorOwner, _MR_FrameNativeConstructorCurrent], [NativePortOwner, TrayMenuFrameNative], [CaptionOwner, TrayMenuItemCaption],
			[CountOwner, TrayMenuItemCount], [LookupOwner, _MR_FindItemById],
			[AliasOwner, MenuFromHandle], [ImageOwner, _MR_FrameNativeImageEqual],
			[PendingOwner, _MR_FramePendingOwnEntry], [HandleCountOwner, TrayMenuHandleItemCount],
			[PrefixOwner, _MR_CommandLiteralPrefix], [CaptionLayoutOwner, _MR_CaptionLayoutMetadata],
			[CaptionVectorOwner, _MR_CaptionVectorMetadata], [CountPolicyOwner, _MR_TranslatedCountPolicy],
			[CaptionFormatOwner, _MR_CaptionFormat], [DialectOwner, _MR_ReportDriverDialect],
			[PendingCaptureOwner, _MR_FramePendingSnapshot], [PendingCurrentOwner, _MR_FramePendingCurrent],
			[ReceiptCallbacksOwner, _MR_FrameReceiptCallablesCurrent], [ReceiptAdmissionOwner, _MR_FrameReceiptAdmitted],
			[PublishOwner, _MR_FramePublish], [StageOwner, _MR_FrameStageAdmitted]]
		for Pair in Pairs {
			if Pair[1] != Pair[2]
				return false
			if Pair[1] != NativeConstructor && Object.Prototype.HasOwnProp.Call(Pair[1], "Call")
				return false
		}
		if !ConstructorOwner.Call(NativeConstructor) || !NativePortOwner.Call("current")
			return false
		CurrentRegistries := [_MenuDispatchCallbacks, _MenuDispatchTokens, _MenuDispatchOwnerHandles,
			_MenuDispatchLastFire, _MenuDispatchClickSequences]
		if _MenuDispatcherEpoch != DispatcherEpoch
			return false
		for Index, Registry in CurrentRegistries {
			if Registry != RegistryOwners[Index] || !(Registry is Map) || ObjGetBase(Registry) != Map.Prototype
				return false
			for Name in ObjOwnProps(Registry)
				return false
		}
		if !Object.Prototype.HasOwnProp.Call(Menu.Prototype, "Handle")
			|| Object.Prototype.GetOwnPropDesc.Call(Menu.Prototype, "Handle").Get != NativeHandleGetter
			|| Object.Prototype.HasOwnProp.Call(NativeHandleGetter, "Call")
			return false
		if !(TargetMenu is Menu) || ObjGetBase(TargetMenu) != Menu.Prototype
			return false
		for Name in ["Handle", "Add", "Delete", "Check", "Disable", "Enable", "Uncheck", "SetIcon"]
			if Object.Prototype.HasOwnProp.Call(TargetMenu, Name)
				return false
		for Name, Method in NativeMethods {
			if !Object.Prototype.HasOwnProp.Call(Menu.Prototype, Name)
				|| Object.Prototype.GetOwnPropDesc.Call(Menu.Prototype, Name).Call != Method
				|| Object.Prototype.HasOwnProp.Call(Method, "Call")
				return false
		}
		return true
	}
	try {
		if !OwnersLive() || Type(ManifestKey) != "String" || ManifestKey == ""
			|| Type(EntryId) != "String" || EntryId == ""
			return 0
		BindingReceipt := SnapshotOwner.Call(Binding)
		if !OwnersLive() || !BindingReceipt || !(Binding is Map) || Binding.Count != 3
			|| !Binding.Has("manifest_key") || !Binding.Has("children_id") || !Binding.Has("provider")
			return 0
		if IsSet(Registrations) {
			RegistrationsReceipt := SnapshotOwner.Call(Registrations)
			if !OwnersLive() || !RegistrationsReceipt || !(Registrations is Array) || Registrations.Length != 3
				return 0
			for Receipt in Registrations
				if !ReceiptAdmissionOwner.Call(Receipt)
					return 0
		}
		FrameKey := Binding["manifest_key"], ChildId := Binding["children_id"], Provider := Binding["provider"]
		if Type(FrameKey) != "String" || FrameKey == "" || Type(ChildId) != "String" || ChildId == ""
			|| !(Provider is Func) || Object.Prototype.HasOwnProp.Call(Provider, "Call")
			return 0
		Root := RootOwner.Call()
		if !OwnersLive() || !(Root is Map) || ObjGetBase(Root) != Map.Prototype
			return 0
		for Name in ObjOwnProps(Root)
			return 0
		Definition := DefinitionOwner.Call(ManifestKey), Frame := DefinitionOwner.Call(FrameKey)
		if !OwnersLive() || !(Root is Map) || !Root.Has(ManifestKey) || !Root.Has(FrameKey)
			|| Root[ManifestKey] != Definition || Root[FrameKey] != Frame
			|| (IsSet(ExpectedDefinition) && Definition != ExpectedDefinition)
			return 0
		DefinitionReceipt := SnapshotOwner.Call(Definition), FrameReceipt := SnapshotOwner.Call(Frame)
		if !OwnersLive() || !DefinitionReceipt || !FrameReceipt
			return 0
		Selected := false, Matches := 0
		for Item in Definition {
			if Item is Map && Item.Get("id", "") == EntryId {
				Selected := Item, Matches += 1
			}
		}
		if Matches != 1 || Selected.Get("type", "") != "list" || !PlatformOwner.Call(Selected)
			|| (IsSet(ExpectedItem) && Selected != ExpectedItem)
			|| !FrameOwner.Call(Frame, ChildId) || !OwnersLive()
			return 0
		Handle := TargetMenu.Handle, Destination := DestinationOwner.Call(TargetMenu)
		if !OwnersLive() || !Destination
			return 0
		Population := _MenuPopulationBuilding
		if Population is MenuPopulation {
			if ObjGetBase(Population) != MenuPopulation.Prototype
				|| Object.Prototype.HasOwnProp.Call(Population, "Fill")
				|| !Object.Prototype.HasOwnProp.Call(Population, "Pending")
				return 0
			PendingDesc := Object.Prototype.GetOwnPropDesc.Call(Population, "Pending")
			if !PendingDesc.HasOwnProp("Value")
				return 0
			Pending := PendingDesc.Value
			PendingReceipt := PendingCaptureOwner.Call(Pending)
			if !PendingReceipt || !(Pending is Map)
				return 0
			; The capture is the current image: no call has run since, so the first
			; check has nothing to walk.
			Guard.PendingKey := 0
			FillOwner := Object.Prototype.GetOwnPropDesc.Call(MenuPopulation.Prototype, "Fill").Call
			if Object.Prototype.HasOwnProp.Call(FillOwner, "Call")
				return 0
		} else if Type(Population) != "Integer" || Population != 0
			return 0
		SourceLive() {
			StageKey := (Child is Menu ? ObjPtr(Child) : 0) . ":" . (IsObject(PendingEntry) ? ObjPtr(PendingEntry) : 0)
			if Guard.SourceKey == Guard.Foreign {
				if StageKey == Guard.StageKey {
					PerfCount("menu.frame_source_skip")
					return true
				}
				PerfCount("menu.frame_stage_check")
				if !SourceStageCheck()
					return false
				Guard.StageKey := StageKey
				return true
			}
			PerfCount("menu.frame_source_check")
			if !SourceStageCheck() || !SourceLiveCheck()
				return false
			Guard.SourceKey := Guard.Foreign, Guard.StageKey := StageKey
			return true
		}
		; The staged child and this frame's own pending entry: what the frame's own
		; calls produced since the last full check.
		SourceStageCheck() {
			if Type(Child) != "Integer" || Child != 0 {
				if !(Child is Menu) || ObjGetBase(Child) != Menu.Prototype
					return false
				for Name in ["Handle", "Add", "Delete", "Check", "Disable", "Enable", "Uncheck", "SetIcon"]
					if Object.Prototype.HasOwnProp.Call(Child, Name)
						return false
			}
			if TargetMenu.Handle != Handle || _MenuPopulationBuilding != Population
				return false
			if !(Population is MenuPopulation)
				return true
			if ObjGetBase(Pending) != Map.Prototype
				|| Pending.Count != PendingReceipt["entries"].Count + (PendingEntry ? 1 : 0)
				return false
			return !PendingEntry || (Child is Menu && !PendingReceipt["entries"].Has(Child.Handle)
				&& PendingOwner.Call(Pending, Child) == PendingEntry)
		}
		SourceLiveCheck() {
			if !OwnersLive() || Object.Prototype.HasOwnProp.Call(Provider, "Call")
				|| !CurrentOwner.Call(BindingReceipt)
				return false
			if IsSet(Registrations) {
				if !CurrentOwner.Call(RegistrationsReceipt)
					return false
				for Receipt in Registrations
					if !CurrentOwner.Call(Receipt) || !ReceiptCallbacksOwner.Call(Receipt)
						return false
				Frames := Registrations[1]["value"]
				Handlers := Registrations[2]["value"], Providers := Registrations[3]["value"]
				if !(Frames is Map) || !Frames.Has(EntryId) || Frames[EntryId] != Binding
					|| (Handlers is Map && Handlers.Has(EntryId)) || (Providers is Map && Providers.Has(EntryId))
					return false
			}
			CurrentRoot := RootOwner.Call()
			if !OwnersLive() || CurrentRoot != Root || ObjGetBase(Root) != Map.Prototype
				return false
			for Name in ObjOwnProps(Root)
				return false
			if !Root.Has(ManifestKey) || !Root.Has(FrameKey)
				|| Root[ManifestKey] != Definition || Root[FrameKey] != Frame
				|| !CurrentOwner.Call(DefinitionReceipt) || !CurrentOwner.Call(FrameReceipt)
				|| Selected.Get("type", "") != "list" || !PlatformOwner.Call(Selected)
				|| !FrameOwner.Call(Frame, ChildId) || !OwnersLive() || TargetMenu.Handle != Handle
				|| _MenuPopulationBuilding != Population
				return false
			if Population is MenuPopulation {
				if Object.Prototype.HasOwnProp.Call(Population, "Fill")
					|| Object.Prototype.GetOwnPropDesc.Call(MenuPopulation.Prototype, "Fill").Call != FillOwner
					|| Object.Prototype.HasOwnProp.Call(FillOwner, "Call")
					return false
				NowPending := Object.Prototype.GetOwnPropDesc.Call(Population, "Pending")
				if !NowPending.HasOwnProp("Value") || NowPending.Value != Pending
					return false
				PendingKey := Guard.Foreign
				if PendingKey != Guard.PendingKey {
					PerfCount("menu.frame_pending_walk")
					_perfWalk := PerfStage_Begin()
					if !PendingCurrentOwner.Call(PendingReceipt, Child, PendingEntry)
						return false
					PerfStage_End("Menu.frame.pending_walk", _perfWalk, Pending.Count)
					Guard.PendingKey := PendingKey
				} else
					PerfCount("menu.frame_pending_skip")
			}
			return OwnersLive()
		}
		DestinationLive() {
			if !SourceLive()
				return false
			if Guard.DestinationAt == Guard.Foreign {
				PerfCount("menu.frame_destination_skip")
				return true
			}
			PerfCount("menu.frame_destination_check")
			Now := DestinationOwner.Call(TargetMenu)
			if !SourceLive() || !(Now is Array) || !ImageOwner.Call(Destination, Now)
				return false
			Guard.DestinationAt := Guard.Foreign
			return true
		}
		DataLive() {
			DataKey := Guard.Foreign . ":" . (IsSet(RowsReceipt) ? 1 : 0)
			if DataKey == Guard.DataKey
				return true
			if !CurrentOwner.Call(DataReceipt) || !LeafOwner.Call(Data)
				|| (IsSet(RowsReceipt) && !CurrentOwner.Call(RowsReceipt))
				return false
			Guard.DataKey := DataKey
			return true
		}
		if !DestinationLive()
			return 0
		Data := Provider.Call()
		Guard.Foreign += 1
		if !DestinationLive()
			return 0
		if Type(Data) == "Integer" && Data == 0 {
			Admitted := true
			return 0
		}
		if !LeafOwner.Call(Data) || !DestinationLive()
			return 0
		DataReceipt := SnapshotOwner.Call(Data)
		if !DataReceipt || !DestinationLive()
			return 0
		; The receipt was just taken from the admitted data: nothing has run since.
		Guard.DataKey := Guard.Foreign . ":0"
		Rows := TemplateOwner.Call(FrameKey, Map(), Map(), Map(ChildId, Data))
		if !DestinationLive() || !DataLive()
			|| !AdmissionOwner.Call(Rows, 1, Map()) || Rows.Length != Frame.Length
			|| !Rows[Rows.Length].Has("items") || Rows[Rows.Length]["items"] != Data
			return 0
		RowsReceipt := SnapshotOwner.Call(Rows)
		if !RowsReceipt || !DestinationLive()
			return 0
		for Leaf in Data
			LeafCallbacks.Push(Leaf["action"])
		Child := NativeConstructor.Call()
		ChildHandle := Child.Handle
		if !DestinationLive()
			return 0
		if Population is MenuPopulation {
			FillOwner.Call(Population, Child, Data, FrameKey, 2)
			if FillOwner != _MenuPopulationLoadedFill
				Guard.Foreign += 1
			PendingEntry := PendingOwner.Call(Pending, Child, ChildHandle)
		} else {
			RenderedRows := RenderOwner.Call(Child, Data, FrameKey, 2, 0, true)
			if RenderedRows != Data.Length
				return 0
			NormalizeOwner.Call(Child)
		}
		if !DestinationLive() || !DataLive()
			return 0
		StageReceipt := DestinationOwner.Call(Child)
		if !DestinationLive() || !StageOwner.Call(StageReceipt, Data, Population is MenuPopulation)
			return 0
		Guard.StagedAt := Guard.Foreign
		Parent := Rows[Rows.Length], Label := StrReplace(Parent["label"], "&", "&&")
		OldChild := false, OldParentFlags := 0, CaptionMatches := 0
		for NativeRow in Destination {
			if NativeRow[1] == Label {
				CaptionMatches += 1
				if NativeRow[4] == 0
					return 0
				OldChild := AliasOwner.Call(NativeRow[4]), OldParentFlags := NativeRow[3]
			}
		}
		if CaptionMatches > 1 || !DestinationLive() || !DataLive()
			return 0
		PublicationLive() {
			; Called by the publication operation after real native effects: the pinned
			; native methods, which run no script code, so nothing foreign ran since.
			if !SourceLive() || !DataLive()
				return false
			if Guard.StagedAt == Guard.Foreign
				return true
			NowStage := DestinationOwner.Call(Child)
			if !SourceLive() || !StageOwner.Call(NowStage, Data, Population is MenuPopulation)
				|| !ImageOwner.Call(StageReceipt, NowStage)
				return false
			Guard.StagedAt := Guard.Foreign
			return true
		}
		if !PublicationLive() || !DestinationLive()
			return 0
		; The actual operation helper receives the held native methods, never providers.
		Added := PublishOwner.Call(TargetMenu, Child, Rows, Label, Destination, NativeMethods,
			OldChild, OldParentFlags, PublicationLive)
		Published := true, Admitted := true
		return Added
	} catch as Failure {
		PrimaryError := Failure
		throw Failure
	} finally {
		try {
			CleanupError := false
			if !Published && Child is Menu {
				try {
					if Pending is Map && ObjGetBase(Pending) == Map.Prototype {
						PendingEntry := PendingOwner.Call(Pending, Child, ChildHandle)
						; Intrinsic methods retire only our exact entry from the retained Map.
						if PendingEntry && Map.Prototype.Has.Call(Pending, ChildHandle)
							&& Map.Prototype.Get.Call(Pending, ChildHandle) == PendingEntry
							Map.Prototype.Delete.Call(Pending, ChildHandle)
					}
				} catch as PendingFailure
					CleanupError := PendingFailure
				try {
					if Object.Prototype.HasOwnProp.Call(ReleaseOwner, "Call")
						throw Error("Owned DATA stage cleanup owner was withdrawn")
					ReleaseOwner.Call(Child, ChildHandle, RegistryOwners, LeafCallbacks, NativePortOwner, PruneOwner)
				}
				catch as ChildFailure {
					if !CleanupError
						CleanupError := ChildFailure
					else {
						try CleanupError.Extra := "Additional child cleanup failure: " . ChildFailure.Message
						catch {
						}
					}
				}
			}
			if CleanupError {
				if PrimaryError {
					; Diagnostics must never replace the genuine primary exception object.
					try {
						Detail := Object.Prototype.HasOwnProp.Call(PrimaryError, "Extra") ? PrimaryError.Extra : ""
						PrimaryError.Extra := Detail . "; DATA frame cleanup failed: " . CleanupError.Message
					} catch {
					}
				} else
					throw CleanupError
			}
		} finally Critical(OriginalCritical)
	}
}

; This mode admits real leaf DATA, never preconstructed native submenus.
_MR_FrameLeafAdmitted(Data) {
	if !_MR_AppendTemplateRowsAdmitted(Data, 1, Map())
		return false
	Allowed := Map("label", true, "action", true, "checked", true, "disabled", true, "replay_id", true, "checked_fn", true, "entry", true)
	for Row in Data {
		for Name in Row
			if !Allowed.Has(Name)
				return false
		if !Row.Has("action") || !(Row["action"] is Func)
			|| Object.Prototype.HasOwnProp.Call(Row["action"], "Call")
			return false
	}
	return true
}

; A leaf frame owns only its literal separator prefix and one terminal group.
_MR_FrameDefinitionAdmitted(Frame, ChildId) {
	if !(Frame is Array) || Frame.Length < 1
		return false
	for Index, Item in Frame {
		if !(Item is Map) || !_MR_IsForAhk(Item)
			return false
		if Index < Frame.Length {
			if Item.Get("type", "") != "---"
				return false
			Allowed := Map("type", true, "platforms", true, "unavailable", true)
		} else {
			if Item.Get("type", "") != "group" || Item.Get("id", "") != ChildId
				|| Type(Item.Get("i18n", false)) != "String" || Item["i18n"] == ""
				return false
			Allowed := Map("type", true, "id", true, "i18n", true, "platforms", true, "unavailable", true)
		}
		for Name in Item
			if !Allowed.Has(Name)
				return false
		if Item.Has("unavailable") && Item["unavailable"] != "hide"
			return false
	}
	return true
}

; The receipt covers native identity/order/flags/children and existing command ids.
_MR_FrameDestinationSnapshot(TargetMenu) {
	global _MenuDispatchCallbacks, _MenuDispatchTokens
	static NativePortOwner := TrayMenuFrameNative
	if NativePortOwner != TrayMenuFrameNative || Object.Prototype.HasOwnProp.Call(NativePortOwner, "Call")
		return false
	Native := NativePortOwner.Call("capture", TargetMenu)
	if !Native || NativePortOwner != TrayMenuFrameNative || Object.Prototype.HasOwnProp.Call(NativePortOwner, "Call")
		return false
	Rows := []
	for Row in Native[2] {
		Id := Row[2]
		Rows.Push([Row[1], Id, Row[3], Row[4],
			_MenuDispatchCallbacks.Get(Id, false), _MenuDispatchTokens.Get(Id, false)])
	}
	return Rows
}

_MR_FrameNativeImageEqual(Before, After) {
	if !(Before is Array) || !(After is Array) || Before.Length != After.Length
		return false
	for Index, Row in Before
		for Field, Value in Row
			if Type(After[Index][Field]) != Type(Value) || !(After[Index][Field] == Value)
				return false
	return true
}

; Retire only commands actually staged in this exact owned leaf and held registries.
; A replacement global registry remains foreign; it is never globally reset/pruned.
_MR_FrameReleaseChild(Child, Handle, Registries, ExpectedCallbacks, NativePortOwner, PruneOwner) {
	global _MenuDispatchCallbacks, _MenuDispatchTokens, _MenuDispatchOwnerHandles
	global _MenuDispatchLastFire, _MenuDispatchClickSequences
	global MENU_DISPATCH_OWNER_PROPERTY
	if Object.Prototype.HasOwnProp.Call(NativePortOwner, "Call")
		throw Error("Owned DATA stage cleanup lost its native cohort")
	for Registry in Registries {
		if !(Registry is Map) || ObjGetBase(Registry) != Map.Prototype
			throw Error("Owned DATA stage cleanup lost a retained dispatch registry")
		for Name in ObjOwnProps(Registry)
			throw Error("Owned DATA stage cleanup registry is no longer plain")
	}
	OwnerReceipt := Map.Prototype.Get.Call(Registries[3], Handle, false)
	Owned := [], Ids := NativePortOwner.Call("ids", Child, Handle)
	for Id in Ids {
		if !Map.Prototype.Has.Call(Registries[1], Id) || !Map.Prototype.Has.Call(Registries[2], Id)
			continue
		Callback := Map.Prototype.Get.Call(Registries[1], Id), Matches := false
		for Expected in ExpectedCallbacks
			if Callback == Expected {
				Matches := true
				break
			}
		if Matches
			Owned.Push([Id, Callback, Map.Prototype.Get.Call(Registries[2], Id)])
	}
	try NativePortOwner.Call("release", Child, Handle)
	finally {
		if !Object.Prototype.HasOwnProp.Call(NativePortOwner, "Call")
			&& NativePortOwner.Call("count", Child, Handle) <= 0 {
			for Registration in Owned {
				Id := Registration[1]
				if !Map.Prototype.Has.Call(Registries[1], Id) || !Map.Prototype.Has.Call(Registries[2], Id)
					|| Map.Prototype.Get.Call(Registries[1], Id) != Registration[2]
					|| Map.Prototype.Get.Call(Registries[2], Id) != Registration[3]
					continue
				for Index in [1, 2, 4, 5]
					if Map.Prototype.Has.Call(Registries[Index], Id)
						Map.Prototype.Delete.Call(Registries[Index], Id)
			}
			if Map.Prototype.Has.Call(Registries[3], Handle)
				&& OwnerReceipt is Object
				&& Map.Prototype.Get.Call(Registries[3], Handle) == OwnerReceipt
				&& Object.Prototype.HasOwnProp.Call(Child, MENU_DISPATCH_OWNER_PROPERTY) {
				ReceiptDescriptor := Object.Prototype.GetOwnPropDesc.Call(Child, MENU_DISPATCH_OWNER_PROPERTY)
				if Object.Prototype.HasOwnProp.Call(ReceiptDescriptor, "Value")
					&& ReceiptDescriptor.Value == OwnerReceipt
					Map.Prototype.Delete.Call(Registries[3], Handle)
			}
		}
		if _MenuDispatchCallbacks == Registries[1] && _MenuDispatchTokens == Registries[2]
			&& _MenuDispatchOwnerHandles == Registries[3] && _MenuDispatchLastFire == Registries[4]
			&& _MenuDispatchClickSequences == Registries[5]
			&& PruneOwner == MenuDispatcher_PruneMenu && !Object.Prototype.HasOwnProp.Call(PruneOwner, "Call")
			&& !Object.Prototype.HasOwnProp.Call(Child, "Handle")
			PruneOwner.Call(Child)
	}
}

; Raw identity admission for the exact newly-owned deferred leaf entry.
_MR_FramePendingOwnEntry(Pending, Child, KnownHandle := unset) {
	if !(Pending is Map) || ObjGetBase(Pending) != Map.Prototype
		return false
	for Name in ObjOwnProps(Pending)
		return false
	Handle := IsSet(KnownHandle) ? KnownHandle : Child.Handle
	if !Pending.Has(Handle)
		return false
	Entry := Pending[Handle]
	if !IsObject(Entry) || ObjGetBase(Entry) != Object.Prototype
		|| !Object.Prototype.HasOwnProp.Call(Entry, "MenuObj")
		return false
	OwnerDesc := Object.Prototype.GetOwnPropDesc.Call(Entry, "MenuObj")
	return OwnerDesc.HasOwnProp("Value") && OwnerDesc.Value == Child ? Entry : false
}

; Previous deferred entries are raw finite state, not opaque Object identities.
; An entry's fields are scalars, its menu and sealed rows: the walk compares them
; one by one, so only a field holding open Maps or Arrays takes a deep receipt.
; Receipts of the scalar fields doubled the capture and every walk without
; checking anything the comparison does not (19 entries, 2026-12-16).
_MR_FramePendingSnapshot(Pending) {
	if !(Pending is Map) || ObjGetBase(Pending) != Map.Prototype
		return false
	for Name in ObjOwnProps(Pending)
		return false
	Entries := Map(), Containers := 0
	for Handle, Entry in Pending {
		if Type(Handle) != "Integer" || !IsObject(Entry) || ObjGetBase(Entry) != Object.Prototype
			return false
		Fields := Map(), Receipts := Map(), Stamps := Map()
		for Name in ObjOwnProps(Entry) {
			Desc := Object.Prototype.GetOwnPropDesc.Call(Entry, Name)
			if !Desc.HasOwnProp("Value")
				return false
			Value := Desc.Value
			Fields[Name] := Value
			if Value is Map || Value is Array {
				Receipt := _MR_ReasonedGroupSnapshot(Value)
				if !Receipt || !_MR_FrameReceiptCallablesCurrent(Receipt)
					return false
				Receipts[Name] := Receipt
				Containers += _MR_FrameReceiptContainers(Receipt)
			} else if Value is MenuSealedRows {
				Stamp := MenuSealedRows_Stamp(Value)
				if !Stamp
					return false
				Stamps[Name] := Stamp
			} else if IsObject(Value) && !_MenuSealedRows_ObjectIntact(Value)
				return false
		}
		Entries[Handle] := Map("entry", Entry, "fields", Fields, "receipts", Receipts, "stamps", Stamps)
	}
	; Rows a pending entry holds open (not sealed) make every walk visit them: the
	; startup smoke requires none.
	if Containers > 0
		PerfCount("menu.frame_pending_open_rows", Containers)
	return Map("pending", Pending, "entries", Entries)
}

; How many Map and Array containers a receipt holds, its own included.
_MR_FrameReceiptContainers(Receipt) {
	if !Receipt.Has("fields")
		return 0
	Count := 1
	for Key, Nested in Receipt["fields"]
		Count += _MR_FrameReceiptContainers(Nested)
	return Count
}

_MR_FramePendingCurrent(Capture, Child, NewEntry) {
	Pending := Capture["pending"], Entries := Capture["entries"]
	if ObjGetBase(Pending) != Map.Prototype
		return false
	for Name in ObjOwnProps(Pending)
		return false
	Expected := Entries.Count + (NewEntry ? 1 : 0)
	if Pending.Count != Expected
		return false
	for Handle, Held in Entries {
		if !Pending.Has(Handle) || Pending[Handle] != Held["entry"]
			return false
		Entry := Pending[Handle], Fields := Held["fields"], Count := 0
		if ObjGetBase(Entry) != Object.Prototype
			return false
		for Name in ObjOwnProps(Entry) {
			Count += 1
			Desc := Object.Prototype.GetOwnPropDesc.Call(Entry, Name)
			if !Desc.HasOwnProp("Value") || !Fields.Has(Name)
				|| Type(Desc.Value) != Type(Fields[Name]) || Desc.Value != Fields[Name]
				return false
			Value := Desc.Value
			if IsObject(Value) && !(Value is Map) && !(Value is Array) && !(Value is MenuSealedRows)
				&& !_MenuSealedRows_ObjectIntact(Value)
				return false
		}
		if Count != Fields.Count
			return false
		for Name, Receipt in Held["receipts"]
			if !_MR_ReasonedGroupCurrent(Receipt) || !_MR_FrameReceiptCallablesCurrent(Receipt)
				return false
		for Name, Stamp in Held["stamps"]
			if MenuSealedRows_Stamp(Fields[Name]) != Stamp
				return false
	}
	if NewEntry && (!(Child is Menu) || Entries.Has(Child.Handle)
		|| _MR_FramePendingOwnEntry(Pending, Child) != NewEntry)
		return false
	return true
}

; Snapshot alone deliberately treats callable objects as scalar identities.
_MR_FrameReceiptCallablesCurrent(Receipt, Seen := unset) {
	Seen := IsSet(Seen) ? Seen : Map()
	Identity := ObjPtr(Receipt)
	if Seen.Has(Identity)
		return true
	Seen[Identity] := true
	Value := Receipt["value"]
	if Value is Func || Value is BoundFunc
		if Object.Prototype.HasOwnProp.Call(Value, "Call")
			return false
	if Value is Menu {
		if ObjGetBase(Value) != Menu.Prototype
			return false
		for Name in ["Handle", "Add", "Delete", "Check", "Disable", "Enable", "Uncheck", "SetIcon"]
			if Object.Prototype.HasOwnProp.Call(Value, Name)
				return false
	}
	if Receipt.Has("fields")
		for Key, Nested in Receipt["fields"]
			if !_MR_FrameReceiptCallablesCurrent(Nested, Seen)
				return false
	return true
}

; Build supplies ordinary receipts produced by the existing snapshot owner.
_MR_FrameReceiptAdmitted(Receipt, Seen := unset) {
	if !(Receipt is Map) || ObjGetBase(Receipt) != Map.Prototype
		return false
	for Name in ObjOwnProps(Receipt)
		return false
	Seen := IsSet(Seen) ? Seen : Map()
	Identity := ObjPtr(Receipt)
	if Seen.Has(Identity)
		return true
	Seen[Identity] := true
	if !Receipt.Has("value")
		return false
	if !Receipt.Has("fields")
		return Receipt.Count == 1
	if Receipt.Count != 3 || !Receipt.Has("size") || Type(Receipt["size"]) != "Integer" || Receipt["size"] < 0
		return false
	Fields := Receipt["fields"]
	if !(Fields is Map) || ObjGetBase(Fields) != Map.Prototype
		return false
	for Name in ObjOwnProps(Fields)
		return false
	for Key, Captured in Fields
		if !_MR_FrameReceiptAdmitted(Captured, Seen)
			return false
	return true
}

; Native staging must retain the supplied callback belonging to each rendered caption.
_MR_FrameStageAdmitted(Stage, Data, Seeded) {
	if !(Stage is Array) || !_MR_FrameLeafAdmitted(Data)
		return false
	Expected := [], Positions := Map()
	for Index, Row in Data {
		if Seeded && Index > 1
			break
		Label := StrReplace(Row["label"], "&", "&&")
		if Positions.Has(Label)
			Expected[Positions[Label]][2] := Row["action"]
		else {
			Expected.Push([Label, Row["action"]])
			Positions[Label] := Expected.Length
		}
	}
	if Stage.Length != Expected.Length
		return false
	for Index, Row in Stage
		if !(Row[1] == Expected[Index][1]) || Row[4] != 0 || Row[5] != Expected[Index][2]
			|| Type(Row[6]) != "Integer" || Row[6] <= 0
			return false
	return true
}

; Actual publication and owned-suffix rollback, shared by the live DATA receiver.
; The caller retains source authority; this internal operation is not a DATA admission API.
_MR_FramePublish(Target, Child, Rows, Label, Before, NativeMethods, OldChild, OldFlags, Current) {
	if !(Current is Func) || Object.Prototype.HasOwnProp.Call(Current, "Call")
		throw Error("Declared DATA publication lost its current source")
	StartCount := Before.Length
	try {
		loop Rows.Length - 1 {
			if Object.Prototype.HasOwnProp.Call(Current, "Call") || !Current.Call()
				throw Error("Declared DATA source withdrawn before native separator")
			NativeMethods["Add"].Call(Target)
			if Object.Prototype.HasOwnProp.Call(Current, "Call") || !Current.Call()
				throw Error("Declared DATA source withdrawn after native separator")
		}
		if Object.Prototype.HasOwnProp.Call(Current, "Call") || !Current.Call()
			throw Error("Declared DATA source withdrawn before native group")
		NativeMethods["Add"].Call(Target, Label, Child)
		if Object.Prototype.HasOwnProp.Call(Current, "Call") || !Current.Call()
			throw Error("Declared DATA source withdrawn after native group")
		return 1
	} catch as NativeError {
		try {
			; The native method may complete its effect and then fail. Read actual state,
			; rather than relying on a script marker advanced after that method returns.
			if OldChild {
				NativeMethods["Add"].Call(Target, Label, OldChild)
				NativeMethods[(OldFlags & 0x8) ? "Check" : "Uncheck"].Call(Target, Label)
				NativeMethods[(OldFlags & 0x3) ? "Disable" : "Enable"].Call(Target, Label)
			}
			Count := TrayMenuItemCount(Target)
			if Count < StartCount
				throw Error("Declared DATA publication removed a previous destination row")
			loop Count - StartCount
				NativeMethods["Delete"].Call(Target, (Count - A_Index + 1) . "&")
			if !_MR_FrameNativeImageEqual(Before, _MR_FrameDestinationSnapshot(Target))
				throw Error("Declared DATA frame rollback did not restore its destination")
		} catch as RollbackError {
			; Even a failed rollback must not replace the genuine native failure object.
			try NativeError.Extra := "DATA publication rollback failed: " . RollbackError.Message
			catch {
			}
		}
		throw NativeError
	}
}


/** Holds interpreter-created constructor metadata before any external DATA callback. */
_MR_FrameNativeConstructorCurrent(Constructor) {
	static NativeClass := Menu
	static NativeFactory := Object.Prototype.GetOwnPropDesc.Call(Menu, "Call").Call
	static NameGetter := Object.Prototype.GetOwnPropDesc.Call(Func.Prototype, "Name").Get
	static BuiltInGetter := Object.Prototype.GetOwnPropDesc.Call(Func.Prototype, "IsBuiltIn").Get
	SourceLive() {
		if Constructor != NativeClass || NativeClass != Menu
			|| !Object.Prototype.HasOwnProp.Call(NativeClass, "Call")
			return false
		Descriptor := Object.Prototype.GetOwnPropDesc.Call(NativeClass, "Call")
		if !Object.Prototype.HasOwnProp.Call(Descriptor, "Call") || Descriptor.Call != NativeFactory
			return false
		for Name in ObjOwnProps(Descriptor)
			if Name != "Call"
				return false
		if !(NativeFactory is Func) || ObjGetBase(NativeFactory) != Func.Prototype
			return false
		for Name in ObjOwnProps(NativeFactory)
			return false
		for Name, Getter in Map("Name", NameGetter, "IsBuiltIn", BuiltInGetter) {
			if !Object.Prototype.HasOwnProp.Call(Func.Prototype, Name)
				return false
			ReaderDescriptor := Object.Prototype.GetOwnPropDesc.Call(Func.Prototype, Name)
			if !Object.Prototype.HasOwnProp.Call(ReaderDescriptor, "Get") || ReaderDescriptor.Get != Getter
				return false
			for Field in ObjOwnProps(ReaderDescriptor)
				if Field != "Get"
					return false
			if !(Getter is Func) || ObjGetBase(Getter) != Func.Prototype
				return false
			for Field in ObjOwnProps(Getter)
				return false
		}
		return true
	}
	if !SourceLive()
		return false
	BuiltIn := BuiltInGetter.Call(NativeFactory)
	if !SourceLive() || !BuiltIn
		return false
	NativeFactoryName := NameGetter.Call(NativeFactory)
	return SourceLive() && NativeFactoryName == "Menu.Call"
}


/**
 * Executes one declared construction around the genuine native extension port.
 * @param {String} RecipeKey Exact Windows construction declaration.
 * @param {String} ExtId Original physical extension identity.
 * @param {String} ExtName Original observed extension display name.
 * @param {Func} ObserveNative Original builder, count and logging owner.
 * @param {Array} OwnedMenus Existing caller's exact top-level ownership ledger.
 * @returns {Menu|false} The original native Menu, or refusal before handoff.
 */
MenuRenderer_ConstructObservedMenu(RecipeKey, ExtId, ExtName, ObserveNative, OwnedMenus) {
	static Entry := MenuRenderer_ConstructObservedMenu, Guard := _MR_DeclaredParentCallable
	static RootReader := _MR_GetManifestRoot, Loader := _MM_GetManifestRoot, Snapshot := _MR_ReasonedGroupSnapshot
	static SourceCurrent := _MR_ReasonedGroupCurrent, TemplateOwner := MenuRenderer_TemplateRows
	static Admission := _MR_AppendTemplateRowsAdmitted, Append := MenuRenderer_AppendTemplate
	static Constructor := Menu, ConstructorOwner := _MR_FrameNativeConstructorCurrent
	static NativeObserver := _SC_ObserveExtensionMenu
	if RecipeKey != "shortcut_extension_construction_ahk" || !(OwnedMenus is Array)
		|| ObserveNative != NativeObserver || NativeObserver != _SC_ObserveExtensionMenu
		|| Object.Prototype.HasOwnProp.Call(Guard, "Call") || !_MR_DeclaredParentCallable(ObserveNative)
		return false
	OwnersLive() {
		if Guard != _MR_DeclaredParentCallable || Object.Prototype.HasOwnProp.Call(Guard, "Call")
			return false
		for Pair in [[Entry, MenuRenderer_ConstructObservedMenu], [RootReader, _MR_GetManifestRoot], [Loader, _MM_GetManifestRoot],
			[Snapshot, _MR_ReasonedGroupSnapshot], [SourceCurrent, _MR_ReasonedGroupCurrent],
			[ConstructorOwner, _MR_FrameNativeConstructorCurrent]]
			if Pair[1] != Pair[2] || !Guard.Call(Pair[1])
				return false
		return ObserveNative == NativeObserver && NativeObserver == _SC_ObserveExtensionMenu && Guard.Call(ObserveNative)
	}
	if !OwnersLive()
		return false
	Root := RootReader.Call()
	if !(Root is Map) || ObjGetBase(Root) != Map.Prototype
		return false
	for Name in ObjOwnProps(Root)
		return false
	if !Root.Has(RecipeKey)
		return false
	Recipe := Root[RecipeKey]
	if !(Recipe is Map) || ObjGetBase(Recipe) != Map.Prototype
		return false
	for Name in ObjOwnProps(Recipe)
		return false
	if Recipe.Count != 5 || Recipe.Get("kind", "") != "owned_native_menu"
		|| Recipe.Get("platform", "") != "ahk" || !(Recipe.Get("program", false) is Array)
		|| Type(Recipe.Get("result_frame", false)) != "String" || Recipe["result_frame"] == ""
		|| !(Recipe.Get("append_outcomes", false) is Array)
		return false
	Program := Recipe["program"], Outcomes := Recipe["append_outcomes"]
	if ObjGetBase(Program) != Array.Prototype || ObjGetBase(Outcomes) != Array.Prototype
		|| ObjGetBase(OwnedMenus) != Array.Prototype
		return false
	for Container in [Program, Outcomes, OwnedMenus]
		for Name in ObjOwnProps(Container)
			return false
	if Program.Length != 4
		return false
	Fields := Map("kind", true, "platform", true, "program", true, "result_frame", true, "append_outcomes", true)
	for Field in Recipe
		if !Fields.Has(Field)
			return false
	Steps := Map("admit_markers", true, "allocate_owned_menu", true, "observe_native_builder", true, "place_observed_result", true)
	Results := Map("failed", true, "empty", true, "missing", true, "populated", true)
	Positions := Map()
	for Index, Step in Program {
		if Type(Step) != "String" || !Steps.Has(Step) || Positions.Has(Step)
			return false
		Positions[Step] := Index
	}
	if Positions.Count != 4 || Positions["admit_markers"] > Positions["allocate_owned_menu"]
		|| Positions["allocate_owned_menu"] > Positions["observe_native_builder"]
		|| Positions["observe_native_builder"] > Positions["place_observed_result"]
		return false
	Eligible := Map()
	for Outcome in Outcomes {
		if Type(Outcome) != "String" || !Results.Has(Outcome) || Outcome == "populated" || Eligible.Has(Outcome)
			return false
		Eligible[Outcome] := true
	}
	RecipeSource := Snapshot.Call(Recipe)
	if !RecipeSource || !OwnersLive()
		return false
	Current() {
		if !OwnersLive() || RootReader.Call() != Root || ObjGetBase(Root) != Map.Prototype
			return false
		for Name in ObjOwnProps(Root)
			return false
		return Root.Has(RecipeKey) && Root[RecipeKey] == Recipe && SourceCurrent.Call(RecipeSource)
	}
	Observed := "populated", Native := false
	State := Map("shortcut_extension_name", (*) => ExtId,
		"shortcut_extension_builder_failed", (*) => Observed == "failed",
		"shortcut_extension_builder_empty", (*) => Observed == "empty",
		"shortcut_extension_builder_missing", (*) => Observed == "missing")
	for Step in Program {
		if !Current()
			throw Error("Shortcut extension construction source was withdrawn")
		switch Step {
		case "admit_markers":
			if TemplateOwner != MenuRenderer_TemplateRows || Admission != _MR_AppendTemplateRowsAdmitted
				|| !Guard.Call(TemplateOwner) || !Guard.Call(Admission)
				return false
			ErrorRows := TemplateOwner.Call("shortcut_extension_error_frame", Map(), State, Map())
			if !Current() || !Guard.Call(TemplateOwner) || !Guard.Call(Admission)
				return false
			EmptyRows := TemplateOwner.Call("shortcut_extension_empty_frame", Map(), Map(), Map())
			if !Current() || TemplateOwner != MenuRenderer_TemplateRows || Admission != _MR_AppendTemplateRowsAdmitted
				|| !Guard.Call(TemplateOwner) || !Guard.Call(Admission)
				return false
			if !(ErrorRows is Array) || ErrorRows.Length == 0 || !Admission.Call(ErrorRows, 1, Map())
				|| !(EmptyRows is Array) || EmptyRows.Length == 0 || !Admission.Call(EmptyRows, 1, Map())
				return false
			if !Current() || TemplateOwner != MenuRenderer_TemplateRows || !Guard.Call(TemplateOwner)
				return false
			ResultRows := TemplateOwner.Call(Recipe["result_frame"], Map(), State, Map())
			if !(ResultRows is Array) || ResultRows.Length != 0 || !Current()
				return false
		case "allocate_owned_menu":
			if !ConstructorOwner.Call(Constructor)
				return false
			Native := Constructor.Call()
			OwnedMenus.Push(Native)
		case "observe_native_builder":
			Observed := ObserveNative.Call(ExtId, ExtName, Native)
			if Type(Observed) != "String" || !Results.Has(Observed)
				throw Error("Shortcut extension native observation was refused")
		case "place_observed_result":
			if Eligible.Has(Observed) {
				if Append != MenuRenderer_AppendTemplate || !Guard.Call(Append)
					throw Error("Shortcut extension result placement owner was withdrawn")
				if Append.Call(Native, Recipe["result_frame"], Map(), State, Map()) == 0
					throw Error(Observed == "missing"
						? "Shortcut extension empty marker was withdrawn before publication"
						: "Shortcut extension error marker was withdrawn during its native builder")
			}
		}
	}
	return Native
}
