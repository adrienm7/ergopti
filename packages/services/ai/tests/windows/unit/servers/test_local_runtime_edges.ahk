; packages/services/ai/tests/windows/unit/servers/test_local_runtime_edges.ahk

; ==============================================================================
; MODULE: Local Runtime Edges (Windows)
; DESCRIPTION:
; What the local servers answer when the user changes two things while one is
; still being read, and what a failure told without an epoch reaches. The
; scripted ports are those of test_local_server_sweep_contract.ahk and the row
; projection that of test_local_server_view_contract.ahk.
;
; ROOT CAUSE ENCODED:
; A counter that steps back at one change and forward at the next returns to
; its old value: the work that read it believes that nothing changed.
; ==============================================================================

#Requires AutoHotkey v2.0

; The list changes and an address is typed while a search is being prepared.
_LREE_SearchOvertakenTwice(World) {
	_LSVC_RowsWorld(World)
	Change() {
		World.NextServers["alpha"]["label"] := "Renamed"
		World.Native.CaptureView({Generation: 1})
		Kept := World.Native.Apply(World.Native.Capture("beta"), Map("base_url", "http://127.0.0.1:7777/v1"))
		AssertEqual(true, Kept["pending"], "the typed address is kept")
	}
	World.Arm("source", 1, Change)
	AssertEqual(false, World.Native.Rescan(), "a search of the older rows and addresses does not start")
	AssertEqual("Renamed", World.Native.Servers["alpha"]["label"], "the list changed meanwhile")
	AssertEqual(0, World.Transport.Probes.Length, "no older address is asked")
	AssertEqual(true, World.Native.Rescan())
	AssertEqual("http://127.0.0.1:7777/v1", World.Transport.Probes[2]["target"]["base_url"], "the next search asks the typed one")
}
Test("local runtime edges: a search overtaken by a new list and a typed address does not start",
	_LSWC_With.Bind(_LREE_SearchOvertakenTwice))

; A new menu opens and everything is stopped while a row is being captured.
_LREE_CaptureOvertakenTwice(World) {
	World.Arm("capture", 1, () => (World.Native.BeginView(), World.Native.Cancel()))
	AssertFalse(IsObject(World.Native.Capture("alpha")), "a row of the older menu gives no receipt")
	AssertEqual(0, World.Native.Views.Count, "and is not kept")
	AssertEqual(true, World.Native.IsCurrent(World.Native.Capture("alpha")), "the next row is current")
}
Test("local runtime edges: a row captured across a new menu and a stop gives no receipt",
	_LSWC_With.Bind(_LREE_CaptureOvertakenTwice))

_LREE_ChangedRowsHaveNoResults(World) {
	_LSVC_RowsWorld(World)
	World.Sweep()
	World.NextServers["alpha"]["label"] := "Renamed"
	AssertEqual(true, World.Native.Rescan())
	View := World.Native.CaptureView({Generation: 1})
	AssertEqual(true, View["sweeping"])
	AssertEqual(0, View["cache"], "a menu of changed rows names no older result")
}
Test("local runtime edges: a menu opened during the search of changed rows has no results to name",
	_LSWC_With.Bind(_LREE_ChangedRowsHaveNoResults))

; A caller that belongs to no check in particular is heard whatever the epoch.
_LREE_FailureWithoutEpoch() {
	global _LLM_Deps_State, _LLM_Deps_FailureMessage, _LLM_Deps_Checking, _LLM_Deps_Epoch
	Saved := [_LLM_Deps_State, _LLM_Deps_Checking, _LLM_Deps_Epoch]
	HadMessage := IsSet(_LLM_Deps_FailureMessage)
	Message := HadMessage ? _LLM_Deps_FailureMessage : ""
	Heard := [], Answers := []
	try {
		_LLM_Deps_State := "pending", _LLM_Deps_Checking := true, _LLM_Deps_Epoch := 7
		Lines := _LSSC_Logged(() => Answers.Push(_LLM_Deps_PublishFailure("no room", (Why) => Heard.Push(Why), , (*) => 0)))
		AssertEqual(true, Answers[1], "the failure is published")
		_LSSC_AssertLogged(Lines, "Deps failure: no room")
		AssertEqual("failed", _LLM_Deps_State)
		AssertEqual("no room", _LLM_Deps_FailureMessage)
		AssertEqual(1, Heard.Length, "its caller hears it once")
		AssertEqual("no room", Heard[1])
	} finally {
		_LLM_Deps_State := Saved[1], _LLM_Deps_Checking := Saved[2], _LLM_Deps_Epoch := Saved[3]
		_LLM_Deps_FailureMessage := HadMessage ? Message : unset
	}
}
Test("local runtime edges: a failure told without an epoch reaches its caller", _LREE_FailureWithoutEpoch)
