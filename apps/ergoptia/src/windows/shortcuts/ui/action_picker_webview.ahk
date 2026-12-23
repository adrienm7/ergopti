; shortcuts/ui/action_picker_webview.ahk

; ==============================================================================
; MODULE: Action Picker WebView2 Host
; DESCRIPTION:
; Renders the action chooser on Windows via WebView2, loading the shared frontend
; at _shared/ui/action_picker/ so the AHK and Hammerspoon drivers show an
; identical searchable, categorised picker. It is the only UI of
; ShowActionPicker (shortcuts/ui/action_picker/init.ahk): without WebView2 the picker
; refuses with the shared message (maintainer decision 2026-11-21).
;
; FEATURES & RATIONALE:
; 1. Shared frontend — same index.html/script.js/style.css as macOS, resolved
;    through a virtual-host mapping over _SharedDir (file:// is an opaque origin
;    that breaks the JS->AHK channel, so the document is served over https).
; 2. Caller-agnostic — _ActPickWeb_TryOpen takes a pre-built action list
;    ({Id,Label,Cat}) + the OnConfirm callback that every ShowActionPicker call
;    site already supplies; the synthetic "native" pick maps back to "".
; 3. Safe teardown — subscription handles are released BEFORE Controller.Close()
;    (their __Delete unsubscribes on the live controller; reversing the order
;    raises a COM error that, uncaught in the Close thread, quits the script).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\core\ui\engine\webview\reading_preferences.ahk





; ===================================
; ===================================
; ======= 1/ Lifecycle / open =======
; ===================================
; ===================================

; Singleton window + WebView2 plumbing. Subscription handles live in globals so
; the binding does not GC them; they are released BEFORE Controller.Close() in
; _ActPickWeb_Reset.
global _ActPickWeb_Gui        := 0
global _ActPickWeb_Controller := unset
global _ActPickWeb_WebView    := unset
global _ActPickWeb_MsgSub     := unset
global _ActPickWeb_NavSub     := unset
; True once _ActPickWeb_Reset() has torn the controller down. _ActPickWeb_Close()
; (and therefore Reset()) is reachable from THREE independent triggers for the
; same window — the native Gui Close event, the frontend "cancel" message, and
; the frontend "confirm" message (_ActPickWeb_Confirm) — plus a re-open of the
; singleton while one is already showing (_ActPickWeb_TryOpen). A second pass's
; unsubscribe line calls remove_WebMessageReceived via ComCall against a
; CoreWebView2 pointer already invalidated by the first pass's
; Controller.Close() — a genuine SEH access violation no AHK try/catch can
; intercept (see ../../hotstrings/ui/personal_toml_editor_webview.ahk _HsEdWeb_ResetDone for the
; crash this mirrors). The flag makes the second call a true no-op instead.
global _ActPickWeb_ResetDone  := false
global _ActPickWeb_SubscriptionOwner := 0
global _ActPickWeb_RetiredHosts := []
global _ActPickWeb_SessionEpoch := 0
global _ActPickWeb_ProgramOwner := 0
global _ActPickWeb_ProgramPacket := Map("unavailable", true)
global _ActPickWeb_ProgramDebt := []
global _ActPickWeb_ProgramCapturing := false
global _ActPickWeb_ProgramRetiring := false
global _ActPickWeb_Confirming := false

; The chosen-action callback + the init payload captured at open time.
global _ActPickWeb_OnConfirm  := 0
global _ActPickWeb_InitJs     := ""
; A slot picker's step after a committed pick (ShowActionPicker's Slot), or 0:
; its OnConfirm then runs while the window is still open.
global _ActPickWeb_AfterClose := 0

; Virtual host that maps to _SharedDir so the document and its relative assets
; (style.css, ../i18n.js) and the locale fetch all resolve over https.
global ACTPICK_VHOST             := "ergopti.actionpicker"
global ACTPICK_HOST_ACCESS_ALLOW := 1

; Window geometry — mirrors the macOS picker panel.
global ACTPICK_WIDTH  := 460
global ACTPICK_HEIGHT := 560

