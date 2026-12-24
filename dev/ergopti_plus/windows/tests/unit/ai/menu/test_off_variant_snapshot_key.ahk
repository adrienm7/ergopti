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

; The forwarder is written as an AutoHotkey source: UTF-8 BOM first, LF only.
; Written without the BOM, the encoding gate refused it (2026-12-18).
_AiOffForwarder_IsBomLfSource() {
	Path := A_Temp . "\ergopti_ai_off_forwarder_" . A_TickCount . ".ahk"
	try {
		AssertTrue(FSWrite(Path, AiOffVariant_ForwarderText()), "the forwarder write must commit")
		Bytes := FileRead(Path, "RAW")
		AssertTrue(Bytes.Size > 3, "the forwarder must hold its include")
		AssertEqual(0xEF, NumGet(Bytes, 0, "UChar"))
		AssertEqual(0xBB, NumGet(Bytes, 1, "UChar"))
		AssertEqual(0xBF, NumGet(Bytes, 2, "UChar"))
		loop Bytes.Size
			AssertTrue(NumGet(Bytes, A_Index - 1, "UChar") != 13, "the forwarder must use LF only")
		AssertContains(FileRead(Path, "UTF-8"), "graph_off.ahk")
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("AI-off variant: the forwarder is a UTF-8 BOM, LF AutoHotkey source "
	. "(ai-off-forwarder-bom)", _AiOffForwarder_IsBomLfSource)
