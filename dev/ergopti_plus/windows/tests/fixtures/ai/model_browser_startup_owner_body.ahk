; tests/fixtures/ai/model_browser_startup_owner_body.ahk

; ==============================================================================
; MODULE: Model Browser Startup Ownership Child
; DESCRIPTION:
; Runs the real public constructor and native Close event with exact callback
; forwarding. Browser interfaces are passive acquisition boundaries, not fake
; lifecycle decisions. No controller is installed by the fixture. The shared
; WebView admission admits this passive browser and counts every refusal.
; ==============================================================================

#Requires AutoHotkey v2.0

global _MBSW := {Mode: A_Args[1], Windows: [], Created: 0, CloseEvents: 0, NativeClose: 0, PublicReturned: false, EpochAfter: 0, Environments: 0, Fired: false, Closed: 0, Subscriptions: 0, Navigated: 0, Filled: 0, CloseWhileSubscribed: false, EarlyClose: false, ClosePosted: false, TeardownReopened: false, NativeAliveAtSubscriptionReturn: false, NativeAliveAtControllerClose: false, SdkFailure: Error("Controlled model SDK add-event refusal"),
	SdkCalls: 0, SdkPublicLogs: 0, SdkRetiredLogs: 0, SdkCaught: 0, SdkAliveAtThrow: false,
	ResetHookInstalled: false, ResetHadCall: false, ResetCallDescriptor: 0,
	UnwindStarted: false, UnwindCloseAcknowledged: false, ForwardedResetRefused: false, Controllers: [], RetryRefuse: false, RetryRefusals: 0, RetryReenter: false,
	RetrySuccessor: false, RetrySuccessorClosed: false, Refusals: 0, RefusalReason: ""}
global _VendorDir := A_Args[2]
global _SharedDir := A_Args[3]
global _I18nLocale := "fr"
; A passive selected-model projection does not grant backend/config currency.
global _LLM_Menu := Map("model", "")
t(Key) => Key
LoggerError(Owner, Template, Args*) {
	global _MBSW
	if InStr(_MBSW.Mode, "subscription-throw-") != 1
		return
	if InStr(Template, "WebView2 model browser failed:") && Args.Length && Args[1] == _MBSW.SdkFailure.Message
		_MBSW.SdkPublicLogs += 1
	else if InStr(Template, "Browser subscription failed (error_type=")
		_MBSW.SdkRetiredLogs += 1
}
LoggerWarn(*) => 0
; The production focus step (PCK-16) against the passive controller.
WebView_TakeFocus(Controller) => (Controller.MoveFocus(0), true)
; The shared admission and refusal of core/ui/engine/webview/utils.ahk. The
; passive browser below is available; a refused opening is counted, never shown.
WebView_RequireAvailable(Surface, *) => Surface == "model browser"
WebView_RefuseUnavailable(Surface, Reason, *) {
	global _MBSW
	_MBSW.Refusals += 1, _MBSW.RefusalReason := Reason
	if InStr(_MBSW.Mode, "subscription-throw-") == 1 && InStr(Reason, _MBSW.SdkFailure.Message)
		_MBSW.SdkPublicLogs += 1
	return false
}
WebView_SharedEnvironment(Loader) {
	global _MBSW
	_MBSW.Environments += 1
	_MBSW_Withdraw("environment")
	return {_MBSW_Passive: true}
}
_MBSW_Withdraw(Boundary) {
	global _MBSW
	if _MBSW.Mode != Boundary || _MBSW.Fired
		return
	_MBSW.Fired := true
	DllCall("User32\PostMessageW", "Ptr", _MBSW.Windows[1].Hwnd, "UInt", 0x10, "UPtr", 0, "Ptr", 0, "Int")
	Started := A_TickCount
	while _MBSW.CloseEvents == 0 && A_TickCount - Started < EnvGet("ERGOPTI_TEST_SETTLE_MS")
		Sleep(1)
	if _MBSW.CloseEvents != 1
		throw Error("Unqualified: boundary must pump genuine native Close")
}

