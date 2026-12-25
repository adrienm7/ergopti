; tests/unit/hotstrings/engine/personal/test_reload_bakes_resolved_delay.ahk

; ==============================================================================
; MODULE: Regression — the personal live reload bakes the resolved expansion
;         delay (personal-reload-hardcodes-zero-time-activation)
; DESCRIPTION:
; Four loaders must register a spec identically: LoadHotstringsSection,
; LoadExtTomlFile, _HsCacheRegisterSection and ReloadPersonalHotstrings. The first
; three take TimeActivationSeconds from the resolved cascade
; (HotstringsResolve(...).Delay, which falls back to the 0.75 s global default).
;
; ROOT CAUSE ENCODED: ReloadPersonalHotstrings open-coded its own Options Map and
; pinned that field to the literal 0. Zero is a legal value that DISABLES the
; time gate, so saving anything from the personal-hotstring editor silently
; removed the expansion window every personal spec is registered with at boot —
; for the rest of the session, with no error and no log line. The tooltip kept
; dequeueing its row at the resolved delay while the engine had stopped
; enforcing it, so the preview and the engine permanently disagreed about how
; long the expansion stays armed. The same function had already been patched
; twice to mirror the boot loader (Category, then Priority); this was the
; sibling missed in both passes.
; ==============================================================================

#Requires AutoHotkey v2.0






; ==========================================================
; ==========================================================
; ======= 1/ The reload registers the resolved delay =======
; ==========================================================
; ==========================================================

_PRBD_ReloadBakesTheResolvedDelay() {
	global Features, ScriptInformation
	global _HotstringsOverrides, _HotstringsOverridesPath, HSE_RegistryByGroup
	Section := "reloadtest"
	Group := "personal." . Section

	SavedFeatures := IsSet(Features) ? Features : ""
	SavedOverrides := _HotstringsOverrides
	SavedOverridesPath := _HotstringsOverridesPath
	OverridesPath := A_Temp . "\personal_reload_delay_overrides.toml"
	try FileDelete(OverridesPath)
	HSE_RegistryClear()
	; Use a private writable target: a setter now publishes memory only after the
	; durable write succeeds, and the test must never touch the developer's file.
	_HotstringsOverridesPath := OverridesPath
	_HotstringsOverrides := _ParseOverrides(OverridesPath)
	Features := Map("hotstrings", Map("personal", Map(Section, Map("enabled", true))))
	HotstringsResolveBumpGen()
	try {
		HotstringsSetOverride("personal", Section, "delay", 1.5)
		Data := Map("sections_order", [Section], "sections", Map(Section, Map("description", "", "entries", [
			Map("trigger", "zzq", "output", "AVANT", "is_word", true, "auto_expand", false,
				"is_case_sensitive", false, "final_result", false, "is_case_sensitive_strict", false, "priority", "")
		])))

		_TPE_Reload(Data)

		Assert(HSE_RegistryByGroup.Has(Group),
			"the reload must register into the section's own group")
		Specs := HSE_RegistryByGroup[Group]
		; One trigger can register several specs: _AddTriggerVariants emits a case
		; variant per spelling. Assert the DELAY on every one of them rather than
		; pinning a count — a count is incidental, and the guarantee is that no
		; variant escapes the time gate.
		Assert(Specs.Length >= 1, "the reload must register at least one spec for the trigger")
		for , Spec in Specs {
			Assert(Spec.HasOwnProp("TimeActivationSeconds"),
				"every registered spec must carry a time-activation field at all")
			AssertEqual(1.5, Spec.TimeActivationSeconds,
				"ReloadPersonalHotstrings must bake the RESOLVED expansion delay exactly as the boot loader does. Hardcoding 0 removes the time gate after every editor save — a legal value that fires more often rather than erroring — so the tooltip stops describing the window the engine enforces")
		}
	} finally {
		HSE_RegistryClear()
		_HotstringsOverrides := SavedOverrides
		_HotstringsOverridesPath := SavedOverridesPath
		try FileDelete(OverridesPath)
		if (SavedFeatures != "")
			Features := SavedFeatures
		HotstringsResolveBumpGen()
	}
}
Test("personal TOML: the live reload bakes the resolved expansion delay (personal-reload-hardcodes-zero-time-activation)",
	_PRBD_ReloadBakesTheResolvedDelay)
