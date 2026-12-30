; tests/fixtures/core/ui/tooltip_position_body.ahk

; ==============================================================================
; MODULE: Place Of The Bubble
; DESCRIPTION:
; Asks where the bubble goes, by the caret, the place remembered, the window or
; the mouse, then has the place found later move it, over stand-ins of the
; screens, of the windows, of the reader of carets and of the clock of the keys.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\references.ahk
#Include ..\stand_ins\stories.ahk
#Include ..\stand_ins\tooltip_style.ahk
global UIASW_START_DEADLINE_MS := 5000, Timers := [], Physical := false, Screens := [], TopWindow := "win", Control := "edit", Epoch := 7, Typed := 3
#Include ..\..\..\..\core\logger\engine\tick_count.ahk
#Include ..\..\..\..\core\ui\engine\caret_geometry.ahk
#Include ..\..\..\..\core\ui\adapters\tooltip_renderer.ahk
#Include ..\..\..\..\core\ui\ui\tooltip\core.ahk
#Include ..\..\..\..\core\ui\ui\tooltip\helpers.ahk
#Include ..\..\..\..\core\ui\ui\tooltip\position_receipt.ahk
#Include ..\..\..\..\core\ui\ui\tooltip\position_refinement.ahk
#Include ..\..\..\..\core\ui\ui\tooltip\caret_follow.ahk

; The stand-ins.
CaretGetPos(&X, &Y) {
	Found := Story.Ask("caret", 0, A_CoordModeCaret)
	if IsObject(Found)
		X := Found.X, Y := Found.Y
	return IsObject(Found)
}
MouseGetPos(&X, &Y) {
	Found := Story.Ask("mouse", {X: 11, Y: 12}, A_CoordModeMouse)
	if IsObject(Found)
		X := Found.X, Y := Found.Y
}
WinExist(Title) => Story.Ask("front", TopWindow, Title)
WinGetProcessName(Title) => Story.Ask("program", "app.exe", Title)
WinGetPos(&X, &Y, &W, &H, Title) {
	Found := Story.Ask("window", {X: 100, Y: 50, W: 401, H: 300}, Title)
	if IsObject(Found)
		X := Found.X, Y := Found.Y, W := Found.W, H := Found.H
}
WIGetForegroundHwnd() => Story.Ask("top", TopWindow)
WIGetFocusedControlToken() => Story.Ask("control", Control)
KS_GetPhysicalInputEpoch() => Epoch
KS_GetPhysicalInputGeneration() => Typed
RegistryEarlyGet(Section, Key) => (Story.Say("setting(" . Section . "." . Key . ")"), 60000)
HotstringsResolve(Section, Key) => Story.Ask("color", {Color: "#123456"}, Section . "," . Key)
HotstringPrefixWatcherDecisionItemsStillCurrent(Items) => Story.Ask("current", 1, Items.Length)
UIASW_RequestBounds(Context, Done) => (Request.Context := Context, Request.Done := Done, Story.Ask("request", 1, Context["Hwnd"] . "," . Context["ProcName"] . "," . Context["CaretHint"]))
UIASW_Start() => Story.Ask("start", 1)
UIASW_FollowCaret(Fn, Interval) => Story.Say("follow(" . Fn.Name . "," . Interval . ")")
UIASW_UnfollowCaret() => Story.Say("unfollow")
UIASW_CaretFeed() => Story.Ask("feed", "f1")
UIASW_ContextMatches(Expected, Observed, Live) => Story.Ask("same", 1, (Observed is Map) . "," . (Live is Map))
HotPath_Now() => 0
HotPath_LogIfSlow(Name, Start, Text) => Story.Say("slow<" . Name . "," . Text . ">")
HotPath_RecordLatency(Name, Elapsed, Slow) => Story.Say("late<" . Name . "," . (Elapsed is Integer) . "," . Slow . ">")
SetTimer(Fn, Period := "", Priority := "") => (Timers.Push(Fn), Story.Say("timer(" . (Fn is BoundFunc ? "bound" : Fn is String ? Fn : Fn.Name) . "," . Period . (Priority == "" ? "" : "," . Priority) . ")"))
MonitorGetCount() => Screens.Length
MonitorGetPrimary() => 1
MonitorGet(Index, &L, &T, &R, &B) {
	S := Screens[Index], By := Physical ? S.Scale : 1
	L := S.L * By, T := S.T * By, R := S.R * By, B := S.B * By
}
MonitorGetWorkArea(Index, &L, &T, &R, &B) {
	S := Screens[Index], L := S.L + 1, T := S.T + 2, R := S.R - 3, B := S.B - 40
}
DllCall(Name, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	global Physical
	switch Name := RegExReplace(Name, ".*\\") {
		case "SetThreadDpiAwarenessContext":
			Before := Story.Ask("scale of " . (Parts[2] == -3 ? "the screens" : "before"), "ctx", Parts[1] . "," . Parts[3])
			if Before
				Physical := Parts[2] == -3
			return Before
		case "MonitorFromWindow":
			return Story.Ask("screen", "m1", Joined(Parts))
		case "GetMonitorInfoW":
			if !Story.Ask("area", 1, Parts[2] . "," . NumGet(Parts[4], 0, "UInt") . "," . Parts[1] . Parts[3] . Parts[5])
				return 0
			for Side in [1, 2, 797, 560]
				NumPut("Int", Side, Parts[4], 16 + 4 * A_Index)
			return 1
		case "GetDpiForWindow":
			return Story.Ask("dpi", 96, Joined(Parts))
		case "GetGUIThreadInfo":
			Found := Story.Ask("drawn caret", 0, Parts[2] . "," . (Parts[4] is Buffer) . "," . NumGet(Parts[4], 0, "UInt") . "," . Parts[1] . Parts[3] . Parts[5])
			if !IsObject(Found)
				return Found
			NumPut("Ptr", Found.Owner, Parts[4], 48), NumPut("Int", Found.Top, Parts[4], 60), NumPut("Int", Found.Bottom, Parts[4], 68)
			return 1
	}
	return Story.Ask(Name, 1, Joined(Parts))
}
class Request {
	static Context := 0, Done := 0
}
Joined(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index > 1 ? "," : "") . Item
	return Text
}
Replace(Function, By) => Function.DefineProp("Call", {call: (Self, Values*) => By(Values*)})
; The screens are stand-ins, so is their scale: the pixels told are the same on a PC at 125 %.
Replace(_TooltipDpiScale, (*) => 1)
Replace(_TooltipMeasureText, (Text, *) => {H: StrLen(Text) * 9}), Replace(TooltipHide, (Values*) => Story.Say("hide(" . Values[1] . "," . Values[2] . "," . Values[3] . "," . IsObject(Values[4]) . (Values.Has(5) ? "," . Values[5] : "") . ")"))

