; tests/unit/shortcuts/engine/workflows/test_editor_host_find.ahk

; ==============================================================================
; MODULE: User Workflows Editor, the workflow a page names (Windows)
; DESCRIPTION:
; The lookup of workflows/engine/editor_host.ahk over a page document that may
; be anything: it answers the workflow, or 0. A dropped creation watch leaves 0.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Lookup ==========================
; ============================================
; ============================================

_A5G_Find() {
	Host := _A5H_Host().Host
	Wanted := Map("id", "b")
	Doc := Map("workflows", [7, Map(), Map("id", "a"), Wanted])
	AssertTrue(Host.Find(Doc, "b") == Wanted, "the workflow of that id")
	for Bad in [0, "text", Map(), Map("workflows", 3)]
		AssertEqual(0, Host.Find(Bad, "b"), "a document without a workflow list names none")
	AssertEqual(0, Host.Find(Doc, "c"), "an unknown id names none")
}
Test("workflows editor: a lookup answers the workflow or 0 (a5-find)", _A5G_Find)

_A5G_Dropped() {
	Slot := _WorkflowEditorCreationSlot()
	Saved := Slot.Pending
	try {
		WorkflowEditorWatchCreation((*) => 0, { Load: (*) => 0 })
		WorkflowEditorForgetCreation()
		AssertEqual(0, Slot.Pending, "nothing waits any more")
	} finally Slot.Pending := Saved
}
Test("workflows editor: a dropped creation watch leaves nothing waiting (a5-find)", _A5G_Dropped)

_A5G_NoOwnerPort() {
	Ports := _A5H_Host().Ports.Clone()
	Ports.Delete("owner")
	AssertThrows(() => WorkflowEditorHost(Ports), "a host without an owner port is refused")
}
Test("workflows editor: ports without an owner are refused (a5-find)", _A5G_NoOwnerPort)
