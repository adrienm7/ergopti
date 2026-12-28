; tests/fixtures/core/ui/spotlight_body.ahk

; ==============================================================================
; MODULE: Spotlight Of The Pointer
; DESCRIPTION:
; Lights the pointer on two screens, follows it, then puts the light out, over
; stand-ins of the drawing library, of the windows and of the pointer. Each call
; is refused, raises, pauses the driver or puts the light out meanwhile.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\references.ahk
#Include ..\stand_ins\stories.ahk

global Screens := [[0, 0, 800, 600], [800, 100, 1801, 701]], Timers := [], _GRBitmapCleanupDebt := [], Next := 0
MonitorGetCount() => Screens.Length
MonitorGet(Index, &L, &T, &R, &B) => (L := Screens[Index][1], T := Screens[Index][2], R := Screens[Index][3], B := Screens[Index][4])
TimingsGet(Section, Key) => 33
SetTimer(Fn, Period := "") => (Timers.Push(Fn), Story.Ask("timer", 1, (Fn is Closure ? "closure" : Fn.Name) . "," . Period))
MCGetPosStrict() => Story.Ask("pointer", Map("x", 100, "y", 200))
A11ySystem_ScreenReaderOn() => Story.Ask("reader", 1)
A11ySystem_Announce(Hwnd, Text) => Story.Say("announce(" . Hwnd . "," . Text . ")")
GR_CreateWindow(Opts) {
	Text := ""
	for Name, Value in Opts
		Text .= " " . Name . "=" . Value
	return Story.Ask("window", "w" . ++Handles.Windows, LTrim(Text))
}
GR_DrawBitmap(Hwnd, PaintFn) => (Drawn := Story.Ask("bitmap", 1, Hwnd), Drawn ? PaintFn.Call("dc", 144, 144) : 0, Drawn)
GR_Show(Hwnd) => Story.Ask("show", 1, Hwnd)
GR_DestroyWindow(Hwnd) => Story.Ask("destroy", 1, Hwnd)
class Handles {
	static Windows := 0, Others := 0
}
; A call of Windows: a status, 0 when it went well, or the handle asked for.
DllCall(Name, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	static Usual := Map("LoadLibraryW", "module", "FreeLibrary", 1, "GdipDeleteBrush", 0, "GdipDeletePen", 0)
	Name := RegExReplace(Name, ".*\\"), Given := ""
	for Part in Parts
		Given .= (A_Index > 1 ? "," : "") . (Part is VarRef ? "&" : Part is Buffer ? "<" . Part.Size . " " . NumGet(Part, 0, "UInt") . " " . NumGet(Part, 4, "UInt") . " " . NumGet(Part, 8, "Int64") . ">" : IsNumber(Part) ? Round(Part, 1) : Part)
	Answer := Story.Ask(Name, Usual.Get(Name, 0), Given)
	for Part in Parts
		if Part is VarRef
			%Part% := Answer ~= "^(0|5)$" && Nothing != Name ? "h" . ++Handles.Others : 0
	return Answer
}
global Nothing := ""
#Include ..\..\..\..\core\logger\engine\tick_count.ahk
#Include ..\..\..\..\core\ui\ui\spotlight\init.ahk

Shown(Value) => IsObject(Value) ? Type(Value) : Value == "" ? "-" : Value
Seen() {
	State := _Spotlight_State
	return " " . State["Phase"] . " " . State["Generation"] . (State["Active"] ? " lit" : "") . (IsObject(State["Session"]) ? " holds " . State["Session"]["windows"].Length : "") . " from " . State["StartX"] . "," . State["StartY"] . (State["StartedTick"] ? A_TickCount - State["StartedTick"] < 3000 ? " now" : " then" : "") . " for " . State["DurationMs"] . (_SpotlightSessionCleanupDebt.Length ? " owes " . _SpotlightSessionCleanupDebt.Length : "") . (_SpotlightPaintCleanupDebt.Length ? " owes paint " . _SpotlightPaintCleanupDebt.Length : "")
}
Fresh() {
	global _Spotlight_State := _SpotlightNewState(), _SpotlightSessionCleanupDebt := [], _SpotlightPaintCleanupDebt := [], _GRBitmapCleanupDebt := [], Timers := [], Nothing := ""
	Handles.Windows := 0, Handles.Others := 0, Suspend(0), Critical("Off")
}
Run(Label, Work, Said := 0, Every := false, Except := "^$", Kinds := [0, "raise"]) {
	Before() => (Fresh(), Shown(Work()) . Seen())
	Every ? Story.Each(Label, Before, Said, Except, Kinds) : Story.One(Label, Before, Said)
}
; Work whose calls are neither told nor refused.
Quietly(Work) {
	Fault := Story.Fault, Kind := Story.Kind, Said := Story.Said, Story.Fault := "", Story.Said := Map(), Answer := Work(), Story.Reset(Said, Fault, Kind)
	return Answer
}
Paused(Answer := 0) => (Suspend(1), Answer)
Refused(Name, Value) {
	global Nothing := Name
	return Value()
}