; What is remembered.
Shown(Value) => Value is String && Value == "" ? "-" : Value is Float ? Round(Value, 2) : IsObject(Value) ? Type(Value) : Value
Place(At) => IsObject(At) ? At.Type . " " . Shown(At.X) . "," . Shown(At.Y) . " h" . Shown(At.H) . (At.HasOwnProp("Source") ? " by " . At.Source : "") . (At.HasOwnProp("NativeCaret") ? " drawn " . At.NativeCaret : "") : Shown(At)
Seen() {
	Kept := _TooltipPositionCache, Text := " kept "
	Text .= !IsObject(Kept) ? Shown(Kept) : Shown(Kept.Get("hwnd", "?")) . "/" . Shown(Kept.Get("control", "?")) . " " . Kept["type"] . " " . Shown(Kept["x"]) . "," . Shown(Kept["y"]) . " h" . Shown(Kept["h"]) . " feed " . Shown(Kept.Get("feed", "?")) . " origin " . Shown(Kept["origin"]) . (IsObject(Kept.Get("environment", 0)) ? " dpi " . Kept["environment"].Get("dpi", "?") : " nowhere") . (A_TickCount - Kept.Get("tick", 0) < 3000 ? "" : " old")
	for Stage, Count in _TooltipResolveExits
		Text .= " " . Stage . "=" . Count
	for Name, Entry in _TooltipUiaHostileCache
		Text .= " hostile " . Name . " " . Entry.DurationMs . (A_TickCount - Entry.Tick < 3000 ? "" : " old")
	Surface := _TooltipActiveSurface
	return Text . (IsObject(_TooltipUiaProbePending) ? " asked" : "") . (IsObject(_TooltipPendingRequest) ? " waiting" : "") . (IsObject(_TooltipPositionRefinement) ? _TooltipPositionRefinement.Stopped ? " refined" : " refining" : "") . (_TooltipPositionWarmStarted ? " warm" : "")
		. (IsObject(Surface) ? " bubble at " . Place(Surface.Anchor) . " " . (IsObject(Surface.Pos) ? Surface.Pos.X . "," . Surface.Pos.Y : "nowhere") : "")
}
Fresh() {
	global _TooltipActiveSurface := 0, _TooltipGeneration := 40, _TooltipRequestSerial := 30, _TooltipPendingRequest := 0, _TooltipPositionCache := false, _TooltipUiaProbePending := false, _TooltipUiaHostileCache := Map(), _TooltipResolveExits := Map(), _TooltipRenderCount := 0, _TooltipPositionRefinement := 0, _TooltipPositionWarmStarted := false, Timers := [], Physical := false, TOOLTIP_UIA_IDLE_REQUIRED_MS := 0, UI_HIGH_CONTRAST := false, Epoch := 7, Typed := 3
	global Screens := [{L: 0, T: 0, R: 800, B: 600, Scale: 1}, {L: 800, T: 0, R: 1600, B: 600, Scale: 1.5}]
	_TooltipCaretSourceMemory().Forget("app.exe"), _TooltipCaretSourceMemory().Forget(0), Request.Context := 0, Request.Done := 0, Suspend(0), Critical("Off")
}
Run(Label, Work, Said := 0, Every := false, From := "", Except := "^$", Kinds := [0, "raise"]) {
	Before() => (Fresh(), Work() . Seen())
	Every ? Story.Each(Label, Before, Said, Except, Kinds) : Story.One(Label, Before, Said, From)
}
; A setting of the bubble, given for this run alone.
Set(Name, Value) {
	global
	%Name% := Value
}
Remember(Changes*) {
	global _TooltipPositionCache := Map("hwnd", "win", "control", "edit", "type", "caret", "x", 5, "y", 6, "h", 7, "tick", A_TickCount, "environment", _TooltipReadPositionReceipt("win"), "feed", "", "origin", "")
	for Name, Value in Map(Changes*)
		Value == "none" ? _TooltipPositionCache.Delete(Name) : _TooltipPositionCache[Name] := Value
	Story.Reset(Story.Said, Story.Fault, Story.Kind)
}
Origin := "100,50,401,300"
; How long the keys have been still is the machine's, so a wait of ages is told as such.
Story.Tidy := (Text) => RegExReplace(Text, "-\d{15,}", "-ages")

