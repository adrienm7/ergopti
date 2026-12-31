; tests/unit/hotstrings/engine/catalogue/test_word_expander_commands.ahk

; ==============================================================================
; MODULE: Shared Word-Expander Commands
; DESCRIPTION:
; The word-expander and custom word-expander commands, the hotstring delay
; settings and the colored preview checks replay the shared declarations
; through their native transaction owners.
; ==============================================================================

#Requires AutoHotkey v2.0





_HSDT_ControlCorpus() {
	global _SharedDir
	return JsonParse(FSReadUtf8Exact(_SharedDir . "\tests\corpus\menus\word_expander_controls.json"))
}

_HSDT_ControlSetAll(Enable, Writer, *) {
	return _HS_DelimSetAll(Enable, Writer, _HSDT_Notify)
}

_HSDT_ControlRestore(Writer, *) {
	return _HS_DelimReset(Writer, _HSDT_Notify)
}

_HSDT_ControlCommands(Writer) {
	return Map(
		"word_expanders_enable_all", _HSDT_ControlSetAll.Bind(true, Writer),
		"word_expanders_disable_all", _HSDT_ControlSetAll.Bind(false, Writer),
		"word_expanders_restore", _HSDT_ControlRestore.Bind(Writer))
}

_HSDT_NativeControlMenu(Writer) {
	return _HS_WordExpanderRows(_HSDT_ControlCommands(Writer))[1]["submenu"]
}

_HSDT_NativeControlCallback(Built, Position) {
	global _MenuDispatchCallbacks
	Id := DllCall("GetMenuItemID", "ptr", Built.Handle, "int", Position, "uint")
	Assert(_MenuDispatchCallbacks.Has(Id), "the declared control uses the actual native dispatcher")
	return _MenuDispatchCallbacks[Id]
}

; The corpus states space, slash and a personal delimiter x; this seed starts them
; as the corpus's "initial" row and adds a personal, consumed currency sign.
_HSDT_ControlSeed(Name) {
	_HSDT_Seed(Name, '[hotstrings.terminator_states]`nspace = false`nslash = true`ncustom_x = false`n'
		. '[[hotstrings.terminators]]`nkey = "custom_x"`nchar = "x"`nlabel = "x"`nconsume = false`n'
		. '[[hotstrings.terminators]]`nkey = "keep"`nchar = "¤"`nlabel = "Keep"`nconsume = true`n')
}

_HSDT_SharedControlMatrix() {
	global HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS
	Corpus := _HSDT_ControlCorpus()
	AssertEqual(3, Corpus["rows"].Length, "every independent control must execute")
	Modes := ["enable_all", "disable_all", "restore"]
	Saved := _HSDT_SaveState()
	try {
		for Index, Expected in Corpus["rows"] {
			_HSDT_ControlSeed("shared-control-" . Index)
			Built := _HSDT_NativeControlMenu(_HSDT_AcceptWriter)
			try {
				for Position, Row in Corpus["rows"] {
					AssertEqual(t(Row["i18n"]), _CTC_LabelAt(Built, Position - 1))
					AssertFalse(_CTC_IsChecked(Built, Position - 1), "a bulk command is not a switch")
				}
				Callback := _HSDT_NativeControlCallback(Built, Index - 1)
				AssertTrue(Callback.Call(), "the actual owned delimiter transaction must acknowledge")
				State := Corpus["delimiter_states"][Modes[Index]]
				Word := HotstringsGetWordDelimiters()
				AssertEqual(State["space"], InStr(Word, " ") > 0)
				AssertEqual(State["slash"], InStr(Word, "/") > 0)
				AssertEqual(State["custom_x"], InStr(Word, "x") > 0)
				AssertTrue(InStr(Word, "¤") > 0, "personal delimiters survive")
				AssertTrue(InStr(HotstringsGetConsumedDelimiters(), "¤") > 0, "personal consumption survives")
				AssertEqual(Word, HSE_WORD_TERMINATORS)
				AssertEqual(HotstringsGetConsumedDelimiters(), HSE_CONSUMED_DELIMITERS)
			} finally _CTC_ReleaseMenu(Built)
		}
	} finally _HSDT_Restore(Saved)
}
Test("word expanders: shared native controls replay the independent state corpus", _HSDT_SharedControlMatrix)

