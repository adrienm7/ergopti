; hotstrings/engine/catalogue/scope.ahk

; ==============================================================================
; MODULE: Hotstrings Scoped Persistence
; DESCRIPTION:
; Coordinates manifest preferences, category overrides and personal metadata in
; one existing conditional journal. Corpus, unknown keys and AI consent survive.
; ==============================================================================

/**
 * Applies recommended values or clears owned settings in one admitted cohort.
 * The overrides and personal files are written with config.toml in one
 * journal, settled in this process through the scope's "live" option; the
 * state it leaves (the switches, the category gates, the delimiters) is
 * published, then the overrides are read again and the registry rebuilt
 * (_HotstringsScopeFollow), as a hotstring switch does. Until 2026-12-12 the
 * scope reloaded the driver, about ten seconds, to let the successor settle it.
 * @param {String} Mode Manifest scope action.
 * @param {Map} Options Paths and lifecycle ports for isolated owner tests;
 *   "follow" replaces _HotstringsScopeFollow, and "live" set to 0 keeps the
 *   reloading transaction for the cohort tests shared with the other scopes.
 * @returns {Map} Committed, pending or terminal receipt.
 */
HotstringsScopeApply(Mode, Options := unset) {
	global ConfigurationFile
	if !IsSet(Options)
		Options := Map()
	ManifestScopePlan("hotstrings", Mode)
	Owner := HotstringsScopeFiles(Options, Mode)
	ConfigPath := Options.Has("path") ? Options["path"] : ConfigurationFile
	Operations() {
		Inventory := ManifestScopeInventory("hotstrings", Map("catalogue", Owner.Inventory.Bind(Owner)))
		Rows := ManifestScopePlan("hotstrings", Mode, Inventory).operations
		; The shipped delimiters go back to the catalogue; the user's own do not.
		for Row in _HotstringsScopeDelimiterRows(ConfigPath)
			Rows.Push(Row)
		return Rows
	}
	CandidateOptions := Options.Clone()
	if !CandidateOptions.Has("live")
		CandidateOptions["live"] := _HotstringsScopeLiveState.Bind(ConfigPath)
	Receipt := ConfigScopeCommitOperations("hotstrings", Mode, Operations, CandidateOptions, Owner)
	if Receipt["status"] == "committed" {
		try LoggerInfo("HotstringsScope", "Hotstrings scope '{1}' applied live, without a reload.", Mode)
		CandidateOptions.Get("follow", _HotstringsScopeFollow).Call(Owner.overrides)
	}
	return Receipt
}

/**
 * The state a hotstrings scope leaves in memory, built before any backup: the
 * switches and category gates of its config.toml rows, and the delimiter owner
 * read from the rewritten config.toml. A personal section the boot would seed
 * from its file is seeded first, as the boot does before reading config.toml.
 * @param {String} ConfigPath The config.toml the scope rewrites.
 * @param {Array} Rows The committed config.toml rows.
 * @param {Array} Images The rewritten files, {path, image}.
 * @returns {Func} The memory swap.
 */
_HotstringsScopeLiveState(ConfigPath, Rows, Images) {
	Records := 0
	for Candidate in Images {
		if StrCompare(Candidate.path, ConfigPath, false) != 0
			continue
		Content := Candidate.image["content"]
		Records := HotstringsTerminatorRecordsResolve(TOML_ParseDocument(Content))
		Records.Source := Content
	}
	if !(Records is Object)
		throw Error("The hotstrings scope rendered no config.toml image.")
	Prefix := "hotstrings.personal."
	for Row in Rows {
		if SubStr(Row.Section, 1, StrLen(Prefix)) == Prefix
			EnsurePersonalHotstringFeature(SubStr(Row.Section, StrLen(Prefix) + 1))
	}
	; The delimiter leaves are read by the terminator owner, not by Features.
	ClaimDelimiter(Row) {
		return Row.Section == "hotstrings.terminator_states" || Row.Section == "hotstrings.terminator_consume"
	}
	Swap := ConfigScopeDesiredStateSwap(Rows, ClaimDelimiter)
	Publish() {
		global _HotstringsTerminatorRecords, HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS
		Swap.Call()
		_HotstringsTerminatorRecords := Records
		Strings := HotstringsTerminatorStrings()
		HSE_WORD_TERMINATORS := Strings.Word
		HSE_CONSUMED_DELIMITERS := Strings.Consumed
		return true
	}
	return Publish
}