; The real browser reads this one delay from the registry; nothing else may ask.
TimingsGet(Section, Key) {
	global _MBSW
	if Section != "ui" || Key != "webview_page_safety_flush_ms"
		throw Error("The startup child binds only the page safety flush.")
	if !RegExMatch(FileRead(A_Args[3] . "\core\timing\data\constants.toml", "UTF-8"), "m)^\s*" . Key . "\s*=\s*(\d+)", &Value)
		throw Error("The shared registry must declare the page safety flush.")
	return Integer(Value[1])
}

Gui_Create(Options := "", Title := "") {
	global _MBSW
	local Window := Gui(Options, Title)
	_MBSW.Windows.Push(Window)
	; Only a requested successor B may add a window: no opening has a native form.
	if _MBSW.Windows.Length > (InStr(_MBSW.Mode, "retry-") == 1 || _MBSW.Mode == "subscription-throw-cleanup-reopen"
			|| _MBSW.Mode == "reopen" || _MBSW.Mode == "teardown-reopen" ? 2 : 1)
		throw Error("A browser opening must not create an unrequested window")
	if _MBSW.Windows.Length == 1
		_MBSW.Hwnd := Window.Hwnd
	Register := Gui.Prototype.OnEvent.Bind(Window)
	Window.DefineProp("OnEvent", {Call: _MBSW_RegisterEvent.Bind(Register)})
	return Window
}
_MBSW_RegisterEvent(Register, Window, Name, Callback, Options*) {
	if Name == "Close"
		return Register.Call(Name, _MBSW_ObserveClose.Bind(Callback), Options*)
	return Register.Call(Name, Callback, Options*)
}
_MBSW_ObserveClose(Callback, Params*) {
	global _MBSW, _LLM_MBW_SessionEpoch
	Critical("On")
	_MBSW.CloseEvents += 1
	_MBSW.EarlyClose := !_MBSW.PublicReturned && _MBSW.Created == 0 && _MBSW.Environments == 0
	local Result := Callback.Call(Params*)
	_MBSW.EpochAfter := _LLM_MBW_SessionEpoch
	_MBSW.ExistsAfter := DllCall("User32\IsWindow", "Ptr", _MBSW.Hwnd, "Int")
	if _MBSW.Mode == "reopen" {
		_MBSW.Successor := LLM_ModelBrowser_Show()
		_MBSW.SuccessorEpoch := _LLM_MBW_SessionEpoch
	}
	return Result
}
_MBSW_ShowMessage(WParam, LParam, Message, Hwnd) {
	global _MBSW
	if (_MBSW.Mode == "close" || _MBSW.Mode == "reopen") && WParam && _MBSW.Windows.Length && Hwnd == _MBSW.Hwnd && !_MBSW.ClosePosted {
		_MBSW.ClosePosted := true
		DllCall("User32\PostMessageW", "Ptr", Hwnd, "UInt", 0x10, "UPtr", 0, "Ptr", 0, "Int")
	}
}
_MBSW_CloseMessage(WParam, LParam, Message, Hwnd) {
	global _MBSW
	if _MBSW.Windows.Length && Hwnd == _MBSW.Hwnd
		_MBSW.NativeClose += 1
}
class WebView2 {
	static create(Hwnd, Callback?, Environment := 0) {
		global _MBSW
		_MBSW.Created += 1
		_MBSW_Withdraw("factory")
		return _MBSW_PassiveController()
	}
}
class _MBSW_PassiveController {
	__New() {
		global _MBSW
		this.View := _MBSW_PassiveView(), this.Attempts := 0, this.Closed := 0
		_MBSW.Controllers.Push(this)
	}
	CoreWebView2 {
		get {
			_MBSW_Withdraw("view")
			return this.View
		}
	}
	MoveFocus(Reason) {
	}
	Fill() {
		global _MBSW
		_MBSW.Filled += 1
		_MBSW_Withdraw("fill")
	}
	Close() {
		global _MBSW
		this.Attempts += 1
		if InStr(_MBSW.Mode, "retry-") == 1 && this == _MBSW.Controllers[1] {
			if _MBSW.RetryRefuse {
				_MBSW.RetryRefuse := false
				_MBSW.RetryRefusals += 1
				throw Error("Controlled SDK Close refusal before effect")
			}
			if _MBSW.RetryReenter {
				_MBSW.RetryReenter := false
				LLM_ModelBrowser_Show()
				if _MBSW.Windows.Length != 2 || _MBSW.Controllers.Length != 2
					throw Error("Unqualified: retirement must really open public browser B")
				_MBSW.RetrySuccessor := true
				_MBSW_RetryNativeClose(2, true)
				_MBSW.RetrySuccessorClosed := _MBSW.Controllers[2].Closed == 1
			}
		}
		this.Closed += 1
		_MBSW.Closed += 1
		if InStr(_MBSW.Mode, "subscription-owner-") == 1
				|| (InStr(_MBSW.Mode, "subscription-throw-") == 1 && _MBSW.Closed == 1)
			_MBSW.NativeAliveAtControllerClose := !!DllCall("IsWindow", "Ptr", _MBSW.Hwnd, "Int")
		if _MBSW.Subscriptions {
			_MBSW.CloseWhileSubscribed := true
			throw Error("The actual subscription must retire before its controller closes")
		}
		if (_MBSW.Mode == "teardown-reopen" || _MBSW.Mode == "subscription-throw-cleanup-reopen") && !_MBSW.TeardownReopened {
			_MBSW.TeardownReopened := true
			_MBSW.Successor := LLM_ModelBrowser_Show()
			_MBSW.SuccessorEpoch := _LLM_MBW_SessionEpoch
		}
	}
}
class _MBSW_PassiveView {
	Settings {
		get {
			_MBSW_Withdraw("settings")
			return {}
		}
	}
	WebMessageReceived(Callback) {
		global _MBSW
		if InStr(_MBSW.Mode, "subscription-throw-") == 1 && _MBSW.Created == 1 {
			_MBSW.SdkCalls += 1
			if _MBSW.Mode == "subscription-throw-retired"
				_MBSW_Withdraw("subscription-throw-retired")
			_MBSW.SdkAliveAtThrow := !!DllCall("IsWindow", "Ptr", _MBSW.Hwnd, "Int")
			throw _MBSW.SdkFailure
		}
		Subscription := _MBSW_PassiveSubscription()
		_MBSW_Withdraw("subscription")
		if InStr(_MBSW.Mode, "subscription-owner-") == 1 {
			_MBSW_Withdraw("subscription-owner-close")
			_MBSW.NativeAliveAtSubscriptionReturn := !!DllCall("IsWindow", "Ptr", _MBSW.Hwnd, "Int")
		}
		return Subscription
	}
	SetVirtualHostNameToFolderMapping(*) => _MBSW_Withdraw("mapping")
	AddScriptToExecuteOnDocumentCreated(*) => _MBSW_Withdraw("seed")
	Navigate(*) {
		global _MBSW
		_MBSW.Navigated += 1
		_MBSW_Withdraw("navigation")
	}
}
class _MBSW_PassiveSubscription {
	__New() {
		global _MBSW
		_MBSW.Subscriptions += 1
	}
	__Delete() {
		global _MBSW
		_MBSW.Subscriptions -= 1
	}
}

