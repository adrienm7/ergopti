; hotstrings/ui/personal_toml_editor_webview.ahk

; ==============================================================================
; MODULE: Personal Hotstring Editor / WebView2 Host
; DESCRIPTION:
; Renders the personal-hotstring editor with an embedded WebView2 control that
; loads the cross-driver frontend at common/ui/hotstring_editor/ — the SAME
; HTML/JS/CSS the macOS driver uses. It is the only editor: when WebView2
; cannot open, OpenPersonalEditor refuses with the WebView2-required message
; (maintainer decision 2026-11-11, docs/memory/maintainer-decisions.md).
;
; FEATURES & RATIONALE:
; 1. Shared UX: one editor frontend for both drivers — fixing a wording or a
;    behaviour there updates Windows and macOS at once. The bridge mirrors the
;    proven onboarding WebView2 host (infra/webview_utils + vendor/WebView2), and
;    carries the same four hard-won gotcha fixes (see docs/memory
;    project-webview2-bridge-gotchas): show-before-create, virtual-host origin,
;    stored WebMessageReceived subscription, and fire-and-forget ExecuteScript.
; 2. Reuses the shared I/O: ReadPersonalToml / WritePersonalToml /
;    ReloadPersonalSection (hotstrings/engine/catalogue/personal_toml_io.ahk) are the single
;    source of truth for the on-disk format and the live re-registration.
; 3. i18n via the shared i18n.js fetch model (like model_browser): the locale
;    base + active locale are seeded before page scripts run, and i18n.js fetches
;    the matching JSON over the same virtual host.
;
; Functions/globals are hoisted; #Include'd from hotstrings/ui/personal_toml_editor.ahk's
; neighbour list in Ergoptia.ahk.
; ==============================================================================

#Include %A_LineFile%\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\core\ui\engine\webview\reading_preferences.ahk
#Include %A_LineFile%\..\..\..\platform\input\recording_field.ahk

; Virtual host mapped to the common tree so the editor loads from a stable
; origin (https://<host>/…) instead of an opaque file:// origin — file:// pages
; are unique security origins and the chrome.webview JS->AHK channel does not
; reliably deliver from them (see docs/memory project-webview2-bridge-gotchas).
; One host covers the frontend (ui/hotstring_editor/), the shared i18n.js
; (ui/i18n.js) and the locale JSON (core/i18n/data/locales/).
global HSED_VHOST := "ergopti.hotstrings"   ; -> _SharedDir
; COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_ALLOW.
global HSED_HOST_ACCESS_ALLOW := 1

; WebView2 host state. The editor is a singleton: re-opening focuses the live
; window instead of spawning a second one.
global _HsEdWeb_Gui        := 0
global _HsEdWeb_Controller := unset
global _HsEdWeb_WebView    := unset
; Subscription handles returned by WebMessageReceived/NavigationCompleted. The
; binding ties each event subscription to its handle's LIFETIME (its __Delete
; unsubscribes), so both MUST be kept alive in persistent globals.
global _HsEdWeb_MsgSub     := unset
global _HsEdWeb_NavSub     := unset
; True once _HsEdWeb_Reset() has torn the controller down. Both the JS "close"
; message and the Gui "Close" event route through _HsEdWeb_Close(), so a
; double-close (e.g. the frontend's close button firing, followed by Windows
; delivering the native Close event for the same destroy) can invoke Reset()
; twice against a controller that is already gone — the second pass's
; remove_WebMessageReceived ComCall then dereferences a freed COM pointer,
; which is a hard access violation no AHK try/catch can intercept. The flag
; makes the second call a true no-op instead of reaching that ComCall at all.
global _HsEdWeb_ResetDone  := false
global _HsEdWeb_SessionEpoch := 0
global _HsEdWeb_OpeningSource := false
; The mode the next init payload opens the page in: "menu", or "import" for
; the tray's « Importer depuis une autre application… » (the page then opens
; its import dialog). The payload consumes it, so a later opening is "menu".
global _HsEdWeb_OpenMode := "menu"
; The hotstring palette's New (filled) or Edit (by trigger) for the next
; opening, as the JSON the page's openIntent reads; "" when none.
global _HsEdWeb_PendingIntentJs := ""
; Whether the last save of the page now open is not on the disk: refused, or still
; waiting behind another writer. The page has already forgotten the draft it came from.
global _HsEdWeb_SavePending := false




; ==============================================================
; =========================================
; ======= 1/ Availability + launch ========
; =========================================
; ==============================================================