; Colors.
for Color in ["#FF0000", "00FF00", "0000FF", "#ff8000", "80FF00", "00FF80", "0080FF", "8000FF", "FF0080", "FFFF00", "00FFFF", "FF00FF", "#F00", "0F08", "11223344", "CC4444", " #4477CC ", "808080", "808C80", "808D80", "", "#", "12", "12345", "1234567", "GG0000", "##FF0000", "FF0000`n", "102030", "FFFFFE", "000001", "00000D"]
	Run("tint of '" . StrReplace(Color, "`n", "\n") . "'", ((Hex) => Shown(_TooltipMixTintHex(Hex))).Bind(Color), , , " ")
for Light, Full in Map(0.5, 1, 0.9, 0.7, 1.4, 1, -0.3, 1)
	Run("tint at " . Light, ((L, S) => (Set("_TOOLTIP_LIGHTNESS", L), Set("_TOOLTIP_SATURATION", S), _TooltipMixTintHex("FF8000") . " " . _TooltipMixTintHex("00FF80") . " " . _TooltipMixTintHex("8000FF"))).Bind(Light, Full))
Set("_TOOLTIP_LIGHTNESS", UI_TINT_LIGHTNESS), Set("_TOOLTIP_SATURATION", UI_TINT_SATURATION)
Run("tint in high contrast", () => (Set("UI_HIGH_CONTRAST", true), _TooltipMixTintHex("FF0000")))
Run("accent of a loading", () => Shown(_TooltipResolveAccent("ai_loading"))), Run("accent of nothing", () => Shown(_TooltipResolveAccent("")))
for Name, Answer in Map("a loading without color", {Color: ""}, "a loading whose color fails", Error("no color"))
	Run("accent of " . Name, () => Shown(_TooltipResolveAccent("ai_loading")), Map("color1", Answer))
Set("UI_AI_LOADING_HEX", "ABCDEF")
Run("accent of a loading by the style", () => _TooltipResolveAccent("ai_loading"), Map("color1", {Color: ""}))

; Programs that do not answer, and accounts.
Hostile(Name, Age) => (Set("_TooltipUiaHostileCache", Map("app.exe", {Tick: A_TickCount - Age, DurationMs: 30000})), _TooltipUiaProcessIsHostile(Name))
Run("a program that failed", () => Hostile("app.exe", 0)), Run("a program that failed long ago", () => Hostile("app.exe", 30001)), Run("another program", () => Hostile("other.exe", 0)), Run("a program without name", () => Hostile("", 0)), Run("a failure", () => _TooltipMarkUiaHostile("bad.exe")), Run("a failure without name", () => _TooltipMarkUiaHostile(""))
Presented(Times) {
	Loop Times
		_TooltipNoteRenderPresented()
	return _TooltipRenderCount
}
Run("bubbles before the account", () => Presented(_TOOLTIP_STATS_LOG_EVERY - 1)), Run("bubbles at the account", () => Presented(_TOOLTIP_STATS_LOG_EVERY)), Run("bubbles after the account", () => (_TooltipCountResolveExit("a"), _TooltipCountResolveExit("b"), _TooltipCountResolveExit("a"), Presented(_TOOLTIP_STATS_LOG_EVERY + 1)))

; What the reader of carets answers.
Box := "10`n20`n12`n35"
Texts := Map("a box", Box, "a box on CR LF", StrReplace(Box, "`n", "`r`n"), "decimals", "1.5`n.5`n2.`n3.25", "negative", "-10`n-20`n-5`n-1", "nothing", "", "three numbers", "1`n2`n3", "six lines", Box . "`nelement`nx", "words", "a`n2`n3`n4", "a hole", "`n2`n3`n4", "a plus", "+1`n2`n3`n4", "an exponent", "1e2`n2`n300`n4", "no width", "10`n20`n10`n35", "no height", "10`n20`n12`n20", "a width upside down", "10`n20`n9`n35", "a height upside down", "10`n20`n12`n19", "the farthest", "-10000000`n0`n10000000`n1", "too far", "0`n0`n10000001`n1", "too far left", "-10000001`n0`n1`n1", "a point alone", ".`n2`n3`n4")
for Source in ["element", "msaa_caret", "uia_caret", "uia_selection", "gui_caret", "someone", "", "Element"]
	Texts["a box by '" . Source . "'"] := Box . "`n" . Source
Bounds(Rect) => IsObject(Rect) ? Rect.l . "," . Rect.t . "," . Rect.r . "," . Rect.b . " by " . Rect.Source : Shown(Rect)
for Name, Text in Texts
	Run("read " . Name, ((Read) => Bounds(_TooltipParseUiaBounds("ok", Map("Text", Read)))).Bind(Text), , , " ")