_MBSW_CheckSdkFailure(PublicResult) {
	global _MBSW, _LLM_MBW_Gui, _LLM_MBW_Controller, _LLM_MBW_SessionEpoch
	AliveB := _MBSW.TeardownReopened && IsSet(_LLM_MBW_Gui) && _LLM_MBW_Gui == _MBSW.Successor
		&& _LLM_MBW_SessionEpoch == _MBSW.SuccessorEpoch && DllCall("IsWindowVisible", "Ptr", _MBSW.Successor.Hwnd, "Int")
	Refused := _MBSW.Mode == "subscription-throw-current" && (PublicResult is Integer) && PublicResult == 0
		&& _MBSW.Refusals == 1 && InStr(_MBSW.RefusalReason, _MBSW.SdkFailure.Message)
	FileAppend("OBSERVATION model-sdk-failure mode=" . _MBSW.Mode . " sdk_calls=" . _MBSW.SdkCalls
		. " hwnd_at_throw=" . _MBSW.SdkAliveAtThrow . " hwnd_at_close=" . _MBSW.NativeAliveAtControllerClose
		. " refused=" . Refused . " refusals=" . _MBSW.Refusals . " successor_ready=" . AliveB . " windows=" . _MBSW.Windows.Length
		. " controllers=" . _MBSW.Created . " closed=" . _MBSW.Closed . " subscriptions=" . _MBSW.Subscriptions
		. " public_logs=" . _MBSW.SdkPublicLogs . " retired_logs=" . _MBSW.SdkRetiredLogs
		. " caught_same=" . (_MBSW.SdkCaught == _MBSW.SdkFailure)
		. " unwind_close_ack=" . _MBSW.UnwindCloseAcknowledged . " reset_refused=" . _MBSW.ForwardedResetRefused . "`n", "*", "UTF-8")
	if _MBSW.SdkCalls != 1 || !_MBSW.SdkAliveAtThrow || !_MBSW.NativeAliveAtControllerClose
		|| _MBSW.Closed != 1 || DllCall("IsWindow", "Ptr", _MBSW.Hwnd, "Int") || _MBSW.CloseWhileSubscribed
		throw Error("The genuine failed SDK call must retire its exact original native/controller owner")
	if _MBSW.Mode == "subscription-throw-current" {
		if !Refused || _MBSW.Windows.Length != 1 || _MBSW.Created != 1 || IsSet(_LLM_MBW_Gui)
			|| _MBSW.SdkPublicLogs != 1 || _MBSW.SdkRetiredLogs != 0 || _MBSW.Subscriptions != 0
			throw Error("A still-current public SDK failure must refuse once with the WebView2 message and open nothing")
	} else if _MBSW.Mode == "subscription-throw-cleanup-reopen" {
		if !AliveB || _MBSW.Windows.Length != 2 || _MBSW.Created != 2 || PublicResult != 0
			|| _MBSW.Refusals != 0 || _MBSW.SdkPublicLogs != 1 || _MBSW.SdkRetiredLogs != 0
			|| _MBSW.Subscriptions != 1 || _MBSW.Navigated != 1 || _MBSW.Filled != 1
			throw Error("A public successor admitted during cleanup must keep the old opening silent")
	} else if _MBSW.Mode == "subscription-throw-unwind-close" {
		if !_MBSW.UnwindCloseAcknowledged || !_MBSW.ForwardedResetRefused || PublicResult != 0
			|| _MBSW.NativeClose != 1 || _MBSW.CloseEvents != 1 || _MBSW.Windows.Length != 1
			|| _MBSW.Created != 1 || _MBSW.Refusals != 0 || IsSet(_LLM_MBW_Gui)
			|| _MBSW.SdkPublicLogs != 1 || _MBSW.SdkRetiredLogs != 0 || _MBSW.Subscriptions != 0
			throw Error("A real Close which already consumed Reset must remain terminal during SDK-error unwinding")
	} else if _MBSW.Mode == "subscription-throw-direct" {
		if _MBSW.SdkCaught != _MBSW.SdkFailure || _MBSW.Windows.Length != 1 || _MBSW.Created != 1
			|| _MBSW.Refusals != 0 || IsSet(_LLM_MBW_Gui) || _MBSW.Subscriptions != 0
			throw Error("The no-argument private web opener must preserve its original Error and cleanup")
	} else if _MBSW.NativeClose != 1 || _MBSW.CloseEvents != 1 || _MBSW.Windows.Length != 1
		|| _MBSW.Created != 1 || _MBSW.Refusals != 0 || IsSet(_LLM_MBW_Gui)
		|| _MBSW.Subscriptions != 0 || _MBSW.Navigated != 0 || _MBSW.Filled != 0
		|| _MBSW.SdkPublicLogs != 0 || _MBSW.SdkRetiredLogs != 1
		throw Error("An SDK failure returned after real native Close cannot reopen a canceled model browser")
}