; Attempts to show the editor in a WebView2 window. Returns true once this
; request is settled (shown, focused or superseded by a newer opening), false
; when WebView2 could not open it. Singleton: focuses an already-open editor
; instead of opening a second one.
; @param DefaultSection string Section to pre-select (currently advisory; the
;        frontend restores its own default-section preference).
; @param FailureReason string Receives what failed when the result is false.
_HsEdWeb_TryOpen(DefaultSection := "", &FailureReason := "") {
	global _HsEdWeb_Gui, _HsEdWeb_Controller, _HsEdWeb_WebView
	global _HsEdWeb_MsgSub, _HsEdWeb_NavSub, _HsEdWeb_ResetDone, _HsEdWeb_SessionEpoch
	global _VendorDir, _SharedDir

	; The editor has no native form: an unusable runtime refuses the opening.
	FailureReason := WebView_UnavailableReason()
	if (FailureReason != "")
		return false

	; Focus only the captured singleton; presentation may pump native events.
	if (_HsEdWeb_Gui != 0) {
		Window := _HsEdWeb_Gui, SessionEpoch := _HsEdWeb_SessionEpoch
		if _HsEdWeb_StartupCurrent(SessionEpoch, Window)
			WMPresentWindow(Window)
		return true
	}
	PreviousCritical := Critical("On")
	try {
		if _HsEdWeb_Gui != 0
			return true
		_HsEdWeb_SessionEpoch += 1
		SessionEpoch := _HsEdWeb_SessionEpoch
		_HsEdWeb_ResetDone := false
	} finally Critical(PreviousCritical)

	if !_HsEdWeb_OpeningCurrent(SessionEpoch)
		return true

	g := Gui_Create("+Resize +MinSize720x520", t("editor.hotstrings.window_title"))
	Installed := false, FactoryFailed := false, ResetForRefusal := false
	try {
		if !_HsEdWeb_OpeningCurrent(SessionEpoch)
			return true
		WebView_DressWindow(g)
		g.MarginX := 0
		g.MarginY := 0
		Placeholder := g.Add("Text", "x0 y0 w960 h660", "")
		g.OnEvent("Close", _HsEdWeb_SessionCall.Bind(SessionEpoch, _HsEdWeb_OnClose))
		g.OnEvent("Size", _HsEdWeb_SessionCall.Bind(SessionEpoch, _HsEdWeb_OnResize))

		; Native Show can dispatch Close. Publish the exact GUI first; a retired
		; Show frame must never re-publish it after that native pump returns.
		Published := false
		PreviousCritical := Critical("On")
		try {
			if _HsEdWeb_OpeningCurrent(SessionEpoch) {
				_HsEdWeb_Gui := g
				Published := true
			}
		} finally Critical(PreviousCritical)
		if !Published || !_HsEdWeb_StartupCurrent(SessionEpoch, g)
			return true
		g.Show("w960 h660 Center")
		if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
			return true

		loader := _VendorDir . "\64bit\WebView2Loader.dll"
		try {
			Environment := WebView_SharedEnvironment(loader)
			if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true
			Controller := WebView2.create(Placeholder.Hwnd, , Environment)
		} catch as Err {
			if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true
			try LoggerError("HsEditor", "WebView2 create failed: {1}.", Err.Message)
			FailureReason := "WebView2 create failed: " . Err.Message
			if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true
			FactoryFailed := true
		}
		if !FactoryFailed {
			if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true
			View := Controller.CoreWebView2
			if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true

			try {
				s := View.Settings
				if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
					return true
				s.AreDevToolsEnabled := false
				if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
					return true
				s.AreDefaultContextMenusEnabled := false
				if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
					return true
				s.IsStatusBarEnabled := false
				if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
					return true
				s.AreBrowserAcceleratorKeysEnabled := false
				if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
					return true
				s.IsSwipeNavigationEnabled := false
			}
			if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true

			MsgSub := View.WebMessageReceived(_HsEdWeb_OnWebMessage.Bind(SessionEpoch))
			if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true
			NavSub := View.NavigationCompleted(_HsEdWeb_OnNavigationCompleted.Bind(SessionEpoch))
			if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true
			try View.SetVirtualHostNameToFolderMapping(HSED_VHOST, _SharedDir, HSED_HOST_ACCESS_ALLOW)
			if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true
			Seed := _HsEdWeb_I18nSeed()
			if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true
			ReadingPrefs_Track(View)
			try View.AddScriptToExecuteOnDocumentCreated(Seed)

			; Globals retain subscription references before the aliases leave this
			; RAM-only transaction; no COM call or final reference release occurs inside it.
			PreviousCritical := Critical("On")
			try {
				if _HsEdWeb_StartupCurrent(SessionEpoch, g) {
					_HsEdWeb_Controller := Controller
					_HsEdWeb_WebView := View
					_HsEdWeb_MsgSub := MsgSub
					_HsEdWeb_NavSub := NavSub
					MsgSub := unset
					NavSub := unset
					Installed := true
				}
			} finally Critical(PreviousCritical)
			if !Installed || !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true

			Url := _HsEdWeb_HtmlUrl()
			if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true
			try View.Navigate(Url)
			if !_HsEdWeb_StartupCurrent(SessionEpoch, g)
				return true
			try Controller.Fill()
			if _HsEdWeb_StartupCurrent(SessionEpoch, g) {
				WebView_TakeFocus(Controller)
				if _HsEdWeb_StartupCurrent(SessionEpoch, g)
					try LoggerSuccess("HsEditor", "Personal hotstring editor shown via WebView2.")
			}
			return true
		}
	} finally {
		if !Installed {
			; Revoke only this opening before private unsubscribe/Close/Destroy
			; can pump callbacks. A stale frame never Reset()s its successor.
			ResetForRefusal := _HsEdWeb_Reset(SessionEpoch, g)
			try MsgSub := unset
			try NavSub := unset
			if IsSet(Controller) {
				try Controller.Close()
				catch as Err
					try LoggerError("HsEditor", "Retired browser cleanup failed: {1}.", Err.Message)
			}
			try g.Destroy()
		}
	}
	; Only now have all private cleanup callouts completed. A later session
	; owns the editor; only this failed opening's own retired epoch refuses.
	return !(FactoryFailed && ResetForRefusal && _HsEdWeb_RefusalCurrent(SessionEpoch + 1))
}





; ====================================
; ====================================
; ======= 2/ JS <-> AHK bridge =======
; ====================================
; ====================================

