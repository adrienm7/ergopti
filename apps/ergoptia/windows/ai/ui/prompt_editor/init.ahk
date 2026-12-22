; ai/ui/prompt_editor/init.ahk

; ==============================================================================
; MODULE: Prompt Editor WebView2 Host
; DESCRIPTION:
; Renders the LLM prompt-profile editor on Windows via WebView2, loading the
; shared frontend at _shared/ui/prompt_editor/ so the AHK and Hammerspoon drivers
; show an identical rich editor (token chips + autocomplete). It is the only
; profile form behind LLM_Menu_PromptCreateProfile and LLM_Menu_PromptEditProfile:
; without WebView2 the opening is refused with the shared WebView2 message and
; no native window is built (maintainer decision 2026-11-21).
;
; FEATURES & RATIONALE:
; 1. Shared frontend — same index.html/script.js/style.css as macOS, resolved
;    through a virtual-host mapping over _SharedDir; file:// is an opaque origin
;    that breaks the JS->AHK channel, so the document is served over https.
; 2. Create + edit — opened with no profile creates a new user profile; opened
;    with an existing profile edits it in place by id. The webview's prompt field
;    maps to the Windows profile's system_single, label to label, mode to batch.
; 3. Persist + refresh — on save the profile goes through the detached LLM menu
;    transaction against the configuration image captured at opening, then the
;    menu, engine and profile hotkeys are refreshed.
; 4. Safe teardown — subscription handles are released BEFORE Controller.Close()
;    (their __Delete unsubscribes on the live controller; reversing the order
;    raises a COM error that, uncaught in the Close thread, quits the script).
; 5. Immutable context — every displayed profile owns an edit id + epoch pair
;    echoed by the page, so deferred callbacks can never mutate or close a newer
;    profile after the singleton editor has been re-pointed.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\..\core\ui\engine\webview\reading_preferences.ahk
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk





; ===================================
; ===================================
; ======= 1/ Lifecycle / open =======
; ===================================
; ===================================

; Singleton window + WebView2 plumbing. Subscription handles live in globals so
; the binding does not GC them; they are released BEFORE Controller.Close() in
; _PromptEdWeb_Reset.
global _PromptEdWeb_Gui        := 0
global _PromptEdWeb_Controller := unset
global _PromptEdWeb_WebView    := unset
global _PromptEdWeb_MsgSub     := unset
global _PromptEdWeb_NavSub     := unset
; True once _PromptEdWeb_Reset() has torn the controller down. _PromptEdWeb_Close()
; (and therefore Reset()) is reachable from THREE independent triggers for the
; same window — the native Gui Close event, the frontend "cancel" message, and
; a successful "save" (_PromptEdWeb_Save closes through a context fence). A
; second pass's unsubscribe line calls remove_WebMessageReceived via ComCall
; against a CoreWebView2 pointer already invalidated by the first pass's
; Controller.Close() — a genuine SEH access violation no AHK try/catch can
; intercept (see personal_toml_editor_webview.ahk _HsEdWeb_ResetDone for the
; crash this mirrors). The flag makes the second call a true no-op instead.
global _PromptEdWeb_ResetDone  := false
global _PromptEdWeb_SubscriptionOwner := 0
global _PromptEdWeb_RetiredHosts := []

; Open context captured at TryOpen time and consumed by the init push / save.
global _PromptEdWeb_IsEdit     := false
global _PromptEdWeb_EditId     := ""
global _PromptEdWeb_InitName   := ""
global _PromptEdWeb_InitPrompt := ""
global _PromptEdWeb_InitBatch  := false

; The active display context is a scalar pair. Deferred callbacks bind copies
; of both values instead of retaining a mutable Map or consulting the globals
; after yielding. The serial is never reset during process lifetime, so reopening
; the same profile cannot make an old callback current again.
global _PromptEdWeb_ContextEpoch := 0
global _PromptEdWeb_EpochSerial  := 0
global _PromptEdWeb_OpeningSource := 0

; Injectable boundaries keep the scheduler race deterministic in the headless
; suite while production continues to use SetTimer, WebView2 and the real sinks.
global _PromptEdWeb_DeferHook   := 0
global _PromptEdWeb_EvalHook    := 0
global _PromptEdWeb_PersistHook := 0
global _PromptEdWeb_CloseHook   := 0

; Virtual host that maps to _SharedDir so the document and its relative assets
; (style.css, ../i18n.js) and the locale fetch all resolve over https.
global PROMPTED_VHOST             := "ergopti.prompteditor"
global PROMPTED_HOST_ACCESS_ALLOW := 1

; Window geometry — mirrors the macOS editor (550x480) with a little slack.
global PROMPTED_WIDTH  := 560
global PROMPTED_HEIGHT := 500