; The light put on.
Light(X := 100, Y := 200) => SpotlightMouseAt(X, Y, 900)
Statuses := "^(FreeLibrary|destroy|IsWindow|GdiplusShutdown|timer|announce|reader|window|bitmap|LoadLibraryW|show)"
Run("light", Light, , true, , ["raise"]), Run("light refused", Light, , true, "^Gdip", [0]), Run("light, no status", Light, , true, Statuses, [5])
for Name in ["GdiplusStartup", "GdipCreateFromHDC", "GdipCreateSolidFill", "GdipCreatePen1"]
	Run("light without what " . Name . " makes", Refused.Bind(Name, Light)), Run("light, " . Name . " fails without anything", Refused.Bind(Name, Light), Map(Name . "1", 5))
for Name, Where in Map("the corner", [0, 0], "the right edge", [799, 599], "the next screen", [800, 100], "the end of the next screen", [1800, 700], "past every screen", [1801, 701], "above the next screen", [900, 50], "below the first screen", [100, 600])
	Run("light at " . Name, Light.Bind(Where*))
Out() {
	_SpotlightDismiss()
	return "w9"
}
Run("light, put out while made", Light, Map("window2", Out)), Run("light, put out while made, then refused", Light, Map("window1", Out, "bitmap1", 0)), Run("light, paused while made", Light, Map("window2", Paused.Bind("w9"))), Run("light, asked again while made", Light, Map("show1", () => Shown(Light())))
Run("light again", () => (Quietly(Light), Light(300, 400)), , true, "^(Gdip|bitmap|show|reader|announce|LoadLibraryW|window|timer[23])")
Run("light again, the former one stays", () => (Quietly(Light), Light(300, 400)), Map("destroy1", Error("no"), "destroy2", Error("no"))), Run("light after a debt", () => (_SpotlightSessionCleanupDebt.Push(Map("module", "m", "token", "t", "windows", ["w"])), Light())), Run("light after a debt that stays", () => (_SpotlightSessionCleanupDebt.Push(Map("module", "m", "token", "t", "windows", ["w"])), Light()), Map("IsWindow1", 1)), Run("light after paint left", () => (_SpotlightPaintCleanupDebt.Push(Map("resources", [Map("kind", "pen", "handle", "p"), Map("kind", "brush", "handle", "b")])), Light())), Run("light after paint that stays", () => (_SpotlightPaintCleanupDebt.Push(Map("resources", [Map("kind", "pen", "handle", "p")])), Light()), Map("GdipDeletePen1", 5))
Run("light, paint that stays", Light, Map("GdipDeleteBrush1", 5)), Run("light, nothing cleaned", Light, Map("show1", Error("no show"), "GdiplusShutdown1", Error("no"), "destroy1", 1)), Run("light without a reader", Light, Map("reader1", 0))
Run("light told", () => (Light(), Shown(Timers[Timers.Length].Call())))

; The light followed.
Tick(Before := () => 0) => (Quietly(Light), Before(), Shown(_SpotlightTick()))
Long(Ms) => _Spotlight_State["StartedTick"] -= Ms
Run("follow", Tick), Run("follow, out already", () => Shown(_SpotlightTick())), Run("follow, being made", () => (_SpotlightClaimStart(_Spotlight_State), Shown(_SpotlightTick()))), Run("follow while paused", () => Tick(() => Suspend(1))), Run("follow, time spent", () => Tick(() => Long(900))), Run("follow, time left", () => Tick(() => Long(500)))
for Name, Where in Map("moved right", [105, 200], "moved left", [95, 200], "moved down", [100, 205], "moved up", [100, 195], "moved far right", [106, 200], "moved far left", [94, 200], "moved far down", [100, 206], "moved far up", [100, 194])
	Run("follow, " . Name, Tick, Map("pointer1", Map("x", Where[1], "y", Where[2])))