Run("read a failure", () => Bounds(_TooltipParseUiaBounds("failed", Map("Text", Box)))), Run("read no answer", () => Bounds(_TooltipParseUiaBounds("ok", 0))), Run("read an answer without text", () => Bounds(_TooltipParseUiaBounds("ok", Map())))
Rect(L, T, R, B, Source := "uia_caret") => {l: L, t: T, r: R, b: B, Source: Source}
for Name, Where in Map("a caret", Rect(10, 20, 12, 35), "a caret as tall as allowed", Rect(10, 20, 12, 59.5), "a caret too tall", Rect(10, 20, 13, 60), "a caret on the scaled screen", Rect(1500, 300, 1503, 330), "a tall caret on the scaled screen", Rect(1500, 300, 1503, 359), "a box between the screens", Rect(1100, 890, 1130, 950), "a caret out of the screens", Rect(-50, -10, -48, 5))
	Run("anchor of " . Name, ((Box) => Place(_TooltipPositionFromUiaBounds(Box))).Bind(Where), , , " ")
for Source in ["msaa_caret", "uia_caret", "uia_selection", "gui_caret", "element"]
	Run("anchor by " . Source, ((By) => Place(_TooltipPositionFromUiaBounds(Rect(10, 20, 12, 35, By)))).Bind(Source), , , " ")
Run("anchor without source", () => Place(_TooltipAnchorFromUiaBounds({l: 10, t: 20, r: 12, b: 35}))), Run("anchor, screens", () => Place(_TooltipAnchorFromUiaBounds(Rect(1500, 300, 1503, 330))), , true)
Run("anchor, a screen lost meanwhile", () => Place(_TooltipAnchorFromUiaBounds(Rect(1500, 300, 1503, 330))), Map("scale of the screens1", () => (Screens.Pop(), "ctx")))
Known() => " then hint " . Shown(_TooltipCurrentUiaContext()["CaretHint"])
Note(Rects*) {
	for Where in Rects
		_TooltipNoteCaretSource(Map("ProcName", "app.exe"), Where)
	return Known()
}
Run("sources, a caret", () => Note(Rect(1, 2, 3, 4))), Run("sources, a caret then the element", () => Note(Rect(1, 2, 3, 4), Rect(1, 2, 3, 4, "element"))), Run("sources, the element again", () => Note(Rect(1, 2, 3, 4, "element"))), Run("sources, a caret after it", () => Note(Rect(1, 2, 3, 4, "element"), Rect(1, 2, 3, 4, "msaa_caret")))
Run("sources, no program", () => (_TooltipNoteCaretSource(Map(), Rect(1, 2, 3, 4, "element")), "")), Run("sources, the element of another program", () => (_TooltipNoteCaretSource(Map("ProcName", "b.exe"), Rect(1, 2, 3, 4, "element")), ""))
Listed(Context) => Context is Map ? Context["Hwnd"] . " " . Context["Control"] . " " . Context["InputEpoch"] . " " . Shown(Context["ProcName"]) . " " . Shown(Context["CaretHint"]) . " " . IsObject(Context["Environment"]) : Shown(Context)
Run("context", () => Listed(_TooltipCurrentUiaContext()), , true)

; Where the bubble goes.
Asked(Later*) => Place(_TooltipResolvePosition(Later*))
Run("resolve", Asked, , true), Run("resolve later", () => Asked(true)), Run("resolve while typing", () => (Set("TOOLTIP_UIA_IDLE_REQUIRED_MS", 1 << 60), Asked())), Run("resolve in a program that failed", () => (_TooltipMarkUiaHostile("app.exe"), Asked())), Run("resolve, asked already", () => (Set("_TooltipUiaProbePending", Map()), Asked()))
Run("resolve, another window in front", Asked, Map("top1", "other")), Run("resolve, the reader starts", Asked, Map("request1", 0)), Run("resolve, no reader", Asked, Map("request1", 0, "start1", 0))
for Name, Found in Map("a caret", {X: 30, Y: 40}, "a caret at the left", {X: 0, Y: 40}, "a caret at the top", {X: 30, Y: 0}, "a caret in the corner", {X: 0, Y: 0})
	Run("resolve, " . Name, Asked, Map("caret1", Found))
for Name, Found in Map("drawn", {Owner: 9, Top: 4, Bottom: 21}, "drawn flat", {Owner: 9, Top: 4, Bottom: 4}, "drawn one high", {Owner: 9, Top: 4, Bottom: 5}, "drawn by nobody", {Owner: 0, Top: 4, Bottom: 21})
	Run("resolve, a caret " . Name, Asked, Map("caret1", {X: 30, Y: 40}, "drawn caret1", Found))
for Name, Found in Map("no width", {X: 1, Y: 2, W: 0, H: 9}, "no height", {X: 1, Y: 2, W: 9, H: 0}, "one point", {X: 1, Y: 2, W: 1, H: 1}, "nothing", 0)
	Run("resolve, a window of " . Name, Asked, Map("window1", Found, "request1", 0, "start1", 0))