_HSDT_SharedControlOrderAndRefusal() {
	global HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS
	global _HSDT_WriteCalls, _HSDT_NotifyCalls
	Definitions := _MR_GetManifestRoot()["word_expanders_menu"]
	SavedDefinitions := Definitions.Clone()
	Corpus := _HSDT_ControlCorpus()
	Saved := _HSDT_SaveState()
	try {
		Definitions[1] := SavedDefinitions[3]
		Definitions[3] := SavedDefinitions[1]
		_HSDT_ControlSeed("shared-control-refusal")
		SeededWord := HSE_WORD_TERMINATORS, SeededConsumed := HSE_CONSUMED_DELIMITERS
		Built := _HSDT_NativeControlMenu(_HSDT_FalseWriter)
		try {
			AssertEqual(t(Corpus["rows"][3]["i18n"]), _CTC_LabelAt(Built, 0))
			AssertEqual(t(Corpus["rows"][2]["i18n"]), _CTC_LabelAt(Built, 1))
			AssertEqual(t(Corpus["rows"][1]["i18n"]), _CTC_LabelAt(Built, 2))
			Callback := _HSDT_NativeControlCallback(Built, 0)
			AssertFalse(Callback.Call(), "the reordered restore must retain the real writer refusal")
			AssertEqual(SeededWord, HSE_WORD_TERMINATORS)
			AssertEqual(SeededConsumed, HSE_CONSUMED_DELIMITERS)
			AssertEqual(1, _HSDT_WriteCalls)
			AssertEqual(0, _HSDT_NotifyCalls)
		} finally _CTC_ReleaseMenu(Built)
	} finally {
		for Index, Row in SavedDefinitions
			Definitions[Index] := Row
		_HSDT_Restore(Saved)
	}
}
Test("word expanders: shared ordering retains the actual native owner refusal", _HSDT_SharedControlOrderAndRefusal)


; A pause stops typing, not configuration (EDD-1): a control rendered before a
; pause still commits once the driver is suspended (edd1-paused-writes).
_HSDT_SharedControlCommitsWhileSuspended() {
	Saved := _HSDT_SaveState()
	WasSuspended := A_IsSuspended
	Built := 0
	try {
		Suspend(false)
		_HSDT_ControlSeed("shared-control-delayed-pause")
		Built := _HSDT_NativeControlMenu(_HSDT_AcceptWriter)
		Callback := _HSDT_NativeControlCallback(Built, 0)
		Suspend(true)
		AssertTrue(Callback.Call(), "a suspended driver still commits the delimiter control")
	} finally {
		Suspend(WasSuspended)
		if Built is Menu
			_CTC_ReleaseMenu(Built)
		_HSDT_Restore(Saved)
	}
}
Test("word expanders: shared native controls commit while suspended (edd1-paused-writes)", _HSDT_SharedControlCommitsWhileSuspended)


_HSDT_CustomDeleteCorpus() {
	global _SharedDir
	Path := _SharedDir . "\tests\corpus\menus\word_expander_custom_controls.json"
	Corpus := JsonParse(FSReadUtf8Exact(Path))
	Assert(Corpus is Map, "the independent custom-delimiter corpus must be readable")
	AssertEqual(1, Corpus["rows"].Length)
	return Corpus
}

_HSDT_DeclaredCustomDeleteReceipts() {
	Corpus := _HSDT_CustomDeleteCorpus()
	for Mode in ["ack", "refused", "paused"] {
		Seen := Map("ready", true, "calls", 0)
		Expected := Corpus["rows"][1]
		; The typed record owner is exercised by the record suite; here the shared
		; declaration is proven to reach the owner, and only when it is ready.
		Command := ((Outcome, *) => (Seen["calls"] += 1, Outcome == "ack" ? 1 : 0)).Bind(Mode)
		Row := MenuRenderer_CommandRow(Corpus["section"], Expected["id"],
			Map(Expected["id"], Command), Map(Expected["ready"], (*) => Seen["ready"]))
		Assert(Row is Map, "the declared provider supplies the actual native row")
		AssertEqual(t(Expected["i18n"]), Row["label"])
		if Mode == "paused"
			Seen["ready"] := false
		Committed := Row["action"].Call()
		AssertEqual(Mode == "ack", Committed)
		AssertEqual(Mode == "paused" ? 0 : 1, Seen["calls"])
	}
}
Test("custom word expanders: declared Delete retains native ACK, refusal and delayed pause",
	_HSDT_DeclaredCustomDeleteReceipts)

