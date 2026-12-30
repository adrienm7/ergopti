; tests/unit/metrics/engine/privacy_edges/test_collection_default.ahk

; ==============================================================================
; MODULE: Collection Default Tests
; DESCRIPTION:
; Nothing typed is counted before the person asked for it: a driver that has
; read no choice yet holds the collection off.
;
; FEATURES & RATIONALE:
; 1. The value is taken while the script loads, before any test ran: a test that
;    changes the choice and fails to put it back cannot answer for the default.
; ==============================================================================

#Requires AutoHotkey v2.0

global _MCD_AtLoad := MetricsShortcuts.enabled

_MCD_OffAtFirst() {
	AssertEqual("Integer 0", Type(_MCD_AtLoad) . " " . _MCD_AtLoad, "typing is counted only once the person turned it on")
}
Test("Collection default: nothing is counted before the person asks for it (collection-default-off)", _MCD_OffAtFirst)
