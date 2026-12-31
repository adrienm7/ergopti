; layouts/ui/menu/layout.ahk

; ==============================================================================
; MODULE: Tray Menu / Layout Submenu
; DESCRIPTION:
; Builds the Layout category entries (base layout features and AltGr layer features) straight into the parent menu from the manifest.
;
; Split out of menu/ui/tray_menu.ahk (the module split). tray_menu.ahk remains the module
; index: it declares the shared menu globals and #Include-s this file. Every
; function here is hoisted into the global namespace, so load order across the
; menu/*.ahk files is irrelevant.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\engine\keylayout\emulation_recents.ahk
#Include %A_LineFile%\..\..\..\engine\keylayout\emulation_switch.ahk
#Include %A_LineFile%\..\..\emulation_picker.ahk




; The registry metadata in use: the last catalogue read, else the shipped one.
_LAY_CurrentIndex() {
	Index := LayoutCatalogue_Last()["index"]
	return Index is Map ? Index : LayoutCatalogue_BundledIndex()
}

; The record of the installed layouts, read from disk.
_LAY_InstalledNow() {
	global _ConfigDir
	return LayoutCatalogue_ReadInstalled(LayoutRegistry_LocalDir(_ConfigDir))
}

; Whether an id is a layout the app itself carries, never one to install.
_LAY_IsBuiltIn(Id) {
	global ERGOPTI_LAYOUT_ID, ERGOPTI_PLUS_LAYOUT_ID
	return Id == ERGOPTI_LAYOUT_ID || Id == ERGOPTI_PLUS_LAYOUT_ID
}

/**
 * Every layout of the menu and its picker, in their order.
 * @param {String} Current The emulated layout id, "" for none.
 * @param {Map} Index Registry metadata.
 * @param {Map} Installed Installed-layout record.
 * @param {VarRef} Fallback Whether the last row names a current layout absent from the catalogue.
 * @returns {Array} [id, label, download first] rows, « None » first; the third item, absent for
 *   false, says that the user has to install the layout first.
 */
_LAY_EmulationCatalogue(Current, Index, Installed, &Fallback := false) {
	global ERGOPTI_LAYOUT_ID, ERGOPTI_PLUS_LAYOUT_ID
	Registry := Map()
	; The layouts the app does not ship and the user has not installed: the layout
	; manager shows their author and license before the download, so this menu
	; never installs them (menu.lua download_first).
	DownloadFirst := Map()
	for Entry in Index["layouts"] {
		Registry[Entry["id"]] := Entry.Get("name", Entry["id"])
		if Entry.Get("distribution", "") == "download" && !Installed.Has(Entry["id"])
			DownloadFirst[Entry["id"]] := true
	}
	for Id, Entry in Installed
		if !Registry.Has(Id)
			Registry[Id] := Entry.Get("name", Id)
	Choices := [["", t("onboarding.layout.emulated_none")],
		[ERGOPTI_LAYOUT_ID, t("onboarding.layout.emulated_ergopti")],
		[ERGOPTI_PLUS_LAYOUT_ID, t("onboarding.layout.emulated_ergopti_plus")]]
	Named := []
	for Id, Name in Registry
		if !_LAY_IsBuiltIn(Id)
			Named.Push([Id, Name, DownloadFirst.Has(Id)])
	Named := _LAY_SortByName(Named)
	for Pair in Named
		Choices.Push(Pair)
	; A stored layout absent from the catalogue stays named, never « none ».
	Found := false
	for Pair in Choices
		Found := Found || Pair[1] == Current
	if !Found
		Choices.Push([Current, Current])
	Fallback := !Found
	return Choices
}

/**
 * What the emulated layout switch needs of this menu (layouts/engine/keylayout/emulation_switch.ahk):
 * the same layouts, the same route and the same refusals. It names « None » « none », as the
 * stored value of a binding does.
 * @returns {Map}
 */
_LAY_EmulationSwitchPorts() {
	global Features
	Current := LayoutManager_ActiveId()
	Catalogue() {
		Choices := []
		for Row in _LAY_EmulationCatalogue(Current, _LAY_CurrentIndex(), _LAY_InstalledNow())
			Choices.Push(Map("value", Row[1] == "" ? "none" : Row[1], "label", Row[2],
				"download_first", Row.Length >= 3 && Row[3]))
		return Choices
	}
	return Map("catalogue", Catalogue, "current", () => Current == "" ? "none" : Current,
		"recents", () => EmulationRecents_Read(Features),
		"choose", (Id) => _LAY_ChooseEmulation(Id == "none" ? "" : Id, LayoutManager_Select,
			(Message) => NotifierSend(Message, Map("level", "error"))),
		"notify", (Text, Level) => NotifierSend(Text, Map("level", Level)))
}

/**
 * The layouts a binding may name, « None » first.
 * @returns {Array} Maps { value, label }.
 */
_LAY_EmulationBindingChoices() {
	Choices := []
	for Choice in _LAY_EmulationSwitchPorts()["catalogue"].Call()
		if !Choice["download_first"]
			Choices.Push(Map("value", Choice["value"], "label", Choice["label"]))
	return Choices
}

