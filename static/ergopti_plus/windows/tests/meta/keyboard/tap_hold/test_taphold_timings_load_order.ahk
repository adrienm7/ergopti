; tests/meta/keyboard/tap_hold/test_taphold_timings_load_order.ahk

; ==============================================================================
; MODULE: Tap-hold timing constants load-order guard
; DESCRIPTION:
; AHK v2 executes a file's top-level `global X := ...` assignments at its #Include
; POSITION in the auto-execute flow. keyboard/engine/keys/constants.ahk seeds the
; four tap-hold timing constants (TAP_MIN_DURATION_MS, KEY_REPEAT_INITIAL_DELAY_MS,
; KEY_REPEAT_INTERVAL_MS, ONE_SHOT_SHIFT_TIMEOUT_SEC) to a sentinel 0. core/lifecycle/engine/boot.ahk
; then loads the real registry values via TapHoldsLoadTimings(). If constants.ahk
; is included AFTER core/lifecycle/engine/boot.ahk, its sentinel 0s re-zero the loaded values on every
; boot -- disabling the 50 ms anti-misfire floor and turning the key-repeat delays
; into a Sleep(0) tight loop. ErgoptiPlus.ahk must therefore include the constants
; in the early manifest, before core/lifecycle/engine/boot.ahk. (F12, audit 2026-07-20.)
; ==============================================================================

#Requires AutoHotkey v2.0

_TTLO_ConstantsIncludedBeforeBoot() {
	; Move-resilient: both #Include directives below exist in exactly ONE file
	; (ErgoptiPlus.ahk), and a file's content is contiguous inside the concatenation,
	; so their relative order is preserved without pinning the entry file's path.
	Src := _DriverSourceConcat()
	Assert(Src != "", "driver source must be readable for the tap-hold timings load-order meta-test")

	ConstPos := InStr(Src, "#Include keyboard/engine/keys/constants.ahk")
	BootPos := InStr(Src, "#Include core/lifecycle/engine/boot.ahk")
	Assert(ConstPos > 0,
		"ErgoptiPlus.ahk must include keyboard/engine/keys/constants.ahk in the early manifest (sentinel layer)")
	Assert(BootPos > 0,
		"ErgoptiPlus.ahk must include core/lifecycle/engine/boot.ahk (which calls TapHoldsLoadTimings)")
	Assert(ConstPos < BootPos,
		"tap-hold constants must be included BEFORE core/lifecycle/engine/boot.ahk so their include-position sentinel 0s cannot re-zero the values TapHoldsLoadTimings() loads")
}
Test("tap-holds: timing constants load before boot.ahk (no sentinel re-zero)", _TTLO_ConstantsIncludedBeforeBoot)


; F-18 (audit 2026-07-20, second pass): tap-holds is only ONE of five loaders
; that run from the auto-exec body and depend on this ordering. All five are
; currently correct, so this is latent rather than live — but the invariant was
; pinned for a single site, and a future #Include reorder of any of the other
; four would re-zero their constants SILENTLY. That matters especially for the
; timing loaders: a re-zeroed 0 ms sentinel is a documented CPU-spin hazard, not
; merely a wrong value.
;
; AHK executes an included file's top-level `global X := 0` sentinel at its
; INCLUDE position, so every sentinel-declaring file must precede core/lifecycle/engine/boot.ahk
; (which calls the loaders) in the include manifest.
_TTLO_EverySentinelFilePrecedesBoot() {
	Src := _DriverSourceConcat()
	Assert(Src != "", "driver source must be readable")

	BootPos := InStr(Src, "#Include core/lifecycle/engine/boot.ahk")
	Assert(BootPos > 0, "ErgoptiPlus.ahk must include core/lifecycle/engine/boot.ahk")

	; file -> the loader whose values its include-position sentinels would clobber
	Pairs := Map(
		"keyboard/engine/keys/constants.ahk",        "TapHoldsLoadTimings",
		"hotstrings/engine/catalogue/config.ahk",   "HotstringsConfigLoadSharedDefaults",
		"modules/keystats/keystats_walker.ahk", "KeystatsWalkerLoadTimings",
		"ai/engine/api/ollama.ahk",             "LLMApiLoadTimings",
		"core/ui/engine/style.ahk",                       "UiStyle_LoadSharedConst"
	)
	; The AI runtime loads through ai/graph.ahk, which includes its files relative
	; to ai/ (spelled ai\graph.ahk, the AI-off variant reads it from another
	; include directory): such a file runs at the graph's include position.
	GraphPos := RegExMatch(Src, "m)^#Include ai[\\/]graph\.ahk$")
	; A directive starts its line: ai/engine/api/ollama.ahk names its own path in
	; a comment, which sits after boot.ahk in the concatenation.
	for RelPath, Loader in Pairs {
		Pos := InStr(Src, "`n#Include " . RelPath)
		if Pos = 0 && SubStr(RelPath, 1, 3) = "ai/" && InStr(Src, "`n#Include " . SubStr(RelPath, 4))
			Pos := GraphPos
		Assert(Pos > 0,
			"ErgoptiPlus.ahk must include " . RelPath . " — if the file moved, update this table rather than dropping it from the invariant")
		Assert(Pos < BootPos,
			RelPath . " must be included BEFORE core/lifecycle/engine/boot.ahk: its include-position sentinel assignments would otherwise re-zero the values " . Loader . "() loads, silently and with no error — and a 0 ms timing sentinel is a CPU-spin hazard, not just a wrong value")
	}
}
Test("boot: every shared-constant sentinel file loads before boot.ahk (F-18)",
	_TTLO_EverySentinelFilePrecedesBoot)

; F-31  TapHoldDuration returned the raw TOML value straight into a KeyWait
; option string; a non-numeric entry produced "Tabc" and KeyWait THREW on
; the hook thread, with a synthetic modifier already armed.
_A0720B4_TapHoldDurationIsValidated() {
	Body := _DriverFuncBody("TapHoldDuration")
	Assert(Body != "", "TapHoldDuration must exist in platform/remap/tap_hold_loader.ahk")
	Code := _DriverMaskNonCode(&Body)
	Assert(RegExMatch(Code, "m)^\s*if\s+!_TapHoldDurationValid\(Raw\)\s*\{") > 0,
		"TapHoldDuration must reject an invalid raw TOML value through the shared duration validator before it reaches a KeyWait option string")
	ValidationBody := _DriverFuncBody("_TapHoldDurationValid")
	Assert(ValidationBody != "", "the shared tap-hold duration validator must exist")
	ValidationCode := _DriverMaskNonCode(&ValidationBody)
	Assert(RegExMatch(ValidationCode,
		"m)^\s*return\s+ValueCheckValue\(ValueCheckEntryFor\(\s+\),\s*Seconds\)\[\s+\]\s*$") > 0,
		"the shared duration validator must check the declaration of the shared value schema (a number within its declared bounds)")
	Assert(InStr(ValidationBody, 'ValueCheckEntryFor("tap_hold.time_activation_seconds")'),
		"the duration validator reads the tap-hold delay declaration, not another setting's")
	Assert(RegExMatch(Code, "\bLoggerWarn\s*\(") > 0,
		"an invalid tap-hold duration must be logged, not silently coerced — the failure was invisible precisely because the throw was absorbed by the global error net")
}
Test("tap-holds: the activation time is validated at the loader boundary (F-31)",
	_A0720B4_TapHoldDurationIsValidated)