; Shows the action picker in a WebView2 window. There is no native form: an
; unavailable or failed WebView2 shows the shared refusal. Returns true when the
; picker opened or a newer request consumed this one, false when it was refused.
; Items is an ordered array of headings ({ Type:"heading", Level, Text }) and
; actions ({ Type:"action", Id, Label }); Current is the assigned id ("" means the
; synthetic native pick); OnConfirm(id) is invoked with the chosen id. With
; AfterClose, OnConfirm commits the pick before the window closes: the integer
; 1 closes it and then calls AfterClose(id), anything else keeps it open.
_ActPickWeb_TryOpen(Title, Current, Items, OnConfirm, ShowNative := false, BindingId := "", AfterClose := 0) {
	global _ActPickWeb_Gui, _ActPickWeb_Controller, _ActPickWeb_WebView
	global _ActPickWeb_MsgSub, _ActPickWeb_NavSub, _ActPickWeb_OnConfirm, _ActPickWeb_InitJs
	global _ActPickWeb_ResetDone, _ActPickWeb_SessionEpoch, _ActPickWeb_AfterClose
	global _VendorDir, _SharedDir

	EntryEpoch := _ActPickWeb_SessionEpoch
	_ActPickWeb_RetryRetiredHosts()
	if _ActPickWeb_SessionEpoch != EntryEpoch
		return true
	if !WebView_RequireAvailable("action picker")
		return false

	; Singleton — a second open replaces the previous picker (its callback is
	; superseded): only one picker ever shows.
	if (_ActPickWeb_Gui != 0) {
		RetiredEpoch := _ActPickWeb_SessionEpoch + !_ActPickWeb_ResetDone
		_ActPickWeb_Close()
		; Native retirement can admit a newer public request. This older
		; replacement must not publish another picker over that successor.
		if _ActPickWeb_SessionEpoch != RetiredEpoch || _ActPickWeb_Gui != 0
			return true
	}
	_ActPickWeb_SessionEpoch += 1
	SessionEpoch := _ActPickWeb_SessionEpoch
	_ActPickWeb_ResetDone := false

	_ActPickWeb_OnConfirm := OnConfirm
	_ActPickWeb_AfterClose := AfterClose
	_ActPickWeb_ProgramCapture()
	_ActPickWeb_InitJs    := _ActPickWeb_BuildInitJs(Title, Current, Items, ShowNative, BindingId)

	g := Gui_Create("+Resize +MinSize360x360", Title)
	; WM_CREATE runs inside the constructor, before its Gui can be published.
	; A public successor admitted there owns the singleton from now on.
	if !_ActPickWeb_SessionCurrent(SessionEpoch) {
		g.Destroy()
		return true
	}
	g.BackColor := WebView_PageBackground()
	g.MarginX   := 0
	g.MarginY   := 0
	Placeholder := g.Add("Text", "x0 y0 w" . ACTPICK_WIDTH . " h" . ACTPICK_HEIGHT, "")
	g.OnEvent("Close", _ActPickWeb_SessionCall.Bind(SessionEpoch, _ActPickWeb_OnClose))
	g.OnEvent("Size",  _ActPickWeb_SessionCall.Bind(SessionEpoch, _ActPickWeb_OnResize))

	; Native Show can dispatch Close before returning. Its existing handler
	; must already own this exact window so cancellation can destroy it.
	Admitted := false
	PreviousCritical := Critical("On")
	try {
		if _ActPickWeb_SessionCurrent(SessionEpoch) && !_ActPickWeb_ResetDone {
			_ActPickWeb_Gui := g
			Admitted := true
		}
	} finally Critical(PreviousCritical)
	if !Admitted {
		g.Destroy()
		return true
	}
	; Show BEFORE creating the control — a hidden Gui has a zero client rect, so
	; the control lays out blank and never recovers.
	g.Show("w" . ACTPICK_WIDTH . " h" . ACTPICK_HEIGHT . " Center")
	if !_ActPickWeb_StartupCurrent(SessionEpoch, g) {
		try g.Destroy()
		return true
	}

	loader := _VendorDir . "\64bit\WebView2Loader.dll"
	Installed := false, Host := 0
	try {
		try {
			; Environment boot and controller creation both pump native Close.
			; Keep the returned resources private until this session admits them.
			Controller := WebView2.create(Placeholder.Hwnd, , WebView_SharedEnvironment(loader))
		} catch as Err {
			if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
				return true
			try LoggerError("ActionPicker", "WebView2 create failed: {1}.", Err.Message)
			if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
				return true
			ClosedForRefusal := _ActPickWeb_Close(g, SessionEpoch)
			; Cleanup may admit a successor; only this exact failed opening
			; refuses, a newer one speaks for itself.
			return ((ClosedForRefusal is Integer) && ClosedForRefusal == 1
				&& _ActPickWeb_SessionEpoch == SessionEpoch + 1
				&& _ActPickWeb_ResetDone && _ActPickWeb_Gui == 0)
				? WebView_RefuseUnavailable("action picker", Err.Message) : true
		}
		if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
			return true
		View := Controller.CoreWebView2
		if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
			return true
		Host := _ActPickWeb_BeginSubscriptions(SessionEpoch, g, Controller, View)
		if !IsObject(Host)
			return true

		try {
			s := View.Settings
			if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
				return true
			s.AreDevToolsEnabled := false
			if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
				return true
			s.AreDefaultContextMenusEnabled := false
			if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
				return true
			s.IsStatusBarEnabled := false
			if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
				return true
			s.AreBrowserAcceleratorKeysEnabled := false
			if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
				return true
			s.IsSwipeNavigationEnabled := false
		}
		if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
			return true

		if !_ActPickWeb_Subscribe(Host, "message", _ActPickWeb_OnWebMessage.Bind(SessionEpoch))
			return true
		if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
			return true
		if !_ActPickWeb_Subscribe(Host, "navigation", _ActPickWeb_OnNavigationCompleted.Bind(SessionEpoch))
			return true
		if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
			return true
		try View.SetVirtualHostNameToFolderMapping(ACTPICK_VHOST, _SharedDir, ACTPICK_HOST_ACCESS_ALLOW)
		if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
			return true
		ReadingPrefs_Track(View)
		try View.AddScriptToExecuteOnDocumentCreated(_ActPickWeb_I18nSeed())

		; Publish only RAM references. Local subscription aliases are withdrawn in
		; this transaction so Close can unsubscribe before closing the controller.
		PreviousCritical := Critical("On")
		try {
			if _ActPickWeb_StartupCurrent(SessionEpoch, g) {
				_ActPickWeb_Controller := Controller
				_ActPickWeb_WebView := View
				_ActPickWeb_MsgSub := Host.message
				_ActPickWeb_NavSub := Host.navigation
				Installed := true
			}
		} finally Critical(PreviousCritical)
		if !Installed || !_ActPickWeb_StartupCurrent(SessionEpoch, g)
			return true

		; Navigation may synchronously deliver lifecycle messages. It follows
		; publication, while every COM use still retains this frame's own view.
		try View.Navigate(_ActPickWeb_HtmlUrl())
		if !_ActPickWeb_StartupCurrent(SessionEpoch, g)
			return true
		try Controller.Fill()
		if _ActPickWeb_StartupCurrent(SessionEpoch, g) {
			WebView_TakeFocus(Controller)
			if _ActPickWeb_StartupCurrent(SessionEpoch, g)
				try LoggerSuccess("ActionPicker", "Action picker shown via WebView2 ({1} item(s)).", Items.Length)
		}
		return true
	} finally {
		if !Installed {
			; A revoked open is consumed: never Reset a replacement or refuse
			; after the user canceled.
			if IsObject(Host) {
				DestroyFailedHost := _ActPickWeb_StartupCurrent(SessionEpoch, g)
				try _ActPickWeb_Reset(DestroyFailedHost, g, , SessionEpoch)
				catch Any as CleanupFailure
					try LoggerWarn("ActionPicker", "Failed browser cleanup remains pending (error_type={1}).", Type(CleanupFailure))
				_ActPickWeb_RetireSubscriptionHost(Host)
			} else if IsSet(Controller) {
				try Controller.Close()
				catch as Err
					try LoggerError("ActionPicker", "Retired browser cleanup failed: {1}.", Err.Message)
			}
		}
	}
}