; Captures one immutable display identity and its initial form projection.
_PromptEdWeb_BeginContext(Existing, Source := 0, ExpectedContext := 0) {
	global _PromptEdWeb_IsEdit, _PromptEdWeb_EditId
	global _PromptEdWeb_InitName, _PromptEdWeb_InitPrompt, _PromptEdWeb_InitBatch
	global _PromptEdWeb_ContextEpoch, _PromptEdWeb_EpochSerial, _PromptEdWeb_OpeningSource

	IsEdit := IsObject(Existing)
	EditId := (IsEdit && Existing.Has("id")) ? Existing["id"] : ""
	InitName := (IsEdit && Existing.Has("label")) ? Existing["label"] : ""
	InitPrompt := (IsEdit && Existing.Has("system_single"))
		? Existing["system_single"] : t("prompt_editor.placeholder_prompt")
	InitBatch := IsEdit && Existing.Has("batch") && Existing["batch"] == true
	PreviousCritical := Critical("On")
	try {
		if ExpectedContext is Object
				&& (ExpectedContext.Serial != _PromptEdWeb_EpochSerial || ExpectedContext.Epoch != _PromptEdWeb_ContextEpoch)
			return false
		if Source is Map && !_LLM_Menu_ProfileSourceBound(Source)
			return false
		_PromptEdWeb_IsEdit := IsEdit
		_PromptEdWeb_EditId := EditId
		_PromptEdWeb_InitName := InitName
		_PromptEdWeb_InitPrompt := InitPrompt
		_PromptEdWeb_InitBatch := InitBatch
		_PromptEdWeb_EpochSerial += 1
		_PromptEdWeb_ContextEpoch := _PromptEdWeb_EpochSerial
		_PromptEdWeb_OpeningSource := Source
		return { EditId: EditId, Epoch: _PromptEdWeb_ContextEpoch }
	} finally Critical(PreviousCritical)
}

