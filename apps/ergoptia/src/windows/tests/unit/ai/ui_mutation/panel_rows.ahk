; tests/unit/ai/ui_mutation/panel_rows.ahk

; ==============================================================================
; MODULE: Local Server Panel View Mutation Tests
; DESCRIPTION:
; Prepared row consumption, view preparation, paused and stale views, the
; backend label and the fences that keep an action on its own view.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Row Helpers =========
; ================================
; ================================

_PNL_AssertStatusRows(Rows, Message := "") {
	AssertTrue(Rows is Array, Message)
	AssertEqual(3, Rows.Length, Message)
	AssertEqual(t("menu.llm.unavailable"), Rows[3]["label"], Message)
}

/** The row of the server named Label in rendered panel rows. */
_PNL_ServerRow(Rows, Name := "Alpha") {
	for Row in Rows
		if InStr(Row.Get("label", ""), Name . " 🖥️", true)
			return Row
	return 0
}

_PNL_RescanRow(Rows) {
	for Row in Rows
		if Row.Get("label", "") == t("menu.llm.local_servers.rescan")
			return Row
	return 0
}

/** A fence record matching the world's current generations. */
_PNL_ViewRecord(World) {
	return Map("generation", World.Panel.Generation, "epoch", 100, "transition", 0, "authority", 7,
		"configuration", 33, "rescan", 44, "cache", World.Native.Cache, "models", 22, "controller", 55)
}

_PNL_ArmPrepared(World) {
	Rows := ["prepared-rows"]
	World.Panel.PreparedRows := Rows
	World.Panel.PreparedOwner := World.Owner()
	World.Panel.PreparedRecord := _PNL_ViewRecord(World)
	return Rows
}

_PNL_AssertNothingPrepared(Panel) {
	for Name in ["PreparedRows", "PreparedOwner", "PreparedRecord"] {
		AssertFalse(IsObject(Panel.%Name%), Name)
		AssertEqual(0, Panel.%Name%, Name)
	}
}





; ====================================
; ====================================
; ======= 2/ Menu Row Requests =======
; ====================================
; ====================================

_PNL_PreparedConsumedOnce(World) {
	Prepared := _PNL_ArmPrepared(World)
	AssertTrue(World.Panel.Rows() == Prepared, "exact prepared rows are handed over")
	_PNL_AssertNothingPrepared(World.Panel)
	AssertEqual(0, World.TimerLog.Length, "consuming prepared rows queues no new preparation")
	Second := World.Panel.Rows()
	AssertFalse(Second == Prepared, "prepared rows are consumed once")
	_PNL_AssertStatusRows(Second)
	AssertEqual(1, World.Arms(), "the next build queues one preparation")
}
Test("panel mutation: prepared rows are consumed exactly once", _PNL_With.Bind(_PNL_PreparedConsumedOnce))

_PNL_PreparedRefused(Kind, World) {
	Prepared := _PNL_ArmPrepared(World)
	switch Kind {
		case "rows": World.Panel.PreparedRows := 0
		case "owner": World.Panel.PreparedOwner := 0
		case "record": World.Panel.PreparedRecord := 0
		case "fence": World.Panel.PreparedRecord["configuration"] := 0
		case "held": World.Panel.View := 0
	}
	Rows := World.Panel.Rows()
	AssertFalse(Rows == Prepared, Kind . " refuses the prepared array")
	_PNL_AssertStatusRows(Rows, Kind)
	_PNL_AssertNothingPrepared(World.Panel)
	AssertEqual(1, World.Arms(), "a fresh preparation is queued")
}
for _PNL_Kind in ["rows", "owner", "record", "fence", "held"]
	Test("panel mutation: prepared rows are refused and cleared when the " . _PNL_Kind . " is missing or stale",
		_PNL_With.Bind(_PNL_PreparedRefused.Bind(_PNL_Kind)))

_PNL_RowsQueueGate(Kind, World) {
	global _LLM_Menu
	; A retained preparation exposes any queue attempt: an attempt would retire it.
	World.Panel._QueuePreparation()
	Kept := World.Panel.Preparation
	Arms := World.Arms()
	switch Kind {
		case "writing": World.Panel.Writing := true
		case "closed": World.Native.Closed := true
		case "disabled": _LLM_Menu["enabled"] := false
	}
	World.Panel.Rows()
	AssertTrue(World.Panel.Preparation == Kept, Kind . " leaves the queue untouched")
	AssertEqual(Arms, World.Arms())
	AssertTrue(World.Panel.RepairRecords.Has(ObjPtr(Kept)))
}
for _PNL_Kind in ["writing", "closed", "disabled"]
	Test("panel mutation: a menu build queues no preparation while " . _PNL_Kind,
		_PNL_With.Bind(_PNL_RowsQueueGate.Bind(_PNL_Kind)))