; ====================================
; ====================================
; ======= 2/ JS <-> AHK bridge =======
; ====================================
; ====================================

; A subscription is returned after add_Event has pumped native messages. The
; exact host retains its HWND/controller until that returned handle is released.
_ActPickWeb_BeginSubscriptions(Epoch, Window, Controller, View) {
	global _ActPickWeb_SubscriptionOwner
	Host := {epoch: Epoch, gui: Window, controller: Controller, view: View, message: 0,
		navigation: 0, in_flight: false, retired: false, closing: false, closed: false, destroy: false}
	PreviousCritical := Critical("On")
	try {
		if !_ActPickWeb_StartupCurrent(Epoch, Window) || IsObject(_ActPickWeb_SubscriptionOwner)
			return 0
		_ActPickWeb_SubscriptionOwner := Host
		return Host
	} finally Critical(PreviousCritical)
}

_ActPickWeb_Subscribe(Host, Kind, Handler) {
	global _ActPickWeb_SubscriptionOwner
	PreviousCritical := Critical("On")
	try {
		if Host.retired || _ActPickWeb_SubscriptionOwner != Host
				|| !_ActPickWeb_StartupCurrent(Host.epoch, Host.gui)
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
			Current := !Host.retired && _ActPickWeb_SubscriptionOwner == Host
				&& _ActPickWeb_StartupCurrent(Host.epoch, Host.gui)
		} finally Critical(PreviousCritical)
	}
	; Preserve the original SDK error at the public picker's caller. A retired
	; constructor consumes its late failure without reviving a canceled session.
	if Failed && Current && !Host.retired
		throw FailureValue
	if Host.retired
		_ActPickWeb_RetryRetiredHosts()
	if Failed
		try LoggerError("ActionPicker", "Browser subscription failed (error_type={1}).", FailureType)
	return !Failed && Current && !Host.retired
}

_ActPickWeb_RetireSubscriptionHost(Host) {
	global _ActPickWeb_RetiredHosts
	PreviousCritical := Critical("On")
	try {
		if !IsObject(Host.gui)
			return
		Host.retired := true
		Found := false
		for Pending in _ActPickWeb_RetiredHosts
			if Pending == Host
				Found := true
		if !Found
			_ActPickWeb_RetiredHosts.Push(Host)
	} finally Critical(PreviousCritical)
	; Hide can pump a replacement; all subsequent operations use this old record.
	if Host.destroy
		try Host.gui.Hide()
	_ActPickWeb_RetryRetiredHosts()
}

_ActPickWeb_RetryRetiredHosts() {
	global _ActPickWeb_RetiredHosts
	PreviousCritical := Critical("On")
	try Pending := _ActPickWeb_RetiredHosts.Clone()
	finally Critical(PreviousCritical)
	for Host in Pending {
		PreviousCritical := Critical("On")
		try {
			if Host.in_flight || Host.closing
				continue
			Host.closing := true
		} finally Critical(PreviousCritical)
		Settled := false, Destroyed := false, Recheck := false
		try {
			Host.message := 0
			Host.navigation := 0
			if !Host.closed {
				Host.controller.Close()
				Host.closed := true
			}
			if Host.destroy {
				Host.gui.Destroy()
				Destroyed := true
			}
			Settled := true
		} catch Any as Failure {
			try LoggerWarn("ActionPicker", "Browser retirement remains pending (error_type={1}).", Type(Failure))
		} finally {
			Window := Host.gui, Controller := Host.controller, View := Host.view
			PreviousCritical := Critical("On")
			try {
				Host.closing := false
				if Settled && Host.destroy && !Destroyed
					Recheck := true
				else if Settled {
					Host.gui := 0, Host.controller := 0, Host.view := 0
					Count := _ActPickWeb_RetiredHosts.Length
					Loop Count {
						Index := Count - A_Index + 1
						if _ActPickWeb_RetiredHosts[Index] == Host
							_ActPickWeb_RetiredHosts.RemoveAt(Index)
					}
				}
			} finally Critical(PreviousCritical)
		}
		if Recheck
			_ActPickWeb_RetryRetiredHosts()
	}
}

; Receives messages from the page. The frontend JSON-encodes every payload for
; the WebView2 channel, so each message is an object {action, …}. Work is
; deferred out of the COM callback (SetTimer -1) so the callback + window teardown
; never run re-entrantly inside the event callback.
_ActPickWeb_OnWebMessage(SessionEpoch, Handler, Args) {
	if !_ActPickWeb_SessionCurrent(SessionEpoch)
		return
	try Msg := Args.TryGetWebMessageAsString()
	if !IsSet(Msg)
		return
	try Payload := JsonParse(Msg)
	if (!IsSet(Payload) || !(Payload is Map))
		return

	Action := Payload.Has("action") ? Payload["action"] : ""
	; A pause stops typing, not configuration (EDD-1): a paused driver still
	; saves the picked action, which its gesture or shortcut runs at the resume.
	; Each action binds its session-owned step; one timer defers whichever it is.
	if (Action == "ready") {
		Deferred := _ActPickWeb_SessionCall.Bind(SessionEpoch, _ActPickWeb_PushInit)
	} else if (Action == "cancel") {
		Deferred := _ActPickWeb_SessionCall.Bind(SessionEpoch, _ActPickWeb_Close)
	} else if (Action == "new_workflow") {
		Deferred := _ActPickWeb_SessionCall.Bind(SessionEpoch, _ActPickWeb_NewWorkflow)
	} else if (Action == "confirm") {
		if !_ActPickWeb_ConfirmedId(Payload, &Id)
			return
		; A send_* value the page's own editor collected travels with the pick.
		HasParameter := Payload.Has("parameter") && (Payload["parameter"] is String)
		Parameter := HasParameter ? Payload["parameter"] : ""
		HasProvider := Payload.Has("providerKey")
		Provider := HasProvider ? ProgramProviderMessage(Msg) : false
		Deferred := _ActPickWeb_SessionCall.Bind(SessionEpoch, _ActPickWeb_Confirm,
			Id, HasParameter, Parameter, HasProvider, Provider)
	} else {
		return
	}
	SetTimer(Deferred, -1)
}