Run("resolve, no window nor mouse", Asked, Map("window1", 0, "mouse1", 0))
Kept(Changes*) => (Remember(Changes*), Asked(true))
Run("resolve, kept", () => Kept(), , true)
Aged(Ms) => ["tick", A_TickCount - Ms]
Run("resolve, kept too long", () => Kept(Aged(601)*)), Run("resolve, kept for long", () => Kept(Aged(300)*)), Run("resolve, kept from a feed", () => Kept("feed", "f1", "origin", Origin, Aged(90000)*)), Run("resolve, kept from another feed", () => Kept("feed", "f0", "origin", Origin, Aged(90000)*)), Run("resolve, kept from a feed, the window moved", () => Kept("feed", "f1", "origin", "1,1,1,1", Aged(90000)*)), Run("resolve, kept from a feed nowhere", () => Kept("feed", "f1", "origin", "", Aged(90000)*), Map("window1", Error("gone"))), Run("resolve, kept from no feed", () => Kept("feed", "", "origin", Origin, Aged(90000)*), Map("feed1", ""))
for Name, Change in Map("another window's", ["hwnd", "other"], "another control's", ["control", "other"], "no control's", ["control", 0], "without control", ["control", "none"], "without window", ["hwnd", "none"], "without time", ["tick", "none"], "without screen", ["environment", "none"], "of no screen", ["environment", 0])
	Run("resolve, kept " . Name, Kept.Bind(Change*), , , "caret")
Run("resolve, kept without control now", () => Kept("control", 0), Map("control1", 0))
Elsewhere(Name, Value) {
	Remember(), Value == "none" ? _TooltipPositionCache["environment"].Delete(Name) : _TooltipPositionCache["environment"][Name] := Value
	return Asked(true)
}
for Name in ["monitor", "work_left", "work_top", "work_right", "work_bottom", "dpi"]
	Run("resolve, kept with another " . Name, Elsewhere.Bind(Name, -1), , , "caret"), Run("resolve, kept without " . Name, Elsewhere.Bind(Name, "none"), , , "caret")
Read(Answer) => IsObject(Answer) ? Answer["monitor"] . " " . Answer["work_left"] . "," . Answer["work_top"] . "," . Answer["work_right"] . "," . Answer["work_bottom"] . " " . Answer["dpi"] : Shown(Answer)
Run("screen of a window", () => Read(_TooltipReadPositionReceipt("win")), , true), Run("screen of no window", () => Read(_TooltipReadPositionReceipt(0))), Run("screen without dpi", () => Read(_TooltipReadPositionReceipt("win")), Map("dpi1", -1)), Run("screen of 1 dpi", () => Read(_TooltipReadPositionReceipt("win")), Map("dpi1", 1)), Run("screen of a broken dpi", () => Read(_TooltipReadPositionReceipt("win")), Map("dpi1", 96.5))
Lacks(Side) {
	Area := Map("left", 1, "top", 2, "right", 3, "bottom", 4), Area.Delete(Side)
	return Read(_TooltipReadPositionReceipt("win", , (*) => Area))
}
for Side in ["left", "top", "right", "bottom"]
	Run("screen without " . Side, Lacks.Bind(Side))
Run("screen of no area", () => Read(_TooltipReadPositionReceipt("win", , (*) => 0)))

; Its place, read meanwhile.
; Work whose calls are neither told nor refused.
Quietly(Work) {
	Fault := Story.Fault, Kind := Story.Kind, Said := Story.Said, Story.Fault := "", Story.Said := Map(), Answer := Work(), Story.Reset(Said, Fault, Kind)
	return Answer
}
Answered(Status := "ok", Text := Box, Before := () => 0) {
	Scheduled := Quietly(() => _TooltipScheduleUiaBounds(_TooltipCurrentUiaContext()))
	Before()
	return Scheduled . " " . Request.Done.Call(Status, Request.Context, Map("Text", Text))
}
Run("schedule", () => _TooltipScheduleUiaBounds(Map("Hwnd", "win", "ProcName", "p", "CaretHint", "")), , true), Run("schedule nothing", () => _TooltipScheduleUiaBounds(0)), Run("schedule twice", () => (Answered(), Set("_TooltipUiaProbePending", Map()), _TooltipScheduleUiaBounds(Map())))
Again() {
	Asking := Map("Hwnd", "win", "ProcName", "p", "CaretHint", "")
	return _TooltipScheduleUiaBounds(Asking, (*) => (Set("_TooltipUiaProbePending", Map()), 0), () => 0)
}
Run("schedule, another one asked meanwhile", Again)
Run("answer", Answered, , true), Run("answer from the element", () => Answered(, Box . "`nelement"))
for Status in ["timeout", "failed", "ok", "stale"]
	Run("answer " . Status . " without a place", Answered.Bind(Status, ""))
Run("answer while paused", () => Answered(, , () => Suspend(1))), Run("answer to nobody", () => Answered(, , () => Set("_TooltipUiaProbePending", false))), Run("answer to another", () => Answered(, , () => Set("_TooltipUiaProbePending", Map())))
Run("answer, the screen changed", Answered, Map("dpi1", 144))
Run("answer without the screen asked", () => Answered(, , () => Request.Context.Delete("Environment")))
Lacking() {
	Asking := _TooltipCurrentUiaContext(), Now := Asking.Clone(), Now.Delete("Environment"), Set("_TooltipUiaProbePending", Asking)
	return _TooltipOnUiaBoundsTerminal("ok", Asking, Map("Text", Box), () => Now)
}
Run("answer without the screen of now", Lacking)