_PNL_RowsShowsLastSnapshotInert(World) {
	World.Panel.LastSnapshot := World.Snapshot()
	Rows := World.Panel.Rows()
	Alpha := _PNL_ServerRow(Rows)
	AssertTrue(Alpha is Map, "the last verdicts stay listed")
	AssertTrue(Alpha["checked"])
	AssertEqual(1, World.Arms())
	for Item in Alpha["items"]
		if !Item.Get("separator", false) {
			AssertTrue(Item["disabled"], "rows without a fresh view are inert")
			AssertFalse(Item.Has("action"))
		}
	AssertTrue(_PNL_RescanRow(Rows)["disabled"])
}
Test("panel mutation: without prepared rows the last verdicts show inert",
	_PNL_With.Bind(_PNL_RowsShowsLastSnapshotInert))

_PNL_ThrowClosed(Instance) {
	throw Error("independent closed failure")
}

_PNL_RowsFailure(World) {
	World.Native.DefineProp("Closed", {get: _PNL_ThrowClosed})
	World.Panel.LastSnapshot := World.Snapshot()
	Rows := World.Panel.Rows()
	World.Native.DeleteProp("Closed")
	_PNL_AssertStatusRows(Rows, "a failed view answers the status rows")
	AssertTrue(World.Logged("owner reported 'view'.") != "")
}
Test("panel mutation: a failing row request answers status rows and reports it",
	_PNL_With.Bind(_PNL_RowsFailure))

_PNL_RowsOutsideCritical(World) {
	_PNL_UnderCritical(() => World.Panel.Rows())
	_PNL_AssertObservedOutsideCritical(World)
}
Test("panel mutation: a menu build arms its timer outside Critical", _PNL_With.Bind(_PNL_RowsOutsideCritical))





; ===================================
; ===================================
; ======= 3/ View Preparation =======
; ===================================
; ===================================

_PNL_QueuedRecord(World) {
	AssertTrue(World.Panel._QueuePreparation())
	return World.Panel.Preparation
}

_PNL_PrepareView(World) {
	Projection := World.Native.Projection
	Record := _PNL_QueuedRecord(World)
	Rows := World.Panel._PrepareRows(Record)
	Panel := World.Panel, View := Panel.View
	AssertTrue(World.Native.ViewSources[1] == World.Source.Receipt, "the view is captured from the admitted source")
	AssertEqual(1, Panel.Generation)
	AssertEqual(1, View["generation"])
	AssertEqual(1, Record["generation"], "the record follows the view it built")
	AssertTrue(Record["owner"] == View)
	AssertTrue(Panel.Servers == Projection["servers"])
	AssertFalse(Panel.Order == Projection["order"], "the order is a copy")
	AssertEqual("beta", Panel.Order[1])
	AssertEqual("alpha", Panel.Order[2])
	AssertTrue(View["source"] == World.Source.Receipt)
	for Pair in [["receipts", "receipts"], ["native_view", "view"], ["native_models", "models"],
		["native_configuration", "configuration"], ["native_cache", "cache"], ["native_rescan", "rescan"],
		["native_controller", "controller"]]
		AssertTrue(View[Pair[1]] == Projection[Pair[2]], Pair[1])
	AssertEqual(7, View["authority"])
	Snapshot := Panel.LastSnapshot
	Entries := Projection["entries"]
	AssertTrue(Snapshot["results"] == Projection["results"])
	AssertTrue(Snapshot["detected"] == Projection["detected"])
	AssertEqual("api", Snapshot["backend"])
	AssertFalse(Snapshot["sweeping"])
	AssertEqual(7, Snapshot["authority"])
	AssertTrue(Snapshot["menu_owner"] == World.MenuState)
	AssertEqual("entry-1", Snapshot["active_id"])
	AssertEqual("entry-1", Snapshot["entry_ids"]["alpha"])
	AssertEqual("", Snapshot["entry_ids"]["beta"], "a server without an entry has no id")
	AssertEqual("alpha", Snapshot["active"]["provider"])
	AssertEqual("entry-1", Snapshot["active"]["id"])
	AssertEqual("model-two", Snapshot["active"]["model"])
	Alpha := _PNL_ServerRow(Rows)
	AssertTrue(Alpha["checked"])
	AssertTrue(Alpha["items"][2]["checked"])
	AssertFalse(Alpha["items"][1]["checked"])
	AssertTrue(Alpha["items"][1].Has("action"), "prepared rows are actionable")
	AssertFalse(_PNL_RescanRow(Rows)["disabled"])
	AssertTrue(_PNL_RescanRow(Rows).Has("action"))
}
Test("panel mutation: a prepared view records every native fence and its snapshot",
	_PNL_With.Bind(_PNL_PrepareView))

