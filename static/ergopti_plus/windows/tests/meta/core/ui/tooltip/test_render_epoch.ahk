; tests/meta/core/ui/tooltip/test_render_epoch.ahk
#Requires AutoHotkey v2.0

Test_TooltipRenderUsesImmutableGeneration() {
	Body := _DriverFuncBody("_TooltipShowNow")
	Assert(Body != "", "_TooltipShowNow must exist before checking render fences")
	Assert(InStr(Body, "RenderGeneration := _TooltipGeneration") > 0,
		"_TooltipShowNow must capture the generation it owns before rendering")
	Assert(InStr(Body, "if (RenderGeneration != _TooltipGeneration") > 0,
		"_TooltipShowNow must abandon a render superseded by a re-entrant show/hide")
	Assert(InStr(Body,
		'TooltipHide("BuildFail", true, RenderGeneration,') > 0
		and InStr(Body, "RequestSerial") > 0,
		"a failed render must pass its generation + request owner into the central hide transaction, which refuses stale A after B")

	ResolvePos := InStr(Body, "_TooltipResolvePosition(IsPreview)")
	Assert(ResolvePos > 0, "position resolution must exist before searching its guard")
	ResolveGuard := InStr(Body, "if (RenderGeneration != _TooltipGeneration", false, ResolvePos)
	Present := InStr(Body, "_TooltipPresentStack")
	Assert(ResolvePos > 0 and ResolveGuard > ResolvePos and Present > ResolveGuard,
		"_TooltipShowNow must recheck ownership after position resolution before presenting")
}

Test("tooltip: a re-entrant render cannot present or hide a newer generation", Test_TooltipRenderUsesImmutableGeneration)

Test_TooltipShowDebouncesHeavyRenderWork() {
	Entry := _DriverFuncBody("TooltipShow")
	; The literal is asserted deliberately, and the assertion below now says why.
	; It reads like a mechanism check — "defer via a timer" would be the obvious
	; weaker form — but the exact delay IS the guarantee here: the preview render
	; must land preview_render_throttle_ms + TOOLTIP_RENDER_DEBOUNCE_MS after the
	; last character in order to clear TOOLTIP_UIA_IDLE_REQUIRED_MS, and a
	; computed delay satisfies "defer via a timer" while breaking that. The
	; relationship itself is pinned by test_debounce_is_load_bearing.ahk.
	Assert(InStr(Entry,
		"Request.TimerFn := _TooltipDeferredShowFn.Bind(Request.Serial)") > 0
		and InStr(Entry,
			"SetTimer(Request.TimerFn, -TOOLTIP_RENDER_DEBOUNCE_MS, TimerPriority)") > 0,
		"TooltipShow must hand rendering to a timer armed with TOOLTIP_RENDER_DEBOUNCE_MS itself, so that GUI/UIA work never runs in the prefix-watcher callback AND the render lands late enough to clear the UIA idle gate. A shorter or computed delay leaves every constant untouched while making stage 2 of the position cascade unreachable")
	Assert(InStr(Entry, "_TooltipBuildGui(") = 0 and InStr(Entry, "_TooltipResolvePosition(") = 0,
		"TooltipShow must not build a Gui or resolve UIA position synchronously on the keyboard path")
	Resolve := _DriverFuncBody("_TooltipResolvePosition")
	CachePos := InStr(Resolve, "_TooltipPositionCache")
	UiaPos := InStr(Resolve, "_TooltipScheduleUiaBounds")
	Assert(CachePos > 0 and UiaPos > CachePos,
		"_TooltipResolvePosition must consult its HWND-fenced position cache before dispatching the isolated UIA request")
}
Test("tooltip: prefix-path show debounces GUI/UIA work and caches non-caret position", Test_TooltipShowDebouncesHeavyRenderWork)
