; tests/unit/layouts/engine/test_layout_behaviour.ahk

; ==============================================================================
; MODULE: Layout Engine Behaviour
; DESCRIPTION:
; layouts/engine/layout.ahk registers hotkeys at load, so it cannot join the
; suite: an owned child loads the real file between its recording ports
; (fixtures/layouts/layout_engine_ports.ahk) and the cases.
; ==============================================================================


; =====================================
; =====================================
; ======= 1/ CHILD ASSEMBLY ===========
; =====================================
; =====================================

_LEB_Include(Path) => "#Include " . Path . "`n"
_LEB_Owner(Symbol) {
	Owner := _DriverProductionFileForSymbol(Symbol)
	AssertTrue(Owner != "", "one production owner is expected for " . Symbol)
	return _LEB_Include(Owner)
}

_LEB_Source(Extra := "") {
	global _DriverDir
	Fixtures := _DriverDir . "\tests\fixtures\layouts\layout_engine_"
	Code := "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn All, Off`n"
	Code .= _LEB_Include(_DriverDir . "\_generated\config_keys.ahk")
	for Symbol in ["_TextTailCodeUnits", "TickElapsed64", "UIASW_ContextMatches", "DeadKeyOutputs"]
		Code .= _LEB_Owner(Symbol)
	Code .= Extra . _LEB_Include(Fixtures . "ports.ahk")
	Code .= _LEB_Owner("RemapKey") . _LEB_Include(Fixtures . "load.ahk")
	Code .= _LEB_Include(Fixtures . "keys_cases.ahk") . _LEB_Include(Fixtures . "selection_cases.ahk")
	return Code . _LEB_Include(Fixtures . "run.ahk")
}

; Optional collaborators the driver probes with IsSet, defined only for the
; cases which need them present.
_LEB_Variant(Kind) {
	switch Kind {
		case "prefix": return '_ResetPrefixBuffer() => Note("buffer:prefix")`n'
		case "capsword": return 'CapsWordAutoOffObserveOutput(Character) => Note("observed:" . Character)`n'
		case "owners": return "global _Owner := 1, _Generation := 1`nTapHoldNewOwner() => _Owner`n"
			. "TapHoldOwnerCurrent(Owner) => Owner == _Owner`nKS_GetPhysicalInputGeneration() => _Generation`n"
		default: return ""
	}
}





; ===========================
; ===========================
; ======= 2/ CASES ==========
; ===========================
; ===========================

for _LEB_Row in [
	["load_order", "", "loading registers every layer in creation order"],
	["load_keys", "", "loading remaps the base layout and swaps the digit row"],
	["load_dead", "", "loading binds the dead keys and alternatives"],
	["emit", "", "a remap emit is serialized, claimable and recorded only when it reaches the screen"],
	["held_and_chord", "", "a held game key or a keyboard slot replaces the emit"],
	["letters", "", "accented keys read the picked letter at each press"],
	["register_plain", "", "a plain remap registers each variant at its level with its own send"],
	["register_alternative", "", "an alternative character gets a bare variant typed as text"],
	["register_feature", "", "an accented key falls back on the layout letter"],
	["register_lock_and_injected", "", "Win+L locks and an injected registrar owns the variants"],
	["lock_prefix", "prefix", "locking clears the hotstring feed and prefix buffer"],
	["criterion", "", "the Win fallback admission is one live identity per scan code"],
	["record_observed", "capsword", "every recorded character reaches CapsWord"],
	["caps_condition", "", "the CapsLock layer needs CapsLock without the nav layer"],
	["dead_compose", "", "a dead key composes, or types its character then the key"],
	["dead_discard", "", "invalid, expired, refused and paused captures type nothing"],
	["dead_control", "", "a consumed editing key is replayed with its modifiers"],
	["dead_reentry", "", "a second dead key cannot arm a second capture"],
	["dead_dispatch", "", "a chained base dead key types its bare character"],
	["roll_equal", "", "the chevron equal roll respects delay, Shift and the plus layer"],
	["roll_hashtag", "", "the hashtag quote roll respects delay, bracket switches and Shift"],
	["roll_handlers", "", "both roll handlers serialize and restore Critical"],
	["roll_register", "", "both rolls register with their own live admission"],
	["uia_context", "", "a selection context needs a window and a control"],
	["uia_publish", "", "only a current non blank selection is published"],
	["uia_backoff", "", "timeouts and missing patterns back off separately"],
	["uia_failed", "", "a failed worker clears the snapshot and names the error"],
	["uia_getter", "", "a selection snapshot is consumed once while current"],
	["poll_request", "", "an idle poll posts one bound request"],
	["poll_gates", "", "boot, pause, feature and typing gates stop the poll"],
	["poll_unchanged", "", "an unchanged idle window is not probed again"],
	["poll_host", "", "an unusable host is remembered without a request"],
	["poll_backoff", "", "backed off processes wait for their exact expiry"],
	["poll_worker", "", "an unready, refused or failing worker leaves no false receipt"],
	["poll_start", "", "the poll timer is armed exactly once"],
	["fresh_read", "", "only a moved input epoch authorizes a fresh read"],
	["wrap_callbacks", "", "fresh read continuations never type into a moved target"],
	["wrap_selected", "", "a selection is wrapped, with custom pairs and a safe fallback"],
	["wrap_gates", "", "disabled wrapping types the key"],
	["wrap_fresh", "owners", "a stale epoch starts a fresh read owned by the newest command"],
	["wrap_owner", "owners", "new input or ownership revokes a pending fresh read"]
]
	Test("layout engine: " . _LEB_Row[3], _LRPS_LevelCustody.Bind(0, false,
		_LEB_Source.Bind(_LEB_Variant(_LEB_Row[2])), [_LEB_Row[1]], "PASS layout-engine"))
