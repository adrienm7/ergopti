; gestures/engine/worker_claim.ahk

; ==============================================================================
; MODULE: Gesture Worker Claim
; DESCRIPTION:
; Who completes an elevated gesture worker: the touchpad restart and the gesture setup
; of the onboarding are both polled for a result, from a timer and from a new start.
; ==============================================================================

#Requires AutoHotkey v2.0

; Releases a finished worker to the one poll that completes it. Reading its files takes
; time, and a poll that comes in meanwhile would otherwise run the callback again.
; @param {Map} Job The restart job, or the one of the onboarding.
; @param {Integer} Epoch The job the poll was armed for.
; @param {VarRef} Done Receives the callback of the job.
; @returns {Boolean} Whether this poll completes it.
GestureWorkerClaim(Job, Epoch, &Done) {
	PreviousCritical := Critical("On")
	Done := Job["done"], Claimed := Job["epoch"] == Epoch && Job["pid"] != 0
	if Claimed
		Job["pid"] := 0, Job["done"] := 0
	Critical(PreviousCritical)
	return Claimed
}
