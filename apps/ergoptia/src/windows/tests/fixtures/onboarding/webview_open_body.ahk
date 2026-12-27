; tests/fixtures/onboarding/webview_open_body.ahk

; Every way the opening of the wizard's window can go, over passive ports.
#Include %A_LineFile%\..\webview_ports.ahk

DirCreate(_SharedDir . "\ui")
DirCreate(_VendorDir . "\64bit")
FileAppend("inert", _VendorDir . "\64bit\WebView2Loader.dll")

; The wizard's row of the manifest, under an id only UTF-8 reads back.
_WVO_Manifest(Width := 1000, Height := 700) {
	global ONBOARDING_APP_ID
	static Row := "onboarding★"
	Path := _SharedDir . "\ui\apps.manifest.json"
	if FileExist(Path)
		FileDelete(Path)
	FileAppend('{"apps":{"' . Row . '":{"width":' . Width . ',"height":' . Height
		. ',"min_width":820,"min_height":300}}}', Path, "UTF-8-RAW")
	ONBOARDING_APP_ID .= "★"
}

_WVO_State(Label) {
	global _ob_gui, _OnbWeb_SessionEpoch, _OnbWeb_ResetDone, _OnbWeb_Ready, _OnbWeb_Queue, _OnbWeb_Controller
	global _OnbWeb_WebView, _OB_ALTGR_PASSTHROUGH
	_WVP_Say(Label . ": session=" . _OnbWeb_SessionEpoch . " retired=" . _OnbWeb_ResetDone . " ready=" . _OnbWeb_Ready
		. " queued=" . _OnbWeb_Queue.Length . " window=" . (_ob_gui ? _ob_gui.Title : "none")
		. " browser=" . (IsSet(_OnbWeb_Controller) || IsSet(_OnbWeb_WebView)) . " altgr=" . _OB_ALTGR_PASSTHROUGH)
}
_WVO_Open(Label) {
	try _WVO_State(Label . " opened=" . _Onboarding_TryWeb())
	catch as Failure
		_WVO_State(Label . " threw=" . Failure.Message)
}
_WVO_Raise(Why) {
	throw Error(Why)
}

; The whole opening after an earlier wizard, then its resize and its close.
_WVO_Whole() {
	global _ob_gui, _OnbWeb_ResetDone, _OnbWeb_Ready, _OnbWeb_Queue
	_WVO_State("at start")
	_WVO_Manifest()
	_OnbWeb_ResetDone := true, _OnbWeb_Ready := true, _OnbWeb_Queue := ["old();"]
	_WVO_Open("whole")
	_WVP_Say("steps nothing interrupts=" . _WVP.guards)
	Window := _ob_gui
	Window.Events["Size"].Call(Window, 0, 5, 5)
	_WVP_RunTimers()
	Window.Events["Close"].Call(Window)
	_WVO_State("closed")
	Window.Events["Size"].Call(Window, 0, 5, 5)
}

; A screen larger than the wizard leaves the manifest's own size; the same one
; twice as dense holds half as many points.
_WVO_Sizes() {
	_WVO_Manifest(640, 480)
	for Dpi in [A_ScreenDPI, A_ScreenDPI * 2] {
		Size := _OnbWeb_Geometry(Dpi)
		_WVP_Say(Size.w . "x" . Size.h . " at least " . Size.min_w . "x" . Size.min_h)
	}
}

_WVO_Refused() {
	global _ob_gui
	FileMove(_VendorDir . "\64bit\WebView2Loader.dll", _VendorDir . "\away.dll")
	_WVO_Open("no browser")
	FileMove(_VendorDir . "\away.dll", _VendorDir . "\64bit\WebView2Loader.dll")
	; The words Windows gives for a missing file differ; a missing row does not.
	FileAppend('{"apps":{}}', _SharedDir . "\ui\apps.manifest.json")
	_WVO_Open("no size")
	Other := _WVP_Window(), Other.Title := "already open"
	_ob_gui := Other
	_WVO_Open("second click")
	_ob_gui := 0
	; The other opening is under way, not yet shown, when this one is admitted.
	_WVP.on["critical"] := () => _ob_gui := Other
	_WVO_Open("same moment")
	_ob_gui := 0
	_WVO_Manifest()
	_WVP.on["window"] := () => _ob_gui := Other
	_WVO_Open("overtaken")
}

; The window closed, or its browser half retired, while the opening waits.
_WVO_Interrupted() {
	global _ob_gui
	_WVO_Manifest()
	Close := () => _OnbWeb_OnClose()
	Retire := () => _OnbWeb_Reset()
	for Moment in ["window", "show", "browser"]
		for Label, Act in Map("closed", Close, "retired", Retire) {
			_ob_gui := 0
			_WVP.on[Moment] := Act
			_WVO_Open(Moment . " " . Label)
		}
}

_WVO_Failing() {
	global _ob_gui
	_WVO_Manifest()
	_WVP.on["show"] := () => _WVO_Raise("no display")
	_WVO_Open("show fails")
	_WVP.on["browser"] := () => _WVO_Raise("no runtime")
	_WVO_Open("browser fails")
	_WVP.on["show"] := () => (_OnbWeb_OnClose(), _WVO_Raise("closed first"))
	_WVO_Open("closed then fails")
	_WVP.on["show"] := () => (_OnbWeb_Reset(), _WVO_Raise("retired first"))
	_WVO_Open("retired then fails")
}

_WVP_Run("_WVO_")