Lost() {
	try return Shown(Tick())
	catch as Err {
		C := Err.SpotlightCleanup
		return "lost: " . Err.Message . StrReplace(Err.Extra, "`n", "\n") . " | " . C.ExpectedGeneration . " " . C.Returned . " " . C.Result . " " . C.CurrentGeneration . " " . C.Phase . " " . C.SessionDebt . " " . C.PaintDebt . " " . C.BitmapDebt . " " . (IsObject(C.Secondary) ? C.Secondary.Message : C.Secondary)
	}
}
Run("pointer lost", Lost, Map("pointer1", Error("no pointer"))), Run("pointer lost, a window stays", Lost, Map("pointer1", Error("no pointer"), "IsWindow1", 1)), Run("pointer lost, the timer too", Lost, Map("pointer1", Error("no pointer"), "timer1", Error("no timer")))

; The light put out.
Gone(Generation := 0) => (Quietly(Light), _SpotlightDismiss(Generation))
Run("put out", Gone, , true), Run("put out this one", () => Gone(1)), Run("put out another", () => Gone(2)), Run("put out nothing", () => _SpotlightDismiss()), Run("put out twice", () => (Gone(), _SpotlightDismiss()))
Phase(Name, Work) => (_Spotlight_State["Phase"] := Name, _Spotlight_State["Generation"] := 4, Work())
Told(Claim) => Claim["ok"] . " " . Claim["generation"] . " " . Shown(Claim.Get("previous", "none")) . " " . Shown(Claim.Get("receipt", "none")) . " " . Claim.Get("pending", "none")
Data := Map("StartX", 1, "StartY", 2, "StartedTick", A_TickCount, "DurationMs", 3)
for Name in ["idle", "starting", "cancelling", "cleaning", "active"]
	Run(Name . ", start", Phase.Bind(Name, () => Told(_SpotlightClaimStart(_Spotlight_State)))), Run(Name . ", put out", Phase.Bind(Name, () => Told(_SpotlightClaimDismiss(_Spotlight_State)))), Run(Name . ", put out this one", Phase.Bind(Name, () => Told(_SpotlightClaimDismiss(_Spotlight_State, 4)))), Run(Name . ", put out another", Phase.Bind(Name, () => Told(_SpotlightClaimDismiss(_Spotlight_State, 3)))), Run(Name . ", abandon", Phase.Bind(Name, () => _SpotlightAbandonStart(_Spotlight_State, 4))), Run(Name . ", abandon another", Phase.Bind(Name, () => _SpotlightAbandonStart(_Spotlight_State, 3))), Run(Name . ", finish", Phase.Bind(Name, () => _SpotlightFinishDismiss(_Spotlight_State, 4))), Run(Name . ", finish another", Phase.Bind(Name, () => _SpotlightFinishDismiss(_Spotlight_State, 3))), Run(Name . ", publish", Phase.Bind(Name, Publish)), Run(Name . ", publish another", Phase.Bind(Name, Publish.Bind(3))), Run(Name . ", snapshot", Phase.Bind(Name, () => Shown(_SpotlightActiveSnapshot(_Spotlight_State))))
Publish(Generation := 4) => _SpotlightPublishStart(_Spotlight_State, Generation, Map("windows", []), Data)
Run("publish without a timer", () => Phase("starting", Publish), Map("timer1", Error("no timer"))), Run("publish without a place", () => Phase("starting", () => _SpotlightPublishStart(_Spotlight_State, 4, Map(), Map()))), Run("publish nothing", () => _SpotlightPublishStart(_Spotlight_State, 0, 0, Data)), Run("publish no place", () => _SpotlightPublishStart(_Spotlight_State, 0, Map(), 0)), Run("start on nothing", () => _SpotlightClaimStart(0))

