; onboarding/ui/webview.ahk

; ==============================================================================
; MODULE: Onboarding / WebView2 Host
; DESCRIPTION:
; Renders the first-run wizard with an embedded WebView2 control that loads the
; cross-driver frontend at common/ui/onboarding/ — the SAME HTML/JS/CSS the
; macOS and Linux drivers use. It is the only renderer: without WebView2 the
; wizard cannot be shown, and the entry points say so instead of asking fewer
; questions in a second, native wizard.
;
; FEATURES & RATIONALE:
; 1. Shared UX: one onboarding frontend for every driver — fixing a wording or
;    a page there updates them all. The bridge mirrors the proven
;    model_browser WebView2 host (infra/webview_utils + vendor/WebView2).
; 2. Manifest answers: the page answers with manifest paths and values from
;    the generated catalogue; onboarding/ui/answers.ahk validates them and
;    _Onboarding_Commit writes them in one transaction before a single Reload.
; 3. Re-runs start from the configuration in force, and from the chosen
;    folder's configuration when the user picks another one.
; 4. Blocking contract preserved: the host sets the shared _ob_gui sentinel so
;    Onboarding_Run's "park until the wizard resolves" loop works unchanged.
;
; Functions/globals are hoisted; #Include'd from onboarding/ui/init.ahk.
; ==============================================================================

#Include %A_LineFile%\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\core\ui\engine\webview\reading_preferences.ahk

; The wizard's id in common/ui/apps.manifest.json, which sizes it.
global ONBOARDING_APP_ID := "onboarding"

