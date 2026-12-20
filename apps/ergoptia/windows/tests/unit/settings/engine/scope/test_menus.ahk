; tests/unit/settings/engine/scope/test_menus.ahk

; Menu callbacks exercise real files and reload refusal through the scope owner.
; Shared rows stay unmodified until host parity. This fixture exercises the real
; renderer and dispatch with the agreed command IDs and existing locale keys.
_ScopeTestRenderCommand(TargetMenu, MenuKey, Id, Commands) {
	LabelKey := Id == "scope_clear" ? "common.clear_to_system" : "common.restore_recommended"
	Item := Map("type", "command", "id", Id, "command", Id, "i18n", LabelKey)
	return _MR_RenderCommand(TargetMenu, Item, MenuKey, Commands, Map())
}

_ScopeMenuCommandsCase(Scope, Factory, MenuKey, Modes := ["recommended", "clear"]) {
	global _MenuDispatchCallbacks
	; The layout probe stores a value that is neither its default nor its
	; recommendation, so the clear removes it and the restore writes it: the
	; layer switches recommend their default since 2026-11-23 and the restore
	; leaves them out of the file.
	Assert(!ManifestValuesEqual(ManifestRecommendedFor("layout.direct_access_digits"), ManifestDefaultFor("layout.direct_access_digits")),
		"the layout probe must have a nonneutral recommendation")
	Source := '[layout]`ndirect_access_digits = "symbols"`nemulated_layout = "ergol"`n[category_enabled]`nlayout = true`n[llm]`nenabled = true`nollama_port = 12345`napi_entry_id = "saved-api"`nunknown_user = "keep"`n[llm.navigation]`nnav_modifiers = ["Alt"]`n[llm.trigger]`ndisabled_apps = ["private-app"]`n[llm.generation]`nmin_words = 99`n[metrics]`nenabled = true`nprivate_filter_enabled = false`nwpm_widget_visible = true`n[private]`ncredential = "keep"`n[user]`nunknown = "keep"`n'
	Fixture := _ScopeOwnerFixture(Source)
	Source := Fixture.source
	Assert(FSWriteDurable(Fixture.path, Source))
	Refusal := 0, Bundle := 0
	Launch(_Success, Borrowed, Refused) {
		Bundle := Borrowed
		Refusal := Refused
		return true
	}
	Fixture.options["reload"] := Launch
	; The journal and its refusal, shared by every reloading scope; the AI
	; restore's live path is _ScopeMenuLlmRestoreIsLive.
	Fixture.options["live"] := 0
	try {
		Commands := %Factory%(Fixture.options)
		if Modes.Length == 1
			Assert(!Commands.Has("scope_clear"), MenuKey . " offers the restore alone")
		for Mode in Modes {
			Fixture.options["stamp"] := Mode
			Id := Mode == "clear" ? "scope_clear" : "scope_restore"
			Rendered := Menu()
			try {
				AssertEqual(1, _ScopeTestRenderCommand(Rendered, MenuKey, Id, Commands))
				AssertEqual(1, TrayMenuItemCount(Rendered), "the scope command must be a real menu item")
				ItemId := DllCall("GetMenuItemID", "ptr", Rendered.Handle, "int", 0, "uint")
				Assert(_MenuDispatchCallbacks.Has(ItemId))
				Receipt := (_MenuDispatchCallbacks[ItemId])()
				AssertEqual(Receipt["status"], "pending")
				Parsed := TOML_ParseFreshFile(Fixture.path)
				AssertEqual(Parsed["private"]["credential"], "keep")
				AssertEqual(Parsed["user"]["unknown"], "keep")
				AssertEqual(Parsed["llm"]["unknown_user"], "keep", "an unknown key inside the scope remains user-owned")
				if Scope == "llm" {
					for Key in ["ollama_port", "api_entry_id"]
						Assert(!Parsed["llm"].Has(Key), "the LLM owner must remove its foreign override " . Key)
					Assert(!Parsed["llm.navigation"].Has("nav_modifiers"))
					Assert(!Parsed["llm.trigger"].Has("disabled_apps"))
					Assert(!Parsed["llm.generation"].Has("min_words"), "the manifest recommendation is sparse at its default")
				} else {
					AssertEqual(Parsed["llm"]["ollama_port"], 12345)
					AssertEqual(Parsed["llm"]["api_entry_id"], "saved-api")
				}
				if Scope == "metrics" {
					; A setting the user adjusted comes back: its key leaves the file and
					; an absent key is the manifest default, the filter on.
					Assert(!Parsed["metrics"].Has("private_filter_enabled"), "the restore removes the adjusted setting")
					Assert(!Parsed["metrics"].Has("wpm_widget_visible"), "the restore removes the adjusted setting")
					AssertEqual(ManifestDefaultFor("metrics.private_filter_enabled"), true)
				}
				if Scope == "keyboard_layout" {
					AssertEqual(Parsed["llm"]["enabled"], true)
					AssertEqual(Parsed["metrics"]["enabled"], true)
					if Mode == "clear"
						Assert(!Parsed["layout"].Has("direct_access_digits"))
					else
						AssertEqual(Parsed["layout"]["direct_access_digits"], ManifestRecommendedFor("layout.direct_access_digits"))
				} else {
					AssertEqual(Parsed["layout"]["emulated_layout"], "ergol")
					if Mode == "clear"
						Assert(!Parsed[Scope].Has("enabled"), "clear removes explicit consent with its scope")
					else
						AssertEqual(Parsed[Scope]["enabled"], true, "restore preserves existing consent")
				}
				Refusal.Call("native close refused")
				AssertEqual(Receipt["status"], "refused")
				AssertEqual(FSReadUtf8Exact(Fixture.path), Source)
			} finally Rendered.Delete()
		}
	} finally {
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("config-scope-menu: layout commands publish only their scope and recover refusal",
	_RRNC_NoDialog.Bind("Layout", _ScopeMenuCommandsCase.Bind("keyboard_layout", "_LAY_ScopeCommands", "layout_menu")))
Test("config-scope-menu: LLM commands preserve credentials and recover refusal",
	_RRNC_NoDialog.Bind("AI", _ScopeMenuCommandsCase.Bind("llm", "_LLM_ScopeCommands", "llm_menu", ["recommended"])))
; The restore alone: the maintainer retired the Metrics clear on 2026-09-30.
Test("config-scope-menu: metrics restore preserves consent, recovers refusal, and has no clear",
	_RRNC_NoDialog.Bind("Metrics", _ScopeMenuCommandsCase.Bind("metrics", "_MET_ScopeCommands", "metrics_menu", ["recommended"])))

_ScopeMenuAbsentConsent() {
	for Factory in ["_LLM_ScopeCommands", "_MET_ScopeCommands"] {
		Scope := Factory == "_LLM_ScopeCommands" ? "llm" : "metrics"
		Source := '[private]`ncredential = "keep"`n'
		Fixture := _ScopeOwnerFixture(Source)
		Source := Fixture.source
		Assert(FSWriteDurable(Fixture.path, Source))
		Refusal := 0, Bundle := 0
		Launch(_Success, Borrowed, Refused) {
			Bundle := Borrowed
			Refusal := Refused
			return true
		}
		Fixture.options["reload"] := Launch
		Fixture.options["live"] := 0
		try {
			Receipt := (%Factory%(Fixture.options)["scope_restore"])()
			AssertEqual(Receipt["status"], "pending")
			Parsed := TOML_ParseFreshFile(Fixture.path)
			Assert(!Parsed.Has(Scope) || !Parsed[Scope].Has("enabled"), "recommendations cannot grant absent consent")
			Refusal.Call("native close refused")
			AssertEqual(FSReadUtf8Exact(Fixture.path), Source)
		} finally {
			if Bundle is Object
				_ConfigWriteTerminalRelease(Bundle)
			_ScopeOwnerCleanup(Fixture)
		}
	}
}
Test("config-scope-menu: recommendations never create LLM or metrics consent", _ScopeMenuAbsentConsent)

; The AI restore applies live (2026-12-12): it settles its journal in this
; process and rebuilds the menu state from the rewritten configuration, as the
; boot does, where it reloaded the driver, about ten seconds.
_ScopeMenuLlmRestoreIsLive() {
	global Features, _LLM_Menu, _LLM_Menu_Defaults
	Source := '[llm]`nenabled = true`nollama_port = 12345`n[llm.navigation]`nnav_modifiers = ["Alt"]`n[llm.generation]`nmin_words = 9`n[private]`ncredential = "keep"`n'
	Fixture := _ScopeOwnerFixture(Source)
	Assert(FSWriteDurable(Fixture.path, Fixture.source))
	Saved := { llm: Features.Has("llm") ? Features["llm"] : unset, menu: _LLM_Menu,
		defaults: IsSet(_LLM_Menu_Defaults) ? _LLM_Menu_Defaults : unset,
		gateFeatures: MasterGateState()["features"] }
	; The suite's Features is a stub; the scope's rows name the shipped tree,
	; and the menu state holds what the boot restored from that source.
	Built := ManifestBuildFeaturesMap()["llm"]
	Built["generation"][ConfigLeaf.MIN_WORDS] := 9
	Features["llm"] := Built
	_LLM_Menu_Defaults := LLM_Menu_DeepClone(_LLM_Menu)
	_LLM_Menu := LLM_Menu_DeepClone(_LLM_Menu)
	_LLM_Menu[ConfigLeaf.MIN_WORDS] := 9, _LLM_Menu["ollama_port"] := 12345
	_LLM_Menu[ConfigLeaf.NAV_MODIFIERS] := "Alt", _LLM_Menu["enabled"] := true
	Launches := 0, Bundle := 0, Follows := 0
	Launch(_Success, Borrowed, _Refused) {
		Launches += 1, Bundle := Borrowed
		return true
	}
	Fixture.options["reload"] := Launch
	Fixture.options["follow"] := () => Follows += 1
	try {
		Receipt := (_LLM_ScopeCommands(Fixture.options)["scope_restore"])()
		AssertEqual("committed", Receipt["status"], "the restore is settled in this process")
		AssertEqual(0, Launches, "the restore no longer reloads the driver")
		AssertEqual(1, Follows, "the restore re-applies the AI runtime")
		Assert(!FileExist(ConfigTransitionWalPath(Fixture.options["locator"])), "the journal is settled")
		Probe := _ConfigWriteLeaseTryAcquire(Fixture.path, "probe")
		Assert(Probe is Object, "the settled restore releases the file")
		_ConfigWriteLeaseRelease(Probe)
		Parsed := TOML_ParseFreshFile(Fixture.path)
		Assert(!Parsed["llm"].Has("ollama_port"), "the restore removes the saved port")
		AssertEqual("keep", Parsed["private"]["credential"])
		; The running AI now holds what the next boot would read.
		AssertEqual(_LLM_Menu_Defaults["ollama_port"], _LLM_Menu["ollama_port"], "the live port is the default one")
		AssertEqual(_LLM_Menu_Defaults[ConfigLeaf.NAV_MODIFIERS], _LLM_Menu[ConfigLeaf.NAV_MODIFIERS],
			"the live navigation modifiers are the default ones")
		Expected := ManifestRecommendedFor(ConfigKey.LLM_GENERATION_MIN_WORDS)
		AssertEqual(Expected, Features["llm"]["generation"][ConfigLeaf.MIN_WORDS], "the live Features hold the restore")
		AssertEqual(Expected, _LLM_Menu[ConfigLeaf.MIN_WORDS], "the live menu state holds the restore")
		AssertEqual(true, _LLM_Menu["enabled"], "the restore leaves the AI switch as it is")
	} finally {
		if Saved.HasOwnProp("llm")
			Features["llm"] := Saved.llm
		else if Features.Has("llm")
			Features.Delete("llm")
		_LLM_Menu := Saved.menu
		if Saved.HasOwnProp("defaults")
			_LLM_Menu_Defaults := Saved.defaults
		MasterGateState()["features"] := Saved.gateFeatures
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("config-scope-menu: the AI restore applies live, without a reload",
	_RRNC_NoDialog.Bind("AI", _ScopeMenuLlmRestoreIsLive))

; ai-menu-no-clear. The AI menu showed « Tout effacer (comportement du
; système) » under its switch, which leaves nothing the system would do in
; the AI's place; the maintainer retired it on 2026-09-30. The declaration and
; the command factory both lose it, while the restore row stays.
_ScopeMenuLlmHasNoClear() {
	Commands := _LLM_ScopeCommands()
	Assert(Commands.Has("scope_restore"), "the AI menu keeps its restore command")
	AssertFalse(Commands.Has("scope_clear"), "the AI menu registers no clear command")
	Declared := _MR_GetMenuDef("llm_menu")
	Assert(Declared is Array && Declared.Length > 0, "the AI menu declaration must be readable")
	Restores := 0
	for Row in Declared {
		Id := _MR_Get(Row, "id", "")
		AssertFalse(Id == "scope_clear", "the AI menu declares no clear row")
		AssertFalse(_MR_Get(Row, "i18n", "") == "common.clear_to_system",
			"no AI row reads the clear label")
		if Id == "scope_restore"
			Restores += 1
	}
	AssertEqual(1, Restores, "the AI menu declares its restore row once")
}
Test("ai-menu-no-clear: the AI menu declares and registers the restore alone", _ScopeMenuLlmHasNoClear)

; llm-scope-single-owner. The manifest came to declare llm.navigation.nav_modifiers
; and llm.trigger.disabled_apps for Windows while the AI menu still listed them
; as its own: both owners planned them, and the global scope refused every
; restore and clear as overlapping owners. Each key has one planner per mode.
_ScopeMenuLlmSupplementIsDisjoint() {
	for Mode in ["recommended", "clear"] {
		Planned := Map()
		for Row in ManifestScopePlan("llm", Mode).operations
			Planned[Row.Section . "`n" . Row.Key] := true
		Supplement := Map()
		for Row in _LLM_Menu_ScopeResetOperations("llm", Mode) {
			Identity := Row.Section . "`n" . Row.Key
			AssertFalse(Planned.Has(Identity),
				"the manifest already plans " . StrReplace(Identity, "`n", ".") . " in " . Mode)
			Supplement[Identity] := true
		}
		for Identity in ["llm`nollama_port", "llm`napi_entry_id"]
			Assert(Supplement.Has(Identity),
				"the AI menu still resets its undeclared " . StrReplace(Identity, "`n", ".") . " in " . Mode)
	}
}
Test("llm-scope-single-owner: the AI menu supplement never replans a manifest key",
	_ScopeMenuLlmSupplementIsDisjoint)