; Receives messages from the page. The frontend JSON-encodes every payload for
; the WebView2 channel, so each message is an object {action, data}. Handled
; actions: save, save_pref, new_clipboard, export_file, store_read,
; store_write, window_focus, metrics.backup_now, close.
_HsEdWeb_OnWebMessage(SessionEpoch, Handler, Args) {
	if !_HsEdWeb_SessionCurrent(SessionEpoch)
		return
	try Msg := Args.TryGetWebMessageAsString()
	if !IsSet(Msg)
		return
	try Payload := JsonParse(Msg)
	if (!IsSet(Payload) || !(Payload is Map))
		return

	Action := Payload.Has("action") ? Payload["action"] : ""
	; A pause stops typing, not configuration (EDD-1, maintainer decision
	; 2026-11-12): a suspended driver still saves what the page sends.
	Data   := Payload.Has("data") ? Payload["data"] : Map()
	; Defer out of the COM callback, like every sibling editor host already does
	; (paths_editor, personal_info_editor, prompt_editor). `save` does file I/O
	; plus an N-section live re-registration on the STA callback thread, and
	; `close` tears the controller down from inside its own dispatch — the
	; access-violation class documented in onboarding/ui/webview.ahk. This was the
	; one host that still called them synchronously.
	if (Action == "save") {
		SetTimer(_HsEdWeb_SessionCall.Bind(SessionEpoch, _HsEdWeb_Save, Data), -1)
	} else if (Action == "save_pref") {
		SetTimer(_HsEdWeb_SessionCall.Bind(SessionEpoch, _HsEdWeb_SavePref, Data), -1)
	} else if (Action == "close") {
		SetTimer(_HsEdWeb_SessionCall.Bind(SessionEpoch, _HsEdWeb_Close), -1)
	} else if (Action == "metrics.backup_now") {
		TimerArmNextTick(_HsEdWeb_SessionCall.Bind(SessionEpoch, _HsEdWeb_BackupNow, SessionEpoch))
	} else if (Action == "new_clipboard") {
		TimerArmNextTick(_HsEdWeb_SessionCall.Bind(SessionEpoch, _HsEdWeb_NewClipboard, Data))
	} else if (Action == "export_file") {
		TimerArmNextTick(_HsEdWeb_SessionCall.Bind(SessionEpoch, _HsEdWeb_ExportFile, Data))
	} else if (Action == "store_read") {
		TimerArmNextTick(_HsEdWeb_SessionCall.Bind(SessionEpoch, _HsEdWeb_StoreRead))
	} else if (Action == "store_write") {
		TimerArmNextTick(_HsEdWeb_SessionCall.Bind(SessionEpoch, _HsEdWeb_StoreWrite, Data))
	} else if (Action == "window_focus") {
		; Set at once, not deferred: the next key typed in the trigger field must
		; already reach it raw. It only flips a claim, no COM or file work.
		_HsEdWeb_SetRecording(Data)
	}
}

; Makes the statistics copy now and hands the page its result
; (metrics/engine/transfer/backup.ahk describes it).
_HsEdWeb_BackupNow(SessionEpoch) {
	global _ConfigDir
	Result := KL_Backup_Now(KL_MetricsDirFor(_ConfigDir), _ConfigDir)
	; The copy lets other threads run: the window may have closed since
	if _HsEdWeb_SessionCurrent(SessionEpoch)
		_HsEdWeb_Eval("if(window.metricsBackupResult)metricsBackupResult(" . KL_Backup_ResultJson(Result) . ")")
}

; The page sends window_focus for its trigger field only
; (common/ui/hotstring_editor/script.js): while that field has the focus it
; records a trigger, so the emulation and the hotstrings are withheld and an
; existing trigger typed there is never expanded. Every other field of the
; editor types like any application (maintainer decision of 2026-11-25).
; @param Data {Map} The message data, { focused: Boolean }.
_HsEdWeb_SetRecording(Data) {
	if !(Data is Map) || !Data.Has("focused") {
		LoggerWarn("HotstringEditor", "A trigger field focus message without its state was ignored.")
		return
	}
	; The claim (platform/input/recording_field.ahk) is held under the editor's
	; own manifest vhost, as the Linux bridge holds it under its app name.
	RecordingFieldSet(HSED_VHOST, _HsEdWeb_Truthy(Data["focused"]))
}

; Pushes the initial editor data once the page has loaded. Deferred out of the
; NavigationCompleted COM callback (SetTimer -1) so the ExecuteScript never runs
; re-entrantly inside the event callback.
_HsEdWeb_OnNavigationCompleted(SessionEpoch, Handler, Args) {
	SetTimer(_HsEdWeb_SessionCall.Bind(SessionEpoch, _HsEdWeb_PushInitData), -1)
}

_HsEdWeb_SessionCurrent(SessionEpoch) {
	global _HsEdWeb_SessionEpoch
	return SessionEpoch == _HsEdWeb_SessionEpoch
}

; Startup has no source/save authority: InitData captures the real opening
; image separately. These predicates only retain the exact native owner.
_HsEdWeb_OpeningCurrent(SessionEpoch) {
	global _HsEdWeb_Gui, _HsEdWeb_ResetDone
	return _HsEdWeb_SessionCurrent(SessionEpoch) && !_HsEdWeb_ResetDone && _HsEdWeb_Gui == 0
}

_HsEdWeb_StartupCurrent(SessionEpoch, Window) {
	global _HsEdWeb_Gui, _HsEdWeb_ResetDone
	return _HsEdWeb_SessionCurrent(SessionEpoch) && !_HsEdWeb_ResetDone && _HsEdWeb_Gui == Window
}

; Only the failed opening's own retired epoch may report its refusal.
_HsEdWeb_RefusalCurrent(SessionEpoch) {
	global _HsEdWeb_Gui, _HsEdWeb_ResetDone
	return _HsEdWeb_SessionCurrent(SessionEpoch) && _HsEdWeb_ResetDone && _HsEdWeb_Gui == 0
}

_HsEdWeb_SessionCall(SessionEpoch, Callback, Params*) {
	if !_HsEdWeb_SessionCurrent(SessionEpoch)
		return false
	Callback(Params*)
	return true
}