; Shows the prompt editor in a WebView2 window. Existing is the user profile Map
; to edit, or 0 for a new profile. Returns false only when this opening was
; refused with the shared WebView2 message; a superseded or source-refused
; opening returns true because another owner already answered the user.
_PromptEdWeb_TryOpen(Existing, OpeningSource := 0) {
	global _PromptEdWeb_Gui, _PromptEdWeb_Controller, _PromptEdWeb_WebView
	global _PromptEdWeb_MsgSub, _PromptEdWeb_NavSub, _PromptEdWeb_ResetDone, _VendorDir, _SharedDir
	global _PromptEdWeb_IsEdit, _PromptEdWeb_EditId
	global _PromptEdWeb_ContextEpoch, _PromptEdWeb_EpochSerial

	ExpectedContext := { Serial: _PromptEdWeb_EpochSerial, Epoch: _PromptEdWeb_ContextEpoch }
	_PromptEdWeb_RetryRetiredHosts()
	if ExpectedContext.Serial != _PromptEdWeb_EpochSerial || ExpectedContext.Epoch != _PromptEdWeb_ContextEpoch
		return true
	if !WebView_RequireAvailable("prompt editor")
		return false
	Source := OpeningSource is Map ? OpeningSource : _LLM_Menu_CaptureProfileSource()
	if !(Source is Map) || !_LLM_Menu_ProfileSourceBound(Source) {
		ConfigReportPersistenceFailure("the LLM prompt editor", 0,
			"the opening configuration source is unavailable")
		return true
	}
	Context := _PromptEdWeb_BeginContext(Existing, Source, ExpectedContext)
	if !IsObject(Context)
		return true

	; A profile switch reuses the native host, including a pending constructor.
	; Its page/source context advances independently of that exact GUI's lifetime.
	if (_PromptEdWeb_Gui != 0) {
		Window := _PromptEdWeb_Gui
		if !_PromptEdWeb_StartupCurrent(Window)
			return true
		try LoggerDebug("PromptEditor", "Re-using open editor for profile '{1}' (edit={2}).",
			_PromptEdWeb_EditId, _PromptEdWeb_IsEdit ? "yes" : "no")
		if !_PromptEdWeb_StartupCurrent(Window)
			return true
		try Window.Title := WindowTitle(_PromptEdWeb_IsEdit
			? t("prompt_editor.title_edit") : t("prompt_editor.title_new"))
		if !_PromptEdWeb_StartupCurrent(Window)
			return true
		try _PromptEdWeb_PushInit(Context.EditId, Context.Epoch)
		if _PromptEdWeb_StartupCurrent(Window) {
			WMPresentWindow(Window)
			if IsSet(_PromptEdWeb_Controller)
				WebView_TakeFocus(_PromptEdWeb_Controller)
		}
		return true
	}
	PreviousCritical := Critical("On")
	try {
		if _PromptEdWeb_Gui != 0 || !_PromptEdWeb_IsCurrentContext(Context.EditId, Context.Epoch)
			return true
		_PromptEdWeb_ResetDone := false
	} finally Critical(PreviousCritical)

	g := Gui_Create("+Resize +MinSize480x360", _PromptEdWeb_IsEdit ? t("prompt_editor.title_edit") : t("prompt_editor.title_new"))
	Installed := false, FactoryFailed := false, FailureReason := "", ResetForRefusal := false, Host := 0
	try {
		if !_PromptEdWeb_OpeningCurrent(Context)
			return true
		g.BackColor := WebView_PageBackground()
		g.MarginX := 0
		g.MarginY := 0
		Placeholder := g.Add("Text", "x0 y0 w" . PROMPTED_WIDTH . " h" . PROMPTED_HEIGHT, "")
		g.OnEvent("Close", _PromptEdWeb_OnClose)
		g.OnEvent("Size", _PromptEdWeb_OnResize)
		Published := false
		PreviousCritical := Critical("On")
		try {
			if _PromptEdWeb_OpeningCurrent(Context) {
				_PromptEdWeb_Gui := g
				Published := true
			}
		} finally Critical(PreviousCritical)
		if !Published || !_PromptEdWeb_StartupCurrent(g)
			return true
		g.Show("w" . PROMPTED_WIDTH . " h" . PROMPTED_HEIGHT . " Center")
		if !_PromptEdWeb_StartupCurrent(g)
			return true

		loader := _VendorDir . "\64bit\WebView2Loader.dll"
		try {
			Environment := WebView_SharedEnvironment(loader)
			if !_PromptEdWeb_StartupCurrent(g)
				return true
			Controller := WebView2.create(Placeholder.Hwnd, , Environment)
		} catch as Err {
			if !_PromptEdWeb_StartupCurrent(g)
				return true
			FactoryFailed := true, FailureReason := Err.Message
		}
		if !FactoryFailed {
			if !_PromptEdWeb_StartupCurrent(g)
				return true
			View := Controller.CoreWebView2
			if !_PromptEdWeb_StartupCurrent(g)
				return true
			Host := _PromptEdWeb_BeginSubscriptions(g, Controller, View)
			if !IsObject(Host)
				return true
			try {
				Settings := View.Settings
				if !_PromptEdWeb_StartupCurrent(g)
					return true
				Settings.AreDevToolsEnabled := false
				if !_PromptEdWeb_StartupCurrent(g)
					return true
				Settings.AreDefaultContextMenusEnabled := false
				if !_PromptEdWeb_StartupCurrent(g)
					return true
				Settings.IsStatusBarEnabled := false
				if !_PromptEdWeb_StartupCurrent(g)
					return true
				Settings.AreBrowserAcceleratorKeysEnabled := false
				if !_PromptEdWeb_StartupCurrent(g)
					return true
				Settings.IsSwipeNavigationEnabled := false
			}
			if !_PromptEdWeb_StartupCurrent(g)
				return true
			if !_PromptEdWeb_Subscribe(Host, "message", _PromptEdWeb_OnWebMessage)
				return true
			if !_PromptEdWeb_StartupCurrent(g)
				return true
			if !_PromptEdWeb_Subscribe(Host, "navigation", _PromptEdWeb_OnNavigationCompleted.Bind(g))
				return true
			if !_PromptEdWeb_StartupCurrent(g)
				return true
			try View.SetVirtualHostNameToFolderMapping(PROMPTED_VHOST, _SharedDir, PROMPTED_HOST_ACCESS_ALLOW)
			if !_PromptEdWeb_StartupCurrent(g)
				return true
			Seed := _PromptEdWeb_I18nSeed()
			if !_PromptEdWeb_StartupCurrent(g)
				return true
			ReadingPrefs_Track(View)
			try View.AddScriptToExecuteOnDocumentCreated(Seed)
			PreviousCritical := Critical("On")
			try {
				if _PromptEdWeb_StartupCurrent(g) {
					_PromptEdWeb_Controller := Controller
					_PromptEdWeb_WebView := View
					_PromptEdWeb_MsgSub := Host.message
					_PromptEdWeb_NavSub := Host.navigation
					Installed := true
				}
			} finally Critical(PreviousCritical)
			if !Installed || !_PromptEdWeb_StartupCurrent(g)
				return true
			Url := _PromptEdWeb_HtmlUrl()
			if !_PromptEdWeb_StartupCurrent(g)
				return true
			try View.Navigate(Url)
			if !_PromptEdWeb_StartupCurrent(g)
				return true
			try Controller.Fill()
			if _PromptEdWeb_StartupCurrent(g) {
				WebView_TakeFocus(Controller)
				if _PromptEdWeb_StartupCurrent(g)
					try LoggerSuccess("PromptEditor", "Prompt editor shown via WebView2 (edit={1}).", _PromptEdWeb_IsEdit)
			}
			return true
		}
	} finally {
		if !Installed {
			ResetForRefusal := _PromptEdWeb_Reset(g)
			if IsObject(Host) {
				_PromptEdWeb_RetireSubscriptionHost(Host)
			} else {
				if IsSet(Controller) {
					try Controller.Close()
					catch as Err
						try LoggerError("PromptEditor", "Retired browser cleanup failed: {1}.", Err.Message)
				}
				try g.Destroy()
			}
		}
	}
	; Only this exact still-current failed opening tells the user; a failed old
	; profile cannot answer for a later context.
	if FactoryFailed && ResetForRefusal && _PromptEdWeb_RefusalCurrent(Context, Source)
		return WebView_RefuseUnavailable("prompt editor", FailureReason)
	return true
}




