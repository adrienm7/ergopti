; tests/fixtures/core/stand_ins/shared_bubble_doors.ahk

; ==============================================================================
; MODULE: The Shared Bubble And Its Stand-Ins
; DESCRIPTION:
; The real bubble of the words watched over stand-ins of the windows, of the
; clock, of the words and of the navigation keys, with what tells what is on the
; screen. Included by the bodies that play it.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include stories.ahk

LoggerDebug(Owner, Text, Values*) => Story.Say("D<" . Format(Text, Values*) . ">")
class Control {
	__New(Text) => (this.Shown := Text)
	Text {
		get => this.Shown
		set => (Story.Say("retext(" . Value . ")"), this.Shown := Value)
	}
	Move(X, Y, W, H) => Story.Say("move(" . X . "," . Y . "," . W . "," . H . ")")
}
class Window {
	static Made := 0
	Alive := true
	__New(Options) => (this.Number := ++Window.Made, Story.Ask("window", 1, Options))
	Hwnd {
		get {
			if !this.Alive
				throw Error("The Gui has no window.")
			return "w" . this.Number
		}
	}
	BackColor {
		set => Story.Say("back(" . Value . ")")
	}
	SetFont(Style, Name) => Story.Say("font(" . Style . "," . Name . ")")
	Add(Kind, Options, Text) => (Story.Ask("text", 1, Options . "|" . Text), Control(Text))
	Show(Options) => Story.Ask("show", 1, Options)
	Destroy() => (this.Alive := false, Story.Ask("destroy", 1, "w" . this.Number))
}
Gui.DefineProp("Call", {call: (Self, Options := "") => Window(Options)})
SetTimer(Fn, Period := "", Priority := "") => (Timers.Push({Fn: Fn, Period: Period}), Story.Say("timer(" . (Fn is BoundFunc ? "bound" : Fn is Closure ? "closure" : Fn.Name) . "," . Period . (Priority == "" ? "" : "," . Priority) . ")"))
global Timers := []
DllCall(Name, Parts*) {
	Answer := Story.Ask(RegExReplace(Name, ".*\\"), 1, Parts[2] . (Parts.Has(4) ? "," . Parts[4] : "")), A_LastError := 5
	return Answer
}
HotPath_Now() => 0
HotPath_BreakdownBegin() => []
HotPath_BreakdownMark(Name, Start, Breakdown) => Breakdown.Push(Name)
HotPath_BreakdownDetail(Breakdown) => Joined(Breakdown)
HotPath_LogIfSlow(Name, Start, Text) => Story.Say("slow<" . Name . "," . Text . ">")
HotPath_RecordLatency(Name, Elapsed, Slow) => Story.Say("late<" . Name . "," . (Elapsed is Integer) . "," . Slow . ">")
BootClockWallMs() => 1000
TickExpired64(Origin, Duration, NowTick := 0) => Origin == "over"
TickRemaining64(Origin, Duration, NowTick := 0) => Origin == "over" ? 0 : Duration
TimingsGet(Section, Key) => 70
GR_Hide(Hwnd) => Story.Ask("hide border", 1, Hwnd)
GR_DestroyWindow(Hwnd) => Story.Ask("release", 1, Hwnd)
TooltipRWindowIsVisible(Hwnd) => Story.Ask("visible", 0, Hwnd)
TooltipRWindowSetRedraw(Hwnd, On) => Story.Say("redraw(" . Hwnd . "," . On . ")")
TooltipRWindowPlace(Hwnd, X, Y, W, H, Flags) => Story.Ask("place", 1, Hwnd . "," . X . "," . Y . "," . W . "," . H . "," . Flags)
TooltipRWindowMoveOnTop(Hwnd, X, Y) => Story.Ask("on top", 1, Hwnd . "," . X . "," . Y)
TooltipRWindowRedrawNow(Hwnd) => Story.Say("redraw now " . Hwnd)
_TooltipApplyOwnedRegion(Hwnd, W, H, Diameter) => Story.Ask("region", 1, Hwnd . "," . W . "," . H . "," . Diameter)
_TooltipPreparePreviewPosition(Request) => Story.Ask("position", 0)
_TooltipPreparedPositionStillCurrent(Context) => Story.Ask("still there", 1, Context)
_TooltipCancelPositionRefinement() => Story.Say("refine no more")
HotstringPrefixWatcherDecisionItemsStillCurrent(Items) => Story.Ask("current", 1, Items.Length)
HotstringPrefixWatcherPublishVisibleDecisions(Items) => Story.Ask("publish", 1, Items.Length)
HotstringPrefixWatcherOnSurfacePresented(Items, Surface) => Story.Ask("presented", 1, Items.Length)
HotstringPrefixWatcherClearVisibleDecisions(Now) => Story.Ask("clear", {}, Now)
HotstringPrefixWatcherEmitDismissedRecord(Record) => Story.Ask("dismiss", 1)
HSE_PreviewSwitchCurrent(Key) => Story.Ask("switch", 0, Key)
A11ySystem_ScreenReaderOn() => Story.Ask("reader", 1)
A11ySystem_Announce(Hwnd, Text) => Story.Say("announce(" . Hwnd . "," . Text . ")")
LLM_NavEventOwner_LifecycleBarrierActive() => Story.Ask("barrier", 0)
LLM_NavEventOwner_BeginSurfaceSwap(Old, New) => Story.Ask("swap", Map("retry", false), IsObject(Old) . "," . IsObject(New))
LLM_NavEventOwner_CommitSurfaceSwap(Swap) => Story.Ask("swapped", 1)
LLM_NavEventOwner_AbortSurfaceSwap(Swap) => Story.Ask("abort", 1)
LLM_NavEventOwner_ReleaseSurface(Surface) => Story.Ask("free", 1)
LLM_TooltipOwnsSurface() => Story.Ask("owned", 0)
_LLM_TooltipPresentedFromSurface(Surface) => IsObject(Surface) ? Surface.LlmPresented : 0
_LLM_TooltipRetireSurfaceRecord(Surface, Next := "none") => Story.Say("retire(" . IsObject(Surface) . "," . (IsObject(Next) ? "life" : Next) . ")")
_LLM_TooltipMarkSurfaceSuggested(Surface) => Story.Say("suggested")
_LLM_TooltipScheduleMetricDrain() => Story.Say("drain")
_LLM_SlotIsPlaceholder(Slot) => Slot == ""
_LLM_SlotGetText(Slot) => Slot
class ConfigLeaf {
	static PREVIEW_ANNOUNCEMENTS := "announcements"
}
UI_FONT_NAME := "Font", UI_FONT_SIZE_MAIN := 10, UI_PAD_X := 6, UI_PAD_Y := 4, UI_OFFSET_BELOW := 3, UI_OFFSET_RIGHT := 2, UI_WINDOW_OFFSET_Y := 9, UI_SCREEN_MARGIN := 5, UI_LOADING_TEXT_HEX := "LT", UI_TEXT_HEX := "TEXT", UI_BG_HEX := "BG", UI_SEP_COLOR_HEX := "SEP", UI_DIM_COLOR_HEX := "DIM", UI_BORDER_COLOR_HEX := "EDGE", UI_BORDER_ALPHA := 0.2, UI_BORDER_THICKNESS := 1, UI_CORNER_RADIUS := 6, UI_FONT_SIZE_HINT := 8, UI_LABEL_GAP := 5
UI_LABEL_COLOR_HEX := "LABEL", UI_GLYPH_BADGE_HEX := "CHIP", UI_GLYPH_BADGE_PAD_X := 2, UI_GLYPH_BADGE_PAD_Y := 1, UI_GLYPH_BADGE_GAP := 3, UI_HINT_COLOR_HEX := "HINT", UI_INFO_COLOR_HEX := "INFO", UI_FONT_SIZE_INFO := 7, UI_LINE_SPACING := 11, UI_HINT_SPACING := 12, UI_TINT_LIGHTNESS := 0.1, UI_TINT_SATURATION := 0.3, UI_MAX_CARET_HEIGHT_PX := 40, UI_WINDOW_BOTTOM_INSET_PX := 13, UI_TIMEOUT_DECREMENT_SEC := 0.5, UI_TIMEOUT_FLOOR_SEC := 1, UI_TOOLTIP_SAFETY_SEC := 30, UI_HIGH_CONTRAST := false
#Include ..\..\..\..\core\ui\ui\tooltip\core.ahk
#Include ..\..\..\..\core\ui\ui\tooltip\helpers.ahk
; What the settings give before the style is read a second time.
global LoadedDecrement := _TOOLTIP_TIMEOUT_DECREMENT_SEC
Tooltip_UpdateStyles()