; A bubble shown moves.
Bubble() {
	global _TooltipActiveSurface := {Generation: 40, LlmPresented: 0, Rows: [{W: 60, H: 20, Gui: {Hwnd: "g"}}], Border: {Hwnd: "b"}, Anchor: 0, Pos: {X: 0, Y: 0}}
	return _TooltipActiveSurface
}
Pushed(Text := Box . "`nuia_caret", Before := () => 0, Changes*) {
	Push := Map("Hwnd", "win", "Control", "edit", "Text", Text)
	for Name, Value in Map(Changes*)
		Push[Name] := Value
	Before()
	return Shown(_TooltipOnCaretPush(Push))
}
Moved(Rest*) => (Bubble(), Pushed(Rest*))
Run("push", Moved, , true), Run("push without bubble", Pushed), Run("push of another window", () => Moved(, , "Hwnd", "other")), Run("push of another control", () => Moved(, , "Control", "other"))
Run("push of no caret", () => Moved("", Remember)), Run("push of no caret, one fed", () => Moved("", () => Remember("feed", "f1"))), Run("push of no caret, one kept without feed", () => Moved("", () => Remember("feed", "none"))), Run("push of a box", () => Moved("10`n20`n400`n300", () => Remember("feed", "f1"))), Run("push of a broken box", () => Moved("x", () => Remember("feed", "f1")))
Run("push of the same place", () => (Bubble().Pos := {X: 12, Y: 38}, Pushed())), Run("push of the same column", () => (Bubble().Pos := {X: 12, Y: 1}, Pushed())), Run("push of the same line", () => (Bubble().Pos := {X: 1, Y: 38}, Pushed())), Run("push, no place yet", () => (Bubble().Pos := 0, Pushed())), Run("push, no border", () => (Bubble().Border := 0, Pushed())), Run("push, no rows", () => (Bubble().Rows := [], Pushed())), Run("push, rows unknown", () => (Bubble().Rows := 0, Pushed()))
Run("push on the scaled screen", () => Moved("1500`n300`n1503`n330`nuia_caret")), Run("push at the bottom", () => Moved("10`n560`n12`n575`nuia_caret"))
Run("push, another bubble meanwhile", () => (Old := Bubble(), Screens[1].DefineProp("L", {get: (*) => (Bubble().Pos := 0, 0)}), Pushed()))

; The place of a preview, waited for.
Wanted(Done := false, Items := [{PreviewStartedWallMs: 1}]) {
	global _TooltipPendingRequest := {Items: Items, Serial: 30, TimerFn: Drawn, Position: {Done: Done, Anchor: 0, Context: 0}}
	return _TooltipPendingRequest
}
Drawn() => "drawn"
After(Wait) => " done " . Wait.Position.Done . " " . Place(Wait.Position.Anchor) . " " . IsObject(Wait.Position.Context)
Prepared(Rest*) => (Wait := Wanted(Rest*), _TooltipPreparePreviewPosition(Wait) . After(Wait))
Run("prepare", Prepared, , true), Run("prepare, done", () => Prepared(true)), Run("prepare nothing", () => Prepared(, [])), Run("prepare a text", () => Prepared(, "x")), Run("prepare another bubble", () => Prepared(, [{Text: "a"}])), Run("prepare beside a caret", Prepared, Map("caret1", {X: 1, Y: 1})), Run("prepare beside a caret at the left", Prepared, Map("caret1", {X: 0, Y: 1})), Run("prepare beside a caret at the top", Prepared, Map("caret1", {X: 1, Y: 0})), Run("prepare beside a caret in the corner", Prepared, Map("caret1", {X: 0, Y: 0})), Run("prepare in a program that failed", () => (_TooltipMarkUiaHostile("app.exe"), Prepared())), Run("prepare, kept", () => (Remember(), Prepared())), Run("prepare, kept too long", () => (Remember(Aged(601)*), Prepared())), Run("prepare, another request", () => (Wait := Wanted(), Set("_TooltipPendingRequest", {}), _TooltipPreparePreviewPosition(Wait))), Run("prepare again", () => (Prepared(), Prepared())), Run("prepare while paused", () => (Suspend(1), Prepared()))
; The timer of the wait, then the answer.
Waited(Before := () => 0, Status := "ok", Text := Box . "`nuia_caret", Later := () => 0) {
	Wait := Wanted(), Quietly(() => _TooltipPreparePreviewPosition(Wait))
	Before(), Tick := Timers[1].Call()
	if !IsObject(Request.Done)
		return "tick " . Tick . After(Wait)
	Later()
	return "tick " . Tick . " answer " . Shown(Request.Done.Call(Status, Request.Context, Map("Text", Text))) . After(Wait)
}
Run("wait", Waited, , true)
NewKey() => Set("Typed", 4)
Newer() => Set("_TooltipGeneration", 41)
Another() => Set("_TooltipRequestSerial", 31)
Forgotten() => Set("_TooltipPendingRequest", 0)
Tall() => Set("Epoch", 8)
Changed(Rest*) => (Answer := Waited(Rest*), Set("Control", "edit"), Set("TopWindow", "win"), Answer)
for Name, Change in Map("a key typed", NewKey, "a newer bubble", Newer, "another request", Another, "the request dropped", Forgotten, "a pause", () => Suspend(1), "a key released", Tall, "another control", () => Set("Control", "other"), "another window", () => Set("TopWindow", "other"))
	Run("wait, " . Name . " before", Changed.Bind(Change)), Run("wait, " . Name . " after", Changed.Bind(, , , Change))
