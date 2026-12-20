; metrics/engine/capture/collection.ahk

; ==============================================================================
; MODULE: Keystats Capture Hold
; DESCRIPTION:
; The one question every capture source asks before it records: is the driver
; paused? The sources (InputHook, SetTimer and OnClipboardChange callbacks)
; bypass native Suspend, so each must ask itself, and asking one helper keeps a
; new source from inventing its own rule. The Metrics menu once carried a user
; pause of its own; it was removed on 2026-12-20 (turning Metrics off is the
; same pause, and the privacy filters already exclude sensitive input).
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Capture hold gate =======
; ====================================
; ====================================

; Whether the capture sources must stay silent: true while the driver is paused.
KL_CaptureHeld() {
	return A_IsSuspended ? true : false
}