; « New workflow… »: the picker closes and the workflow editor opens; the
; workflow the user saves there is bound to this picker's target, through the
; same assignment as a picked run_workflow with its id.
_ActPickWeb_NewWorkflow() {
	global _ActPickWeb_OnConfirm, _ActPickWeb_AfterClose
	Callback := _ActPickWeb_OnConfirm
	; A slot picker commits rows without a parameter: it offers no workflow section.
	if HasMethod(_ActPickWeb_AfterClose, "Call") || Callback == 0 || Callback == ""
		return false
	LoggerInfo("ActionPicker", "Action picker asked for a new workflow.")
	_ActPickWeb_ProgramRetire()
	_ActPickWeb_Close()
	return WorkflowsEditorOpenForBinding(_ActPickWeb_BindCreatedWorkflow.Bind(Callback))
}

; Binds the workflow the editor just created, as a picked run_workflow with its id.
_ActPickWeb_BindCreatedWorkflow(Callback, Id) {
	GestureOfferPickedParameter("run_workflow", Id)
	try Callback("run_workflow")
	catch Any as Failure
		LoggerError("ActionPicker", "The new workflow could not be bound ({1}).", Type(Failure))
	finally GestureClearPickedParameter()
}

; The catalogue's items, then the user's workflows and the tray's rows as
; presets (_shared/shortcuts/engine/actions/picker_sections.lua): a section is
; listed only when the picker offers its action enabled.
; @param {Array} Items The catalogue's picker items.
; @returns {Array} A new array.
_ActPickWeb_AppendSections(Items) {
	global MENU_ITEM_REF_SWITCHES
	Out := [], Offered := Map()
	for _, It in Items {
		Out.Push(It)
		if It.Type == "action" && !(It.HasOwnProp("Hint") && It.Hint != "")
			Offered[It.Id] := true
	}
	if Offered.Has("run_workflow") {
		Out.Push({Type: "heading", Level: 1, Text: t("dialog.action_picker.workflows_section")})
		Choices := WorkflowsChoices()
		if Choices is Array
			for Choice in Choices
				Out.Push({Type: "preset", Action: "run_workflow", Value: Choice["value"], Label: Choice["label"],
					Disabled: false, Hint: ""})
		Out.Push({Type: "new_workflow", Label: t("dialog.action_picker.new_workflow")})
	}
	if !Offered.Has("menu_command")
		return Out
	Rows := MenuItemRef_TrayChoices()
	if !Rows.Length
		return Out
	Out.Push({Type: "heading", Level: 1, Text: t("dialog.action_picker.menu_section")})
	Open := []
	for Row in Rows {
		; The submenus above the row, opened as headings where they differ from
		; the previous row's: tray order keeps each submenu's rows together.
		Path := Row["path"], Common := 0
		while Common < Open.Length && Common < Path.Length && Open[Common + 1] == Path[Common + 1]
			Common++
		Open.Length := Common
		Loop Path.Length - Common {
			Open.Push(Path[Common + A_Index])
			Out.Push({Type: "heading", Level: Common + A_Index + 1, Text: Path[Common + A_Index]})
		}
		if !MENU_ITEM_REF_SWITCHES.Has(Row["type"]) {
			Out.Push({Type: "preset", Action: "menu_command", Value: Row["value"], Label: Row["leaf"],
				Disabled: Row["disabled"], Hint: Row["hint"]})
			continue
		}
		for Mode in ["on", "off", "toggle"]
			Out.Push({Type: "preset", Action: "menu_command", Value: Row["value"] . ":" . Mode,
				Label: LabelValue(Row["leaf"], t("menu_command.mode." . Mode)), Disabled: Row["disabled"],
				Hint: Row["hint"]})
	}
	return Out
}

; Reads the action id of a confirmation, as macOS and Linux read it: a missing,
; empty or non-string id is a page defect, refused with the picker left open.
; It never maps to "" (the native passthrough) nor to any other action.
; @param Payload {Map} Decoded page message.
; @param Id {VarRef} Receives the action id.
; @returns {Boolean} Whether the confirmation names an action.
_ActPickWeb_ConfirmedId(Payload, &Id) {
	Id := ""
	if !Payload.Has("id") || !(Payload["id"] is String) || Payload["id"] == "" {
		LoggerWarn("ActionPicker", "Refused a confirmation that names no action; the picker stays open.")
		return false
	}
	Id := Payload["id"]
	return true
}

; Push the init payload once the page has finished loading.
_ActPickWeb_OnNavigationCompleted(SessionEpoch, Handler, Args) {
	SetTimer(_ActPickWeb_SessionCall.Bind(SessionEpoch, _ActPickWeb_PushInit), -1)
}

_ActPickWeb_SessionCurrent(SessionEpoch) {
	global _ActPickWeb_SessionEpoch
	return SessionEpoch == _ActPickWeb_SessionEpoch
}

; A constructor must still own the exact singleton after a browser wait.
_ActPickWeb_StartupCurrent(SessionEpoch, Window) {
	global _ActPickWeb_Gui, _ActPickWeb_ResetDone
	return _ActPickWeb_SessionCurrent(SessionEpoch) && !_ActPickWeb_ResetDone
		&& _ActPickWeb_Gui == Window
}

_ActPickWeb_SessionCall(SessionEpoch, Callback, Params*) {
	if !_ActPickWeb_SessionCurrent(SessionEpoch)
		return false
	Callback(Params*)
	return true
}

_ActPickWeb_PushInit() {
	global _ActPickWeb_InitJs
	_ActPickWeb_Eval(_ActPickWeb_InitJs)
}