; A subscription is returned after add_Event has pumped native messages. The
; exact host retains its HWND/controller until that returned handle is released.
_PromptEdWeb_BeginSubscriptions(Window, Controller, View) {
	global _PromptEdWeb_SubscriptionOwner
	Host := {gui: Window, controller: Controller, view: View, message: 0,
		navigation: 0, in_flight: false, retired: false, closing: false, closed: false}
	PreviousCritical := Critical("On")
	try {
		if !_PromptEdWeb_StartupCurrent(Window) || IsObject(_PromptEdWeb_SubscriptionOwner)
			return 0
		_PromptEdWeb_SubscriptionOwner := Host
		return Host
	} finally Critical(PreviousCritical)
}

_PromptEdWeb_Subscribe(Host, Kind, Handler) {
	global _PromptEdWeb_SubscriptionOwner
	PreviousCritical := Critical("On")
	try {
		if Host.retired || _PromptEdWeb_SubscriptionOwner != Host
				|| !_PromptEdWeb_StartupCurrent(Host.gui)
			return false
		Host.in_flight := true
	} finally Critical(PreviousCritical)
	Subscription := 0, Failed := false, FailureType := "", FailureValue := 0
	try {
		Subscription := Kind == "message" ? Host.view.WebMessageReceived(Handler)
			: Host.view.NavigationCompleted(Handler)
	} catch Any as Failure {
		Failed := true, FailureType := Type(Failure), FailureValue := Failure
	} finally {
		PreviousCritical := Critical("On")
		try {
			Host.%Kind% := Subscription
			Subscription := 0
			Host.in_flight := false
			Current := !Host.retired && _PromptEdWeb_SubscriptionOwner == Host
				&& _PromptEdWeb_StartupCurrent(Host.gui)
		} finally Critical(PreviousCritical)
	}
	; Preserve the original caller's current-startup error policy (including
	; the public model browser's native fallback). A retired constructor must
	; consume its late failure instead of reopening a canceled or newer UI.
	if Failed && Current && !Host.retired
		throw FailureValue
	if Host.retired
		_PromptEdWeb_RetryRetiredHosts()
	if Failed
		try LoggerError("PromptEditor", "Browser subscription failed (error_type={1}).", FailureType)
	return !Failed && Current && !Host.retired
}

_PromptEdWeb_RetireSubscriptionHost(Host) {
	global _PromptEdWeb_RetiredHosts
	PreviousCritical := Critical("On")
	try {
		if !IsObject(Host.gui)
			return
		Host.retired := true
		Found := false
		for Pending in _PromptEdWeb_RetiredHosts
			if Pending == Host
				Found := true
		if !Found
			_PromptEdWeb_RetiredHosts.Push(Host)
	} finally Critical(PreviousCritical)
	; Hide can pump a replacement; all subsequent operations use this old record.
	try Host.gui.Hide()
	_PromptEdWeb_RetryRetiredHosts()
}

_PromptEdWeb_RetryRetiredHosts() {
	global _PromptEdWeb_RetiredHosts
	PreviousCritical := Critical("On")
	try Pending := _PromptEdWeb_RetiredHosts.Clone()
	finally Critical(PreviousCritical)
	for Host in Pending {
		PreviousCritical := Critical("On")
		try {
			if Host.in_flight || Host.closing
				continue
			Host.closing := true
		} finally Critical(PreviousCritical)
		Settled := false
		try {
			Host.message := 0
			Host.navigation := 0
			if !Host.closed {
				Host.controller.Close()
				Host.closed := true
			}
			Host.gui.Destroy()
			Host.gui := 0, Host.controller := 0, Host.view := 0
			Settled := true
		} catch Any as Failure {
			try LoggerWarn("PromptEditor", "Browser retirement remains pending (error_type={1}).", Type(Failure))
		} finally {
			PreviousCritical := Critical("On")
			try {
				Host.closing := false
				if Settled {
					Count := _PromptEdWeb_RetiredHosts.Length
					Loop Count {
						Index := Count - A_Index + 1
						if _PromptEdWeb_RetiredHosts[Index] == Host
							_PromptEdWeb_RetiredHosts.RemoveAt(Index)
					}
				}
			} finally Critical(PreviousCritical)
		}
	}
}

; Native host custody is distinct from the scalar profile/page consent epoch.
; A profile repoint may keep this same GUI while its browser is still awaiting.
_PromptEdWeb_OpeningCurrent(Context) {
	global _PromptEdWeb_Gui, _PromptEdWeb_ResetDone
	return _PromptEdWeb_IsCurrentContext(Context.EditId, Context.Epoch)
		&& !_PromptEdWeb_ResetDone && _PromptEdWeb_Gui == 0
}