_HSDT_CustomProviderOwnsDeclaredDelete() {
	Body := _DriverFuncBody("_HS_WordExpanderRows")
	Assert(Body != "", "the actual custom-delimiter provider must exist")
	Assert(InStr(Body, 'MenuRenderer_CommandRow("word_expander_custom_menu", "word_expander_delete"'))
	Assert(InStr(Body, "_HS_DelimRemoveRecord(Captured)"), "the shared row retains its captured native target owner")
	AssertFalse(InStr(Body, 't("menu.hotstrings.delete_delimiter")'),
		"a native fixed label cannot override the canonical command declaration")
}
Test("custom word expanders: actual provider consumes its shared Delete declaration",
	_HSDT_CustomProviderOwnsDeclaredDelete)


_HSDT_CustomAddCorpus() {
	global _SharedDir
	Corpus := JsonParse(FSReadUtf8Exact(_SharedDir . "\tests\corpus\menus\word_expander_add_controls.json"))
	Assert(Corpus is Map, "the independent Add command corpus must be readable")
	return Corpus
}

_HSDT_DeclaredCustomAddReceipts() {
	Corpus := _HSDT_CustomAddCorpus()
	for Mode in ["ack", "refused", "paused"] {
		Ready := Map("value", true, "calls", 0)
		Command := ((Outcome, *) => (Ready["calls"] += 1, Outcome == "ack" ? 1 : 0)).Bind(Mode)
		Row := MenuRenderer_CommandRow(Corpus["section"], Corpus["id"],
			Map(Corpus["id"], Command), Map(Corpus["ready"], (*) => Ready["value"]))
		Assert(Row is Map, "the Add declaration supplies an actual native command row")
		AssertEqual(t(Corpus["i18n"]), Row["label"])
		if Mode == "paused"
			Ready["value"] := false
		Committed := Row["action"].Call()
		AssertEqual(Mode == "ack", Committed)
		AssertEqual(Mode == "paused" ? 0 : 1, Ready["calls"])
	}
}
Test("custom word expanders: declared Add retains native ACK, refusal and held pause",
	_HSDT_DeclaredCustomAddReceipts)

; The Add dialog is configuration: it opens while suspended (EDD-1). The unit
; runner cannot wait on a real dialog, so the entry's own body is checked.
_HSDT_AddEntryIgnoresSuspension() {
	Entry := _DriverFuncBody("_HS_DelimAddCustom")
	Assert(Entry != "", "the actual modal owner must exist before native delivery")
	AssertFalse(InStr(_DriverMaskNonCode(&Entry), "A_IsSuspended"), "the Add dialog must not read the suspension")
	Commit := _DriverFuncBody("_HS_DelimAddRecordCommit")
	AssertFalse(InStr(_DriverMaskNonCode(&Commit), "A_IsSuspended"), "the typed commit must not read the suspension")
}
Test("custom word expanders: the Add entry ignores the suspension (edd1-paused-writes)",
	_HSDT_AddEntryIgnoresSuspension)

