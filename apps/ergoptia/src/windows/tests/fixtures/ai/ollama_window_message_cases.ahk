; tests/fixtures/ai/ollama_window_message_cases.ahk

; ==============================================================================
; MODULE: Ollama Download Window Message Cases
; DESCRIPTION:
; The page messages the window obeys or ignores, and the update shown in the
; same window, over the shared stand-ins.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ Messages And Updates =======
; =======================================
; =======================================

_LOWV_Messages() {
	View := _LOWV_Open()
	_LOWV_Send(View, "cancel")
	_LOCH_Equal(_LOWV_Closing(), _LOCH_Take(), "cancel closes without a callback")
	View := _LOWV_Open()
	for Message in ["retry", "unknown", ""]
		_LOWV_Send(View, Message)
	_LOCH_Equal("", _LOCH_Take())
	_LOWV_Send(View, "terminal")
	_LOCH_Equal("run system cmd.exe", _LOCH_Take())
	OllamaWV_Show(, , () => _LOCH_Note("cancelled"), () => _LOCH_Note("retried"))
	_LOWV_Send(View, "retry")
	_LOCH_Equal("retried", _LOCH_Take(), "a retry keeps the window")
	_LOCH_Equal(true, IsSet(_OllamaWV_Gui))
	_LOWV_Send(View, "cancel")
	_LOCH_Equal(_LOWV_Closing() . " | cancelled", _LOCH_Take(), "the window is closed before the caller is told")
	View := _LOWV_Open()
	_LOWV_Send(View, "ready")
	_LOCH_Equal(true, _OllamaWV_Ready)
	; A payload that cannot be read is no message.
	View := _LOWV_Open()
	OllamaWV_OnWebMessage(View, {TryGetWebMessageAsString: _LOWV_Throw})
	_LOCH_Equal("0 ", _OllamaWV_Ready . " " . _LOCH_Take())
	_LOCH_Equal("WebView message: ''.", _LOWV_Infos[_LOWV_Infos.Length], "and says so")
	_LOCH_Equal(true, View.Receive == OllamaWV_OnWebMessage, "the subscription is this handler")
}

/** What a retry does when Action runs at Hook, or before it when Hook is "". */
_LOWV_RetryDuring(Hook, Action, Sender := 0) {
	View := _LOWV_Open()
	OllamaWV_Show(, , () => _LOCH_Note("cancelled"), () => _LOCH_Note("retried"))
	if Hook == ""
		Action()
	else {
		_LOWV_Set.Hooks["read"] := () => 0
		_LOWV_Set.Hooks[Hook] := Action
	}
	_LOWV_Send(View, "retry", Sender)
	Suspend(false)
	return _LOCH_Take()
}

_LOWV_MessageRefused() {
	_LOCH_Equal("retried", _LOWV_RetryDuring("", () => 0))
	_LOCH_Equal("", _LOWV_RetryDuring("", () => 0, {}), "another page")
	_LOCH_Equal("", _LOWV_RetryDuring("", () => Suspend(true)), "a paused driver")
	_LOCH_Equal("", _LOWV_RetryDuring("", _LOWV_DropView), "a page that is gone")
	; Whatever changes at each step of the reading retires the message.
	for Hook in ["sender", "read", "info"] {
		for Change in [() => Suspend(true), _LOWV_NextEpoch, _LOWV_DropView, _LOWV_OtherView] {
			_LOCH_Equal("", _LOWV_RetryDuring(Hook, Change), "change " . A_Index . " at " . Hook)
			_LOCH_Equal(Hook == "info" ? 1 : 0, _LOWV_Heard(), "change " . A_Index . " at " . Hook . ": a retired message is not told")
			_LOCH_Equal(Hook == "sender", _LOWV_Set.Hooks.Has("read"), "nor read once the page changed")
		}
	}
}

/** How many messages were told since the window opened. */
_LOWV_Heard() {
	Count := 0
	for Line in _LOWV_Infos
		Count += InStr(Line, "WebView message: 'retry'.") == 1
	return Count
}

_LOWV_NextEpoch() {
	global _OllamaWV_Epoch
	_OllamaWV_Epoch += 1
}

_LOWV_DropView() {
	global _OllamaWV_WebView
	_OllamaWV_WebView := unset
}

_LOWV_OtherView() {
	global _OllamaWV_WebView
	_OllamaWV_WebView := _LOWV_View()
}

/** The update window open and shown, with nothing recorded yet. */
_LOWV_Presented(Tag) {
	_LOWV_Reset()
	_LOCH_Equal(true, UpdateDownloadProgressWindow.Show(Tag, () => _LOCH_Note("cancelled")))
	_LOWV_Set.Alive := true
	_LOCH_Take()
}

_LOWV_Presenter() {
	global _OllamaWV_Epoch
	Window := UpdateDownloadProgressWindow
	_LOWV_Open()
	_OllamaWV_Epoch := 1
	_LOCH_Equal(false, Window.Current(), "a window it did not open")
	_LOCH_Equal(false, Window.Show("v1", 0), "is left to its owner")
	Window.Update(5), Window.Done(true, "x"), Window.Close()
	_LOCH_Equal(1, _OllamaWV_Queue.Length)
	_LOCH_Equal("", _LOCH_Take())
	_LOWV_Presented("v2")
	_LOCH_Equal('setKind("app_update","","") | setModel("' . Identifiers.App.DISPLAY_NAME . ' v2")', _LOWV_Join(_OllamaWV_Queue))
	_LOCH_Equal(true, Window.Current())
	Window.Update(7)
	_LOCH_Equal('update(7,"","","",null)', _OllamaWV_Queue[3])
	_LOWV_Set.Alive := false
	Window.Update(8)
	_LOCH_Equal(3, _OllamaWV_Queue.Length, "a hidden window is not updated")
	_LOWV_Set.Alive := true
	Window.Done(false, "why")
	_LOCH_Equal('done(false,"why")', _OllamaWV_Queue[4])
	_LOCH_Equal(false, Window.Current(), "the window stays open, but the update is over")
	_OllamaWV_Epoch := 1
	_LOCH_Equal(false, Window.Current(), "an ended update shows nothing more")
	_LOWV_Presented("v3")
	Window.Done(true, "ok")
	_LOCH_Equal('done(true,"ok")', _OllamaWV_Queue[3])
	_LOCH_Equal("timer -1800", _LOCH_Take())
	_LOWV_Presented("v4")
	Window.Close()
	_LOCH_Equal(_LOWV_Closing(), _LOCH_Take())
	OllamaWV_Show()
	_OllamaWV_Epoch := 1
	_LOCH_Take()
	Window.Close()
	_LOCH_Equal("", _LOCH_Take(), "a closed presenter closes no other window")
	_LOWV_Presented("v5")
	_LOWV_Send(_OllamaWV_WebView, "cancel")
	_LOCH_Equal(_LOWV_Closing() . " | cancelled", _LOCH_Take())
}
