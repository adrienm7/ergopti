; tests/unit/ai/prediction/flow/test_prediction_paint_owner.ahk

; ==============================================================================
; MODULE: Who Owns a Prediction Paint (Windows)
; DESCRIPTION:
; Each paint names its request, its source and its stage, and a superseded or
; covered one is dropped; the time to the pixels is logged from what the tooltip
; committed. Inline mode, which types the answer instead of painting it, is
; checked at the keyboard boundary.
;
; FEATURES & RATIONALE:
; 1. The fixtures are those of test_prediction_request_admission.ahk and
;    test_prediction_display_surface.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Who owns a paint =======
; ===================================
; ===================================

_LXP_PaintOwner() {
	_LXA_Run(_LXC_Settings(), _Body)
	_Body(World) {
		global _LLM_Engine
		_LXC_Paint(["un", "deux"], false, 2)
		AssertEqual("show", World.Order(), "an intermediate paint does not close the timings")
		Meta := World.Last("show")["meta"]
		AssertEqual(2, World.Last("show")["active"])
		AssertEqual(40, Meta["offer_id"])
		AssertEqual(A_ScriptHwnd . "/7", _LXA_Pair(Meta["accept_source"]))
		AssertEqual("editor.exe", Meta["app_name"])
		AssertTrue(Meta["is_final"] == false)
		AssertTrue(Meta["render_guard"].Call())
		World.Clear()
		Before := A_TickCount
		_LXC_Paint(["un"], true)
		AssertEqual("chain_timing final", World.Order(), "the timings are fixed before the bar that prints them")
		Tick := World.Last("chain_timing")["tick"]
		AssertTrue(Tick >= Before && Tick <= A_TickCount)
		Meta := World.Last("final")["meta"]
		AssertTrue(Meta["is_final"] == true)
		_LLM_Engine["request_id"] := 41
		AssertFalse(Meta["render_guard"].Call())
		LLM_Engine_OnResults(["libre"], "Je vais au ")
		Meta := World.Last("show")["meta"]
		AssertEqual("", Meta["offer_id"], "a paint outside any request")
		AssertEqual("", Meta["accept_source"])
		AssertEqual("", Meta["app_name"])
		AssertFalse(Meta.Has("render_guard"))
	}
}
Test("LLM paint: each one names its request, its source and its stage", _LXP_PaintOwner)

; A keystroke during the preparation of the paint: the older text is not shown.
_LXP_SupersededPaint() {
	_LXA_Run(_LXC_Settings(), _Body)
	_Body(World) {
		global _LLM_Engine, _TooltipActiveSurface
		World.Tooltip.DuringOpts := () => _LLM_Engine["request_id"] := 41
		_LXC_Paint(["un"], true)
		AssertEqual("", World.Order())
		AssertEqual(1, World.Logged("Prediction superseded during render — discarding request #40."))
		World.Tooltip.DuringOpts := 0
		_LLM_Engine["request_id"] := 40
		_TooltipActiveSurface := {}
		_LXC_Paint(["un"], true)
		AssertEqual("", World.Order(), "a hotstring tooltip shown meanwhile keeps the surface")
		AssertEqual(1, World.Logged("Prediction #40 dropped: a hotstring tooltip is shown."))
		LLM_Engine_OnResults(["libre"], "Je vais au ")
		AssertEqual("show", World.Order(), "a paint outside any request is not held")
	}
}
Test("LLM paint: a superseded or covered answer is dropped", _LXP_SupersededPaint)

; The slow render line names the segment and whether the paint was final.
_LXP_SlowRender() {
	global _HOTPATH_SLOW_MS_BY_SEGMENT
	Gate := _HotPathNestingOwner().Gate
	SavedLimits := _HOTPATH_SLOW_MS_BY_SEGMENT, SavedLogged := Gate.LastLogged, SavedWithheld := Gate.Withheld
	try {
		_HOTPATH_SLOW_MS_BY_SEGMENT := SavedLimits.Clone()
		_HOTPATH_SLOW_MS_BY_SEGMENT["LLM.Render"] := -1
		for Final, Detail in Map(true, "final=true", false, "final=false") {
			Gate.Reset()
			_LXA_Run(_LXC_Settings(), _LXP_AssertSlowRender.Bind(Final, Detail))
		}
	} finally {
		_HOTPATH_SLOW_MS_BY_SEGMENT := SavedLimits
		Gate.LastLogged := SavedLogged, Gate.Withheld := SavedWithheld
	}
}
_LXP_AssertSlowRender(Final, Detail, World) {
	_LXC_Paint(["un"], Final)
	AssertEqual(1, World.Logged("Slow LLM.Render:"))
	AssertTrue(World.Logged(Detail) >= 1, "its context says " . Detail)
}
Test("LLM paint: a slow render is reported with its stage", _LXP_SlowRender)