_PromptEdWeb_StartupCurrent(Window) {
	global _PromptEdWeb_Gui, _PromptEdWeb_ResetDone
	return !_PromptEdWeb_ResetDone && _PromptEdWeb_Gui == Window
}

_PromptEdWeb_RefusalCurrent(Context, Source) {
	global _PromptEdWeb_Gui, _PromptEdWeb_ResetDone, _PromptEdWeb_EpochSerial
	global _PromptEdWeb_ContextEpoch, _PromptEdWeb_OpeningSource
	return _PromptEdWeb_EpochSerial == Context.Epoch && _PromptEdWeb_ContextEpoch == 0
		&& _PromptEdWeb_OpeningSource == 0 && _PromptEdWeb_ResetDone && _PromptEdWeb_Gui == 0
		&& _LLM_Menu_ProfileSourceBound(Source)
}





; ====================================
; ====================================
; ======= 2/ JS <-> AHK bridge =======
; ====================================
; ====================================

; Receives messages from the page. The frontend JSON-encodes every payload for
; the WebView2 channel, so each message is an object {action, …}. Work is
; deferred out of the COM callback (SetTimer -1) so persistence + window teardown
; never run re-entrantly inside the event callback.
_PromptEdWeb_OnWebMessage(Handler, Args) {
	try Msg := Args.TryGetWebMessageAsString()
	if !IsSet(Msg)
		return
	try Payload := JsonParse(Msg)
	if (!IsSet(Payload) || !(Payload is Map))
		return

	Action := Payload.Has("action") ? Payload["action"] : ""
	; A pause stops typing, not configuration (EDD-1): a paused driver still
	; saves a profile, which the prediction runtime reads at the resume.
	_PromptEdWeb_HandlePayload(Payload, Action)
}

; Captures the page-owned scalar context before crossing the timer boundary.
_PromptEdWeb_HandlePayload(Payload, Action := "") {
	if (Action == "")
		Action := Payload.Has("action") ? Payload["action"] : ""
	; The page's "ready" is lifecycle-only here: the init is pushed from the
	; native navigation callback (_PromptEdWeb_OnNavigationCompleted), and
	; "ready" exists for the Linux host, which has none.
	if (Action == "ready")
		return
	if (Action != "cancel" && Action != "save") {
		; The page sends none: a defect is logged, as on macOS and Linux (PCK-20).
		try LoggerWarn("PromptEditor", "Ignoring unknown prompt editor action '{1}'.",
			(Action is String) ? Action : Type(Action))
		return
	}

	if !_PromptEdWeb_ReadPayloadContext(Payload, &EditId, &Epoch) {
		try LoggerWarn("PromptEditor", "Ignoring '{1}' without a valid editor context.", Action)
		return
	}

	if (Action == "cancel") {
		_PromptEdWeb_Defer(_PromptEdWeb_CloseForContext.Bind(EditId, Epoch))
		return
	}

	if !_PromptEdWeb_ReadSavePayload(Payload, &Name, &Batch, &Prompt) {
		try LoggerWarn("PromptEditor", "Ignoring save with invalid scalar fields.")
		return
	}
	_PromptEdWeb_Defer(_PromptEdWeb_Save.Bind(EditId, Epoch, Name, Batch, Prompt))
}

; A navigation owns its native window, independently of profile repoints on
; that same host. An in-flight old callback cannot borrow a successor's context.
_PromptEdWeb_OnNavigationCompleted(Window, Handler, Args) {
	global _PromptEdWeb_EditId, _PromptEdWeb_ContextEpoch
	PreviousCritical := Critical("On")
	try {
		if !(Window is Gui) || !_PromptEdWeb_StartupCurrent(Window)
			return false
		Initialize := _PromptEdWeb_PushInit.Bind(_PromptEdWeb_EditId, _PromptEdWeb_ContextEpoch)
	} finally Critical(PreviousCritical)
	_PromptEdWeb_Defer(Initialize)
	return true
}

; Build and push the init({...}) payload consumed by the frontend.
_PromptEdWeb_PushInit(EditId, Epoch) {
	global _PromptEdWeb_IsEdit, _PromptEdWeb_InitName, _PromptEdWeb_InitPrompt, _PromptEdWeb_InitBatch
	global _PromptEdWeb_ContextEpoch

	if !_PromptEdWeb_IsCurrentContext(EditId, Epoch) {
		try LoggerDebug("PromptEditor", "Discarding stale init for profile '{1}' (epoch={2}, current={3}).",
			EditId, Epoch, _PromptEdWeb_ContextEpoch)
		return false
	}

	Title := _PromptEdWeb_IsEdit ? t("prompt_editor.title_edit") : t("prompt_editor.title_new")
	Mode  := _PromptEdWeb_InitBatch ? "batch" : "parallel"
	Js := "if(window.init)window.init({"
		. _PromptEdWeb_Kv("edit_id", EditId) . ","
		. '"epoch":' . Epoch . ","
		. _PromptEdWeb_Kv("title", Title) . ","
		. _PromptEdWeb_Kv("name", _PromptEdWeb_InitName) . ","
		. _PromptEdWeb_Kv("mode", Mode) . ","
		. _PromptEdWeb_Kv("prompt", _PromptEdWeb_InitPrompt)
		. "})"
	_PromptEdWeb_Eval(Js)
	return true
}