for Status in ["timeout", "failed", "ok", "stale"]
	Run("wait answered " . Status . " without a place", Waited.Bind(, Status, ""))
Run("wait answered by a box", () => Waited(, , "10`n20`n400`n300")), Run("wait, a caret pushed", () => Waited(, , , Pushed)), Run("wait, cancelled", () => Waited(, , , _TooltipCancelPositionRefinement)), Run("wait, cancelled twice", () => (_TooltipCancelPositionRefinement(), Waited(, , , () => (_TooltipPositionRefinement.Cancel(), _TooltipPositionRefinement.Cancel()))))
Run("wait, typed meanwhile", () => Waited(() => Set("TOOLTIP_UIA_IDLE_REQUIRED_MS", 1 << 60)), , , , "^$"), Run("wait, no reader at first", Waited, Map("request1", 0)), Run("wait, no reader", Waited, Map("request1", 0, "start1", 0)), Run("wait, a key while asked", Waited, Map("request1", () => (NewKey(), 0)))
Run("retire", () => _TooltipRetirePendingPositionRequest(Wanted())), Run("retire nothing", () => _TooltipRetirePendingPositionRequest(0)), Run("retire another", () => (Wait := Wanted(), Wanted(), _TooltipRetirePendingPositionRequest(Wait)))
Run("still there without a place", () => _TooltipPreparedPositionStillCurrent(0))
There(Change := (Live) => 0) => (Now := _TooltipCurrentUiaContext(), Live := Now.Clone(), Change(Live), _TooltipPreparedPositionStillCurrent(Now, () => Live))
Run("still there", There), Run("still there, refused", There, Map("same1", 0)), Run("still there, now unknown", () => _TooltipPreparedPositionStillCurrent(Map(), () => 0)), Run("still there, both unknown", () => _TooltipRefinementContextsMatch(0, 0)), Run("still there, bare", () => _TooltipRefinementContextsMatch(Map(), Map()))
for Name in ["Hwnd", "Control", "Environment"]
	Run("still there, another " . Name, There.Bind(((Field, Live) => Live[Field] := 1).Bind(Name))), Run("still there, no " . Name, There.Bind(((Field, Live) => Live.Delete(Field)).Bind(Name)))

; The place of a bubble shown, refined.
class Tale {
	static Clock := 1000, Idle := 200
}
Refiner(Items := []) {
	Surface := Bubble(), Set("TOOLTIP_UIA_IDLE_REQUIRED_MS", 200), Tale.Clock := 1000, Tale.Idle := 200
	return TooltipPositionRefinement(Surface, Items, 30, _TooltipRefinementState, TooltipRScheduleRefinement, UIASW_RequestBounds, UIASW_Start,
		(Bubble, Pos) => Story.Ask("move", 1, Pos.X . "," . Pos.Y), (Hwnd, Anchor) => Story.Ask("keep", 1, Hwnd . "," . Place(Anchor)), () => Tale.Clock, () => Tale.Idle, (Items) => Story.Ask("wanted", 1, Items.Length))
}
Refined(Before := (Owner) => 0, Later := (Owner) => 0, Status := "ok", Text := Box . "`nuia_caret", Rest*) {
	Owner := Refiner(Rest*), Text2 := "begin " . Owner.Begin()
	Before(Owner), Text2 .= " tick " . Owner.Pump()
	if IsObject(Request.Done)
		Later(Owner), Text2 .= " answer " . Shown(Request.Done.Call(Status, Request.Context, Map("Text", Text)))
	return Text2 . (Owner.Stopped ? " stopped" : " going") . (Owner.Started ? " started" : "") . (IsObject(Owner.Pending) ? " pending" : "") . (IsObject(Owner.TimerFn) ? " armed" : "")
}
Run("refine", Refined, , true), Run("refine after a moment", () => Refined((*) => Tale.Clock := 5999)), Run("refine too late", () => Refined((*) => Tale.Clock := 6000)), Run("refine too early", () => Refined((*) => Tale.Idle := 199)), Run("refine far too early", () => Refined((*) => Tale.Idle := 50)), Run("refine twice", () => Refined((Owner) => Owner.Pump())), Run("refine for a prediction", () => Refined((Owner) => Owner.Surface.LlmPresented := {})), Run("refine another bubble", () => Refined((*) => Bubble())), Run("refine no bubble", () => Refined((*) => Set("_TooltipActiveSurface", 0)))
Run("refine a row that ends", () => Refined(, , , , [{ExpireOriginTick: A_TickCount, ExpireDurationMs: 90000}])), Run("refine a row that ended", () => Refined(, , , , [{ExpireOriginTick: A_TickCount - 9, ExpireDurationMs: 5}]))
Changing(Change, Owner) => Change ? Change() : Owner.Cancel()
for Name, Change in Map("a key typed", NewKey, "a newer bubble", Newer, "another request", Another, "a pause", () => Suspend(1), "a cancel", 0)
	Run("refine, " . Name . " before", Refined.Bind(Changing.Bind(Change))), Run("refine, " . Name . " after", Refined.Bind(, Changing.Bind(Change)))
