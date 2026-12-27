; tests/unit/shortcuts/engine/sequences/test_sequences_capture_release.ahk

; ==============================================================================
; MODULE: Key Releases During a Waiting Sequence (Windows)
; DESCRIPTION:
; The keys of the first chord come up after the capture started: their release
; arrives with no press before it, and must pass without a fault.
; ==============================================================================

#Requires AutoHotkey v2.0

_SQCR_Releases() {
	_SQRW_With(Map("seq-primary_k-s", "none_such"), Map("next_key_timeout_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		; A release before anything was captured, as after a reload mid-sequence.
		_ShortcutSequencesOnCaptureUp("", 0x4B, 0x25)
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("primary_k", A_TickCount))
		Capture := Runtime["capture"]
		for Key in [[0x4B, 0x25], [0xA2, 0x1D]]
			_ShortcutSequencesOnCaptureUp(Capture, Key*)
		AssertEqual(0, Runtime["held"].Count)
		AssertTrue(Runtime["engine"].Waiting(), "the sequence still waits for its next key")
	}
}
Test("shortcut sequences: releasing the first chord raises nothing (sequences-capture-release)", _SQCR_Releases)