/**
 * Follows a settled hotstrings scope like a hotstring switch: the override
 * file is read again (its delays are offsets of the base delay just published),
 * the personal and count caches are dropped, the dictionary layer takes its
 * switches, and the registry is rebuilt, which rebuilds the tray.
 * @param {String} OverridePath The override file the scope rewrote.
 * @returns {Boolean} True once rebuilt; a failure is logged, the files stay written.
 */
_HotstringsScopeFollow(OverridePath) {
	; The rebuild yields for about a second: a caller's Critical span would
	; starve the keyboard hook across it.
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _HotstringsScopeFollow(OverridePath)
		finally Critical(InheritedCritical)
	}
	try {
		_HotstringsScopePublishOverrides(_ParseOverrides(OverridePath))
		_HS_InvalidatePersonalCache()
		_HS_InvalidateCaches()
		_DictionaryLayer_ApplyWritten()
		TypographyLayer_Sync()
		Rebuilt := RebuildHotstringsLive()
	} catch as Err {
		try LoggerError("HotstringsScope",
			"The hotstrings scope was written, but following it live failed: {1}. The running engine keeps part of the previous state until the next start.",
			Err.Message)
		return false
	}
	if !((Rebuilt is Integer) && Rebuilt == 1) {
		try LoggerError("HotstringsScope",
			"The hotstrings scope was written, but the live rebuild was refused; the registry follows it at the next start.")
		return false
	}
	return true
}

; Publishes the override Map read from the settled file, its delays derived
; from the base delay the scope just published.
; @param {Map} Overrides The parsed override file.
_HotstringsScopePublishOverrides(Overrides) {
	global _HotstringsOverrides
	HotstringsOverridesApplyBase(Overrides)
	PreviousCritical := Critical("On")
	try _HotstringsOverrides := Overrides
	finally Critical(PreviousCritical)
	HotstringsResolveBumpGen()
}

/**
 * Deletion rows for every built-in delimiter leaf (state and consumption) a
 * configuration holds, read from the source as it is now. Records, their states
 * and unknown entries are user data and are never listed.
 * @param {String} Path The configuration file the scope rewrites.
 * @returns {Array} Delete rows, ordered by leaf table then key.
 */
_HotstringsScopeDelimiterRows(Path) {
	global HSE_Terminators
	Rows := []
	if !FSStrictExists(Path)
		return Rows
	Source := FSReadUtf8Exact(Path)
	if !(Source is String)
		throw Error("The admitted configuration source is unreadable.")
	Document := TOML_ParseDocument(Source)
	Hotstrings := Document.Get("hotstrings", 0)
	if !(Hotstrings is Map)
		return Rows
	Builtin := Map()
	for Definition in HSE_Terminators.all() {
		if Definition.Get("type", "") != "separator" && Definition.Has("key")
			Builtin[Definition["key"]] := Definition["key"]
	}
	for Leaf in ["terminator_states", "terminator_consume"] {
		Stored := Hotstrings.Get(Leaf, 0)
		if !(Stored is Map)
			continue
		Keys := []
		for Key in Stored
			if Builtin.Has(Key)
				Keys.Push(Key)
		_SortStringsInPlace(Keys)
		for Key in Keys
			Rows.Push({ Section: "hotstrings." . Leaf, Key: Key, Delete: 1 })
	}
	return Rows
}

/**
 * Plans the same explicit category and section choices as the shared Lua owner.
 * @param {Map} Inventory Discovered category ids to actionable section names.
 * @param {Array} Targets Category ids selected by the menu.
 * @param {Integer} Enabled Boolean target, never inferred from mixed state.
 * @param {String} Reason Stable refusal identifier without user values.
 * @param {Array} BoundSections Optional exact group/section leaves of an extension.
 * @returns {Array|Integer} Detached choice batch, or false before any side effect.
 */
