; tests/fixtures/metrics/private/clipboard_steps_body.ahk

; ==============================================================================
; MODULE: Clipboard Capture Steps Child
; DESCRIPTION:
; A capture that fails at its last step observes nothing any more: neither the
; clipboard nor the keys.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/capture/clipboard.ahk

class HookDispatcherConst {
	static EVT_KB_DOWN := "down"
}

class HookDispatcher {
	static Register(Event, Callback) => Called("register", Event, Callback)
	static Unregister(Event, Callback) => Called("unregister", Event, Callback)
}

OnClipboardChange(Callback, Count := 1) => Called("watch", Callback, Count)
CB_DiscardOwnedNotifications() => Called("discard")
CB_SetOwnershipObserverActive(Active) => Called("own", Active)

Case_LastStep() {
	Refuse(*) {
		throw Error("it broke")
	}
	KLClip.DefineProp("clip_handler", {Get: (*) => 0, Set: Refuse})
	Same(false, KL_Clip_Start())
	Same("discard, watch KL_Clip_OnChange 1, own 1, register down KL_Clip_OnKeyDown, unregister down KL_Clip_OnKeyDown, "
		. "watch KL_Clip_OnChange 0, own 0", Calls())
	Same("error Keystats Clipboard observer registration failed: it broke", Logs())
}

Child_RunCases(() => 0, Case_LastStep)
