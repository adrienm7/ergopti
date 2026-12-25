; tests/fixtures/core/ui/shared_bubble_body.ahk

; ==============================================================================
; MODULE: Shared Bubble
; DESCRIPTION:
; Asks for a bubble, draws it, updates it in place, takes its rows down and hides
; it over stand-ins of the windows, of the clock, of the words watched and of the
; navigation keys. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\shared_bubble_doors.ahk

Styled := ""
for Name in ["FONT_NAME", "FONT_SIZE", "PADDING_X", "PADDING_Y", "OFFSET_BELOW", "OFFSET_RIGHT", "WINDOW_OFFSET_Y", "SCREEN_MARGIN", "LOADING_TEXT_HEX", "TEXT_HEX", "DEFAULT_BG_HEX", "SEP_COLOR_HEX", "DIM_COLOR_HEX", "BORDER_COLOR_HEX", "BORDER_ALPHA", "BORDER_THICKNESS", "CORNER_RADIUS", "LABEL_FONT_SIZE", "LABEL_GAP", "LABEL_COLOR_HEX", "GLYPH_BADGE_HEX", "GLYPH_BADGE_PAD_X", "GLYPH_BADGE_PAD_Y", "GLYPH_BADGE_GAP", "HINT_COLOR_HEX", "INFO_COLOR_HEX", "INFO_FONT_SIZE", "LINE_SPACING", "HINT_SPACING", "LIGHTNESS", "SATURATION", "MAX_CARET_HEIGHT_PX", "WINDOW_BOTTOM_INSET_PX", "TIMEOUT_DECREMENT_SEC", "TIMEOUT_FLOOR_SEC", "SAFETY_SEC"]
	Styled .= " " . Name . "=" . _TOOLTIP_%Name%
Story.One("styles", () => Styled . " then " . LoadedDecrement)

; A demand, then its picture.
Run("ask", () => TooltipShow(First)), Run("ask while paused", () => (Suspend(1), TooltipShow(First))), Run("ask under a prediction", () => TooltipShow(First), Map("owned1", 1)), Run("ask again", () => (TooltipShow(First), TooltipShow("x", 2, false, 0, 5))), Run("ask for an owner", () => TooltipShow(First, 0, false, (*) => 1)), Run("ask for an owner while paused", () => (Suspend(1), TooltipShow(First, 0, false, (*) => 1))), Run("ask for an owner beside a barrier", () => TooltipShow(First, 0, false, (*) => 1), Map("barrier1", 1))
Run("cancel", () => (TooltipShow(First), TooltipCancelPendingRequest())), Run("cancel nothing", TooltipCancelPendingRequest), Run("cancel an owner's", () => (TooltipShow(First, 0, false, (*) => 1), TooltipCancelPendingRequest()))
Run("draw", () => (TooltipShow(First), Fire()), , true)
Deferred(Change) => (TooltipShow(First, 3), Change(), Fire())
Run("draw, asked again", () => (TooltipShow(First), TooltipShow("x"), Fire(1))), Run("draw, cancelled", () => Deferred(TooltipCancelPendingRequest)), Run("draw while paused", () => Deferred(() => Suspend(1))), Run("draw, its place awaited", () => Deferred(() => 0), Map("position1", 1)), Run("draw, its place prepared", () => Deferred(() => (_TooltipPendingRequest.Position := {Done: true, Anchor: {Type: "window", X: 400, Y: 100}, Context: 7}))), Run("draw, its queue unknown", () => Deferred(() => _TooltipPendingRequest.DeleteProp("QueuedWallMs")))

; What the picture is made of.
Pictures := Map("a text", "hello", "one row", {Text: "row"}, "rows", [{Text: "a", ColorHex: "R", Glyph: "G", TriggerLabel: "↵"}, {Text: "long text", ColorHex: "B", IsDimmed: true, Glyph: "HH", TriggerLabel: "*"}, {Text: "c", TextColorHex: "MINE", TriggerLabel: "xyz"}], "a glyph alone", [{Text: "a", Glyph: "G"}, {Text: "b", Glyph: ""}])
for Name, Items in Pictures
	Run("picture of " . Name, Now0.Bind(Items), , , "window")
