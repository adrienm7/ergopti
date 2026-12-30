; tests/unit/updater/windows/test_windows_at_start.ahk

; ==============================================================================
; MODULE: Updater Windows At Start Tests
; DESCRIPTION:
; What the Versions and update-check windows know when the driver has just
; started: neither is open, waits for a page or holds a list. The values are
; read as this file loads, before any test has run.
; ==============================================================================

#Requires AutoHotkey v2.0

global _UWAS_AtStart := [
	["CLW_Ready", _CLW_Ready], ["CLW_BridgeRejectionReported", _CLW_BridgeRejectionReported],
	["CLW_LastList", _CLW_LastList], ["CLW_WindowEpoch", _CLW_WindowEpoch],
	["CLW_RequestEpoch", _CLW_RequestEpoch], ["CLW_ActiveRequest", _CLW_ActiveRequest],
	["CLW_ActiveRequestEpoch", _CLW_ActiveRequestEpoch], ["CLW_ResetDone", _CLW_ResetDone],
	["CLW_FeedStarter", _CLW_FeedStarter], ["UC_PresentFn", _UC_PresentFn], ["UC_RequestId", _UC_RequestId],
	["UC_State", _UC_State], ["UC_Release", _UC_Release], ["UC_WindowEpoch", _UC_WindowEpoch],
	["UC_PendingHost", _UC_PendingHost]
]
global _UWAS_TextsAtStart := [_CLW_Channel, _CLW_BridgeSessionToken]

_UWAS_NothingOpen() {
	for Fact in _UWAS_AtStart
		AssertEqual(0, Fact[2], Fact[1])
	for Text in _UWAS_TextsAtStart
		AssertEqual("", Text, "text " . A_Index)
}
Test("updater windows: a driver that has just started has none open", _UWAS_NothingOpen)
