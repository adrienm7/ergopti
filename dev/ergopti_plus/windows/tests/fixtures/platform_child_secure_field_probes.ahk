; tests/fixtures/platform_child_secure_field_probes.ahk

; ==============================================================================
; MODULE: Secure-Field Hook And Probe Scenarios
; DESCRIPTION:
; The focus event hook and its teardown, the verdict cache, the deferred UIA
; probe, its worker's answer and the processes that did not answer (recorders:
; platform_child_secure_field_recorders.ahk).
; ==============================================================================

#Include %A_LineFile%\..\platform_child_secure_field_recorders.ahk

Hooked() {
	Ask(() => SFD_Stop())
	; The element read before the hook, or before its removal, is forgotten.
	SFD_FIELD_CACHE["current_element_id"] := "before"
	Ask(() => SFD_EnsureFocusTracking())
	Cache()
	SFD_FIELD_CACHE["current_element_id"] := "watched"
	Ask(() => SFD_EnsureFocusTracking())
	Set("UnhookWinEvent", 0)
	Ask(() => SFD_Stop())
	Cache()
	; A hook that could not be removed is neither reused nor doubled.
	Ask(() => SFD_EnsureFocusTracking())
	Set("throws", "UnhookWinEvent")
	Ask(() => SFD_Stop())
	Set("throws", "CallbackFree", "UnhookWinEvent", 1)
	Ask(() => SFD_Stop())
	Cache()
	Ask(() => SFD_EnsureFocusTracking())
	Set("throws", "")
	Ask(() => SFD_Stop())
	Cache()
}

Refused() {
	global _AHK_DRY_RUN
	for Failing in ["CallbackCreate", "SetWinEventHook", "SetWinEventHook CallbackFree"] {
		Set("throws", Failing)
		Ask(() => SFD_EnsureFocusTracking())
		Cache()
		SFD_FIELD_CACHE["focus_callback"] := 0
	}
	Set("throws", "", "SetWinEventHook", 0)
	Ask(() => SFD_EnsureFocusTracking())
	Cache()
	Set("throws", "CallbackFree")
	Ask(() => SFD_EnsureFocusTracking())
	Cache()
	; The debt of one unfreed callback is paid by the stop.
	Set("throws", "")
	Ask(() => SFD_Stop())
	Cache()
	Ask(() => SFD_FreeFocusCallback(0))
	Set("SetWinEventHook", 88)
	_AHK_DRY_RUN := true
	Ask(() => SFD_EnsureFocusTracking())
}

Cached() {
	Secure := 0
	Check(Hwnd, Generation, Element, Rest*) {
		Out(SFD_TryGetCachedVerdict(Hwnd, Generation, Element, &Secure, Rest*) . " secure " . Secure)
	}
	Check(600, 1, "a")
	SFD_CommitFieldVerdict(600, true, 1, "a")
	Check(600, 1, "a")
	Check(601, 1, "a")
	Check(600, 9, "")
	Set("expired", true)
	Check(600, 1, "a", "injected")
	Set("expired", false)
	SFD_CommitFieldVerdict(600, false, 1, "a")
	Check(600, 1, "a")
	SFD_FIELD_CACHE["focus_tracking_active"] := true
	Check(600, 1, "a")
	Check(600, 2, "a")
	Check(600, 1, "")
	Check(600, 1, "b")
	SFD_CommitFieldVerdict(600, false, 1, "")
	Check(600, 1, "")
	SFD_CommitFieldVerdict(600, false, 1, "hwnd:600")
	Check(600, 1, "hwnd:600")
	Check(600, 1, "hwnd:600", , false)
}

Scheduling() {
	global SFD_UIA_IDLE_REQUIRED_MS
	for Idle in [-5, 0, 100, 250, 900]
		Ask(ObjBindMethod(SFD_UiaProbeIdleRemainingMs, "Call", Idle))
	SFD_UIA_IDLE_REQUIRED_MS := 0
	SFD_ScheduleUiaProbe(600, 1)
	SFD_ScheduleUiaProbe(600, 1)
	Cache()
	SFD_ScheduleUiaProbe(600, 2)
	SFD_ScheduleUiaProbe(601, 2)
	Cache()
	; A release frees its own request only.
	_SFD_ClearPendingProbe(600, 2)
	_SFD_ClearPendingProbe(601, 1)
	Cache()
	_SFD_ClearPendingProbe(601, 2)
	Cache()
	Set("throws", "SetTimer")
	SFD_ScheduleUiaProbe(600, 3)
	Cache()
	Ask(() => _SFD_ArmUiaProbeTimer(600, 3, 12.6))
}

