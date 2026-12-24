; tests/meta/hotstrings/engine/personal/test_new_section_seed.ahk

; ==============================================================================
; MODULE: Personal-Hotstring New-Section Live-Toggle Seed Meta Test
; DESCRIPTION:
; Behaviour guard for finding F4 (personal-hotstring-live-toggle-seed).
;
; A personal-hotstring section created live via the editor's "Nouvelle section"
; button was never seeded into Features["hotstrings"]["personal"] — only the
; boot-time pass (Ergoptia.ahk) and the bulk enable/disable-all path
; (HS_TogglePersonalAllSections) called EnsurePersonalHotstringFeature. Reopening
; the tray menu and toggling the brand-new section's checkbox therefore called
; _HS_TryLiveToggleV2 -> WriteFeatureV2 on an unresolved v2 path: WriteFeatureV2
; returned false with ZERO logging, and the caller ignored the return value,
; rebuilt the (unchanged) hotstring engine, and reported success.
;
; The fix seeded the Features node where the section was created (the native
; editor, removed on 2026-11-11; the WebView save enables new sections through
; HS_EnableNewPersonalSections), and added two defensive backstops mirroring the existing
; manifest-driven code path: WriteFeatureV2 now logs a WARNING on an unresolved
; path (like its sibling WriteFeatureBatchV2 already does), and
; MenuRowWithLabel now skips (with a WARNING) an item whose feature does not
; resolve, mirroring MenuRowFromManifest's guard.
; ==============================================================================

#Requires AutoHotkey v2.0




; Builds a row for a live section the Features Map does not hold, then for one
; it does, and records the WARNING the skip must leave.
_PHNS_AssertMenuRowWithLabelGuarded() {
	global Features
	Saved := Features
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		Features := Map("hotstrings", Map("personal", Map("seeded", Map("enabled", true))))
		AssertEqual("", MenuRowWithLabel("hotstrings.personal.unseeded", "Unseeded", "Personal"),
			"an unresolved v2 path must yield no row rather than a toggle that silently no-ops")
		Warned := false
		for Line in Lines
			Warned := Warned || (InStr(Line, "[WARNING]") && InStr(Line, "hotstrings.personal.unseeded"))
		AssertTrue(Warned, "the skipped row must be logged at WARNING")
		Row := MenuRowWithLabel("hotstrings.personal.seeded", "Seeded", "Personal")
		AssertTrue(Row is Map, "a seeded section still gets its row, so the refusal above is not vacuous")
		AssertTrue(Row["checked"], "and the row reflects the seeded state")
	} finally {
		LoggerClearTestSink()
		Features := Saved
	}
}
Test("menu: MenuRowWithLabel skips an unresolved v2 path instead of wiring a dead toggle (personal-hotstring-live-toggle-seed)",
	_PHNS_AssertMenuRowWithLabelGuarded)
