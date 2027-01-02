; tests/meta/menu/test_insert_id_discovery_label_collision.ahk

; ==============================================================================
; MODULE: Item ID Discovery Label-Collision Meta Test
; DESCRIPTION:
; Static source guard for finding insert-id-discovery-label-collision.
;
; A row's Win32 ID was once found by its visible text, first occurrence. When two
; rows of one menu share a caption, the retry was bound to the OTHER row, and a
; dropped click then ran the wrong command. A caption now names a row only when it
; is UNIQUE (_FindUniqueMenuItemIdByName); a shared one leaves the row to
; AutoHotkey's own delivery.
;
; This is a meta-static test (scans source text) because menu_dispatcher.ahk
; calls _MenuDispatcherInit() at top level (registers an OnMessage WM_COMMAND
; hook) and so cannot be #Included by the headless runner without blocking a
; clean exit. If a future refactor reverts to first-match-by-name, this fails.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================================
; ============================================
; ======= 1/ Unique caption assertions =======
; ============================================
; ============================================

_IIDLC_UniqueFinderRejectsCollisions() {
	Seg := _DriverFuncBody("_FindUniqueMenuItemIdByName")
	Assert(Seg != "", "_FindUniqueMenuItemIdByName must be defined in menu_dispatcher.ahk")
	; The finder must count matches and only return when exactly one was found,
	; so two items sharing a label cannot bind to the first occurrence.
	Assert(InStr(Seg, "Matches == 1") > 0,
		"_FindUniqueMenuItemIdByName must return the ID only when exactly one item matches the label (Matches == 1) - a collision must return 0")
}
Test("menu_dispatcher: _FindUniqueMenuItemIdByName returns only on a unique match (insert-id-discovery-label-collision)", _IIDLC_UniqueFinderRejectsCollisions)
