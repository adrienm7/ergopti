; tests/fixtures/core/ui/shared_bubble_life_body.ahk

; ==============================================================================
; MODULE: Life Of The Shared Bubble
; DESCRIPTION:
; Updates a bubble already on the screen, takes its rows down as their time ends,
; hides it, reads it aloud and gives its windows back, over the stand-ins of
; shared_bubble_doors.ahk. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\shared_bubble_doors.ahk

; An update in place: the same rows, other texts, another size, another color.
Update(Items, *) => Shown(_TooltipShowNow(Items))
Other := [{Text: "xyz", ColorHex: "R", TriggerLabel: "*"}, {Text: "de", ColorHex: "R"}], Wider := [{Text: "a wider one", ColorHex: "R", TriggerLabel: "*"}, {Text: "de", ColorHex: "R"}]
After("update with the same", Update.Bind(First), Map("visible1", 1)), After("update with another text", Update.Bind(Other), Map("visible1", 1), true), After("update with a wider text", Update.Bind(Wider), Map("visible1", 1)), After("update of a hidden one", Update.Bind(Other))
After("update with the same, refused", Update.Bind(First), Map("visible1", 1), true), After("update with another shape", Update.Bind([{Text: "abc"}]), Map("visible1", 1)), After("update with another color", Update.Bind([{Text: "abc", ColorHex: "B", TriggerLabel: "*"}, {Text: "de", ColorHex: "B"}]), Map("visible1", 1))
After("update for an owner", (*) => Shown(_TooltipShowNow(First, 0, true, 5, -1, (*) => 1))), After("update of a prediction", (Surface) => (Surface.LlmPresented := {Kind: "loading"}, Update(First)))
Swapped(Surface) {
	global _TooltipActiveSurface := {Gui: Surface.Gui, Rows: Surface.Rows, Border: Surface.Border, Pos: Surface.Pos, ContentHwnds: Surface.ContentHwnds, BorderHwnds: Surface.BorderHwnds, Generation: 1, LlmPresented: 0, DecisionItems: []}
	return {Type: "caret", X: 1, Y: 1, H: 1}
}
After("update, its bubble replaced meanwhile", Meanwhile, Map("where1", () => Swapped(_TooltipActiveSurface)))
Meanwhile(Surface) => Update(Other)
Controls(Surface) => (Surface.Rows[1].Controls.Pop(), Update(Other))
After("update of other controls", Controls)

; A bubble put away, then taken again.
Put(Items, Surface) => (TooltipHide("x", true), Kept := IsObject(_TooltipParkedSurface), Kept . Update(Items))
After("taken again", Put.Bind(Other), , true), After("taken again otherwise", Put.Bind([{Text: "abc"}])), After("put away while visible", (*) => TooltipHide("x", true), Map("visible1", 1)), After("put away twice", (Surface) => (_TooltipParkSurface(Surface) . _TooltipParkSurface(Surface))), After("put away without a border", (Surface) => (Surface.Border := 0, _TooltipParkSurface(Surface)))
After("taken again for a stale request", (*) => (TooltipHide("x", true), Shown(_TooltipShowNow(Other, 0, true, 5, _TooltipRequestSerial))), Map("where1", () => (Later(), {Type: "caret", X: 1, Y: 1, H: 1})))
Later() {
	global _TooltipRequestSerial += 1
}
Reusable(Change, Surface) {
	Row := Surface.Rows[1]
	switch Change {
		case "two rows": Surface.Rows.Push(Row)
		case "no rows": Surface.Rows := []
		case "no border": Surface.Border := 0
		case "a prediction": Surface.LlmPresented := {}
		case "no controls": Row.DeleteProp("Controls")
		case "no signature": Row.DeleteProp("Signature")
		case "no window": Row.Gui.Alive := false
	}
	return IsObject(_TooltipReusableSurface(Surface))
}
for Change in ["nothing", "two rows", "no rows", "no border", "a prediction", "no controls", "no signature", "no window"]
	After("reusable with " . Change, Reusable.Bind(Change))
