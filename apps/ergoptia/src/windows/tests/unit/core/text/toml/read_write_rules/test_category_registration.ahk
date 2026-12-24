; tests/unit/core/text/toml/read_write_rules/test_category_registration.ahk

; ==============================================================================
; MODULE: Bundled Category Registration
; DESCRIPTION:
; A bundled category registers from the compiled catalogue, in the catalogue's
; order, or from its file when an extension binds it. The two routes must give a
; hotstring the same options, and a deferred caller must get the same rows.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\toml_rule_helpers.ahk

; Runs Body against a two-section compiled catalogue and an empty registry.
_TLCR_WithCatalogue(Body) {
	global _HS_CACHE_LOADED, _HS_CACHE_ROWS, _GENERATED_HOTSTRINGS, _HotstringRegistrar, _LC_Settings
	Saved := [_HS_CACHE_LOADED, _HS_CACHE_ROWS, _HotstringRegistrar, _LC_Settings]
	Generated := IsSet(_GENERATED_HOTSTRINGS) ? _GENERATED_HOTSTRINGS : unset
	Row(Trigger, Output, Priority := "", Conflicts := "") => ["", Trigger, Output, false, false, true, Priority, Conflicts]
	Rows := Map("rulescat.one", [Row("aa", "1"), Row("bb", "2", 9, "de")], "rulescat.two", [Row("cc", "3")], "other.one", [Row("dd", "4")])
	Rows.SourceOrder := [["rulescat.one", Rows["rulescat.one"][1]], ["rulescat.two", Rows["rulescat.two"][1]],
		["other.one", Rows["other.one"][1]], ["rulescat.one", Rows["rulescat.one"][2]]]
	Prepared(Folder) {
		global _HS_CACHE_LOADED, _HS_CACHE_ROWS, _GENERATED_HOTSTRINGS, _HotstringRegistrar
		_HS_CACHE_LOADED := true, _HS_CACHE_ROWS := Rows, _HotstringRegistrar := 0
		_GENERATED_HOTSTRINGS := Map()
		for Key in Rows
			_GENERATED_HOTSTRINGS[Key] := _HsCacheRegisterSection.Bind(Key)
		HSE_RegistryClear()
		Body(Folder)
	}
	try _TLEF_Isolated(Prepared)
	finally {
		_HS_CACHE_LOADED := Saved[1], _HS_CACHE_ROWS := Saved[2], _HotstringRegistrar := Saved[3], _LC_Settings := Saved[4]
		_GENERATED_HOTSTRINGS := IsSet(Generated) ? Generated : unset
		HSE_RegistryClear()
		HSE_FeedReset(true)
	}
}

; Triggers in registration order with their priority, then an empty registry.
_TLCR_Taken() {
	global HSE_RegistryByGroup
	Order := Map(), Text := ""
	for Group, Specs in HSE_RegistryByGroup
		for Spec in Specs
			Order[Spec.Seq] := Group . ":" . Spec.Trigger . "=" . Spec.Replacement . " p" . Spec.Priority
	for Seq, Line in Order
		Text .= (Text == "" ? "" : ", ") . Line
	HSE_RegistryClear()
	return Text
}

_TLCR_CachedCategory(Folder) {
	global _HS_CACHE_ROWS, _HotstringBoundSources
	On := Map("enabled", true), Off := Map("enabled", false)
	P := HotstringsResolve("rulescat", "one").Priority
	LoadHotstringsCategory("RulesCat", Map("one", On, "two", On))
	AssertEqual("rulescat.one:aa=1 p" . P . ", rulescat.two:cc=3 p" . P . ", rulescat.one:bb=2 p9", _TLCR_Taken(),
		"sections register together in the catalogue's order")
	LoadHotstringsCategory("rulescat", Map("one", On, "two", Off, "zz", On, "bad", 5))
	AssertEqual("rulescat.one:aa=1 p" . P . ", rulescat.one:bb=2 p9", _TLCR_Taken(), "only enabled sections register")
	Step := HotstringsCategoryCachedRows("rulescat", Map("one", On, "two", On))
	AssertEqual(3, Step.Rows.Length)
	AssertEqual("", _TLCR_Taken(), "preparing the rows registers nothing")
	Step.Register.Call([Step.Rows[2]])
	AssertEqual("rulescat.two:cc=3 p" . P, _TLCR_Taken(), "any run of rows registers alone")
	Order := _HS_CACHE_ROWS.SourceOrder
	_HS_CACHE_ROWS.DeleteProp("SourceOrder")
	AssertEqual("Error: Hotstring source order is unavailable.", _TLSB_Outcome(HotstringsCategoryCachedRows, "rulescat", Map("one", On)))
	_HS_CACHE_ROWS.SourceOrder := Order
	; A bound section comes from the extension's file, never from the catalogue.
	Bound := Folder . "\bound.toml"
	FileAppend('[one]`nxx = { output = "file", is_case_sensitive = true }`n', Bound, "UTF-8-RAW")
	_HotstringBoundSources := Map("rulescat", Map("path", "", "sections", Map("one", Bound)))
	AssertEqual("i:0", _TLSB_Show(HotstringsCategoryCachedRows("rulescat", Map("one", On))))
	LoadHotstringsCategory("rulescat", Map("one", On, "two", On, "bad", 5, "off", Off))
	AssertEqual("rulescat.one:xx=file p" . P . ", rulescat.two:cc=3 p" . P, _TLCR_Taken())
	_HotstringBoundSources := Map("rulescat", Map("path", Bound, "sections", Map()))
	AssertEqual("i:0", _TLSB_Show(HotstringsCategoryCachedRows("rulescat", Map("one", On))))
}
Test("category registration: enabled sections register in catalogue order", () => _TLCR_WithCatalogue(_TLCR_CachedCategory))

