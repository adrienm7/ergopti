; tests/fixtures/core/ui/prediction_bubble_body.ahk

; ==============================================================================
; MODULE: Prediction Bubble
; DESCRIPTION:
; Shows, moves, accepts and hides the bubble of the predictions over stand-ins of
; the windows, of the measures, of the shared bubble and of the navigation keys.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\bubble_doors.ahk

; From here on the pieces of the picture are told once, then left out.
Drawn := "slow\(Tooltip\.ResolvePos"
Corrected := {Text: "whole", Chunks: [{type: "equal", text: " He"}, {type: "insert", text: "llo"}, {type: "drop", text: "x"}], NextWords: "world", HasCorrections: true}
Run("show one", () => LLM_TooltipShow("text", 1, true), , true), Run("show two", () => LLM_TooltipShow(["first", Corrected], 2, true)), Run("show the first of two", () => LLM_TooltipShow(["first", Corrected], 1, true))
Run("show some still awaited", () => LLM_TooltipShow(["first", "", "..."], 1)), Run("show none yet", () => LLM_TooltipShow(["", " "], 1)), Run("show the final ones only", () => LLM_TooltipShow(["", "a", "", "b", ""], 5, true), , , Drawn), Run("show the final ones, none", () => LLM_TooltipShow(["", " "], 1, true))
for Name, Payload in Map("nothing", "", "a number", 5, "no slot", [])
	Run("show " . Name, LLM_TooltipShow.Bind(Payload)), Run("show at last " . Name, LLM_TooltipShow.Bind(Payload, 1, true))
Run("show before the first", () => LLM_TooltipShow(["a", "b"], 0), , , Drawn), Run("show while paused", () => (Suspend(1), LLM_TooltipShow("a"))), Run("show beside a barrier", () => LLM_TooltipShow("a", 1, true), Map("barrier1", 1)), Run("show, a barrier at the end", () => LLM_TooltipShow("a", 1, true), Map("barrier2", 1), , Drawn)
Bar(Info, Rest*) => (LLM_TooltipSetDisplayOpts(Map("show_info_bar", 1, "info_model", Info, "slot_count", 3, "nav_modifiers", "ctrl", "pred_indent", 2, "val_modifiers", "shift+alt")), LLM_TooltipShow(["aa", "b", Corrected], 2, true, Rest*))
Run("show with the bar", () => Bar("m")), Run("show with a long bar", () => Bar("a model whose name is longer than its predictions"))
Timed() {
	LLM_TooltipSetChainStart()
	Kept := Bar("m"), LLM_TooltipMarkChainTimingOnly(A_TickCount)
	global _LLM_Tooltip_Chain
	return Kept . " " . (_LLM_Tooltip_Chain.FirstShowTick > 0) . (_LLM_Tooltip_Chain.LastUpdateTick > 0)
}
Run("show timed", Timed, , , "budget"), Run("show timed, no budget", Timed, Map("budget1", Error("none")), , "budget")
Long(Count) {
	Text := ""
	loop Count
		Text .= "a"
	return Text
}
Run("show too long", () => LLM_TooltipShow([Long(50), "b"], 2, true)), Run("show too long, chosen", () => LLM_TooltipShow([{Text: "whole", Chunks: [{type: "equal", text: Long(30)}, {type: "insert", text: Long(20)}, {type: "equal", text: "z"}]}, "b"], 1, true))
Run("show an offer", () => LLM_TooltipShow("a", 1, true, Meta()), , , Drawn), Run("show an offer for ever", () => LLM_TooltipShow("a", 1, true, Meta("timeout_ms", 0)), , , Drawn), Run("show an offer of an odd time", () => LLM_TooltipShow("a", 1, true, Meta("timeout_ms", "x")), , , Drawn), Run("show an offer too late", () => LLM_TooltipShow("a", 1, true, Meta()), Map("remaining1", 0), , Drawn), Run("show an offer of a delay", () => LLM_TooltipShow("a", 1, true), Map("resolve1", {HasOverride: true, Delay: 0.4}), , Drawn)
for Name, Guard in Map("yes", () => 1, "no", () => 0, "a text", () => "1", "2", () => 2, "a raise", () => [][1], "none", 5)
	Run("show guarded by " . Name, LLM_TooltipShow.Bind("a", 1, true, Map("render_guard", Guard)), , , Drawn), Run("loading guarded by " . Name, LLM_TooltipShowLoading.Bind(Map("render_guard", Guard)))
