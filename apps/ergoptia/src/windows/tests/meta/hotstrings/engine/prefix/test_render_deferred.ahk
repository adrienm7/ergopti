; tests/meta/hotstrings/engine/prefix/test_render_deferred.ahk

; ==============================================================================
; MODULE: PrefixWatcher Deferred-Render Guard Test
; DESCRIPTION:
; Regression guard for the per-keystroke typing latency. The hotstring preview
; tooltip is rebuilt from scratch on every render (Gui destroy + recreate +
; layered-window border + DWM); the HotPath profiler measured this at ~60 ms per
; matching keystroke and ~16 ms per no-match hide. Running it synchronously from
; _OnPrefixChar made every keystroke on a trigger prefix block for that long.
;
; THE FIX: _OnPrefixChar updates the buffer synchronously (cheap) then defers the
; render through _PrefixScheduleRender, a re-armable one-shot timer that coalesces
; a burst of keystrokes into ONE trailing render once typing pauses. The render
; itself (_LookupAndRender) must therefore never be called directly from the hot
; OnChar path — only from the debounce flush (_PrefixRenderFlush).
;
; This source-level assertion traces the immediate helpers reached from
; _OnPrefixChar and proves that the expensive renderer has one caller only: the
; deferred flush. That survives refactors which move buffer commits into helpers.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Test registrations =======
; =====================================
; =====================================

_MetaCheckPrefixRenderDeferred() {
	; Move-resilient: scan the hotstrings lib dir and the _OnPrefixChar body via
	; the framework helpers instead of a pinned hotstring_prefix_watcher.ahk path.
	; The _Prefix* render tokens are unique to hotstrings/engine, so the present-string
	; checks are unambiguous within that scope.
	DirSrc := _DriverDirsConcat("hotstrings/engine/catalogue", "hotstrings/engine/matcher")

	Assert(InStr(DirSrc, "_PrefixScheduleRender(") > 0,
		"hotstring_prefix_watcher.ahk must define the debounced render scheduler "
		. "_PrefixScheduleRender — without it the ~60 ms tooltip rebuild runs on "
		. "the synchronous keystroke path and every trigger-prefix keystroke lags")

	Assert(InStr(DirSrc, "_PrefixRenderFlush(") > 0,
		"hotstring_prefix_watcher.ahk must define the debounce flush _PrefixRenderFlush")

	; Scope to the hot _OnPrefixChar body. The bare-name helper anchors on the
	; column-0 definition, so it never matches the _OnPrefixCharProfiled shim.
	FnBody := _DriverFuncBody("_OnPrefixChar")
	Assert(FnBody != "",
		"hotstring_prefix_watcher.ahk must define _OnPrefixChar(IH, Char) — entry point not found")

	AppendBody := _DriverFuncBody("_PrefixAppendTypedChar")
	PostFireBody := _DriverFuncBody("_PrefixCommitPostFireEffect")
	FlushBody := _DriverFuncBody("_PrefixRenderFlush")
	Assert(AppendBody != "", "_PrefixAppendTypedChar() must own the no-fire buffer commit")
	Assert(PostFireBody != "", "_PrefixCommitPostFireEffect() must own the fired buffer commit")
	Assert(FlushBody != "", "_PrefixRenderFlush() must own the deferred renderer call")
	Assert(InStr(FnBody, "_PrefixAppendTypedChar(") > 0
		and InStr(FnBody, "_PrefixCommitPostFireEffect(") > 0,
		"_OnPrefixChar must route both no-fire and fired buffer states through their canonical helpers")

	for Name, HelperBody in Map(
		"_PrefixAppendTypedChar", AppendBody,
		"_PrefixCommitPostFireEffect", PostFireBody
	) {
		Assert(InStr(HelperBody, "_PrefixScheduleRender(") > 0,
			Name . " must request preview work through the debounce scheduler")
		Assert(InStr(HelperBody, "_LookupAndRender(") == 0,
			Name . " is synchronous keystroke work and must never rebuild the tooltip directly")
	}

	Src := _DriverSourceNoComments()
	Assert(Src != "", "driver source must be readable for the renderer caller-class guard")
	LookupCount := 0
	Pos := 1
	while (Pos := InStr(Src, "_LookupAndRender(", true, Pos)) {
		LookupCount += 1
		Pos += StrLen("_LookupAndRender(")
	}
	AssertEqual(2, LookupCount,
		"_LookupAndRender must have exactly one production caller: its definition plus _PrefixRenderFlush")
	Assert(InStr(FlushBody, "_LookupAndRender()") > 0,
		"the sole expensive-render caller must remain the deferred flush")
}

Test("meta prefix: _OnPrefixChar defers the tooltip render off the keystroke path",
	_MetaCheckPrefixRenderDeferred)
