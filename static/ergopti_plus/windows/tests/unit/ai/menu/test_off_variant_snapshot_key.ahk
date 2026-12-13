; tests/unit/ai/menu/test_off_variant_snapshot_key.ahk

; ==============================================================================
; MODULE: AI-Off Variant Snapshot Key Tests
; DESCRIPTION:
; The menu snapshot the AI-off variant renders holds the AI switch's label and
; greying as the full driver showed them. A snapshot taken paused labels the
; switch « Enable AI — Unavailable » and greys it, so it must not serve a start
; that is not paused, and the reverse.
; ==============================================================================

#Requires AutoHotkey v2.0

_AiOffKey_PauseChangesTheKey() {
	WasSuspended := A_IsSuspended
	try {
		Suspend(false)
		Ready := AiOffVariant_SnapshotKey()
		Suspend(true)
		Paused := AiOffVariant_SnapshotKey()
		AssertTrue(Ready != Paused,
			"a snapshot taken paused must not serve a start that is not paused")
		AssertContains(Paused, "|paused|")
		AssertContains(Ready, "|running|")
	} finally {
		Suspend(WasSuspended)
	}
}
Test("AI-off variant: the snapshot key carries the AI switch's greying "
	. "(ai-off-snapshot-pause)", _AiOffKey_PauseChangesTheKey)
