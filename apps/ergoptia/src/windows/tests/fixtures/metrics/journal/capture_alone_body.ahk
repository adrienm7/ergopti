; tests/fixtures/metrics/journal/capture_alone_body.ahk

; ==============================================================================
; MODULE: Lone Capture Cases
; DESCRIPTION:
; The capture in a process that does not load the counters of words: what ends a
; word has nobody to tell, and the key is judged and recorded all the same.
; ==============================================================================

#Requires AutoHotkey v2.0

; Read while the sources below load.
global _VendorDir := A_ScriptDir . "\..\..\..\..\vendor"

#Include ../child_harness.ahk
#Include ../../../../core/fs/adapters/file_system.ahk
#Include ../../../../core/text/engine/utils.ahk
#Include ../../../../core/logger/engine/tick_count.ahk
#Include ../../../../metrics/engine/walker/walker.ahk
#Include ../../../../metrics/engine/keystats.ahk
#Include ../../../../metrics/engine/filters.ahk
#Include ../../../../metrics/engine/capture/hook.ahk
#Include ../../../../metrics/engine/system/watchers.ahk

HotPath_Now() => 0
HotPath_LogIfSlow(*) => 0
WallClockTimestamp(*) => "2026-01-02 03:04:05.006"
WPMWidget_Push(*) => 0

Reset() {
	Keystats.initialized := true, Keystats.lifecycle_generation := 5, Keystats.health_privacy_hits := 0
	Keystats.buffer_events := [], Keystats.buffer_text := ""
	KLHook.capture_queue := [], KLHook.capture_owner := false, KLHook.last_tick := 1000
	KLWatch.is_session_active := true, KLWatch.session_started_at := 900, KLWatch.last_authorized_tick := 1000
	KLWatch.privacy_interrupted := false
	Same(0, IsSet(KL_Roi_DiscardWord), "this process holds no counter of words")
}

Case_Private() {
	KL_Hook_OnChar({}, "a", (*) => true, 1010)
	Same("1  ", Keystats.health_privacy_hits . " " . Keystats.buffer_text . " " . Logs(), "a private key is counted")
}

Case_EndedWord() {
	KL_Hook_OnChar({}, "a", (*) => false, 1010, (*) => KLHook.capture_generation += 1)
	Same("a ", Keystats.buffer_text . " " . Logs(), "a capture that ends has no word to end")
}

Child_RunCases(Reset, Case_Private, Case_EndedWord)