/**
 * Layout > « Disposition à émuler »: the same rows as macOS and Linux
 * (common/layouts/engine/emulation/menu.lua): one radio group of « None » and
 * the quick choices (the layout in force and the ones chosen last,
 * layouts/engine/keylayout/emulation_recents.ahk), then « Others… », which opens
 * the picker of every layout: the built-in Ergopti variants, the layouts the
 * user saved from the layout editor (read when the picker opens, a greyed row
 * with why for one Windows cannot emulate), then the registry layouts the app
 * lists or the layout manager installed (maintainer decision of 2026-11-25). A choice goes through the layout manager's acknowledged handoff,
 * which restarts the driver on the new selection. A registry layout that is not
 * installed is installed first: the boot never installs (decided on 2026-11-12,
 * as macOS and Linux), so an uninstalled layout stays chosen, named « cannot be
 * emulated », until it is chosen again here or installed in the layout manager.
 * @param {Map} FeaturesSource Feature preferences; the live map when omitted.
 * @param {Func} SelectFn Port with LayoutManager_Select's contract.
 * @param {Map} Index Registry metadata; the current catalogue when omitted.
 * @param {Map} Installed Installed-layout record; read from disk when omitted.
 * @param {Func} ErrorFn Port: ErrorFn(Message) tells a refused selection.
 * @param {Func} InstallFn Port: InstallFn(Id, OnDone) installs a registry layout,
 *   OnDone(Ok, Detail*); LayoutCatalogue_Install by default.
 * @param {String} FailedId The selected id the boot could not emulate;
 *   KeylayoutEmulation_FailedId() by default.
 * @param {Func} AfterFn Port: AfterFn(Id, Action, OnDone) reloads the emulation
 *   after an install; _LayMgrWeb_After by default.
 * @param {Func} OthersFn Port: OthersFn(ChoicesFn, ChooseFn) opens the picker of
 *   every choice; EmulationPicker_Open by default.
 * @param {Func} SavedFn Port: SavedFn() -> SourceStore_Saved's entries, the
 *   layouts saved from the layout editor; read from disk by default.
 * @param {Func} EmulateSavedFn Port: EmulateSavedFn(File) -> whether emulating
 *   that saved source started; _LAY_EmulateSaved by default.
 * @returns {Array} One submenu row holding the choices.
 */
_LAY_EmulationChoiceRows(FeaturesSource := unset, SelectFn := 0, Index := unset, Installed := unset, ErrorFn := 0,
		InstallFn := 0, FailedId := unset, AfterFn := 0, OthersFn := 0, SavedFn := 0, EmulateSavedFn := 0) {
	global Features, _ConfigDir
	if !IsSet(FeaturesSource)
		FeaturesSource := Features
	if !HasMethod(SelectFn, "Call")
		SelectFn := LayoutManager_Select
	if !HasMethod(ErrorFn, "Call")
		ErrorFn := (Message) => Ui_MsgBox(Message, t("common.error_title"), "Icon!")
	if !IsSet(Index)
		Index := _LAY_CurrentIndex()
	if !IsSet(Installed)
		Installed := _LAY_InstalledNow()
	if !HasMethod(InstallFn, "Call")
		InstallFn := (Id, OnDone) => LayoutCatalogue_Install(Id, LayoutRegistry_LocalDir(_ConfigDir), OnDone)
	if !IsSet(FailedId)
		FailedId := KeylayoutEmulation_FailedId()
	if !HasMethod(AfterFn, "Call")
		AfterFn := _LayMgrWeb_After
	if !HasMethod(OthersFn, "Call")
		OthersFn := EmulationPicker_Open
	if !HasMethod(SavedFn, "Call")
		SavedFn := () => SourceStore_Saved(SourceStore_SharedSettings(), _ConfigDir, _LAY_ComposedText(_ConfigDir))
	if !HasMethod(EmulateSavedFn, "Call")
		EmulateSavedFn := (File) => _LAY_EmulateSaved(File, ErrorFn)
	ComposerId := LayoutRegistry_Composer()["id"]
	Current := LayoutManager_ActiveId(FeaturesSource)
	Choices := _LAY_EmulationCatalogue(Current, Index, Installed, &Fallback)
	DownloadFirst := Map()
	for Pair in Choices
		if Pair.Length >= 3 && Pair[3]
			DownloadFirst[Pair[1]] := true
	Shown := ""
	; One call per choice owns its id: a closure over the loop variable would
	; see its last value.
	ChooseAction(Id) {
		; A missing copy, or the chosen one the boot found unusable, is (re)installed:
		; choosing it again is the repair the boot no longer does on its own.
		NeedsInstall := Id != "" && !_LAY_IsBuiltIn(Id)
			&& Id != ComposerId && (!Installed.Has(Id) || Id == FailedId)
		return (*) => _LAY_ChooseEmulation(Id, SelectFn, ErrorFn, NeedsInstall ? InstallFn : 0,
			Id == Current ? AfterFn : 0)
	}
	Labels := Map()
	for Pair in Choices {
		Labels[Pair[1]] := Pair[2]
		if Pair[1] == Current
			Shown := Pair[2]
	}
	; The picker lists every choice but « None », the menu's first row, with the
	; saved layouts read when it opens, so one saved a moment ago is there.
	PickedFn := () => _LAY_PickerChoices(Choices, Current, ComposerId, Fallback, SavedFn.Call())
	Prefix := _LAY_SavedPrefix()
	ChooseFn := (Id) => SubStr(Id, 1, StrLen(Prefix)) == Prefix
		? EmulateSavedFn.Call(SubStr(Id, StrLen(Prefix) + 1)) : ChooseAction(Id).Call()
	; One single-choice group: « None » and the quick choices, exactly one ticked
	; (a Win32 tray draws the tick the Linux tray draws as a radio).
	Items := [Map("label", Labels[""], "checked", Current == "", "action", ChooseAction(""))]
	for Id in EmulationRecents_Quick(Current, EmulationRecents_Read(FeaturesSource), (Id) => Labels.Has(Id) && (Id == Current || !DownloadFirst.Has(Id)))
		Items.Push(Map("label", Labels[Id], "checked", Id == Current, "action", ChooseAction(Id)))
	; « Others… » and the separator before it are the menu manifest's rows.
	Others := MenuRenderer_TemplateRows("layout_emulation_others_commands",
		Map(MenuCommand.LAYOUT_EMULATION_OTHERS, (*) => OthersFn.Call(PickedFn, ChooseFn)), Map(), Map())
	if !(Others is Array)
		throw Error("The menu manifest refused layout_emulation_others_commands.")
	for Row in Others
		Items.Push(Row)
	; A chosen layout the boot could not emulate stays ticked and named, as macOS
	; and Linux show their emulation status error.
	if (Current != "" && FailedId == Current)
		Shown .= " — " . t("menu.layout.emulation_failed")
	return [Map("label", LabelValue(t("menu.layout.emulated_layout"), Shown), "items", Items)]
}

; The picker id of a saved layout source: this prefix and its file name, which
; no registry id can spell (registry ids hold no colon); as menu.lua SAVED_PREFIX.
_LAY_SavedPrefix() => "saved:"

