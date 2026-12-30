; tests/fixtures/core/stand_ins/bubble_doors.ahk

; ==============================================================================
; MODULE: The Prediction Bubble And Its Stand-Ins
; DESCRIPTION:
; The real bubble of the predictions over stand-ins of the windows, of the
; measures, of the shared bubble and of the navigation keys, with what tells what
; is on the screen. Included by the bodies that play it.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include stories.ahk

class TooltipLlmStaleRenderError extends Error {
}
class TooltipLlmTerminalOutcomeError extends Error {
}
class TooltipNavOwnerRetryError extends Error {
}
LoggerDebug(Owner, Text, Values*) => Story.Say("D<" . Format(Text, Values*) . ">")
class Window {
	__New(Options) => Story.Say("window(" . Options . ")")
	BackColor {
		set => Story.Say("back(" . Value . ")")
	}
	SetFont(Style, Name) => Story.Say("font(" . Style . "," . Name . ")")
	Add(Kind, Options, Text) => Story.Ask("text", 1, Kind . "|" . Options . "|" . Text)
}
Gui.DefineProp("Call", {call: (Self, Options := "") => Window(Options)})
SetTimer(Fn, Period := "") => Story.Say("timer(" . (Fn is BoundFunc ? "bound" : Fn is Func ? Fn.Name : Fn) . "," . Period . ")")
_TooltipMeasureText(Text, Bold := false) => Story.Ask("measure", {W: StrLen(Text) * (Bold ? 12 : 10), H: 20}, Text . (Bold ? ",bold" : ""))
_TooltipMeasureTextSize(Text, Size, Rest*) => (Bold := Rest.Has(3) && Rest[3], {W: StrLen(Text) * (Size + (Bold ? 2 : 0)), H: Size * 2})
_TooltipResolveAccent(Name) => "accent of " . Name
_TooltipMixTintHex(Color) => "tint of " . Color
_TooltipRowContentH(Height, Glyph, Badge) => Max(Height, Glyph == "" ? 0 : 30) + Badge.H
_TooltipItemLabel(Item) => Item.Label
_TooltipItemGlyph(Item) => Item.Glyph
_TooltipMeasureGlyphBadge(Items) => {W: 8, H: 2, Zone: 12}
_TooltipDrawSharedHotstringRows(G, Items, Header, Width) => Story.Say("header(" . Items.Length . "," . Told(Header) . "," . Width . ")")
_TooltipPrepareContent(Row) => Story.Ask("prepare", 1, Row.W . "x" . Row.H . "," . Row.IsSep)
_TooltipCreateDetachedSurface(Row, Generation) => Story.Ask("surface", {Row: Row, Generation: Generation}, Row.W . "x" . Row.H . "," . Generation)
_TooltipQueueSurfaceDisposal(Surface) => Story.Ask("dispose", 1, IsObject(Surface) ? Surface.Row.W : Surface)
_TooltipResolvePosition() => Story.Ask("place", "here")
_TooltipFilterUnexpiredDeadlineItems(Rows) => Story.Ask("unexpired", Rows, Rows.Length)
_TooltipDecisionItemsStillCurrent(Rows) => Story.Ask("still", 1, Rows.Length)
_TooltipItemHasAbsoluteDeadline(Item) => Item.HasOwnProp("ExpireOriginTick")
TickRemaining64(Origin, Duration, NowTick) => Max(0, Origin + Duration)
TickRemaining(Origin, Duration) => Story.Ask("remaining", Duration, Origin == 0 ? "never" : "since")
HotPath_Now() => 3
HotPath_LogIfSlow(Name, Started, Detail) => Story.Say("slow(" . Name . "," . Started . "," . Detail . ")")
HotPath_BreakdownDetail(Parts) => "parts " . Parts
HotstringsResolve(Category, Section) => Story.Ask("resolve", {HasOverride: false, Delay: 9}, Category . "," . Section)
TimingsGet(Section, Key) => 900
PerfBudget_Report(Owner, Name, Ms, Budget) => Story.Ask("budget", 1, Owner . "," . Name . "," . (Ms is Integer) . "," . Budget)
KeyNameLabel(Name) => "[" . Name . "]"
KeyNameComboLabel(Name) => "<" . Name . ">"
KeyNameFill(Key, Name) => Key . "(" . Name . ")"
KL_LogLlmSuggested(App, Count) => Story.Ask("suggested", 1, App . "," . Count)
KL_LogLlmDismissed(App, Slots) => Story.Ask("dismissed", 1, App . "," . Slots.Length)
LLM_NavEventOwner_LifecycleBarrierActive() => Story.Ask("barrier", 0)
LLM_NavEventOwner_AttachRecord(Record, Surface) => Story.Ask("attach", 1, Record.ActiveIdx)
LLM_NavEventOwner_ScheduleDrain() => Story.Say("drain")
LLM_NavEventOwner_BeginSurfaceSwap(Surface, Next) => Story.Ask("swap", Map("retry", false), Next)
LLM_NavEventOwner_CommitSurfaceSwap(Swap, Done) => Story.Ask("swapped", 1, Done)
LLM_NavEventOwner_SyncRecord(Record) => Story.Ask("sync", 1, Record.Kind)
LLM_NavEventOwner_RoutesRecord(Record) => Story.Ask("routes", 1)
LLM_NavEventOwner_ClaimAcceptance(Record, Surface, Index) => Story.Ask("claim", 1, Index)
global ShowBoth := false, LLM_HOTSTRING_TOOLTIP_SHOW_BOTH := "both"
LLM_Engine_WhileHotstringTooltip() => ShowBoth ? "both" : "one"
LLM_Engine_LiveIsActive() => Story.Ask("live", 0)
; The shared bubble: what presents a stack commits the state it was handed.
_TooltipPresentStack(Pos, Row, Reuse, Header, Generation, Flag, Serial, Zero, CommitFn, &Parts) {
	Story.Say("present(" . Pos . "," . Row.W . "x" . Row.H . "," . Reuse . "," . Header.Length . "," . Generation . "," . Flag . "," . Serial . "," . Zero . ")"), Parts := "none"
	if !Story.Ask("presented", 1)
		return 0
	return Publish({Generation: Generation}, CommitFn)
}
TooltipShow(Items, Priority, Flag, CommitFn) {
	Item := Items[1], Story.Say("show(" . Item.Text . "," . Item.ColorHex . "," . Item.IsDimmed . "," . Item.DurationSec . "," . Item.TextColorHex . "," . Priority . "," . Flag . ")")
	return Story.Ask("shown", 1) ? Publish({Generation: _TooltipGeneration}, CommitFn) : 0
}
Publish(Surface, CommitFn) {
	global _TooltipActiveSurface
	CommitFn(Surface, _TooltipActiveSurface), _LLM_TooltipRetireSurfaceRecord(_TooltipActiveSurface, Surface.LlmPresented.Lifecycle), _TooltipActiveSurface := Surface, _LLM_TooltipMarkSurfaceSuggested(Surface)
	return 1
}
TooltipHide(Why, Now, Generation := "any", Surface := "any", Serial := "any") {
	global _TooltipActiveSurface
	if !Story.Ask("hide", 1, Why . "," . Now . "," . Generation . "," . (IsObject(Surface) ? "surface" : Surface) . "," . Serial)
		return 0
	_LLM_TooltipRetireSurfaceRecord(_TooltipActiveSurface), _TooltipActiveSurface := 0
	return 1
}
#Include ..\..\..\..\core\ui\ui\tooltip\llm.ahk

