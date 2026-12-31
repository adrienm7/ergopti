; onboarding/engine/pending_window.ahk

; ==============================================================================
; MODULE: Onboarding Pending Window
; DESCRIPTION:
; A window the wizard was asked to open (the import of hotstrings, the gallery of the
; widgets), kept across the Reload that applies the setup: the wizard stores the answer
; when the others are committed, and the reloaded driver takes it once and opens the
; window. Mirrors common/onboarding/engine/pending_window.lua.
;
; FEATURES & RATIONALE:
; 1. One-shot: the request is deleted before the window opens, so a window that
;    fails to open is never opened again at every start. A request that cannot
;    be deleted is refused for the same reason.
; 2. The Storage port, not config.toml: it is a pending action, not a setting,
;    and must not follow a configuration shared between computers.
; ==============================================================================

; Stores the request, or drops the one an earlier wizard left when it is declined.
; The Storage port has no Boolean: a pending request is 1.
; @param About Object { Key of the Storage port, Name in the logs, Window }
; @param Wanted Boolean The answer.
; @returns {Boolean} Whether the answer was recorded.
OnboardingPendingWindow_Record(About, Wanted, SetFn := ST_Set, DeleteFn := ST_Delete) {
	Recorded := Wanted ? SetFn.Call(About.Key, 1) : DeleteFn.Call(About.Key)
	if !Recorded
		try LoggerError("Onboarding", "The {1} answer could not be stored; the {1} stays available from the menu.", About.Name)
	return Recorded ? true : false
}

; Commits a finished setup with an answer. The reloaded driver reads the answer, so
; it is stored before the commit launches it, and dropped again when the commit is
; refused. An answer that cannot be stored (logged) never holds the finished setup back.
; @param Wanted Boolean The answer.
; @param CommitFn Func Commits the setup and launches the Reload; false when refused.
; @param RecordFn Func (Wanted) stores the answer.
; @returns {Integer} What the commit answered.
OnboardingPendingWindow_AroundCommit(Wanted, CommitFn, RecordFn) {
	RecordFn.Call(Wanted)
	Committed := CommitFn.Call()
	if !Committed && Wanted
		RecordFn.Call(0)
	return Committed
}

; Takes the pending request, once.
; @param About Object { Key, Name, Window }
; @returns {Boolean} Whether the wizard asked for the window.
OnboardingPendingWindow_Take(About, GetFn := ST_Get, DeleteFn := ST_Delete) {
	Pending := GetFn.Call(About.Key, 0)
	if !(Pending is Integer) || Pending != 1
		return false
	if !DeleteFn.Call(About.Key) {
		try LoggerError("Onboarding", "The pending {1} could not be cleared, so it is not opened.", About.Name)
		return false
	}
	return true
}

; Opens the window when the wizard asked for it before the Reload. The opener tells the
; user itself when WebView2 refuses the window.
; @param About Object { Key, Name, Window }
; @param OpenFn Func Opens the window; returns true when it did.
; @param TakeFn Func Takes the request.
; @returns {Boolean} Whether the window opened.
OnboardingPendingWindow_OpenPending(About, OpenFn, TakeFn) {
	if !TakeFn.Call()
		return false
	try LoggerStart("Onboarding", "Opening the {1} asked for in the setup wizard…", About.Name)
	if OpenFn.Call() {
		try LoggerSuccess("Onboarding", "The {1} opened.", About.Window)
		return true
	}
	try LoggerError("Onboarding", "The {1} asked for in the setup wizard could not be opened.", About.Window)
	return false
}