_HsEdWeb_PushInitData() {
	global _HsEdWeb_WebView, _HsEdWeb_OpeningSource, _HsEdWeb_SessionEpoch, _HsEdWeb_SavePending
	_HsEdWeb_SavePending := false
	if !IsSet(_HsEdWeb_WebView) || !IsObject(_HsEdWeb_WebView)
		return false
	View := _HsEdWeb_WebView
	SessionEpoch := _HsEdWeb_SessionEpoch
	Js := _HsEdWeb_InitDataJs()
	OpeningSource := _HsEdWeb_OpeningSource
	if SessionEpoch != _HsEdWeb_SessionEpoch
		|| !IsSet(_HsEdWeb_WebView) || !IsObject(_HsEdWeb_WebView)
		|| ObjPtr(View) != ObjPtr(_HsEdWeb_WebView)
		|| !_PersonalTomlOpeningSessionIdentity(OpeningSource)
		return false
	return WebView_RunScriptAsync(View, Js, "HsEditor.init",
		_HsEdWeb_InitSourceSettled.Bind(OpeningSource))
}

_HsEdWeb_InitSourceSettled(OpeningSource, Succeeded) {
	if !_PersonalTomlOpeningSessionIdentity(OpeningSource)
		return
	OpeningSource["ready"] := (Succeeded is Integer) && Succeeded == 1
}

; Evaluates JS in the page using ExecuteScriptAsync FIRE-AND-FORGET (no .await()):
; the convenience ExecuteScript() is ExecuteScriptAsync().await(), and that nested
; await loop can wedge the AHK thread. The shared observer consumes completion
; without waiting for the result.
; Returns the pending opening mode and resets it to "menu".
_HsEdWeb_TakeOpenMode() {
	global _HsEdWeb_OpenMode
	Mode := _HsEdWeb_OpenMode
	_HsEdWeb_OpenMode := "menu"
	return Mode
}

; Opens the editor on its import dialog: a window already open gets the
; dialog at once, a new one through its init payload.
; @returns {Boolean} False when WebView2 refused the opening.
_HsEdWeb_OpenImport(&FailureReason := "") {
	global _HsEdWeb_Gui, _HsEdWeb_OpenMode
	if (_HsEdWeb_Gui != 0) {
		if !_HsEdWeb_TryOpen(, &FailureReason)
			return false
		_HsEdWeb_Eval("HotstringImportWizard.open()")
		return true
	}
	_HsEdWeb_OpenMode := "import"
	if _HsEdWeb_TryOpen(, &FailureReason)
		return true
	_HsEdWeb_OpenMode := "menu"
	return false
}

_HsEdWeb_Eval(Js) {
	global _HsEdWeb_WebView
	if !IsSet(_HsEdWeb_WebView)
		return
	WebView_RunScriptAsync(_HsEdWeb_WebView, Js, "HsEditor")
}




; ==============================================================
; =====================================
; ======= 3/ Message handlers =========
; =====================================
; ==============================================================

; Persists the editor state to disk and live-reloads the affected sections.
; ``Data`` is the parsed save payload: {sections_order: [...], sections: {name ->
; {description, entries: [...]}}}. That shape already matches WritePersonalToml's
; input (a keyed sections Map + an order Array), so we forward it directly after
; attaching the meta description.
_HsEdWeb_ShowSaveFailure(Message := unset) {
	_HsEdWeb_Eval(_HsEdWeb_SaveFailureJs(Message ?? _HsEdWeb_SaveFailureText()))
}

; Why the save failed. A save must find the file as this window read it, so a file
; that was damaged then can never be saved from here: trying again is useless.
_HsEdWeb_SaveFailureText() {
	global _HsEdWeb_OpeningSource
	Source := _HsEdWeb_OpeningSource
	Content := Source is Map ? Source.Get("content", "") : ""
	Fault := Content == "" ? 0 : PersonalTomlContentFault(Content)
	if !IsObject(Fault)
		return t("editor.hotstrings.err_write")
	return Fault.Line ? StrReplace(t("editor.hotstrings.err_file_line"), "{1}", Fault.Line)
		: t("editor.hotstrings.err_file_invalid")
}

; Builds the script replacing the page's optimistic "Saved" toast with Message.
; _HsEdWeb_JsStr already returns a complete quoted literal, so it is spliced in
; bare: wrapping it in a second pair of quotes yields a SyntaxError and leaves
; the false "Saved" toast on screen (audit WVB-001).
_HsEdWeb_SaveFailureJs(Message) {
	return '(function(){const e=document.getElementById("save-toast");'
		. 'if(e){e.textContent=' . _HsEdWeb_JsStr(Message)
		. ';e.classList.add("show");}})();'
}

_HsEdWeb_ReportSaveFailure() {
	try LoggerError("HsEditor",
		"Personal-hotstring durable/live publication failed — the save did not complete.")
	Message := _HsEdWeb_SaveFailureText()
	try _HsEdWeb_ShowSaveFailure(Message)
	try NotifierSend(Message,
		Map("title", t("editor.hotstrings.save_error"), "level", "error"))
}

_HsEdWeb_DeferredSaveCompleted(OpeningSource, Added, CommitResult) {
	if !_PersonalTomlOpeningSessionCurrent(OpeningSource)
		return
	global PERSONAL_TOML_COMMIT_FAILED
	if (CommitResult == PERSONAL_TOML_COMMIT_FAILED) {
		_HsEdWeb_ReportSaveFailure()
		return
	}
	global _HsEdWeb_SavePending := false
	try LoggerSuccess("HsEditor",
		"Deferred personal hotstrings saved and reloaded.")
	_HsEdWeb_EnableAdded(Added)
}