; Why a saved layout source is greyed in the picker, as menu.lua SAVED_REASONS.
_LAY_SavedReasons() {
	static Reasons := Map(
		"not_compiled", "emulation_picker.reason.not_compiled",
		"refused", "emulation_picker.reason.refused",
		"unreadable", "emulation_picker.reason.unreadable")
	return Reasons
}

/**
 * The picker's choices, as menu.lua picker_choices: the built-in variants, the
 * saved layout sources by name (greyed with why when Windows cannot emulate
 * them), then the registry layouts; « None » is the menu's first row.
 * @param {Array} Choices [id, label, download first] rows, « None » first, then the
 *   two built-ins; the third item, absent for false, greys a layout to install first.
 * @param {String} Current The emulated layout id.
 * @param {String} ComposerId The composed layout's id.
 * @param {Boolean} Fallback Whether the last pair names a current layout absent from the catalogue.
 * @param {Array} Saved SourceStore_Saved's entries.
 * @returns {Array} Maps { id, label, current, disabled?, reason? }.
 */
_LAY_PickerChoices(Choices, Current, ComposerId, Fallback, Saved) {
	Pairs := []
	SavedCurrent := false
	for Entry in Saved {
		Row := Map("id", _LAY_SavedPrefix() . Entry["file"], "label", Entry["name"],
			"current", Current == ComposerId && Entry["composed"] && Entry["emulable"])
		if !Entry["emulable"] {
			if !_LAY_SavedReasons().Has(Entry["reason"])
				throw ValueError("A saved layout source is greyed for an unknown reason.", -1, Entry["reason"])
			Row["disabled"] := true
			Row["reason"] := t(_LAY_SavedReasons()[Entry["reason"]])
		}
		SavedCurrent := SavedCurrent || Row["current"]
		Pairs.Push([Row, Row["label"]])
	}
	Picked := []
	for Index, Pair in Choices {
		; The composed layout in force is named by the saved source it types.
		Unnamed := Fallback && Index == Choices.Length && SavedCurrent
		if Pair[1] != "" && !Unnamed {
			Row := Map("id", Pair[1], "label", Pair[2],
				"current", Pair[1] == Current && !(SavedCurrent && Pair[1] == ComposerId))
			if Pair.Length >= 3 && Pair[3] {
				Row["current"] := false
				Row["disabled"] := true
				Row["reason"] := t("emulation_picker.reason.download_first")
			}
			Picked.Push(Row)
		}
		; After « None » and the two built-in variants.
		if Index == 3
			for Sorted in _LAY_SortByName(Pairs)
				Picked.Push(Sorted[1])
	}
	return Picked
}

; The source stored in the composer's slot, "" when none: the saved source it
; equals is the one the composed layout types.
_LAY_ComposedText(ConfigDir) {
	Composer := LayoutRegistry_Composer()
	Path := LayoutRegistry_ComposerDir(ConfigDir) . Composer["source_file"]
	if !FileExist(Path)
		return ""
	Text := FSReadUtf8ExactBounded(Path, Composer["max_source_bytes"])
	return Text is String ? Text : ""
}

/**
 * Emulates one saved layout source: what the layout editor compiled from it is
 * stored in the composer's slot and the composed layout becomes the emulated
 * one, as « Emulate without installing » does (LayoutComposer_Handle checks it
 * again). The selection then completes through the reload handoff.
 * @param {String} File The source's file name, as SourceStore_Saved lists it.
 * @param {Func} ErrorFn ErrorFn(Message) tells a refusal the selection reports later.
 * @param {Func} HandleFn Test seam with LayoutComposer_Handle's contract.
 * @returns {Boolean} Whether the emulation was started.
 */
_LAY_EmulateSaved(File, ErrorFn, HandleFn := 0) {
	global _ConfigDir
	if !HasMethod(HandleFn, "Call")
		HandleFn := LayoutComposer_Handle
	LoggerInfo("Layout", "Choosing the saved layout source '{1}' to emulate from the menu.", File)
	try Payload := SourceStore_SavedPayload(SourceStore_SharedSettings(), _ConfigDir, File)
	catch as Err {
		LoggerError("Layout", "The saved layout source '{1}' cannot be emulated: {2}", File, Err.Message)
		return false
	}
	Returned := false, Failed := false
	; The composer reports to the layout manager page; here its result is the
	; menu's: a refusal before the selection returns makes the picker say so, a
	; later one (the reload refusing it) is told as the menu tells a refusal.
	Push(Name, Data) {
		if Name != "composerResult" {
			_LayMgrWeb_Push(Name, Data)
			return
		}
		Ok := Data["ok"]
		if (Ok is LayMgrJsonBool) && Ok.Value
			return
		LoggerError("Layout", "The saved layout source '{1}' was not emulated ({2}): {3}", File, Data["code"],
			Data["detail"])
		if Returned
			ErrorFn.Call(t("menu.layout.emulation_not_saved"))
		else
			Failed := true
	}
	Accepted := HandleFn.Call("composer_emulate", Payload, Map("push", Push))
	; A failure reported from here on comes from the reload, after this returned.
	Returned := true
	return Accepted == true && !Failed
}

; Registry choices by display name, so the list reads alphabetically.
_LAY_SortByName(Pairs) {
	Sorted := []
	for Pair in Pairs {
		Position := Sorted.Length + 1
		while Position > 1 && StrCompare(Pair[2], Sorted[Position - 1][2], "Locale") < 0
			Position -= 1
		Sorted.InsertAt(Position, Pair)
	}
	return Sorted
}