Now0(Items, Rest*) => Shown(_TooltipShowNow(Items, Rest*))
Contrasted() {
	global UI_HIGH_CONTRAST := true
	return Now0([{Text: "a", IsDimmed: true, Glyph: "G", TriggerLabel: "z"}])
}
Run("picture in high contrast", Contrasted, , , "window"), Run("picture of nothing", () => Now0([])), Run("picture of a preview", () => Now0([{Text: "a", PreviewStartedWallMs: 1}]), , , "where")
Last := "slow<Tooltip.ResolvePos"
for Name, Rest in Map("for 3 seconds", [3], "for a moment", [0.2], "with no safety", [0, false], "for its rows", [0])
	Run("show " . Name, Now0.Bind([{Text: "a", DurationSec: Name == "for its rows" ? 2 : 0}], Rest*), , , Last)
Run("show rows of several times", () => Now0([{Text: "a", DurationSec: 2}, {Text: "b", DurationSec: 4}, {Text: "c"}]), , , Last), Run("show rows of one time", () => Now0([{Text: "a", DurationSec: 2}, {Text: "b", DurationSec: 2}], 5), , , Last), Run("show rows with an end", () => Now0([{Text: "a", ExpireOriginTick: "soon", ExpireDurationMs: 300}, {Text: "b", ExpireOriginTick: "soon", ExpireDurationMs: 100}, {Text: "c", DurationSec: 0.1}, {Text: "d"}]), , , Last)
Run("show a row that ended", () => Now0([{Text: "a", ExpireOriginTick: "over", ExpireDurationMs: 300}, {Text: "b"}]), , , Last), Run("show rows that all ended", () => Now0([{Text: "a", ExpireOriginTick: "over", ExpireDurationMs: 300}]))
Run("show while paused", () => (Suspend(1), Now0(First))), Run("show under a prediction", () => Now0(First), Map("owned1", 1)), Run("show words changed", () => Now0(First), Map("current1", 0)), Run("show words changed at the end", () => Now0(First), Map("current2", 0), , Last), Run("show for another request", () => Now0(First, 0, true, 5, 19)), Run("show for this request", () => Now0(First, 0, true, 5, 20), , , Last)
Newer(Value) {
	global _TooltipGeneration += 1
	return Value
}
Later(Value) {
	global _TooltipRequestSerial += 1
	return Value
}
for Name, Change in Map("bubble", Newer, "request", Later)
	Run("show, a newer " . Name . " while checked", Now0.Bind(First, 0, true, 5, 20), Map("current1", Change.Bind(1))), Run("show, a newer " . Name . " while made", Now0.Bind(First, 0, true, 5, 20), Map("show1", Change.Bind(1)), , "show"), Run("show, a newer " . Name . " while placed", Now0.Bind(First, 0, true, 5, 20), Map("where1", Change.Bind({Type: "caret", X: 1, Y: 1, H: 1})), , "where"), Run("show, a newer " . Name . " while bordered", Now0.Bind(First, 0, true, 5, 20), Map("border1", Change.Bind(0)), , "border")

; For an owner, who writes its own record.
Owner(Rest*) => (Surface, Old) => (Rest.Length ? Surface.LlmPresented := Rest[1] : 0, Story.Ask("commit", 1, IsObject(Old)))
Owned(Rest*) => Now0([{Text: "a"}], 0, true, 5, -1, Owner(Rest*))
Run("own", Owned, , true, , "^(text|window|region|border|show|SetWindowPos|swapped|UpdateWindow)"), Run("own a prediction", () => Owned({Kind: "prediction", TimeoutRemainingMs: 400, Lifecycle: {}}), , , Last), Run("own a loading", () => Owned({Kind: "loading", TimeoutRemainingMs: 400}), , , Last), Run("own a prediction without an end", () => Owned({Kind: "prediction", TimeoutRemainingMs: 0}), , , Last), Run("own while paused", () => (Suspend(1), Owned())), Run("own under a barrier", Owned, Map("barrier1", 1)), Run("own a swap to try again", Owned, Map("swap1", Map("retry", true)), , Last), Run("own, superseded", Owned, Map("commit1", TooltipLlmStaleRenderError("late")), , Last), Run("own, ended", Owned, Map("commit1", TooltipLlmTerminalOutcomeError("ended")), , Last)