Run("reusable, nothing", () => IsObject(_TooltipReusableSurface(0)))

; The rows taken down as their time ends.
Rows := [{Text: "a", ExpireOriginTick: "soon", ExpireDurationMs: 300}, {Text: "b", ExpireOriginTick: "soon", ExpireDurationMs: 100}, {Text: "c"}]
Down(Work, Which, Surface) {
	for Index in Which
		_TooltipDequeueItems[Index].ExpireOriginTick := "over"
	return Shown(Work(Surface))
}
Poll := (*) => _TooltipDequeuePollFn()
Falling(Label, Work, Said := 0, Every := false) => After(Label, Work, Said, Every, , Rows)
Falling("take one down", Down.Bind(Poll, [2]), , true), Falling("take none down", Down.Bind(Poll, [])), Falling("take all down", Down.Bind(Poll, [1, 2])), Falling("take the last down", (Surface) => (_TooltipDequeueItems.Pop(), Down(Poll, [1, 2], Surface)))
Falling("take down while paused", (Surface) => (Suspend(1), Down(Poll, [2], Surface))), Falling("take down while one waits", (Surface) => (TooltipShow("x"), Down(Poll, [2], Surface))), Falling("take down another bubble", (*) => Shown(_TooltipDequeuePollFn(11, {Generation: 11}))), Falling("take down another generation", (Surface) => Shown(_TooltipDequeuePollFn(5, Surface))), Falling("take down of no list", (*) => (Emptied(), Shown(_TooltipDequeuePollFn()))), Falling("take down of another timer", (*) => (Timed(1), Shown(_TooltipDequeuePollFn())))
Emptied() {
	global _TooltipDequeueItems := 0
}
Timed(Value) {
	global _TooltipTimerGeneration := Value
}
Newer(Value) {
	global _TooltipGeneration += 1
	return Value
}
Falling("take down, a newer one made", Down.Bind(Poll, [2]), Map("show1", () => Newer(1))), Falling("take down, a newer one checked", Down.Bind(Poll, [2]), Map("current1", () => Newer(1)))
Falling("take down without its place", (Surface) => (Surface.Anchor := 0, Down(Poll, [2], Surface))), Falling("take down, a newer one placed", (Surface) => (Surface.DeleteProp("Anchor"), Down(Poll, [2], Surface)), Map("where1", () => Newer({Type: "caret", X: 1, Y: 1, H: 1})))
Falling("take down, asked meanwhile", Down.Bind(Poll, [2]), Map("current1", () => (TooltipShow("x"), 1)))
Falling("exact time", (Surface) => (_TooltipDequeueItems[2].ExpireOriginTick := "over", Shown(_TooltipDequeueDeadlineTimer.Call()))), Falling("exact time of another", (*) => Shown(_TooltipDequeueDeadlineFn(11, {Generation: 11}))), Falling("exact time while one waits", (Surface) => (TooltipShow("x"), Shown(_TooltipDequeueDeadlineFn(11, Surface)))), Falling("exact time while paused", (Surface) => (Suspend(1), Shown(_TooltipDequeueDeadlineFn(11, Surface))))
Run("poll armed", TooltipDequeueInit)

; The safety timer, and who may hide.
After("safety", (*) => Shown(_TooltipTimerFn())), After("safety of another", (*) => (Timed(3), Shown(_TooltipTimerFn()))), After("safety while paused", (*) => (Suspend(1), Shown(_TooltipTimerFn()))), After("safety refused", (*) => (Kept := [], Answer := _TooltipTimerHideOrRetry(11, _TooltipActiveSurface, (Fn, Ms) => Kept.Push(Ms)), Answer . Kept.Length . (Kept.Length ? Kept[1] : "")), Map("swap1", 0)), After("safety refused, tried again", (*) => _TooltipTimerHideOrRetry(11, _TooltipActiveSurface), Map("swap1", 0)), After("safety refused for another", (*) => _TooltipTimerHideOrRetry(11, {Generation: 11})), Run("safety of nothing", _TooltipTimerFn)
After("hide", (*) => TooltipHide(), , true), After("hide a prediction", (Surface) => (Surface.LlmPresented := {Kind: "prediction"}, TooltipHide("x", true) . TooltipHide("LLM", true)))
for Tag in ["LLM", "Suspend", "TimerFn", "Other"]
	After("hide a loading by " . Tag, Hidden.Bind(Tag, "loading")), After("hide a prediction by " . Tag, Hidden.Bind(Tag, "prediction"))