_HSDT_CustomAddProviderKeepsPostModalAdmission() {
	Provider := _DriverFuncBody("_HS_WordExpanderRows")
	Owner := _DriverFuncBody("_HS_DelimAddCustom")
	RecordCommit := _DriverFuncBody("_HS_DelimAddRecordCommit")
	Assert(Provider != "" && Owner != "" && RecordCommit != "",
		"the provider, modal owner and typed commit owner must exist")
	Assert(InStr(Provider, 'MenuRenderer_CommandRow("word_expander_custom_menu", "word_expander_add"'))
	AssertFalse(InStr(Provider, 'Map("label", t("menu.hotstrings.add_delimiter")'),
		"the native provider must not replace the canonical Add label")
	_HSDT_AssertPostModalRecordAdmission(Owner)
	RecordCode := _DriverMaskNonCode(&RecordCommit)
	Assert(InStr(RecordCode, "HotstringsTerminatorRecordCharacter(Char)")
		&& InStr(RecordCode, "Consume is Integer"),
		"the typed commit must retain scalar and consume-type admission")
	AssertEqual(1, _HSDT_PostModalCodeCount(RecordCode, "\bHotstringsTerminatorRecordsEdit\("),
		"the typed commit must acquire exactly one actual record transaction")
	ClosePosition := InStr(Owner, 'finally _HS_DelimAddGui := ""')
	Assert(ClosePosition > 0, "the real close receipt must exist before deriving mutations")
	Cancel := '`tif (!Result.OK or Result.Char == "") {`n`t`treturn false`n`t}`n'
	NoCancel := StrReplace(Owner, Cancel, "", true, &CancelReplacements, 1)
	AssertEqual(1, CancelReplacements, "the mutant removes only the actual canceled-result gate")
	_HSDT_ExpectPostModalRefusal(NoCancel, "canceled and empty native results must remain unpublished")
	TypedCall := "return _HS_DelimAddRecordCommit(Result.Char, Result.Consume)"
	LegacyCall := "return _HS_DelimToggleEntry(Result.Char)"
	WrongOwner := StrReplace(Owner, TypedCall, LegacyCall, true, &CommitReplacements, 1)
	AssertEqual(1, CommitReplacements, "the mutant redirects the actual typed transaction once")
	_HSDT_ExpectPostModalRefusal(WrongOwner, "the modal result must acquire exactly one typed record owner")
	CommentOnly := StrReplace(Owner, TypedCall, "; " . TypedCall, true, &CommentReplacements, 1)
	AssertEqual(1, CommentReplacements, "the comment mutant removes the only executable typed transaction")
	_HSDT_ExpectPostModalRefusal(CommentOnly, "the modal result must acquire exactly one typed record owner")
}

; Native close admission and its typed destination share one ordered source body.
; Code masking prevents prose or a removed call left in a comment from passing.
_HSDT_AssertPostModalRecordAdmission(ModalSource) {
	Assert(ModalSource != "", "the native modal owner must not be empty")
	ModalCode := _DriverMaskNonCode(&ModalSource)
	ClosePattern := "m)^[ `t]*finally[ `t]+_HS_DelimAddGui[ `t]*:=[ `t]*$"
	CommitPattern := "m)^[ `t]*return _HS_DelimAddRecordCommit\(Result\.Char, Result\.Consume\)[ `t]*$"
	AssertEqual(1, _HSDT_PostModalCodeCount(ModalCode, ClosePattern),
		"the native dialog must have one actual close receipt")
	Assert(_HSDT_PostModalCodeCount(ModalCode, CommitPattern) == 1,
		"the modal result must acquire exactly one typed record owner")
	ClosePosition := RegExMatch(ModalCode, ClosePattern)
	CommitPosition := RegExMatch(ModalCode, CommitPattern)
	CancelPosition := RegExMatch(ModalCode,
		"m)^[ `t]*if \(!Result\.OK or Result\.Char ==[ `t]*\) \{[ `t]*`n[ `t]*return false[ `t]*`n[ `t]*\}")
	Assert(ClosePosition > 0 && CancelPosition > ClosePosition && CommitPosition > CancelPosition,
		"canceled and empty native results must remain unpublished")
	AssertFalse(InStr(ModalCode, "_HS_DelimAddCustomCommit("),
		"the native record dialog must not publish an anonymous delimiter string")
}

_HSDT_PostModalCodeCount(ModalCode, Pattern) {
	RegExReplace(ModalCode, Pattern, "", &ModalMatches)
	return ModalMatches
}

_HSDT_ExpectPostModalRefusal(ModalSource, ExpectedMessage) {
	try {
		_HSDT_AssertPostModalRecordAdmission(ModalSource)
	} catch as Refusal {
		AssertEqual(ExpectedMessage, Refusal.Message,
			"the actual source mutation must fail at its independent admission assertion")
		return
	}
	Assert(false, "the weakened native modal source must be refused")
}
Test("custom word expanders: actual Add dialog checks its result after its native close receipt",
	_HSDT_CustomAddProviderKeepsPostModalAdmission)


; The Windows rows of the shipped delays frame, read from the manifest file
; itself rather than from the loaded root that the tests below mutate.
; @return {Array} The frame entries visible on "ahk", in declared order.
_HSDT_ShippedAhkDelayFrame() {
	global _SharedDir
	Root := JsonParse(FSReadUtf8Exact(_SharedDir . "\menu\_generated\menu_manifest.json"))
	Frame := []
	for Entry in Root["hotstrings_delays_frame"]
		if _MR_IsForAhk(Entry)
			Frame.Push(Entry)
	Assert(Frame.Length > 0, "the shipped delays frame declares Windows rows")
	return Frame
}