; Apply the chosen action: map the synthetic native pick back to "" (as the
; native dialog does), invoke the caller's callback, then close the window
; unless the callback refused the pick.
; A value the page's editor collected is offered to the parameter prompt the
; callback's assignment runs, for this action only, and withdrawn afterwards.
_ActPickWeb_Confirm(Id, HasParameter := false, Parameter := "", HasProvider := false, Provider := false) {
	global _ActPickWeb_OnConfirm, _ActPickWeb_ProgramOwner, _ActPickWeb_SessionEpoch
	global _ActPickWeb_Confirming, _ActPickWeb_ResetDone, _ActPickWeb_AfterClose
	if _ActPickWeb_Confirming
		return false
	_ActPickWeb_Confirming := true
	Epoch := _ActPickWeb_SessionEpoch
	try {
		AfterClose := _ActPickWeb_AfterClose
		if HasMethod(AfterClose, "Call") {
			; A slot picker commits while its window is open, so a refused pick
			; keeps it open for another one. Its items carry no parameter.
			cb := _ActPickWeb_OnConfirm
			if HasParameter || HasProvider || (cb == 0 || cb == "")
				return false
			Mapped := (Id == "__native__") ? "" : Id
			if !_ActionPickerSlotCommitted(cb, Mapped) || !_ActPickWeb_SessionCurrent(Epoch)
				return false
			_ActPickWeb_ProgramRetire()
			_ActPickWeb_Close()
			AfterClose.Call(Mapped)
			return true
		}
		if HasProvider {
			Owner := _ActPickWeb_ProgramOwner
			if Id != "run_program" || !(Provider is Map) || !(Owner is ProgramProviderSession)
				return false
			Resolved := Owner.Resolve(Provider["key"], Provider["arguments"])
			if !(Resolved is String) || !_ActPickWeb_SessionCurrent(Epoch)
					|| _ActPickWeb_ProgramOwner != Owner {
				if _ActPickWeb_SessionCurrent(Epoch)
					_ActPickWeb_Eval("if(window.programProviderRefused)window.programProviderRefused()")
				return false
			}
			HasParameter := true
			Parameter := Resolved
		}
		; Manual and ordinary picks also retire discovery before assigning anything.
		; A discovery that cannot retire closes this session without assigning.
		cb := _ActPickWeb_OnConfirm
		Retired := _ActPickWeb_ProgramRetire()
		if !_ActPickWeb_SessionCurrent(Epoch)
			return false
		Mapped := (Id == "__native__") ? "" : Id
		if !Retired || (cb == 0 || cb == "") {
			_ActPickWeb_Close()
			return false
		}
		; The caller assigns while the window is open, as on macOS and Linux: a
		; refused or failed assignment (false, or a throw) keeps the picker open
		; for another pick (PCK-15); any other answer closes it.
		if HasParameter
			GestureOfferPickedParameter(Mapped, Parameter)
		try Result := cb(Mapped)
		finally GestureClearPickedParameter()
		if (Result is Integer) && Result == 0 {
			LoggerWarn("ActionPicker", "Action picker confirmation was refused; the picker stays open.")
			return false
		}
		; The assignment may have replaced this picker; only its own session closes.
		if _ActPickWeb_SessionCurrent(Epoch)
			_ActPickWeb_Close()
		return true
	} catch Any as Failure {
		if Failure is Error
			LoggerError("ActionPicker", "Action picker confirmation failed ({1}): {2}.", Type(Failure), Failure.Message)
		else
			LoggerError("ActionPicker", "Action picker confirmation failed with a thrown {1} value.", Type(Failure))
		return false
	} finally _ActPickWeb_Confirming := false
}





; ===================================
; ===================================
; ======= 3/ initData builder =======
; ===================================
; ===================================

; Build the `init({...})` call string consumed by the frontend.
_ActPickWeb_BuildInitJs(Title, Current, Items, ShowNative, BindingId := "") {
	ItemsJson := ""
	for _, It in _ActPickWeb_AppendSections(Items) {
		if (ItemsJson != "")
			ItemsJson .= ","
		if (It.Type == "preset") {
			ItemsJson .= "{"
				. _ActPickWeb_Kv("type", "preset") . ","
				. _ActPickWeb_Kv("action", It.Action) . ","
				. _ActPickWeb_Kv("value", It.Value) . ","
				. _ActPickWeb_Kv("label", It.Label)
				. (It.Disabled ? ',"disabled":true' : "")
				. (It.Hint != "" ? ',"hint":' . JsonStringLiteral(It.Hint) : "")
				. "}"
		} else if (It.Type == "new_workflow") {
			ItemsJson .= "{" . _ActPickWeb_Kv("type", "new_workflow") . "," . _ActPickWeb_Kv("label", It.Label) . "}"
		} else if (It.Type == "heading") {
			ItemsJson .= "{"
				. _ActPickWeb_Kv("type", "heading") . ","
				. '"level":' . It.Level . ","
				. _ActPickWeb_Kv("text", It.Text)
				. "}"
		} else {
			; Every parameterized action carries its kind and the value the binding
			; holds: the page edits text/key/shortcut/llm_prompt itself, and its
			; "edit the current action" button reopens any of them. Other kinds
			; confirm without a value, and the native prompt asks for it.
			Kind := GestureActionParameterSpec(It.Id)
			DisabledProgram := Kind == "program" && (!IsSet(ProgramActions_Available) || !IsSet(ProgramActions_BindingSupported)
				|| !ProgramActions_Available() || !ProgramActions_BindingSupported(BindingId))
			Parameter := (Kind != "")
				? "," . _ActPickWeb_Kv("parameter", Kind) . "," . _ActPickWeb_Kv("parameterValue",
					(BindingId = "") ? "" : GestureGetActionParameter(BindingId, It.Id))
				: ""
			; A row's own reason (a chord that cannot run it) outranks the runner's.
			Hint := It.HasOwnProp("Hint") ? It.Hint : DisabledProgram ? t("platform_reason.program_runner_unavailable") : ""
			ItemsJson .= "{"
				. _ActPickWeb_Kv("type", "action") . ","
				. _ActPickWeb_Kv("id", It.Id) . ","
				. _ActPickWeb_Kv("label", It.Label)
				. Parameter
				. (Hint != "" ? ',"disabled":true,"hint":' . JsonStringLiteral(Hint) : "")
				. "}"
		}
	}

	Json := "{"
		. _ActPickWeb_Kv("title", Title) . ","
		. _ActPickWeb_Kv("label", t("dialog.action_picker.label")) . ","
		. _ActPickWeb_Kv("current", Current) . ","
		. '"allowNative":' . (ShowNative ? "true" : "false") . ","
		. _ActPickWeb_Kv("nativeLabel", t("tap_hold.tap.none")) . ","
		. _ActPickWeb_Kv("noneLabel", t("dialog.action_picker.disabled")) . ","
		. _ActPickWeb_Kv("searchPlaceholder", t("dialog.action_picker.search")) . ","
		. _ActPickWeb_Kv("noResults", t("dialog.action_picker.no_results")) . ","
		. _ActPickWeb_Kv("cancelLabel", t("button.cancel")) . ","
		. _ActPickWeb_Kv("executableSyntax", "windows") . ","
		. '"commandIsPrimary":false,'
		. '"sendVocabulary":' . SendKeysVocabularyJson() . ","
		. '"parameterStrings":' . _ActPickWeb_ParameterStringsJson() . ","
		. '"programProviders":' . _ActPickWeb_ProgramPacketJson() . ","
		. '"programProviderStrings":{'
		. _ActPickWeb_Kv("label", t("dialog.action_picker.program_provider_label")) . ","
		. _ActPickWeb_Kv("manual", t("dialog.action_picker.program_provider_manual")) . ","
		. _ActPickWeb_Kv("hint", t("dialog.action_picker.program_provider_hint")) . ","
		. _ActPickWeb_Kv("unavailable", t("dialog.action_picker.program_provider_unavailable")) . ","
		. _ActPickWeb_Kv("changed", t("dialog.action_picker.program_provider_changed")) . ","
		. _ActPickWeb_Kv("empty", t("dialog.action_picker.program_provider_empty")) . ","
		. _ActPickWeb_Kv("truncated", t("dialog.action_picker.program_provider_truncated")) . "},"
		. '"promptChoices":' . _ActPickWeb_PromptChoicesJson() . ","
		. '"visionChoices":' . _ActPickWeb_VisionChoicesJson() . ","
		. '"languageChoices":' . _ActPickWeb_LanguageChoicesJson() . ","
		. '"defaultCount":' . _ActPickWeb_DefaultCount() . ","
		. _ActPickWeb_Kv("editCurrentLabel", t("dialog.action_picker.edit_current")) . ","
		. '"items":[' . ItemsJson . "]"
		. "}"

	return "if(window.init)window.init(" . Json . ")"
}