_MBSW_InstallUnwindClose() {
	global _MBSW
	_MBSW.ResetHadCall := _LLM_MBW_Reset.HasOwnProp("Call")
	if _MBSW.ResetHadCall
		_MBSW.ResetCallDescriptor := _LLM_MBW_Reset.GetOwnPropDesc("Call")
	_LLM_MBW_Reset.DefineProp("Call", {Call: _MBSW_ResetDuringSdkUnwind})
	_MBSW.ResetHookInstalled := true
}

; The exact function still executes and returns its real receipt. The observer
; only delivers a genuine native Close before the old cleanup frame can claim it.
_MBSW_ResetDuringSdkUnwind(This, Params*) {
	global _MBSW, _LLM_MBW_SessionEpoch, _LLM_MBW_Gui
	Mine := !_MBSW.UnwindStarted && _MBSW.SdkCalls == 1
	if Mine {
		_MBSW.UnwindStarted := true
		Epoch := _LLM_MBW_SessionEpoch
		_MBSW_Withdraw("subscription-throw-unwind-close")
		_MBSW.UnwindCloseAcknowledged := _MBSW.NativeClose == 1 && _MBSW.CloseEvents == 1
			&& _LLM_MBW_SessionEpoch == Epoch + 1 && !IsSet(_LLM_MBW_Gui)
			&& !DllCall("IsWindow", "Ptr", _MBSW.Hwnd, "Int")
		if !_MBSW.UnwindCloseAcknowledged
			throw Error("Unqualified: the actual user Close must consume the old epoch before cleanup Reset")
	}
	Result := Func.Prototype.Call.Call(This, Params*)
	if Mine
		_MBSW.ForwardedResetRefused := (Result is Integer) && Result == 0
	return Result
}