_HSDT_DeclaredDelayConfigCommand() {
	global _SharedDir
	Corpus := JsonParse(FSReadUtf8Exact(_SharedDir . "\tests\corpus\menus\delays_settings_command.json"))
	Assert(Corpus is Map)
	Root := _MR_GetManifestRoot()
	Rows := Root[Corpus["section"]]
	OriginalLabel := Rows[1]["i18n"]
	Observations := Map("opens", 0)
	try {
		Rows[1]["i18n"] := "button.ok"
		Provider := _HS_DelaysColorsRows(_HSDT_ObserveDelayWindow.Bind(Observations))
		Items := Provider[1]["items"]
		AssertEqual(t("button.ok"), Items[1]["label"], "the actual provider owns no fixed command label")
		AssertEqual(true, Items[2]["separator"])
		AssertEqual(_HSDT_ShippedAhkDelayFrame().Length, Items.Length,
			"every Windows row of the shipped delays frame remains in place")
		Items[1]["action"].Call("native_menu_label", 1, 0)
		AssertEqual(1, Observations["opens"])
	} finally Rows[1]["i18n"] := OriginalLabel
	AssertEqual(OriginalLabel, Rows[1]["i18n"], "the actual shared definition is restored")
}

_HSDT_ObserveDelayWindow(Observations) {
	Observations["opens"] += 1
}
Test("hotstrings delay settings: actual provider consumes its declared command and native window owner",
	_HSDT_DeclaredDelayConfigCommand)

_HSDT_DelayConfigKeepsNativeWindowAndRefreshOwner() {
	Body := _DriverFuncBody("_HS_DelaysColorsRows")
	Assert(Body != "", "the actual delay provider must exist")
	Assert(InStr(Body, 'MenuRenderer_CommandRow("hotstrings_delays_menu", "hotstrings_config_window"'))
	AssertFalse(InStr(Body, 't("menu.hotstrings.config_item")'))
	Source := Body
	Assert(Source != "", "the central driver locator must provide the actual provider signature")
	Assert(InStr(Source, "_HS_DelaysColorsRows(OpenConfigFn := OpenHotstringsConfigWindow)"),
		"ordinary calls retain the existing native singleton window owner")
}
Test("hotstrings delay settings: ordinary entry keeps the existing native config window",
	_HSDT_DelayConfigKeepsNativeWindowAndRefreshOwner)


; The four preview checkboxes are declared for Windows too (PAR-24): the shared
; declaration carries no platform restriction and no unavailability reason, and
; the real provider hands each one to the driver's own toggle.
_HSDT_AssertPreviewRowIsLive(Section, Row, Expected) {
	for Key in ["id", "type", "i18n"]
		if Expected.Has(Key)
			AssertEqual(Expected[Key], Row[Key], "The canonical checkbox identity stays shared.")
	for Key in ["checked_when", "disabled_when"] {
		AssertEqual(Expected[Key].Length, Row[Key].Length)
		for Index, Value in Expected[Key]
			AssertEqual(Value, Row[Key][Index])
	}
	AssertTrue(_MR_IsForAhk(Row), "Windows owns the preview switch " . Row["id"] . ".")
	AssertFalse(Row.Has("unavailable"), "A live Windows row is not grayed.")
	AssertFalse(Row.Has("reason_key"), "A live Windows row carries no platform reason.")
	Called := Map("count", 0)
	Commands := Map(Row["id"], (*) => Called["count"] += 1)
	Getters := Map("hotstrings." . Row["id"], (*) => true, "preview_magic_ready", (*) => true,
		"preview_presence_ready", (*) => true, "preview_colored_ready", (*) => true)
	Native := MenuRenderer_CheckRow(Section, Row["id"], Commands, Getters)
	Assert(Native is Map, "The real provider acquires the Windows toggle for " . Row["id"] . ".")
	Native["action"].Call()
	AssertEqual(1, Called["count"], "The row runs the supplied command.")
}

