; tests/unit/metrics/engine/reader_edges/test_manifest_no_store.ahk

; ==============================================================================
; MODULE: Manifest Without a Store Tests
; DESCRIPTION:
; Without an open store both manifests are empty, the app in front included: a
; time credited alone would show a day nobody counted.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk

_RXN_NoStore(Db, Lines) {
	KLHook.prev_app := "front.exe", KLHook.app_entered_at := 1000, KLHook.last_tick := 4000
	Index := "none"
	AssertEqual("{}", KLR_BuildManifestJson(0, , , &Index, 5000), "the encoded manifest")
	AssertEqual("{}", _WKB_Text(Index), "and its members")
	AssertEqual(0, KLR_ReadManifest(0, , , 5000).Count, "the plain manifest")
	AssertEqual(1, KLR_ReadManifest(Db, , , 5000).Count, "an empty store has the app in front")
}
Test("Manifest edges: without a store nobody is credited (manifest-edge-no-store)", ReaderStore_Run.Bind(_RXN_NoStore))
