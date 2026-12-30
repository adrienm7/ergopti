; tests/unit/layouts/engine/test_layout_edges_behaviour.ahk

; ==============================================================================
; MODULE: Layout Engine Edge Behavior
; DESCRIPTION:
; Further cases over the recording ports of the layout engine, with a digit row
; reaching the scan codes that end in a letter.
; ==============================================================================


; =====================================
; =====================================
; ======= 1/ CHILD AND CASES ==========
; =====================================
; =====================================

_LEE_Source(Variant := "") {
	global _DriverDir
	Extra := Variant == "owner_only" ? "TapHoldNewOwner() => 1`n" : _LEB_Variant(Variant)
	; The child has no suite constants: it waits for the host as long as the suite does.
	Source := _LEB_Source(Extra . "global TEST_NATIVE_SETTLE_TIMEOUT_MS := " . TEST_NATIVE_SETTLE_TIMEOUT_MS . "`n")
	Ports := _LEB_Include(_DriverDir . "\tests\fixtures\layouts\layout_engine_ports.ahk")
	Run := _LEB_Include(_DriverDir . "\tests\fixtures\layouts\layout_engine_run.ahk")
	Fixtures := _DriverDir . "\tests\fixtures\layouts\"
	Source := StrReplace(Source, Ports, Ports . _LEB_Include(Fixtures . "layout_engine_edge_setup.ahk"))
	return StrReplace(Source, Run, _LEB_Include(Fixtures . "layout_engine_edge_cases.ahk") . Run)
}

for _LEE_Row in [
	["load", "", "loading registers exactly the variants of the tables"],
	["digit_keys", "", "each static digit variant sends its own digit"],
	["symbols_first", "", "each symbols-first key sends its own level, or leaves it to the layout"],
	["row_edges", "", "each reordered edge key sends its own level, or leaves it to the layout"],
	["plain_remap", "", "a plain key asks for no accented letter"],
	["criterion_default", "", "a roll criterion asked without a name passes none on"],
	["replies", "", "a reply without text or pattern publishes nothing"],
	["publish_serialized", "", "a reply is checked and published under one transaction"],
	["typing_gate", "", "the probe stops before the host while typing"],
	["split_context", "", "a context that moves under the probe sends no request"],
	["poll_detail", "", "the poll timing carries no detail"],
	["send_prefix", "owners", "a wrap types nothing before the selection"],
	["roll_wraps", "", "the rolls wrap in their symbol after their own delay"],
	["roll_debug", "", "the roll debug line names no section outside a bracket"],
	["held", "", "a held key is taken in one serialized press"],
	["lock", "", "locking is serialized"],
	["owner_only", "owner_only", "a deferred read needs both ownership ports"],
	["fresh_nothing", "owners", "without a selection nothing is read later"]
]
	Test("layout engine edge: " . _LEE_Row[3], _LRPS_LevelCustody.Bind(0, false,
		_LEE_Source.Bind(_LEE_Row[2]), ["edge_" . _LEE_Row[1]], "PASS layout-engine"))