_HSDT_ColoredPreviewDeclaredCapability() {
	global _SharedDir
	Corpus := JsonParse(FSReadUtf8Exact(_SharedDir . "\tests\corpus\menus\preview_colored_control.json"))
	Rows := _MR_GetManifestRoot()[Corpus["section"]]
	AssertEqual(1, Rows.Length)
	_HSDT_AssertPreviewRowIsLive(Corpus["section"], Rows[1], Corpus["row"])
}
Test("preview colored checkbox: shared declaration is live on Windows (PAR-24)",
	_HSDT_ColoredPreviewDeclaredCapability)


Test("Magic preview: shared checkbox is live on Windows (PAR-24)", _HSDT_DeclaredMagicPreviewLive)

_HSDT_DeclaredMagicPreviewLive() {
	global _SharedDir
	Corpus := JsonParse(FSReadUtf8Exact(_SharedDir . "\tests\corpus\menus\preview_magic_control.json"))
	Definition := _MR_GetManifestRoot()[Corpus["section"]]
	AssertEqual(1, Definition.Length, "The presence command has one authoritative row.")
	Row := Definition[1]
	AssertEqual("check", Row["type"], "The shared declaration owns the checkbox type.")
	_HSDT_AssertPreviewRowIsLive(Corpus["section"], Row, Corpus["row"])
}


Test("Autocorrection and AI previews: shared ordered checkboxes are live on Windows (PAR-24)", _HSDT_DeclaredPresencePreviewLive)

_HSDT_DeclaredPresencePreviewLive() {
	global _SharedDir
	Corpus := JsonParse(FSReadUtf8Exact(_SharedDir . "\tests\corpus\menus\preview_presence_controls.json"))
	Definition := _MR_GetManifestRoot()[Corpus["section"]]
	AssertEqual(2, Definition.Length, "The two historical presence flags are declared together.")
	for Index, Row in Definition
		_HSDT_AssertPreviewRowIsLive(Corpus["section"], Row, Corpus["rows"][Index])
}

_HSDT_NativePreviewLabelAt(TargetMenu, Position) {
	Length := DllCall("GetMenuStringW", "ptr", TargetMenu.Handle, "uint", Position,
		"ptr", 0, "int", 0, "uint", 0x400, "int")
	Assert(Length > 0, "The actual native caption must be nonempty.")
	Text := Buffer((Length + 1) * 2, 0)
	Read := DllCall("GetMenuStringW", "ptr", TargetMenu.Handle, "uint", Position,
		"ptr", Text, "int", Length + 1, "uint", 0x400, "int")
	AssertEqual(Length, Read, "The native caption read must be complete.")
	return StrGet(Text, "UTF-16")
}

_HSDT_ObservePreviewCommand(Called, *) {
	Called["count"] += 1
}

_HSDT_NativePreviewCallbackPositiveControl() {
	global _MenuDispatchCallbacks
	Key := "_test_preview_native_callback_control"
	Root := _MR_GetManifestRoot()
	AssertFalse(Root.Has(Key), "The control owns a fresh temporary declaration.")
	Called := Map("count", 0)
	Root[Key] := [Map("type", "command", "id", "preview_control", "i18n", "button.ok")]
	Built := 0
	try {
		Built := MenuRenderer_Build(Key, "Hotstrings", Map(), Map(), Map(),
			Map("preview_control", _HSDT_ObservePreviewCommand.Bind(Called)), Map())
		AssertEqual(1, TrayMenuItemCount(Built))
		AssertEqual(t("button.ok"), _HSDT_NativePreviewLabelAt(Built, 0))
		Flags := DllCall("GetMenuState", "ptr", Built.Handle, "uint", 0, "uint", 0x400, "uint")
		Assert(Flags != 0xFFFFFFFF)
		AssertEqual(0, Flags & 0xFF & 0x3, "A supported control is natively enabled.")
		Id := DllCall("GetMenuItemID", "ptr", Built.Handle, "int", 0, "uint")
		Assert(_MenuDispatchCallbacks.Has(Id), "The positive control observes its actual native registration.")
		AssertEqual(0, Called["count"], "Rendering a supported control does not invoke it.")
		_MenuDispatchCallbacks[Id].Call()
		AssertEqual(1, Called["count"], "The real registered callback makes command effects observable.")
	} finally {
		Root.Delete(Key)
		if Built is Menu {
			Built.Delete()
			MenuDispatcher_PruneMenu(Built)
		}
	}
	AssertFalse(Root.Has(Key), "The original manifest is restored.")
}
Test("preview unavailable fixture: actual native callback and enabled-state positive control",
	_HSDT_NativePreviewCallbackPositiveControl)