; =====================================
; =====================================
; ======= 2/ Time to the pixels =======
; =====================================
; =====================================

_LXP_DispatchPath() {
	Perf := { Id: 40, Started: A_TickCount, Path: "preparing", FirstVisible: false, FinalLogged: false }
	_LXA_Run(Map("performance_request", Perf), _Body)
	_Body(World) {
		global _LLM_Engine
		AssertTrue(_LLM_Engine_PerformancePath(39, "exact_cache") == false, "another request")
		AssertEqual("preparing", Perf.Path)
		AssertEqual(0, World.Lines.Length)
		AssertTrue(_LLM_Engine_PerformancePath(40, "exact_cache") == true)
		AssertEqual("exact_cache", Perf.Path)
		AssertEqual(1, World.Logged("path=exact_cache, backend=api"))
		_LLM_Engine.Delete("backend")
		_LLM_Engine_PerformancePath(40, "network_batch")
		AssertEqual(1, World.Logged("path=network_batch, backend=unconfigured"))
		_LLM_Engine.Delete("performance_request")
		AssertTrue(_LLM_Engine_PerformancePath(40, "exact_cache") == false, "nothing measured")
		AssertTrue(_LLM_Engine_PerformanceRender(40, 1, true) == false)
	}
}
Test("LLM timings: the path of a request is recorded for that request only", _LXP_DispatchPath)

; Receipts of one request in order, and the stage each one is logged as.
_LXP_RenderStages() {
	Scenarios := [
		[[1, false, "first_visible"], [1, false, ""], [0, true, "final_refused"], [1, true, ""]],
		[[0, false, ""], ["1", false, ""], [1, true, "final_visible"], [1, false, ""]],
		[[0, true, "final_refused"], [1, false, "first_visible"], [1, false, ""]],
		[["1", true, "final_refused"]], [[-1, true, "final_refused"]], [[7, true, "final_visible"]]
	]
	for Index, Steps in Scenarios
		_LXA_Run(Map("performance_request", { Id: 40, Started: A_TickCount, Path: "network_batch",
			FirstVisible: false, FinalLogged: false }), _LXP_AssertStages.Bind(Index, Steps))
}
_LXP_AssertStages(Index, Steps, World) {
	for Position, Step in Steps {
		World.Clear()
		Where := "scenario " . Index . ", receipt " . Position
		AssertTrue(_LLM_Engine_PerformanceRender(40, Step[1], Step[2]) == (Step[3] != ""), Where)
		AssertEqual(Step[3] == "" ? 0 : 1, World.Lines.Length, Where)
		if (Step[3] != "")
			AssertEqual(1, World.Logged("Prediction request #40 presentation: stage=" . Step[3] . ", path=network_batch"), Where)
	}
}
Test("LLM timings: the first visible paint and the final one are each logged once", _LXP_RenderStages)

; The receipt of the tooltip decides, for the paint that just happened.
_LXP_ReceiptIsRecorded() {
	for Receipt, Stage in Map(1, "final_visible", 0, "final_refused")
		_LXA_Run(_LXC_Settings(Map("performance_request", { Id: 40, Started: A_TickCount, Path: "exact_cache",
			FirstVisible: false, FinalLogged: false })), _LXP_AssertReceipt.Bind(Receipt, Stage))
}
_LXP_AssertReceipt(Receipt, Stage, World) {
	World.Tooltip.Receipt := Receipt
	_LXC_Paint(["un"], true)
	AssertEqual(1, World.Logged("stage=" . Stage))
}
Test("LLM timings: a paint is logged by what the tooltip committed", _LXP_ReceiptIsRecorded)





; ==============================
; ==============================
; ======= 3/ Inline mode =======
; ==============================
; ==============================

; Runs Body(World, Sent) with the keyboard recorded and this window focused.
_LXP_Inline(Body, InlineOn := true) {
	_LXA_Run(_LXC_Settings(Map("inline_autotype", InlineOn)), _Run)
	_Run(World) {
		_LPP_WithKeyboard(_Typed)
		_Typed(Sent) {
			global _LLM_Bridge_ReadLiveFocus
			SavedFocus := _LLM_Bridge_ReadLiveFocus
			_LLM_Bridge_ReadLiveFocus := () => Map("hwnd", A_ScriptHwnd, "control", 7)
			try
				Body(World, Sent)
			finally
				_LLM_Bridge_ReadLiveFocus := SavedFocus
		}
	}
}