_HsEdWeb_Save(Data) {
	global _HsEdWeb_OpeningSource, _HsEdWeb_SavePending
	_HsEdWeb_SavePending := true
	OpeningSource := _HsEdWeb_OpeningSource
	if !_PersonalTomlOpeningSessionCurrent(OpeningSource) {
		_HsEdWeb_ShowSaveFailure()
		return
	}
	if (!(Data is Map) || !Data.Has("sections_order") || !Data.Has("sections"))
		return
	order := Data["sections_order"]
	secs  := Data["sections"]
	if (!(order is Array) || !(secs is Map))
		return

	WriteData := Map(
		"meta_description", t("editor.hotstrings.meta_desc"),
		"sections_order", order,
		"sections", secs,
	)

	try LoggerStart("HsEditor", "Saving personal hotstrings ({1} section(s))…", order.Length)
	; Sections this save creates are switched on once it has committed.
	Added := HS_PersonalSectionsAdded(ReadPersonalToml(true)["sections_order"], order)
	global PERSONAL_TOML_COMMIT_FAILED, PERSONAL_TOML_COMMIT_DEFERRED
	CommitResult := PersonalTomlCommitAndReload(WriteData,
		0, 0, 0, 0, 0, _HsEdWeb_DeferredSaveCompleted.Bind(OpeningSource, Added), OpeningSource)
	if (CommitResult == PERSONAL_TOML_COMMIT_FAILED) {
		_HsEdWeb_ReportSaveFailure()
		return
	}
	if (CommitResult == PERSONAL_TOML_COMMIT_DEFERRED) {
		try LoggerInfo("HsEditor", "Personal-hotstring publication was deferred behind an active writer; the newest full snapshot will be committed next.")
		return
	}
	if !_PersonalTomlOpeningSessionCurrent(OpeningSource)
		return
	_HsEdWeb_SavePending := false
	try LoggerSuccess("HsEditor", "Personal hotstrings saved and reloaded.")
	_HsEdWeb_EnableAdded(Added)
}

; A section the user has just created is meant to be used: enable it.
_HsEdWeb_EnableAdded(Added) {
	if !Added.Length
		return true
	Reason := "refused"
	try {
		if HS_EnableNewPersonalSections(Added) {
			try LoggerSuccess("HsEditor", "{1} new personal section(s) enabled.", Added.Length)
			return true
		}
	} catch as Err
		Reason := Err.Message
	try LoggerError("HsEditor", "The {1} new personal section(s) could not be enabled ({2}); enable them from the tray.",
		Added.Length, Reason)
	try NotifierSend(t("editor.hotstrings.err_write"),
		Map("title", t("editor.hotstrings.save_error"), "level", "error"))
	return false
}

; Persists a single UI preference. The frontend uses its own key names
; (view / side_form / auto_close / default_section); map them onto the
; [personal_editor] keys the tray menu also reads.
_HsEdWeb_SavePref(Data) {
	if (!(Data is Map) || !Data.Has("key"))
		return
	key := Data["key"]
	val := Data.Has("value") ? Data["value"] : ""
	if (key == "view") {
		_EditorPrefSet("view", String(val))
	} else if (key == "side_form") {
		_EditorPrefSet("side_form", _HsEdWeb_Truthy(val) ? "1" : "0")
	} else if (key == "auto_close") {
		_EditorPrefSet("close_on_add", _HsEdWeb_Truthy(val) ? "1" : "0")
	} else if (key == "default_section") {
		_EditorPrefSet("default_section", String(val))
	}
}

; The page call that says why a request was refused.
; @param {String} FunctionName The window function the page listens on.
; @param {String} Reason An id of the closed log vocabulary.
_HsEdWeb_RefusalJs(FunctionName, Reason) {
	return "window." . FunctionName . '({"ok":false,"reason":' . _HsEdWeb_JsStr(Reason) . "})"
}

; Answers a new hotstring's form with the clipboard text (the page asks when the
; user opens the form, common/ui/hotstring_editor/clipboard_prefill.js). What a
; password manager marked as concealed is refused before it is read, and no
; clipboard text reaches the log.
_HsEdWeb_NewClipboard(Data) {
	_HsEdWeb_Eval(_HsEdWeb_NewClipboardJs(Data))
}

; @param {Map} Data { max_chars: Integer }.
; @returns {String} The page call carrying the text, or why there is none.
_HsEdWeb_NewClipboardJs(Data) {
	MaxChars := (Data is Map) ? Data.Get("max_chars", 0) : 0
	Reason := "invalid_request"
	if (MaxChars is Number) && MaxChars >= 1 {
		Text := CB_ReadForDisplay(&Reason)
		; UTF-16 units: a text of rarer characters counts twice, still a long one.
		if Reason == "" && StrLen(Text) > MaxChars
			Reason := "too_long"
	}
	if Reason != "" {
		try LoggerDebug("HsEditor", "A new hotstring starts empty: clipboard {1}.", Reason)
		return _HsEdWeb_RefusalJs("newEntryClipboard", Reason)
	}
	return "window.newEntryClipboard({ok:true,text:" . _HsEdWeb_JsStr(Text) . "})"
}

; Saves an export where the user chooses (the page builds the text,
; common/ui/hotstring_editor/library_export.js) and says how it ended.
; @param {Map} Data { name: String, content: String }.
; @param {Func} PickFn (DefaultName) -> chosen path or "".
_HsEdWeb_ExportFile(Data, PickFn := _HsEdWeb_PickExportPath) {
	_HsEdWeb_Eval(_HsEdWeb_ExportFileJs(Data, PickFn))
}

_HsEdWeb_ExportFileJs(Data, PickFn) {
	Export := (Data is Map) ? Data : Map()
	Name := Export.Get("name", ""), Content := Export.Get("content", "")
	if !(Name is String) || Name == "" || !(Content is String) || Content == "" {
		try LoggerWarn("HsEditor", "An export without its name or its content was refused.")
		return _HsEdWeb_RefusalJs("exportResult", "invalid_request")
	}
	; The page proposes one file name, never a folder.
	Path := PickFn.Call(RegExReplace(RegExReplace(Name, '[\x00-\x1f/\\:*?"<>|]', "_"), "^[.\s]+", "_"))
	if Path == ""
		return _HsEdWeb_RefusalJs("exportResult", "cancelled")
	if !FSWrite(Path, Content) {
		try LoggerError("HsEditor", "The hotstring export could not be written.")
		return _HsEdWeb_RefusalJs("exportResult", "save_failed")
	}
	try LoggerSuccess("HsEditor", "Hotstrings exported ({1} character(s)).", StrLen(Content))
	return "window.exportResult({ok:true,path:" . _HsEdWeb_JsStr(Path) . "})"
}