; =====================================
; =====================================
; ======= 4/ Helpers / teardown =======
; =====================================
; =====================================

; The editor's localized strings: its buttons, its capture hints, and each
; kind's prompt and refusal, the same texts the native prompt shows.
; countDefault and visionModelDefault stay raw, with their {1}: the page puts
; the menu's count, or the backend's default model, in it.
_ActPickWeb_ParameterStringsJson() {
	Prompts := ""
	Errors := ""
	for _, Pair in [["text", "send_text"], ["key", "send_key"], ["shortcut", "send_shortcut"]] {
		Prompts .= (Prompts = "" ? "" : ",") . _ActPickWeb_Kv(Pair[1], GestureActionParameterPrompt(Pair[2]))
		Errors .= (Errors = "" ? "" : ",") . _ActPickWeb_Kv(Pair[1], GestureSendKeysErrorText(Pair[1]))
	}
	Prompts .= "," . _ActPickWeb_Kv("llm_prompt", GestureActionParameterPrompt("llm_prompt_prediction"))
	Errors .= "," . _ActPickWeb_Kv("llm_prompt", t("dialog.gestures.param_err_llm_prompt"))
	; Every screen action shares the kind, and so its prompt
	Prompts .= "," . _ActPickWeb_Kv("llm_vision", GestureActionParameterPrompt("llm_screen_region"))
	Errors .= "," . _ActPickWeb_Kv("llm_vision", t("dialog.gestures.param_err_llm_vision"))
	Prompts .= "," . _ActPickWeb_Kv("llm_language", GestureActionParameterPrompt("llm_translate_selection"))
	Errors .= "," . _ActPickWeb_Kv("llm_language", t("dialog.gestures.param_err_llm_language"))
	Prompts .= "," . _ActPickWeb_Kv("program", t("dialog.gestures.param_program"))
	Errors .= "," . _ActPickWeb_Kv("program", t("dialog.gestures.param_err_program"))
	return "{"
		. _ActPickWeb_Kv("save", t("button.save")) . ","
		. _ActPickWeb_Kv("back", t("dialog.action_picker.back")) . ","
		. _ActPickWeb_Kv("captureKey", t("dialog.action_picker.capture_key")) . ","
		. _ActPickWeb_Kv("captureShortcut", t("dialog.action_picker.capture_shortcut")) . ","
		. _ActPickWeb_Kv("promptLabel", t("dialog.action_picker.prompt_label")) . ","
		. _ActPickWeb_Kv("countLabel", t("dialog.action_picker.count_label")) . ","
		. _ActPickWeb_Kv("countDefault", t("dialog.action_picker.count_default")) . ","
		. _ActPickWeb_Kv("visionProviderLabel", t("dialog.action_picker.vision_provider_label")) . ","
		. _ActPickWeb_Kv("visionModelLabel", t("dialog.action_picker.vision_model_label")) . ","
		. _ActPickWeb_Kv("visionModelDefault", t("dialog.action_picker.vision_model_default")) . ","
		. _ActPickWeb_Kv("visionModelRequired", t("dialog.action_picker.vision_model_required")) . ","
		. _ActPickWeb_Kv("languageLabel", t("dialog.action_picker.language_label")) . ","
		. _ActPickWeb_Kv("programExecutableLabel", t("dialog.action_picker.program_executable")) . ","
		. _ActPickWeb_Kv("programArgumentsLabel", t("dialog.action_picker.program_arguments")) . ","
		. _ActPickWeb_Kv("programAddLabel", t("dialog.action_picker.program_add_argument")) . ","
		. _ActPickWeb_Kv("programRemoveLabel", t("dialog.action_picker.program_remove_argument")) . ","
		. '"prompts":{' . Prompts . '},"errors":{' . Errors . "}}"
}