HotstringsCategoryScopePlan(Inventory, Targets, Enabled, &Reason, BoundSections := unset) {
	Reason := ""
	if !IsSet(BoundSections)
		BoundSections := []
	if !(Inventory is Map) || !_HotstringsScopeDenseArray(Targets)
			|| !_HotstringsScopeDenseArray(BoundSections) || !(Enabled is Integer)
			|| (Enabled != 0 && Enabled != 1) {
		Reason := "invalid-request"
		return false
	}
	if !Targets.Length && !BoundSections.Length {
		Reason := "empty-scope"
		return false
	}
	Changes := [], Selected := Map(), Leaves := Map(), BoundSeen := Map()
	for Id in Targets {
		if !_HotstringsScopeAddressable(Id) || Selected.Has(Id) {
			Reason := "invalid-category"
			return false
		}
		if !Inventory.Has(Id) || !_HotstringsScopeDenseArray(Inventory[Id]) {
			Reason := "unknown-category"
			return false
		}
		Selected[Id] := Id
		Changes.Push(Map("group", Id, "enabled", Enabled))
		Sections := Map()
		for Name in Inventory[Id] {
			if !_HotstringsScopeAddressable(Name) || Name == "-" || Sections.Has(Name) {
				Reason := "invalid-section"
				return false
			}
			Sections[Name] := Name
			Changes.Push(Map("group", Id, "section", Name, "enabled", Enabled))
		}
		Leaves[Id] := Sections
	}
	for Leaf in BoundSections {
		if !(Leaf is Map) || !Leaf.Has("group") || !Leaf.Has("section")
				|| !_HotstringsScopeAddressable(Leaf["group"])
				|| !_HotstringsScopeAddressable(Leaf["section"]) || Leaf["section"] == "-" {
			Reason := "invalid-section"
			return false
		}
		Id := Leaf["group"], Section := Leaf["section"]
		if !Inventory.Has(Id) || !_HotstringsScopeDenseArray(Inventory[Id]) {
			Reason := "unknown-category"
			return false
		}
		Names := Map()
		for Name in Inventory[Id] {
			if !_HotstringsScopeAddressable(Name) || Name == "-" || Names.Has(Name) {
				Reason := "invalid-section"
				return false
			}
			Names[Name] := Name
		}
		if !Names.Has(Section) || (BoundSeen.Has(Id) && BoundSeen[Id].Has(Section)) {
			Reason := "invalid-section"
			return false
		}
		if !BoundSeen.Has(Id)
			BoundSeen[Id] := Map()
		BoundSeen[Id][Section] := true
		; Opening a bound leaf needs its group. Closing it leaves unrelated
		; symbol choices and the group's gate untouched.
		if Enabled && !Selected.Has(Id) {
			Changes.Push(Map("group", Id, "enabled", true))
			Selected[Id] := Id
		}
		if !Leaves.Has(Id)
			Leaves[Id] := Map()
		if !Leaves[Id].Has(Section) {
			Changes.Push(Map("group", Id, "section", Section, "enabled", Enabled))
			Leaves[Id][Section] := true
		}
	}
	return Changes
}

_HotstringsScopeAddressable(Value) {
	return Value is String && Value != "" && !InStr(Value, ".")
}

_HotstringsScopeDenseArray(Values) {
	if !(Values is Array)
		return false
	loop Values.Length
		if !Values.Has(A_Index)
			return false
	return true
}

; The legacy tray map also contains Layout, Gestures and Shortcuts. Only the
; Hotstrings namespace belongs to this owner's discoverable category inventory.
_HotstringsCategoryScopeInventory(Categories, ReadSections := ManifestFeaturesForSection) {
	Inventory := Map()
	for Id, Prefix in Categories {
		if SubStr(Prefix, 1, StrLen("hotstrings.")) != "hotstrings."
			continue
		Inventory[Id] := []
		for Entry in ReadSections.Call(Prefix) {
			Parts := StrSplit(Entry["path"], ".")
			Inventory[Id].Push(Parts[Parts.Length])
		}
	}
	return Inventory
}

; Native bound leaves and pack-owned features join one detached journal image.
_HotstringsScopeChoiceOperations(Choices, ExtensionGroups := unset) {
	global Features, _LegacyTopCategoryMap
	if !IsSet(ExtensionGroups)
		ExtensionGroups := Map()
	Candidate := _HSDeepCloneMap(Features), Rows := [], Entries := []
	for Choice in Choices {
		Id := Choice["group"]
		if ExtensionGroups.Has(Id) {
			Path := Choice.Has("section") ? "hotstrings.modules." . Id . "." . Choice["section"]
				: "hotstrings.groups." . Id
			Rows.Push(ManifestSparseOperation(Path, Choice["enabled"]))
		} else if Choice.Has("section") {
			Entries.Push(Map("path", _LegacyTopCategoryMap[Id] . "." . Choice["section"],
				"value", Choice["enabled"]))
		} else {
			Rows.Push(_ConfigSparseOperation(ConfigLeaf.CATEGORY_ENABLED, _CategoryEnabledKey(Id), Choice["enabled"]))
		}
	}
	if _ConfigStageFeatureEntries(Candidate, Entries, Rows) != Entries.Length
		throw Error("A category scope feature could not be resolved.")
	return Rows
}

