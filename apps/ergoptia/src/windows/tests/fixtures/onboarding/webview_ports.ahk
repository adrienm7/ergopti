; tests/fixtures/onboarding/webview_ports.ahk

; Ports of the wizard's window for a private child: no window, browser, monitor
; or timer of the machine is reached. Each says what it was asked, and a hook
; of the same name lets a scenario act at that very moment, as a close, a pause
; or another opening does while a real call pumps messages.

#Include %A_LineFile%\..\..\..\..\core\text\engine\json.ahk

global _WVP := { on: Map(), timers: [], guards: 0, guarded: false, values: Map("base", TOML_Bool(false)), titles: Map("fr", "Configuration", "de", "", "en", "Setup") }
global ONBOARDING_CATALOGUE_DRIVER := "windows", ConfigurationFile := "C:\Now\config.toml"
global _SharedDir := A_ScriptDir . "\shared", _ImgDir := A_ScriptDir . "\images", _VendorDir := A_ScriptDir . "\vendor"
global _DefaultConfigDir := "C:\Default\", _ConfigDir := "C:\Now\", _AhkSubDir := "ahk\"
global _ob_gui := 0, _ob_locale := "fr", _OB_ALTGR_PASSTHROUGH := true

_WVP_Say(Text) => FileAppend(Text . "`n", "*", "UTF-8")
; Says one request, then lets the scenario act before the port answers.
_WVP_Did(Name, Detail := "") {
	_WVP_Say(Name . (Detail == "" ? "" : " " . Detail))
	_WVP_Meanwhile(Name)
}
_WVP_Meanwhile(Name) {
	if _WVP.on.Has(Name)
		_WVP.on.Delete(Name).Call()
}
; Runs what the bridge deferred, in order.
_WVP_RunTimers() {
	Due := _WVP.timers, _WVP.timers := []
	for Fn in Due
		Fn.Call()
}