_HSDT_ParameterFrameCaptionAuthority() {
	global _HSDT_WriteCalls
	Root := _MR_GetManifestRoot()
	Original := Root["hotstrings_delay_captions"]
	Saved := _HSDT_SaveState()
	try {
		_HSDT_Seed("parameter-caption-frame")
		Root["hotstrings_delay_captions"] := Map("default", "button.ok", "magic_key", "button.ok",
			"autocorrection", "button.ok", "ai_acceptance", "button.ok", "autocompletion", "button.ok")
		Rows := _HS_DelaysColorsRows(_HSDT_ObserveDelayWindow.Bind(Map("opens", 0)))
		Assert(Rows is Array && Rows.Length == 1, "the actual complete delay parent must be returned")
		AssertEqual(t("menu.hotstrings.delays_colors"), Rows[1]["label"])
		Items := Rows[1]["items"]
		Frame := _HSDT_ShippedAhkDelayFrame()
		AssertEqual(Frame.Length, Items.Length, "one row per Windows row of the shipped delays frame")
		AssertEqual(t("menu.hotstrings.config_item"), Items[1]["label"])
		Captioned := 0
		for Index, Entry in Frame {
			if Entry["type"] == "---"
				AssertEqual(true, Items[Index].Get("separator", false), "declared separator at " . Index)
			else if Entry["id"] != "parameter_delay_config" {
				AssertEqual(t("button.ok"), SubStr(Items[Index]["label"], 1, StrLen(t("button.ok"))), Entry["id"])
				Captioned += 1
			}
		}
		Assert(Captioned > 0, "the shipped frame declares captioned delay rows")
		AssertEqual(0, _HSDT_WriteCalls, "rendering the complete frame performs no persistent callback")
		for Mode in ["missing", "foreign", "wrong_type", "wrong_case"] {
			Captions := Root["hotstrings_delay_captions"].Clone()
			if Mode == "missing"
				Captions.Delete("default")
			else if Mode == "foreign"
				Captions["unrelated"] := "button.ok"
			else if Mode == "wrong_case" {
				Captions := Map()
				Captions.CaseSense := "On"
				for Key, Value in Root["hotstrings_delay_captions"]
					Captions[Key == "default" ? "Default" : Key] := Value
			} else
				Captions["default"] := false
			Root["hotstrings_delay_captions"] := Captions
			AssertEqual(0, _HS_DelaysColorsRows().Length, "invalid named caption data refuses its native provider")
			Root["hotstrings_delay_captions"] := Map("default", "button.ok", "magic_key", "button.ok",
				"autocorrection", "button.ok", "ai_acceptance", "button.ok", "autocompletion", "button.ok")
		}
	} finally {
		Root["hotstrings_delay_captions"] := Original
		_HSDT_Restore(Saved)
	}
}
Test("hotstrings parameter frames: every caption field is current and malformed maps refuse",
	_HSDT_ParameterFrameCaptionAuthority)

_HSDT_MarkerRows(Id, *) {
	return [Map("label", Id)]
}

; Replays one corpus frame order through the real template: each list row is a
; marker naming its provider, so the result spells the order Windows draws. A
; declared group draws its own translated caption instead.
_HSDT_ReplayFrameOrder(Section, Orders, Expected) {
	Providers := Map()
	for _, Ids in Orders
		for Id in Ids
			if Id != "separator"
				Providers[Id] := _HSDT_MarkerRows.Bind(Id)
	Rows := MenuRenderer_TemplateRows(Section, Map(), Map(), Providers)
	AssertTrue(Rows is Array, Section . ": the real template accepts every corpus provider")
	AssertEqual(Expected.Length, Rows.Length, Section . ": Windows draws the corpus rows only")
	for Index, Id in Expected {
		Item := Id == "separator" ? false : _MR_FindItemById(Section, Id)
		Want := Item is Map && _MR_Get(Item, "type") == "group" ? t(Item["i18n"]) : Id
		AssertEqual(Want, Rows[Index].Get("separator", false) ? "separator" : Rows[Index]["label"],
			Section . ": row " . Index)
	}
}

