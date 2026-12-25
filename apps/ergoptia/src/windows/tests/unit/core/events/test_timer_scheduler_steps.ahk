; tests/unit/core/events/test_timer_scheduler_steps.ahk

; ==============================================================================
; MODULE: Timer Scheduler Steps
; DESCRIPTION:
; What the scheduler asks of SetTimer, over a stand-in of it that refuses and
; raises (timer_scheduler_body.ahk): what a handle keeps, what stays registered
; and what the log says when a timer is refused, cancelled, asleep or fired.
; A line is the answer, the timers asked, then the live and registered handles.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class TimerStepPiece {
	; A timer of two seconds that waits for the script to resume.
	static After := "handle ArmEpoch=1 Fired=0 Fn=set Interval=-2000 Kind=after PrimaryArmed=0 Priority=0 RequeueSerial=1 RequeuedFn=set UserCallback=set WrapperEpoch=1"
	static Idle := " | live 0/0 critical 0"
	static One := " | live 1/1 critical 0"
	static Owner := " E[TimerScheduler]"
}

; Timers armed and refused.
_TimerStep_Arm() {
	P := TimerStepPiece
	return ["after", "handle ArmEpoch=1 Fired=0 Fn=set Interval=-1500 Kind=after PrimaryArmed=1 Priority=0 RequeueSerial=0 UserCallback=set WrapperEpoch=1 | timer(-1500)" . P.One,
		"after with a priority", "handle ArmEpoch=1 Fired=0 Fn=set Interval=-1500 Kind=after PrimaryArmed=1 Priority=-3 RequeueSerial=0 UserCallback=set WrapperEpoch=1 | timer(-1500,-3)" . P.One,
		"every", "handle ArmEpoch=1 Fired=0 Fn=set Interval=250 Kind=every UserCallback=set WrapperEpoch=1 | timer(250)" . P.One,
		"after refused", "Error timer 1 refused at SetTimer | timer(-1000) timer(0)" . P.Owner . " one-shot schedule failed: timer 1 refused" . P.Idle,
		"after refused twice", "Error timer 1 refused Native rollback also failed: timer 2 refused at SetTimer | timer(-1000) timer(0)" . P.Owner . " one-shot schedule failed: timer 1 refused Native rollback also failed: timer 2 refused | live 0/1 critical 0",
		"after for x", "TypeError DelaySec must be numeric. at _TimerAdapterDurationMs |" . P.Idle,
		"after for 0", "ValueError DelaySec must be greater than zero. at _TimerAdapterDurationMs |" . P.Idle,
		"after for -1", "ValueError DelaySec must be greater than zero. at _TimerAdapterDurationMs |" . P.Idle,
		"after for 4294968", "ValueError DelaySec exceeds the native timer range. at _TimerAdapterDurationMs |" . P.Idle,
		"after for 0.0001", "ValueError DelaySec must resolve to 1-4294967295 milliseconds. at _TimerAdapterDurationMs |" . P.Idle,
		"after for 9007199254740.5", "ValueError DelaySec exceeds the native timer range. at _TimerAdapterDurationMs |" . P.Idle,
		"after for 1.0000000000000001e+300", "ValueError DelaySec is not finite or exceeds the timer ceiling. at _TimerAdapterDurationMs |" . P.Idle,
		"after longest", "handle ArmEpoch=1 Fired=0 Fn=set Interval=-4294967295 Kind=after PrimaryArmed=1 Priority=0 RequeueSerial=0 UserCallback=set WrapperEpoch=1 | timer(-4294967295)" . P.One,
		"after without a callback", "TypeError TimerAfter requires a callable callback. at TimerAfter |" . P.Idle,
		"every refused", "Error timer 1 refused at SetTimer | timer(1000) timer(0)" . P.Owner . " repeating schedule failed: timer 1 refused" . P.Idle,
		"every refused twice", "Error timer 1 refused Native rollback also failed: timer 2 refused at SetTimer | timer(1000) timer(0)" . P.Owner . " repeating schedule failed: timer 1 refused Native rollback also failed: timer 2 refused | live 0/1 critical 0",
		"every for x", "TypeError IntervalSec must be numeric. at _TimerAdapterDurationMs |" . P.Idle,
		"every for 0", "ValueError IntervalSec must be greater than zero. at _TimerAdapterDurationMs |" . P.Idle,
		"every for -1", "ValueError IntervalSec must be greater than zero. at _TimerAdapterDurationMs |" . P.Idle,
		"every for 4294968", "ValueError IntervalSec exceeds the native timer range. at _TimerAdapterDurationMs |" . P.Idle,
		"every for 0.0001", "ValueError IntervalSec must resolve to 1-4294967295 milliseconds. at _TimerAdapterDurationMs |" . P.Idle,
		"every for 9007199254740.5", "ValueError IntervalSec exceeds the native timer range. at _TimerAdapterDurationMs |" . P.Idle,
		"every for 1.0000000000000001e+300", "ValueError IntervalSec is not finite or exceeds the timer ceiling. at _TimerAdapterDurationMs |" . P.Idle,
		"every longest", "handle ArmEpoch=1 Fired=0 Fn=set Interval=4294967295 Kind=every UserCallback=set WrapperEpoch=1 | timer(4294967295)" . P.One,
		"every without a callback", "TypeError TimerEvery requires a callable callback. at TimerEvery |" . P.Idle,
		"after priority not a number", "TypeError TimerAfter priority must be an integer. at TimerAfter |" . P.Idle,
		"refused beside another", "Error timer 1 refused at SetTimer | timer(5) timer(0)" . P.One,
		"another kept", "1 | timer(5) timer(0)" . P.One,
		"refused itself", "Error timer 1 refused at SetTimer | timer(5) timer(0)" . P.One]
}