; Selects one emulation choice from the menu and tells a refusal. A layout that
; is not installed is installed first; when it is already the chosen one, the
; install reloads the emulation instead of selecting it again.
; @param InstallFn {Func|Integer} InstallFn(Id, OnDone), or 0 when installed.
; @param AfterFn {Func|Integer} AfterFn(Id, Action, OnDone) for the chosen layout, or 0.
_LAY_ChooseEmulation(Id, SelectFn, ErrorFn, InstallFn := 0, AfterFn := 0) {
	try LoggerInfo("Layout", "Choosing the layout to emulate '{1}' from the menu.", Id == "" ? "none" : Id)
	if HasMethod(InstallFn, "Call") {
		LoggerInfo("Layout", "'{1}' is not installed; installing it before it is emulated.", Id)
		InstallFn.Call(Id, _LAY_OnEmulationInstalled.Bind(Id, SelectFn, ErrorFn, AfterFn))
		return true
	}
	; The emulated layout applies through a reload handoff: the span ends when the
	; handoff is committed, the successor's boot is measured by its own profiler.
	SpanStart := HotPath_SpanTrace("layout.switch")
	Selected := SelectFn.Call(Id)
	HotPath_SpanDone("layout.switch", SpanStart, Selected ? "emulation handoff" : "emulation refused")
	if Selected
		return true
	ErrorFn.Call(t("menu.layout.emulation_not_saved"))
	return false
}

_LAY_OnEmulationInstalled(Id, SelectFn, ErrorFn, AfterFn, Ok, Detail*) {
	if !Ok {
		; LayoutCatalogue_Install logged the failure and its reason.
		ErrorFn.Call(t("menu.layout.install_failed"))
		return
	}
	if HasMethod(AfterFn, "Call") {
		AfterFn.Call(Id, "install", (Reloaded) => Reloaded ? 0 : ErrorFn.Call(t("menu.layout.install_failed")))
		return
	}
	_LAY_ChooseEmulation(Id, SelectFn, ErrorFn)
}

/**
 * Layout > « Input sources »: the layouts installed for the user, the active
 * one ticked, choosing another switching the foreground window to it, as macOS
 * lists and selects its input sources.
 * @param {Func} ChoicesFn Optional port with KLS_Choices' contract.
 * @param {Func} ActiveFn Optional port with KLS_ActiveId's contract.
 * @param {Func} SelectFn Optional port with KLS_Select's contract.
 * @param {Func} ErrorFn Optional port: ErrorFn(Message) tells a refused switch.
 * @param {Func} OpenFn Optional port with KLS_OpenSettings' contract.
 * @returns {Array} Provider rows.
 */
_LAY_ActiveLayoutRows(ChoicesFn := 0, ActiveFn := 0, SelectFn := 0, ErrorFn := 0, OpenFn := 0) {
	if !HasMethod(ChoicesFn, "Call")
		ChoicesFn := KLS_Choices
	if !HasMethod(ActiveFn, "Call")
		ActiveFn := KLS_ActiveId
	if !HasMethod(SelectFn, "Call")
		SelectFn := KLS_Select
	if !HasMethod(ErrorFn, "Call")
		ErrorFn := (Message) => Ui_MsgBox(Message, t("common.error_title"), "Icon!")
	if !HasMethod(OpenFn, "Call")
		OpenFn := KLS_OpenSettings
	Choices := ChoicesFn.Call()
	if (Choices.Length == 0) {
		Rows := MenuRenderer_TemplateRows("layout_active_source_empty_commands",
			Map(MenuCommand.LAYOUT_OPEN_PREFERENCES, (*) => OpenFn.Call()), Map(), Map())
		return Rows is Array ? Rows : []
	}
	Active := ActiveFn.Call()
	; One call per choice owns its id: a closure over the loop variable would
	; see its last value.
	SelectAction(Klid) {
		return (*) => _LAY_SelectActiveLayout(Klid, SelectFn, ErrorFn)
	}
	Rows := []
	for Choice in Choices
		Rows.Push(Map("label", Choice["label"], "checked", Choice["id"] == Active,
			"disabled", Choice["id"] == Active, "action", SelectAction(Choice["id"])))
	return Rows
}

; Switches to one installed layout from the menu and tells a refusal.
_LAY_SelectActiveLayout(Klid, SelectFn, ErrorFn) {
	try LoggerInfo("Layout", "Switching the keyboard layout to {1} from the menu.", Klid)
	SpanStart := HotPath_SpanTrace("layout.switch")
	Result := SelectFn.Call(Klid)
	HotPath_SpanDone("layout.switch", SpanStart,
		((Result is Integer) && Result == 1) ? "input source" : "input source refused")
	if (Result is Integer) && Result == 1
		return 1
	ErrorFn.Call(t("menu.layout.select_failed"))
	return false
}

; List provider: Ergopti base-layer feature only (ergopti_base).
;
; A `list` since 2026-08-07, where both blocks were `dynamic` handlers handed the
; menu object. Every row here is a manifest feature — label, tick and greying all
; derived from the declaration by MenuRowFromManifest — so there was never
; anything for a handler to decide that data could not carry.
_LAY_LayoutFeatureBaseRows() {
	return _LAY_FeatureRows(ConfigKey.LAYOUT_ERGOPTI_BASE)
}

; List provider: the independent Ergopti AltGr layer (ergopti_alt_gr).
; Built-in variant intent belongs to the existing emulation picker; it has no row.
; The rows that work on any layout are declared on their own in the manifest's
; « any layout » section: direct_access_digits.
;
; Named, never « the section minus a list »: a row added to the section later
; fell into that remainder, and the pause switch and its two pickers were drawn
; here a second time, as raw text rows beside the declared layout_switching ones.
_LAY_LayoutFeatureAltGrRows() {
	return _LAY_FeatureRows(ConfigKey.LAYOUT_ERGOPTI_ALT_GR)
}

/**
 * The toggle row of one layout feature.
 * @param {String} Path The feature's canonical path.
 * @returns {Array} The row, or nothing when the feature does not resolve.
 */
_LAY_FeatureRows(Path) {
	Entry := ManifestFindEntryByPath(Path)
	if !(Entry is Map)
		throw Error("The layout feature '" . Path . "' is not declared.")
	Rows := []
	Row := MenuRowFromManifest(Entry, "Layout")
	if Row != ""
		Rows.Push(Row)
	return Rows
}


; ── Hotstrings dynamic handlers ────────────────────────────────────────────────

