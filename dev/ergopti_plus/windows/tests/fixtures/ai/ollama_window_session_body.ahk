; tests/fixtures/ai/ollama_window_session_body.ahk

; ==============================================================================
; MODULE: Ollama Download Window Child
; DESCRIPTION:
; Runs every case of the shipped download window in one private child.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\ollama_window_standins.ahk
#Include %A_LineFile%\..\ollama_window_opening_cases.ahk
#Include %A_LineFile%\..\ollama_window_delivery_cases.ahk
#Include %A_LineFile%\..\ollama_window_message_cases.ahk

for _LOWV_Row in [["open", _LOWV_OpenOrder], ["again", _LOWV_ShowAgain], ["refused", _LOWV_Refused],
	["reopened", _LOWV_Reopened], ["alive", _LOWV_Alive], ["closed", _LOWV_Closed], ["commands", _LOWV_Commands],
	["done", _LOWV_Done], ["locales", _LOWV_Locales], ["fifo", _LOWV_Fifo], ["paused", _LOWV_DeliveryPaused],
	["nested", _LOWV_DeliveryNested], ["timer", _LOWV_TimerRefused], ["owner", _LOWV_OwnerRequired],
	["flush-paused", _LOWV_FlushPaused], ["flush-stale", _LOWV_FlushStale], ["flush-interrupted", _LOWV_FlushInterrupted],
	["place", _LOWV_Place], ["released", _LOWV_Released], ["fenced", _LOWV_Fenced], ["committed", _LOWV_Committed],
	["messages", _LOWV_Messages], ["message-refused", _LOWV_MessageRefused], ["presenter", _LOWV_Presenter]]
	_LOCH_Case(_LOWV_Row*)
_LOCH_RunAll()