; One-shot timers armed again.
_TimerStep_Restart() {
	P := TimerStepPiece
	return ["restart", "handle ArmEpoch=2 Fired=0 Fn=set Interval=-3000 Kind=after PrimaryArmed=1 Priority=0 RequeueSerial=1 UserCallback=set WrapperEpoch=1 | timer(-3000)" . P.One,
		"restart with a priority", "handle ArmEpoch=2 Fired=0 Fn=set Interval=-3000 Kind=after PrimaryArmed=1 Priority=4 RequeueSerial=1 UserCallback=set WrapperEpoch=1 | timer(-3000,4)" . P.One,
		"restart refused", "Error timer 1 refused at SetTimer | timer(-3000) timer(0)" . P.Owner . " one-shot restart failed: timer 1 refused" . P.Idle,
		"restart for x", "TypeError DelaySec must be numeric. at _TimerAdapterDurationMs |" . P.One,
		"restart of nothing", "TypeError TimerRestartAfter requires a TimerAfter handle. at TimerRestartAfter |" . P.One,
		"restart of another map", "TypeError TimerRestartAfter cannot re-arm a repeating timer. at TimerRestartAfter |" . P.One,
		"restart of a repeating timer", "TypeError TimerRestartAfter cannot re-arm a repeating timer. at TimerRestartAfter | timer(1000)" . P.One,
		"restart without a callback", "TypeError TimerRestartAfter handle has no callable user callback. at TimerRestartAfter |" . P.One,
		"restart without an owner", "TypeError TimerRestartAfter handle has no callable owner. at TimerRestartAfter |" . P.One,
		"fired", "handle ArmEpoch=1 Fired=1 Fn=0 Interval=-2000 Kind=after PrimaryArmed=0 Priority=0 RequeueSerial=0 UserCallback=set WrapperEpoch=1 | fired" . P.Idle,
		"restart after it fired", "handle ArmEpoch=2 Fired=0 Fn=set Interval=-3000 Kind=after PrimaryArmed=1 Priority=0 RequeueSerial=1 UserCallback=set WrapperEpoch=2 | timer(-3000)" . P.One,
		"fired again", "handle ArmEpoch=2 Fired=1 Fn=0 Interval=-3000 Kind=after PrimaryArmed=0 Priority=0 RequeueSerial=1 UserCallback=set WrapperEpoch=2 | timer(-3000) fired" . P.Idle]
}