/** Collects the actual live input/configuration owners before any choice write. */
_LAY_NumberRowRuntime() {
	global Features, KLE_Model, _TrayRootLifecycleEpoch, _LayoutPollRetry
	try {
		Desired := IsSet(Features) && Features is Map ? MasterGateDesiredFeatures(Features) : Map()
		Mode := Desired.Has("layout") && Desired["layout"] is Map ? NumberRowPolicyMode(Desired["layout"].Get(ConfigLeaf.DIRECT_ACCESS_DIGITS, "")) : ""
		Caps := GetKeyState("CapsLock", "T")
		Hkl := NumberRowForegroundLayout()
		return Map("owner", IsSet(Features) ? Features : 0,
			"source", IsSet(KLE_Model) && IsObject(KLE_Model) && KeylayoutEmulation_LayerIsActive(ConfigLeaf.ERGOPTI_BASE) ? KLE_Model : Hkl,
			"native_owner", IsSet(_LayoutPollRetry) ? _LayoutPollRetry : 0,
			"generation", StarSlotState()["configuration_generation"],
			"lifecycle", IsSet(_TrayRootLifecycleEpoch) ? _TrayRootLifecycleEpoch : -1,
			"hkl", Hkl, "platform", "ahk", "mode", Mode,
			"master", IsCategoryGated("Layout") ? true : false,
			"paused", A_IsSuspended ? true : false, "blocked", false,
			"symbols", NumberRowSymbolsCapable(Caps), "caps", Caps,
			"availability", NumberRowAvailability(Hkl, Caps))
	} catch {
		return Map("mode", "", "symbols", false, "blocked", true)
	}
}

/** Retains exact source bytes and verifies stored intent agrees with live owners. */
_LAY_NumberRowSnapshot() {
	global ConfigurationFile, Features
	Snapshot := _LAY_NumberRowRuntime()
	try {
		Snapshot["path"] := ConfigurationFile
		Presence := FSStrictExists(ConfigurationFile)
		Content := Presence ? FSReadUtf8Exact(ConfigurationFile) : ""
		if !(Content is String)
			throw TypeError("Number-row source is not readable.")
		Snapshot["content"] := Content
		Snapshot["presence"] := Presence
		Document := ConfigTomlSourceDocument(Content)
		Desired := MasterGateDesiredFeatures(Features)
		for Path, Expected in Map(ConfigKey.LAYOUT_DIRECT_ACCESS_DIGITS, Snapshot["mode"],
			ConfigKey.LAYOUT_EMULATED_LAYOUT, Desired["layout"].Get(ConfigLeaf.EMULATED_LAYOUT, ""),
			ConfigKey.LAYOUT_ERGOPTI_BASE, Desired["layout"].Get(ConfigLeaf.ERGOPTI_BASE, false),
			"category_enabled.layout", Snapshot["master"]) {
			Read := _TOML_DocumentLookup(Document, StrSplit(Path, "."))
			Value := Read["found"] ? Read["value"] : ManifestDefaultFor(Path)
			if Read["found"] && (Path == ConfigKey.LAYOUT_ERGOPTI_BASE || Path == "category_enabled.layout") && !(Value is TOML_Bool)
				Snapshot["blocked"] := true
			if Value is TOML_Bool
				Value := Value.Value
			if Read["blocked"] || !ManifestValuesEqual(Value, Expected)
				Snapshot["blocked"] := true
		}
		if !_TOML_WriteSourceMatches(ConfigurationFile, Presence, Content)
				|| !NumberRowPolicyIntent(Snapshot, _LAY_NumberRowRuntime(), "native")
			Snapshot["blocked"] := true
	} catch {
		Snapshot["blocked"] := true
	}
	return Snapshot
}

/** Publishes through the existing leased sparse feature owner, with strict ACK. */
_LAY_NumberRowCommit(Expected, Value, WriterFn := 0, RefreshFn := 0, NotifyFn := 0, *) {
	global Features
	Current := _LAY_NumberRowSnapshot()
	if !NumberRowPolicyIntent(Expected, Current, Value)
		return false
	; Choosing an already effective intent must not flush a default into an
	; absent source or claim a persistence acknowledgement for a no-op.
	if StrCompare(Value, Current["mode"], true) == 0
		return false
	try Written := WriteFeatureV2(Features, ConfigKey.LAYOUT_DIRECT_ACCESS_DIGITS, Value, "",
		_LAY_NumberRowWrite.Bind(Expected, Value, WriterFn), NotifyFn)
	catch {
		return false
	}
	if !(Written is Integer) || Written != true
		return false
	if HasMethod(RefreshFn, "Call")
		RefreshFn.Call()
	else
		RebuildTrayMenu()
	return true
}

/** Keeps the raw admitted image through the canonical publisher's own fences. */
_LAY_NumberRowWrite(Expected, Value, WriterFn, Path, Updates) {
	Current := _LAY_NumberRowSnapshot()
	if !NumberRowPolicyIntent(Expected, Current, Current["mode"])
			|| StrCompare(Expected["path"], Path, true) != 0
			|| Expected["presence"] != Current.Get("presence", -1)
			|| StrCompare(Expected["content"], Current.Get("content", ""), true) != 0
		return false
	if Updates.Length != 1 || Updates[1].Section != "layout" || Updates[1].Key != ConfigLeaf.DIRECT_ACCESS_DIGITS
			|| !NumberRowPolicyReady(Current, Value)
		return false
	Update := Updates[1]
	if Update.HasOwnProp("Delete") && Update.Delete {
		if StrCompare(Value, ManifestDefaultFor(ConfigKey.LAYOUT_DIRECT_ACCESS_DIGITS), true) != 0
			return false
	} else if !Update.HasOwnProp("Value") || !(Update.Value is String) || StrCompare(Update.Value, Value, true) != 0
		return false
	if HasMethod(WriterFn, "Call")
		return WriterFn.Call(Path, Updates, Expected["content"], Expected["presence"])
	return _TOML_BatchWriteImpl(Path, Updates, [], "write", Expected["content"], Expected["presence"])
}