/**
 * Selects a discovered extension's whole groups and exact native bound leaves.
 * Discovery and ownership are checked inside the existing configuration lease.
 * @param {String} ExtensionId Shipped or installed pack id captured by the menu.
 * @param {Integer} Enabled Explicit Boolean preference.
 * @param {Map} Options Existing journal ports and optional discovery roots.
 * @returns {Map} Pending or terminal receipt; refusal restores the whole cohort.
 */
HotstringsExtensionScopeApply(ExtensionId, Enabled, Options := unset) {
	if !IsSet(Options)
		Options := Map()
	RootsFn := Options.Get("roots", _HotstringExtensions_CurrentRoots)
	Operations() {
		global _LegacyTopCategoryMap
		Inventory := _HotstringsCategoryScopeInventory(_LegacyTopCategoryMap)
		NativeIds := Map(), ExtensionGroups := Map(), Targets := [], Bound := []
		for Id in Inventory
			NativeIds[StrLower(StrReplace(Id, "_"))] := Id
		OwnedPack := false
		for Pack in HotstringExtensions_ScanReadable(RootsFn.Call(), &Failures) {
			if Pack.id != ExtensionId
				continue
			if OwnedPack
				throw Error("Extension ownership is ambiguous.")
			OwnedPack := true
			for PackFile in Pack.toml_files {
				if Inventory.Has(PackFile.category)
					throw Error("Extension category ownership is ambiguous.")
				Inventory[PackFile.category] := [], ExtensionGroups[PackFile.category] := PackFile.category
				Targets.Push(PackFile.category)
				for Section in PackFile.sections
					Inventory[PackFile.category].Push(Section["name"])
			}
			for PackFile in (Pack.HasOwnProp("bound_files") ? Pack.bound_files : []) {
				Binding := PackFile.binding
				Key := StrLower(StrReplace(Binding["category"], "_"))
				if !NativeIds.Has(Key)
					throw Error("An extension binding has no native category owner.")
				Id := NativeIds[Key]
				if Binding.Has("sections") {
					for Section in Binding["sections"]
						Bound.Push(Map("group", Id, "section", Section))
				} else {
					Targets.Push(Id)
				}
			}
		}
		if !OwnedPack
			throw Error(HotstringExtensions_Refusal(Failures, "ext:" . ExtensionId . ":",
				"The extension no longer owns this selection."))
		Choices := HotstringsCategoryScopePlan(Inventory, Targets, Enabled, &Reason, Bound)
		if !(Choices is Array)
			throw Error(HotstringExtensions_Refusal(Failures, "ext:" . ExtensionId . ":",
				"Extension selection refused: " . Reason))
		return _HotstringsScopeChoiceOperations(Choices, ExtensionGroups)
	}
	return ConfigScopeCommitOperations("hotstrings", Enabled ? "enable_all" : "disable_all", Operations, Options)
}

; Catalogue identity comes from the same owners as the settings window and L4.
; It holds the packs a start would load: one that cannot be read, or whose built-in
; section another pack already supplies, runs nowhere, so listing it refused the
; whole scope; left out, its stored choices stay.
_HotstringsScopeCatalogue() {
	Entries := []
	for Entry in _HCW_BuildCategoryList(false) {
		if !Entry.IsExtension
			Entries.Push(Entry)
	}
	Packs := HotstringExtensions_ScanReadable(_HotstringExtensions_CurrentRoots())
	_HotstringExtensions_AcceptOwners(Packs)
	for Pack in Packs {
		for PackFile in Pack.toml_files {
			Entries.Push({ Key: PackFile.category, Path: PackFile.path, IsPersonal: false,
				IsExtension: true, ExtId: Pack.id })
		}
	}
	return Entries
}