global _TOOLTIP_FONT_NAME := "Font", _TOOLTIP_FONT_SIZE := 10, _TOOLTIP_LABEL_FONT_SIZE := 8, _TOOLTIP_INFO_FONT_SIZE := 7, _TOOLTIP_PADDING_X := 6, _TOOLTIP_PADDING_Y := 4, _TOOLTIP_LINE_SPACING := 3, _TOOLTIP_HINT_SPACING := 2, _TOOLTIP_LABEL_GAP := 5, _TOOLTIP_OWNER_RETRY_MS := 15
global _TOOLTIP_DEFAULT_BG_HEX := "BG", _TOOLTIP_LOADING_TEXT_HEX := "LT", _TOOLTIP_SEP_COLOR_HEX := "SEP", _TOOLTIP_HINT_COLOR_HEX := "HINT", _TOOLTIP_INFO_COLOR_HEX := "INFO", LLM_TOOLTIP_PLACEHOLDER := "…wait", LLM_TOOLTIP_TAB_SUFFIX := " TAB"
global UI_LLM_SLOT_PLACEHOLDER := "", UI_LLM_CORR_SEL_HEX := "CORR", UI_LLM_NW_SEL_HEX := "NEXT", UI_LLM_UNSEL_GRAY_HEX := "GRAY", UI_LLM_LOADING_HEX := "LOAD", UI_LLM_CURSOR_HEX := "CUR", UI_LLM_CMD_DIM_HEX := "CMD", UI_LLM_MAX_CONTENT_WIDTH := 400, UI_LLM_ACTIVE_PREFIX := "> ", UI_LLM_INACTIVE_ALIGN_CHAR := "~"
global UI_LLM_TIMEOUT_SEC := 12, UI_TIMEOUT_DECREMENT_SEC := 0.5, UI_TIMEOUT_FLOOR_SEC := 1, UI_LLM_SHORTCUT_ORDER := "ctrl,alt,shift", UI_LLM_SHORTCUT_JOINER := "+", UI_LLM_FOOTER_SPACE_DIV := " ", UI_LLM_FOOTER_COMBINED_SEP := "|", UI_LLM_HINT_ACCEPT_KEY := "tab", UI_LLM_HINT_NAV_LEFT_KEYS := "shift+tab", UI_LLM_HINT_NAV_RIGHT_KEYS := "ctrl+tab", UI_LLM_HINT_ARROW_LEFT := "L", UI_LLM_HINT_ARROW_RIGHT := "R", UI_LLM_HINT_ARROW_SEP_LEFT := "((", UI_LLM_HINT_ARROW_SEP_RIGHT := "))"
Told(Value) {
	if !IsObject(Value)
		return String(Value)
	Text := ""
	if Value is Array {
		for Item in Value
			Text .= (A_Index > 1 ? "," : "") . Told(Item)
		return "[" . Text . "]"
	}
	for Name, Item in (Value is Map ? Value : Value.OwnProps())
		Text .= (A_Index > 1 ? "," : "") . Name . "=" . Told(Item)
	return "{" . Text . "}"
}
Fresh() {
	global _TooltipActiveSurface := 0, _TooltipGeneration := 10, _TooltipTimerGeneration := 0, _TooltipTimerFn := TooltipTimer, _TooltipDequeueItems := [1], _TooltipDequeueActive := true, _TooltipDequeueDeadlineTimer := TooltipTimer, _TooltipPendingRequest := {TimerFn: TooltipTimer}, _TooltipRequestSerial := 20, _LLM_TooltipMetricQueue := [], ShowBoth := false
	Suspend(0), Critical("Off"), _LLM_TooltipResetChain(), LLM_TooltipSetDisplayOpts(Map("val_modifiers", "alt", "pred_indent", 0))
}
TooltipTimer() => 0
; What is on the screen, and what the counters of the predictions were told.
Seen() {
	Drained := _LLM_TooltipMetricQueue.Length, _LLM_TooltipDrainMetricQueue(), Record := _LLM_TooltipGetCurrentRecord()
	if IsObject(Record) && !((Record.Slots is Array) && IsObject(Record.Lifecycle))
		return " gen " . _TooltipGeneration . " a broken record"
	return " gen " . _TooltipGeneration . " queue " . Drained . (IsObject(Record) ? " " . Record.Kind . " " . Record.ActiveIdx . "/" . Record.Slots.Length . " final " . Record.IsFinal . " exact " . (Record.HasOwnProp("NavOwnerRequireExactIndex") ? Record.NavOwnerRequireExactIndex : "") . " left " . Record.TimeoutRemainingMs . " owner{" . Record.Lifecycle.OfferId . "," . Told(Record.Lifecycle.AcceptSource) . "," . Record.Lifecycle.AppName . "," . Record.Lifecycle.Suggested . "," . Record.Lifecycle.Outcome . "," . Record.Lifecycle.TimeoutDurationMs . "}" : " nothing")
}
Run(Label, Work, Said := 0, Every := false, From := "") {
	Before() => (Fresh(), Told(Work()) . Seen())
	Every ? Story.Each(Label, Before, Said, "^(measure|text)") : Story.One(Label, Before, Said, From)
}
; An offer of the prediction engine, as it describes it.
Meta(Rest*) => Map("offer_id", 7, "accept_source", Map("hwnd", 1, "control", 2, "request_id", 3, "x", 4), "app_name", "App", "timeout_ms", 500, Rest*)
; The file and the line of an error change with its source.
Story.Tidy := (Text) => RegExReplace(Text, "file=[^>]*? line=\d+", "file=F line=L")