; The prompts a llm_prompt value may name, built-ins in menu order then the
; user's custom ones, each with the label the AI menu shows.
_ActPickWeb_PromptChoicesJson() {
	Json := ""
	for Choice in LLM_Menu_PromptChoices()
		Json .= (Json = "" ? "" : ",") . "{"
			. _ActPickWeb_Kv("value", Choice["value"]) . ","
			. _ActPickWeb_Kv("label", Choice["label"]) . "}"
	return "[" . Json . "]"
}

; The vision backends a llm_vision value may name, with the vision model each
; uses when the value names none ("" when the value must name one).
_ActPickWeb_VisionChoicesJson() {
	Json := ""
	for Choice in LLM_Vision_BackendChoices()
		Json .= (Json = "" ? "" : ",") . "{"
			. _ActPickWeb_Kv("value", Choice["value"]) . ","
			. _ActPickWeb_Kv("label", Choice["label"]) . ","
			. _ActPickWeb_Kv("defaultModel", Choice["defaultModel"]) . "}"
	return "[" . Json . "]"
}

; The target languages a llm_language value may name: the interface language,
; then every shipped locale, as the native prompt lists them.
_ActPickWeb_LanguageChoicesJson() {
	Json := ""
	for Choice in LLM_Translate_ShippedChoices()
		Json .= (Json = "" ? "" : ",") . "{"
			. _ActPickWeb_Kv("value", Choice["value"]) . ","
			. _ActPickWeb_Kv("label", Choice["label"]) . "}"
	return "[" . Json . "]"
}

; The AI menu's prediction count, which a value without a count of its own uses.
_ActPickWeb_DefaultCount() {
	global _LLM_Menu
	Count := _LLM_Menu["n_predictions"]
	if !IsInteger(Count)
		throw TypeError("The AI menu's prediction count must be an integer, got " . Type(Count) . ".")
	return String(Integer(Count))
}

; Builds one JSON key/value pair (key:"value") with the value safely escaped.
_ActPickWeb_Kv(Key, Value) {
	return '"' . Key . '":' . _ActPickWeb_JsStr(Value)
}

; Quoted, escaped JSON string literal for safe interpolation.
_ActPickWeb_JsStr(s) {
	return JsonStringLiteral(s)
}

; i18n seed injected before page scripts run: the locale base (served over the
; virtual host) and the active locale, consumed by the shared i18n.js.
_ActPickWeb_I18nSeed() {
	global ACTPICK_VHOST, _I18nLocale
	loc := IsSet(_I18nLocale) ? _I18nLocale : "en"
	return "window.__i18n_base='https://" . ACTPICK_VHOST . "/core/i18n/data/locales/';"
		. "window._i18n_locale='" . loc . "';"
		. ReadingPrefs_SeedScript()
}

; Virtual-host URL for the picker's index.html (served from _SharedDir via the
; vhost). A per-open cache-buster forces a fresh document each launch.
_ActPickWeb_HtmlUrl() {
	global ACTPICK_VHOST
	return "https://" . ACTPICK_VHOST . "/ui/action_picker/index.html?cb=" . A_TickCount
}

; Fire-and-forget script eval. ExecuteScript().await() wedges the thread when
; called from inside a WebView2 callback, so never await here.
; The host-to-page half of the webview bridge. ExecuteScriptAsync is named async
; but the COM marshalling to the WebView2 process is not free, and this is what
; pushes the init payload — a picker that opens slowly is almost always this call
; rather than the page. It had no segment, so the cost sat between "menu clicked"
; and "picker visible" with nothing measuring it.
_ActPickWeb_Eval(Js) {
	global _ActPickWeb_WebView
	if !IsSet(_ActPickWeb_WebView)
		return
	_hpWebEval := HotPath_Now()
	WebView_RunScriptAsync(_ActPickWeb_WebView, Js, "ActionPicker")
	HotPath_LogIfSlow("Webview.Eval", _hpWebEval, StrLen(Js) . " char(s)")
}

_ActPickWeb_OnResize(GuiObj, MinMax, Width, Height) {
	global _ActPickWeb_Controller
	if (MinMax == -1)
		return
	if IsSet(_ActPickWeb_Controller)
		try WebView_FitToWindow(_ActPickWeb_Controller)
}

; Window-close (X / Alt+F4) and the frontend "cancel" button both land here.
_ActPickWeb_OnClose(*) {
	_ActPickWeb_Close()
}

_ActPickWeb_Close(ExpectedWindow := unset, ExpectedEpoch := unset) {
	global _ActPickWeb_Gui
	Window := IsSet(ExpectedWindow) ? ExpectedWindow : _ActPickWeb_Gui
	; A caller naming its window closes only that window. Closing the current
	; session still retires its callbacks when it never got a native window.
	if !IsObject(Window) && IsSet(ExpectedWindow)
		return false
	Host := 0
	Accepted := IsSet(ExpectedEpoch) ? _ActPickWeb_Reset(true, Window, &Host, ExpectedEpoch)
		: _ActPickWeb_Reset(true, Window, &Host)
	if !Accepted
		return false
	if IsObject(Window) && !IsObject(Host)
		try Window.Destroy()
	return true
}

