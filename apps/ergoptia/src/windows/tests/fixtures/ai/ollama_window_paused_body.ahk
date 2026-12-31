; tests/fixtures/ai/ollama_window_paused_body.ahk

; ==============================================================================
; MODULE: Download Window During A Pause Child
; DESCRIPTION:
; The shipped download window while the driver is really suspended, over the
; stand-ins of the session child: an update of the app goes on through a pause,
; the downloads of the AI wait for its end.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\ollama_window_standins.ahk
#Include %A_LineFile%\..\ollama_window_delivery_cases.ahk
#Include %A_LineFile%\..\ollama_window_message_cases.ahk

/** Runs every armed timer; the page receives what is due. */
_LOWZ_Turn() {
	while _LOWV_Timers.Length
		_LOWV_Fire()
	_LOCH_Take()
	return _LOWV_Join(_LOWV_Scripts)
}

/** What the page of an update has received once it is ready. */
_LOWZ_Update(Rest*) {
	Text := _LOWV_Locale('{"k":"é"}') . ' | setKind("app_update","","") | setModel("' . Identifiers.App.DISPLAY_NAME . ' v2")'
	for Script in Rest
		Text .= " | " . Script
	return Text
}

/** The safety flush of the opening is no part of these cases. */
_LOWZ_DropSafetyFlush() => _LOWV_Timers.RemoveAt(1)

_LOWZ_Percentage() {
	_LOWV_Presented("v2")
	_LOWZ_DropSafetyFlush()
	Suspend(true)
	_LOWV_Send(_OllamaWV_WebView, "ready")
	_LOCH_Equal(_LOWZ_Update(), _LOWZ_Turn(), "a page that loads during the pause is served")
	UpdateDownloadProgressWindow.Update(40)
	_LOCH_Equal(_LOWZ_Update('update(40,"","","",null)'), _LOWZ_Turn(), "and its percentage goes on")
	Suspend(false)
	OllamaWV_OnResume()
	_LOCH_Equal(0, _LOWV_Timers.Length, "the resume has nothing left to send")
}

_LOWZ_OpenedPaused() {
	_LOWV_Reset()
	Suspend(true)
	_LOCH_Equal(true, UpdateDownloadProgressWindow.Show("v2", () => _LOCH_Note("cancelled")))
	_LOWV_Set.Alive := true
	_LOWV_Send(_OllamaWV_WebView, "ready")
	_LOWZ_DropSafetyFlush()
	_LOCH_Equal(_LOWZ_Update(), _LOWZ_Turn())
	Suspend(false)
}

_LOWZ_Cancel() {
	_LOWV_Presented("v2")
	Suspend(true)
	_LOWV_Send(_OllamaWV_WebView, "cancel")
	_LOCH_Equal(_LOWV_Closing() . " | cancelled", _LOCH_Take(), "its Cancel ends the update")
	; The pause that begins while the click is read changes nothing either.
	for Hook in ["sender", "read", "info"] {
		_LOWV_Presented("v2")
		_LOWV_Set.Hooks[Hook] := () => Suspend(true)
		_LOWV_Send(_OllamaWV_WebView, "cancel")
		_LOCH_Equal(_LOWV_Closing() . " | cancelled", _LOCH_Take(), "paused at " . Hook)
		Suspend(false)
	}
}

_LOWZ_BeginsWhileReading() {
	global _I18nLocale
	_LOWV_Presented("v2")
	_I18nLocale := "absent"
	_LOWV_Set.Hooks["error"] := () => Suspend(true)
	OllamaWV_FlushQueue()
	_LOCH_Equal("1 1 0", A_IsSuspended . " " . _OllamaWV_Ready . " " . _LOCH_Show(_OllamaWV_PendingFlush),
		"a pause that begins while the words are read holds nothing")
	Suspend(false)
}

/** The page of an open AI download neither receives nor is obeyed. */
_LOWZ_Held(Label) {
	global _LOWV_Scripts
	_LOWV_Set.Alive := true
	_LOWV_Scripts := []
	_LOCH_Take()
	Suspend(true)
	OllamaWV_AddLog("line")
	_LOWV_Send(_OllamaWV_WebView, "cancel")
	OllamaWV_FlushQueue()
	_LOCH_Equal("", _LOWZ_Turn(), Label . ": nothing reaches the page")
	_LOCH_Equal(true, IsSet(_OllamaWV_Gui), Label . ": its Cancel waits")
	Suspend(false)
}

_LOWZ_OthersWait() {
	for Kind in ["ollama_install", "ollama_model"] {
		_LOWV_Reset()
		OllamaWV_Show(Kind)
		_LOWZ_Held(Kind)
	}
	_LOWV_Presented("v2")
	OllamaWV_Close()
	OllamaWV_Show("ollama_model")
	_LOWZ_Held("opened after an update")
	_LOWV_Presented("v2")
	OllamaWV_Show("ollama_model")
	_LOWZ_Held("taking the window of an update")
	; The child ends with no window open.
	OllamaWV_Close()
}

for _LOWZ_Row in [["percentage", _LOWZ_Percentage], ["opened", _LOWZ_OpenedPaused], ["cancel", _LOWZ_Cancel],
	["reading", _LOWZ_BeginsWhileReading], ["others", _LOWZ_OthersWait]]
	_LOCH_Case(_LOWZ_Row*)
_LOCH_RunAll()