for Status in ["timeout", "failed", "ok", "stale"]
	Run("refine answered " . Status . " without a place", Refined.Bind(, , Status, ""))
Run("refine answered twice", () => (Refined(), Request.Done.Call("ok", Request.Context, Map("Text", Box)))), Run("refine answered for another", () => Refined(, (Owner) => Request.Context := Map())), Run("refine answered by the element", () => Refined(, , , "10`n20`n400`n300")), Run("refine, the reader starts", Refined, Map("request1", 0)), Run("refine, the reader starts once", () => Refined((Owner) => Owner.Pump()), Map("request1", 0, "request2", 0)), Run("refine, a key while asked", Refined, Map("request1", () => (NewKey(), 0))), Run("refine, a key while placed", Refined, Map("same1", () => (NewKey(), 1)))
Frozen() {
	Owner := Refiner(), Kept := Owner.Intent.Context, Live := Owner.StateFn.Call().Context
	return IsObject(Kept["Environment"]) . " " . (Kept == Live) . " " . (Owner.Origin) . " " . Owner.Intent.InputGeneration
}
Run("refine, what is frozen", Frozen), Run("refine without context", () => Refiner().Begin(), Map("top1", 0))

; The place kept warm.
Run("warm", () => TooltipPositionWarmStart()), Run("warm twice", () => (TooltipPositionWarmStart(), TooltipPositionWarmStart())), Run("warm no more", () => (TooltipPositionWarmStart(), Prepared(), Story.Trace := "", TooltipPositionWarmStop(), "")), Run("warm again", () => (TooltipPositionWarmStart(), TooltipPositionWarmStop(), Story.Trace := "", TooltipPositionWarmStart()))
Warmed(Before := () => 0, Rest*) => (Set("_TooltipPositionWarmStarted", true), Before(), Shown(_TooltipPositionWarmPump(Rest*)))
Run("keep warm", Warmed, , true), Run("keep warm, not started", () => Shown(_TooltipPositionWarmPump())), Run("keep warm while paused", () => Warmed(() => Suspend(1))), Run("keep warm while typing", () => Warmed(() => Set("TOOLTIP_UIA_IDLE_REQUIRED_MS", 200), , , , () => 199)), Run("keep warm once idle", () => Warmed(() => Set("TOOLTIP_UIA_IDLE_REQUIRED_MS", 200), , , , () => 200)), Run("keep warm while refining", () => Warmed(() => (Prepared(), Story.Trace := ""))), Run("keep warm once refined", () => Warmed(() => (Prepared(), _TooltipPositionRefinement.Stopped := true, Story.Trace := "")))
Run("keep warm in a program that failed", () => Warmed(() => _TooltipMarkUiaHostile("app.exe"))), Run("keep warm, kept", () => Warmed(Remember)), Run("keep warm, kept half as long", () => Warmed(() => Remember(Aged(301)*))), Run("keep warm, kept from a feed", () => Warmed(() => Remember("feed", "f1", "origin", Origin, Aged(90000)*)))

; The bubble asked by its port.
Ported(Work) => (Set("_TOOLTIP_R_VISIBLE", false), Work(), TooltipRIsVisible())
Replace(TooltipShow, (Items, Time) => Story.Ask("show", 1, (Items is Array ? Items.Length : Items) . "," . Time)), Replace(TooltipHide, () => Story.Ask("hide", 1))
Run("port, show", () => Ported(() => TooltipRShow(Map("items", [1, 2], "duration_sec", 3))), , true), Run("port, show nothing", () => Ported(() => TooltipRShow(Map()))), Run("port, show a text", () => Ported(() => TooltipRShow("x"))), Run("port, hide", () => Ported(() => (TooltipRShow(Map()), TooltipRHide())), , true), Run("port, a row", () => Ported(() => TooltipRUpdateElement(Map()))), Run("port, a row that is a text", () => Ported(() => TooltipRUpdateElement("x")))
for Name, Work in Map("visible", TooltipRWindowIsVisible.Bind("w"), "redraw on", TooltipRWindowSetRedraw.Bind("w", 5), "redraw off", TooltipRWindowSetRedraw.Bind("w", 0), "origin", TooltipRWindowOrigin.Bind("w"), "place", TooltipRWindowPlace.Bind("w", 1, 2, 3, 4, 5), "on top", TooltipRWindowMoveOnTop.Bind("w", 1, 2), "redraw now", TooltipRWindowRedrawNow.Bind("w"), "caret drawn", TooltipRHasNativeCaret, "physical", TooltipRReadPhysical.Bind(() => Physical))
	Run("port, " . Name, ((Call) => Shown(Call())).Bind(Work), , true)
ExitApp(0)