; Every hotstring category gate the boot seeds (HotstringsSeedLanguageCategoryGates):
; the menu's native groups, then the language packs. A native group without a
; static manifest row is a dynamic identity the restore writes only when listed
; here; the language packs alone were, so « Réduction des distances » of the
; French plus-layer hotstrings (category_enabled.french_distancesreduction) kept
; its gate off after « Restaurer les valeurs conseillées » (hotstrings-restore-ticks).
; A gate the manifest declares as a static row is planned from that row.
_HotstringsScopeCategoryGatePaths() {
	Paths := []
	Groups := MenuManifest_LoadHotstringGroups(), CategoryGroups := _MG_LoadSubCategories()
	for Categories in [Groups.standard, Groups.ergopti] {
		for Category in Categories {
			Path := "category_enabled." . CategoryGroups[Category]
			if !ManifestFindEntryByPath(Path)
				Paths.Push(Path)
		}
	}
	for Pack in HotstringsLanguageCategories() {
		for Category in Pack["categories"]
			Paths.Push("category_enabled." . Category["v2"])
	}
	return Paths
}

; A fresh reader avoids letting a previous preview's cache define reset scope.
_HotstringsScopeSections(Entry) {
	return _HCW_GetSections(Entry, FSReadUtf8Exact)
}

; Resolve both sides of source identity without changing admitted write paths.
_HotstringsScopeSourceKey(Path) {
	Loop Files, Path
		return StrLower(A_LoopFileFullPath)
	; Missing files have no sections; preserve their lexical identity.
	return _ConfigWriteLeaseKey(Path)
}


/** Resolves the section's declared delay, source metadata and the base, excluding user overrides. */
_HotstringsScopeInheritedDelay(Category, Section) {
	; The section's own declaration comes first, as in HotstringsResolve.
	Declared := HotstringsSectionDeclaredDelay(StrLower(Category), FoldAsciiLower(Section))
	if Declared != ""
		return Declared
	Config := ParseTomlGroupConfig(Category)
	if Config.Sections.Has(Section) && Config.Sections[Section].Delay != ""
		return Config.Sections[Section].Delay
	return Config.Delay != "" ? Config.Delay : HotstringsBaseDelay()
}

/**
 * The leaves of the override file one category or section can hold: the personal
 * fields, with the delay in its three spellings (current offset, unlimited flag
 * and the absolute one of earlier builds).
 */
_HotstringsScopeOverrideLeaves() {
	Leaves := []
	for Field in _PersonalTomlOverrideFields() {
		if Field == "delay" {
			Leaves.Push("delay", "delay_offset", "delay_unlimited")
			continue
		}
		Leaves.Push(Field)
	}
	return Leaves
}

/**
 * Owns additional files without introducing a second transaction coordinator.
 */
class HotstringsScopeFiles {
	__New(Options, Mode := "clear") {
		this.mode := Mode
		this.inherited := Options.Get("inherited_delay", _HotstringsScopeInheritedDelay)
		this.catalogue := Options.Get("catalogue", _HotstringsScopeCatalogue)
		this.sections := Options.Get("sections", _HotstringsScopeSections)
		this.gates := Options.Get("category_gate_paths", _HotstringsScopeCategoryGatePaths)
		this.overrides := Options.Has("override_path") ? Options["override_path"] : HotstringsConfigPath()
		this.personal := Options.Has("personal_path") ? Options["personal_path"] : PersonalTomlPath()
		this.personalKey := _HotstringsScopeSourceKey(this.personal)
		this.paths := [this.overrides]
		this.owned := Map(StrLower(this.overrides), this.overrides)
		for Entry in this.catalogue.Call() {
			if Entry.IsPersonal && !this.owned.Has(StrLower(Entry.Path)) {
				this.paths.Push(Entry.Path)
				this.owned[StrLower(Entry.Path)] := StrLower(Entry.Path)
			}
		}
	}

	; Rescan after lifecycle admission, including newly discovered source sections.
	Inventory() {
		this.entries := this.catalogue.Call()
		Paths := this.gates.Call()
		for Entry in this.entries {
			if Entry.IsPersonal {
				if !this.owned.Has(StrLower(Entry.Path))
					throw Error("The personal hotstring catalogue changed before admission.")
				if _HotstringsScopeSourceKey(Entry.Path) != this.personalKey
					continue
				for Section in this.sections.Call(Entry) {
					Paths.Push("hotstrings.personal." . Section.Name . ".enabled")
					Paths.Push("hotstrings.personal." . Section.Name . ".time_activation_seconds")
				}
			} else {
				if Entry.HasOwnProp("IsVirtual") && Entry.IsVirtual
					continue
				; Only extension packs live under hotstrings.groups/modules on Windows.
				; A native category is category_enabled.<group> and its sections are
				; static manifest paths; inventorying it here wrote the macOS/Linux
				; spelling into config.toml, where the loader ignores it as unused.
				if !Entry.IsExtension
					continue
				Paths.Push("hotstrings.groups." . Entry.Key)
				for Section in this.sections.Call(Entry)
					Paths.Push("hotstrings.modules." . Entry.Key . "." . Section.Name)
			}
		}
		return Paths
	}

