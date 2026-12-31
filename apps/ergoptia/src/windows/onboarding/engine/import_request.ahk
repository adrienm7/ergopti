; onboarding/engine/import_request.ahk

; ==============================================================================
; MODULE: Onboarding Import Request
; DESCRIPTION:
; The answer of the wizard's import step (« import from another application? »): the
; reloaded driver opens the import dialog of the personal hotstrings editor
; (pending_window.ahk). Mirrors common/onboarding/engine/import_request.lua.
; ==============================================================================

_OnboardingImportRequest_About() => { Key: Identifiers.HotstringImport.REQUEST_KEY, Name: "import", Window: "import dialog" }

OnboardingImportRequest_Record(Wanted, Ports*) => OnboardingPendingWindow_Record(_OnboardingImportRequest_About(), Wanted, Ports*)

OnboardingImportRequest_AroundCommit(Wanted, CommitFn, RecordFn := OnboardingImportRequest_Record) =>
	OnboardingPendingWindow_AroundCommit(Wanted, CommitFn, RecordFn)

OnboardingImportRequest_Take(Ports*) => OnboardingPendingWindow_Take(_OnboardingImportRequest_About(), Ports*)

OnboardingImportRequest_OpenPending(OpenFn, TakeFn := OnboardingImportRequest_Take) => OnboardingPendingWindow_OpenPending(_OnboardingImportRequest_About(), OpenFn, TakeFn)