; A plumbing-only Reset retains its native GUI, including a pending add_Event.
; Actual Close marks that same record for destruction only after Close ACK.
_ActPickWeb_Reset(DestroyWindow := false, ExpectedWindow := unset, &ManagedHost := unset, ExpectedEpoch := unset) {
	global _ActPickWeb_Gui, _ActPickWeb_SubscriptionOwner, _ActPickWeb_RetiredHosts
	global _ActPickWeb_Controller, _ActPickWeb_WebView, _ActPickWeb_MsgSub, _ActPickWeb_NavSub
	global _ActPickWeb_OnConfirm, _ActPickWeb_ResetDone, _ActPickWeb_SessionEpoch, _ActPickWeb_AfterClose
	Controller := unset, View := unset, MessageSubscription := unset, NavigationSubscription := unset
	ManagedHost := 0
	PreviousCritical := Critical("On")
	try {
		if IsSet(ExpectedWindow) && _ActPickWeb_Gui != ExpectedWindow
			return false
		if IsSet(ExpectedEpoch) && _ActPickWeb_SessionEpoch != ExpectedEpoch
			return false
		if _ActPickWeb_ResetDone && !DestroyWindow
			return true
		Window := _ActPickWeb_Gui
		Host := _ActPickWeb_SubscriptionOwner
		if !IsObject(Host) {
			for Pending in _ActPickWeb_RetiredHosts
				if Pending.gui == Window {
					Host := Pending
					break
				}
		}
		ManagedHost := Host
		if IsObject(Host) {
			; Program-provider retirement can yield or throw. Cleanup custody
			; must already be retained before that independent callout.
			Found := false
			for Pending in _ActPickWeb_RetiredHosts
				if Pending == Host
					Found := true
			if !Found
				_ActPickWeb_RetiredHosts.Push(Host)
		}
		if DestroyWindow {
			if IsObject(Host)
				Host.destroy := true
			_ActPickWeb_Gui := 0
		}
		AlreadyReset := _ActPickWeb_ResetDone
		if !AlreadyReset {
			_ActPickWeb_ResetDone := true
			_ActPickWeb_SessionEpoch += 1
			if IsSet(_ActPickWeb_Controller)
				Controller := _ActPickWeb_Controller
			if IsSet(_ActPickWeb_WebView)
				View := _ActPickWeb_WebView
			if IsSet(_ActPickWeb_MsgSub)
				MessageSubscription := _ActPickWeb_MsgSub
			if IsSet(_ActPickWeb_NavSub)
				NavigationSubscription := _ActPickWeb_NavSub
			Confirm := _ActPickWeb_OnConfirm, AfterClose := _ActPickWeb_AfterClose
			_ActPickWeb_Controller := unset, _ActPickWeb_WebView := unset
			_ActPickWeb_MsgSub := unset, _ActPickWeb_NavSub := unset
			_ActPickWeb_OnConfirm := 0, _ActPickWeb_AfterClose := 0
			_ActPickWeb_SubscriptionOwner := 0
			if IsObject(Host)
				Host.retired := true
		}
	} finally Critical(PreviousCritical)
	if !AlreadyReset {
		_ActPickWeb_ProgramRetire()
		MessageSubscription := unset
		NavigationSubscription := unset
		if !IsObject(Host) && IsSet(Controller)
			try Controller.Close()
	}
	if IsObject(Host)
		_ActPickWeb_RetireSubscriptionHost(Host)
	return true
}

; Discovery closes its resources independently from WebView COM teardown. An
; unknown/refused native receipt retains exact ownership and fences capture.
_ActPickWeb_ProgramRetire() {
	global _ActPickWeb_ProgramOwner, _ActPickWeb_ProgramDebt, _ActPickWeb_ProgramPacket
	global _ActPickWeb_ProgramRetiring
	if _ActPickWeb_ProgramRetiring
		return false
	_ActPickWeb_ProgramRetiring := true
	try {
		Owner := _ActPickWeb_ProgramOwner
		_ActPickWeb_ProgramOwner := 0
		_ActPickWeb_ProgramPacket := Map("unavailable", true)
		if Owner is ProgramProviderSession
			_ActPickWeb_ProgramDebt.Push(Owner)
		Index := _ActPickWeb_ProgramDebt.Length
		while Index > 0 {
			Pending := _ActPickWeb_ProgramDebt[Index]
			if Pending.Invalidate()
				_ActPickWeb_ProgramDebt.RemoveAt(Index)
			Index--
		}
		return _ActPickWeb_ProgramDebt.Length == 0
	} finally _ActPickWeb_ProgramRetiring := false
}

_ActPickWeb_ProgramCapture() {
	global _ActPickWeb_ProgramOwner, _ActPickWeb_ProgramPacket
	global _ActPickWeb_ProgramDebt, _ActPickWeb_ProgramCapturing, _ActPickWeb_SessionEpoch
	global _ActPickWeb_ProgramRetiring
	if _ActPickWeb_ProgramCapturing || _ActPickWeb_ProgramRetiring
		return false
	_ActPickWeb_ProgramCapturing := true
	Epoch := _ActPickWeb_SessionEpoch
	try {
		if !_ActPickWeb_ProgramRetire() || !_ActPickWeb_SessionCurrent(Epoch)
			return false
		Owner := ProgramProviders_Create()
		if !(Owner is ProgramProviderSession)
			return false
		; Publish custody before discovery can enter a native acquisition.
		_ActPickWeb_ProgramOwner := Owner
		Packet := Owner.Discover()
		if !(Packet is Map) || !_ActPickWeb_SessionCurrent(Epoch)
				|| _ActPickWeb_ProgramOwner != Owner {
			if _ActPickWeb_ProgramOwner == Owner
				_ActPickWeb_ProgramRetire()
			return false
		}
		_ActPickWeb_ProgramPacket := Packet
		return true
	} catch Any {
		_ActPickWeb_ProgramRetire()
		return false
	} finally _ActPickWeb_ProgramCapturing := false
}

_ActPickWeb_ProgramPacketJson() {
	global _ActPickWeb_ProgramPacket
	Packet := _ActPickWeb_ProgramPacket
	if Packet.Get("unavailable", false)
		return '{"unavailable":true}'
	Choices := "", Providers := ""
	for Choice in Packet["choices"]
		Choices .= (Choices == "" ? "" : ",") . '{"key":' . JsonStringLiteral(Choice["key"])
			. ',"provider":' . JsonStringLiteral(Choice["provider"])
			. ',"label":' . JsonStringLiteral(Choice["label"]) . "}"
	for Provider in Packet["providers"]
		Providers .= (Providers == "" ? "" : ",") . '{"id":' . JsonStringLiteral(Provider["id"])
			. ',"available":' . (Provider["available"] ? "true" : "false") . "}"
	return '{"choices":[' . Choices . '],"providers":[' . Providers . '],"truncated":'
		. (Packet["truncated"] ? "true" : "false") . "}"
}