_PNL_PrepareOtherActiveEntry(World) {
	World.Native.Projection := World.Projection()
	World.Native.Projection["entries"]["active_id"] := "another-entry"
	World.Panel._PrepareRows(_PNL_QueuedRecord(World))
	AssertFalse(World.Panel.LastSnapshot["active"] is Map, "no entry matches the active id")
	AssertEqual("entry-1", World.Panel.LastSnapshot["entry_ids"]["alpha"])
}
Test("panel mutation: only the entry with the active id is active", _PNL_With.Bind(_PNL_PrepareOtherActiveEntry))

_PNL_PrepareRefusal(Kind, World) {
	Record := _PNL_QueuedRecord(World)
	Panel := World.Panel
	Order := Panel.Order
	switch Kind {
		case "stale record": Record["configuration"] := 0
		case "refused admission": World.Source.Admitted := false
		case "refused capture": World.Source.CaptureOk := false
		case "no projection": World.Native.Projection := 0
		case "superseded": World.Native.OnView := () => Panel.Generation += 1
		case "lost source": World.Source.CurrentOk := false
		case "superseded render":
			World.Native.Projection["results"]["alpha"] := _PNL_Verdict("needs_key", [])
			World.OnFormat := () => World.Native.ViewGeneration += 1
		case "view failure": World.Native.ViewThrows := true
	}
	Rows := Panel._PrepareRows(Record)
	_PNL_AssertStatusRows(Rows, Kind)
	AssertFalse(Record.Has("owner"), Kind . " records no view owner")
	AssertFalse(Panel.LastSnapshot is Map, Kind . " keeps no snapshot")
	if Kind == "stale record"
		AssertEqual(0, World.Source.AdmitCalls)
	if Kind == "refused admission" {
		AssertEqual(1, World.Source.AdmitCalls)
		AssertEqual(0, World.Source.CaptureCalls)
	}
	if Kind == "refused capture"
		AssertEqual(0, World.Native.ViewSources.Length)
	if Kind == "no projection" || Kind == "view failure"
		AssertTrue(Panel.Order == Order, "a refused view keeps the order")
	if Kind == "superseded" {
		AssertFalse(Panel.View is Map)
		AssertEqual(1, Panel.Generation, "the superseded frame mints no generation")
	}
	if Kind == "view failure"
		AssertTrue(World.Logged("owner reported 'view'.") != "")
}
for _PNL_Kind in ["stale record", "refused admission", "refused capture", "no projection", "superseded",
	"lost source", "superseded render", "view failure"]
	Test("panel mutation: view preparation refuses on " . _PNL_Kind,
		_PNL_With.Bind(_PNL_PrepareRefusal.Bind(_PNL_Kind)))

_PNL_PrepareStaleProjection(World) {
	World.Panel.LastSnapshot := World.Snapshot()
	World.Native.Projection["stale"] := true
	Record := _PNL_QueuedRecord(World)
	_PNL_AssertStatusRows(World.Panel._PrepareRows(Record))
	AssertFalse(World.Panel.LastSnapshot is Map, "stale verdicts are dropped")
	AssertTrue(World.Panel.Discovery is Map)
	AssertTrue(World.Panel.Discovery["source"] == World.Source.Receipt)
}
Test("panel mutation: a stale projection drops the snapshot and queues discovery",
	_PNL_With.Bind(_PNL_PrepareStaleProjection))