; Persist the edited / created profile through the same path the native wizard
; used, then close. Maps the webview fields to the Windows profile shape
; (label, system_single, batch).
_PromptEdWeb_Save(EditId, Epoch, Name, Batch, Prompt) {
	global _PromptEdWeb_ContextEpoch
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _PromptEdWeb_Save(EditId, Epoch, Name, Batch, Prompt)
		finally Critical(InheritedCritical)
	}

	if !_PromptEdWeb_IsCurrentContext(EditId, Epoch) {
		try LoggerDebug("PromptEditor", "Discarding stale save for profile '{1}' (epoch={2}, current={3}).",
			EditId, Epoch, _PromptEdWeb_ContextEpoch)
		return false
	}
	if !_PromptEdWeb_PersistProfile(EditId, Epoch, Name, Batch, Prompt)
		return false

	; Persistence may yield through file I/O and menu rebuilds. A profile switch
	; during that work must not let the old completion tear down the new editor.
	if !_PromptEdWeb_IsCurrentContext(EditId, Epoch) {
		try LoggerDebug("PromptEditor", "Profile '{1}' saved after its editor context advanced; leaving the newer editor open.",
			EditId)
		return true
	}

	return _PromptEdWeb_CloseForContext(EditId, Epoch)
}

; Applies form values to one detached menu candidate. The explicit target keeps
; nested profile Maps isolated until the strict writer has made them durable.
_PromptEdWeb_ApplyProfile(MenuState, EditId, Name, Batch, Prompt) {
	if !(MenuState is Map) || !MenuState.Has(ConfigLeaf.USER_PROFILES)
			|| !(MenuState[ConfigLeaf.USER_PROFILES] is Array)
		return false
	if (EditId != "") {
		for i, p in MenuState[ConfigLeaf.USER_PROFILES] {
			if (p.Has("id") && p["id"] == EditId) {
				MenuState[ConfigLeaf.USER_PROFILES][i]["label"]         := Name
				MenuState[ConfigLeaf.USER_PROFILES][i]["system_single"] := Prompt
				MenuState[ConfigLeaf.USER_PROFILES][i]["batch"]         := Batch
				return true
			}
		}
		return false
	} else {
		pid := "user_" . LLM_Menu_Slugify(Name) . "_" . A_TickCount
		new_profile := Map(
			"id",            pid,
			"label",         Name,
			"system_single", Prompt,
			"system_multi",  "",
			"batch",         Batch
		)
		MenuState[ConfigLeaf.USER_PROFILES].Push(new_profile)
		MenuState["profile_id"] := pid
	}
	return true
}

_PromptEdWeb_ApplyProfileForContext(MenuState, EditId, Epoch, Name, Batch,
		Prompt) {
	if !_PromptEdWeb_IsCurrentContext(EditId, Epoch)
		return false
	return _PromptEdWeb_ApplyProfile(MenuState, EditId, Name, Batch, Prompt)
}

_PromptEdWeb_ApplyCommitted(*) {
	_LLM_Menu_ApplyStandardCommitted()
	return true
}

; Persists a detached context-bound candidate, then publishes it. The epoch is
; checked inside the mutation callback, after terminal acquisition and any WAL
; recovery, so a queued WebView callback cannot pass an early check and mutate
; a newer editor context while admission yields.
_PromptEdWeb_PersistProfile(EditId, Epoch, Name, Batch, Prompt, Port := 0) {
	global _PromptEdWeb_PersistHook, _LLM_Menu, _PromptEdWeb_OpeningSource
	Source := _PromptEdWeb_OpeningSource

	if IsObject(_PromptEdWeb_PersistHook) {
		; The hook represents the durable writer in behavioural tests. Preserve
		; production ordering: detached mutation -> strict durable result -> live
		; publication. A context repointed by the writer still keeps the accepted
		; disk mutation, but the caller's post-save fence leaves its editor open.
		CandidateMenu := LLM_Menu_DeepClone(_LLM_Menu)
		if !_PromptEdWeb_ApplyProfileForContext(CandidateMenu, EditId, Epoch,
				Name, Batch, Prompt)
			return false
		try Persisted := _PromptEdWeb_PersistHook(EditId, Name, Batch, Prompt)
		catch
			return false
		if !((Persisted is Integer) && Persisted == 1)
			return false
		PreviousCritical := Critical("On")
		try _LLM_Menu := CandidateMenu
		finally Critical(PreviousCritical)
		return true
	}

	Options := _LLM_Menu_ProfilePorts(Port)
	return LLM_Menu_CommitMutation("the LLM prompt-editor profile save",
		(Candidate) => _PromptEdWeb_ApplyProfileForContext(Candidate,
			EditId, Epoch, Name, Batch, Prompt), Options.Get("apply", _PromptEdWeb_ApplyCommitted),
		_LLM_Menu_WriteProfileSource.Bind(Source), _LLM_Menu_ProfileNotifyFailure.Bind(Source, Options.Get("notify", 0)),
		Options.Get("acquire", 0), Options.Get("settle", 0), Options.Get("collect", _LLM_Menu_ProfileProjectionUpdates),
		_LLM_Menu_ProfilePreparePublication.Bind(Source), _LLM_Menu_ProfilePublishCandidate.Bind(Source))
}