; The editor's own file (drafts, earlier versions), beside the personal
; hotstrings it belongs to. One text the page writes whole; no engine loads it.
_HsEdWeb_StorePath() {
	return RegExReplace(PersonalTomlPath(), "i)\.toml$", "") . ".editor.json"
}

_HsEdWeb_StoreRead() {
	_HsEdWeb_Eval(_HsEdWeb_StoreReadJs(_HsEdWeb_StorePath()))
}

; A file that cannot be read is said so, never taken for an empty one.
_HsEdWeb_StoreReadJs(Path) {
	Source := FSReadWithStatus(Path)
	if Source["status"] == FS_STATUS_ERROR {
		try LoggerError("HsEditor", "The editor's drafts and versions could not be read.")
		return _HsEdWeb_RefusalJs("editorStore", "unreadable")
	}
	return "window.editorStore({ok:true,content:" . _HsEdWeb_JsStr(Source["content"]) . "})"
}

_HsEdWeb_StoreWrite(Data, Path := "") {
	global _HsEdWeb_SavePending
	Content := (Data is Map) ? Data.Get("content", "") : ""
	if !(Content is String) || Content == "" {
		try LoggerWarn("HsEditor", "A write of the editor's drafts and versions without its text was refused.")
		return false
	}
	if Path == ""
		Path := _HsEdWeb_StorePath()
	Present := FSReadWithStatus(Path)
	if _HsEdWeb_SavePending && Present["status"] == FS_STATUS_OK
		Content := _HsEdWeb_KeepDrafts(Present["content"], Content)
	; Staged beside the file, then moved over it: a crash leaves one whole text.
	if FSWriteIfUnchanged(Path, Content, Present)["committed"]
		return true
	try LoggerError("HsEditor", "The editor's drafts and versions could not be written.")
	; The page has closed its form and lists the draft already.
	_HsEdWeb_Eval("showAlert(" . _HsEdWeb_JsStr(t("editor.hotstrings.save_error")) . ")")
	return false
}

; The drafts file the page asks to write, holding again every draft of the present
; one that the new text drops. The page forgets a draft as soon as it has sent its
; save; used while that save is not written, the only copy stays. The shared Lua
; editor does the same (keep_drafts).
; @param Current {String} The present drafts file.
; @param Proposed {String} The text the page sends.
; @returns {String} Proposed itself when it drops nothing or either is no drafts file.
_HsEdWeb_KeepDrafts(Current, Proposed) {
	try {
		Before := _HsEdWeb_DraftsOf(Current, &_Unused), After := _HsEdWeb_DraftsOf(Proposed, &List)
	} catch
		return Proposed
	Present := Map(), Drafts := "", Restored := false
	for Draft in After {
		Present[_HsEdWeb_DraftIdentity(Draft)] := true
		Drafts .= "," . Draft["text"]
	}
	for Draft in Before {
		if Present.Has(_HsEdWeb_DraftIdentity(Draft))
			continue
		Drafts .= "," . Draft["text"], Restored := true
	}
	if !Restored
		return Proposed
	return SubStr(Proposed, 1, List["start"] - 1) . "[" . SubStr(Drafts, 2) . "]" . SubStr(Proposed, List["start"] + List["length"])
}

; The drafts of a drafts file, each with its own text; List is where they stand.
; Throws for a text that is no drafts file.
_HsEdWeb_DraftsOf(Text, &List) {
	List := JsonObjectMemberSpans(Text)["drafts"]
	return JsonArrayElementSpans(List["text"])
}

; A draft is the same one when it was made at the same time in the same section.
_HsEdWeb_DraftIdentity(Draft) {
	Value := Draft["value"]
	try return Value["at"] . "`n" . Value["section"]
	return Draft["text"]
}