/** Supplies only shared choice DATA; each retained callback owns its source. */
_LAY_NumberRowRows(WriterFn := 0, RefreshFn := 0, NotifyFn := 0) {
	Expected := _LAY_NumberRowSnapshot()
	Row := MenuRenderer_ChoiceRow("number_row_policy_rows", MenuCommand.NUMBER_ROW_MODE,
		Map(MenuCommand.NUMBER_ROW_MODE, _LAY_NumberRowChoose.Bind(Expected, WriterFn, RefreshFn, NotifyFn)),
		Map(ConfigKey.LAYOUT_DIRECT_ACCESS_DIGITS, (*) => Expected["mode"]))
	if !(Row is Map) || !Row.Has("items") || !(Row["items"] is Array)
		return []
	Definition := _MR_GetMenuDef("number_row_policy_rows")
	if !(Definition is Array) || Definition.Length != 2 || !(Definition[1] is Map)
			|| !Definition[1].Has("choices") || !(Definition[1]["choices"] is Array)
			|| Definition[1]["choices"].Length != 3
			|| Definition[1]["choices"].Length != Row["items"].Length
		return []
	for Index, Value in ["native", "digits", "symbols"] {
		Choice := Definition[1]["choices"][Index]
		if !(Choice is Map) || !(Row["items"][Index] is Map)
				|| !(Choice.Get("value", 0) is String) || StrCompare(Choice["value"], Value, true) != 0
			return []
	}
	Availability := Expected.Get("availability", 0)
	; The layout poll refreshes the menu when a layout change alters this.
	global _NumberRowMenuSignature
	if Expected.Has("hkl") && Expected.Has("caps")
		_NumberRowMenuSignature := NumberRowMenuSignature(Expected["hkl"], Expected["caps"])
	for Index, Item in Row["items"] {
		Value := Definition[1]["choices"][Index]["value"]
		; An ordering that cannot make the row's base level differ from its
		; Shift level on this layout is greyed with why; the stored choice keeps
		; its tick and says it is not applied (number-row-availability).
		Reason := Value != "native" && Availability is Map ? Availability[Value] : ""
		if Reason != "" {
			Item["disabled"] := true
			Item["disabled_reason_key"] := "platform_reason.number_row_" . Reason
			if StrCompare(Value, Expected["mode"], true) == 0
				Item["label"] := Item["label"] . t("menu.layout.number_row_not_applied")
		} else if !NumberRowPolicyReady(Expected, Value) {
			Item["disabled"] := true
			if Value == "symbols" && !Expected["symbols"]
				Item["disabled_reason_key"] := "platform_reason.number_row_source_unavailable"
			; A closed layout gate makes the stored ordering inert on every layout. It
			; says so in the words of the edge-keys row below, whatever the foreground
			; layout could do once the gate opens (number-row-inert-choice).
			else if !Expected.Get("master", true) && Value != "native"
					&& StrCompare(Value, Expected["mode"], true) == 0 {
				Item["disabled_reason_key"] := "platform_reason.number_row_no_ordering"
				Item["label"] := Item["label"] . t("menu.layout.number_row_not_applied")
			}
		}
	}
	Edges := _LAY_NumberRowEdgesRow(Definition[2], Expected, RefreshFn)
	return Edges is Map ? [Row, Edges] : [Row]
}

; The « also reorder the three edge keys » checkbox, declared after the ordering
; choice. Greyed with why where the edge keys cannot join the ordering in
; effect; while it is ticked there, its label says it is not applied. Its
; state is read live, so a click needs no reload, only the menu refresh.
; @param {Map} Declaration The shared declaration: "path" and "i18n".
; @param {Map} Expected The number-row snapshot of this menu.
; @param {Func} RefreshFn Rebuilds the menu; the tray rebuild when 0.
; @returns {Map|String} The row, or "" for a malformed declaration.
_LAY_NumberRowEdgesRow(Declaration, Expected, RefreshFn := 0) {
	if !(Declaration is Map) || Declaration.Get("type", "") != "check" || Declaration.Get("id", "") != MenuCommand.NUMBER_ROW_EDGES
			|| Declaration.Get("path", "") != ConfigKey.LAYOUT_NUMBER_ROW_REORDER_EDGES || Declaration.Get("i18n", "") == ""
		return ""
	State := NumberRowEdgesState(Expected.Get("hkl", NumberRowForegroundLayout()), Expected.Get("caps", false))
	; The menu shows what the user stored: a closed layout gate empties the live
	; boolean, so the choice is read from the intent view, as the ordering row's.
	Stored := _LAY_NumberRowEdgesStoredChoice()
	Row := Map("label", t(Declaration["i18n"]), "checked", Stored,
		"action", _LAY_NumberRowEdgesToggle.Bind(!Stored, RefreshFn))
	if State["reason"] != "" {
		Row["disabled"] := true
		Row["disabled_reason_key"] := "platform_reason.number_row_" . State["reason"]
		if Stored
			Row["label"] := Row["label"] . t("menu.layout.number_row_not_applied")
	}
	return Row
}

; The edge-keys choice as stored, whether or not the layout gate lets it act.
; @returns {Boolean}
_LAY_NumberRowEdgesStoredChoice() {
	global Features
	Desired := IsSet(Features) && Features is Map ? MasterGateDesiredFeatures(Features) : Map()
	return Desired.Has("layout") && Desired["layout"] is Map && Desired["layout"].Has(ConfigLeaf.NUMBER_ROW_REORDER_EDGES)
		&& Desired["layout"][ConfigLeaf.NUMBER_ROW_REORDER_EDGES] == true
}

_LAY_NumberRowEdgesToggle(Value, RefreshFn, *) {
	global Features
	Written := WriteFeatureV2(Features, ConfigKey.LAYOUT_NUMBER_ROW_REORDER_EDGES, Value)
	if !(Written is Integer) || Written != true
		return false
	try LoggerInfo("Menu", "The edge keys of the number row are {1} the ordering.", Value ? "added to" : "removed from")
	if HasMethod(RefreshFn, "Call")
		RefreshFn.Call()
	else
		RebuildTrayMenu()
	return true
}

/** Binds optional native ports without erasing the selected canonical value. */
_LAY_NumberRowChoose(Expected, WriterFn, RefreshFn, NotifyFn, Value) {
	return _LAY_NumberRowCommit(Expected, Value, WriterFn, RefreshFn, NotifyFn)
}