Hidden(Tag, Kind, Surface) => (Surface.LlmPresented := {Kind: Kind}, TooltipHide(Tag))
Falling("hide rows", (*) => TooltipHide("x")), Falling("hide rows by force", (*) => TooltipHide("x", true))
Asked := (Surface, Rest*) => TooltipHide("x", true, Rest*)
After("hide this generation", (*) => TooltipHide("x", true, 11)), After("hide another generation", (*) => TooltipHide("x", true, 10)), After("hide this bubble", (Surface) => TooltipHide("x", true, , Surface)), After("hide this bubble of a generation", (Surface) => TooltipHide("x", true, 11, Surface)), After("hide this bubble of another generation", (Surface) => TooltipHide("x", true, 10, Surface)), After("hide another bubble", (*) => TooltipHide("x", true, , {})), After("hide no bubble", (*) => TooltipHide("x", true, , 0)), After("hide a bubble without a generation", (Surface) => (Surface.DeleteProp("Generation"), Kept := TooltipHide("x", true, 11, Surface), Surface.Generation := 11, Kept)), After("hide this bubble while one waits", (Surface) => (TooltipShow("x"), TooltipHide("x", true, , Surface)))
After("hide this request", (*) => TooltipHide("x", true, , , 20)), After("hide another request", (*) => TooltipHide("x", true, , , 19)), After("hide any request", (*) => TooltipHide("x", true, , , -1)), Run("hide this bubble from no screen", () => TooltipHide("x", true, , {})), Run("hide nothing", TooltipHide)
After("seen", (Surface) => TooltipIsVisible() . TooltipSurfaceTokenIsCurrent(Surface) . TooltipSurfaceTokenIsCurrent({Generation: 11}) . TooltipSurfaceTokenIsCurrent(0) . (Surface.LlmPresented := {}, TooltipIsVisible()) . (Newer(1), TooltipSurfaceTokenIsCurrent(Surface))), Run("seen nothing", () => TooltipIsVisible() . TooltipSurfaceTokenIsCurrent({Generation: 10}))
Run("said in a hurry", () => (Critical("On"), _TooltipReportDebug("a"), _UiOracleReportError("b"), _TooltipNotifySurfacePresented([1], 0), Critical("Off"), Fire(1) . Fire(2) . Fire(3)))

; What is read aloud.
Aloud(Items, Surface := 0, Rest*) => (Said := _TooltipAnnouncePresented(Items, Surface, Rest*), StrReplace(Said, "`n", "/") . (Timers.Length ? (Fire(), ", told") : ""))
Reading := Map("switch1", 1, "switch2", 1)
Run("aloud", () => Aloud([{Text: "a"}, {Text: ""}, 5, {}, {Text: "b", IsDimmed: 1}, {Text: "c", IsDimmed: 0, Glyph: "G", GlyphNameKey: "key"}, {Text: "d", Glyph: "", GlyphNameKey: "key"}, {Text: "e", Glyph: "G"}, {Text: "f", Glyph: "G", GlyphNameKey: ""}]), Reading), Run("aloud, off", () => Aloud([{Text: "a"}])), Run("aloud, nobody reads", () => Aloud([{Text: "a"}]), Map("switch1", 1, "reader1", 0)), Run("aloud of nothing", () => Aloud([]) . Aloud(0), Reading), Run("aloud twice", () => Aloud([{Text: "a"}]) . "|" . Aloud([{Text: "a"}]) . "|" . Aloud([{Text: "b"}]), Map("switch1", 1, "switch2", 1, "switch3", 1)), Run("aloud twice, turned off between", () => Aloud([{Text: "a"}]) . "|" . Aloud([{Text: "a"}]) . "|" . Aloud([{Text: "a"}]), Map("switch1", 1, "switch3", 1)), Run("aloud again later", () => (Aloud([{Text: "a"}]), Older(), Aloud([{Text: "a"}])), Reading)
Older() {
	global _TooltipLastAnnouncementTick -= 71
}
for Name, Record in Map("a final one", {IsFinal: true, Slots: ["one", "two"], ActiveIdx: 2}, "one to come", {IsFinal: false, Slots: ["one"], ActiveIdx: 1}, "one awaited", {IsFinal: true, Slots: [""], ActiveIdx: 1}, "one out of reach", {IsFinal: true, Slots: ["one"], ActiveIdx: 2}, "no slots", {IsFinal: true}, "slots that are none", {IsFinal: true, Slots: 5}, "no end", {Slots: ["one"]})
	Run("aloud with " . Name, Aloud.Bind([{Text: "a"}], {LlmPresented: Record, Gui: 0}), Reading)
