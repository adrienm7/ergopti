; tests/fixtures/core/ui/page_host_body.ahk

; ==============================================================================
; MODULE: Host Of A Page
; DESCRIPTION:
; Boots the shared browser, opens the window of a page, answers its messages,
; pauses, resumes and closes it, over stand-ins of the browser, of the windows
; and of the timers. Each call is refused or closes the window meanwhile.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

global _VendorDir := "V:", _SharedDir := "S:", _I18nLocale := "fr", Timers := [], Host := 0
LoggerTrace(Owner, Text, Values*) => Story.Say("T<" . RegExReplace(Format(Text, Values*), "\d+ ms", "N ms") . ">")
LoggerDone(Owner, Text, Values*) => Story.Say("DONE<" . RegExReplace(Format(Text, Values*), "\d+ ms", "N ms") . ">")
LoggerDebug(Owner, Text, Values*) => Story.Say("D<" . Format(Text, Values*) . ">")
Story.Tidy := (Text) => RegExReplace(RegExReplace(Text, "\?cb=\d+", "?cb=NOW"), "after \d+ ms", "after N ms")
TimingsGet(Section, Key) => 70
SetTimer(Fn, Period := "") => (Timers.Push(Fn), Story.Ask("timer", 1, (Fn is BoundFunc ? "bound" : Fn is Func ? Fn.Name : Type(Fn)) . "," . Period))
SysGet(Index) => Map(4, 23, 32, 5, 33, 6)[Index]
MonitorGetPrimary() => 2
MonitorGetWorkArea(Index, &L, &T, &R, &B) => (Story.Say("screen " . Index), L := 100, T := 50, R := Screen.Right, B := Screen.Bottom)
class Screen {
	static Right := 1700, Bottom := 950
}
Ui_MsgBox(Text, Title, Options) => Story.Ask("box", 1, Text . "," . Title . "," . Options)
FileExist(Path) => Story.Ask("exists", "A", Path)
FileRead(Path, Encoding) => Story.Ask("read", Manifest, Path . "," . Encoding)
RegRead(Path, Name, Default := "") => Story.Said.Get("version", "120.0.0.0")
DirCreate(Path) => Story.Ask("folder", 1, StrReplace(Path, A_Temp, "TEMP"))
ComObjQuery(Item, Iid) => Story.Ask("identity", Item.Ptr // 10, Item.Ptr . "," . Iid)
ComObjValue(Identity) => Identity
Gui_Create(Options, Title) => (Story.Ask("window", 1, Options . "," . Title), Window())
WMPresentWindow(Window) => Story.Ask("present", 1)
WMFitChildToParentClient(Hwnd) => Story.Ask("fit", 1, Hwnd)
Manifest := '{"apps":{"page":{"title_key":"page.title","width":700,"height":500,"min_width":300,"min_height":200}}}'

class Window {
	Hwnd := 7
	__Set(Name, Params, Value) => Story.Say(Name . "=" . Value)
	Add(Kind, Options, Text) => (Story.Ask("add", 1, Kind . "," . Options . "," . Text), {Hwnd: 8})
	OnEvent(Name, Fn) => (this.DefineProp("On" . Name, {value: Fn}), Story.Ask("event", 1, Name))
	Show(Options) => Story.Ask("show", 1, Options)
	Hide() => Story.Ask("hide", 1)
	Destroy() => Story.Ask("destroy", 1)
}
; What a subscription holds: it says when it is let go.
class Subscription {
	__New(Name) => (this.Name := Name)
	__Delete() => Story.Say("released " . this.Name)
}
class Settings {
	__Set(Name, Params, Value) => Story.Ask("setting", 1, Name . "=" . Value)
}
class Pending {
	__New(Name) => (this.Name := Name)
	onSettled(Done, Failed) => (this.Done := Done, this.Failed := Failed, Story.Ask("watch " . this.Name, 1))
	await(Delay) => Story.Ask("wait for " . this.Name, "E1", Delay)
}
class WebView2 {
	class Core {
		__New(Ptr := 10) => (this.Ptr := Ptr)
		Settings => (Story.Ask("settings", 1), Settings())
		WebMessageReceived(Fn) => (this.Received := Fn, Story.Ask("messages", 1), Subscription("messages"))
		NavigationCompleted(Fn) => (this.Completed := Fn, Story.Ask("pages", 1), Subscription("pages"))
		SetVirtualHostNameToFolderMapping(Name, Folder, Access) => Story.Ask("map", 1, Name . "," . Folder . "," . Access)
		AddScriptToExecuteOnDocumentCreated(Script) => Story.Ask("seed", 1, Script)
		Navigate(Address) => Story.Ask("go", 1, Address)
		ExecuteScriptAsync(Script) => (Story.Ask("run", 1, Script), Scripts.Last := Pending("script"))
		CallDevToolsProtocolMethodAsync(Name, Values) => (Story.Ask("tools", 1, Name . "," . Values), Pending("tools"))
	}
	static CreateEnvironmentAsync(Given*) => (Story.Ask("boot", 1, Booted(Given*)), Boots.Last := Pending("browser"))
	static create(Hwnd, Options := "none", Environment := "none") => (Story.Ask("controller", 1, Hwnd . "," . Options . "," . Environment), Controller())
}
Booted(Given*) => Given[1] . "," . StrReplace(Given[2], A_Temp, "TEMP") . "," . Given[3] . "," . Given[4]
class Scripts {
	static Last := 0
}
class Boots {
	static Last := 0
}
class Controller {
	ParentWindow := 9
	CoreWebView2 => (Story.Ask("core", 1), WebView2.Core())
	Fill() => Story.Ask("fill", 1)
	MoveFocus(Reason) => Story.Ask("focus", 1, Reason)
	Close() => Story.Ask("close", 1)
}
#Include ..\..\..\..\core\text\engine\json.ahk
#Include ..\..\..\..\core\ui\engine\webview\utils.ahk

Replace(Function, By) => Function.DefineProp("Call", {call: (Self, Values*) => By(Values*)})
Replace(WebView_DressWindow, (Window) => Story.Ask("dress", 1)), Replace(ReadingPrefs_SeedScript, () => "reading;"), Replace(ReadingPrefs_Track, (View) => Story.Ask("track", 1))

Shown(Value) => IsObject(Value) ? Type(Value) : Value == "" ? "-" : Value
Seen() {
	Text := " env " . Shown(_WebView_SharedEnv) . (_WebView_SharedEnvCreating ? " booting" : "") . (IsObject(_WebView_SharedEnvBootPromise) ? " awaited" : "") . (_WebView_SharedEnvBackground ? " behind" : "") . (_WebView_SharedEnvBackgroundAwaiting ? " asked" : "")
	if Host is WebViewHost
		Text .= " host " . Host.Epoch . (Host.BuildActive ? " building" : "") . (Host.CloseRequested ? " closing" : "") . (Host.ResetDone ? " over" : "") . (Host.Ready ? " ready" : "") . (Host.ReadyFired ? " told" : "") . (IsObject(Host.Gui) ? " window" : "") . (Host.HasOwnProp("Controller") ? " controller" : "") . (Host.HasOwnProp("WebView") ? " page" : "") . (Host.HasOwnProp("MsgSub") ? " heard" : "") . (Host.HasOwnProp("NavSub") ? " followed" : "") . (IsObject(Host.SafetyTimer) ? " timed" : "") . " queue " . Host.Queue.Length
	return Text . " open " . WebViewHost._Instances.Count . " waiting " . WebViewHost._PendingReady.Count
}
Fresh() {
	global _WebView_SharedEnv := 0, _WebView_SharedEnvCreating := false, _WebView_SharedEnvBootPromise := 0, _WebView_SharedEnvBackground := false, _WebView_SharedEnvBackgroundAwaiting := false, _WebView_SharedEnvRetired := false, Timers := [], Host := 0, _I18nLocale := "fr"
	WebViewHost._ManifestCache := "", WebViewHost._Instances := Map(), WebViewHost._PendingReady := Map(), Scripts.Last := 0, Boots.Last := 0, Suspend(0), Critical("Off"), Screen.Right := 1700, Screen.Bottom := 950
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
Set(Name, Value) {
	global
	%Name% := Value
}

; Whether two browsers are one.
Same(One, Other) => Shown(WebView_SameCore(One, Other))
Core(Ptr := 10) => WebView2.Core(Ptr)
Run("same browser", () => Same(Core(11), Core(12)), , true), Run("another browser", () => Same(Core(), Core(20)))
Item := {}
Run("same item", () => Same(Item, Item)), Run("another item", () => Same(Item, {})), Run("an item for a browser", () => Same(Core(), Item)), Run("a browser for an item", () => Same(Item, Core())), Run("nothing for a browser", () => Same(Core(), 0)), Run("a browser for nothing", () => Same(0, Core())), Run("nothing twice", () => Same(0, 0)), Run("a browser gone", () => Same(Core(0), Core())), Run("for a browser gone", () => Same(Core(), Core(0)))
Run("forget documents", () => WebView_ClearDocumentCache(Core()), , true), Run("fit", () => WebView_FitToWindow(Controller()), , true), Run("take focus", () => WebView_TakeFocus(Controller()), , true)
Run("text", () => WebView_JsStr("a") . WebView_Kv("k", "v"))

; The browser every page shares.
Shared(Rest*) => WebView_SharedEnvironment("L", Rest*)
Run("shared browser", Shared, , true), Run("shared browser twice", () => (Shared(), Shared())), Run("shared browser given", () => Shared((Given*) => (Story.Say("given(" . Booted(Given*) . ")"), Pending("other"))))
Run("shared browser retired", () => (Set("_WebView_SharedEnvRetired", true), Shared())), Run("shared browser retired once there", () => (Shared(), Set("_WebView_SharedEnvRetired", true), Shared()))
; A boot begun earlier, behind the first page.
Behind(Awaiting := false) => (Boots.Last := Pending("browser"), Set("_WebView_SharedEnvBootPromise", Boots.Last), Set("_WebView_SharedEnvCreating", true), Set("_WebView_SharedEnvBackground", true), Set("_WebView_SharedEnvBackgroundAwaiting", Awaiting))
Run("shared browser begun", () => (Behind(), Shared()), , true), Run("shared browser begun, asked twice", () => (Behind(true), Shared())), Run("shared browser begun for a page", () => (Behind(), Set("_WebView_SharedEnvBackground", false), Shared())), Run("shared browser begun, not there yet", () => (Behind(), Set("_WebView_SharedEnvBootPromise", 0), Shared()))
Run("shared browser begun, seen by the waiting", () => (Behind(), Shared()), Map("wait for browser1", () => _WebView_SharedEnvBackgroundAwaiting))
for Name, Succeeded in Map("there", true, "refused", false)
	Run("a boot " . Name, _WebView_Settle.Bind(Succeeded)), Run("a boot " . Name . " once retired", _WebView_Settle.Bind(Succeeded, true)), Run("a boot " . Name . ", another one awaited", _WebView_Settle.Bind(Succeeded, false, true))
_WebView_Settle(Succeeded, Retired := false, Other := false) {
	Behind(), Set("_WebView_SharedEnvRetired", Retired)
	_WebView_SharedEnvironmentSettled(Other ? Pending("other") : Boots.Last, Succeeded, "E9")
	return "settled"
}
Run("a boot that ends while waited for", Shared, Map("wait for browser1", () => (Boots.Last.Done.Call("E2"), "E3"))), Run("a boot that fails while waited for", Shared, Map("wait for browser1", () => (Boots.Last.Failed.Call(Error("no")), "E3")))
Run("a boot that ends after its time", () => (Late := "", Try1(Shared), Boots.Last.Done.Call("E2"), Shared()), Map("wait for browser1", Error("late")))
Try1(Work) {
	try return Shown(Work.Call())
	catch as Err
		return "raised " . Err.Message
}

; The declared pages.
Declared(Text) => Map("read1", Text)
Size(AppId := "page") => (Answer := WebViewHost.AppGeometry(AppId), Answer.w . "x" . Answer.h)
Run("size", Size, , true), Run("size twice", () => (Size(), Size())), Run("size of nothing", () => Size("")), Run("size of a number", () => Size(5)), Run("size of another", () => Size("other"))
for Name, Text in Map("no pages", "{}", "a list of pages", '{"apps":[]}', "a list", "[]", "broken", "{", "a page that is a text", '{"apps":{"page":"x"}}', "no width", '{"apps":{"page":{"height":5}}}', "no height", '{"apps":{"page":{"width":5}}}', "a width of nothing", '{"apps":{"page":{"width":0,"height":5}}}', "a height of one", '{"apps":{"page":{"width":1,"height":1}}}', "a broken height", '{"apps":{"page":{"width":1,"height":1.5}}}')
	Run("size, " . Name, Size, Declared(Text)), Run("window, " . Name, Fitted, Declared(Text))
; The screen is a stand-in, so are its dots: a page opens the same on a PC at 175 %.
WebViewHost.Prototype.DefineProp("_ScreenDpi", {value: 96})
Bare(Opts := Map()) {
	global Host := WebViewHost()
	Host.AppId := "page", Host.Opts := Opts
	return Host
}
Fitted(Opts := Map(), Dpi := 96) => (WebViewHost._LoadManifest(), Bare(Opts).DefineProp("_ScreenDpi", {value: Dpi}), G := Host._Geometry(), G.w . "x" . G.h . " at least " . G.min_w . "x" . G.min_h . " " . G.maximized . " " . Host._VhostName() . " " . Shown(Try1(() => Host._CaptionLabel())))
Page(Fields) => Declared('{"apps":{"page":{' . Fields . '}}}')
Run("window", Fitted), Run("window on a dense screen", () => (Screen.Right := 1000, Screen.Bottom := 800, Fitted(, 192))), Run("window titled", () => Fitted(Map("Title", "mine"))), Run("window on a small screen", () => (Screen.Right := 400, Screen.Bottom := 250, Fitted()))
for Name, Fields in Map("whole screen", '"maximized":true', "not whole screen", '"maximized":false', "its own name", '"vhost":"mine","title_key":"k"', "no name", '"vhost":"","title_key":""', "words for sizes", '"width":"a","height":"b","min_width":"c","min_height":"d"', "no least size", '"width":300,"height":200', "a least size above", '"width":300,"height":200,"min_width":900,"min_height":901')
	Run("window, " . Name, Fitted, Page(Fields))

; A host without its page, or without what holds it.
Cut(Self) {
	Self.WebView := unset
}
Blind(Self) {
	Self.Controller := unset
}

; A page opened.
Open(Opts := Map(), AppId := "page") => (Set("Host", WebViewHost.TryOpen(AppId, Opts)), Shown(Host))
Closing(Extra := 1) => (WebViewHost._Instances["page"].Close(), Extra)
Run("open", Open, , true), Run("open, closed meanwhile", Open, , true, "^(exists|read|window|identity|folder|boot|watch|wait|destroy|hide|close|timer2)", [Closing])
Run("open in full", () => Open(Map("Title", "mine", "MinSize", "9x8", "NoActivate", true, "ExtraVhosts", [Map("host", "h1", "path", "p1"), Map("host", "h2"), Map("path", "p3"), 5, Map("host", "h4", "path", "p4")], "CustomHtmlPath", "/x.html", "OnReady", (*) => 1)), , true)
Run("open in a corner", () => Open(Map("Place", (W, H) => (Story.Say("place " . W . "x" . H), {X: 3, Y: 4})))), Run("open whole screen", Open, Page('"title_key":"k","maximized":true')), Run("open without seed", () => Open(Map("SkipI18nSeed", true))), Run("open with seed", () => Open(Map("SkipI18nSeed", false))), Run("open, other pages unknown", () => Open(Map("ExtraVhosts", 5))), Run("open, no language", () => (NoLanguage(), Open()))
NoLanguage() {
	global _I18nLocale := unset
}
Run("open while a page of the others closes it", () => Open(Map("ExtraVhosts", [Map("host", "h1", "path", "p1"), Map("host", "h2", "path", "p2")])), Map("map2", Closing)), Run("open while the last page of the others closes it", () => Open(Map("ExtraVhosts", [Map("host", "h1", "path", "p1"), Map("host", "h2", "path", "p2")])), Map("map3", Closing)), Run("open, closed while its browser is refused", Open, Map("controller1", () => (Closing(), [][1])))
Again(First := Map(), Second := Map(), Between := (*) => 0) => (Quietly(() => Open(First)), Kept := Host, Between(Kept), Open(Second) . " " . (Kept == Host ? "same" : "another"))
Run("open again", Again, , true, "^(folder|boot|watch|wait)"), Run("open again without focus", () => Again(Map("NoActivate", true))), Run("open again, several", () => Again(, Map("AllowMultiple", true))), Run("open several", () => Open(Map("AllowMultiple", true))), Run("open again while closing", () => Again(, , (Kept) => Kept.CloseRequested := true)), Run("open again while built", () => Again(, , (Kept) => (Kept.BuildActive := true, Kept.CloseRequested := true))), Run("open again once over", () => Again(, , (Kept) => Kept.ResetDone := true)), Run("open again without its window", () => Again(, , (Kept) => Kept.Gui := 0)), Run("open again without its page", () => Again(, , Blind))
Run("open, no browser", Open, Map("version", "1.0")), Run("open, no browser in the end", Open, Map("exists2", ""))
Run("build twice", () => (Quietly(Open), Host.BuildActive := true, Host._Build())), Run("build once over", () => (Quietly(Open), Host.Close(), Host._Build()))
Opened(AppId := "page") => WebViewHost.IsOpen(AppId)
Run("is open", () => (Quietly(Open), Opened())), Run("is open, another", () => (Quietly(Open), Opened("other"))), Run("is open once over", () => (Quietly(Open), Host.ResetDone := true, Opened())), Run("is open while built", () => (Quietly(Open), Host.ResetDone := true, Host.BuildActive := true, Opened()))

; What a page says.
Living(Opts := Map(), Before := (*) => 0) => (Quietly(() => Open(Opts)), Timers.Length := 0, Before(Host), Host)
Hear(Text, Opts := Map("OnMessage", Heard, "OnReady", Greeted), Before := (*) => 0) => (Living(Opts, Before), Host.WebView.Received.Call(0, {TryGetWebMessageAsString: (Self) => Story.Ask("message", Text)}), Tick())
Heard(Self, Payload) => (Story.Say("heard " . Payload.Count . " " . (Self == Host)), "heard")
Greeted(Self) => (Story.Say("greeted " . (Self == Host)), "greeted")
Tick(Before := () => 0) {
	Before(), Text := "ticks"
	while Timers.Length
		Text .= " " . Shown(Timers.RemoveAt(1).Call())
	return Text
}
Paused(*) => Suspend(1)
Asked(Self) => Self.CloseRequested := true
Over(Self) => Self.ResetDone := true
Later(Self) => Self.Epoch += 1
Awake := Map("OnMessage", Heard, "OnReady", Greeted, "RunsWhilePaused", true)
Run("hear", () => Hear('{"a":1}'), , true), Run("hear ready", () => Hear("ready"), , true), Run("hear a text", () => Hear('"x"')), Run("hear a broken text", () => Hear("{")), Run("hear nothing asked", () => Hear('{"a":1}', Map())), Run("hear ready, nobody asked", () => Hear("ready", Map())), Run("hear exact numbers", () => Hear('{"a":1.50}', Map("LosslessJson", true, "OnMessage", (Self, Payload) => Type(Payload["a"]) . " " . Shown(Payload["a"]))))
for Name, Before in Map("paused", Paused, "closing", Asked, "over", Over)
	for What, Text in Map("ready", "ready", "a message", '{"a":1}')
		Run("hear " . What . " while " . Name, Hear.Bind(Text, , Before)), Run("hear " . What . " while " . Name . ", awake", Hear.Bind(Text, Awake, Before))
Heeded(Before, Opts := Map("OnMessage", Heard)) => (Living(Opts), Host.WebView.Received.Call(0, {TryGetWebMessageAsString: (Self) => '{"a":1}'}), Before(Host), Tick())
Arrived(Before := (*) => 0, Opts := Map("OnReady", Greeted), Then := (*) => 0) => (Living(Opts), Host.Eval("early"), Before(Host), Host.WebView.Completed.Call(0, 0), Then(Host), Tick())
Run("page there", Arrived, , true), Run("page there twice", () => Arrived((Self) => Self.WebView.Completed.Call(0, 0)))
for Name, Before in Map("paused", Paused, "closing", Asked, "over", Over, "opened anew", Later)
	Run("heard once " . Name, Heeded.Bind(Before)), Run("page there while " . Name, Arrived.Bind(Before)), Run("page there, then " . Name, Arrived.Bind(, , Before)), Run("page there while " . Name . ", awake", Arrived.Bind(Before, Awake))

; A page ready while the driver is paused is told so at the resume, once.
Resume(*) => (Suspend(0), Story.Say("resumed " . WebViewHost_OnSuspendResume()))
Held(Then := (*) => 0, Rest*) => (Arrived(Paused, Rest*), Then(Host), Resume(), Tick())
Run("resume", Held, , true, "^(timer[1-9]?)$"), Run("resume twice", () => (Held(), Resume(), Tick())), Run("resume while paused", () => (Arrived(Paused), WebViewHost_OnSuspendResume())), Run("resume nobody", () => Held(, Map())), Run("resume, armed already", () => Held(Resume)), Run("resume, paused again", () => (Arrived(Paused), Resume(), Suspend(1), Tick(), Resume(), Tick()))
Run("resume refused by the timer", () => (Arrived(Paused), Suspend(0), Try1(WebViewHost.ResumeReady.Bind(WebViewHost)) . " " . Tick() . " " . Try1(WebViewHost.ResumeReady.Bind(WebViewHost)) . " " . Tick()), Map("timer3", Error("no timer")))
for Name, Before in Map("closing", Asked, "over", Over, "opened anew", Later)
	Run("resume while " . Name, Held.Bind(Before)), Run("resume, then " . Name, After1.Bind(Before))
After1(Before) => (Arrived(Paused), Resume(), Before(Host), Tick())
Run("ready of another opening", () => (Living(Map("OnReady", Greeted)), WebViewHost._PendingReady[Host] := {Epoch: 0, Callback: Greeted, Scheduled: true}, Shown(Host._DispatchReady(Host.Epoch))))
Run("ready held twice", () => (Living(Map("OnReady", Greeted)), Host.ReadyFired := true, Suspend(1), Host._DispatchReady(Host.Epoch), WebViewHost._PendingReady[Host].Scheduled := true, Host._DispatchReady(Host.Epoch), Shown(WebViewHost._PendingReady[Host].Scheduled)))
Run("ready held for another opening", () => (Living(Map("OnReady", Greeted)), Host.ReadyFired := true, Suspend(1), WebViewHost._PendingReady[Host] := {Epoch: 0, Callback: Greeted, Scheduled: true}, Host._DispatchReady(Host.Epoch), WebViewHost._PendingReady[Host].Scheduled))
Run("ready held, never told", () => (Living(Map("OnReady", Greeted)), Suspend(1), Shown(Host._DispatchReady(Host.Epoch)))), Run("ready held, nobody asked", () => (Living(), Host.ReadyFired := true, Suspend(1), Shown(Host._DispatchReady(Host.Epoch))))

; Scripts.
Spoken(Before := (*) => 0, Then := (*) => 0) => (Living(, (Self) => Self.Ready := true), Before(Host), Host.Eval("js"), Then(Host), Tick())
Answer(Given*) => (Story.Say("answer(" . Given[1] . "," . Shown(Given[2]) . ")"), "answered")
Questioned(Before := (*) => 0, Then := (*) => 0) => (Living(, (Self) => Self.Ready := true), Before(Host), Text := Host.EvalForResult("js", Answer), Then(Host), Text . " " . Tick() . (IsObject(Scripts.Last) ? " " . Shown(Scripts.Last.Done.Call('"r"')) : ""))
Early(Self) => Self.Ready := false
Run("run", Spoken, , true), Run("ask", Questioned, , true), Run("ask nobody", () => (Living(), Host.EvalForResult("js", 0)))
for Name, Before in Map("paused", Paused, "closing", Asked, "over", Over, "cut", Cut, "early", Early)
	Run("run while " . Name, Spoken.Bind(Before)), Run("ask while " . Name, Questioned.Bind(Before)), Run("run, then " . Name, Spoken.Bind(, Before)), Run("ask, then " . Name, Questioned.Bind(, Before))
Many(Count) {
	Living()
	Loop Count
		Host.Eval("n" . A_Index)
	return Host.Queue[1] . " to " . Host.Queue[Host.Queue.Length]
}
Run("many scripts", () => Many(200)), Run("too many scripts", () => Many(201))
Flushed(Before := (*) => 0) => (Living(, (Self) => Self.Queue := ["a", "b"]), Before(Host), Host._FlushQueue(), Tick())
Late1(Before := (*) => 0) => (Living(, (Self) => Self.Queue := ["a"]), Before(Host), Host._SafetyFlush(), Tick())
Run("flush", Flushed), Run("late", Late1), Run("late once ready", () => Late1((Self) => Self.Ready := true))
for Name, Before in Map("paused", Paused, "closing", Asked, "over", Over, "cut", Cut)
	Run("flush while " . Name, Flushed.Bind(Before)), Run("late while " . Name, Late1.Bind(Before))

; The window resized, then closed.
Resized(Before := (*) => 0, MinMax := 0) => (Living(, Before), Host.Gui.OnSize.Call(0, MinMax, 5, 6))
Run("resize", Resized, , true), Run("resize to nothing", () => Resized(, -1)), Run("resize whole screen", () => Resized(, 1)), Run("resize without page", () => Resized(Blind))
for Name, Before in Map("paused", Paused, "closing", Asked, "over", Over)
	Run("resize while " . Name, Resized.Bind(Before))
Gone() => Story.Ask("told closed", 1)
Shut(Before := (*) => 0, Opts := Map("OnClosed", Gone)) => (Living(Opts, Before), Host.Gui.OnClose.Call(0))
Run("close", Shut, , true), Run("close untold", () => Shut(, Map())), Run("close twice", () => (Shut(), Host._OnClose())), Run("close without window", () => (Living(Map("OnClosed", Gone)), Host.Gui := 0, Host._OnClose())), Run("close, another one opened", () => (Living(Map("OnClosed", Gone)), WebViewHost._Instances["page"] := WebViewHost(), Host._OnClose())), Run("close, never known", () => (Living(Map("OnClosed", Gone)), WebViewHost._Instances.Clear(), Host._OnClose())), Run("close while built", () => Shut((Self) => Self.BuildActive := true)), Run("close while built and closing", () => Shut((Self) => (Self.BuildActive := true, Self.CloseRequested := true))), Run("close while built, no window", () => (Living(), Host.BuildActive := true, Host.Gui := 0, Host._OnClose())), Run("close while held", () => (Arrived(Paused, Map("OnReady", Greeted, "OnClosed", Gone)), Host._OnClose()))
Run("reset", () => (Living(Map("OnClosed", Gone)), Shown(Host._Reset()))), Run("reset keeping the page", () => (Living(), Shown(Host._Reset(false)))), Run("reset, timed out", () => (Living(, (Self) => Self.SafetyTimer := 0), Shown(Host._Reset()))), Run("reset without page", () => (Living(, Blind), Shown(Host._Reset())))
ExitApp(0)