Twice(Second, FirstMeta := Meta(), SecondMeta := Meta()) => (LLM_TooltipShow(["a", "b"], 1, Second, FirstMeta), LLM_TooltipShow(["a", "b", "c"], 2, true, SecondMeta))
Last := "present\(here,\d+x\d+,0,0,12"
Run("same offer again", () => Twice(false), , , Last), Run("same offer again, final before", () => Twice(true), , , Last), Run("another offer", () => Twice(true, , Meta("offer_id", 8)), , , Last), Run("an offer without a number", () => Twice(true, Meta("offer_id", 0), Meta("offer_id", 0)), , , Last)
; The record already on the screen, in a state it should not have.
Marked(Change) {
	LLM_TooltipShow(["a", "b"], 1, true, Meta()), Record := _LLM_TooltipGetCurrentRecord()
	(Change = "ended") ? Record.Lifecycle.Outcome := "accepted" : (Change = "dismissed") ? Record.Lifecycle.Outcome := "dismissed" : (Change = "withdrawn") ? (Record.Lifecycle.Outcome := "dismissed", Record.WithdrawalPending := true) : (Change = "without a life") ? Record.DeleteProp("Lifecycle") : (Change = "without an outcome") ? Record.Lifecycle.DeleteProp("Outcome") : 0
	return LLM_TooltipShow("c", 1, true, Meta("offer_id", 9))
}
for Change in ["ended", "dismissed", "withdrawn"]
	Run("after one " . Change, Marked.Bind(Change), , , Last)
Broken(Change) => (Fresh(), Answer := Marked(Change), Answer)
for Change in ["without a life", "without an outcome"]
	Story.One("after one " . Change, Broken.Bind(Change), , Last)
Newer() {
	global _TooltipGeneration += 1
	return "here"
}
Run("a newer one while placed", () => LLM_TooltipShow("a", 1, true, Meta()), Map("place1", Newer), , Drawn), Run("a newer one while made", () => LLM_TooltipShow("a", 1, true, Meta()), Map("prepare1", Newer), , "slow\(Tooltip\.LlmBuild"), Run("a newer one while presented", () => LLM_TooltipShow("a", 1, true, Meta()), Map("attach1", Newer), , Drawn)
Run("a picture that breaks", () => LLM_TooltipShow("a", 1, true, Meta()), Map("text2", Error("no room")), , "slow\(Tooltip.LlmBuild|dispose|surface")

; The strings that replace a text, above the predictions.
Shared(Rows*) {
	global ShowBoth := true, _TooltipActiveSurface := {Generation: 1, DecisionItems: Rows}
	return LLM_TooltipShow("a", 1, true, Meta())
}
Row(Text, Rest*) => (Item := {Text: Text, Label: "lab", Glyph: "", FireDecision: 1}, Rest.Length ? (Item.ExpireOriginTick := Rest[1], Item.ExpireDurationMs := Rest[2]) : 0, Item)
Run("shared header", () => Shared(Row("one", 100, 50), Row("a longer one", 10, 60), 5, {Text: "no"})), Run("shared header without an end", () => Shared(Row("one")), , , Drawn), Run("shared header ended", () => Shared(Row("one", 0, 0)), , , Drawn), Run("shared header not current", () => Shared(Row("one")), Map("still1", 0), , Drawn), Run("shared header that raises", () => Shared(Row("one")), Map("still1", Error("no")), , Drawn), Run("shared header all gone", () => Shared(Row("one")), Map("unexpired1", []), , Drawn), Run("shared header during a live text", () => Shared(Row("one")), Map("live1", 1), , Drawn), Run("shared header of nothing", () => Shared(), , , Drawn)
Loading() {
	global ShowBoth := true, _TooltipActiveSurface := {Generation: 1, DecisionItems: [Row("one")]}
	return LLM_TooltipShowLoading()
}
Run("loading under a header", Loading), Run("loading", LLM_TooltipShowLoading, , true), Run("loading an offer", () => (Kept := LLM_TooltipShowLoading(Meta()), Kept . LLM_TooltipIsLoading() . LLM_TooltipIsVisible() . LLM_TooltipOwnsSurface())), Run("loading while paused", () => (Suspend(1), LLM_TooltipShowLoading())), Run("loading over predictions", () => (LLM_TooltipShow("a", 1, true, Meta()), LLM_TooltipShowLoading()), , , "drain|timer\(Tool.*x"), Run("loading beside a barrier", LLM_TooltipShowLoading, Map("barrier1", 1)), Run("loading, a barrier at the end", LLM_TooltipShowLoading, Map("barrier2", 1))
