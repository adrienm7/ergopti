; hotstrings/ui/menu/hotstrings.ahk

; ==============================================================================
; MODULE: Tray Menu / Hotstrings Submenu
; DESCRIPTION:
; Builds the Hotstrings category: grand-total counting, magic-key / repeat-key config, per-category delays, word expanders, delimiter editor, standard / dynamic / Ergopti / personal / extension sub-trees and their caches.
;
; Split out of menu/ui/tray_menu.ahk (the module split). tray_menu.ahk remains the module
; index: it declares the shared menu globals and #Include-s this file. Every
; function here is hoisted into the global namespace, so load order across the
; menu/*.ahk files is irrelevant.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\..\core\text\engine\number.ahk
#Include %A_LineFile%\..\..\..\..\core\lifecycle\engine\value_check.ahk
#Include %A_LineFile%\..\..\..\..\core\ui\engine\font_scale.ahk




global _HS_GrandTotalCache := -1
global _HS_GrandTotalReadOwner := 0

; The hotstrings_menu scope rows, bound to the compensated scope owner.
_HS_ScopeCommands(Options := unset) {
	OwnedOptions := IsSet(Options) ? Options : Map()
	return Map(
		MenuCommand.SCOPE_RESTORE, (*) => HotstringsScopeApply("recommended", OwnedOptions),
		MenuCommand.SCOPE_CLEAR, (*) => HotstringsScopeApply("clear", OwnedOptions))
}

; Compute the grand total count used in the tray menu title label.
; Sums enabled standard, ergopti, dynamic, personal and extension entries.
_HS_ComputeGrandTotal() {
	global Features, HotstringCategoriesStd, HotstringCategoriesErgopti
	global ScriptInformation, _HS_GrandTotalCache, _HS_GrandTotalReadOwner, _HotstringExtensionPacks
	PreviousCritical := Critical("On")
	try {
		if (_HS_GrandTotalCache != -1)
			return _HS_GrandTotalCache
		; A nested calculation or invalidation revokes this exact publication.
		ReadOwner := {}, _HS_GrandTotalReadOwner := ReadOwner
	} finally Critical(PreviousCritical)
	try {
		; Count only ACTIVE hotstrings: sum each category's enabled-section count,
		; then zero the whole total when the Hotstrings master gate is off — a
		; disabled menu shows 0, never the full "what would reactivate" count.
		Total := 0
		for _, Cat in HotstringCategoriesStd
			Total += _CountEnabledForCategory(Cat)
		for _, Cat in HotstringCategoriesErgopti
			Total += _CountEnabledForCategory(Cat)
		for _, Pack in HotstringsLanguageCategories() {
			for _, LangCat in Pack["categories"]
				Total += _CountEnabledForCategory(LangCat["v1"])
		}
		if Features.Has("hotstrings") and Features["hotstrings"].Has("dynamic") {
			for DKey, DCfg in Features["hotstrings"]["dynamic"] {
				if (IsObject(DCfg) and DCfg.Has("enabled") and DCfg["enabled"])
					Total += CountDynamicSection(DKey)
			}
		}
		; ── Personal hotstrings (standard file + extensions)
		PersonalActiveCount := 0
		PersonalPath := IsSet(ScriptInformation) ? ScriptInformation.Get("PersonalTomlPath", "") : ""
		if (PersonalPath != "" and FileExist(PersonalPath)) {
			PersonalTomlData := ReadPersonalToml()
			for _, SecName2 in PersonalTomlData["sections_order"] {
				if (SecName2 == "-" or !PersonalTomlData["sections"].Has(SecName2))
					continue
				PV2Id    := StrLower(SecName2)
				PEnabled := Features["hotstrings"].Has("personal")
					and Features["hotstrings"]["personal"].Has(PV2Id)
					and (Features["hotstrings"]["personal"][PV2Id] is Map) and Features["hotstrings"]["personal"][PV2Id].Has("enabled") and Features["hotstrings"]["personal"][PV2Id]["enabled"]
				if PEnabled
					PersonalActiveCount += PersonalTomlData["sections"][SecName2]["entries"].Length
			}
		}
		Total += PersonalActiveCount
		Total += PersonalFileControls.ActiveCount()
		Total += HotstringExtensions_Count(Features, _HotstringExtensionPacks, IsCategoryGated("Hotstrings"))
		GrandTotal := _HS_GatedCount(IsCategoryGated("Hotstrings"), Total)
		PreviousCritical := Critical("On")
		try {
			if _HS_GrandTotalReadOwner == ReadOwner
				_HS_GrandTotalCache := GrandTotal
		} finally Critical(PreviousCritical)
		return GrandTotal
	} finally {
		PreviousCritical := Critical("On")
		try {
			if _HS_GrandTotalReadOwner == ReadOwner
				_HS_GrandTotalReadOwner := 0
		} finally Critical(PreviousCritical)
	}
}

; Invalidates hotstring-related caches, including an uncached calculation.
_HS_InvalidateCaches() {
	global _HS_GrandTotalCache, _HS_GrandTotalReadOwner, _TomlCountCache
	PreviousCritical := Critical("On")
	try {
		_HS_GrandTotalReadOwner := 0
		_HS_GrandTotalCache := -1
		_TomlCountCache := Map()
	} finally Critical(PreviousCritical)
}

; Dynamic handler: magic key config entry (prefix + current char + editor).
; List provider: the magic-key row. `type = "list"` since 2026-08-07, so this
; returns row DATA and the renderer builds the item — the row was built three
; times before that, once per driver, from a declaration that named only the slot.
_HS_MagicKeyRows() {
	Root := _MR_GetManifestRoot()
	Frame := Root is Map ? Root.Get("hotstrings_magic_trigger_frame", false) : false
	if !(Frame is Array) || Frame.Length != 3
		return []
	Snapshot := []
	for Row in Frame {
		if !(Row is Map)
			return []
		Fields := Map()
		for Key, Value in Row {
			if IsObject(Value) && !(Value is Array)
				return []
			Fields[Key] := Value is Array ? [Value, Value.Clone()] : Value
		}
		Snapshot.Push([Row, Fields])
	}
	Rows := MenuRenderer_TemplateRows("hotstrings_magic_trigger_frame", Map("magic_key_change", MagicKeyEditor),
		Map("magic_key_value", () => MagicKeyShown(ScriptInformation["MagicKey"]), "magic_key_ready", () => true), Map())
	if !(Rows is Array) || _MR_GetManifestRoot() != Root || Root.Get("hotstrings_magic_trigger_frame", false) != Frame
		return []
	if Frame.Length != Snapshot.Length
		return []
	for Index, Saved in Snapshot {
		Row := Frame[Index]
		if Row != Saved[1] || Row.Count != Saved[2].Count
			return []
		for Key, Value in Saved[2] {
			if !Row.Has(Key)
				return []
			Current := Row[Key]
			if Value is Array {
				if Current != Value[1] || Current.Length != Value[2].Length
					return []
				for Slot, Item in Value[2]
					if Current[Slot] !== Item
						return []
			} else if Type(Current) != Type(Value) || Current !== Value
				return []
		}
	}
	return Rows
}

; Dynamic handler: whole-tree bulk actions (force every hotstring section on/off).
; Rendered inside the "⚙️ Paramètres hotstrings" group, just after its separator.

; Validate the complete canonical caption map before constructing value rows.
; Native prompts keep their existing titles; the map owns displayed fixed captions.
_HS_ParameterDelayCaptions() {
	Root := _MR_GetManifestRoot()
	Captions := Root is Map ? Root.Get("hotstrings_delay_captions", false) : false
	Keys := ["default", ConfigLeaf.MAGIC_KEY, "autocorrection", "ai_acceptance", "autocompletion"]
	if !(Captions is Map) || Captions.Count != Keys.Length
		return false
	Declared := Map()
	Declared.CaseSense := "On"
	for Key in Keys
		Declared[Key] := true
	for Field in Captions
		if !Declared.Has(Field)
			return false
	for Key in Keys {
		if !Captions.Has(Key) || Type(Captions[Key]) != "String" || Captions[Key] == ""
			return false
	}
	return Captions
}

; Dynamic handler: delays & colours sub-menu. Mirrors the Hammerspoon "delays"
; submenu — the per-category config window, then quick-access per-delay items
; grouped by a separator, exactly like the HS make_delay_item rows: the base
; default expansion delay, then the ★ magic-key and autocorrection per-category
; delays (settable straight from the menu, not only buried in the config window).
; `list` since 2026-08-07: the row itself is the renderer's, and the submenu
; hanging off it stays a native Menu this function owns and hands over — the same
; `submenu` shape the category blocks use while their trees are still built here.
_HS_DelaysColorsRows(OpenConfigFn := OpenHotstringsConfigWindow) {
	global UI_LLM_TIMEOUT_SEC, DYN_HOTSTRINGS_DEFAULT_DELAY
	; Nested row DATA since 2026-08-07. This was a native Menu handed over in
	; `submenu`, so the whole submenu was assembled here; none of these rows
	; mutates the live menu — each opens a prompt and the tray rebuilds after —
	; so nothing held them back.
	Captions := _HS_ParameterDelayCaptions()
	if !(Captions is Map)
		return []
	Providers := Map(
		"parameter_delay_config", (*) => [MenuRenderer_CommandRow("hotstrings_delays_menu", MenuCommand.HOTSTRINGS_CONFIG_WINDOW,
			Map(MenuCommand.HOTSTRINGS_CONFIG_WINDOW, (*) => OpenConfigFn.Call()), Map("hotstrings_config_ready", (*) => true))],
		"parameter_delay_default", (*) => [Map("label", _HS_DefaultDelayLabel(Captions["default"]), "action", (*) => _HS_PromptDefaultDelay())],
		"parameter_delay_magic_key", (*) => [Map("label", _HS_CategoryDelayLabel("magickey", Captions[ConfigLeaf.MAGIC_KEY]),
			"action", (*) => _HS_PromptCategoryDelay("magickey", "menu.hotstrings.delay_magic_key"))],
		"parameter_delay_autocorrection", (*) => [Map("label", _HS_CategoryDelayLabel("autocorrection", Captions["autocorrection"]),
			"action", (*) => _HS_PromptCategoryDelay("autocorrection", "menu.hotstrings.delay_autocorrection"))],
		"parameter_delay_ai_acceptance", (*) => [Map("label", _HS_CategoryDelayLabel("llm_prediction", Captions["ai_acceptance"], UI_LLM_TIMEOUT_SEC),
			"action", (*) => _HS_PromptCategoryDelay("llm_prediction", "menu.hotstrings.tooltip_ai_acceptance", UI_LLM_TIMEOUT_SEC))],
		"parameter_delay_autocompletion", (*) => [Map("label", _HS_CategoryDelayLabel("dynamichotstrings", Captions["autocompletion"], DYN_HOTSTRINGS_DEFAULT_DELAY),
			"action", (*) => _HS_PromptCategoryDelay("dynamichotstrings", "menu.hotstrings.tooltip_autocompletion", DYN_HOTSTRINGS_DEFAULT_DELAY))])
	Sub := MenuRenderer_TemplateRows("hotstrings_delays_frame", Map(), Map(), Providers)
	if !(Sub is Array)
		return []
	Rows := MenuRenderer_TemplateRows("hotstrings_delays_parent", Map(),
		Map("parameter_parent_ready", (*) => true), Map("parameter_delays_children", Sub))
	return Rows is Array ? Rows : []
}

; Dynamic handler: the preview-bubble switches sub-menu, the same six rows in
; the same order as macOS and Linux (star, autocorrect, AI, then the tint and the
; category glyphs after a separator, then the screen-reader notices after another). Each row is declared once in the shared manifest; this driver
; supplies the toggle and the state behind the tick. The switches stay
; configurable while the driver is paused, as on the other two.
; @param Toggle {Func} Optional seam called with the switch key.
; @returns {Array} The provider rows, [] when a declaration was refused.
_HS_PreviewBubbleRows(Toggle := ToggleHotstringsPreviewSwitch) {
	Commands := Map()
	Getters := Map(
		"preview_magic_ready", (*) => true,
		"preview_presence_ready", (*) => true,
		"preview_colored_ready", (*) => true,
		"preview_glyphs_ready", (*) => true,
		"preview_announce_ready", (*) => true)
	for Key in HSE_PreviewSwitchKeys() {
		Commands[Key] := ((SwitchKey, *) => Toggle.Call(SwitchKey)).Bind(Key)
		Getters["hotstrings." . Key] := ((SwitchKey, *) => HSE_PreviewSwitchCurrent(SwitchKey)).Bind(Key)
	}
	Magic := MenuRenderer_CheckRow("preview_magic_control", ConfigLeaf.PREVIEW_STAR_ENABLED, Commands, Getters)
	Colored := MenuRenderer_CheckRow("preview_colored_control", ConfigLeaf.PREVIEW_COLORED_TOOLTIPS, Commands, Getters)
	Glyphs := MenuRenderer_CheckRow("preview_glyphs_control", ConfigLeaf.PREVIEW_CATEGORY_GLYPHS, Commands, Getters)
	Announce := MenuRenderer_CheckRow("preview_announcements_control", ConfigLeaf.PREVIEW_ANNOUNCEMENTS, Commands, Getters)
	if !(Magic is Map) || !(Colored is Map) || !(Glyphs is Map) || !(Announce is Map)
		return []
	Presence := []
	Declarations := _MR_GetManifestRoot().Get("preview_presence_controls", false)
	if !(Declarations is Array)
		return []
	for Declaration in Declarations {
		Row := MenuRenderer_CheckRow("preview_presence_controls", Declaration["id"], Commands, Getters)
		if !(Row is Map)
			return []
		Presence.Push(Row)
	}
	Sub := MenuRenderer_TemplateRows("hotstrings_preview_frame", Map(), Map(), Map(
		"parameter_preview_magic", (*) => [Magic],
		"parameter_preview_presence", (*) => Presence,
		"parameter_preview_colored", (*) => [Colored],
		"parameter_preview_glyphs", (*) => [Glyphs],
		"parameter_preview_announcements", (*) => [Announce]))
	if !(Sub is Array)
		return []
	Rows := MenuRenderer_TemplateRows("hotstrings_preview_parent", Map(),
		Map("parameter_parent_ready", (*) => true), Map("parameter_preview_children", Sub))
	return Rows is Array ? Rows : []
}

; Label for the "default expansion delay" item: "Default : <ms>[ (default)]". It
; shows the base expansion delay (hotstrings.expansion_delay); the "(default)"
; marker shows while that is still the shared default.
_HS_DefaultDelayLabel(CaptionKey := "menu.hotstrings.tooltip_default") {
	global GLOBAL_DEFAULT_DELAY
	Seconds   := HotstringsBaseDelay()
	Ms        := Round(Seconds * 1000)
	Display   := (Ms == 0) ? t("menu.hotstrings.infinite") : (Ms . " ms")
	; menu.settings.default_indicator already carries a leading space.
	return LabelValue(t(CaptionKey), Display) . (Seconds == GLOBAL_DEFAULT_DELAY ? t("menu.settings.default_indicator") : "")
}

; Prompt for and persist the base expansion delay (entered in ms), mirroring the
; Hammerspoon make_delay_item prompt. It is the hotstrings.expansion_delay leaf of
; config.toml, which every category and section without a delay of its own
; waits, and which the delay overrides are offsets of.
_HS_PromptDefaultDelay() {
	CurMs     := Round(HotstringsBaseDelay() * 1000)
	IB := Ui_InputBox(t("menu.hotstrings.delay_prompt"), t("menu.hotstrings.tooltip_default"), "w340 h140", CurMs)
	if (IB.Result != "OK") {
		return
	}
	; The shared value schema owns the accepted range and its localized refusal.
	; A blank answer resets the setting to its default (PCK-13).
	Typed := ValueCheckParseEntry(ValueCheckEntryFor(ConfigKey.HOTSTRINGS_EXPANSION_DELAY), IB.Value,
		ManifestDefaultFor(ConfigKey.HOTSTRINGS_EXPANSION_DELAY))
	if !Typed["ok"] {
		ValueCheckShowRefusal(ConfigKey.HOTSTRINGS_EXPANSION_DELAY, Typed, IB.Value)
		return
	}
	return _HS_CommitBaseDelay(Typed["value"])
}

; Label for a per-category default-delay item ("<name> : <ms>[ (default)]").
; Reads the EFFECTIVE delay via HotstringsResolve so it reflects the category's
; TOML [_meta] delay and any user override — the same value the config window
; shows — and marks "(default)" when the user has set no override of their own.
_HS_CategoryDelayLabel(Cat, I18nKey, DefaultSec := "") {
	R       := HotstringsResolve(Cat, "")
	; Categories with no TOML [_meta] delay (llm_prediction, dynamichotstrings)
	; pass an explicit DefaultSec; the TOML-backed ones (magickey, autocorrection)
	; leave it blank and use the resolved category default directly.
	Sec     := R.HasOverride ? R.Delay : ((DefaultSec != "") ? DefaultSec : R.Delay)
	Ms      := Round(Sec * 1000)
	Display := (Ms == 0) ? t("menu.hotstrings.infinite") : (Ms . " ms")
	; menu.settings.default_indicator already carries a leading space.
	return LabelValue(t(I18nKey), Display) . (R.HasOverride ? "" : t("menu.settings.default_indicator"))
}

; Prompt for and persist a per-category default expansion delay (entered in ms),
; reusing HotstringsSetOverride so the value lands in the same user-override store
; the config window writes to — both UIs therefore stay in sync.
_HS_PromptCategoryDelay(Cat, I18nKey, DefaultSec := "") {
	R     := HotstringsResolve(Cat, "")
	Sec   := R.HasOverride ? R.Delay : ((DefaultSec != "") ? DefaultSec : R.Delay)
	CurMs := Round(Sec * 1000)
	IB := Ui_InputBox(t("menu.hotstrings.delay_prompt"), t(I18nKey), "w340 h140", CurMs)
	if (IB.Result != "OK") {
		return
	}
	return _HS_CategoryDelayAnswer(Cat, IB.Value)
}

; Applies a category delay typed in its prompt. A blank answer removes the
; category's own delay, so the inherited delay applies again (maintainer
; decision of 22 November 2026, PCK-13 for overrides); an out-of-range or
; unreadable answer is refused with the shared message.
_HS_CategoryDelayAnswer(Cat, Text, SetterFn := 0, ClearFn := 0, RebuildFn := 0) {
	Typed := ValueCheckParseEntry(ValueCheckEntryFor("hotstrings_config.*.delay"), Text, ValueCheckInherit())
	if !Typed["ok"] {
		ValueCheckShowRefusal("hotstrings_config.*.delay", Typed, Text)
		return false
	}
	if Typed.Has("inherit")
		return _HS_ClearDelayOverride(Cat, ClearFn, RebuildFn)
	return _HS_CommitDelayOverride(Cat, Typed["value"], SetterFn, RebuildFn)
}

; Removes a category's own delay, then re-registers the hotstrings live, as
; _HS_CommitDelayOverride does for a new one.
_HS_ClearDelayOverride(Cat, ClearFn := 0, RebuildFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _HS_ClearDelayOverride(Cat, ClearFn, RebuildFn)
		finally Critical(InheritedCritical)
	}
	try Committed := HasMethod(ClearFn, "Call")
		? ClearFn.Call(Cat, "", "delay")
		: HotstringsClearOverride(Cat, "", "delay")
	catch as Err {
		try LoggerError("HotstringsMenu",
			"Failed to remove the '{1}' delay override: {2}.", Cat, Err.Message)
		return false
	}
	if !(Committed is Integer) || Committed != 1
		return false
	return _HS_RebuildAfterDelayChange("the '" . Cat . "' delay override", RebuildFn)
}

; Persist the base expansion delay, then re-register the hotstrings live: their
; delays are baked into specs at registration. Same ordering and seams as
; _HS_CommitDelayOverride.
_HS_CommitBaseDelay(Value, SetterFn := 0, RebuildFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _HS_CommitBaseDelay(Value, SetterFn, RebuildFn)
		finally Critical(InheritedCritical)
	}
	try Committed := HasMethod(SetterFn, "Call")
		? SetterFn.Call(Value)
		: HotstringsSetBaseDelay(Value)
	catch as Err {
		try LoggerError("HotstringsMenu",
			"Failed to persist the base expansion delay: {1}.", Err.Message)
		return false
	}
	if !(Committed is Integer) || Committed != 1
		return false
	return _HS_RebuildAfterDelayChange("the base expansion delay", RebuildFn)
}

; Persist first and rebuild only after a strict successful result. The injected
; seams keep the menu's failure ordering behaviour-testable without opening an
; InputBox or registering real hotstrings.
_HS_CommitDelayOverride(Cat, Value, SetterFn := 0, RebuildFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		; Persistence and live hotstring registration may call filesystem/native
		; adapters. Keep the complete menu action interruptible.
		Critical("Off")
		try return _HS_CommitDelayOverride(Cat, Value, SetterFn, RebuildFn)
		finally Critical(InheritedCritical)
	}
	try Committed := HasMethod(SetterFn, "Call")
		? SetterFn.Call(Cat, "", "delay", Value)
		: HotstringsSetOverride(Cat, "", "delay", Value)
	catch as Err {
		try LoggerError("HotstringsMenu",
			"Failed to persist the '{1}' delay override: {2}.", Cat, Err.Message)
		return false
	}
	if !(Committed is Integer) || Committed != 1
		return false

	; Delays are baked into specs at registration time, so the durable value must
	; be re-registered live. A refused writer must never rebuild from stale RAM.
	return _HS_RebuildAfterDelayChange("the '" . Cat . "' delay override", RebuildFn)
}

; Re-registers the hotstrings after a persisted delay change.
; @param {String} What Names the change in the log.
; @param RebuildFn Optional seam standing for RebuildHotstringsLive.
_HS_RebuildAfterDelayChange(What, RebuildFn := 0) {
	try {
		if HasMethod(RebuildFn, "Call")
			Rebuilt := RebuildFn.Call()
		else
			Rebuilt := RebuildHotstringsLive()
	} catch as Err {
		try LoggerError("HotstringsMenu",
			"Delay change of {1} was persisted but live rebuild failed: {2}.",
			What, Err.Message)
		return false
	}
	if !(Rebuilt is Integer) || Rebuilt != 1 {
		try LoggerError("HotstringsMenu",
			"Delay change of {1} was persisted but live rebuild was refused.",
			What)
		return false
	}
	return true
}

; List provider: the word-expanders sub-menu, as ROWS.
;
; Returns data rather than a Menu so the shared renderer materialises every row.
; The three drivers each rebuilt this submenu with the same logic and their own
; row API; the manifest declares it `type = "list"` now and each one answers with
; the same {label, action, checked, items} shape.
_HS_WordExpanderRows(Commands := unset) {
	global HSE_Terminators, _HotstringsTerminatorRecords
	Defs := HSE_Terminators.all()
	Owner := _HotstringsTerminatorRecords

	Rows := []
	ConsumeRows := []

	; ── Built-in catalogue entries, in catalogue order ───────────────────────
	for _, D in Defs {
		if (D.Has("type") and D["type"] == "separator") {
			Boundary := MenuRenderer_TemplateRows("hotstrings_parameter_boundary", Map(), Map(), Map())
			if !(Boundary is Array)
				return []
			for Row in Boundary
				Rows.Push(Row)
			continue
		}
		Key := D["key"]
		; The state of the entry: its config.toml leaves over the catalogue default.
		State := (Owner is Object && Owner.Builtin.Has(Key)) ? Owner.Builtin[Key]
			: { Enabled: !!D["default_enabled"], Consume: !!D["consume"] }
		; The catalogue carries a locale key, never display text: resolving it
		; here, at render time, follows a language switch without a restart.
		Lbl   := t(D["label_key"])
		; A consumed delimiter is swallowed by the expansion, an unconsumed one is
		; typed after it. The difference shows only in the output, so the row has
		; to say which it is.
		if State.Consume
			Lbl .= " " . t("menu.hotstrings.consumed_suffix")
		Rows.Push(MenuRowEntry_Switch(Map(
			"label",   Lbl,
			"action",  ((EntryKey, EntryLabel) => (*) => _HS_DelimToggleEntry(EntryKey, 0, 0, EntryLabel))(Key, Lbl),
			"checked", State.Enabled ? true : false), Key))
		ConsumeRows.Push(Map(
			"label",   t(D["label_key"]),
			"action",  ((EntryKey, EntryLabel) => (*) => _HS_DelimToggleConsume(EntryKey, EntryLabel))(Key, t(D["label_key"])),
			"checked", State.Consume ? true : false))
	}
	CatalogueRows := Rows
	Rows := []

	; ── Custom delimiters: the user's own, kept as records in config.toml. ──
	if _HotstringsTerminatorRecords is Object {
		for Record in _HotstringsTerminatorRecords.Records {
			Admission := HotstringsTerminatorRecordCapture(Record)
			Rows.Push(Map("label", Record.Label
				. (Record.Consume ? " " . t("menu.hotstrings.consumed_suffix") : ""),
				"checked", Record.Enabled,
				"items", [Map("label", Record.Label, "checked", Record.Enabled,
					"action", ((Captured, Enabled, Label) => (*) => _HS_DelimRecordRowClick(Captured, !Enabled, Label))(
						Admission, Record.Enabled, Record.Label)),
					MenuRenderer_CommandRow("word_expander_custom_menu", MenuCommand.WORD_EXPANDER_DELETE,
					Map(MenuCommand.WORD_EXPANDER_DELETE, ((Captured) => (*) => _HS_DelimRemoveRecord(Captured))(Admission)),
					Map("word_expanders_ready", (*) => true))]))
		}
	}

	Rows.Push(MenuRenderer_CommandRow("word_expander_custom_menu", MenuCommand.WORD_EXPANDER_ADD,
		Map(MenuCommand.WORD_EXPANDER_ADD, (*) => _HS_DelimAddCustom()),
		Map("word_expanders_ready", (*) => true)))

	Entries := MenuRenderer_TemplateRows("hotstrings_word_expander_frame", Map(), Map(),
		Map("parameter_catalogue_entries", (*) => CatalogueRows, "parameter_consume_children", ConsumeRows,
			"parameter_custom_entries", (*) => Rows))
	if !(Entries is Array)
		return []

	if !IsSet(Commands) {
		Commands := Map(
			MenuCommand.WORD_EXPANDERS_ENABLE_ALL, (*) => _HS_DelimSetAll(true),
			MenuCommand.WORD_EXPANDERS_DISABLE_ALL, (*) => _HS_DelimSetAll(false),
			MenuCommand.WORD_EXPANDERS_RESTORE, (*) => _HS_DelimReset())
	}
	; The delimiters are configuration: they run while suspended (EDD-1).
	Ready := (*) => true
	GuardedCommands := Map()
	for Id, Command in Commands
		GuardedCommands[Id] := _HS_WordExpanderCommand.Bind(Command, Ready)
	Submenu := MenuRenderer_TemplateRows("word_expanders_menu", GuardedCommands,
		Map("word_expanders_ready", Ready), Map("word_expander_entries", (*) => Entries))
	if !(Submenu is Array)
		return []
	Parents := MenuRenderer_TemplateRows("hotstrings_word_expander_parent", Map(),
		Map("parameter_parent_ready", (*) => true), Map("parameter_word_expander_children", Submenu))
	if !(Parents is Array)
		return []
	NativeSubmenu := MenuRenderer_Build("word_expanders_menu", "HotstringsParams", Map(), Map(),
		Map("word_expander_entries", (*) => Entries), GuardedCommands,
		Map("word_expanders_ready", Ready))
	Parents[1]["submenu"] := NativeSubmenu
	Parents[1].Delete("items")
	return Parents
}

; A native menu can outlive the pause state under which it was rendered. The
; same current-readiness owner draws the row and admits its delayed delivery.
_HS_WordExpanderCommand(Command, Ready, *) {
	if !Ready.Call()
		return false
	return Command.Call()
}

; Toggle a whole catalogue entry (all of its chars) on/off and persist. The state
; is a config.toml leaf written through the live writer: no reload.
; @param Label {String} The row's label: names the entry in the feature notice.
_HS_DelimToggleEntry(Key, WriterFn := 0, NotifyFn := 0, Label := "") {
	Notice := (Label != "") ? _HS_DelimEntryNotice.Bind(Key, Label, NotifyFn) : 0
	return _HS_DelimCommit(() => HotstringsTerminatorToggle(Key, WriterFn), NotifyFn, Notice)
}

; Switches whether the expansion swallows one built-in delimiter, the other half
; of its state: a click on its catalogue row switches it on or off.
; @param Label {String} The row's label: names the entry in the feature notice.
_HS_DelimToggleConsume(Key, Label, WriterFn := 0, NotifyFn := 0) {
	global _HotstringsTerminatorRecords
	Owner := _HotstringsTerminatorRecords
	if !(Owner is Object) || !Owner.Builtin.Has(Key)
		return false
	Next := Owner.Builtin[Key].Consume ? 0 : 1
	return _HS_DelimCommit(() => HotstringsTerminatorBuiltinCommit(Map(Key, Map("consume", Next)), WriterFn), NotifyFn,
		() => NotifyFeature(_HS_DelimNoticeLabel(Label . " " . t("menu.hotstrings.consumed_suffix")), Next, NotifyFn))
}

; Announces the state one built-in delimiter row reached.
_HS_DelimEntryNotice(Key, Label, NotifyFn) {
	global _HotstringsTerminatorRecords
	NotifyFeature(_HS_DelimNoticeLabel(Label), _HotstringsTerminatorRecords.Builtin[Key].Enabled ? true : false, NotifyFn)
}

; The feature name of one delimiter row in a notice.
_HS_DelimNoticeLabel(Label) {
	return StrReplace(t("notify.word_expander_prefix"), "%s", Label)
}

; Set every built-in catalogue entry on (true) or off (false), preserving the
; user's own delimiters (records).
_HS_DelimSetAll(Enable, WriterFn := 0, NotifyFn := 0) {
	return _HS_DelimCommit(() => HotstringsTerminatorSetAll(Enable, WriterFn), NotifyFn)
}

; Restore the shipped state and consumption of every built-in delimiter without
; deleting the user's own records.
_HS_DelimReset(WriterFn := 0, NotifyFn := 0) {
	return _HS_DelimCommit(() => HotstringsTerminatorRestoreBuiltin(WriterFn), NotifyFn)
}

; Execute one delimiter transaction and show the success notice only after
; strict durable success. A refused writer leaves the engine strings untouched
; and produces no misleading notification.
; @param NoticeFn {Func|Integer} Replaces the generic "saved" notice.
; @param RebuildFn {Func|Integer} Redraws the tray; the real one unless the caller
;   injected its notifier, which means it runs with no tray to redraw.
_HS_DelimCommit(CommitFn, NotifyFn := 0, NoticeFn := 0, RebuildFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _HS_DelimCommit(CommitFn, NotifyFn, NoticeFn, RebuildFn)
		finally Critical(InheritedCritical)
	}
	try Committed := CommitFn.Call()
	catch as Err {
		try LoggerError("HotstringsMenu",
			"Delimiter transaction raised before publication: {1}.", Err.Message)
		return false
	}
	if !(Committed is Integer) || Committed != 1
		return false

	try {
		if IsObject(NoticeFn) {
			NoticeFn.Call()
		} else {
			Message := t("hs_config.notify_delimiters_saved")
			if HasMethod(NotifyFn, "Call")
				NotifyFn.Call(Message, "", "Iconi Mute")
			else
				NotifierSend(Message, 0)
		}
	} catch as Err {
		; The durable mutation already succeeded; confine a notifier failure so a
		; tray callback cannot escape through AHK's menu dispatcher.
		try LoggerError("HotstringsMenu",
			"Delimiter settings were saved but the success notification failed: {1}.",
			Err.Message)
	}
	; No reload follows this write: the rows keep the ticks and the "consumed"
	; suffix they were drawn with until the tray is built again.
	try {
		if HasMethod(RebuildFn, "Call")
			RebuildFn.Call()
		else if !HasMethod(NotifyFn, "Call")
			RebuildTrayMenu()
	} catch as Err {
		try LoggerError("HotstringsMenu",
			"Delimiter settings were saved but the tray could not be redrawn: {1}.", Err.Message)
	}
	return true
}

; The open add-delimiter dialog, "" when none is open.
global _HS_DelimAddGui := ""

; Mini GUI: one-shot dialog to pick a delimiter character and its consume mode.
; Returns "" on cancel, or triggers the add immediately. It is an unowned
; window with its own taskbar entry: an owned window has none, so once another
; app covered it the dialog this thread waits on could not be reached again.
_HS_DelimAddCustom() {
	global _HS_DelimAddGui
	if IsObject(_HS_DelimAddGui) {
		; Requested again: bring the open dialog back instead of stacking a
		; second one over it.
		WMPresentWindow(_HS_DelimAddGui)
		return
	}
	G := Gui_Create("", t("dialog.hotstrings.new_delimiter_title"))
	Gui_SetFont(G, "s10", "Segoe UI")
	G.Add("Text", "xm y10 w300", t("dialog.hotstrings.new_delimiter_prompt"))
	EditCtrl := G.Add("Edit", "xm y+6 w60 Limit2")
	ChkCtrl  := G.Add("Checkbox", "xm y+10 w300", t("dialog.hotstrings.consume_checkbox"))
	G.Add("Text", "xm y+14 w300 h1 0x10")  ; horizontal rule
	BtnOK := G.Add("Button", "xm y+10 w80 Default", t("button.ok"))

	; Result holder — set by OK handler, read after WaitClose
	Result := { Char: "", Consume: false, OK: false }

	BtnOK.OnEvent("Click", (*) => _HS_DelimGuiSubmit(G, EditCtrl, ChkCtrl, Result))
	G.OnEvent("Close", (*) => G.Destroy())
	G.OnEvent("Escape", (*) => G.Destroy())

	; Read before Show: Show pumps messages, so the dialog can be answered before
	; this thread resumes, and a destroyed Gui has no Hwnd left to wait on.
	DialogHwnd := G.Hwnd
	G.Show("Center AutoSize")
	_HS_DelimAddGui := G
	; Block until the GUI is closed (OK or Cancel)
	try WinWaitClose("ahk_id " . DialogHwnd)
	finally _HS_DelimAddGui := ""

	if (!Result.OK or Result.Char == "") {
		return false
	}
	return _HS_DelimAddRecordCommit(Result.Char, Result.Consume)
}

; Called by the OK button of the add-delimiter GUI.
_HS_DelimGuiSubmit(G, EditCtrl, ChkCtrl, Result) {
	Ch := EditCtrl.Value
	if !HotstringsTerminatorRecordCharacter(Ch) {
		Ui_MsgBox(t("dialog.hotstrings.invalid_body"), t("dialog.hotstrings.invalid_title"), "Icon!")
		return
	}
	Result.Char    := Ch
	Result.Consume := (ChkCtrl.Value == 1)
	Result.OK      := true
	G.Destroy()
}

; Dynamic handler: standard hotstring categories.
_HS_CategoryRowsStandard() {
	global HotstringCategoriesStd, SubMenus, _V1CatToV2CatMap
	Rows := []
	IsGated := IsCategoryGated("Hotstrings")
	; Section header is rendered by the manifest (section_header type), so we
	; only add the actual category submenus here. The standard + dynamic grand
	; total is computed once by _HS_ComputeGrandTotal for the menu title —
	; summing it again here was dead work (the result was never read).
	for _, Category in HotstringCategoriesStd {
		if !SubMenus.Has(Category)
			continue
		; Count: enabled sections only, and 0 when the Hotstrings master or this
		; category's gate is off — the label shows active hotstrings, never the
		; full "what would reactivate" count.
		Total := _HS_GatedCount(IsGated and IsCategoryGated(Category), _CountEnabledForCategory(Category))
		Title := GetCategoryTitle(Category) . " (" . FmtCount(Total) . ")"
		; Checked while its gate is open and one of its hotstrings is active:
		; never « checked (0) » (maintainer, 2026-11-25); the gate itself is the
		; submenu's own switch.
		Rows.Push(MenuRowEntry_Mark(Map(
			"label",   Title,
			"checked", HS_FamilyChecked(IsCategoryGated(Category), Total),
			"submenu", SubMenus[Category]), _V1CatToV2CatMap.Get(Category, Category)))
	}
	return Rows
}

; Dynamic handler: dynamic hotstrings category.
_HS_CategoryRowsDynamic() {
	global SubMenus, Features
	Rows := []
	if !Features.Has("hotstrings") or !Features["hotstrings"].Has("dynamic")
		return Rows
	if !SubMenus.Has("DynamicHotstrings")
		return Rows
	IsGated := IsCategoryGated("Hotstrings")
	DynMenu := SubMenus["DynamicHotstrings"]
	DynEnabled := 0
	for DKey, DCfg in Features["hotstrings"]["dynamic"] {
		if (IsObject(DCfg) and DCfg.Has("enabled") and DCfg["enabled"])
			DynEnabled += CountDynamicSection(DKey)
	}
	; Active count only: 0 when the Hotstrings master is off (the DynamicHotstrings
	; sub-tree has no separate gate, so it follows the master directly).
	DynTotal := _HS_GatedCount(IsGated, DynEnabled)
	DynTitle := GetCategoryTitle("DynamicHotstrings") . " (" . FmtCount(DynTotal) . ")"
	; This function became a `list` provider when the five category blocks moved
	; onto the manifest, and half of it did not follow. It returned an EMPTY array
	; — so the dynamic-hotstrings row was missing from the menu entirely — and it
	; still called `M.Check(DynTitle)` on a menu object a provider is never handed.
	; That reference is an unset local, and it threw straight through
	; MenuRenderer_Build into the deferred tray build's catch, which meant the
	; WHOLE tray vanished, leaving only the submenus that add themselves. Latent
	; until a configuration satisfied the condition guarding it.
	;
	; Checked by the rule of every other category (HS_FamilyChecked): while one
	; of its hotstrings is active, never « checked (0) ». It was checked only
	; while every family was on, so « Hotstrings dynamiques (3) » with the dates
	; alone read unchecked beside a partly ticked « Autocorrection » that read
	; checked; macOS and Linux draw the shared rule (dynamic-family-check).
	Rows.Push(MenuRowEntry_Mark(Map(
		"label",   DynTitle,
		"checked", HS_FamilyChecked(IsGated, DynTotal),
		"submenu", DynMenu), "dynamic"))
	return Rows
}

; The rows of the bundled categories one extension binds whole (Ergopti's SFB
; reduction and rolls), then of the sections it binds inside a bundled category
; (Ergopti's repeat corrections in the magic key). They keep their historical
; ids, gates and SubMenus, so each row is built like a standard category's or
; section's, under the extension that supplies it (_HotstringBoundSources,
; committed at boot).
; @param {String} ExtensionId - Discovered pack id.
; @returns {Object} { rows: Array of menu rows, total: active hotstring count }.
_HS_BoundCategoryRows(ExtensionId) {
	global HotstringCategoriesStd, HotstringCategoriesErgopti, SubMenus, _HotstringBoundSources
	Result := { rows: [], total: 0 }
	if (_HotstringBoundSources.Count == 0)
		return Result
	IsGated := IsCategoryGated("Hotstrings")
	for _, Categories in [HotstringCategoriesStd, HotstringCategoriesErgopti] {
		for _, Category in Categories {
			Key := StrLower(StrReplace(Category, "_"))
			if !_HotstringBoundSources.Has(Key) || _HotstringBoundSources[Key]["extension"] != ExtensionId
					|| !SubMenus.Has(Category)
				continue
			; Count + checkmark: same rule as the standard categories — enabled
			; sections only, 0 when the master or this category's gate is off, and
			; never « checked (0) ».
			Total := _HS_GatedCount(IsGated and IsCategoryGated(Category), _CountEnabledForCategory(Category))
			Result.rows.Push(MenuRowEntry_Mark(Map(
				"label",   GetCategoryTitle(Category) . " (" . FmtCount(Total) . ")",
				"checked", HS_FamilyChecked(IsCategoryGated(Category), Total),
				"submenu", SubMenus[Category]), Key))
			Result.total += Total
		}
	}
	_HS_BoundSectionRows(ExtensionId, Result)
	return Result
}

; Appends one row per section the extension binds inside a bundled category,
; built from the section's manifest entry exactly as its category submenu did.
_HS_BoundSectionRows(ExtensionId, Result) {
	global HotstringCategoriesStd, HotstringCategoriesErgopti, _HotstringBoundSources, _LegacyTopCategoryMap
	IsGated := IsCategoryGated("Hotstrings")
	First := true
	for _, Categories in [HotstringCategoriesStd, HotstringCategoriesErgopti] {
		for _, Category in Categories {
			Key := StrLower(StrReplace(Category, "_"))
			if !_HotstringBoundSources.Has(Key) || !_LegacyTopCategoryMap.Has(Category)
				continue
			Owners := _HotstringBoundSources[Key]["section_extensions"]
			for _, Entry in ManifestFeaturesForSection(_LegacyTopCategoryMap[Category]) {
				Parts := StrSplit(Entry["path"], ".")
				Section := Parts[Parts.Length]
				if !Owners.Has(StrLower(Section)) || Owners[StrLower(Section)] != ExtensionId
					continue
				Row := MenuRowFromManifest(Entry, Category)
				if (Row == "")
					continue
				MenuRowEntry_Switch(Row, StrLower(Section))
				if (First && Result.rows.Length > 0) {
					Boundary := MenuRenderer_TemplateRows("hotstrings_parameter_boundary", Map(), Map(), Map())
					if !(Boundary is Array)
						throw Error("The hotstring extension boundary declaration refused.")
					for Item in Boundary
						Result.rows.Push(Item)
				}
				First := false
				Result.rows.Push(Row)
				if (IsGated && IsCategoryGated(Category) && ReadFeatureStateV2(Entry["path"])["enabled"])
					Result.total += CountTomlSection(Category, Section)
			}
		}
	}
}

; Dynamic handler: personal hotstrings (personal_hotstrings.toml + ext tree).
global _PersonalExtTree := Map()
global _ExtTotalPersonalCounterGlobal := { value: 0 }
global _HS_PreScanPersonalCacheLoaded := false
global _HS_ExtensionsCacheLoaded := false
global _HS_ExtensionsCache := []

; Hard cap on how deep the recursive ext-toml scan descends. The scanned tree is
; a user-writable folder, so a directory junction/symlink pointing at an ancestor
; would make a naive recursion loop forever — AHK has no tail-call optimisation,
; so that ends in a fatal stack-overflow-class error that takes down the (often
; deferred, Critical) menu build. 16 levels is far deeper than any real personal
; hotstrings layout; past it we stop descending and warn.
global _HS_SCAN_MAX_DEPTH := PersonalFileScanMaxDepth()

; Pre-scans the personal hotstrings directory to build the tree and sum counts
; so they are available for menu labels and the grand total at build time.
_HS_PreScanPersonal() {
	global ScriptInformation, _PersonalExtTree, _ExtTotalPersonalCounterGlobal, _HS_PreScanPersonalCacheLoaded
	if _HS_PreScanPersonalCacheLoaded
		return

	_PersonalExtTree := Map()
	_ExtTotalPersonalCounterGlobal.value := 0

	if !IsSet(ScriptInformation) or !ScriptInformation.Has("PersonalHotstringsDir")
		return

	HsDir := ScriptInformation["PersonalHotstringsDir"]
	if !DirExist(HsDir)
		return

	; ``Depth`` caps descent and ``Visited`` is a set of canonical (lowercased)
	; absolute directory paths already entered — together they guarantee the walk
	; terminates even on a junction/symlink cycle in the user's folder.
	_HS_ScanExt(CurrentDir, PathParts, Depth, Visited) {
		global _HS_SCAN_MAX_DEPTH
		if (Depth > _HS_SCAN_MAX_DEPTH) {
			try LoggerWarn("Hotstrings", "Personal ext scan hit max depth {1} at '{2}' — not descending further (directory cycle?).", _HS_SCAN_MAX_DEPTH, CurrentDir)
			return
		}
		; Canonicalise so two spellings of the same directory collapse to one key;
		; a re-visit means we are inside a cycle and must stop.
		Canonical := StrLower(RegExReplace(CurrentDir, "[/\\]+$"))
		if Visited.Has(Canonical) {
			try LoggerWarn("Hotstrings", "Personal ext scan revisited '{1}' — skipping to break a directory cycle.", CurrentDir)
			return
		}
		Visited[Canonical] := true
		Loop Files CurrentDir . "\*", "DF" {
			if (A_LoopFileAttrib ~= "D") {
				NewParts := PathParts.Clone()
				NewParts.Push(A_LoopFileName)
				if !HS_PersonalDirectoryAdmitted(A_LoopFileFullPath, Depth + 1) {
					_HS_GetOrCreateNode(_PersonalExtTree, NewParts)["unavailable"] := true
					continue
				}
				_HS_ScanExt(A_LoopFileFullPath, NewParts, Depth + 1, Visited)
			} else if (A_LoopFileName ~= "i)\.toml$") {
				if (PathParts.Length == 0 and A_LoopFileName == "personal_hotstrings.toml")
					continue
				if PersonalFileIsBackup(A_LoopFileName)
					continue
				SplitPath A_LoopFileFullPath, , , , &ExtStem
				FileSections := _ParseExtTomlSections(A_LoopFileFullPath)
				FileCount := 0
				for _, FS in FileSections
					FileCount += FS["count"]
				Node := _HS_GetOrCreateNode(_PersonalExtTree, PathParts)
				Node["tomls"].Push({ path: A_LoopFileFullPath, stem: ExtStem, sections: FileSections, count: FileCount })
				_ExtTotalPersonalCounterGlobal.value += FileCount
			}
		}
	}
	; Wrap the whole walk: a runaway/failed scan must degrade to "no extension
	; hotstrings" rather than crash the (often deferred, Critical) menu build.
	try {
		_HS_ScanExt(RegExReplace(HsDir, "[/\\]+$"), [], 1, Map())
	} catch as Err {
		try LoggerError("Hotstrings", "Personal ext scan failed ({1}) — degrading to no extension hotstrings.", Err.Message)
		_PersonalExtTree := Map()
		_ExtTotalPersonalCounterGlobal.value := 0
	}
	_HS_PreScanPersonalCacheLoaded := true
}

_HS_InvalidatePersonalCache() {
	global _HS_PreScanPersonalCacheLoaded, _ParseExtTomlSectionsCache, _HS_ExtensionsCacheLoaded
	_HS_PreScanPersonalCacheLoaded := false
	_ParseExtTomlSectionsCache := Map()
	_HS_ExtensionsCacheLoaded := false
}

; Boot discovery owns the same complete catalogue used by registration. Reading
; that snapshot also keeps menu rendering free of directory I/O under Critical.
_HS_PreScanExtensions() {
	global _HotstringExtensionPacks, _HS_ExtensionsCacheLoaded, _HS_ExtensionsCache
	if _HS_ExtensionsCacheLoaded
		return
	_HS_ExtensionsCache := _HotstringExtensionPacks
	_HS_ExtensionsCacheLoaded := true
}

_HS_GetOrCreateNode(Root, PathParts) {
	Tree := Root
	Node := false
	for _, Part in PathParts {
		if !Tree.Has(Part)
			Tree[Part] := Map("subfolders", Map(), "tomls", [])
		Node := Tree[Part]
		Tree := Node["subfolders"]
	}
	if (Node == false) {
		if !Root.Has("")
			Root[""] := Map("subfolders", Map(), "tomls", [])
		return Root[""]
	}
	return Node
}

; True when the personal hotstrings' gate is open (it follows the Hotstrings
; master) and every section HS_TogglePersonalAllSections switches is on: the tick
; of the personal « all sections » checkbox.
_HS_PersonalSectionsAllOn(TomlData) {
	Paths := []
	for _, SecName in TomlData["sections_order"] {
		if (SecName != "-")
			Paths.Push("hotstrings.personal." . StrLower(SecName))
	}
	return _HS_ScopeAllOn(["Personal"], Paths)
}

; The editor has no input-master prerequisite and is configuration: it opens
; while suspended (EDD-1, a pause stops typing, not configuration).
_HS_PersonalEditorRow(OpenFn) {
	return MenuRenderer_CommandRow("personal_hotstring_commands", MenuCommand.PERSONAL_HOTSTRING_OPEN_EDITOR,
		Map(MenuCommand.PERSONAL_HOTSTRING_OPEN_EDITOR, OpenFn),
		Map("personal_hotstring_editor_ready", (*) => true))
}

; « Importer depuis une autre application… » opens the same editor on its
; import dialog; like the editor, it opens while suspended.
_HS_PersonalImportRow(OpenFn) {
	return MenuRenderer_CommandRow("personal_hotstring_commands", MenuCommand.PERSONAL_HOTSTRING_IMPORT,
		Map(MenuCommand.PERSONAL_HOTSTRING_IMPORT, OpenFn),
		Map("personal_hotstring_editor_ready", (*) => true))
}

; The rows of the personal_editor list: the editor, then the import.
_HS_PersonalEditorRows(EditorRow, ImportRow) {
	Rows := []
	for _, Row in [EditorRow, ImportRow]
		if Row is Map
			Rows.Push(Row)
	return Rows
}

; Dynamic handler: personal hotstrings (personal_hotstrings.toml + pre-scanned ext tree).
_HS_PersonalRows(Options := unset) {
	OwnedMenus := [], HandedOff := false
	PrimaryFailure := 0
	try {
	if !IsSet(Options)
		Options := Map()
	global ScriptInformation, Features, _PersonalExtTree, _PrevDefaultLabel
	Rows := []
	IsGated := IsCategoryGated("Hotstrings")
	PersonalTomlData := false
	PersonalPath := IsSet(ScriptInformation) ? ScriptInformation.Get("PersonalTomlPath", "") : ""
	if (PersonalPath != "" and FileExist(PersonalPath)) {
		PersonalTomlData := ReadPersonalToml()
	}

	if (PersonalTomlData != false) {
		TomlData := PersonalTomlData
		; Two sections with an identical user-typed description would otherwise
		; produce identical menu labels, and AHK's name-based Menu.Check/Uncheck
		; always resolves to the FIRST match — toggling/selecting the SECOND
		; section silently painted the checkmark on the FIRST
		; (duplicate-personal-section-desc-menu-mistarget). Every Check/Uncheck-
		; relevant label below is built from this map instead of the raw
		; (possibly-duplicate) description.
		DisambiguatedLabels := _HS_BuildDisambiguatedSectionLabels(TomlData)
		; Two callbacks below REPAINT instead of rebuilding: choosing a default
		; section renames the parent row and moves the tick, and the close-on-add
		; switch moves its tick. A full RebuildTrayMenu costs about a second, which
		; is not a price a checkmark can pay. The default-section child is reserved
		; from the renderer, so its callbacks hold a handle that only the renderer
		; can redraw, and only while it still publishes that child.
		; An empty inventory has no dynamic leaf source to admit on any driver.
		HasDefaultChoices := false
		for _, SecName in TomlData["sections_order"] {
			if SecName != "-" && TomlData["sections"].Has(SecName) {
				HasDefaultChoices := true
				break
			}
		}
		if HasDefaultChoices {
			; Admit the actual record source before allocating callback-owned menus.
			DefaultChoiceDefinition := _MR_FindItemById("hotstring_personal_default_choice", MenuCommand.PERSONAL_DEFAULT_SECTION)
			if !(DefaultChoiceDefinition is Map) || _MR_Get(DefaultChoiceDefinition, "type") != "check"
				return []
		}
		PersonalMenu := Menu()
		OwnedMenus.Push(PersonalMenu)
		DefaultChild := MenuRenderer_TemplateChild(OwnedMenus)
		EditorRow := _HS_PersonalEditorRow((*) => OpenPersonalEditor())
		ImportRow := _HS_PersonalImportRow((*) => OpenPersonalEditorImport())

		CurDefaultSec := _EditorPrefGet("default_section", "")
		DefaultRows := []
		for _, SecName in TomlData["sections_order"] {
			if (SecName == "-")
				continue
			if !TomlData["sections"].Has(SecName)
				continue
			SecLabel := DisambiguatedLabels[SecName]
			DefaultChoice := MenuRenderer_CheckRow("hotstring_personal_default_choice", MenuCommand.PERSONAL_DEFAULT_SECTION,
				Map(MenuCommand.PERSONAL_DEFAULT_SECTION, _MakeSetDefaultSectionFn(SecName, PersonalMenu, TomlData, DefaultChild, DisambiguatedLabels)),
				Map("personal_default_section_label", ((Label) => (*) => Label)(SecLabel),
					"personal_default_section_selected", ((Selected) => (*) => Selected)(CurDefaultSec == SecName)))
			if !(DefaultChoice is Map)
				return []
			DefaultRows.Push(DefaultChoice)
		}
		DefaultCommands := Map(MenuCommand.PERSONAL_DEFAULT_NONE, (*) => _SetPersonalDefaultSection("", PersonalMenu, TomlData, DefaultChild, DisambiguatedLabels))
		DefaultGetters := Map("personal_default_unset", (*) => CurDefaultSec == "", "personal_default_boundary", (*) => true)
		DefaultProviders := Map("personal_default_choices", (*) => DefaultRows)
		DefaultFrame := MenuRenderer_TemplateRows("hotstring_personal_default_frame", DefaultCommands, DefaultGetters, DefaultProviders)
		if !(DefaultFrame is Array)
			return []
		if MenuRenderer_FillTemplateChild(DefaultChild, "hotstring_personal_default_frame", DefaultCommands, DefaultGetters, DefaultProviders, &WholeTreeAdmitted) != DefaultRows.Length + 1 || !WholeTreeAdmitted
			return []

		CurDefaultLabel := (CurDefaultSec == "") ? t("menu.hotstrings.default_none")
			: (DisambiguatedLabels.Has(CurDefaultSec) ? DisambiguatedLabels[CurDefaultSec] : CurDefaultSec)
		DefaultLabelForHandoff := CurDefaultLabel
		DefaultCaption := MenuRenderer_GroupRow("hotstring_personal_default_parent", "personal_default_caption",
			DefaultChild, Map("personal_default_label", (*) => CurDefaultLabel))
		if !(DefaultCaption is Map)
			return []
		DefaultParent := [DefaultCaption]
		Controls := MenuRenderer_TemplateRows("hotstring_personal_controls_frame",
			Map(MenuCommand.HOTSTRING_FILE_OPEN, _MakeOpenFileFn(PersonalPath),
				MenuCommand.PERSONAL_CLOSE_ON_ADD, (*) => _TogglePersonalCloseOnAdd(PersonalMenu)),
			Map("hotstring_file_ready", (*) => true, "personal_open_present", (*) => true,
				"personal_controls_head_boundary", (*) => true, "personal_controls_tail_boundary", (*) => false,
				"personal_preferences_present", (*) => true, "personal_controls_ready", (*) => true,
				MenuCommand.PERSONAL_CLOSE_ON_ADD, (*) => _EditorCloseOnAddEnabled()),
			Map("personal_editor", (*) => _HS_PersonalEditorRows(EditorRow, ImportRow),
				"personal_default_parent", (*) => DefaultParent))
		if !(Controls is Array)
			return []
		SectionRows := []

		if (TomlData["sections_order"].Length > 0) {
			for _, SecName in TomlData["sections_order"] {
				if (SecName == "-") {
					Boundary := MenuRenderer_TemplateRows("hotstrings_parameter_boundary", Map(), Map(), Map())
					if !(Boundary is Array)
						return []
					for Separator in Boundary
						SectionRows.Push(Separator)
					continue
				}
				if !TomlData["sections"].Has(SecName)
					continue
				SecData  := TomlData["sections"][SecName]
				SecLabel := DisambiguatedLabels[SecName] . " (" . FmtCount(SecData["entries"].Length) . ")"
				; v2 path for a runtime-discovered personal section: the Features
				; node (and config.toml section) key the lowercased TOML section name.
				Row := MenuRowWithLabel("hotstrings.personal." . StrLower(SecName), SecLabel, "Hotstrings")
				if (Row != "") {
					SectionRows.Push(MenuRowEntry_Switch(Row, SecName))
				}
			}
		}
		PersonalRows := MenuRenderer_TemplateRows("hotstring_personal_content_frame", Map(),
			Map("personal_main_boundary", (*) => TomlData["sections_order"].Length > 0,
				"personal_tree_boundary", (*) => false, "personal_custom_boundary", (*) => false, "personal_empty", (*) => false),
			Map("personal_controls", (*) => Controls, "personal_main_sections", (*) => SectionRows,
				"personal_unavailable_directories", (*) => [], "personal_tree", (*) => [], "personal_custom_sections", (*) => []))
		if !(PersonalRows is Array)
			return []
		_HS_CategoryMenu("Personal", "", PersonalRows,
			(_Targets, Enabled) => _HS_SelectionNotice(t("menu.hotstrings.personal_header"), Enabled,
				HS_TogglePersonalAllSections(Enabled, Options)), PersonalMenu)
		PersonalActiveCount := 0
		for _, SecName2 in TomlData["sections_order"] {
			if (SecName2 == "-" or !TomlData["sections"].Has(SecName2))
				continue
			PV2Id    := StrLower(SecName2)
			PEnabled := Features["hotstrings"].Has("personal")
				and Features["hotstrings"]["personal"].Has(PV2Id)
				and (Features["hotstrings"]["personal"][PV2Id] is Map) and Features["hotstrings"]["personal"][PV2Id].Has("enabled") and Features["hotstrings"]["personal"][PV2Id]["enabled"]
			if PEnabled
				PersonalActiveCount += TomlData["sections"][SecName2]["entries"].Length
		}
		; Counted and ticked by the rule of every other category (HS_FamilyChecked):
		; the row read checked only while every section was on, so a file with one
		; section of two on read « Personnels (12) » unticked beside a partly ticked
		; « Autocorrection » that read checked. Linux and macOS draw the shared rule
		; (personal-family-check).
		PersonalTotal := _HS_GatedCount(IsGated and IsCategoryGated("Personal"), PersonalActiveCount)
		PersonalTitle := GetCategoryTitle("Personal") . " (" . FmtCount(PersonalTotal) . ")"
		Rows.Push(MenuRowEntry_Mark(Map(
			"label",   PersonalTitle,
			"checked", HS_FamilyChecked(IsCategoryGated("Personal"), PersonalTotal),
			"submenu", PersonalMenu), "personal"))
	}

	RootNode := false
	TreeCopy := _PersonalExtTree.Clone()
	if TreeCopy.Has("") {
		RootNode := TreeCopy[""]
		TreeCopy.Delete("")
	}
	if _HS_RenderTree(TreeCopy, Rows, OwnedMenus) != true
		return []
	if (RootNode != false) {
		FileNodeList := RootNode["tomls"]
		loop FileNodeList.Length {
			i := A_Index
			loop FileNodeList.Length - i {
				j := A_Index
				if (StrCompare(FileNodeList[j].stem, FileNodeList[j+1].stem) > 0) {
					tmp := FileNodeList[j]
					FileNodeList[j] := FileNodeList[j+1]
					FileNodeList[j+1] := tmp
				}
			}
		}
		for _, TF in FileNodeList {
			FileRow := _HS_TomlFileRow(TF)
			if !(FileRow is Map)
				return []
			OwnedMenus.Push(FileRow["submenu"])
			Rows.Push(FileRow)
		}
	}
	if IsSet(DefaultLabelForHandoff)
		_PrevDefaultLabel := DefaultLabelForHandoff
	HandedOff := true
	return Rows
	} catch as ErrorInfo {
		PrimaryFailure := ErrorInfo
		throw ErrorInfo
	} finally {
		if !HandedOff {
			try _HS_PersonalReleaseMenus(OwnedMenus)
			catch as CleanupFailure {
				if !PrimaryFailure
					throw CleanupFailure
				try LoggerError("Hotstrings", "Personal menu cleanup failed after construction refusal: {1}", CleanupFailure.Message)
			}
		}
	}
}

; One TOML file of the personal-extensions tree, as a row whose submenu holds
; independent admitted controls, or a read-only unavailable section inventory.
;
; Its own renderer-reserved child, filled from row data: a folder tree follows the
; USER's directories, so each level fills a child and hands the level below it
; over as `submenu` rather than describing the whole tree as one nested array.
; Every level is still drawn by the renderer, which is the point — the driver
; decides the SHAPE of the tree, never how a row is drawn.
_HS_TomlFileRow(TF) {
	TFMenus := [], TFChild := MenuRenderer_TemplateChild(TFMenus), HandedOff := false
	PrimaryFailure := 0
	try {
	CaptionPolicy := MenuRenderer_PersonalFileCaptionPolicy()
	if !(CaptionPolicy is Map)
		return false
	ControlRows := [], SectionRows := []
	Owner := PersonalFileControls.ForPath(TF.path)
	if Owner is PersonalFileAdoptedOwner {
		for Row in _HS_PersonalFileControlRows(Owner, "")
			ControlRows.Push(Row)
		for Section in Owner.sectionNames {
			SectionRows.Push(Map("label", Section . " (" . FmtCount(Owner.counts[Section]) . ")",
				"items", _HS_PersonalFileControlRows(Owner, Section), "checked", Owner.Selected(Section)))
		}
	} else {
		Unavailable := _HS_PersonalUnavailableRow("file")
		if Unavailable is Map
			ControlRows.Push(Unavailable)
		for _, ES in TF.sections
			SectionRows.Push(Map("label", ES["description"] . " (" . FmtCount(ES["count"]) . ")"))
	}
	Commands := Map(MenuCommand.HOTSTRING_FILE_OPEN, _MakeOpenFileFn(TF.path))
	Getters := Map("hotstring_file_ready", (*) => true, "personal_file_open_present", (*) => true,
		"personal_file_boundary", (*) => Owner is PersonalFileAdoptedOwner)
	Providers := Map("personal_file_controls", (*) => ControlRows, "personal_file_sections", (*) => SectionRows)
	FileRows := MenuRenderer_TemplateRows("hotstring_personal_file_frame", Commands, Getters, Providers)
	if !(FileRows is Array)
		return false
	if MenuRenderer_FillTemplateChild(TFChild, "hotstring_personal_file_frame", Commands, Getters, Providers, &WholeTreeAdmitted) != 1 + ControlRows.Length + SectionRows.Length || !WholeTreeAdmitted
		return false
	; A source the adoption refused loads nothing (PersonalFileControls.ActiveOwner), so
	; its caption counts no active mapping; its raw entry count is only the inventory
	; below. Keep native concatenation coercion before projection.
	Result := (FileStem := TF.stem . "",
		FileCount := FmtCount(Owner is PersonalFileAdoptedOwner ? Owner.ActiveCount() : 0) . "",
		CaptionOwner := CaptionPolicy["parent"],
		CaptionOwner != MenuRenderer_PersonalFileParentRow || Object.Prototype.HasOwnProp.Call(CaptionOwner, "Call")
			? false : CaptionOwner.Call(CaptionPolicy, FileStem, FileCount, TFChild))
	if !(Result is Map)
		return false
	HandedOff := true
	return Result
	} catch as ErrorInfo {
		PrimaryFailure := ErrorInfo
		throw ErrorInfo
	} finally {
		if !HandedOff {
			try _HS_PersonalReleaseMenus(TFMenus)
			catch as CleanupFailure {
				if !PrimaryFailure
					throw CleanupFailure
				try LoggerError("Hotstrings", "Personal menu cleanup failed after construction refusal: {1}", CleanupFailure.Message)
			}
		}
	}
}

; Shared declarations own fixed labels, check/command kinds, order and reasons.
; Native callbacks operate only on the captured adopted owner and its exact scope.
_HS_PersonalFileControlRows(Owner, Section, Options := unset) {
	OwnedOptions := IsSet(Options) ? Options : Map()
	Resolved := Owner.Resolve(Section)
	Commands := Map(
		MenuCommand.PERSONAL_FILE_ENABLED, (*) => Owner.Commit(Section, "enabled", !Owner.Selected(Section), OwnedOptions),
		MenuCommand.PERSONAL_FILE_DELAY, (*) => _HS_PromptPersonalFileField(Owner, Section, "delay"),
		MenuCommand.PERSONAL_FILE_PRIORITY, (*) => _HS_PromptPersonalFileField(Owner, Section, "priority"),
		MenuCommand.PERSONAL_FILE_COLOR, (*) => _HS_PromptPersonalFileField(Owner, Section, "color"),
		MenuCommand.PERSONAL_FILE_TOOLTIP, (*) => Owner.Commit(Section, "show_tooltip", !Owner.Resolve(Section).ShowTooltip, OwnedOptions))
	Getters := Map(
		"personal_file_owner_ready", (*) => PersonalFileControls.IsCurrent(Owner),
		MenuCommand.PERSONAL_FILE_ENABLED, (*) => Owner.Selected(Section),
		MenuCommand.PERSONAL_FILE_TOOLTIP, (*) => Owner.Resolve(Section).ShowTooltip)
	Values := Map(MenuCommand.PERSONAL_FILE_DELAY, Round(Resolved.Delay * 1000),
		MenuCommand.PERSONAL_FILE_PRIORITY, Resolved.Priority, MenuCommand.PERSONAL_FILE_COLOR, Resolved.Color)
	Rows := [], Definition := _MR_GetMenuDef("personal_file_controls")
	if !(Definition is Array)
		return Rows
	for Item in Definition {
		Id := _MR_Get(Item, "id")
		Row := _MR_Get(Item, "type") == "check"
			? MenuRenderer_CheckRow("personal_file_controls", Id, Commands, Getters)
			: MenuRenderer_CommandRow("personal_file_controls", Id, Commands, Getters)
		if !(Row is Map)
			continue
		if Values.Has(Id)
			Row["label"] := LabelValue(Row["label"], Values[Id])
		Field := Id == MenuCommand.PERSONAL_FILE_TOOLTIP ? "show_tooltip"
			: (Id == MenuCommand.PERSONAL_FILE_DELAY ? "delay" : (Id == MenuCommand.PERSONAL_FILE_PRIORITY ? "priority"
				: (Id == MenuCommand.PERSONAL_FILE_COLOR ? "color" : "")))
		if Field != "" && !Owner.MetadataAvailable(Section, Field) {
			Row["disabled"] := true
			Row["label"] .= " — " . t("menu.hotstrings.personal_metadata_unavailable")
		}
		Rows.Push(Row)
	}
	return Rows
}

; Refused native source inventories retain a declared translated reason and no action.
_HS_PersonalUnavailableRow(Kind, Prefix := "") {
	Id := Kind == "directory" ? MenuCommand.PERSONAL_DIRECTORY_UNAVAILABLE : MenuCommand.PERSONAL_FILE_UNAVAILABLE
	Getter := Kind == "directory" ? "personal_directory_ready" : "personal_file_owner_ready"
	Row := MenuRenderer_CommandRow(Id, Id,
		Map(Id, (*) => false), Map(Getter, (*) => false))
	if Row is Map && Prefix != ""
		Row["label"] := Prefix . " — " . Row["label"]
	return Row
}

; Validate native prompt values before the exclusive owner admits a publication.
_HS_PromptPersonalFileField(Owner, Section, Field) {
	Resolved := Owner.Resolve(Section)
	Current := Field == "delay" ? Round(Resolved.Delay * 1000)
		: (Field == "priority" ? Resolved.Priority : Resolved.Color)
	Prompt := Ui_InputBox(t("hs_config.label_" . Field), Owner.source["label"], "w340 h140", Current)
	if Prompt.Result != "OK"
		return
	return _HS_PersonalFileFieldAnswer(Owner, Section, Field, Prompt.Value)
}

; Applies a personal file field typed in its prompt. A blank delay or
; priority removes the file's or section's own value, so the inherited one
; applies again (maintainer decision of 22 November 2026, PCK-13 for
; overrides); an out-of-range or unreadable answer is refused.
_HS_PersonalFileFieldAnswer(Owner, Section, Field, Text) {
	Value := Trim(Text)
	if Field == "delay" || Field == "priority" {
		; The shared value schema owns the accepted range and its localized refusal.
		Key := "hotstrings_config.*." . Field
		Typed := ValueCheckParseEntry(ValueCheckEntryFor(Key), Text, ValueCheckInherit())
		if !Typed["ok"] {
			ValueCheckShowRefusal(Key, Typed, Text)
			return false
		}
		Value := Typed.Has("inherit") ? "" : Typed["value"]
	} else if !RegExMatch(Value, "^#?[0-9A-Fa-f]{6}$")
		return false
	return Owner.Commit(Section, Field, Value)
}

; Sum all hotstring counts inside a node and its sub-nodes recursively.
_HS_NodeTotal(Node) {
	Total := 0
	for _, TF in Node["tomls"] {
		Owner := PersonalFileControls.ForPath(TF.path)
		; A refused source is inactive: it adds nothing to its folder.
		Total += Owner is PersonalFileAdoptedOwner ? Owner.ActiveCount() : 0
	}
	for _, Sub in Node["subfolders"]
		Total += _HS_NodeTotal(Sub)
	return Total
}

; Render recursive ext tree (nested folder structure).
;
; Every level returns its folders as row data in ``Rows``: the personal block is
; a `list` provider, which is handed no menu, and each folder hands its
; subfolders to the declared frame of its own Menu. Passing `M` here — the name
; a dynamic handler's menu parameter used to have — is what made the provider
; throw and took the entire tray menu down with it.
;
; Every level is row DATA rendered into that level's own Menu since 2026-08-07.
; The tree mirrors the user's folder layout, which has no depth limit, and the
; renderer caps a NESTED row array at MR_MAX_LIST_DEPTH to stop a self-referential
; provider from recursing until the stack gives out — but that cap counts nesting
; inside one array, and this walk starts a fresh render at each level. So the walk
; keeps its own recursion, which is what a filesystem needs, and the renderer
; still draws every row, which is what one menu needs.
_HS_RenderTree(Tree, Rows, OwnedMenus := unset) {
	if !(Rows is Array)
		throw TypeError("A personal folder level returns its rows to the level above it.")
	LocalOwner := !IsSet(OwnedMenus), HandedOff := false
	if LocalOwner
		OwnedMenus := []
	PrimaryFailure := 0
	try {
	CaptionPolicy := MenuRenderer_PersonalFolderCaptionPolicy()
	if !(CaptionPolicy is Map)
		return false
	FolderNames := []
	for FolderName in Tree
		FolderNames.Push(FolderName)
	loop FolderNames.Length {
		i := A_Index
		loop FolderNames.Length - i {
			j := A_Index
			if (StrCompare(FolderNames[j], FolderNames[j+1]) > 0) {
				tmp := FolderNames[j]
				FolderNames[j] := FolderNames[j+1]
				FolderNames[j+1] := tmp
			}
		}
	}
	; The folder rows of THIS level go back to the caller as data: the top level
	; is a list provider, and each folder hands its subfolders to its own frame.
	FolderRows := []
	for _, FolderName in FolderNames {
		Node := Tree[FolderName]
		if Node.Get("unavailable", false) {
			Unavailable := _HS_PersonalUnavailableRow("directory", FolderName)
			if Unavailable is Map
				FolderRows.Push(Unavailable)
			continue
		}
		FolderChild := MenuRenderer_TemplateChild(OwnedMenus)
		FileNodeList := Node["tomls"]
		loop FileNodeList.Length {
			i := A_Index
			loop FileNodeList.Length - i {
				j := A_Index
				if (StrCompare(FileNodeList[j].stem, FileNodeList[j+1].stem) > 0) {
					tmp := FileNodeList[j]
					FileNodeList[j] := FileNodeList[j+1]
					FileNodeList[j+1] := tmp
				}
			}
		}
		SubfolderRows := []
		if Node["subfolders"].Count > 0 && _HS_RenderTree(Node["subfolders"], SubfolderRows, OwnedMenus) != true
			return false
		FileRows := []
		for _, TF in FileNodeList {
			FileRow := _HS_TomlFileRow(TF)
			if !(FileRow is Map)
				return false
			OwnedMenus.Push(FileRow["submenu"])
			FileRows.Push(FileRow)
		}
		Providers := Map("personal_folders", (*) => SubfolderRows, "personal_files", (*) => FileRows)
		Getters := Map("personal_folder_file_boundary", (*) => SubfolderRows.Length > 0 && FileRows.Length > 0)
		FolderChildren := MenuRenderer_TemplateRows("hotstring_personal_directory_frame", Map(), Getters, Providers)
		if !(FolderChildren is Array)
			return false
		if MenuRenderer_FillTemplateChild(FolderChild, "hotstring_personal_directory_frame", Map(), Getters, Providers, &WholeTreeAdmitted) != SubfolderRows.Length + FileRows.Length || !WholeTreeAdmitted
			return false
		FolderTotal := _HS_NodeTotal(Node)
		; Preserve positive count coercion before the original outer name coercion.
		FolderRow := (FolderPositive := FolderTotal > 0,
			FolderCount := FolderPositive ? FmtCount(FolderTotal) . "" : "",
			FolderNameReceipt := FolderName . "",
			CaptionOwner := CaptionPolicy["parent"],
			CaptionOwner != MenuRenderer_PersonalFolderParentRow || Object.Prototype.HasOwnProp.Call(CaptionOwner, "Call")
				? false : CaptionOwner.Call(CaptionPolicy, FolderPositive, FolderNameReceipt, FolderCount, FolderChild))
		if !(FolderRow is Map)
			return false
		FolderRows.Push(FolderRow)
	}
	Providers := Map("personal_folders", (*) => FolderRows, "personal_files", (*) => [])
	Getters := Map("personal_folder_file_boundary", (*) => false)
	Rendered := MenuRenderer_TemplateRows("hotstring_personal_directory_frame", Map(), Getters, Providers)
	if !(Rendered is Array)
		return false
	for Row in Rendered
		Rows.Push(Row)
	HandedOff := true
	return true
	} catch as ErrorInfo {
		PrimaryFailure := ErrorInfo
		throw ErrorInfo
	} finally {
		if LocalOwner && !HandedOff {
			try _HS_PersonalReleaseMenus(OwnedMenus)
			catch as CleanupFailure {
				if !PrimaryFailure
					throw CleanupFailure
				try LoggerError("Hotstrings", "Personal menu cleanup failed after construction refusal: {1}", CleanupFailure.Message)
			}
		}
	}
}

; Release only returned native menus owned by the refused personal frame.
; Successful handoff keeps every live callback target; dispatcher maps stay native.
_HS_PersonalReleaseMenus(OwnedMenus) {
	global _MenuDispatchOwnerHandles
	Failure := 0, Seen := Map()
	Release(Child) {
		Children := [], Handle := 0
		try {
			Handle := Child.Handle
			if Seen.Has(Handle)
				return
			Seen[Handle] := true
			Count := TrayMenuHandleItemCount(Handle)
			if Count < 0
				throw Error("The owned personal menu handle is unavailable during release.")
			loop Count {
				ChildHandle := TrayMenuSubmenuHandle(Handle, A_Index - 1)
				if ChildHandle {
					OwnedChild := MenuFromHandle(ChildHandle)
					if !(OwnedChild is Menu)
						throw Error("The owned personal child menu is unavailable during release.")
					Children.Push(OwnedChild)
				}
			}
		} catch as ErrorInfo {
			if !Failure
				Failure := ErrorInfo
		}
		for OwnedChild in Children
			Release(OwnedChild)
		try {
			try Child.Delete()
			finally {
				; The fresh frame owns this exact empty handle. Retire only its
				; registration; foreign detached menus retain their native owners.
				if Handle && TrayMenuHandleItemCount(Handle) == 0
					&& _MenuDispatchOwnerHandles.Has(Handle)
					_MenuDispatchOwnerHandles.Delete(Handle)
				MenuDispatcher_PruneMenu(Child)
			}
		} catch as ErrorInfo {
			if !Failure
				Failure := ErrorInfo
		}
	}
	for Child in OwnedMenus
		Release(Child)
	if Failure
		throw Failure
}

; List provider: explicit group and section choices for the boot-owned catalogue.
; Checks reflect desired values; counts reflect effective registration.
_HS_ExtensionRows(Options := unset) {
	global _HS_ExtensionsCache, Features
	if !IsSet(Options)
		Options := Map()
	OwnedMenus := [], HandedOff := false
	PrimaryFailure := 0
	try {
		Rows := []
		_HS_PreScanExtensions()
		if (_HS_ExtensionsCache.Length == 0) {
			EmptyRows := MenuRenderer_TemplateRows("hotstring_extension_empty_file", Map(), Map(), Map())
			return EmptyRows is Array ? EmptyRows : []
		}
		MasterOn := IsCategoryGated("Hotstrings")
		for _, Ext in _HS_ExtensionsCache {
			PackRows := []
			; The categories the extension binds come first: « Hotstrings Ergopti »
			; opens on SFB reduction and rolls, then any pack of its own.
			Bound := _HS_BoundCategoryRows(Ext.id)
			ExtTotalForExt := HotstringExtensions_Count(Features, [Ext], MasterOn) + Bound.total
			if (Ext.toml_files.Length == 0) {
				if (Bound.rows.Length == 0)
					PackRows := MenuRenderer_TemplateRows("hotstring_extension_empty_file", Map(), Map(), Map())
			} else {
				for _, TF in Ext.toml_files {
					GroupPath := "hotstrings.groups." . TF.category
					TFRows := []
					if (TF.sections.Length == 0) {
						TFRows := MenuRenderer_TemplateRows("hotstring_extension_empty_file", Map(), Map(), Map())
					} else {
						for _, Sec in TF.sections {
							SectionPath := "hotstrings.modules." . TF.category . "." . Sec["name"]
							TFRows.Push(MenuRowEntry_Switch(Map(
								"label",    Sec["description"] . " (" . FmtCount(Sec["count"]) . ")",
								"checked", ReadFeatureStateV2(SectionPath)["enabled"],
								"action", _HS_ExtensionToggle.Bind(SectionPath, Options)), Sec["name"]))
						}
					}
					if !(TFRows is Array)
						return []
					Child := _HS_CategoryMenu(TF.category, TF.path, TFRows,
						(Targets, Enabled) => HotstringExtensions_SetCategoryEnabled(Targets[1], Enabled, Options))
					OwnedMenus.Push(Child)
					PackCount := HotstringExtensions_Count(Features, [{ toml_files: [TF] }], MasterOn)
					PackRows.Push(MenuRowEntry_Mark(Map(
						"label", TF.stem . " (" . FmtCount(PackCount) . ")",
						"checked", HS_FamilyChecked(ReadFeatureStateV2(GroupPath)["enabled"], PackCount),
						"submenu", Child), TF.category))
				}
			}
			if !(PackRows is Array)
				return []
			ScopeRows := []
			if Ext.toml_files.Length || (Ext.HasOwnProp("bound_files") && Ext.bound_files.Length) {
				for Command in _HS_ExtensionScopeCommandRows(Ext.id, Options)
					ScopeRows.Push(Command)
			}
			ExtRows := MenuRenderer_TemplateRows("hotstring_extension_content_frame", Map(), Map(),
				Map("extension_bound_head", (*) => Bound.rows, "extension_pack_rows", (*) => PackRows,
					"extension_scope_tail", (*) => ScopeRows))
			if !(ExtRows is Array)
				return []
			Rows.Push(Map(
				"label", StrReplace(t("menu.extensions.hotstrings_of"), "%s", Ext.name)
					. " (" . FmtCount(ExtTotalForExt) . ")",
				"items", ExtRows))
		}
		HandedOff := true
		return Rows
	} catch as ErrorInfo {
		PrimaryFailure := ErrorInfo
		throw ErrorInfo
	} finally {
		if !HandedOff {
			; Only freshly allocated file-category menus enter OwnedMenus.
			; Bound.rows and the caller's borrowed SubMenus are never released.
			try _HS_PersonalReleaseMenus(OwnedMenus)
			catch as CleanupFailure {
				if !PrimaryFailure
					throw CleanupFailure
				try LoggerError("Hotstrings", "Extension menu cleanup failed after construction refusal: {1}", CleanupFailure.Message)
			}
		}
	}
}

; Reuse the shared explicit command declarations; the atomic owner resolves
; current whole groups and bound leaves again when a retained row is clicked.
_HS_ExtensionScopeCommandRows(ExtensionId, Options) {
	Commands := Map(
		MenuCommand.HOTSTRING_CATEGORY_ENABLE_ALL, (*) => HotstringsExtensionScopeApply(ExtensionId, true, Options),
		MenuCommand.HOTSTRING_CATEGORY_DISABLE_ALL, (*) => HotstringsExtensionScopeApply(ExtensionId, false, Options))
	Rows := []
	for Id in [MenuCommand.HOTSTRING_CATEGORY_ENABLE_ALL, MenuCommand.HOTSTRING_CATEGORY_DISABLE_ALL] {
		Row := MenuRenderer_CommandRow("hotstring_category_menu", Id, Commands)
		if Row is Map {
			Rows.Push(Row)
		}
	}
	return Rows
}

; Read intent on the click, so an older menu never inverts a masked runtime flag.
; An enabled source that does not run shows why on its own row (missing, or
; failed to load), and the repair stays one click away: creating the example
; loads it at once, and opening a source that does not exist is greyed.
_HS_ProgrammableHotstringRows() {
	Commands := Map(MenuCommand.OPEN_USER_HOTSTRING_SOURCE, UserHotstringsOpenSource,
		MenuCommand.RELOAD_USER_HOTSTRING_SOURCE, UserHotstringsReload,
		MenuCommand.CREATE_USER_HOTSTRING_EXAMPLE, UserHotstringsRepairWithExample)
	Problem := UserHotstringsProblem()
	Rows := []
	for Declaration in _MR_GetMenuDef("programmable_hotstrings") {
		if !(Declaration is Map)
			continue
		if Declaration.Get("type", "") == "feature" {
			Label := _ApplyMenuLabelDynamicSubstitutions(t(Declaration["i18n"]), Declaration["path"])
			if (Problem != "")
				Label .= " — " . t("menu.hotstrings.user_code.problem_" . Problem)
			Row := MenuRowWithLabel(Declaration["path"], Label, "DynamicHotstrings")
		} else if Declaration.Get("type", "") == "command" {
			Row := MenuRenderer_CommandRow("programmable_hotstrings", Declaration["id"], Commands)
			if (Row is Map and Problem == "missing" and Declaration["id"] == MenuCommand.OPEN_USER_HOTSTRING_SOURCE)
				Row["disabled"] := true
		} else {
			continue
		}
		if Row is Map
			Rows.Push(Row)
	}
	return Rows
}

_HS_ExtensionToggle(Path, Options, *) {
	return HotstringExtensions_SetEnabled(Path, !ReadFeatureStateV2(Path)["enabled"], Options)
}

; New records join the conditional config.toml/reload owner.
_HS_DelimAddRecordCommit(Char, Consume, Options := unset) {
	if !HotstringsTerminatorRecordCharacter(Char) || !(Consume is Integer)
			|| (Consume != 0 && Consume != 1)
		return false
	Record := Map("key", "custom_" . Format("{:X}", Ord(Char)), "char", Char,
		"label", LabelValue(Char, t("menu.hotstrings.custom_label")), "consume", TOML_Bool(Consume))
	return HotstringsTerminatorRecordsEdit(Map("mode", "add", "record", Record), Options?)
}

_HS_DelimRemoveRecord(Admission, Options := unset) {
	if !HotstringsTerminatorRecordCurrent(Admission)
		return false
	if IsSet(Options) && !(Options is Map)
		throw TypeError("Removing a terminator requires explicit owner options.")
	Confirm := IsSet(Options) ? Options.Get("confirm", Ui_MsgBox) : Ui_MsgBox
	if !HasMethod(Confirm, "Call")
		throw TypeError("Removing a terminator requires a callable confirmation owner.")
	if Confirm.Call(t("dialog.hotstrings.delete_delimiter_body"),
			t("dialog.hotstrings.delete_delimiter_title"), "YesNo") != "Yes"
		return false
	if !HotstringsTerminatorRecordCurrent(Admission)
		return false
	return HotstringsTerminatorRecordsEdit(
		Map("mode", "remove", "key", Admission.Key, "admission", Admission), Options?)
}

; One click on a user delimiter's row: its state, then the notice once the edit is
; admitted. The edit reloads, so a later notice could not reach the tray icon.
; @param NotifyFn {Func|Integer} Replaces NotifierSend (tests only).
_HS_DelimRecordRowClick(Admission, Enabled, Label, Options := unset, NotifyFn := 0) {
	Receipt := _HS_DelimRecordState(Admission, Enabled, Options?)
	if (Receipt is Map) && (Receipt["status"] == "pending" || Receipt["status"] == "committed")
		NotifyFeature(_HS_DelimNoticeLabel(Label), Enabled ? true : false, NotifyFn)
	return Receipt
}

_HS_DelimRecordState(Admission, Enabled, Options := unset) {
	if !HotstringsTerminatorRecordCurrent(Admission)
		return false
	return HotstringsTerminatorRecordsEdit(
		Map("mode", "state", "key", Admission.Key, "enabled", Enabled, "admission", Admission), Options?)
}