_MBSW_RetryNativeClose(Index, RequireDestroyed) {
	global _MBSW, _LLM_MBW_SessionEpoch
	Window := _MBSW.Windows[Index], Hwnd := Window.Hwnd, Epoch := _LLM_MBW_SessionEpoch, NativePid := 0
	if !DllCall("User32\GetWindowThreadProcessId", "Ptr", Hwnd, "UInt*", &NativePid, "UInt")
		|| NativePid != ProcessExist() || !DllCall("User32\IsWindowVisible", "Ptr", Hwnd, "Int")
		throw Error("Unqualified: native Close must address the exact visible private model browser")
	DllCall("User32\SendMessageW", "Ptr", Hwnd, "UInt", 0x10, "UPtr", 0, "Ptr", 0, "Ptr")
	Started := A_TickCount
	while (_LLM_MBW_SessionEpoch == Epoch || (RequireDestroyed && DllCall("User32\IsWindow", "Ptr", Hwnd, "Int")))
		&& A_TickCount - Started < EnvGet("ERGOPTI_TEST_SETTLE_MS")
		Sleep(10)
	if _LLM_MBW_SessionEpoch == Epoch || (RequireDestroyed && DllCall("User32\IsWindow", "Ptr", Hwnd, "Int"))
		throw Error("Unqualified: genuine native Close must revoke its epoch and complete requested destruction")
}
_MBSW_RetryExercise() {
	global _MBSW, _LLM_MBW_RetiredHosts, _LLM_MBW_Gui, _LLM_MBW_ResetDone
	if _LLM_MBW_RetiredHosts.Length != 0
		throw Error("Unqualified: retirement debt must not be fabricated")
	LLM_ModelBrowser_Show()
	if _MBSW.Created != 1 || _MBSW.Windows.Length != 1 || _MBSW.Controllers[1].Attempts != 0
		throw Error("Unqualified: first public model browser must acquire its real native/controller pair")
	_MBSW.RetryRefuse := true
	_MBSW_RetryNativeClose(1, false)
	DebtCreated := _MBSW.RetryRefusals == 1 && _MBSW.Controllers[1].Attempts == 1
		&& _MBSW.Controllers[1].Closed == 0 && _LLM_MBW_RetiredHosts.Length == 1
		&& !IsSet(_LLM_MBW_Gui) && DllCall("User32\IsWindow", "Ptr", _MBSW.Hwnd, "Int")
	FileAppend("RECEIPT model-initial-retry mode=" . _MBSW.Mode . " debt_created=" . DebtCreated . "`n", "*")
	if !DebtCreated
		throw Error("Unqualified: one native Close refusal before effect must create the real pending host")
	_MBSW.RetryReenter := _MBSW.Mode == "retry-reentry"
	Result := LLM_ModelBrowser_Show()
	FileAppend("RECEIPT model-initial-retry result mode=" . _MBSW.Mode
		. " windows=" . _MBSW.Windows.Length . " controllers=" . _MBSW.Controllers.Length
		. " old_attempts=" . _MBSW.Controllers[1].Attempts . " old_closed=" . _MBSW.Controllers[1].Closed
		. " successor_opened=" . _MBSW.RetrySuccessor . " successor_closed=" . _MBSW.RetrySuccessorClosed
		. " gui=" . IsSet(_LLM_MBW_Gui) . " refusals=" . _MBSW.Refusals
		. " pending=" . _LLM_MBW_RetiredHosts.Length . "`n", "*")
	if _MBSW.Controllers[1].Attempts != 2 || _MBSW.Controllers[1].Closed != 1
		|| DllCall("User32\IsWindow", "Ptr", _MBSW.Hwnd, "Int") || _LLM_MBW_RetiredHosts.Length != 0
		throw Error("Unqualified: retry must acknowledge the exact original browser and retire its native host")
	if _MBSW.Mode == "retry-current" {
		if _MBSW.Windows.Length != 2 || _MBSW.Controllers.Length != 2 || !IsSet(_LLM_MBW_Gui)
			|| _LLM_MBW_Gui != _MBSW.Windows[2] || _LLM_MBW_ResetDone || Result != _MBSW.Windows[2]
			throw Error("Current public request must still open after retirement without a newer intent")
		_MBSW_RetryNativeClose(2, true)
	} else {
		if !_MBSW.RetrySuccessor || !_MBSW.RetrySuccessorClosed
			throw Error("Unqualified: the real nested public browser must open and natively close before the outer request resumes")
		if _MBSW.Windows.Length != 2 || _MBSW.Controllers.Length != 2 || IsSet(_LLM_MBW_Gui)
			|| _MBSW.Refusals != 0 || !_LLM_MBW_ResetDone || Result != 0
			throw Error("The older request must neither reopen nor refuse after intervening native cancellation")
	}
	return Result
}

