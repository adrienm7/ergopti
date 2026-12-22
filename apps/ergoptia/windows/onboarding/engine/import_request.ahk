; onboarding/engine/import_request.ahk

; ==============================================================================
; MODULE: Onboarding Import Request
; DESCRIPTION:
; The answer of the wizard's last step (« import from another application? »),
; kept across the Reload that applies the setup: the wizard stores it when the
; answers are committed, and the reloaded driver takes it once and opens the
; import dialog of the personal hotstrings editor. Mirrors
; _shared/onboarding/engine/import_request.lua.
;
; FEATURES & RATIONALE:
; 1. One-shot: the request is deleted before the dialog opens, so a dialog that
;    fails to open is never opened again at every start. A request that cannot
;    be deleted is refused for the same reason.
; 2. The Storage port, not config.toml: it is a pending action, not a setting,
;    and must not follow a configuration shared between computers.
; ==============================================================================

; The Storage key of the pending request, the shared module's STORAGE_KEY.
global ONBOARDING_IMPORT_REQUEST_KEY := "onboarding_import_request"

; Stores the request, or drops the one an earlier wizard left when the import
; is declined. The Storage port has no Boolean: a pending request is 1.
; @param Wanted Boolean The import answer.
; @returns {Boolean} Whether the answer was recorded.
OnboardingImportRequest_Record(Wanted, SetFn := ST_Set, DeleteFn := ST_Delete) {
	global ONBOARDING_IMPORT_REQUEST_KEY
	Recorded := Wanted ? SetFn.Call(ONBOARDING_IMPORT_REQUEST_KEY, 1)
		: DeleteFn.Call(ONBOARDING_IMPORT_REQUEST_KEY)
	if !Recorded
		try LoggerError("Onboarding", "The import answer could not be stored; the import stays available from the menu.")
	return Recorded ? true : false
}

; Commits a finished setup with its import answer. The reloaded driver reads
; the answer, so it is stored before the commit launches it, and dropped again
; when the commit is refused. An answer that cannot be stored (logged) never
; holds the finished setup back.
; @param Wanted Boolean The import answer.
; @param CommitFn Func Commits the setup and launches the Reload; false when refused.
; @returns {Integer} What the commit answered.
OnboardingImportRequest_AroundCommit(Wanted, CommitFn, RecordFn := OnboardingImportRequest_Record) {
	RecordFn.Call(Wanted)
	Committed := CommitFn.Call()
	if !Committed && Wanted
		RecordFn.Call(0)
	return Committed
}

; Takes the pending request, once.
; @returns {Boolean} Whether the wizard asked for the import.
OnboardingImportRequest_Take(GetFn := ST_Get, DeleteFn := ST_Delete) {
	global ONBOARDING_IMPORT_REQUEST_KEY
	Pending := GetFn.Call(ONBOARDING_IMPORT_REQUEST_KEY, 0)
	if !(Pending is Integer) || Pending != 1
		return false
	if !DeleteFn.Call(ONBOARDING_IMPORT_REQUEST_KEY) {
		try LoggerError("Onboarding", "The pending import could not be cleared, so it is not opened.")
		return false
	}
	return true
}

; Opens the import dialog when the wizard asked for it before the Reload. The
; opener tells the user itself when WebView2 refuses the window.
; @param OpenFn Func Opens the dialog; returns true when it did.
; @returns {Boolean} Whether the dialog opened.
OnboardingImportRequest_OpenPending(OpenFn, TakeFn := OnboardingImportRequest_Take) {
	if !TakeFn.Call()
		return false
	try LoggerStart("Onboarding", "Opening the import asked for in the setup wizard…")
	if OpenFn.Call() {
		try LoggerSuccess("Onboarding", "Import dialog opened.")
		return true
	}
	try LoggerError("Onboarding", "The import dialog asked for in the setup wizard could not be opened.")
	return false
}