; Timers that fire while the script is suspended.
_TimerStep_Asleep() {
	P := TimerStepPiece
	return ["asleep", P.After . " | timer(-250)" . P.One,
		"asleep with the first priority", "handle ArmEpoch=1 Fired=0 Fn=set Interval=-2000 Kind=after PrimaryArmed=0 Priority=1 RequeueSerial=1 RequeuedFn=set UserCallback=set WrapperEpoch=1 | timer(-250,1)" . P.One,
		"asleep with a priority", "handle ArmEpoch=1 Fired=0 Fn=set Interval=-2000 Kind=after PrimaryArmed=0 Priority=6 RequeueSerial=1 RequeuedFn=set UserCallback=set WrapperEpoch=1 | timer(-250,6)" . P.One,
		"asleep, restarted", "handle ArmEpoch=2 Fired=0 Fn=set Interval=-3000 Kind=after PrimaryArmed=1 Priority=6 RequeueSerial=2 UserCallback=set WrapperEpoch=1 | timer(0) timer(-3000,6)" . P.One,
		"asleep once", P.After . " | timer(-250)" . P.One,
		"awake, by the timer that slept", P.After . " | timer(-250)" . P.One,
		"awake", "handle ArmEpoch=1 Fired=1 Fn=0 Interval=-2000 Kind=after PrimaryArmed=0 Priority=0 RequeueSerial=1 UserCallback=set WrapperEpoch=1 | timer(-250) fired" . P.Idle,
		"awake once", "handle ArmEpoch=1 Fired=1 Fn=0 Interval=-2000 Kind=after PrimaryArmed=0 Priority=0 RequeueSerial=1 UserCallback=set WrapperEpoch=1 | timer(-250) fired" . P.Idle,
		"asleep then cancelled", P.After . " | timer(-250)" . P.One,
		"cancelled asleep", "1 | timer(0) timer(0)" . P.Idle,
		"cancelled", "handle ArmEpoch=1 Fired=1 Fn=0 Interval=-2000 Kind=after PrimaryArmed=0 Priority=0 RequeueSerial=1 UserCallback=set WrapperEpoch=1 | timer(0) timer(0)" . P.Idle,
		"asleep refused", "handle ArmEpoch=1 Fired=1 Fn=0 Interval=-2000 Kind=after PrimaryArmed=0 Priority=0 RequeueSerial=1 UserCallback=set WrapperEpoch=1 | timer(-250) timer(0)" . P.Owner . " suspended one-shot re-queue failed: timer 1 refused" . P.Idle,
		"asleep refused twice", P.After . " | timer(-250) timer(0)" . P.Owner . " suspended one-shot re-queue failed: timer 1 refused" . P.Owner . " suspended re-queue cleanup failed: timer 2 refused" . P.One,
		"asleep refused with a priority", "handle ArmEpoch=1 Fired=1 Fn=0 Interval=-2000 Kind=after PrimaryArmed=0 Priority=6 RequeueSerial=1 UserCallback=set WrapperEpoch=1 | timer(-250,6) timer(0)" . P.Owner . " suspended one-shot re-queue failed: timer 1 refused" . P.Idle,
		"asleep, then refused", P.After . " | timer(-250)" . P.One,
		"asleep, restart refused", "Error timer 1 refused at SetTimer | timer(0)" . P.Owner . " one-shot restart failed: timer 1 refused" . P.One,
		"asleep, kept", P.After . " | timer(0)" . P.Owner . " one-shot restart failed: timer 1 refused" . P.One,
		"repeating asleep", "handle ArmEpoch=1 Fired=0 Fn=set Interval=1000 Kind=every UserCallback=set WrapperEpoch=1 |" . P.One,
		"repeating awake", "handle ArmEpoch=1 Fired=0 Fn=set Interval=1000 Kind=every UserCallback=set WrapperEpoch=1 | fired fired" . P.One,
		"callback raised", "0 | timer(-1000)" . P.Owner . " one-shot callback threw: callback" . P.Idle,
		"repeating callback raised", "0 | timer(1000)" . P.Owner . " repeating callback threw: callback" . P.One,
		"asleep, cancel refused", P.After . " | timer(-250)" . P.One,
		"second cancel refused", "0 | timer(0) timer(0) W[TimerScheduler] re-queued timer cancellation failed: timer 2 refused" . P.One]
}

; Timers cancelled.
_TimerStep_Cancel() {
	P := TimerStepPiece
	return ["cancel", "1 | timer(0)" . P.Idle,
		"cancel again", "1 | timer(0)" . P.Idle,
		"cancel nothing", "1 | timer(0)" . P.Idle,
		"cancel an empty handle", "1 | timer(0)" . P.Idle,
		"cancel refused", "0 | timer(0) W[TimerScheduler] timer cancellation failed: timer 1 refused" . P.One,
		"cancel while its Fn changes", "0 | W[TimerScheduler] timer ownership changed during cancellation" . P.One,
		"cancel while its RequeuedFn changes", "0 | W[TimerScheduler] timer ownership changed during cancellation" . P.One,
		"cancel while its ArmEpoch changes", "0 | W[TimerScheduler] timer ownership changed during cancellation" . P.One,
		"cancel without a number", "1 | timer(0)" . P.One,
		"cancel beside another", "1 | timer(0)" . P.One,
		"cancel all", "1 | timer(0) timer(0)" . P.Idle,
		"cancel all but one", "0 | timer(0) W[TimerScheduler] timer cancellation failed: timer 1 refused timer(0)" . P.One]
}

