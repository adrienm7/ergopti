; tests/unit/ai/ui_mutation/api_entries/test_api_probe_promises.ahk

; ==============================================================================
; MODULE: API Entry Probe Promises
; DESCRIPTION:
; What the test of an API entry promises the user: two whole minutes for a model
; that loads cold, and, when the network failed, a window under the title that
; says the service could not be reached.
; ==============================================================================

#Requires AutoHotkey v2.0


_APP_ColdModelHasTwoMinutes(World) {
	AssertEqual(true, _LLM_Menu_TestActiveApiEntry(World.Notify), "the probe is sent")
	AssertEqual(1, World.Sent.Length)
	AssertEqual(2 * 60 * 1000, World.Sent[1][10], "the server has two minutes to answer")
}
Test("api probe: a model that loads cold has two minutes to answer", (*) => _AP2D_Run(_APP_ColdModelHasTwoMinutes))

_APP_FailureWindowTitle(State, Owner, Entry) {
	Titles := []
	Shown := ManagedDownloadFailureWindow.GetOwnPropDesc("Show")
	ManagedDownloadFailureWindow.DefineProp("Show", {Call: (Self, Args*) => (Titles.Push(Args[7]), true)})
	try AssertEqual(true, _LLM_Menu_ShowApiManagedFailure(Owner, Map("network_report", _MTF_Report())))
	finally ManagedDownloadFailureWindow.DefineProp("Show", Shown)
	AssertEqual(1, Titles.Length, "one window tells the failure")
	AssertEqual("menu.llm.api_unreachable_title", Titles[1], "its title says the service could not be reached")
}
Test("api probe: a network failure is told under the title of an unreachable service",
	(*) => _MTF_Scope((State) => _API3_WithFailure(_APP_FailureWindowTitle.Bind(State))))