; S16 asks before overwriting.
_HsEdWeb_PickExportPath(DefaultName) {
	return Ui_FileSelect("S16", A_MyDocuments . "\" . DefaultName, t("editor.hotstrings.export"), "JSON (*.json)")
}

; Closes the editor window (frontend "close" button / Esc).
_HsEdWeb_Close(ExpectedWindow := unset) {
	global _HsEdWeb_Gui, _HsEdWeb_SessionEpoch
	PreviousCritical := Critical("On")
	try {
		Window := IsSet(ExpectedWindow) ? ExpectedWindow : _HsEdWeb_Gui
		; Closed before its window is made (0), an opening ends all the same.
		if _HsEdWeb_Gui != Window
			return false
		SessionEpoch := _HsEdWeb_SessionEpoch
	} finally Critical(PreviousCritical)
	if !_HsEdWeb_Reset(SessionEpoch, Window)
		return false
	; Reset detached this exact GUI before any unsubscribe/Close could reenter.
	try Window.Destroy()
	return true
}




; ==============================================================
; ===================================
; ======= 4/ initData source ========
; ===================================
; ==============================================================

; Builds the window.initData({...}) call from the on-disk personal hotstrings.
; Pivots ReadPersonalToml's keyed sections Map + order Array into the frontend's
; ordered sections array, passes the shared hidden strict flag through,
; drops the AHK-only line_index field,
; and emits per-entry priority ONLY when set (absent == inherit), then attaches
; the seven UI prefs.
_HsEdWeb_InitDataJs() {
	global _HsEdWeb_OpeningSource, _HsEdWeb_SessionEpoch, _HsEdWeb_Gui, _HsEdWeb_PendingIntentJs
	SessionEpoch := _HsEdWeb_SessionEpoch
	Window := IsSet(_HsEdWeb_Gui) ? _HsEdWeb_Gui : 0
	OpeningSource := Map()
	data := ReadPersonalToml(false, OpeningSource)
	if SessionEpoch == _HsEdWeb_SessionEpoch
		&& Window is Gui && IsSet(_HsEdWeb_Gui) && _HsEdWeb_Gui is Gui
		&& ObjPtr(Window) == ObjPtr(_HsEdWeb_Gui) {
		OpeningSource["kind"] := "webview"
		OpeningSource["epoch"] := SessionEpoch
		OpeningSource["window"] := Window
		OpeningSource["ready"] := false
		_HsEdWeb_OpeningSource := OpeningSource
	}
	order   := data.Has("sections_order") ? data["sections_order"] : []
	secMap  := data.Has("sections") ? data["sections"] : Map()

	secsJs := "", firstSec := true
	for _, name in order {
		if (name == "-" || name == "")
			continue
		sec     := secMap.Has(name) ? secMap[name] : Map()
		desc    := sec.Has("description") ? sec["description"] : name
		entries := sec.Has("entries") ? sec["entries"] : []

		entriesJs := "", firstEntry := true
		for _, e in entries {
			entry := "{trigger:" . _HsEdWeb_JsStr(e.Has("trigger") ? e["trigger"] : "")
				. ",output:" . _HsEdWeb_JsStr(e.Has("output") ? e["output"] : "")
				. ",is_word:" . ((e.Has("is_word") && e["is_word"]) ? "true" : "false")
				. ",auto_expand:" . ((e.Has("auto_expand") && e["auto_expand"]) ? "true" : "false")
				. ",is_case_sensitive:" . ((e.Has("is_case_sensitive") && e["is_case_sensitive"]) ? "true" : "false")
				. ",final_result:" . ((e.Has("final_result") && e["final_result"]) ? "true" : "false")
				. ",is_case_sensitive_strict:" . ((e.Has("is_case_sensitive_strict") && e["is_case_sensitive_strict"]) ? "true" : "false")
			if (e.Has("priority") && e["priority"] != "")
				entry .= ",priority:" . e["priority"]
			; The opt-in output template, sent only when set so the page writes it back.
			if (e.Has("template") && e["template"])
				entry .= ",template:true"
			; An entry turned off in the editor, sent only when off.
			if (e.Has("enabled") && !e["enabled"])
				entry .= ",enabled:false"
			; The other results of the entry and how one is taken.
			if e.Has("alternatives") {
				resultsJs := ""
				for item in e["alternatives"]
					resultsJs .= (A_Index == 1 ? "" : ",") . _HsEdWeb_JsStr(item)
				entry .= ",alternatives:[" . resultsJs . "]"
			}
			if e.Has("pick")
				entry .= ",pick:" . _HsEdWeb_JsStr(e["pick"])
			; An action entry's fields, erase_trigger only when the trigger is kept.
			if e.Has("action") {
				entry .= ",action:" . _HsEdWeb_JsStr(e["action"])
				if e.Has("workflow")
					entry .= ",workflow:" . _HsEdWeb_JsStr(e["workflow"])
				if (e.Has("erase_trigger") && !e["erase_trigger"])
					entry .= ",erase_trigger:false"
			}
			entry .= "}"
			entriesJs .= (firstEntry ? "" : ",") . entry
			firstEntry := false
		}

		secObj := "{name:" . _HsEdWeb_JsStr(name)
			. ",description:" . _HsEdWeb_JsStr(desc)
			. ",entries:[" . entriesJs . "]}"
		secsJs .= (firstSec ? "" : ",") . secObj
		firstSec := false
	}

	; The page knows its displays, and draws its first one for a name it does not know.
	view      := _EditorPrefGet("view", "")
	sideForm  := (_EditorPrefGet("side_form", "1") == "1") ? "true" : "false"
	autoClose := _EditorCloseOnAddEnabled() ? "true" : "false"
	defSec    := _EditorPrefGet("default_section", "")
	defSecJs  := (defSec == "") ? "null" : _HsEdWeb_JsStr(defSec)
	defPrio   := _GetSharedPersonalDefault()
	defPrioJs := IsNumber(defPrio) ? defPrio : "null"

	js := "window.initData({sections:[" . secsJs . "]"
		. ",trigger_char:" . _HsEdWeb_JsStr(_HsEdWeb_TriggerChar())
		. ",star:" . _HsEdWeb_JsStr(Chr(0x2605))
		. ",view:" . _HsEdWeb_JsStr(view)
		. ",side_form:" . sideForm
		. ",auto_close:" . autoClose
		. ",default_section:" . defSecJs
		. ",default_priority:" . defPrioJs
		. ",open_mode:" . _HsEdWeb_JsStr(_HsEdWeb_TakeOpenMode())
		. ",intent:" . (_HsEdWeb_PendingIntentJs == "" ? "null" : _HsEdWeb_PendingIntentJs)
		. ",platform:" . _HsEdWeb_JsStr("windows")
		. ",actions:" . _HsEdWeb_ChoicesJs(GestureHotstringActionChoices())
		. ",workflows:" . _HsEdWeb_ChoicesJs(_HsEdWeb_WorkflowChoices())
		; The tools the import dialog names first: existence checks only.
		. ",import_detected:" . ImportDetection_PayloadJson()
		. "})"
	; One palette request opens one form, never every later opening's.
	_HsEdWeb_PendingIntentJs := ""
	return js
}

/**
 * Opens the personal editor on a request: the hotstring palette's new hotstring,
 * filled with its trigger and text, or existing one by its trigger; or the
 * shortcut's new hotstring with the selected text (source "selection"). An open
 * editor keeps its document and opens the form there.
 * @param {String} IntentJs The request as JSON: {"kind","trigger","output"?,"source"?,"too_long"?}.
 * @returns {Boolean} Whether the editor is open.
 */
HsEdWeb_OpenWithIntent(IntentJs) {
	global _HsEdWeb_Gui, _HsEdWeb_PendingIntentJs
	if !(IntentJs is String) || IntentJs == ""
		throw ValueError("The editor request of the palette is empty.")
	if (_HsEdWeb_Gui != 0) {
		_HsEdWeb_Eval("if(window.openIntent)window.openIntent(" . IntentJs . ")")
		return OpenPersonalEditor()
	}
	_HsEdWeb_PendingIntentJs := IntentJs
	Opened := OpenPersonalEditor()
	if !Opened
		_HsEdWeb_PendingIntentJs := ""
	return Opened
}

; The workflows an entry may run; none when the store refused its file, which
; WorkflowsChoices has told the user.
_HsEdWeb_WorkflowChoices() {
	Choices := WorkflowsChoices()
	return IsObject(Choices) ? Choices : []
}

; The {value, label} rows script.js fillActionSelect reads, as a JS array.
; @param {Array} Choices Maps "value", "label".
; @returns {String}
_HsEdWeb_ChoicesJs(Choices) {
	Rows := []
	for Choice in Choices
		Rows.Push("{value:" . _HsEdWeb_JsStr(Choice["value"]) . ",label:" . _HsEdWeb_JsStr(Choice["label"]) . "}")
	return "[" . ArrayJoin(Rows, ",") . "]"
}

; The display trigger character: the user's configured magic key (the frontend
; renders ★ as this), falling back to the canonical star.
_HsEdWeb_TriggerChar() {
	if (IsSet(ScriptInformation) && ScriptInformation is Map && ScriptInformation.Has("MagicKey")
		&& ScriptInformation["MagicKey"] != "")
		return ScriptInformation["MagicKey"]
	return Chr(0x2605)
}