Replace(Function, By) => Function.DefineProp("Call", {call: (Self, Values*) => By(Values*)})
Replace(_TooltipDpiScale, () => 1), Replace(_TooltipMixTintHex, (Color) => "tint" . Color), Replace(_TooltipMeasureTextSize, (Text, Size, *) => {W: StrLen(Text) * Size, H: Size * 2}), Replace(_TooltipDisableDwmRounding, (Hwnd) => 0)
Replace(_TooltipResolvePosition, (Later := false) => Story.Ask("where", {Type: "caret", X: 100, Y: 200, H: 20}, Later)), Replace(_TooltipWorkAreaAt, (X, Y) => {L: 0, T: 0, R: 800, B: 600})
Replace(_TooltipBuildBorder, (X, Y, W, H, Target := 0) => Story.Ask("border", IsObject(Target) ? Target : {Hwnd: "b" . Window.Made, _TooltipPoolKey: _TooltipBorderPoolKey(W, H, 12, 51)}, X . "," . Y . "," . W . "," . H . "," . IsObject(Target)))
Replace(_TooltipRecycleBorder, (Border) => Story.Ask("recycle", 1, Border.Hwnd))

Joined(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index > 1 ? "," : "") . Item
	return Text
}
; What is on the screen, what waits and what the timers hold.
Seen() {
	Surface := _TooltipActiveSurface
	return " gen " . _TooltipGeneration . "/" . _TooltipTimerGeneration . " serial " . _TooltipRequestSerial . (IsObject(_TooltipPendingRequest) ? " waiting" : "") . (IsObject(_TooltipParkedSurface) ? " one parked" : "") . (_TooltipDequeueActive ? " taking down" : "") . (IsObject(_TooltipDequeueItems) ? " " . _TooltipDequeueItems.Length . " rows" : "") . (IsObject(_TooltipDequeueDeadlineTimer) ? " exact" : "")
		. (IsObject(Surface) ? " shown " . Surface.Generation . " at " . Surface.Pos.X . "," . Surface.Pos.Y . " rows " . Surface.Rows.Length . " windows " . Joined(Surface.ContentHwnds) . " " . Joined(Surface.BorderHwnds) . " words " . Surface.DecisionItems.Length : " nothing")
}
Fresh() {
	global _TooltipActiveSurface := 0, _TooltipGeneration := 10, _TooltipTimerGeneration := 0, _TooltipPendingRequest := 0, _TooltipRequestSerial := 20, _TooltipDequeueItems := 0, _TooltipDequeueDeadlineTimer := 0, _TooltipDequeueActive := false, _TooltipParkedSurface := 0, _TooltipLastAnnouncement := "", _TooltipLastAnnouncementTick := 0, _TooltipRenderCount := 0, Timers := [], UI_HIGH_CONTRAST := false
	Window.Made := 0, Suspend(0), Critical("Off")
}
Run(Label, Work, Said := 0, Every := false, From := "", Except := "^(text|window)[2-9]") {
	Before() => (Fresh(), Work() . Seen())
	Every ? Story.Each(Label, Before, Said, Except) : Story.One(Label, Before, Said, From)
}
; The same after a first bubble, which is told no more.
global First := [{Text: "abc", ColorHex: "R", TriggerLabel: "*"}, {Text: "de", ColorHex: "R"}]
After(Label, Work, Said := 0, Every := false, Except := "^(text|window)[2-9]", Items := First, Rest*) {
	Before() {
		Fresh(), Fault := Story.Fault, Kind := Story.Kind, Story.Fault := "", Story.Said := Map(), _TooltipShowNow(Items, Rest*), Story.Reset(Said, Fault, Kind), Timers.Length := 0
		return Work(_TooltipActiveSurface) . Seen()
	}
	Every ? Story.Each(Label, Before, Said, Except) : Story.One(Label, Before, Said)
}
Shown(Answer) => Answer is String && Answer == "" ? "-" : IsObject(Answer) ? Type(Answer) : Answer
; The timer a call armed last, run as it would be.
Fire(Index := 0) => (Row := Timers[Index ? Index : Timers.Length], Shown(Row.Fn.Call()))
; The words Windows gives with an error number depend on its language.
Story.Tidy := (Text) => RegExReplace(Text, "\(5\) [^>|]*", "(5)")