; ── « Touches de jeu » ─────────────────────────────────────────────────────────

/**
 * Layout > « Touches de jeu » (maintainer decision of 2026-11-26): the same rows
 * as macOS and Linux (common/layouts/engine/emulation/menu.lua game_keys_rows):
 * the global choice as one single-choice group, each choice greyed with its
 * reason where Windows cannot honour it here and the checked choice's limit
 * beneath, then the application last typed in and its own choice, which makes
 * it a game. A game's own submenu ends with the keys that open its chat (game
 * mode until one of them, layouts/engine/keylayout/game_chat_mode.ahk); the
 * global level says how a listed game behaves, and why no QWERTY layout can
 * be switched to when none is installed.
 * @param {Map} FeaturesSource Feature preferences; the live map when omitted.
 * @param {Func} WriteFn Port: WriteFn(Path, Value) persists one leaf, true once written.
 * @param {String} App The application's executable; the one last typed in when omitted.
 * @param {String} Mode "emulation", "installed" or "system"; read live when omitted.
 * @param {String} InstalledKlid The installed Ergopti layout's KLID; read live when omitted.
 * @param {Func} PromptFn Port: PromptFn(Prompt, Title, Default) returns {Result, Value}, Ui_InputBox by default.
 * @param {Boolean} LacksQwerty Whether no QWERTY layout is installed; read live when omitted.
 * @param {Map} Vision The chat detection's ports: "hwnd" (the game's window, 0 for none),
 *   "refused" (the refusal of its looks, "" for none), "capture" (App, Hwnd, WriteFn),
 *   "remove" (App, WriteFn); the live loop's when omitted.
 * @returns {Array} One submenu row holding the choices.
 */
_LAY_GameKeysRows(FeaturesSource := unset, WriteFn := 0, App := unset, Mode := unset, InstalledKlid := unset,
		PromptFn := 0, LacksQwerty := unset, Vision := 0) {
	global Features, _GK_Foreground
	if !IsSet(FeaturesSource)
		FeaturesSource := Features
	if !HasMethod(WriteFn, "Call")
		WriteFn := _LAY_GameKeysWrite
	if !IsSet(App)
		App := _GK_Foreground["app"]
	if !IsSet(InstalledKlid)
		InstalledKlid := GameKeys_InstalledKlid()
	if !IsSet(Mode)
		Mode := _LAY_GameKeysMode(InstalledKlid)
	Settings := GameKeys_Resolve(FeaturesSource)
	Installed := InstalledKlid != "" && GameKeys_EmulatesErgopti()
	Choose(Path, Value) => (*) => WriteFn.Call(Path, Value)
	; The choice vocabulary's labels, "" being « like the other applications »:
	; the rows are this list provider's data, as the emulation choices are.
	Labels := Map("", t("menu.layout.game_keys_app_default"))
	for Choice in GameKeys_Choices()
		Labels[Choice] := t("menu.layout.game_keys." . Choice)
	ChoiceRow(Choice, Checked, Game, Action) {
		Route := GameKeys_Route("windows", Mode, Choice, Map("installed_layout", Installed, "game", Game))
		Row := Map("label", Labels[Choice], "checked", Checked, "action", Action, "route", Route)
		if !Route["available"]
			Row["disabled"] := true, Row["disabled_reason_key"] := Route["reason_key"]
		return Row
	}
	Items := []
	Note := ""
	for Choice in GameKeys_Choices() {
		Row := ChoiceRow(Choice, Choice == Settings["choice"], false, Choose(ConfigKey.LAYOUT_GAME_KEYS, Choice))
		if Row["checked"]
			Note := Row["route"]["note_key"]
		Row.Delete("route")
		Items.Push(Row)
	}
	if Note != ""
		Items.Push(Map("label", t(Note), "disabled", true))
	; How a listed game behaves, and what Windows cannot do of it here.
	ChatSettings := GameChat_Resolve(FeaturesSource)
	Items.Push(Map("label", Format(t("menu.layout.game_chat_help"), "AltGr+" . GameChat_Label(ChatSettings["resync_key"])),
		"disabled", true))
	; Why no QWERTY layout can be switched to: the menu manifest's row.
	if IsSet(LacksQwerty) ? LacksQwerty : GameChatMode_LacksQwerty() {
		Reason := MenuRenderer_TemplateRows("game_chat_no_qwerty_frame", Map(), Map(), Map())
		if !(Reason is Array)
			throw Error("The menu manifest refused game_chat_no_qwerty_frame.")
		for Row in Reason
			Items.Push(Row)
	}
	if App == "" {
		NoApp := t("menu.layout.game_keys_no_app")
		Items.Push(Map("label", NoApp, "disabled", true))
	} else {
		Chosen := GameKeys_ChoiceFor(Settings, "windows", App)
		Own := Chosen["overridden"] ? Chosen["choice"] : ""
		AppItems := [Map("label", Labels[""], "checked", Own == "",
			"action", Choose(ConfigKey.LAYOUT_GAME_KEYS_APPS, GameKeys_AppsWith(Settings, "windows", App, "")))]
		for Choice in GameKeys_Choices() {
			Row := ChoiceRow(Choice, Choice == Own, true,
				Choose(ConfigKey.LAYOUT_GAME_KEYS_APPS, GameKeys_AppsWith(Settings, "windows", App, Choice)))
			Row.Delete("route")
			AppItems.Push(Row)
		}
		; A listed game: the keys that open its chat, after a separator, both the
		; menu manifest's rows; this provider supplies the command and the keys.
		if Own != "" {
			ChatKeys := GameChat_Format(GameChat_KeysFor(ChatSettings, "windows", App)["codes"])
			ChatRows := MenuRenderer_TemplateRows("game_chat_app_keys_controls",
				Map(MenuCommand.GAME_CHAT_APP_KEYS, (*) => _LAY_GameChatEditKeys(ChatSettings, App, WriteFn, PromptFn)),
				Map("game_chat_app_keys_caption", (*) => ChatKeys), Map())
			if !(ChatRows is Array)
				throw Error("The menu manifest refused game_chat_app_keys_controls.")
			for Row in ChatRows
				AppItems.Push(Row)
			for Row in _LAY_GameChatVisionRows(FeaturesSource, App, WriteFn, Vision)
				AppItems.Push(Row)
		}
		Shown := Labels[Own]
		; The row names the application, not its executable file: « windowsterminal »
		; reads as a name, « windowsterminal.exe » as a file.
		AppName := RegExReplace(App, "i)\.exe$")
		Items.Push(Map("label", LabelValue(Format(t("menu.layout.game_keys_app"), AppName), Shown), "items", AppItems))
	}
	return [Map("label", LabelValue(t("menu.layout.game_keys"), Labels[Settings["choice"]]),
		"items", Items)]
}