_PNL_PrepareOutsideCritical(World) {
	World.Native.Projection["results"]["alpha"] := _PNL_Verdict("needs_key", [])
	Record := _PNL_QueuedRecord(World)
	World.Observed := []
	_PNL_UnderCritical(() => World.Panel._PrepareRows(Record))
	_PNL_AssertObservedOutsideCritical(World)
}
Test("panel mutation: view preparation calls its ports outside Critical", _PNL_With.Bind(_PNL_PrepareOutsideCritical))





; =========================================
; =========================================
; ======= 4/ Stale And Paused Views =======
; =========================================
; =========================================

_PNL_StaleRowsRunning(World) {
	World.Panel.LastSnapshot := World.Snapshot()
	_PNL_AssertStatusRows(World.Panel._StaleRows(World.Source.Receipt))
	AssertEqual(0, World.Panel.LastSnapshot)
	AssertTrue(World.Panel.Discovery is Map)
	AssertEqual(1, World.Arms())
}
Test("panel mutation: a running driver drops stale verdicts and queues a sweep",
	_PNL_With.Bind(_PNL_StaleRowsRunning))

_PNL_PausedEntries(World) {
	World.Source.Entries["alpha"] := Map("Id", "entry-1", "Provider", "alpha", "Model", "model-two")
}

_PNL_StaleRowsPaused(World) {
	_PNL_PausedEntries(World)
	World.Panel.LastSnapshot := World.Snapshot()
	Suspend(true)
	Rows := World.Panel._StaleRows(World.Source.Receipt)
	AssertTrue(_PNL_ServerRow(Rows) is Map, "paused rows keep the last verdicts")
	AssertFalse(World.Panel.Discovery is Map, "no sweep is queued while paused")
	AssertTrue(World.Panel.LastSnapshot is Map)
}
Test("panel mutation: a paused stale view keeps its verdicts and queues nothing",
	_PNL_With.Bind(_PNL_StaleRowsPaused))

_PNL_PausedRefusals(World) {
	_PNL_AssertStatusRows(World.Panel._PausedStaleRows(), "no snapshot")
	Unknown := World.Snapshot(Map("detected", ["alpha", "gone"]))
	World.Panel.LastSnapshot := Unknown
	_PNL_AssertStatusRows(World.Panel._PausedStaleRows(), "a removed server")
	AssertFalse(World.Panel.LastSnapshot is Map, "a snapshot naming a removed server is dropped")
	Kept := World.Snapshot()
	World.Panel.LastSnapshot := Kept
	global _LLM_Menu := 0
	_PNL_AssertStatusRows(World.Panel._PausedStaleRows(), "no menu state")
	AssertTrue(World.Panel.LastSnapshot == Kept)
	AssertEqual(0, World.Builds.Length)
}
Test("panel mutation: a paused view without usable verdicts shows status rows",
	_PNL_With.Bind(_PNL_PausedRefusals))

_PNL_PausedChange(Kind, World) {
	_PNL_PausedEntries(World)
	Before := World.Snapshot()
	switch Kind {
		case "backend": Before["backend"] := "ollama"
		case "gained active": Before["active"] := 0
		case "lost active": World.MenuState["api_entry_id"] := "unknown-entry"
		case "entry id": Before["active"] := Map("provider", "alpha", "id", "entry-0", "model", "model-two")
		case "model": Before["active"] := Map("provider", "alpha", "id", "entry-1", "model", "model-one")
		case "still none": Before["active"] := 0, World.MenuState["api_entry_id"] := "unknown-entry"
	}
	World.Panel.LastSnapshot := Before
	Rows := World.Panel._PausedStaleRows()
	Shown := World.Panel.LastSnapshot
	AssertFalse(Shown == Before, "the paused view is a new snapshot")
	Changed := Kind != "same" && Kind != "still none"
	AssertEqual(Changed ? 1 : 0, World.Builds.Length, Kind)
	if Changed
		AssertEqual("local_servers_paused_view", World.Builds[1])
	Alpha := _PNL_ServerRow(Rows)
	AssertTrue(Alpha is Map)
	Checked := Kind != "lost active" && Kind != "still none"
	AssertEqual(Checked, Alpha["checked"], Kind . " checks the entry read now")
	AssertFalse(_PNL_RescanRow(Rows).Has("action"), "paused stale rows are inert")
}
for _PNL_Kind in ["same", "backend", "gained active", "lost active", "entry id", "model", "still none"]
	Test("panel mutation: a paused view rebuilds only when the checked entry changed: " . _PNL_Kind,
		_PNL_With.Bind(_PNL_PausedChange.Bind(_PNL_Kind)))