; Timers whose callback keeps its identity.
_TimerStep_Native() {
	P := TimerStepPiece
	return ["first timer of the process", "handle ArmEpoch=1 Fired=0 Fn=set Interval=-10000 Kind=after PrimaryArmed=1 Priority=0 RequeueSerial=0 UserCallback=set WrapperEpoch=1 | timer(-10000)" . P.One,
		"first timer of the process cancelled", "1 | timer(-10000) timer(0)" . P.Idle,
		"two arguments", "handle Fired=0 | port(5)" . P.One,
		"three arguments", "handle Fired=0 Priority=1 | port(5) port(5,1) | live 2/2 critical 0",
		"one shot 250", "1 | timer(-250) open" . P.Idle,
		"one shot -250", "1 | timer(-250) open" . P.Idle,
		"one shot 0", "1 | timer(-1) open" . P.Idle,
		"one shot 0.40000000000000002", "1 | timer(-1) open" . P.Idle,
		"one shot x", "TypeError TimerArmOneShotMs requires a numeric delay at TimerArmOneShotMs |" . P.Idle,
		"one shot 4294967296", "ValueError TimerArmOneShotMs refuses a timer delay that is not finite or exceeds the native timer range. at TimerRequireDelayMs [4294967296] |" . P.Owner . " native one-shot schedule failed: TimerArmOneShotMs refuses a timer delay that is not finite or exceeds the native timer range." . P.Idle,
		"one shot refused", "Error timer 1 refused at SetTimer | timer(-5) open" . P.Owner . " native one-shot schedule failed: timer 1 refused" . P.Idle,
		"one shot of nothing", "TypeError TimerArmOneShotMs requires a callable callback at TimerArmOneShotMs |" . P.Idle,
		"next moment", "1 | timer(-1) open" . P.Idle,
		"next moment cancelled", "1 | timer(0) open" . P.Idle,
		"next moment of nothing", "TypeError TimerArmNextTick requires a callable callback at TimerArmNextTick | timer(0) open" . P.Idle,
		"next moment of nothing cancelled", "TypeError TimerCancelNextTick requires a callable callback at TimerCancelNextTick | timer(0) open" . P.Idle,
		"callback every 5", "1 | timer(5) open" . P.Idle,
		"callback every -5", "1 | timer(-5) open" . P.Idle,
		"callback every 0", "1 | timer(0) open" . P.Idle,
		"callback every 4294967295", "1 | timer(4294967295) open" . P.Idle,
		"callback every 1.5", "ValueError TimerSetCallback requires an integer native timer period at TimerSetCallback |" . P.Idle,
		"callback every x", "ValueError TimerSetCallback requires an integer native timer period at TimerSetCallback |" . P.Idle,
		"callback every 4294967296", "ValueError TimerSetCallback requires an integer native timer period at TimerSetCallback |" . P.Idle,
		"callback of nothing", "TypeError TimerSetCallback requires a callable callback at TimerSetCallback |" . P.Idle,
		"models 0", "1 | timer(0) open" . P.Idle,
		"models -40", "1 | timer(-40) open" . P.Idle,
		"models 40", "TypeError Models timers require cancellation or a negative one-shot period. at _LocalServerModelsTimerNativeAdapter.Prototype._NativeTimer |" . P.Idle,
		"models x", "TypeError Models timers require cancellation or a negative one-shot period. at _LocalServerModelsTimerNativeAdapter.Prototype._NativeTimer |" . P.Idle,
		"models -4294967296", "ValueError Models timers refuses a timer delay that is not finite or exceeds the native timer range. at TimerRequireDelayMs [-4294967296] |" . P.Idle,
		"servers 0", "1 | timer(0) open" . P.Idle,
		"servers -40", "1 | timer(-40) open" . P.Idle,
		"servers 40", "TypeError Local server queue timers require cancellation or a negative one-shot period. at _LocalServersTimerNativeAdapter.Prototype._NativeTimer |" . P.Idle,
		"servers x", "TypeError Local server queue timers require cancellation or a negative one-shot period. at _LocalServersTimerNativeAdapter.Prototype._NativeTimer |" . P.Idle,
		"servers -4294967296", "ValueError Local server queue timers refuses a timer delay that is not finite or exceeds the native timer range. at TimerRequireDelayMs [-4294967296] |" . P.Idle,
		"seconds x", "<> |" . P.Idle,
		"seconds 1.5", "<1500.0> |" . P.Idle,
		"seconds 1e+306", "<> |" . P.Idle,
		"seconds -1e+306", "<> |" . P.Idle,
		"adapter", "activeCount=TimerActiveCount after=TimerAfter cancel=TimerCancel cancelAll=TimerCancelAll every=TimerEvery"]
}

_TimerStep_All() {
	Expected := _TimerStep_Arm()
	Expected.Push(_TimerStep_Restart()*)
	Expected.Push(_TimerStep_Asleep()*)
	Expected.Push(_TimerStep_Cancel()*)
	Expected.Push(_TimerStep_Native()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\events\timer_scheduler_body.ahk"))
}
Test("timer scheduler: every refused timer is undone, kept or told as it must (timer-scheduler-steps)", _TimerStep_All)