; Builds the seed script injected before page scripts: the i18n base URL (served
; via the virtual host) and the active locale, consumed by the shared i18n.js.
_HsEdWeb_I18nSeed() {
	global HSED_VHOST, _I18nLocale
	loc := IsSet(_I18nLocale) ? _I18nLocale : "en"
	return "window.__i18n_base='https://" . HSED_VHOST . "/core/i18n/data/locales/';"
		. "window._i18n_locale='" . loc . "';"
		. ReadingPrefs_SeedScript()
}

; Virtual-host URL for the editor's index.html (served from _SharedDir via
; HSED_VHOST). A per-open cache-buster forces a fresh document each launch
; (WebView2 caches virtual-host resources); the page's own ?v= queries on
; script.js/style.css refresh those when they change.
_HsEdWeb_HtmlUrl() {
	global HSED_VHOST
	return "https://" . HSED_VHOST . "/ui/hotstring_editor/index.html?cb=" . A_TickCount
}




; ==============================================================
; =============================
; ======= 5/ Utilities ========
; =============================
; ==============================================================

; Coerces a JSON-decoded value to a boolean (JsonParse may yield 0/1, as numbers
; or as text, or the strings "true"/"false").
_HsEdWeb_Truthy(v) {
	return v == 1 || v == "true"
}

; Escapes a string for safe injection into a JS double-quoted literal.
_HsEdWeb_JsStr(s) {
	return JsonStringLiteral(s)
}

_HsEdWeb_OnResize(GuiObj, MinMax, Width, Height) {
	global _HsEdWeb_Controller
	if (MinMax == -1)
		return
	if IsSet(_HsEdWeb_Controller)
		try WebView_FitToWindow(_HsEdWeb_Controller)
}

; Window-close (X / Alt+F4): drop the controller, clear the singleton sentinel.
_HsEdWeb_OnClose(Window, *) {
	return _HsEdWeb_Close(Window)
}

; Tears down the WebView2 controller + host state (NOT the Gui — callers decide
; whether to destroy the window). Idempotent: a second call (e.g. the JS "close"
; message and the native Gui "Close" event both firing for the same teardown) is
; a true no-op instead of touching the globals again.
_HsEdWeb_Reset(ExpectedEpoch := unset, ExpectedWindow := unset) {
	global _HsEdWeb_Gui, _HsEdWeb_Controller, _HsEdWeb_WebView, _HsEdWeb_MsgSub, _HsEdWeb_NavSub
	global _HsEdWeb_ResetDone, _HsEdWeb_SessionEpoch, _HsEdWeb_OpeningSource

	PreviousCritical := Critical("On")
	try {
		if IsSet(ExpectedEpoch) && ExpectedEpoch != _HsEdWeb_SessionEpoch
			return false
		if IsSet(ExpectedWindow) && _HsEdWeb_Gui != ExpectedWindow
			return false
		if _HsEdWeb_ResetDone
			return false
		; Retain every old reference before removing its globals. No COM release,
		; source-map finalization or native Destroy runs in this RAM transaction.
		RetiredWindow := _HsEdWeb_Gui
		RetiredOpeningSource := _HsEdWeb_OpeningSource
		if IsSet(_HsEdWeb_Controller)
			RetiredController := _HsEdWeb_Controller
		if IsSet(_HsEdWeb_WebView)
			RetiredView := _HsEdWeb_WebView
		if IsSet(_HsEdWeb_MsgSub)
			RetiredMsgSub := _HsEdWeb_MsgSub
		if IsSet(_HsEdWeb_NavSub)
			RetiredNavSub := _HsEdWeb_NavSub
		_HsEdWeb_ResetDone := true
		_HsEdWeb_SessionEpoch += 1
		_HsEdWeb_Gui := 0
		_HsEdWeb_OpeningSource := false
		_HsEdWeb_MsgSub := unset
		_HsEdWeb_NavSub := unset
		_HsEdWeb_Controller := unset
		_HsEdWeb_WebView := unset
	} finally Critical(PreviousCritical)

	; A closed editor's trigger field records nothing: give the keys back.
	RecordingFieldSet(HSED_VHOST, false)

	; Release subscriptions while their exact controller is still alive. These
	; callouts may open another editor; no old frame writes globals afterward.
	try RetiredMsgSub := unset
	try RetiredNavSub := unset
	if IsSet(RetiredController)
		try RetiredController.Close()
	return true
}