/**
 * A listed game's chat detection rows (phase 2): capture its open chat box, or
 * stop detecting it; a game whose looks were refused says why, greyed,
 * first. Every row is a menu manifest template.
 * @param {Map} FeaturesSource
 * @param {String} App The game's executable.
 * @param {Func} WriteFn WriteFn(Path, Value) persists one leaf.
 * @param {Map} Vision The ports _LAY_GameKeysRows documents; the live loop's when 0.
 * @returns {Array}
 */
_LAY_GameChatVisionRows(FeaturesSource, App, WriteFn, Vision := 0) {
	if !(Vision is Map) {
		Last := GameChatMode_LastGame()
		Vision := Map("hwnd", GameKeys_AppKey("windows", Last["app"]) == GameKeys_AppKey("windows", App) ? Last["hwnd"] : 0,
			"refused", GameChatVisionLoop_Refused(App),
			"capture", (A, H, W) => GameChatVisionLoop_BeginCapture(A, H, W),
			"remove", (A, W) => GameChatVisionLoop_Remove(A, W))
	}
	Rows := []
	if Vision["refused"] != "" {
		Refused := MenuRenderer_TemplateRows("game_chat_vision_refused_frame", Map(),
			Map("game_chat_vision_refused_caption", (*) => t(GameChatVision_ReasonKey(Vision["refused"]))), Map())
		if !(Refused is Array)
			throw Error("The menu manifest refused game_chat_vision_refused_frame.")
		for Row in Refused
			Rows.Push(Row)
	}
	if !IsObject(GameChatVision_RefFor(GameChatVision_Resolve(FeaturesSource), "windows", App)) {
		; The game's window is known once it was in front since the driver started.
		Commands := MenuRenderer_TemplateRows("game_chat_vision_capture_controls",
			Map(MenuCommand.GAME_CHAT_VISION_CAPTURE, (*) => Vision["capture"].Call(App, Vision["hwnd"], WriteFn)),
			Map("game_chat_vision_window_known", (*) => Vision["hwnd"] ? true : false), Map())
		if !(Commands is Array)
			throw Error("The menu manifest refused game_chat_vision_capture_controls.")
	} else {
		Commands := MenuRenderer_TemplateRows("game_chat_vision_remove_controls",
			Map(MenuCommand.GAME_CHAT_VISION_REMOVE, (*) => Vision["remove"].Call(App, WriteFn)), Map(), Map())
		if !(Commands is Array)
			throw Error("The menu manifest refused game_chat_vision_remove_controls.")
	}
	for Row in Commands
		Rows.Push(Row)
	return Rows
}

; Which Ergopti types now: the emulation, the installed Ergopti layout in front, or neither.
_LAY_GameKeysMode(InstalledKlid) {
	global Features
	if KeylayoutEmulation_IsActive() || GameKeys_EmulatesErgopti()
		return "emulation"
	if InstalledKlid != "" && KLS_ActiveId() == InstalledKlid
		return "installed"
	return "system"
}

/**
 * Asks for the keys that open a game's chat and stores them: an empty answer
 * gives the game the default keys again, a token that names no chat key is
 * refused with the reason and asked again.
 * @param {Map} ChatSettings GameChat_Resolve's result.
 * @param {String} App The game's executable.
 * @param {Func} WriteFn WriteFn(Path, Value) persists one leaf.
 * @param {Func} PromptFn PromptFn(Prompt, Title, Default) returns {Result, Value}; Ui_InputBox when 0.
 * @returns {Boolean} Whether new keys were stored.
 */
_LAY_GameChatEditKeys(ChatSettings, App, WriteFn, PromptFn := 0) {
	if !HasMethod(PromptFn, "Call")
		PromptFn := (Prompt, Title, Default) => Ui_InputBox(Prompt, Title, "w420 h170", Default)
	AppName := RegExReplace(App, "i)\.exe$")
	Keys := GameChat_KeysFor(ChatSettings, "windows", App)
	Default := Keys["own"] ? GameChat_Format(Keys["codes"]) : ""
	Prompt := Format(t("menu.layout.game_chat_prompt"), AppName, GameChat_Format(ChatSettings["default_keys"]))
	Loop {
		Answer := PromptFn.Call(Prompt, t("menu.layout.game_chat_keys"), Default)
		if Answer.Result != "OK"
			return false
		if Trim(Answer.Value) == "" {
			Codes := 0
			break
		}
		Parsed := GameChat_Parse(Answer.Value)
		if IsObject(Parsed["codes"]) {
			Codes := Parsed["codes"]
			break
		}
		Prompt := Format(t("menu.layout.game_chat_invalid"), Parsed["bad"]) . "`n`n"
			. Format(t("menu.layout.game_chat_prompt"), AppName, GameChat_Format(ChatSettings["default_keys"]))
		Default := Answer.Value
	}
	Written := WriteFn.Call(ConfigKey.LAYOUT_GAME_CHAT_KEYS, GameChat_AppsWith(ChatSettings, "windows", App, Codes))
	return (Written is Integer) && Written == true
}

; Persists one « Touches de jeu » leaf, then redraws the menu with it.
_LAY_GameKeysWrite(Path, Value) {
	global Features
	Written := WriteFeatureV2(Features, Path, Value)
	if !(Written is Integer) || Written != true
		return false
	GameKeys_Invalidate()
	try LoggerInfo("Menu", "Game keys updated ({1}).", Path)
	RebuildTrayMenu()
	return true
}