; =====================================
; =====================================
; ======= 3/ Helpers / teardown =======
; =====================================
; =====================================

; Extracts the exact context pair emitted by the last accepted page init.
_PromptEdWeb_ReadPayloadContext(Payload, &EditId, &Epoch) {
	EditId := ""
	Epoch  := 0
	if !Payload.Has("edit_id") || !Payload.Has("epoch")
		return false

	CandidateId    := Payload["edit_id"]
	CandidateEpoch := Payload["epoch"]
	if !(CandidateId is String) || !(CandidateEpoch is Integer) || CandidateEpoch <= 0
		return false

	EditId := CandidateId
	Epoch  := CandidateEpoch
	return true
}

; Validates the scalar form contract before a COM message crosses the timer
; boundary. JsonParse represents JSON Booleans as Integer values, so only 0/1
; are accepted for batch; strings that merely look Boolean must never coerce.
_PromptEdWeb_ReadSavePayload(Payload, &Name, &Batch, &Prompt) {
	Name   := ""
	Batch  := false
	Prompt := ""
	if !Payload.Has("name") || !Payload.Has("batch") || !Payload.Has("prompt")
		return false

	CandidateName   := Payload["name"]
	CandidateBatch  := Payload["batch"]
	CandidatePrompt := Payload["prompt"]
	if !(CandidateName is String) || !(CandidateBatch is Integer)
			|| !(CandidatePrompt is String)
			|| (CandidateBatch != 0 && CandidateBatch != 1)
		return false

	; The name is trimmed of Lua %s whitespace and the prompt kept byte for
	; byte, as on macOS and Linux (PCK-20, prompt_editor_save_vectors.json).
	Name := _LLM_Tone_TrimSpace(CandidateName)
	if (Name == "" || _LLM_Tone_TrimSpace(CandidatePrompt) == "")
		return false
	Prompt := CandidatePrompt
	Batch := CandidateBatch == 1
	return true
}

; Tests both identity fields because the same profile may be reopened later.
_PromptEdWeb_IsCurrentContext(EditId, Epoch) {
	global _PromptEdWeb_EditId, _PromptEdWeb_ContextEpoch
	return (EditId is String) && (Epoch is Integer) && Epoch > 0
		&& Epoch == _PromptEdWeb_ContextEpoch && EditId == _PromptEdWeb_EditId
}

; Defers work out of a WebView2 COM callback without hiding the scheduler seam.
_PromptEdWeb_Defer(Callback) {
	global _PromptEdWeb_DeferHook
	if IsObject(_PromptEdWeb_DeferHook) {
		_PromptEdWeb_DeferHook(Callback)
		return
	}
	SetTimer(Callback, -1)
}

; Builds one JSON key/value pair (key:"value") with the value safely escaped.
_PromptEdWeb_Kv(Key, Value) {
	return '"' . Key . '":' . _PromptEdWeb_JsStr(Value)
}

; Quoted, escaped JSON string literal for safe interpolation.
_PromptEdWeb_JsStr(s) {
	return JsonStringLiteral(s)
}

; i18n seed injected before page scripts run: the locale base (served over the
; virtual host) and the active locale, consumed by the shared i18n.js.
_PromptEdWeb_I18nSeed() {
	global PROMPTED_VHOST, _I18nLocale
	loc := IsSet(_I18nLocale) ? _I18nLocale : "en"
	return "window.__i18n_base='https://" . PROMPTED_VHOST . "/core/i18n/data/locales/';"
		. "window._i18n_locale='" . loc . "';"
		. ReadingPrefs_SeedScript()
}

; Virtual-host URL for the editor's index.html (served from _SharedDir via the
; vhost). A per-open cache-buster forces a fresh document each launch.
_PromptEdWeb_HtmlUrl() {
	global PROMPTED_VHOST
	return "https://" . PROMPTED_VHOST . "/ui/prompt_editor/index.html?cb=" . A_TickCount
}