SetTimer(Fn, Period) {
	_WVP.timers.Push(Fn)
	_WVP_Say("later " . Period)
}
Critical(Setting := "On") {
	_WVP.guarded := Setting != 0
	if Setting == 0
		return 0
	_WVP.guards += 1
	_WVP_Meanwhile("critical")
	return 0
}
TimingsGet(Section, Key) => Map("ui.webview_host_safety_flush_ms", 700, "ui.onboarding_gesture_done_ms", 300)[Section . "." . Key]
; A work area of 800 by 600 points, whatever the density.
MonitorGetPrimary() => 3
MonitorGetWorkArea(Monitor, &Left, &Top, &Right, &Bottom) {
	Px(Points) => Points * A_ScreenDPI // 96
	Left := Px(100), Top := Px(50), Right := Px(900), Bottom := Px(650)
}
SysGet(Metric) => Map(4, 20 * A_ScreenDPI // 96, 33, 8 * A_ScreenDPI // 96)[Metric]

class _WVP_Window {
	Hwnd := 7, MarginX := 12, MarginY := 12, Title := "", BackColor := "", Events := Map()
	__Enum(Count) => (&Control) => false
	Add(Kind, Options, Text) {
		_WVP_Say("control " . Kind . " <" . Options . "> <" . Text . ">")
		return { Hwnd: 9 }
	}
	OnEvent(Name, Fn) => this.Events[Name] := Fn
	Show(Options) => _WVP_Did("show", Options . " margins=" . this.MarginX . "," . this.MarginY . " dressed=" . (this.BackColor != ""))
	Destroy() => _WVP_Did("destroyed", this.Title)
}
Gui_Create(Options, Title) {
	Window := _WVP_Window()
	Window.Title := Title
	_WVP_Did("window", Options . " | " . Title)
	return Window
}
RegRead(Key, Name, Default) => Name == "pv" ? "140.0.0.0" : Default
Ui_MsgBox(Text, *) => _WVP_Did("told", Text)
t(Key) => Key
WMPresentWindow(Window) => _WVP_Say("presented " . Window.Title)

class _WVP_Subscription {
	; Its native call must not run where nothing can interrupt it.
	__Delete() => _WVP_Say("unsubscribed" . (_WVP.guarded ? " too early" : ""))
}
class _WVP_View {
	Settings := {}
	WebMessageReceived(Fn) {
		_WVP.message := Fn
		return _WVP_Subscription()
	}
	ExecuteScriptAsync(Js) {
		_WVP_Say("runs " . Js)
		return { onSettled: (this, Kept, Failed) => Kept.Call("null") }
	}
	SetVirtualHostNameToFolderMapping(Host, Folder, Access) => _WVP_Say("serves " . Host . " from " . Folder . " access=" . Access)
	AddScriptToExecuteOnDocumentCreated(Js) => _WVP_Say("seed " . Js)
	Navigate(Url) {
		Text := ""
		for Name, Value in this.Settings.OwnProps()
			Text .= Name . "=" . Value . " "
		_WVP_Say("settings " . Text . "tracked=" . _ReadingPrefsViews.Has(ObjPtr(this)))
		_WVP_Say("navigates " . RegExReplace(Url, "\d+$", "<tick>"))
	}
	__Delete() => _WVP_Say("view released")
}
class _WVP_Controller {
	CoreWebView2 := _WVP_View()
	Fill() => _WVP_Say("filled")
	Close() => _WVP_Did("controller closed")
}
class WebView2 {
	static create(Hwnd, Callback := 0, Environment := 0) {
		_WVP_Did("browser", "in " . Hwnd . " with " . Environment)
		return _WVP_Controller()
	}
}
WebView_SharedEnvironment(Loader) => Loader
WebView_TakeFocus(Controller) => _WVP_Say("focused")
WebView_FitToWindow(Controller) => _WVP_Say("refitted")

LoggerDebug(Tag, Text, Values*) => _WVP_Did("debug", Format(Text, Values*))
LoggerInfo(Tag, Text, Values*) => _WVP_Did("info", Format(Text, Values*))
LoggerWarn(Tag, Text, Values*) => _WVP_Did("warn", Format(Text, Values*))
LoggerError(Tag, Text, Values*) => _WVP_Did("error", Format(Text, Values*))
LoggerStart(Tag, Text, Values*) => _WVP_Did("start", Format(Text, Values*))
LoggerSuccess(Tag, Text, Values*) => _WVP_Did("success", RegExReplace(Format(Text, Values*), "cb=\d+", "cb=<tick>"))

_Onboarding_Translate(Code, Key) {
	_WVP_Meanwhile("translate")
	return Key == "onboarding.window_title" && _WVP.titles.Has(Code) ? _WVP.titles[Code] : Key
}
_Onboarding_ShowError(Key) => _WVP_Did("told", Key)

; What the page reads: a catalogue, the values of one configuration, two
; languages of which one has a file, a flag and an image.
global _WVP_CATALOGUE := Map("catalogue", 1)
class ConfigKey {
	static LAYOUT_ERGOPTI_BASE := "base", LAYOUT_EMULATED_LAYOUT := "emulated"
}
class ConfigLeaf {
	static READING_FONT := "reading_font", READING_SPACING := "reading_spacing"
}
class TOML_Bool {
	__New(Value) => this.Value := Value
}
OnboardingCatalogue() {
	_WVP_Did("catalogue")
	return _WVP_CATALOGUE
}
OnboardingReadCurrentValues(Index, Path) {
	_WVP_Did("reads", Path . " by " . (Index == _WVP_CATALOGUE ? "catalogue" : "nothing"))
	return _WVP.values
}
OnboardingValuesJson(Values) => "{" . Values.Count . " values}"
OnboardingAnswerRows(Index, Operations) => Operations is Array ? Operations : "the answers carry no operations"
OnboardingTapHoldKeys(Index, Operations) => Operations is Array ? ["caps"] : "the answers carry no operations"
_OnboardingIsBoolean(Value) => (Value is Integer) && (Value == 0 || Value == 1)
_I18nSortedLocales() => [{ Code: "fr", Name: "Français" }, { Code: "de", Name: "Deutsch" }]
I18nFillProductNames(Text) => StrReplace(Text, "{@app}", "Wizard")
ImportDetection_PayloadJson() => "[found]"
KL_MetricsDirFor(Folder) => Folder . "metrics"
KS_ResolveKeyboardLayout() => 0x40C
ManifestFindEntryByPath(Path) => Map("enum_values", ["normal", "wide"], "default", "normal")
MagicKeyLayoutDefaultFor(Emulated, Layout) => (Emulated ? "emulated" : "native") . "-" . Layout
WindowTitle(Title) => "App - " . Title

; Runs the scenario the command line names. An error no scenario expects ends
; the child with its reason instead of a waiting dialog.
_WVP_Run(Prefix) {
	try %Prefix . A_Args[1]%()
	catch Any as Failure
		_WVP_Say("threw " . Failure.Message . " at " . Failure.Line)
	; Objects released at exit would still speak.
	DllCall("ExitProcess", "UInt", 0)
}