_PNL_ActiveSnapshot(World) {
	World.Source.Entries["beta"] := Map("Id", "entry-1", "Provider", "beta", "Model", "beta-model")
	World.Source.Entries["alpha"] := Map("Id", "entry-1", "Provider", "alpha", "Model", "alpha-model")
	Snapshot := Map()
	AssertTrue(World.Panel._ActiveSnapshot(Snapshot))
	AssertEqual("api", Snapshot["backend"])
	AssertEqual("entry-1", Snapshot["active_id"])
	AssertTrue(Snapshot["menu_owner"] == World.MenuState)
	AssertEqual("beta", Snapshot["active"]["provider"], "the first server in order owns the active entry")
	AssertEqual("beta-model", Snapshot["active"]["model"])
	World.Source.Entries.Delete("beta")
	World.MenuState.Delete("backend")
	World.MenuState.Delete("api_entry_id")
	Snapshot := Map()
	AssertTrue(World.Panel._ActiveSnapshot(Snapshot))
	AssertEqual("", Snapshot["backend"])
	AssertEqual("", Snapshot["active_id"])
	AssertEqual("", Snapshot["entry_ids"]["beta"])
	AssertEqual("entry-1", Snapshot["entry_ids"]["alpha"])
	AssertFalse(Snapshot.Has("active"))
}
Test("panel mutation: the active snapshot reads each entry and the first match wins",
	_PNL_With.Bind(_PNL_ActiveSnapshot))

_PNL_SnapshotReaders(World) {
	Snapshot := World.Snapshot()
	AssertTrue(World.Panel._SnapshotResult(Snapshot, "alpha") == Snapshot["results"]["alpha"])
	AssertEqual(0, World.Panel._SnapshotResult(Snapshot, "absent"))
	AssertEqual("entry-1", World.Panel._SnapshotEntryId(Snapshot, "alpha"))
	AssertEqual("", World.Panel._SnapshotEntryId(Snapshot, "absent"))
}
Test("panel mutation: snapshot readers default to no verdict and no entry", _PNL_With.Bind(_PNL_SnapshotReaders))





; ================================
; ================================
; ======= 5/ Backend Label =======
; ================================
; ================================

_PNL_Label(World) {
	World.Panel.LastSnapshot := World.Snapshot()
	Label := _PNL_UnderCritical(() => World.Panel.BackendLabel("fallback"))
	AssertEqual("Alpha 🖥️", Label, "the checked server names the backend without its address")
	_PNL_AssertObservedOutsideCritical(World)
}
Test("panel mutation: the backend label is the checked server's name", _PNL_With.Bind(_PNL_Label))

_PNL_LabelFallback(Kind, World) {
	global _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration
	World.Panel.LastSnapshot := World.Snapshot()
	switch Kind {
		case "no snapshot": World.Panel.LastSnapshot := 0
		case "no menu": _LLM_Menu := 0
		case "backend": World.MenuState["backend"] := "ollama"
		case "no backend": World.MenuState.Delete("backend")
		case "authority": _LLM_Menu_ApiPrivateAuthorityGeneration := 8
		case "menu owner": _LLM_Menu := World.MenuState.Clone()
		case "entry": World.MenuState["api_entry_id"] := "other"
		case "unchecked": World.Panel.LastSnapshot["active"] := 0
	}
	AssertEqual("fallback", World.Panel.BackendLabel("fallback"), Kind)
}
for _PNL_Kind in ["no snapshot", "no menu", "backend", "no backend", "authority", "menu owner", "entry", "unchecked"]
	Test("panel mutation: the backend label falls back on " . _PNL_Kind,
		_PNL_With.Bind(_PNL_LabelFallback.Bind(_PNL_Kind)))

_PNL_LabelChangedWhileRendering(Kind, World) {
	World.Panel.LastSnapshot := World.Snapshot()
	World.OnFormat := Change
	AssertEqual("fallback", World.Panel.BackendLabel("fallback"), Kind . " changed during the render")

	Change() {
		global _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration
		switch Kind {
			case "authority": _LLM_Menu_ApiPrivateAuthorityGeneration := 8
			case "menu owner": _LLM_Menu := World.MenuState.Clone()
			case "backend": World.MenuState["backend"] := "ollama"
			case "entry": World.MenuState["api_entry_id"] := "other"
		}
	}
}
for _PNL_Kind in ["authority", "menu owner", "backend", "entry"]
	Test("panel mutation: a backend label rechecks the " . _PNL_Kind . " after rendering",
		_PNL_With.Bind(_PNL_LabelChangedWhileRendering.Bind(_PNL_Kind)))