	Build() {
		RowsByPath := Map(this.overrides, [])
		for Item in _HCW_BuildResetAllPlan(this.entries, this.sections) {
			if Item.Kind == "personal" {
				; A restore leaves the user's own files as they are; only a clear
				; resets their delay, colour, priority and tooltip. The owned file
				; still gets its (unchanged) candidate, as the coordinator expects.
				if !RowsByPath.Has(Item.Path)
					RowsByPath[Item.Path] := []
				if this.mode == "recommended"
					continue
				Section := Item.Sec == "" ? "_meta" : "_meta.sections." . Item.Sec
				RowsByPath[Item.Path].Push({ Section: Section, Key: Item.Field, Delete: 1 })
			} else {
				Section := Item.Category . (Item.Sec == "" ? "" : "." . Item.Sec)
				for Field in _HotstringsScopeOverrideLeaves()
					RowsByPath[this.overrides].Push({ Section: Section, Key: Field, Delete: 1 })
			}
		}
		Groups := []
		for Entry in this.entries {
			if Entry.IsPersonal || Entry.IsExtension
				continue
			Sections := []
			for Section in this.sections.Call(Entry)
				Sections.Push(Section.Name)
			Groups.Push(Map("id", Entry.Key, "sections", Sections, "bundled", true))
		}
		for Recommendation in HotstringsScopeDelayRecommendations(this.mode,
				ManifestFeatures(), Groups, this.inherited) {
			Section := Recommendation["group"] . "." . Recommendation["section"]
			; Replace the existing deletion in place, so no duplicate writer row can
			; discard the measured recommendation during transaction preparation.
			Found := false
			for Index, Row in RowsByPath[this.overrides] {
				if Row.Section == Section && Row.Key == "delay_offset" {
					; The file stores delays as offsets of the base expansion delay.
					RowsByPath[this.overrides][Index] := { Section: Section, Key: "delay_offset",
						Value: Float(Round(Recommendation["seconds"] - HotstringsBaseDelay(), HOTSTRINGS_DELAY_DECIMALS)) }
					Found := true
					break
				}
			}
			if !Found
				throw Error("A recommended hotstring delay has no owned reset row.")
		}
		for Category in ["_global", "dynamichotstrings"] {
			for Field in _HotstringsScopeOverrideLeaves()
				RowsByPath[this.overrides].Push({ Section: Category, Key: Field, Delete: 1 })
		}
		; Read after admission, independently of the live engine and UI caches.
		DelimiterSourcePresent := FSStrictExists(this.overrides)
		DelimiterSource := DelimiterSourcePresent ? FSReadUtf8Exact(this.overrides) : ""
		if !(DelimiterSource is String)
			throw Error("The admitted hotstring override source is unreadable.")
		Candidates := []
		for Path, Rows in RowsByPath {
			; Several TOML sources may share an extension override category.
			Unique := [], Seen := Map()
			for Row in Rows {
				Identity := Row.Section . "`n" . Row.Key
				if !Seen.Has(Identity) {
					Seen[Identity] := Identity
					Unique.Push(Row)
				}
			}
			if Path == this.overrides {
				Image := TOML_BuildUpdatedContent(Path, Unique)
				if Image.Get("status", "") == "ok"
						&& (Image["source_present"] != DelimiterSourcePresent
						|| !(Image["source_content"] == DelimiterSource))
					throw Error("The admitted hotstring override source changed during planning.")
			} else {
				Present := FSStrictExists(Path)
				Original := Present ? FSReadUtf8Exact(Path) : ""
				Content := Original
				for Row in Unique {
					Section := Row.Section == "_meta" ? "" : SubStr(Row.Section, StrLen("_meta.sections.") + 1)
					Content := _HCW_BuildTomlMetaPatch(Section, Row.Key, "", Content)
				}
				Image := Map("status", "ok", "kind", "rendered", "source_present", Present,
					"source_content", Original, "content", Content)
			}
			Candidates.Push({ path: Path, image: Image })
		}
		return Candidates
	}
}