; The shared corpus orders the delay and preview frames per driver, lists the
; word-expander frame, the delay caption keys and the three parent captions.
_HSDT_ParameterFramesCorpus() {
	global _SharedDir
	Corpus := JsonParse(FSReadUtf8Exact(_SharedDir . "\tests\corpus\menus\hotstrings_parameter_frames.json"))
	_HSDT_ReplayFrameOrder("hotstrings_delays_frame", Corpus["delays"], Corpus["delays"]["ahk"])
	_HSDT_ReplayFrameOrder("hotstrings_preview_frame", Corpus["preview"], Corpus["preview"]["ahk"])
	_HSDT_ReplayFrameOrder("hotstrings_word_expander_frame", Map("all", Corpus["word"]), Corpus["word"])
	Captions := _HS_ParameterDelayCaptions()
	AssertTrue(Captions is Map, "the real delay caption reader accepts the shared map")
	AssertEqual(Corpus["captions"].Count, Captions.Count, "one caption key per corpus delay")
	for Field, Key in Corpus["captions"]
		AssertEqual(Key, Captions[Field], "the " . Field . " delay caption key")
	for Kind, Key in Corpus["parents"] {
		Section := "hotstrings_" . Kind . "_parent"
		Rows := MenuRenderer_TemplateRows(Section, Map(), Map("parameter_parent_ready", (*) => true),
			Map("parameter_" . Kind . "_children", [Map("label", "child")]))
		AssertTrue(Rows is Array && Rows.Length == 1, Section . ": the real parent template returns one row")
		AssertEqual(t(Key), Rows[1]["label"], Section . ": the corpus parent caption")
	}
}
Test("hotstrings parameter frames: Windows draws the corpus orders and parent captions (hotstrings-parameter-frames)",
	_HSDT_ParameterFramesCorpus)

_HSDT_ParameterFrameNativeMenuContract() {
	Root := _MR_GetManifestRoot()
	Saved := _HSDT_SaveState()
	Original := Root["hotstrings_word_expander_frame"]
	OwnedMenus := []
	try {
		_HSDT_Seed("parameter-native-word-frame")
		Rows := _HS_WordExpanderRows(_HSDT_ControlCommands(_HSDT_AcceptWriter))
		if Rows is Array {
			for Row in Rows {
				if Row is Map && Row.Has("submenu") && Row["submenu"] is Menu
					OwnedMenus.Push(Row["submenu"])
			}
		}
		Assert(Rows is Array && Rows.Length == 1)
		AssertEqual(t("menu.hotstrings.word_expanders"), Rows[1]["label"])
		Assert(Rows[1]["submenu"] is Menu, "the original native child Menu contract remains real")
		AssertFalse(Rows[1].Has("items"), "the existing native child is not duplicated as detached row data")
		Assert(DllCall("GetMenuItemCount", "Ptr", Rows[1]["submenu"].Handle, "Int") > 4,
			"the canonical controls and genuine catalogue have materialized into the Win32 child")
		Root.Delete("hotstrings_word_expander_frame")
		AssertEqual(0, _HS_WordExpanderRows(_HSDT_ControlCommands(_HSDT_AcceptWriter)).Length)
		Root["hotstrings_word_expander_frame"] := Original
		RepairedRows := _HS_WordExpanderRows(_HSDT_ControlCommands(_HSDT_AcceptWriter))
		if RepairedRows is Array {
			for Row in RepairedRows {
				if Row is Map && Row.Has("submenu") && Row["submenu"] is Menu
					OwnedMenus.Push(Row["submenu"])
			}
		}
		AssertEqual(1, RepairedRows.Length)
	} finally {
		try {
			ReleaseError := false
			for Built in OwnedMenus {
				try {
					try Built.Delete()
					finally MenuDispatcher_PruneMenu(Built)
				} catch as e {
					if !IsObject(ReleaseError)
						ReleaseError := e
				}
			}
			if IsObject(ReleaseError)
				throw ReleaseError
		} finally {
			Root["hotstrings_word_expander_frame"] := Original
			_HSDT_Restore(Saved)
		}
	}
}
Test("hotstrings parameter frames: genuine native child Menu and withdrawal retain the original contract",
	_HSDT_ParameterFrameNativeMenuContract)

#Include test_terminator_historical_scalars.ahk