OnMessage(0x18, _MBSW_ShowMessage)
OnMessage(0x10, _MBSW_CloseMessage)
try {
	if _MBSW.Mode == "subscription-throw-unwind-close"
		_MBSW_InstallUnwindClose()
	if InStr(_MBSW.Mode, "retry-") == 1
		PublicResult := _MBSW_RetryExercise()
	else if _MBSW.Mode == "subscription-throw-direct" {
		PublicResult := 0
		try PublicResult := _LLM_ModelBrowser_ShowWeb()
		catch Any as SdkFailure
			_MBSW.SdkCaught := SdkFailure
	} else
		PublicResult := LLM_ModelBrowser_Show()
	if _MBSW.Mode == "reuse" {
		Reused := LLM_ModelBrowser_Show()
		if Reused != PublicResult || _MBSW.Windows.Length != 1 || _MBSW.Created != 1
			throw Error("A repeated public opening must retain its exact native/controller owners")
	}
	_MBSW.PublicReturned := true
	Exists := DllCall("User32\IsWindow", "Ptr", _MBSW.Hwnd, "Int")
	FileAppend("receipt mode=" . _MBSW.Mode . " native_close=" . _MBSW.NativeClose . " close_events=" . _MBSW.CloseEvents . " constructors=" . _MBSW.Created . " exists=" . Exists . " visible=" . DllCall("User32\IsWindowVisible", "Ptr", _MBSW.Hwnd, "Int") . " epoch=" . _LLM_MBW_SessionEpoch . "`n", "*", "UTF-8")
	if (_MBSW.Mode == "close" || _MBSW.Mode == "reopen") && !_MBSW.EarlyClose
		throw Error("Unqualified: the native Show close must precede every browser callout/public return")
	if InStr(_MBSW.Mode, "retry-") == 1 {
		; Dedicated checks already captured retirement and cancellation.
	} else if InStr(_MBSW.Mode, "subscription-throw-") == 1 {
		_MBSW_CheckSdkFailure(PublicResult)
	} else if InStr(_MBSW.Mode, "subscription-owner-") == 1 {
		CurrentReady := true
		if _MBSW.Mode == "subscription-owner-current" {
			CurrentReady := Exists && _MBSW.Created == 1 && _MBSW.Subscriptions == 1
				&& _MBSW.Navigated == 1 && _MBSW.Filled == 1 && _MBSW.Closed == 0
			_MBSW_Withdraw("subscription-owner-current")
		}
		FileAppend("OBSERVATION model-web-subscription mode=" . _MBSW.Mode . " native_close=" . _MBSW.NativeClose
			. " close_events=" . _MBSW.CloseEvents . " native_alive_at_return=" . _MBSW.NativeAliveAtSubscriptionReturn
			. " native_alive_at_close=" . _MBSW.NativeAliveAtControllerClose . " closed=" . _MBSW.Closed
			. " subscriptions=" . _MBSW.Subscriptions . " close_while_subscribed=" . _MBSW.CloseWhileSubscribed
			. " navigated=" . _MBSW.Navigated . " filled=" . _MBSW.Filled . " current_ready=" . CurrentReady . "`n", "*", "UTF-8")
		if !CurrentReady || _MBSW.NativeClose != 1 || _MBSW.CloseEvents != 1 || _MBSW.Created != 1
			throw Error("Unqualified: one actual browser and one exact native Close must be observed")
		if !_MBSW.NativeAliveAtSubscriptionReturn || !_MBSW.NativeAliveAtControllerClose
			|| _MBSW.Closed != 1 || _MBSW.Subscriptions != 0 || _MBSW.CloseWhileSubscribed
			throw Error("The exact native host must survive add-event return and unsubscribe before Controller.Close")
		if _MBSW.Mode == "subscription-owner-close" && (_MBSW.Navigated != 0 || _MBSW.Filled != 0)
			throw Error("A subscription retired during add-event cannot navigate or Fill afterward")
		if DllCall("IsWindow", "Ptr", _MBSW.Hwnd, "Int") || IsSet(_LLM_MBW_Gui)
			|| IsSet(_LLM_MBW_Controller) || IsSet(_LLM_MBW_WebView) || IsSet(_LLM_MBW_MsgSub)
			throw Error("The exact retired browser must release native and global resources after its controller closes")
	} else if _MBSW.Mode == "teardown-reopen" {
		_MBSW_Withdraw("teardown-reopen")
		FileAppend("after-teardown native_close=" . _MBSW.NativeClose . " close_events=" . _MBSW.CloseEvents . " windows=" . _MBSW.Windows.Length . " constructors=" . _MBSW.Created . " closed=" . _MBSW.Closed . " subscriptions=" . _MBSW.Subscriptions . " epoch=" . _LLM_MBW_SessionEpoch . "`n", "*", "UTF-8")
		if _MBSW.Windows.Length != 2 || _MBSW.Created != 2 || _MBSW.Closed != 1 || _MBSW.Subscriptions != 1
			|| _MBSW.CloseWhileSubscribed || _LLM_MBW_Gui != _MBSW.Successor || _LLM_MBW_SessionEpoch != _MBSW.SuccessorEpoch
			throw Error("Retiring native/controller owners must preserve their exact public successor")
	} else if _MBSW.Mode == "reopen" {
		if _MBSW.Windows.Length != 2 || _MBSW.Created != 1 || _LLM_MBW_Gui != _MBSW.Successor || _LLM_MBW_SessionEpoch != _MBSW.SuccessorEpoch
			throw Error("Old native opening must preserve its exact reentrant successor")
	} else if _MBSW.Mode != "current" && _MBSW.Mode != "reuse" {
		if _MBSW.NativeClose != 1 || _MBSW.CloseEvents != 1
			throw Error("Unqualified: actual native Close must execute once")
		if Exists || _MBSW.Created != (_MBSW.Mode == "close" || _MBSW.Mode == "environment" ? 0 : 1)
			throw Error("The native Close must retire its exact host before browser construction resumes")
		if IsSet(_LLM_MBW_Gui) || IsSet(_LLM_MBW_Controller) || IsSet(_LLM_MBW_WebView) || IsSet(_LLM_MBW_MsgSub)
			|| _LLM_MBW_Queue.Length != 0 || _LLM_MBW_Ready || !_LLM_MBW_ResetDone
			throw Error("A retired public opening must retain no global browser resource")
		if _MBSW.Closed != _MBSW.Created || _MBSW.Subscriptions != 0 || _MBSW.CloseWhileSubscribed
			throw Error("Every retired controller closes once after releasing its subscription")
	} else {
		if !Exists || _MBSW.Created != 1 || _MBSW.Subscriptions != 1 || _MBSW.Navigated != 1 || _MBSW.Filled != 1
			throw Error("An admitted public opening must create one live host/controller")
		_MBSW_Withdraw(_MBSW.Mode)
		if IsSet(_LLM_MBW_Gui) || _MBSW.Closed != 1 || _MBSW.Subscriptions != 0 || _MBSW.CloseWhileSubscribed
			throw Error("A complete admitted browser must close its exact native/controller owners")
	}
	if _MBSW.Refusals != (_MBSW.Mode == "subscription-throw-current" ? 1 : 0)
		throw Error("Only a still-current failed opening may show the WebView2 refusal (refusals=" . _MBSW.Refusals . ")")
	FileAppend("PASS model-show " . _MBSW.Mode . "`n", "*", "UTF-8")
	ExitCode := 0
} catch Any as MainFailure {
	FileAppend(Type(MainFailure) . ": " . MainFailure.Message . "`n", "*", "UTF-8")
	ExitCode := 1
} finally {
	if _MBSW.ResetHookInstalled {
		if _MBSW.ResetHadCall
			_LLM_MBW_Reset.DefineProp("Call", _MBSW.ResetCallDescriptor)
		else
			_LLM_MBW_Reset.DeleteProp("Call")
		_MBSW.ResetHookInstalled := false
	}
	if InStr(_MBSW.Mode, "retry-") == 1 && IsSet(_LLM_MBW_Gui)
		try _LLM_MBW_OnClose(_LLM_MBW_Gui)
	if InStr(_MBSW.Mode, "subscription-throw-") == 1 || InStr(_MBSW.Mode, "retry-") == 1 {
		if IsSet(_LLM_MBW_Gui)
			try _LLM_MBW_OnClose(_LLM_MBW_Gui)
	}
	for CleanupWindow in _MBSW.Windows
		try CleanupWindow.Destroy()
}

ExitApp(ExitCode)
