; metrics/engine/system/presence.ahk

; ==============================================================================
; MODULE: Presence (Windows)
; DESCRIPTION:
; Stops the time of the application in front once nobody uses the computer, by
; the shared rule of _generated/metrics_presence.ahk, and owns the two choices of
; the statistics that are numbers: the delay of that rule and the daily goal of
; the page of applications.
;
; FEATURES & RATIONALE:
; 1. A_TimeIdle is the last input of the session, whatever sent it; no hook of
;    ours has to run for it.
; 2. A video is known by what players and browsers ask of Windows: the screen
;    stays on. SystemExecutionState answers without a process or a window.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../_generated/metrics_presence.ahk

class KLPresence {
	; POWER_INFORMATION_LEVEL SystemExecutionState and the bit of a screen held on.
	static SYSTEM_EXECUTION_STATE := 16 ; system-api: POWER_INFORMATION_LEVEL
	static ES_DISPLAY_REQUIRED := 0x2 ; system-api: EXECUTION_STATE

	; The user's choices; placeholders until KL_Presence_LoadConfig.
	static idle_minutes := 0
	static goal_minutes := 0
	static state := false
	static timer := false
}





; ============================
; ============================
; ======= 1/ Choices =========
; ============================
; ============================

; Reads the two numbers of [metrics].
; @param Cache {Map} The boot configuration cache.
KL_Presence_LoadConfig(Cache) {
	KLPresence.idle_minutes := _KL_Presence_Read(Cache, ConfigLeaf.IDLE_MINUTES, ConfigKey.METRICS_IDLE_MINUTES)
	KLPresence.goal_minutes := _KL_Presence_Read(Cache, ConfigLeaf.GOAL_MINUTES, ConfigKey.METRICS_GOAL_MINUTES)
	LoggerDone("Keystats", "Pause of {1} min and goal of {2} min read.", KLPresence.idle_minutes, KLPresence.goal_minutes)
}

_KL_Presence_Read(Cache, Leaf, Path) {
	Raw := IniCacheGet(Cache, "metrics", Leaf)
	if Raw == "_"
		return ManifestDefaultFor(Path)
	if ValueCheckValue(ValueCheckEntryFor(Path), Raw)["ok"]
		return Raw
	LoggerWarn("Keystats", "{1} '{2}' is not one of its values — using its default.", Path, Raw is Object ? Type(Raw) : String(Raw))
	return ManifestDefaultFor(Path)
}

_KL_Presence_Publish(Leaf, Minutes) {
	KLPresence.%Leaf% := Minutes
}

; Stores one of the two choices, then publishes it.
; @param Path {String} ConfigKey.METRICS_IDLE_MINUTES or METRICS_GOAL_MINUTES.
; @param Minutes {Integer} The new value.
; @param WriterFn, NotifyFn {Func|0} Configuration gateway seams.
; @returns {Boolean} True once the choice is durable.
KL_Presence_Store(Path, Minutes, WriterFn := 0, NotifyFn := 0) {
	global ConfigurationFile
	if !ValueCheckValue(ValueCheckEntryFor(Path), Minutes)["ok"] {
		LoggerWarn("Keystats", "{1} refused a value.", Path)
		return false
	}
	Leaf := StrReplace(Path, "metrics.")
	BuildFn := () => { updates: [{ Section: "metrics", Key: Leaf, Value: Minutes }], publish: _KL_Presence_Publish.Bind(Leaf, Minutes) }
	Committed := ConfigCommitBuilt(ConfigurationFile, "statistics choice", BuildFn, WriterFn, NotifyFn)
	return (Committed is Integer) && Committed == 1
}





; ============================
; ============================
; ======= 2/ Lifecycle =======
; ============================
; ============================

KL_Presence_Start() {
	if KLPresence.timer
		return true
	KLPresence.state := Presence_Here(A_TickCount)
	KLPresence.timer := KL_Presence_Tick.Bind()
	SetTimer(KLPresence.timer, Presence_LookMs())
	return true
}

KL_Presence_Stop() {
	if KLPresence.timer
		SetTimer(KLPresence.timer, 0)
	KLPresence.timer := false
	KL_Hook_SetPassive("pause", false)
	return true
}

; One look at the last input.
; @param NowTick, IdleMs {Integer} Clock and silence, the native ones when unset.
; @param DisplayFn {Func|0} Whether a program keeps the screen on.
KL_Presence_Tick(NowTick := unset, IdleMs := unset, DisplayFn := 0) {
	Now := IsSet(NowTick) ? NowTick : A_TickCount
	Presence_NoteInput(KLPresence.state, Now, IsSet(IdleMs) ? IdleMs : A_TimeIdle)
	Shown := Presence_MustAsk(KLPresence.state, Now, KLPresence.idle_minutes)
		&& (HasMethod(DisplayFn, "Call") ? DisplayFn.Call() : _KL_Presence_DisplayHeld())
	if !Presence_Settle(KLPresence.state, Now, KLPresence.idle_minutes, Shown)
		return
	KL_Hook_SetPassive("pause", KLPresence.state.Away)
	LoggerDebug("Keystats", KLPresence.state.Away ? "Nobody uses the computer; the time stops." : "Somebody is back; the time goes on.")
}

; Whether a program asks Windows to keep the screen on, as a video does.
_KL_Presence_DisplayHeld() {
	Status := DllCall("powrprof\CallNtPowerInformation", "Int", KLPresence.SYSTEM_EXECUTION_STATE,
		"Ptr", 0, "UInt", 0, "UInt*", &State := 0, "UInt", 4, "Int")
	if Status != 0 {
		LoggerWarn("Keystats", "Windows did not say whether the screen is kept on (status {1}).", Status)
		return false
	}
	return (State & KLPresence.ES_DISPLAY_REQUIRED) != 0
}
