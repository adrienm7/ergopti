; tests/unit/metrics/engine/reader_edges/test_usage_edges.ahk

; ==============================================================================
; MODULE: Usage and Local Time Edge Tests
; DESCRIPTION:
; What the dashboards start from: a counted hotstring the vault refuses, the time
; a stored row was lived at, and the address of a page before its first opening.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Usage edges: a hotstring that cannot be sealed is not handed over (usage-edge-seal)",
	ChildCases_Run.Bind("reader\usage_seal_body.ahk", 2))

_RXU_Times() {
	Time := _KL_StampSystemTime("20260203040506"), Words := ""
	loop 8
		Words .= NumGet(Time, 2 * (A_Index - 1), "UShort") . " "
	AssertEqual("2026 2 0 3 4 5 6 0  16", Words . " " . Time.Size, "no day of the week and no millisecond is claimed")
	Noon := "2026-01-02 12:00:00.5"
	for Row in [["", KL_RowLocalTimestamp("yesterday", 5)], ["", KL_RowLocalTimestamp("yesterday", "")], ["2026-01-02 13:00:00.5", KL_RowLocalTimestamp(Noon, 60)],
		["2026-01-02 13:00:00.5", KL_RowLocalTimestamp(Noon, "60")], ["2026-01-02 11:00:00.5", KL_RowLocalTimestamp(Noon, "", true, -60)],
		[Noon, KL_RowLocalTimestamp(Noon, 0, true, 60)], [Noon, KL_RowLocalTimestamp(Noon, "")]]
		AssertEqual(Row[1], Row[2], "row " . A_Index)
	for Offset in ["1.5", "x"] {
		Said := ""
		try KL_RowLocalTimestamp(Noon, Offset)
		catch TypeError as Failure
			Said := Failure.Message
		AssertEqual("a row's offset must be whole minutes, got " . Offset, Said)
	}
}
Test("Usage edges: a row is shown at the time its user lived (usage-edge-time)", _RXU_Times)

global _RXU_AtLoad := "<" . KLUI.typing_owner . "><" . KLUI.apps_owner . "><" . KLUI.typing_url . "><" . KLUI.apps_url . "><" . KLUI.pending.Count . "><"
	. KLUI.launch_edge_fn . ">"

_RXU_Address() {
	global _SharedDir
	AssertEqual("<0><0><><><0><0>", _RXU_AtLoad)
	Saved := _SharedDir
	SplitPath(_SharedDir, &Name)
	try {
		Plain := KLUI_ResolveAssetUrl("typing", "C:\m\")
		_SharedDir := Saved . "\..\" . Name
		AssertEqual(Plain, KLUI_ResolveAssetUrl("typing", "C:\m\"), "one page, however its folder is spelled")
	} finally _SharedDir := Saved
	AssertFalse(InStr(Plain, "/../"))
	AssertTrue(InStr(Plain, "/ui/metrics_typing/index.html#prefetch=") > 0)
}
Test("Usage edges: a dashboard page has one address (usage-edge-address)", _RXU_Address)