; Fire-and-forget script eval. ExecuteScript().await() wedges the thread when
; called from inside a WebView2 callback, so never await here.
_PromptEdWeb_Eval(Js) {
	global _PromptEdWeb_WebView, _PromptEdWeb_EvalHook
	if IsObject(_PromptEdWeb_EvalHook) {
		_PromptEdWeb_EvalHook(Js)
		return true
	}
	if !IsSet(_PromptEdWeb_WebView)
		return false
	return WebView_RunScriptAsync(_PromptEdWeb_WebView, Js, "PromptEditor")
}

_PromptEdWeb_OnResize(GuiObj, MinMax, Width, Height) {
	global _PromptEdWeb_Controller
	if (MinMax == -1)
		return
	if IsSet(_PromptEdWeb_Controller)
		try WebView_FitToWindow(_PromptEdWeb_Controller)
}

; Window-close (X / Alt+F4) and the frontend "cancel" button both land here.
_PromptEdWeb_OnClose(Window, *) {
	return _PromptEdWeb_Close(Window)
}

; Closes only when the deferred page action still owns the displayed context.
_PromptEdWeb_CloseForContext(EditId, Epoch) {
	global _PromptEdWeb_ContextEpoch, _PromptEdWeb_CloseHook
	if !_PromptEdWeb_IsCurrentContext(EditId, Epoch) {
		try LoggerDebug("PromptEditor", "Discarding stale close for profile '{1}' (epoch={2}, current={3}).",
			EditId, Epoch, _PromptEdWeb_ContextEpoch)
		return false
	}
	if IsObject(_PromptEdWeb_CloseHook) {
		_PromptEdWeb_CloseHook(EditId, Epoch)
		return true
	}
	_PromptEdWeb_Close()
	return true
}

_PromptEdWeb_Close(ExpectedWindow := unset) {
	global _PromptEdWeb_Gui, _PromptEdWeb_SubscriptionOwner
	PreviousCritical := Critical("On")
	try {
		Host := _PromptEdWeb_SubscriptionOwner
		Window := IsSet(ExpectedWindow) ? ExpectedWindow : _PromptEdWeb_Gui
		if !IsObject(Window) || _PromptEdWeb_Gui != Window
			return false
	} finally Critical(PreviousCritical)
	if !_PromptEdWeb_Reset(Window)
		return false
	if !IsObject(Host)
		try Window.Destroy()
	return true
}

; Retires browser custody and destroys a managed host only after subscription
; calls return and controller Close succeeds. Idempotent: a second call (e.g. the native
; Close event firing after "save"/"cancel" already tore the same window down)
; is a true no-op instead of touching the globals again.
_PromptEdWeb_Reset(ExpectedWindow := unset) {
	global _PromptEdWeb_Gui, _PromptEdWeb_Controller, _PromptEdWeb_WebView
	global _PromptEdWeb_MsgSub, _PromptEdWeb_NavSub, _PromptEdWeb_ResetDone
	global _PromptEdWeb_EditId, _PromptEdWeb_ContextEpoch, _PromptEdWeb_OpeningSource
	global _PromptEdWeb_SubscriptionOwner

	PreviousCritical := Critical("On")
	try {
		if IsSet(ExpectedWindow) && _PromptEdWeb_Gui != ExpectedWindow
			return false
		if _PromptEdWeb_ResetDone
			return false
		; Retain every old reference before detaching its globals. Last-reference
		; release and native destruction happen after the RAM transaction.
		Host := _PromptEdWeb_SubscriptionOwner
		if IsObject(Host)
			Host.retired := true
		_PromptEdWeb_SubscriptionOwner := 0
		RetiredWindow := _PromptEdWeb_Gui
		RetiredSource := _PromptEdWeb_OpeningSource
		if IsSet(_PromptEdWeb_Controller)
			RetiredController := _PromptEdWeb_Controller
		if IsSet(_PromptEdWeb_WebView)
			RetiredView := _PromptEdWeb_WebView
		if IsSet(_PromptEdWeb_MsgSub)
			RetiredMsgSub := _PromptEdWeb_MsgSub
		if IsSet(_PromptEdWeb_NavSub)
			RetiredNavSub := _PromptEdWeb_NavSub
		_PromptEdWeb_ResetDone := true
		_PromptEdWeb_EditId := ""
		_PromptEdWeb_ContextEpoch := 0
		_PromptEdWeb_OpeningSource := 0
		_PromptEdWeb_Gui := 0
		_PromptEdWeb_MsgSub := unset
		_PromptEdWeb_NavSub := unset
		_PromptEdWeb_Controller := unset
		_PromptEdWeb_WebView := unset
	} finally Critical(PreviousCritical)
	; These callouts may open a successor; only captured old objects are touched.
	try RetiredMsgSub := unset
	try RetiredNavSub := unset
	if IsObject(Host) {
		_PromptEdWeb_RetireSubscriptionHost(Host)
	} else if IsSet(RetiredController)
		try RetiredController.Close()
	return true
}
