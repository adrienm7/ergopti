; hotstrings/engine/matcher/live_toggle.ahk

; ==============================================================================
; MODULE: Hotstring Live-Toggle Classification
; DESCRIPTION:
; Every hotstring section toggle applies live. The registration is one
; re-runnable RegisterAllHotstrings(): the live path clears the engine and
; re-runs it in-process (RebuildHotstringsLive), which re-evaluates every
; "if Features[...]" guard, so cross-dependencies (sfbs_reduction.bu reads
; magic_key.text_expansion), inline-generated sections (comma_j, rolls
; operators), the boot-captured SpaceAroundSymbols, the HSE raw-callback Ê dead
; key and « … » rule, and the programmable hotstrings (UserHotstringsInit) all
; follow the published state.
;
; FEATURES & RATIONALE:
; 1. No reload-only exception: the Ê dead key and the « … » rule were pinned to
;    the Reload route until 2026-12-12 as a conservative default after their
;    move to HSE raw callbacks, though the rebuild re-registers them.
; 2. Pure and dependency-light: the helper below touches no menu, no path
;    translator and no OS API, so it is unit-testable in isolation.
; ==============================================================================





; ====================================
; ====================================
; ======= 1/ Pure Helpers ============
; ====================================
; ====================================

; Returns true when FullPath is a personal hotstring section ("Personal.<id>"),
; which is always live-eligible: personal sections are loaded purely via
; LoadHotstringsSection with no cross-feature dependency.
; @param FullPath {String} v1 dotted feature path.
; @returns {Boolean}
_HS_IsPersonalLiveToggle(FullPath) {
	Parts := StrSplit(FullPath, ".")
	return (Parts.Length == 2 and Parts[1] == "Personal")
}
