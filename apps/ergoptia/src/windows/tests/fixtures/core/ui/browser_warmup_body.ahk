; tests/fixtures/core/ui/browser_warmup_body.ahk

; ==============================================================================
; MODULE: Browser Warm-up Stories
; DESCRIPTION:
; Plays the background start of the shared browser, over promises settled by
; hand: each step refused or raising, and the exit happening during each one.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

LoggerEvidence(Owner, Text, Values*) => Story.Say("times<" . Format(Text, Values*) . ">")
BootClockWallMs() => (Clock.Now += 10, Clock.Now)
BootClockCpuMs() => (Clock.Cpu += 3, Clock.Cpu)
PerfStage_Begin() => Story.Ask("stage", 1)
PerfStage_End(Name, Ticks) => (Story.Say("spent(" . Name . "," . Ticks . ")"), 1.5)
FSEnsureDirectoryStrict(Path) => Story.Ask("folder", 1, Path)
WebView_UnavailableReason() => Story.Ask("reason", "")
WMBrowserWarmHost() => Window()
class Clock {
	static Now := 0, Cpu := 0
}
; Settled by the story, never by itself.
class Pending {
	__New(Name) => this.Name := Name
	onSettled(Done, Lost) => (Story.Ask(this.Name . "-wait", 1), this.Done := Done, this.Lost := Lost)
}
class Promise {
	static resolve(Value) => "already " . Value
}
class WebView2 {
	static CreateEnvironmentAsync(Options, Folder, Runtime, Loader) => (Story.Ask("create", 1, Options . "," . Folder . "," . Runtime . "," . Loader), Browser.Environment := Pending("environment"))
}
class Window {
	Hwnd := 77
	Destroy() => Story.Ask("destroy", 1)
}
class Browser {
	static Environment := 0, Controller := 0, Owner := 0
	__New() => this.Shown := true
	IsVisible {
		set => Story.Ask("visible", 1, Value)
	}
	Close() => Story.Ask("close", 1)
	static CreateCoreWebView2ControllerAsync(Hwnd) => (Story.Ask("controller", 1, Hwnd), Browser.Controller := Pending("controller"))
}
_WebView_SharedEnvironmentSettled(Which, Good, Value) => Story.Say("shared(" . Good . "," . Value . ")")
#Include ..\..\..\..\core\ui\engine\webview\browser_warmup.ahk

class Play {
	static begin() => Browser.Owner.Begin()
	static environment() => Browser.Owner.EnvironmentReady(Browser.Environment, Browser)
	static controller() => Browser.Owner.ControllerReady(Browser.Controller, Browser())
	static stop() => Browser.Owner.Stop()
	static retire() => Browser.Owner.Retire()
	static lost() => Browser.Owner.Failed("environment", Browser.Environment, "gone")
	static refused() => Browser.Owner.Failed("controller", Browser.Controller, Error("refused"))
	static stranger() => Browser.Owner.EnvironmentReady({}, Browser) . Browser.Owner.Failed("environment", {}, "x") . Browser.Owner.Failed("controller", {}, "x") . Browser.Owner.Failed("other", {}, "x")
	static late() => Browser.Owner.ControllerReady({}, Browser())
}
Steps(Names) {
	Clock.Now := 0, Clock.Cpu := 0, Browser.Environment := 0, Browser.Controller := 0, Text := ""
	Browser.Owner := WebViewBrowserWarmup(() => (Story.Ask("start", 1), Browser.Environment := Pending("environment")), (Environment, Hwnd) => Environment.CreateCoreWebView2ControllerAsync(Hwnd), () => (Story.Ask("host", 1), Window()))
	for Name in StrSplit(Names, " ") {
		try Answer := Play.%Name%()
		catch as Err
			Answer := "raised " . Err.Message
		Text .= Name . "=" . Answer . " ", Story.Say("/")
	}
	Owner := Browser.Owner
	return Text . "started " . Owner.Started . " stopped " . Owner.Stopped . " host " . IsObject(Owner.Host) . " waits " . IsObject(Owner.EnvironmentPromise) . IsObject(Owner.ControllerPromise) . Owner.ControllerAcquiring . " controller " . IsObject(Owner.Controller)
		. " spent " . Owner.MainThreadMs["begin"] . "," . Owner.MainThreadMs["environment"] . "," . Owner.MainThreadMs["controller"]
}
Story.Each("warm", Steps.Bind("begin environment controller stop"), , "^stage1$", ["raise"])
Story.Each("retired early", Steps.Bind("begin environment retire controller"), , "^(host|start|stage|environment|controller)", ["raise"])
for Step in ["host1", "start1", "stage1", "stage2", "controller1", "controller-wait1", "stage3", "visible1", "environment-wait1"]
	Story.One("stopped during " . Step, Steps.Bind("begin environment controller"), Map(Step, () => (Browser.Owner.Stop(), 1)))
for Names in ["begin begin", "stop begin", "begin stop environment", "begin environment stop controller", "begin environment stop refused", "begin lost", "begin environment refused", "begin stranger", "begin environment controller late", "stop stop", "begin environment controller retire retire"]
	Story.One(Names, Steps.Bind(Names))
Story.One("a late controller that does not close", Steps.Bind("begin environment stop controller stop"), Map("close1", Error("busy")))
Partial(Row) => WebViewBrowserWarmup(Row[1] ? Steps : 0, Row[2] ? Steps : 0, Row[3] ? Steps : 0)
for Row in [[0, 1, 1], [1, 0, 1], [1, 1, 0]]
	Story.One("factory " . A_Index . " missing", Partial.Bind(Row))

; The environment every page shares.
Shared(Env := 0, Creating := false, Promised := 0) {
	global _WebView_SharedEnv := Env, _WebView_SharedEnvCreating := Creating, _WebView_SharedEnvBootPromise := Promised, _WebView_SharedEnvBackground := false, WEBVIEW_SHARED_UDIR := "PROFILE"
	try Answer := _WebView_BeginSharedEnvironment("LOADER")
	catch as Err
		Answer := "raised " . Err.Message
	return (IsObject(Answer) ? Answer == Browser.Environment ? "its promise" : Answer : Answer) . " creating " . _WebView_SharedEnvCreating . " promise " . IsObject(_WebView_SharedEnvBootPromise) . " background " . _WebView_SharedEnvBackground
}
Story.Each("shared", Shared, , , ["raise"]), Story.One("shared already", () => Shared("env")), Story.One("shared under way", () => (Browser.Environment := {}, Shared(0, true, Browser.Environment))), Story.One("shared again too soon", () => Shared(0, true))
Story.One("shared settled", () => (Shared(), (Browser.Environment.Done)("env"), (Browser.Environment.Lost)("why"), "settled"))

; The one warm-up of a session, asked through the names the driver uses.
_VendorDir := "VENDOR"
Story.One("no page can open", WebView_BeginBrowserWarmup, Map("reason1", "no runtime"))
_WebView_SharedEnv := 0, _WebView_SharedEnvCreating := false, _WebView_SharedEnvRetired := false
Story.One("session", () => (Answer := WebView_BeginBrowserWarmup(), Browser.Owner := _WebView_BrowserWarmOwner(), Answer . Browser.Owner.EnvironmentReady(Browser.Environment, Browser)))
Story.One("session ended", () => WebView_StopBrowserWarmup() . " " . _WebView_SharedEnvRetired), Story.One("session after its end", WebView_BeginBrowserWarmup)