_PNL_OptionHeads() {
	AssertEqual("API 🌐", _LLM_Menu_OptionHead("API 🌐 — remote models"))
	AssertEqual("Alpha", _LLM_Menu_OptionHead("  Alpha  "), "a label without a dash is trimmed whole")
	AssertEqual("", _LLM_Menu_OptionHead("— only description"))
	AssertEqual("A", _LLM_Menu_OptionHead("A— b — c"), "the first dash splits")
}
Test("panel mutation: an option head is the trimmed text before the first em dash", _PNL_OptionHeads)





; =================================
; =================================
; ======= 6/ Action Fences ========
; =================================
; =================================

_PNL_CurrentView(World) {
	Owner := World.Owner()
	Panel := World.Panel
	AssertTrue(Panel._Current(Owner))
	AssertEqual(0, World.Native.IsCurrentCalls.Length, "a view action needs no server receipt")
	AssertTrue(Panel._Current(Owner, "alpha", "model-one"))
	AssertEqual("receipt-alpha", World.Native.IsCurrentCalls[1][1])
	AssertEqual("model-one", World.Native.IsCurrentCalls[1][2])
	AssertTrue(_PNL_UnderCritical(() => Panel._Current(Owner, "beta")))
	AssertEqual("receipt-beta", World.Native.IsCurrentCalls[2][1])
	AssertEqual("", World.Native.IsCurrentCalls[2][2])
}
Test("panel mutation: a held view and its server receipt are current", _PNL_With.Bind(_PNL_CurrentView))

_PNL_CurrentRefused(Kind, World) {
	Owner := World.Owner()
	Panel := World.Panel
	Id := "alpha"
	switch Kind {
		case "not a view": Owner := 0
		case "writing": Panel.Writing := true
		case "first source check": World.Source.CurrentAnswers := [false, true]
		case "unknown server": Id := "gamma"
		case "stale receipt": World.Native.CurrentOk := false
		case "second source check": World.Source.CurrentAnswers := [true, false]
		case "held view": World.Native.ViewGeneration += 1
	}
	AssertFalse(Panel._Current(Owner, Id, "model-one"), Kind)
	if Kind == "first source check" || Kind == "writing" || Kind == "not a view"
		AssertEqual(0, World.Native.IsCurrentCalls.Length, "the refusal precedes the native receipt check")
	if Kind == "writing" || Kind == "not a view"
		AssertEqual(0, World.Source.CurrentCalls)
}
for _PNL_Kind in ["not a view", "writing", "first source check", "unknown server", "stale receipt",
	"second source check", "held view"]
	Test("panel mutation: an action is not current on " . _PNL_Kind,
		_PNL_With.Bind(_PNL_CurrentRefused.Bind(_PNL_Kind)))

_PNL_HeldRefused(Kind, World) {
	global _LLM_Menu_ApiPrivateAuthorityGeneration
	Owner := World.Owner()
	Panel := World.Panel
	AssertTrue(Panel._HeldCurrent(Owner), "the fixture view is held")
	switch Kind {
		case "no view": Panel.View := 0
		case "other view": Panel.View := Owner.Clone()
		case "generation": Panel.Generation += 1
		case "native view": World.Native.ViewGeneration += 1
		case "native models": World.Native.ModelGeneration += 1
		case "configuration": World.Native.ConfigurationGeneration += 1
		case "cache": World.Native.Cache := {name: "replacement"}
		case "rescan": World.Native.RescanGeneration += 1
		case "controller": World.Native.Controller.Generation += 1
		case "authority": _LLM_Menu_ApiPrivateAuthorityGeneration += 1
		case "writing": Panel.Writing := true
	}
	AssertFalse(Panel._HeldCurrent(Owner), Kind)
}
for _PNL_Kind in ["no view", "other view", "generation", "native view", "native models", "configuration",
	"cache", "rescan", "controller", "authority", "writing"]
	Test("panel mutation: a view is no longer held after a change of " . _PNL_Kind,
		_PNL_With.Bind(_PNL_HeldRefused.Bind(_PNL_Kind)))