_LXP_InlineTypesTheAnswer() {
	_LXP_Inline(_Body)
	_Body(World, Sent) {
		global _LLM_Engine
		for Index, Row in [[1, "un"], [2, "deux"], [3, "trois"], [9, "trois"], [0, "un"]] {
			_LXC_Paint(["un", "deux", "trois"], true, Row[1])
			AssertEqual(Index, Sent.Length, "the final answer is typed once")
			AssertEqual("{Text}" . Row[2], Sent[Index])
			AssertEqual(Row[2], _LLM_Engine["inline_last_typed"])
		}
		AssertEqual("", World.Order(), "inline mode owns the whole surface")
		_LXC_Paint(["un"], false)
		AssertEqual("show", World.Order(), "an answer still growing is not typed")
		AssertEqual(5, Sent.Length)
	}
}
Test("LLM inline: the active final answer is typed instead of shown", _LXP_InlineTypesTheAnswer)

_LXP_InlineLeavesToTheTooltip() {
	_LXP_Inline(_Body)
	_Body(World, Sent) {
		_LXC_Paint([], true)
		_LXC_Paint([""], true)
		AssertEqual("chain_timing final chain_timing final", World.Order(), "nothing to type")
		World.Clear()
		_LXC_Paint(["jeudi", "vite"], true, 1, Map("jeudi", Map("span", "jd", "deleted_text", "jd", "deletes", 2)))
		AssertEqual("chain_timing final", World.Order(), "erasing typed text needs the user's own accept")
		AssertEqual(1, World.Logged("Inline auto-type leaves a rewrite to the tooltip: it erases typed text."))
		AssertEqual(0, Sent.Length)
		_LXC_Paint(["jeudi", "vite"], true, 2, Map("jeudi", Map("span", "jd", "deleted_text", "jd", "deletes", 2)))
		AssertEqual("{Text}vite", Sent[1], "the slot beside it erases nothing")
	}
	_LXP_Inline(_Off, false)
	_Off(World, Sent) {
		_LXC_Paint(["un"], true)
		AssertEqual("chain_timing final", World.Order())
		AssertEqual(0, Sent.Length, "inline mode off types nothing")
	}
}
Test("LLM inline: empty answers and rewrites go to the tooltip", _LXP_InlineLeavesToTheTooltip)

_LXP_InlineRefusals() {
	_LXP_Inline(_Body)
	_Body(World, Sent) {
		global _LLM_Engine
		Suspend(true)
		try
			_LXC_Paint(["un"], true)
		finally
			Suspend(false)
		AssertEqual(1, World.Logged("Inline auto-type skipped while suspended."))
		LLM_Engine_OnResults(["un"], "Je vais au ", 1, true, 39, "current")
		LLM_Engine_OnResults(["un"], "Je vais au ", 1, true, 40, "older")
		AssertEqual(1, World.Logged("prediction superseded during render (request #39)."))
		AssertEqual(1, World.Logged("prediction superseded during render (request #40)."))
		AssertEqual(0, Sent.Length)
		AssertEqual("", World.Order(), "a refused answer is not shown either")
		LLM_Engine_OnResults(["un"], "Je vais au ", 1, true)
		AssertEqual(0, Sent.Length)
		AssertEqual(1, World.Logged("Inline auto-type was not injected:"), "without a request the sender itself refuses")
	}
}
Test("LLM inline: a paused driver and an older answer type nothing", _LXP_InlineRefusals)

_LXP_InlineOutcome() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		LLM_Engine_OnInlineInjectComplete(0)
		AssertEqual(0, World.Lines.Length, "a clean output has nothing to say")
		LLM_Engine_OnInlineInjectComplete(0, true, "late clipboard")
		AssertEqual(1, World.Logged("Inline output completed with a non-retryable warning: late clipboard"))
		LLM_Engine_OnInlineInjectComplete(0, false, "focus moved")
		AssertEqual(1, World.Logged("Inline auto-type was not injected: focus moved"))
		AssertEqual(2, World.Lines.Length, "a refused output is reported once")
	}
}
Test("LLM inline: a refused output and a partial one are told apart", _LXP_InlineOutcome)