; A state that says nothing, and what a session holds.
Bare(Work) => Shown(Work(Map()))
Run("bare state, start", () => Bare((State) => (Text := Told(_SpotlightClaimStart(State)), Text . " " . State["Phase"]))), Run("bare state, put out", () => Bare((State) => Told(_SpotlightClaimDismiss(State)))), Run("bare state, abandon", () => Bare((State) => _SpotlightAbandonStart(State, 0))), Run("bare state, finish", () => Bare((State) => _SpotlightFinishDismiss(State, 0))), Run("bare state, publish", () => Bare((State) => _SpotlightPublishStart(State, 0, Map(), Data))), Run("bare state, snapshot", () => Bare(_SpotlightActiveSnapshot)), Run("state that forgot it is lit", () => Shown(_SpotlightActiveSnapshot(Map("Phase", "active"))))
Run("bare active state, start", () => Told(_SpotlightClaimStart(Map("Phase", "active")))), Run("bare active state, put out", () => Told(_SpotlightClaimDismiss(Map("Phase", "active"))))
Run("starting without number, abandon", () => _SpotlightAbandonStart(Map("Phase", "starting"), 0)), Run("starting without number, publish", () => _SpotlightPublishStart(Map("Phase", "starting"), 0, Map(), Data)), Run("cleaning without number, finish", () => _SpotlightFinishDismiss(Map("Phase", "cleaning"), 0))
for Name, Item in Map("nothing", 0, "no windows", Map(), "windows of another kind", Map("windows", 1))
	Run("open library for " . Name, _SpotlightSessionAcquireGdi.Bind(Item)), Run("own a window for " . Name, _SpotlightSessionOwnWindow.Bind(Item, "w")), Run("release " . Name, _SpotlightSessionRelease.Bind(Item)), Run("own paint for " . Name, _SpotlightPaintOwn.Bind(Item, "pen", "p")), Run("release paint of " . Name, _SpotlightPaintRelease.Bind(Item)), Run("announce " . Name, ((Of) => Shown(_SpotlightAnnounce(Of))).Bind(Item))
Run("own no window", () => _SpotlightSessionOwnWindow(Map("windows", []), 0)), Run("own no paint", () => _SpotlightPaintOwn(Map("resources", []), "pen", 0)), Run("release windows alone", () => _SpotlightSessionRelease(Map("windows", ["w"]))), Run("release paint of another kind", () => _SpotlightPaintRelease(Map("resources", [Map("kind", "ink", "handle", "i")])))
Run("window nobody makes", () => _SpotlightSessionAcquireWindow(Map("windows", []), 0)), Run("window for nobody", () => _SpotlightSessionAcquireWindow(0, () => "w5")), Run("draw nothing", () => _SpotlightDrawWithGdiPlus(0, "dc", 1, 2)), Run("paint nothing", () => _SpotlightPaintRun(0)), Run("announce none", () => Shown(_SpotlightAnnounce(Map("windows", []))))
Run("announce, given", () => (Text := _SpotlightAnnounce(Map("windows", ["w1", "w2"]), () => 1, (Hwnd, Said) => Story.Say("said " . Hwnd . "," . Said)), Timers[1].Call(), Text)), Run("announce, given no reader", () => Shown(_SpotlightAnnounce(Map("windows", ["w1"]), () => 0)))
Debt(Module) => Map("module", Module, "token", 0, "windows", [])
Owing() {
	global _SpotlightSessionCleanupDebt := [Debt("m1"), Debt("m2"), Debt("m3")]
	return _SpotlightSessionDrainDebt()
}
Run("debts", Owing, , true)
OwingPaint() {
	global _SpotlightPaintCleanupDebt := [Map("resources", [Map("kind", "pen", "handle", "p1")]), Map("resources", [Map("kind", "brush", "handle", "b1"), Map("kind", "pen", "handle", "p2")])]
	return _SpotlightPaintDrainDebt()
}
Run("debts of paint", OwingPaint, , true, "^$", [5, "raise"])
; The doors a caller may give for the four window calls.
Door(Name, Answer := 1) => (Given*) => Story.Ask(Name, Answer, Given[1] is Map ? Given[1].Count : Given[1])
Run("overlay, given doors", () => _SpotlightCreateOverlayWindow(Map(), (*) => 0, Door("my window", "w7"), Door("my bitmap"), Door("my show"), Door("my end")), , true)
ExitApp(0)