; A silence map that says whether it is read while interruptions are held off.
class Watched extends Map {
	Has(Key) {
		Out("silence read, critical " . (A_IsCritical != 0))
		return super.Has(Key)
	}
}

Silenced() {
	global SFD_UIA_HOSTILE_CACHE
	SFD_UIA_HOSTILE_CACHE := Watched()
	Ask(() => _SFD_UiaProcessIsHostile("a.exe"))
	_SFD_MarkUiaHostile("")
	_SFD_MarkUiaHostile("a.exe")
	Out("marked " . SFD_UIA_HOSTILE_CACHE.Count)
	Ask(() => _SFD_UiaProcessIsHostile("a.exe"))
	Ask(() => _SFD_UiaProcessIsHostile("a.exe", "injected"))
	Ask(() => _SFD_UiaProcessIsHostile(""))
	Ask(() => _SFD_UiaProcessIsHostile("b.exe"))
	Set("expired", true)
	Ask(() => _SFD_UiaProcessIsHostile("a.exe"))
	Out("marked " . SFD_UIA_HOSTILE_CACHE.Count . " critical " . (A_IsCritical != 0))
	_SFD_MarkUiaHostile("a.exe")
	Set("renewing", "a.exe")
	Ask(() => _SFD_UiaProcessIsHostile("a.exe"))
	Out("marked " . SFD_UIA_HOSTILE_CACHE.Count)
}

Parsing() {
	Ask(() => SFD_ParsePasswordWorkerVerdict("failed", Map("Text", "1`nid")))
	Ask(() => SFD_ParsePasswordWorkerVerdict("ok", "text"))
	for Text in ["1`nid", "0`nid", "2`nid", "1", "1`n", "`nid", "1`nid`n", "1`nid`r", "10`nid", "1x"]
		Ask(ObjBindMethod(SFD_ParsePasswordWorkerVerdict, "Call", "ok", Map("Text", Text)))
	Ask(() => SFD_ParsePasswordWorkerVerdict("ok", Map()))
	Ask(() => SFD_CurrentUiaContext())
	Set("foreground", 0)
	Ask(() => SFD_CurrentUiaContext())
	Set("foreground", 500, "focused", 0)
	Ask(() => SFD_CurrentUiaContext())
	Set("focused", 600, "throws", "WinGetProcessName")
	Ask(() => SFD_CurrentUiaContext())
}

Terminal() {
	global SFD_FIELD_CACHE
	SFD_SetVerdictListener(Told)
	Context := Map("ProcName", "a.exe")
	Live := Map("live", 1)
	Result := Map("Text", "0`nuia:1")
	Deliver(Status, Given := Context, Answered := Result, Changes := Map()) {
		SFD_FIELD_CACHE["pending_hwnd"] := 600
		SFD_FIELD_CACHE["pending_generation"] := 1
		Ask(() => SFD_OnUiaWorkerTerminal(600, 1, () => Changes.Get("hwnd", 600), () => Changes.Get("live", Live),
			(*) => Changes.Get("match", true), Status, Given, Answered))
		Out("pending " . SFD_FIELD_CACHE["pending_hwnd"] . " marked " . SFD_UIA_HOSTILE_CACHE.Count)
		SFD_UIA_HOSTILE_CACHE.Clear()
	}
	Suspend(true)
	Deliver("ok")
	Suspend(false)
	Deliver("cancelled")
	Deliver("timeout")
	Deliver("failed", "no context")
	Deliver("timeout", Map())
	Deliver("ok", , , Map("live", 0))
	Deliver("ok", "no context")
	Deliver("ok", , , Map("hwnd", 601))
	Deliver("ok", , , Map("match", false))
	SFD_FIELD_CACHE["focus_generation"] := 2
	Deliver("ok")
	SFD_FIELD_CACHE["focus_generation"] := 1
	Deliver("ok")
	Cache()
}