; Virtual host names mapped to local folders so the wizard loads from a stable
; origin (https://<host>/…) instead of an opaque file:// origin. Chromium treats
; every file:// document as a UNIQUE security origin, which logs "unsafe attempt
; to load URL" warnings AND made the chrome.webview JS->AHK channel silently drop
; every message (the host never received "ready"/previewLocale/finish). Mapping to
; a virtual host gives the page a normal web origin where postMessage and
; same-origin resource loading both behave — Microsoft's recommended pattern for
; packaged local web UI. Mappings are per-CoreWebView2 instance, so this does not
; affect the model_browser host that shares the same environment.
global ONBOARDING_VHOST        := "ergopti.onboarding"   ; -> _SharedDir\ui\onboarding
global ONBOARDING_VHOST_ASSETS := "ergopti.assets"       ; -> _ImgDir (language flags)
; COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_ALLOW — let the page load these mapped
; resources, including cross-origin from the assets host.
global WEBVIEW_HOST_ACCESS_ALLOW := 1

; WebView2 host state. The host stores its Gui in the shared _ob_gui sentinel,
; which the Onboarding_Run loop parks on.
global _OnbWeb_Controller := unset
global _OnbWeb_WebView    := unset
global _OnbWeb_Ready       := false
global _OnbWeb_Queue       := []
; Subscription handle returned by WebView2.WebMessageReceived(). The thqby
; binding ties the event subscription to this object's LIFETIME: when it is
; garbage-collected its __Delete calls remove_WebMessageReceived(token),
; silently unsubscribing the handler. It MUST be kept alive in a persistent
; global for the JS->AHK channel to keep delivering messages.
global _OnbWeb_MsgSub      := unset
; True once _OnbWeb_Reset() has torn the controller down. _OnbWeb_Reset is
; reachable from BOTH _OnbWeb_Finish (JS "finish" -> _Onboarding_Commit ->
; Reload, which restarts the whole process and can itself surface the Gui's
; native Close event for _ob_gui) and _OnbWeb_OnClose (X / Alt+F4) — so the
; SAME teardown can run twice. A second pass's `_OnbWeb_MsgSub := unset` calls
; remove_WebMessageReceived via ComCall against a CoreWebView2 pointer already
; invalidated by the first pass's Controller.Close(): a genuine SEH access
; violation no AHK try/catch can intercept (see personal_toml_editor_webview.ahk
; _HsEdWeb_ResetDone for the crash this mirrors). The flag makes the second
; call a true no-op before that ComCall is ever reached.
global _OnbWeb_ResetDone   := false
; Each host controller gets a distinct epoch. Completion callbacks from an
; elevated background job must never publish into a newer WebView2 session.
global _OnbWeb_SessionEpoch := 0




; ==============================================================
; =========================================
; ======= 1/ Availability + launch ========
; =========================================
; ==============================================================

; The wizard's size from common/ui/apps.manifest.json, as every driver reads
; it, bounded by the primary monitor's work area so the footer buttons stay on
; screen: the page scrolls its content instead.
; @returns {Object} { w, h, min_w, min_h } in DPI-independent pixels.
_OnbWeb_Geometry() {
	global _SharedDir, ONBOARDING_APP_ID
	Apps := JsonParse(FileRead(_SharedDir . "\ui\apps.manifest.json", "UTF-8"))["apps"]
	Entry := Apps[ONBOARDING_APP_ID]
	MonitorGetWorkArea(MonitorGetPrimary(), &Left, &Top, &Right, &Bottom)
	Scale := A_ScreenDPI / 96
	W := Min(Entry["width"], Floor((Right - Left) / Scale))
	H := Min(Entry["height"], Floor((Bottom - Top - SysGet(4) - 2 * SysGet(33)) / Scale))
	return { w: W, h: H, min_w: Min(Entry["min_width"], W), min_h: Min(Entry["min_height"], H) }
}

; Attempts to show the wizard in a WebView2 window. Returns true on success,
; false when it cannot be shown (the caller tells the user). Sets the shared
; _ob_gui sentinel so the Onboarding_Run park-loop and the standard close
; handling apply.
_Onboarding_TryWeb() {
	global _OnbWeb_Controller, _OnbWeb_WebView, _OnbWeb_Ready, _OnbWeb_Queue
	global _OnbWeb_ResetDone, _OnbWeb_SessionEpoch
	global _ob_gui, _ob_locale, _VendorDir, _SharedDir

	; The wizard has no native form: without WebView2 the user is told how to
	; recover instead of seeing nothing (maintainer decision 2026-11-21).
	if !WebView_RequireAvailable("onboarding wizard")
		return false
	; Singleton — bring the existing wizard window to the front instead of
	; opening a second one. Every sibling WebView2 host (paths_editor,
	; personal_info_editor, prompt_editor, hotstrings_config_window) has this
	; guard; without it here, a second tray-menu click while the wizard is open
	; silently overwrites the shared _ob_gui sentinel below with a NEW window,
	; orphaning the first one — and on close, _OnbWeb_OnClose always reads
	; whichever Gui _ob_gui currently points to, so it tears down the SECOND
	; (live) window instead of the orphaned first one.
	if (_ob_gui != 0) {
		WMPresentWindow(_ob_gui)
		return true
	}
	; A duplicate request must leave the live session's callbacks and teardown
	; owner untouched. Allocate a fresh epoch only when constructing a new host.
	PreviousCritical := Critical("On")
	try {
		if _ob_gui != 0
			return true
		_OnbWeb_SessionEpoch += 1
		SessionEpoch := _OnbWeb_SessionEpoch
		_OnbWeb_ResetDone := false
		_OnbWeb_Ready := false
		SavedQueue := _OnbWeb_Queue
		_OnbWeb_Queue := []
	} finally Critical(PreviousCritical)

	try LoggerStart("Onboarding", "Launching wizard via WebView2 (shared frontend)…")

	try Geo := _OnbWeb_Geometry()
	catch as Err {
		try LoggerError("Onboarding", "The wizard cannot be sized from apps.manifest.json: {1}.", Err.Message)
		return false
	}
	; The title follows the wizard's language, as the page's own title does.
	g := Gui_Create("+Resize +MinSize" . Geo.min_w . "x" . Geo.min_h, _Onboarding_Translate(_ob_locale, "onboarding.window_title"))
	WebView_DressWindow(g)
	g.MarginX   := 0
	g.MarginY   := 0
	Placeholder := g.Add("Text", "x0 y0 w" . Geo.w . " h" . Geo.h, "")
	g.OnEvent("Close",  _OnbWeb_SessionCall.Bind(SessionEpoch, _OnbWeb_OnClose))
	g.OnEvent("Size",   _OnbWeb_SessionCall.Bind(SessionEpoch, _OnbWeb_OnResize))

	; Show the window BEFORE creating the WebView2 controller and calling Fill().
	; Creating + Fill()-ing against a still-hidden window sizes the control to a
	; zero/placeholder client rect, so it paints the empty gray default and never
	; lays out the navigated page — the model_browser host shows first for exactly
	; this reason.
	; Native Show can deliver Close before returning. Its real host must already
	; be owned, and an old constructor must never publish over a replacement.
	Published := false
	PreviousCritical := Critical("On")
	try {
		if _OnbWeb_SessionCurrent(SessionEpoch) && _ob_gui == 0 {
			_ob_gui := g
			Published := true
		}
	} finally Critical(PreviousCritical)
	if !Published {
		try g.Destroy()
		return false
	}
	try g.Show("w" . Geo.w . " h" . Geo.h . " Center")
	catch as Err {
		if !_OnbWeb_SessionCurrent(SessionEpoch) || _ob_gui != g
			return false
		SavedGui := _OnbWeb_Reset(g, SessionEpoch)
		try {
			if SavedGui
				SavedGui.Destroy()
		}
		throw Err
	}
	if !_OnbWeb_SessionCurrent(SessionEpoch) || _ob_gui != g
		return false

	loader := _VendorDir . "\64bit\WebView2Loader.dll"
	try {
		CreatedController := WebView2.create(Placeholder.Hwnd, , WebView_SharedEnvironment(loader))
	} catch as Err {
		try LoggerError("Onboarding", "WebView2 create failed: {1} — the wizard cannot be shown.", Err.Message)
		SavedGui := _OnbWeb_Reset(g, SessionEpoch)
		try {
			if SavedGui
				SavedGui.Destroy()
		}
		return false
	}
	; SDK creation pumps messages: a close or reopen can supersede this window.
	if !_OnbWeb_SessionCurrent(SessionEpoch) || _ob_gui != g {
		CreatedController.Close()
		LoggerInfo("Onboarding", "Wizard opening cancelled after its window was closed or replaced.")
		return false
	}
	_OnbWeb_Controller := CreatedController
	_OnbWeb_WebView := CreatedController.CoreWebView2
	; This controller/webview pair is fresh — re-arm the Reset() guard so this
	; session's close actually tears it down instead of short-circuiting on a
	; flag left behind by an earlier _OnbWeb_Reset() call.

	; Harden the surface — no devtools, context menu, status bar, accelerators.
	try {
		s := _OnbWeb_WebView.Settings
		s.AreDevToolsEnabled               := false
		s.AreDefaultContextMenusEnabled    := false
		s.IsStatusBarEnabled               := false
		s.AreBrowserAcceleratorKeysEnabled := false
		s.IsSwipeNavigationEnabled         := false
	}

	; JS -> AHK bridge. Store the subscription handle in a persistent global —
	; discarding it lets the binding GC it and silently unsubscribe the handler.
	global _OnbWeb_MsgSub := _OnbWeb_WebView.WebMessageReceived(_OnbWeb_OnWebMessage.Bind(SessionEpoch))

	; Map virtual hosts BEFORE navigating so the document and every relative
	; asset resolve through a real origin (see ONBOARDING_VHOST comment for why
	; file:// is avoided). The frontend folder serves index.html/script.js/style.css;
	; the image folder serves the flag PNGs injected as absolute URLs.
	; Map the SHARED-UI parent folder (not just onboarding/) so relative paths
	; like ../host_bridge.js resolve correctly inside the mapped origin. WebView2
	; blocks any path that escapes the VHOST root — mapping the parent keeps
	; every shared ui/ asset reachable without duplicating host_bridge.js.
	try _OnbWeb_WebView.SetVirtualHostNameToFolderMapping(ONBOARDING_VHOST, _SharedDir . "\ui", WEBVIEW_HOST_ACCESS_ALLOW)
	try _OnbWeb_WebView.SetVirtualHostNameToFolderMapping(ONBOARDING_VHOST_ASSETS, _ImgDir, WEBVIEW_HOST_ACCESS_ALLOW)

	ReadingPrefs_Track(_OnbWeb_WebView)
	_OnbWeb_WebView.AddScriptToExecuteOnDocumentCreated(_OnbWeb_SeedScript(_ob_locale))
	try _OnbWeb_WebView.Navigate(_OnbWeb_HtmlUrl())
	try _OnbWeb_Controller.Fill()
	WebView_TakeFocus(_OnbWeb_Controller)

	try LoggerSuccess("Onboarding", "Wizard shown via WebView2 — rendering shared frontend at {1}.", _OnbWeb_HtmlUrl())

	; Safety: if the page never posts "ready" (rare), flush the queue anyway so
	; the wizard is not left blank.
	SetTimer(_OnbWeb_SessionCall.Bind(SessionEpoch, _OnbWeb_SafetyFlush, SessionEpoch), -TimingsGet("ui", "webview_host_safety_flush_ms"))
	return true
}






; ====================================
; ====================================
; ======= 2/ JS <-> AHK bridge =======
; ====================================
; ====================================

; Receives messages from the page. The frontend JSON-encodes every payload for
; the WebView2 (chrome.webview) channel, so each message is an object with an
; "action" field. Handled actions: ready, previewLocale, setReadingPreference,
; localeSelected, pickConfigDir, resolveMetricsPath, loadExistingConfig,
; registerGesturesAuto, registerGesturesManual, finish.
_OnbWeb_OnWebMessage(SessionEpoch, Handler, Args) {
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return
	try Msg := Args.TryGetWebMessageAsString()
	if !IsSet(Msg)
		return
	try Payload := JsonParse(Msg)
	if (!IsSet(Payload) || !(Payload is Map) || !_OnbWeb_SessionCurrent(SessionEpoch))
		return

	Action := Payload.Has("action") ? Payload["action"] : ""
	; WebMessageReceived is a COM callback: it bypasses native Suspend, which only
	; disarms hotkeys. Without this a paused driver still lets a page click write
	; config, re-register hotstrings or launch an elevated install.
	; Page-lifecycle signals are deliberately NOT gated — dropping `ready` strands
	; the SafetyFlush and leaves the page permanently un-initialised.
	if (A_IsSuspended && Action != "ready") {
		NotifyPausedRefusal("An onboarding page action")
		return
	}
	if (Action == "ready") {
		_OnbWeb_FlushQueue(SessionEpoch)
		; Reading the configuration and the catalogue, and closing the window when
		; they cannot be read, must not run on the WebMessageReceived stack.
		SetTimer(_OnbWeb_SessionCall.Bind(SessionEpoch, _OnbWeb_InjectInitData, SessionEpoch), -1)
	} else if (Action == "previewLocale") {
		_OnbWeb_PreviewLocale(Payload.Has("locale") ? Payload["locale"] : "", SessionEpoch)
	} else if (Action == "setReadingPreference") {
		_OnbWeb_SetReadingPreference(Payload.Get("name", ""), Payload.Get("value", ""))
	} else if (Action == "localeSelected") {
		global _ob_locale
		Locale := Payload.Get("locale", "")
		if _OnbWeb_LocaleShipped(Locale) && _OnbWeb_SessionCurrent(SessionEpoch)
			_ob_locale := Locale
	} else if (Action == "pickConfigDir") {
		_OnbWeb_PickConfigDir(Payload.Has("current") ? Payload["current"] : "")
	} else if (Action == "resolveMetricsPath") {
		if (!Payload.Has("request") || !(Payload["request"] is Number)) {
			try LoggerError("Onboarding", "resolveMetricsPath refused: request number missing.")
			return
		}
		_OnbWeb_ResolveMetricsPath(Payload.Has("config_dir") ? Payload["config_dir"] : "", Payload["request"], SessionEpoch)
	} else if (Action == "loadExistingConfig") {
		; The request number lets the page drop a reply for a folder it left.
		if (!Payload.Has("request") || !(Payload["request"] is Integer)) {
			try LoggerError("Onboarding", "loadExistingConfig refused: request number missing.")
			return
		}
		SetTimer(_OnbWeb_SessionCall.Bind(SessionEpoch, _OnbWeb_LoadExistingConfig,
			Payload.Get("config_dir", ""), Payload["request"], SessionEpoch), -1)
	} else if (Action == "registerGesturesAuto") {
		; Defer out of the COM callback: launching the elevated worker shows the
		; UAC prompt, which must not run inside WebMessageReceived.
		SetTimer(_OnbWeb_SessionCall.Bind(SessionEpoch, _OnbWeb_RegisterGesturesAuto, SessionEpoch), -1)
	} else if (Action == "registerGesturesManual") {
		SetTimer(_OnbWeb_SessionCall.Bind(SessionEpoch, _OnbWeb_RegisterGesturesManual, SessionEpoch), -1)
	} else if (Action == "finish") {
		if !Payload.Has("answers") || !(Payload["answers"] is Map)
			return
		Answers := Payload["answers"]
		SetTimer(_OnbWeb_SessionCall.Bind(SessionEpoch, _OnbWeb_Finish, Answers, SessionEpoch), -1)
	}
}

; Evaluates JS in the page, queuing until the page signals "ready".
_OnbWeb_Eval(Js, SessionEpoch := unset) {
	global _OnbWeb_WebView, _OnbWeb_Ready, _OnbWeb_Queue, _OnbWeb_SessionEpoch
	; A read or COM call can pump Close/reopen before returning. Admission and
	; queue/timer publication share one short critical owner check.
	PreviousCritical := Critical("On")
	try {
		Epoch := IsSet(SessionEpoch) ? SessionEpoch : _OnbWeb_SessionEpoch
		if !_OnbWeb_SessionCurrent(Epoch)
			return false
		if (_OnbWeb_Ready && IsSet(_OnbWeb_WebView)) {
			; Native script completion is observed off the COM callback stack.
			SetTimer(_OnbWeb_RunScript.Bind(Epoch, Js), -1)
		} else {
			_OnbWeb_Queue.Push(Js)
			if (_OnbWeb_Queue.Length > 50)
				_OnbWeb_Queue.RemoveAt(1)
		}
		return true
	} finally Critical(PreviousCritical)
}

; Executes a queued script on a fresh call stack (scheduled by _OnbWeb_Eval via a
; -1 timer). Uses ExecuteScriptAsync FIRE-AND-FORGET (no .await()): the convenience
; ExecuteScript() is ExecuteScriptAsync().await(), and that .await() spins a nested
; message loop waiting for the script result. Under live message traffic (e.g. the
; 135 KB locale-string injection on every language switch) that nested loop can
; fail to complete and wedge the AHK thread — the channel then stops delivering.
; The shared observer consumes native completion without waiting for its value.
_OnbWeb_RunScript(SessionEpoch, Js) {
	global _OnbWeb_WebView
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return
	if !IsSet(_OnbWeb_WebView)
		return
	WebView_RunScriptAsync(_OnbWeb_WebView, Js, "Onboarding")
}

_OnbWeb_FlushQueue(SessionEpoch := unset) {
	global _OnbWeb_Ready, _OnbWeb_Queue, _OnbWeb_WebView, _OnbWeb_SessionEpoch
	PreviousCritical := Critical("On")
	try {
		Epoch := IsSet(SessionEpoch) ? SessionEpoch : _OnbWeb_SessionEpoch
		if !_OnbWeb_SessionCurrent(Epoch)
			return false
		_OnbWeb_Ready := true
		for _, Js in _OnbWeb_Queue {
			if IsSet(_OnbWeb_WebView)
				SetTimer(_OnbWeb_RunScript.Bind(Epoch, Js), -1)
		}
		_OnbWeb_Queue := []
		return true
	} finally Critical(PreviousCritical)
}

_OnbWeb_SafetyFlush(SessionEpoch := unset) {
	global _OnbWeb_Ready, _OnbWeb_SessionEpoch
	if !IsSet(SessionEpoch)
		SessionEpoch := _OnbWeb_SessionEpoch
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	if (!_OnbWeb_Ready) {
		try LoggerWarn("Onboarding", "Page did not signal ready within timeout — SafetyFlush injecting initData.")
		if _OnbWeb_FlushQueue(SessionEpoch)
			_OnbWeb_SessionCall(SessionEpoch, _OnbWeb_InjectInitData, SessionEpoch)
	}
}

_OnbWeb_SessionCurrent(SessionEpoch) {
	global _OnbWeb_SessionEpoch
	return SessionEpoch == _OnbWeb_SessionEpoch
}

_OnbWeb_SessionCall(SessionEpoch, Callback, Params*) {
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	Callback(Params*)
	return true
}




; ==============================================================
; =====================================
; ======= 3/ Message handlers =========
; =====================================
; ==============================================================

; Builds and injects window.initData(...): the platform whose catalogue pages
; the page shows, the host's capabilities, the wizard's locale and the sorted locale list, the OS-default
; and current configuration folders, the values the configuration in force
; holds for every wizard path, the system-layout hint, the metrics store and
; the strings of the current locale. A configuration that cannot be read never
; opens neutral pages: committing them would overwrite answers the user gave.
_OnbWeb_InjectInitData(SessionEpoch := unset, ReadFn := OnboardingReadCurrentValues, FailFn := _OnbWeb_OpenFailed,
		StringsFn := _OnbWeb_LocaleStringsJson) {
	global _ob_locale, _DefaultConfigDir, ConfigurationFile, ONBOARDING_CATALOGUE_DRIVER
	global _OnbWeb_SessionEpoch
	if !IsSet(SessionEpoch)
		SessionEpoch := _OnbWeb_SessionEpoch
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	try Index := OnboardingCatalogue()
	catch as Err {
		FailFn.Call("the onboarding catalogue is unavailable: " . Err.Message, SessionEpoch)
		return
	}
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	Values := ReadFn.Call(Index, ConfigurationFile)
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	if !(Values is Map) {
		FailFn.Call(Values, SessionEpoch)
		return
	}
	ConfigDir := _OnbWeb_CustomConfigDir()
	js := "window.initData({"
		. "platform:" . _OnbWeb_JsStr(ONBOARDING_CATALOGUE_DRIVER)
		; This host registers gestures with the system (registerGesturesAuto/Manual).
		. ",capabilities:{gesture_registration:true}"
		. ",locale:" . _OnbWeb_JsStr(_ob_locale)
		. ",locales:" . _OnbWeb_LocalesJson()
		. ",default_config_dir:" . _OnbWeb_JsStr(_DefaultConfigDir)
		. ",empty_config_dir:" . _OnbWeb_JsStr(_Onboarding_ConfigDirFor(""))
		. ",config_dir:" . _OnbWeb_JsStr(ConfigDir)
		. ",current:" . OnboardingValuesJson(Values)
		; The magic key the page proposes when no configuration names one: the
		; layout default the driver applies to an absent trigger_char.
		. ",magic_key_default:" . _OnbWeb_JsStr(_OnbWeb_MagicKeyDefault(Values))
		; The page fills the metrics consent warning with this path; later folder
		; changes arrive through resolveMetricsPath -> window.setMetricsPath.
		. ",metrics_path:" . _OnbWeb_JsStr(_Onboarding_MetricsPathFor(ConfigDir))
		; The tools the import step names: existence checks only.
		. ",import_detected:" . ImportDetection_PayloadJson()
		. ",strings:" . StringsFn.Call(_ob_locale)
		. "})"
	return _OnbWeb_Eval(js, SessionEpoch)
}

; Tells the user the wizard cannot start, then closes it. On a first run the
; park-loop then exits: the driver cannot run on a configuration nobody chose.
; @param Detail string Why, for the log.
_OnbWeb_OpenFailed(Detail, SessionEpoch, ShowErrorFn := _Onboarding_ShowError) {
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	try LoggerError("Onboarding", "The wizard cannot start: {1}.", Detail)
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	ShowErrorFn.Call("onboarding.error.open_failed")
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	_OnbWeb_OnClose()
	return true
}

; The reader's font or spacing, picked beside the languages: saved as the
; Configuration menu saves it, which pushes it to every open window, this one
; included (ReadingPrefs_Set).
; @param Name {Any} The page's name of the choice (`font`, `spacing`).
; @param Value {Any} The chosen value.
; @returns {Boolean} Whether the choice was saved.
_OnbWeb_SetReadingPreference(Name, Value, SetFn := ReadingPrefs_Set) {
	for Key, PageName in ReadingPrefs_Names()
		if (PageName == Name)
			return SetFn.Call(Key, Value)
	LoggerWarn("Onboarding", "setReadingPreference refused: '{1}' is not a reading choice.", Name)
	return false
}

; Loads the strings for a previewed locale and pushes them as an envelope so
; the frontend can discard stale rapid-switch replies.
_OnbWeb_PreviewLocale(Code, SessionEpoch := unset, StringsFn := _OnbWeb_LocaleStringsJson) {
	global _ob_gui, _OnbWeb_SessionEpoch
	if !IsSet(SessionEpoch)
		SessionEpoch := _OnbWeb_SessionEpoch
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	if !_OnbWeb_LocaleShipped(Code)
		return
	Window := _ob_gui
	js := "window.applyStrings({locale:" . _OnbWeb_JsStr(Code)
		. ",strings:" . StringsFn.Call(Code) . "})"
	try LoggerDebug("Onboarding", "Previewing locale '{1}'.", Code)
	if !_OnbWeb_Eval(js, SessionEpoch)
		return false
	; Sync the host window caption too: a WebView2 page's document.title does NOT
	; propagate to the AHK Gui title bar, so the previewed locale's title is set
	; here directly. _Onboarding_Translate resolves the key without disturbing the
	; running script's active locale (it returns the key itself on failure).
	title := _Onboarding_Translate(Code, "onboarding.window_title")
	if (_OnbWeb_SessionCurrent(SessionEpoch) && title != ""
		&& title != "onboarding.window_title" && IsObject(Window))
		try Window.Title := WindowTitle(title)
}

; Opens the native folder picker and feeds the chosen path back to the page.
; A cancelled dialog leaves the input untouched.
_OnbWeb_PickConfigDir(Current, PickFn := Ui_DirSelect, EvalFn := _OnbWeb_Eval) {
	global _OnbWeb_SessionEpoch
	if A_IsSuspended
		return false
	SessionEpoch := _OnbWeb_SessionEpoch
	chosen := ""
	try chosen := PickFn.Call("*" . Current, 3, t("dialog.config_folder.title"), t("dialog.config_folder.window_title"), 0)
	catch as PickerError {
		LoggerError("Onboarding", "Native configuration-folder selection failed: {1}", PickerError.Message)
		return
	}
	; The wizard may have closed or reopened while the native picker pumped.
	if (chosen == "" || A_IsSuspended || !_OnbWeb_SessionCurrent(SessionEpoch))
		return false
	EvalFn.Call("window.setConfigDir(" . _OnbWeb_JsStr(chosen) . ")")
}

; Answers the page with the metrics store of the folder confirmed on the config
; step, so the metrics consent warning names where keystrokes will really go.
; The request number is echoed so the page drops replies for a stale folder.
_OnbWeb_ResolveMetricsPath(Dir, Request, SessionEpoch := unset, BuildFn := _OnbWeb_MetricsPathJs) {
	global _OnbWeb_SessionEpoch
	if !IsSet(SessionEpoch)
		SessionEpoch := _OnbWeb_SessionEpoch
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	return _OnbWeb_Eval(BuildFn.Call(Dir, Request), SessionEpoch)
}

; Builds the window.setMetricsPath(...) call; split out so it is testable
; without a live WebView2.
; @param Dir string Wizard field value.
; @param Request number Page request number.
; @return string JavaScript source.
_OnbWeb_MetricsPathJs(Dir, Request) {
	return "window.setMetricsPath({request:" . Request
		. ",path:" . _OnbWeb_JsStr(_Onboarding_MetricsPathFor(Dir)) . "})"
}

; Answers the page with the configuration of the folder chosen on the config
; page: its values when it holds a config.toml, none when it does not. The
; request number is echoed so the page drops a reply for a folder it left.
; @param Dir string Wizard field value; "" is the OS default.
; @param Request Integer Page request number.
; @returns {Boolean} Whether the values were sent.
_OnbWeb_LoadExistingConfig(Dir, Request, SessionEpoch := unset, ReadFn := OnboardingReadCurrentValues) {
	global _AhkSubDir, _OnbWeb_SessionEpoch
	if !IsSet(SessionEpoch)
		SessionEpoch := _OnbWeb_SessionEpoch
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	Folder := (Dir is String) ? ConfigTransitionNormalizeConfigDir(_Onboarding_ConfigDirFor(Dir)) : false
	if !(Folder is String) {
		try LoggerError("Onboarding", "loadExistingConfig refused: the folder is not a valid absolute path.")
		return false
	}
	try Index := OnboardingCatalogue()
	catch as Err {
		try LoggerError("Onboarding", "loadExistingConfig refused: {1}.", Err.Message)
		return false
	}
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	Values := ReadFn.Call(Index, Folder . _AhkSubDir . "config.toml")
	if !(Values is Map)
		return false
	return _OnbWeb_Eval("window.applyCurrentValues({request:" . Request
		. ",values:" . OnboardingValuesJson(Values) . "})", SessionEpoch)
}

; Validates the page's finish payload before anything changes.
; @param Answers any The payload's "answers" value.
; @returns {Map|String} "locale", "config_dir", "rows", "tap_hold_keys", "import_now"
;   and "widgets_now", or why it was refused.
_OnbWeb_FinishPlan(Answers) {
	if !(Answers is Map)
		return "the answers are not an object"
	Locale := Answers.Get("locale", "")
	if !_OnbWeb_LocaleShipped(Locale)
		return "the language is not a shipped locale"
	ConfigDir := Answers.Get("config_dir", "")
	if !(ConfigDir is String)
		return "the configuration folder is not text"
	try Index := OnboardingCatalogue()
	catch as Err
		return "the onboarding catalogue is unavailable: " . Err.Message
	Rows := OnboardingAnswerRows(Index, Answers.Get("operations", ""))
	if !(Rows is Array)
		return Rows
	TapHoldKeys := OnboardingTapHoldKeys(Index, Answers.Get("operations", ""))
	if !(TapHoldKeys is Array)
		return TapHoldKeys
	ImportNow := Answers.Get("import_now", "")
	if !_OnboardingIsBoolean(ImportNow)
		return "the import answer is not true or false"
	WidgetsNow := Answers.Get("widgets_now", "")
	if !_OnboardingIsBoolean(WidgetsNow)
		return "the widgets answer is not true or false"
	return Map("locale", Locale, "config_dir", ConfigDir, "rows", Rows,
		"tap_hold_keys", TapHoldKeys, "import_now", ImportNow, "widgets_now", WidgetsNow)
}

; Commits the validated answers through _Onboarding_Commit (config.toml, the
; imported tap-hold keys' tap_hold.toml and, when the folder moves, paths.toml
; in one transaction, then Reload). A refused payload writes nothing and leaves
; the wizard open.
; @param Answers any The payload's "answers" value.
; @returns {Boolean}
_OnbWeb_Finish(Answers, SessionEpoch := unset) {
	global _ob_locale, _OB_ALTGR_PASSTHROUGH, _OnbWeb_SessionEpoch
	if !IsSet(SessionEpoch)
		SessionEpoch := _OnbWeb_SessionEpoch
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	if A_IsSuspended
		return false
	if !(Answers is Map)
		return false
	Plan := _OnbWeb_FinishPlan(Answers)
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	if !(Plan is Map) {
		try LoggerError("Onboarding", "Finish refused: {1}.", Plan)
		if _OnbWeb_SessionCurrent(SessionEpoch)
			_Onboarding_ShowError("onboarding.error.invalid_answers")
		return false
	}
	try LoggerInfo("Onboarding", "Committing {1} wizard answer row(s) and {2} tap-hold key(s).",
		Plan["rows"].Length, Plan["tap_hold_keys"].Length)
	if !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	_ob_locale := Plan["locale"]
	_OB_ALTGR_PASSTHROUGH := false

	; Do not tear the wizard down until persistence succeeds. Otherwise a failed
	; path/config write would discard the user's answers and leave no retry UI.
	; Close the WebView2 controller only from the accepted reload hand-off. The
	; config/path owners remain held until that callback, and a refused reload
	; leaves this retry surface intact.
	TapHoldKeys := Plan["tap_hold_keys"]
	Commit := () => _Onboarding_Commit(Plan["locale"], Plan["config_dir"], Plan["rows"], TapHoldKeys, _OnbWeb_Reset)
	return OnboardingImportRequest_AroundCommit(Plan["import_now"],
		() => OnboardingWidgetsRequest_AroundCommit(Plan["widgets_now"], Commit))
}

; Starts the elevated touchpad-gesture configuration (registry value set + PnP
; cycle, onboarding/ui/gesture_registration.ahk) and pushes a green/red result
; back to the page via window.setGestureRegisterStatus once the worker publishes
; it. Scheduled out of the WebMessageReceived callback because the launch shows
; the UAC prompt.
_OnbWeb_RegisterGesturesAuto(SessionEpoch := unset) {
	global _OnbWeb_SessionEpoch
	if !IsSet(SessionEpoch)
		SessionEpoch := _OnbWeb_SessionEpoch
	if A_IsSuspended || !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	if !_Onboarding_StartGestureAuto(_OnbWeb_GestureAutoDone.Bind(SessionEpoch))
		_OnbWeb_Eval("window.setGestureRegisterStatus(false)", SessionEpoch)
}

_OnbWeb_GestureAutoDone(SessionEpoch, ok) {
	global _OnbWeb_SessionEpoch
	if (SessionEpoch != _OnbWeb_SessionEpoch) {
		try LoggerWarn("Onboarding", "Dropping stale gesture auto-config completion (epoch={1}).", SessionEpoch)
		return
	}
	if A_IsSuspended {
		SetTimer(_OnbWeb_GestureAutoDone.Bind(SessionEpoch, ok), -TimingsGet("ui", "onboarding_gesture_done_ms"))
		return
	}
	try LoggerInfo("Onboarding", "Gesture auto-configuration completed (ok={1}).", ok ? "true" : "false")
	_OnbWeb_Eval("window.setGestureRegisterStatus(" . (ok ? "true" : "false") . ")", SessionEpoch)
}

; Opens the shared manual-tutorial dialog (single source of truth in
; modules/gestures.ahk) — the same popup the native step's manual button and the
; tray menu show.
_OnbWeb_RegisterGesturesManual(SessionEpoch := unset) {
	global _OnbWeb_SessionEpoch
	if !IsSet(SessionEpoch)
		SessionEpoch := _OnbWeb_SessionEpoch
	if A_IsSuspended || !_OnbWeb_SessionCurrent(SessionEpoch)
		return false
	try GestureShowManualTutorialDialog()
}





; ===================================
; ===================================
; ======= 4/ initData sources =======
; ===================================
; ===================================

; Returns the JSON array of supported locales [{code,name,flag}], in the same
; order as the tray language menu (_I18nSortedLocales). The flag emoji is read
; from each locale file's [_meta].flag; missing files contribute an empty flag.
_OnbWeb_LocalesJson() {
	out := "", first := true
	for Loc in _I18nSortedLocales() {
		flag := _OnbWeb_LocaleFlag(Loc.Code)
		entry := "{code:" . _OnbWeb_JsStr(Loc.Code)
			. ",name:" . _OnbWeb_JsStr(Loc.Name)
			. ",flag:" . _OnbWeb_JsStr(flag)
			. ",flag_url:" . _OnbWeb_JsStr(_OnbWeb_FlagUrl(Loc.Code)) . "}"
		out .= (first ? "" : ",") . entry
		first := false
	}
	return "[" . out . "]"
}

; Returns a file:// URL to the locale's PNG flag (flags/<code>.png of the site images),
; or "" when the asset is missing. Windows has no flag-emoji font, so the
; WebView2 frontend renders these PNGs as <img> instead of the emoji glyph the
; macOS WKWebView path displays from [_meta].flag.
_OnbWeb_FlagUrl(Code) {
	global _ImgDir, ONBOARDING_VHOST_ASSETS
	path := _ImgDir . "\flags\" . Code . ".png"
	if !FileExist(path)
		return ""
	return "https://" . ONBOARDING_VHOST_ASSETS . "/flags/" . Code . ".png"
}

; Reads the [_meta].flag glyph for a locale from its JSON file. Returns "" when
; the file or key is absent so the language list still renders (sans flag).
_OnbWeb_LocaleFlag(Code) {
	global _SharedDir
	path := _SharedDir . "\core\i18n\data\locales\" . Code . ".json"
	if !FileExist(path)
		return ""
	try {
		data := JsonParse(FileRead(path, "UTF-8"))
		if (data.Has("_meta.flag"))
			return data["_meta.flag"]
	}
	return ""
}

; Returns the raw locale JSON object literal for ``Code`` (a flat key->string
; map), suitable for direct injection as a JS object. Falls back to {} so the
; frontend renders keys verbatim rather than crashing on a missing file.
_OnbWeb_LocaleStringsJson(Code) {
	global _SharedDir
	path := _SharedDir . "\core\i18n\data\locales\" . Code . ".json"
	; The page shows the values as they are: the {@name} product placeholders are
	; filled here, on the raw text (no product name holds a JSON escape).
	if FileExist(path) {
		try return I18nFillProductNames(FileRead(path, "UTF-8"))
	}
	return "{}"
}

; The layout default of the magic key for the configuration being read
; (MagicKeyLayoutDefaultFor): ù on AZERTY, ; on QWERTY, the manifest default
; elsewhere and while an emulated layout types.
; @param Values {Map} The configuration values the page starts from, by path.
; @returns {String}
_OnbWeb_MagicKeyDefault(Values) {
	Base := Values.Get(ConfigKey.LAYOUT_ERGOPTI_BASE, false)
	Selected := Values.Get(ConfigKey.LAYOUT_EMULATED_LAYOUT, "")
	Emulated := ((Base is TOML_Bool) ? Base.Value : (Base == true)) || ((Selected is String) && Selected != "")
	return MagicKeyLayoutDefaultFor(Emulated, KS_ResolveKeyboardLayout())
}

; Whether a locale code is one this driver ships.
; @param Code any
; @returns {Boolean}
_OnbWeb_LocaleShipped(Code) {
	if !(Code is String) || Code == ""
		return false
	for Loc in _I18nSortedLocales() {
		if (Loc.Code == Code)
			return true
	}
	return false
}

; The configuration folder the config page starts on: "" while the driver uses
; the OS default, as on the other drivers, else the folder in force.
; @returns {String}
_OnbWeb_CustomConfigDir() {
	global _ConfigDir
	return (_Onboarding_ConfigDirFor(_ConfigDir) = _Onboarding_ConfigDirFor("")) ? "" : _ConfigDir
}

; The config folder a wizard field value commits to. _ConfigDir is deliberately
; NOT updated until the commit succeeds, so any page rendered after the folder
; step must resolve through here — reading _ConfigDir shows the boot folder,
; which is how the keystroke-logging consent text ended up naming a path that
; keystrokes were never going to be written to. An empty field means "use the
; OS default" exactly as _Onboarding_Commit resolves it.
; @param Chosen string Wizard field value.
; @return string Folder with a trailing backslash.
_Onboarding_ConfigDirFor(Chosen) {
	global _DefaultConfigDir
	Dir := (Chosen != "") ? Chosen : _DefaultConfigDir
	if (Dir != "" and !RegExMatch(Dir, "[/\\]$"))
		Dir .= "\"
	return Dir
}

; Metrics store shown in the keystroke-logging consent text for a wizard field
; value, through the keystats's own rule (KL_MetricsDirFor). Forward slashes
; match the cross-driver locale text.
; @param Chosen string Wizard field value.
; @return string
_Onboarding_MetricsPathFor(Chosen) {
	return StrReplace(KL_MetricsDirFor(_Onboarding_ConfigDirFor(Chosen)), "\", "/")
}

/**
 * The statement the page runs before its own scripts: the language the wizard
 * opens in and the reader's font and spacing, as WebViewHost and the macOS and
 * Linux page builders seed them. A first run has read no choice yet, so the
 * reading seed is empty and a11y_prefs.js keeps its defaults (LTP-09).
 * @param {String} Locale The wizard's current language (_ob_locale).
 * @returns {String}
 */
_OnbWeb_SeedScript(Locale) {
	return "window._i18n_locale=" . JsonStringLiteral(Locale) . ";" . ReadingPrefs_SeedScript()
}

; Returns the virtual-host URL for common/ui/onboarding/index.html. Served from
; a mapped origin (not file://) so the chrome.webview JS->AHK channel works.
; A per-launch cache-buster forces a fresh index.html each open (WebView2 caches
; virtual-host resources); index.html in turn references script.js/style.css with
; their own ?v= so an edited frontend is never served stale during development.
_OnbWeb_HtmlUrl() {
	global ONBOARDING_VHOST
	return "https://" . ONBOARDING_VHOST . "/onboarding/index.html?cb=" . A_TickCount
}




; ==============================================================
; =============================
; ======= 5/ Utilities ========
; =============================
; ==============================================================

; Escapes a string for safe injection into a JS double-quoted literal.
_OnbWeb_JsStr(s) {
	return JsonStringLiteral(s)
}

_OnbWeb_OnResize(GuiObj, MinMax, Width, Height) {
	global _OnbWeb_Controller
	if (MinMax == -1)
		return
	if IsSet(_OnbWeb_Controller)
		try WebView_FitToWindow(_OnbWeb_Controller)
}

; Window-close (X / Alt+F4) without committing: restore AltGr, drop the WebView2
; controller, clear the _ob_gui sentinel so Onboarding_Run's park-loop ends and
; the caller exits (first launch) or returns (menu re-run).
_OnbWeb_OnClose(GuiObj := unset, *) {
	global _ob_gui
	ExpectedGui := IsSet(GuiObj) ? GuiObj : _ob_gui
	SavedGui := _OnbWeb_Reset(ExpectedGui)
	try {
		if SavedGui
			SavedGui.Destroy()
	}
}

; Tears down the WebView2 controller + host state (NOT the Gui — callers decide
; whether to destroy the window). Idempotent: a second call (e.g. _OnbWeb_Finish
; and _OnbWeb_OnClose both firing for the same teardown) is a true no-op instead
; of touching the globals again.
_OnbWeb_Reset(ExpectedGui := unset, ExpectedEpoch := unset) {
	global _OnbWeb_Controller, _OnbWeb_WebView, _OnbWeb_Ready, _OnbWeb_Queue, _OnbWeb_MsgSub
	global _OnbWeb_ResetDone, _OnbWeb_SessionEpoch, _ob_gui, _OB_ALTGR_PASSTHROUGH
	PreviousCritical := Critical("On")
	try {
		if IsSet(ExpectedGui) && _ob_gui != ExpectedGui
			return 0
		if IsSet(ExpectedEpoch) && !_OnbWeb_SessionCurrent(ExpectedEpoch)
			return 0
		if _OnbWeb_ResetDone {
			; BeforeReload may already have retired the plumbing while retaining
			; this exact native host. Closing that host must remain possible.
			if IsSet(ExpectedGui) {
				SavedGui := _ob_gui
				_ob_gui := 0
				_OB_ALTGR_PASSTHROUGH := false
				return SavedGui
			}
			return 0
		}
		SavedGui := _ob_gui
		SavedController := IsSet(_OnbWeb_Controller) ? _OnbWeb_Controller : 0
		SavedWebView := IsSet(_OnbWeb_WebView) ? _OnbWeb_WebView : 0
		SavedSubscription := IsSet(_OnbWeb_MsgSub) ? _OnbWeb_MsgSub : 0
		SavedQueue := _OnbWeb_Queue
		_OnbWeb_ResetDone := true
		_OnbWeb_SessionEpoch += 1
		_OnbWeb_Controller := unset
		_OnbWeb_WebView := unset
		_OnbWeb_MsgSub := unset
		_OnbWeb_Ready := false
		_OnbWeb_Queue := []
		; Finish's BeforeReload callback only retires WebView plumbing. Exact host
		; close paths additionally detach their sentinel before native callouts.
		if IsSet(ExpectedGui) {
			_ob_gui := 0
			_OB_ALTGR_PASSTHROUGH := false
		}
	} finally Critical(PreviousCritical)
	; Keep old strong references through detach; unsubscribe only outside Critical
	; and before closing the exact controller whose subscription was captured.
	try SavedSubscription := unset
	if SavedController
		try SavedController.Close()
	return SavedGui
}
