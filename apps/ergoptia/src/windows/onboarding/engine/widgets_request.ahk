; onboarding/engine/widgets_request.ahk

; ==============================================================================
; MODULE: Onboarding Widgets Request
; DESCRIPTION:
; The answer of the wizard's step about the widgets of the desktop: the reloaded driver
; opens their gallery (pending_window.ahk). No widget is added without being chosen
; there. Mirrors common/onboarding/engine/widgets_request.lua.
; ==============================================================================

_OnboardingWidgetsRequest_About() => { Key: Identifiers.DesktopWidgets.REQUEST_KEY, Name: "gallery of widgets", Window: "gallery of widgets" }

OnboardingWidgetsRequest_Record(Wanted, Ports*) => OnboardingPendingWindow_Record(_OnboardingWidgetsRequest_About(), Wanted, Ports*)

OnboardingWidgetsRequest_AroundCommit(Wanted, CommitFn, RecordFn := OnboardingWidgetsRequest_Record) =>
	OnboardingPendingWindow_AroundCommit(Wanted, CommitFn, RecordFn)

OnboardingWidgetsRequest_Take(Ports*) => OnboardingPendingWindow_Take(_OnboardingWidgetsRequest_About(), Ports*)

OnboardingWidgetsRequest_OpenPending(OpenFn, TakeFn := OnboardingWidgetsRequest_Take) => OnboardingPendingWindow_OpenPending(_OnboardingWidgetsRequest_About(), OpenFn, TakeFn)