After("aloud on the screen", (Surface) => Aloud([{Text: "a"}], Surface), Reading), After("aloud on a closed window", (Surface) => (Surface.Gui.Alive := false, Aloud([{Text: "a"}], Surface)), Reading), Run("aloud by its own ways", () => Aloud([{Text: "a"}], 0, () => 1, (Hwnd, Text) => Story.Say("mine " . Text), () => 1)), Run("aloud by its own ways, off", () => Aloud([{Text: "a"}], 0, () => 1, 0, () => 0))

; The windows given back.
After("given back", (Surface) => Shown(_TooltipDisposeRetired(Surface)), , true), After("given back without a border", (Surface) => (Surface.Border := 0, Surface.Rows := [], Surface.ContentHwnds := [], Shown(_TooltipDisposeRetired(Surface)))), Run("given back nothing", () => Shown(_TooltipDisposeRetired(0)) . Shown(_TooltipQueueSurfaceDisposal(0)) . Shown(_TooltipHideSurfaceObjects(0))), Run("given back, a broken one", () => Shown(_TooltipDisposeRetired({})))
After("hidden", (Surface) => Shown(_TooltipHideSurfaceObjects(Surface)), , true), After("candidate given back", (Surface) => Shown(_TooltipReleaseCandidateRow(Surface.Rows[1], 5)))
Counted(Count) {
	global _TOOLTIP_STATS_LOG_EVERY := 2, _TooltipResolveExits := Map()
	_TooltipCountResolveExit("caret"), _TooltipCountResolveExit("caret"), _TooltipCountResolveExit("cache")
	loop Count
		_TooltipNoteRenderPresented()
	return _TooltipRenderCount
}
Run("drawn once", () => Counted(1)), Run("drawn twice", () => Counted(2)), Run("drawn none", () => (Forgotten(), Shown(_TooltipLogRenderAccounting("end"))))
Forgotten() {
	global _TooltipResolveExits := Map()
}