_TLCR_CachedSection(Folder) {
	global _HotstringBoundSources
	Both := "rulescat.one:aa=1 p" . HotstringsResolve("rulescat", "one").Priority . ", rulescat.one:bb=2 p9"
	LoadHotstringsSection("rulescat", "one", { Enabled: true })
	AssertEqual(Both, _TLCR_Taken())
	Step := HotstringsSectionCachedRows("RulesCat", "One", Map("enabled", true))
	AssertEqual(2, Step.Rows.Length)
	AssertEqual("", _TLCR_Taken())
	Step.Register.Call(Step.Rows)
	AssertEqual(Both, _TLCR_Taken(), "a deferred section registers as a direct one")
	AssertEqual("i:0", _TLSB_Show(HotstringsSectionCachedRows("rulescat", "zz", Map())))
	_HotstringBoundSources := Map("rulescat", Map("path", "", "sections", Map("one", Folder . "\none.toml")))
	AssertEqual("i:0", _TLSB_Show(HotstringsSectionCachedRows("rulescat", "one", Map())),
		"a missing bound file never falls back to the catalogue")
	Lines := _TFRB_Logged("TomlLoader", () => LoadHotstringsSection("rulescat", "one", { Enabled: true }))
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "not found.")
	AssertEqual("", _TLCR_Taken())
}
Test("category registration: a cached section registers alike at once or in slices", () => _TLCR_WithCatalogue(_TLCR_CachedSection))

_TLCR_Admission(Folder) {
	Resolved := HotstringsResolve("rulescat", "one")
	Admit(Config) {
		Result := _HotstringsSectionAdmit("RulesCat", "One", Config)
		return Result.LoaderKey . "|" . Result.Cached . "|" . Result.BoundPath . "|" . Result.Config.Enabled
			. "|" . (Result.Config.TimeActivationSeconds == Resolved.Delay) . "|" . (Result.Priority == Resolved.Priority)
	}
	_TLSB_Rows(Admit, [["s:rulescat.one|1||1|1|1", Map("enabled", 1, "time_activation_seconds", 99)], ["s:rulescat.one|1||0|1|1", Map()],
		["s:rulescat.one|1||1|1|1", { Enabled: 1, TimeActivationSeconds: 99 }]])
	AssertEqual(0, _HotstringsSectionAdmit("personal", "one", Map()).Cached, "the personal file is never compiled")
	AssertEqual(0, _HotstringsSectionAdmit("rulescat", "zz", Map()).Cached)
}
Test("category registration: a section takes its delay and priority from the resolved settings",
	() => _TLCR_WithCatalogue(_TLCR_Admission))

_TLCR_BoundOptions(Folder) {
	global _HotstringBoundSources, HSE_RegistryByGroup, _LC_Settings, ScriptInformation
	Path := Folder . "\bound.toml"
	FileAppend('[one]`n"a★" = { output = "x★", is_case_sensitive = true, conflicts = ["de"] }`nbb = { output = "y", is_case_sensitive = true }`n',
		Path, "UTF-8-RAW")
	_HotstringBoundSources := Map("rulescat", Map("path", Path, "sections", Map()))
	ScriptInformation["MagicKey"] := "ù"
	_LC_Settings := Map("disabled_set", Map())
	Priority := HotstringsResolve("rulescat", "one").Priority
	LoadHotstringsSection("rulescat", "one", { Enabled: true }, Map("IsPrivate", true, "Priority", 1))
	Specs := HSE_RegistryByGroup["rulescat.one"]
	AssertEqual(2, Specs.Length)
	AssertEqual("aù xù a★ 1", Specs[1].Trigger . " " . Specs[1].Replacement . " " . Specs[1].SourceTrigger . " " . Specs[1].IsPrivate)
	AssertTrue(Specs[1].ConflictMask > 0, "the language tag reaches the hotstring")
	AssertFalse(Specs[2].HasOwnProp("ConflictMask"), "an untagged entry carries no language")
	AssertEqual(Priority, Specs[2].Priority, "the entry's own values win over the caller's")
	HSE_RegistryClear()
	_LC_Settings := Map("disabled_set", Map("rulescat/one/a★", true))
	LoadHotstringsSection("rulescat", "one", { Enabled: true })
	AssertEqual("rulescat.one:bb=y p" . Priority, _TLCR_Taken(), "a word the user turned off stays off")
}
Test("category registration: a bound file gives its entries the catalogue's options", () => _TLCR_WithCatalogue(_TLCR_BoundOptions))

_TLCR_RepeatCorrections(Folder) {
	global HSE_RegistryByGroup, ScriptInformation
	ScriptInformation["MagicKey"] := "ù"
	Text := '[RepeatCorrections]`n"a★" = { output = "x", is_case_sensitive = true }`nbb = { output = "y", is_case_sensitive = true }`n'
		. '[other]`n"c★" = { output = "z", is_case_sensitive = true }`n'
	Report := ""
	for Name in ["MagicKey", "magickey2"] {
		FileAppend(Text, Folder . "\" . Name . ".toml", "UTF-8-RAW")
		HSE_RegistryClear()
		LoadExtTomlFile(Folder . "\" . Name . ".toml", "pack")
		for Spec in HSE_RegistryByGroup["default"]
			Report .= Spec.Trigger . Spec.IsRepeat . " "
	}
	AssertEqual("aù1 bb0 cù0 aù0 bb0 cù0 ", Report)
}
Test("category registration: only the magic key's repeat corrections repeat", () => _TLCR_WithCatalogue(_TLCR_RepeatCorrections))