Probing() {
	global SFD_FIELD_CACHE, SFD_UIA_IDLE_REQUIRED_MS
	SFD_UIA_IDLE_REQUIRED_MS := 0
	Seen := {Context: Map("Control", 600, "ProcName", "a.exe"), Accept: true, Front: 600}
	Request(Context, Done) {
		Out("request " . Context["ProcName"] . " " . Done.Name)
		return Seen.Accept
	}
	Start() {
		Out("start the worker")
	}
	Probe(Generation := 1, Front := () => Seen.Front, Ports*) {
		SFD_FIELD_CACHE["pending_hwnd"] := 600
		SFD_FIELD_CACHE["pending_generation"] := Generation
		if !Ports.Length
			Ports := [Request, Start, (*) => true]
		Ask(() => SFD_ProbeFocusedUia(600, Generation, Front, () => Seen.Context, Ports*))
		Out("pending " . SFD_FIELD_CACHE["pending_hwnd"])
	}
	Probe()
	Seen.Accept := false
	Probe()
	Seen.Accept := true
	Suspend(true)
	Probe()
	Suspend(false)
	Probe(, () => Lost())
	Seen.Front := 601
	Probe()
	Seen.Front := 600
	Probe(2)
	Seen.Context := "gone"
	Probe()
	Seen.Context := Map("Control", 601, "ProcName", "a.exe")
	Probe()
	Seen.Context := Map("Control", 600, "ProcName", "a.exe")
	_SFD_MarkUiaHostile("a.exe")
	Probe()
	SFD_UIA_HOSTILE_CACHE.Clear()
	; The configured ports are used when none is given.
	Probe(, , unset, unset, unset)
	Ask(() => SFD_ConfigureUiaWorker(Request, 0, Start))
	Ask(() => SFD_ConfigureUiaWorker(0, Start, Start))
	Ask(() => SFD_ConfigureUiaWorker(Request, Start, 0))
	Ask(() => SFD_ConfigureUiaWorker(Request, Start, (*) => true))
	Ask(() => SFD_ConfigureUiaWorker(Request, Start, (*) => true))
	Probe(, , unset, unset, unset)
	; A wait for quiet keeps the request; a timer that cannot be armed frees it.
	SFD_UIA_IDLE_REQUIRED_MS := 0x7FFFFFFF
	Probe()
	Set("throws", "SetTimer")
	Probe()
	Set("throws", "")
	; One millisecond short of quiet still waits.
	SFD_UiaProbeIdleRemainingMs.DefineProp("Call", {Call: (*) => 1})
	Probe()
	SFD_UiaProbeIdleRemainingMs.DefineProp("Call", {Call: (*) => 0})
	; Each port is required on its own.
	Probe(, , Request, 0, Start)
	Probe(, , Request, Start, 0)
	Probe(, , 0, Start, Start)
	; A context that names no control owns no request.
	Seen.Context := Map("ProcName", "a.exe")
	Ask(() => SFD_ProbeFocusedUia(1, 1, () => 1, () => Seen.Context, Request, Start, (*) => true))
}

Lost() {
	throw Error("the focus is unreadable")
}

PortsHeld() {
	global SFD_UIA_REQUEST_FN, SFD_UIA_START_FN, SFD_UIA_CONTEXT_MATCH_FN
	for Holder in [1, 2, 3] {
		SFD_UIA_REQUEST_FN := Holder == 1 ? Lost : 0
		SFD_UIA_START_FN := Holder == 2 ? Lost : 0
		SFD_UIA_CONTEXT_MATCH_FN := Holder == 3 ? Lost : 0
		Ask(() => SFD_ConfigureUiaWorker(Lost, Lost, Lost))
	}
}

ChildMain(Map("hooked", Hooked, "refused", Refused, "cached", Cached, "scheduling", Scheduling,
	"silenced", Silenced, "parsing", Parsing, "terminal", Terminal, "probing", Probing, "held", PortsHeld))