; Places, times and small sizes.
Place(Anchor, W, H) => (Spot := _TooltipPlaceOnScreen(Anchor, W, H), Spot.X . "," . Spot.Y)
Run("places", () => Place({Type: "caret", X: 100, Y: 100, H: 20}, 50, 30) . " " . Place({Type: "caret", X: 100, Y: 545, H: 20}, 50, 30) . " " . Place({Type: "caret", X: 100, Y: 542, H: 20}, 50, 30) . " " . Place({Type: "caret", X: 790, Y: 100, H: 20}, 50, 30) . " " . Place({Type: "window", X: 400, Y: 100}, 51, 30) . " " . Place({Type: "window", X: 400, Y: 570}, 50, 30) . " " . Place({Type: "window", X: 400, Y: 561}, 50, 30) . " " . Place({Type: "window", X: 1, Y: 1}, 900, 700))
Spots := (Anchor) => (Spot := _TooltipPlaceAnchor(Anchor, 100, 50, 0, 0, 800, 600, {CaretOffsetX: 1, CaretOffsetY: 2, WindowOffsetY: 3, Margin: 4}), Spot.X . "," . Spot.Y), Run("place of no anchor", () => Spots(0)), Run("place clamped", () => (Spot := _TooltipClampToScreen(790, -5, 50, 30), Spot.X . "," . Spot.Y))
Planned(Items, Duration := 0) {
	Plan := _TooltipCreateLifecyclePlan(Items, Duration, 7), Text := Plan.DequeueActive . Plan.ArmExactDeadline . (IsObject(Plan.DequeueItems) ? Plan.DequeueItems.Length : "none") . ":"
	for Item in Plan.DeadlineItems
		Text .= " " . Item.ExpireOriginTick . "+" . Item.ExpireDurationMs
	return Text
}
Run("plans", () => Planned([{Text: "a"}]) . "; " . Planned([{Text: "a"}], 3) . "; " . Planned([{Text: "a"}], 0.1) . "; " . Planned([{DurationSec: 2}, {DurationSec: 2}, {}], 5) . "; " . Planned([{DurationSec: 9}], 5) . "; " . Planned([{DurationSec: 2}, {DurationSec: 4}, {}]) . "; " . Planned([{ExpireDurationMs: 5}, {DurationSec: 4}]) . "; " . Planned([{ExpireDurationMs: 0, ExpireOriginTick: 3}]) . "; " . Planned([{ExpireOriginTick: 3}, {DurationSec: 2}, {DurationSec: 3}]))
Bounds(Items*) => (Found := _TooltipLifecycleDeadlineBounds({DeadlineItems: Items}), Found.Expired . "," . Found.EarliestMs . "," . Found.LatestMs)
End(Duration, Origin := 1) => {ExpireOriginTick: Origin, ExpireDurationMs: Duration}
Run("bounds", () => Bounds() . " " . Bounds(End(5)) . " " . Bounds(End(5), End(3), End(9), End(4)) . " " . Bounds(End(5, "over"), End(4)) . " " . _TooltipLifecycleDeadlineBounds(0).LatestMs . _TooltipLifecycleDeadlineBounds({}).Expired), Run("ends", () => _TooltipItemHasAbsoluteDeadline(End(5)) . _TooltipItemHasAbsoluteDeadline(End(0)) . _TooltipItemHasAbsoluteDeadline({ExpireDurationMs: 4}) . _TooltipItemHasAbsoluteDeadline({ExpireOriginTick: 4}) . _TooltipItemHasAbsoluteDeadline(5) . _TooltipAbsoluteDeadlinesStillLive([End(5), {}]) . _TooltipAbsoluteDeadlinesStillLive([End(5), End(5, "over")]) . _TooltipFilterUnexpiredDeadlineItems([End(5), End(5, "over"), {}, End(0, "over")], 3).Length)
Badge(Rest*) => (Made := TooltipGlyphBadge(Rest*), Made.W . "," . Made.H . "," . Made.Zone)
Run("badges", () => Badge(10, 8, 2, 1, 3) . " " . Badge(0, 8, 2, 1, 3) . " " . _TooltipRowContentH(10, "", {H: 20}) . _TooltipRowContentH(10, "G", {H: 20}) . _TooltipRowContentH(30, "G", {H: 20}) . " " . _TooltipAnnotationColorHex("B", false) . _TooltipAnnotationColorHex("B", true))
Header := {RowY: [0, 40], RowH: [38, 30], Sizes: [{H: 20}, {H: 20}], ContentH: [30, 22], Badge: {W: 9, H: 12}, TextX: 25, TextW: 60, LabelW: 16, LabelSizes: [{H: 16}, {H: 24}]}
Headed(Labels) => (Kept := Header.LabelW, Header.LabelW := Labels, _TooltipDrawSharedHotstringRows(Window(""), [{Text: "a", ColorHex: "R", Glyph: "G", TriggerLabel: "x"}, {Text: "b", IsDimmed: true, Glyph: "H", TriggerLabel: "y"}], Header, 200), Header.LabelW := Kept, "drawn")
Run("header rows", () => Headed(16)), Run("header rows without labels", () => Headed(0))
