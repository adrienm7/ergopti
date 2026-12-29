; tests/unit/menu/builder/test_menu_rebuild_live_generations.ahk

; ==============================================================================
; MODULE: Generations of the Live Hotstring Rebuild
; DESCRIPTION:
; The live hotstring rebuild owner publishes the newest generation it built,
; is drained once nothing newer was asked, and releases itself and the matcher
; fence only then; a failed pass keeps both when a newer request is waiting,
; so that request gets its own pass.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMRBLG_With(Body) {
	global _HSLR_RequestedGeneration, _HSLR_PublishedGeneration, _HSLR_Active, HSE_RebuildInProgress
	Saved := [_HSLR_RequestedGeneration, _HSLR_PublishedGeneration, _HSLR_Active, HSE_RebuildInProgress]
	try Body.Call()
	finally {
		_HSLR_RequestedGeneration := Saved[1], _HSLR_PublishedGeneration := Saved[2]
		_HSLR_Active := Saved[3], HSE_RebuildInProgress := Saved[4]
	}
}

_TMRBLG_Set(Requested, Published) {
	global _HSLR_RequestedGeneration, _HSLR_PublishedGeneration, _HSLR_Active, HSE_RebuildInProgress
	_HSLR_RequestedGeneration := Requested, _HSLR_PublishedGeneration := Published
	_HSLR_Active := true, HSE_RebuildInProgress := true
}

_TMRBLG_Publish() {
	global _HSLR_PublishedGeneration
	_TMRBLG_Set(5, 3)
	_HSLR_PublishGeneration(4)
	AssertEqual(4, _HSLR_PublishedGeneration, "a built generation is published")
	_HSLR_PublishGeneration(2)
	AssertEqual(4, _HSLR_PublishedGeneration, "an older one never goes back")
	AssertFalse(_HSLR_IsDrained(), "a newer request is still waiting")
	_HSLR_PublishGeneration(5)
	AssertTrue(_HSLR_IsDrained(), "drained once the newest request is built")
}
Test("live hotstrings: the newest built generation is published, and drains the owner",
	_TMRBLG_With.Bind(_TMRBLG_Publish))

_TMRBLG_Release() {
	global _HSLR_Active, HSE_RebuildInProgress
	_TMRBLG_Set(5, 4)
	AssertFalse(_HSLR_TryReleaseIfDrained(), "work still waiting keeps the owner")
	AssertTrue(_HSLR_Active && HSE_RebuildInProgress, "and the matcher fence")
	_TMRBLG_Set(5, 5)
	AssertTrue(_HSLR_TryReleaseIfDrained(), "a drained owner is released")
	AssertFalse(_HSLR_Active || HSE_RebuildInProgress, "with its fence")
	_TMRBLG_Set(6, 4)
	AssertFalse(_HSLR_TryReleaseFailedGeneration(5), "a failed pass keeps the owner for a newer request")
	AssertTrue(_HSLR_Active && HSE_RebuildInProgress)
	AssertTrue(_HSLR_TryReleaseFailedGeneration(6), "a failed newest pass releases it")
	AssertFalse(_HSLR_Active || HSE_RebuildInProgress, "with its fence")
}
Test("live hotstrings: the owner is released only when no newer request waits",
	_TMRBLG_With.Bind(_TMRBLG_Release))
